class_name BattleEngine
extends RefCounted
## 战斗引擎（文档 8-10 章）：20 Tick/秒 确定性模拟。
## 输入双方冻结快照与上下文，输出胜负、存活、分数与事件流。
## 领域层规则：不依赖 Node 树/帧率；所有随机来自 DeterministicRng。

const TPS: int = 20
const HEAT_TICK: int = 26 * TPS       # 26 秒狂热
const JUDGE_TICK: int = 34 * TPS      # 34 秒强制裁决
const BASE_MOVE_CD: int = 10          # 每移动 1 格基础间隔

## 场上单位运行时状态。
class F:
	var uid: String = ""
	var def_id: String = ""
	var name: String = ""
	var side: int = 0                 # 0=A 1=B
	var star: int = 1
	var cost: int = 1
	var cell: int = -1
	var warband: String = ""
	var klass: String = ""
	var alive: bool = true
	var is_ace: bool = false
	var hp: float = 0.0
	var max_hp: float = 0.0
	var ad: float = 0.0
	var sp: float = 0.0               # 技能强度（百分比加成基数 100）
	var armor: float = 0.0
	var mr: float = 0.0
	var as_milli: int = 600           # 每秒攻击次数 x1000
	var as_bonus: int = 0             # 千分比加成
	var rng_range: int = 1
	var mana: float = 0.0
	var max_mana: int = 100
	var crit_chance: int = 0          # 千分比
	var crit_damage: int = 1500       # 千分比（150%）
	var omnivamp: int = 0             # 千分比
	var ms_pct: int = 0               # 千分比移速
	var heal_shield_amp: int = 0      # 千分比 治疗/护盾加成
	var dmg_amp_low_hp: int = 0       # 暗幕：对低血伤害加成（百分比）
	var dmg_dealt: float = 0.0        # 本场累计造成伤害（结算统计用）
	var dmg_taken: float = 0.0        # 本场累计承受伤害
	var shields: Array = []           # [{amount, expire}]
	var statuses: Dictionary = {}     # id -> {expire, power, src, ...}
	var buffs: Array = []             # [{stat, amount, expire}]
	var items: Array = []             # item def_id 列表
	var specials: Dictionary = {}     # special 标记 -> 状态数据
	var atk_cd: int = 0
	var move_cd: int = 0
	var target_uid: String = ""
	var cast_left: int = -1           # >=0 施法中剩余 tick
	var recover_left: int = 0
	var skill: Dictionary = {}
	var first_cast_echo: int = 0      # 首次施法回声百分比（0=无）
	var echo_used: bool = false
	var attack_count: int = 0
	var cast_count: int = 0
	var kills: int = 0
	var wild_rage_used: bool = false  # 荒原 5：首次低血攻速
	var night_dr_used: bool = false   # 暗幕 5：首杀减伤
	var first_move_extra: bool = false
	var vet: int = 0
	var revive_used: bool = false
	var stealth_used: bool = false
	var lowhp_shield_used: bool = false
	var cleanse_used: bool = false
	var cast_refund_used: bool = false
	var revive_at: int = -1           # 复活生效 tick

var registry: Node = null
var rng: DeterministicRng = null
var fighters: Array = []              # Array[F] 固定行动顺序
var by_uid: Dictionary = {}
var occupied: Dictionary = {}         # cell -> uid
var events: Array = []
var keep_events: bool = false
var tick: int = 0
var zones: Array = []                 # [{cell,radius,side,src,dtype,value,interval,expire,next,zstatus,zpower,self_dr...}]
var delayed: Array = []               # [{at,type,...}]
var side_ctx: Array = [{}, {}]
var side_traits: Array = [{}, {}]
var emergency_used: Array = [false, false]
var scavenger_stacks: Array = [0, 0]
var focus_mark_done: Array = [false, false]
var ace_killed: Array = [false, false]
var tide_pulse_next: Array = [0, 0]

func _ev(data: Dictionary) -> void:
	if keep_events:
		data["t"] = tick
		events.append(data)

# ---------------------------------------------------------------- 入口

func run(p_registry: Node, snap_a: Dictionary, snap_b: Dictionary, ctx_a: Dictionary, ctx_b: Dictionary, battle_seed: int, _round_index: int, p_keep_events: bool) -> Dictionary:
	registry = p_registry
	rng = DeterministicRng.new(battle_seed)
	keep_events = p_keep_events
	fighters.clear()
	by_uid.clear()
	occupied.clear()
	events.clear()
	zones.clear()
	delayed.clear()
	tick = 0
	side_ctx = [ctx_a, ctx_b]
	emergency_used = [false, false]
	scavenger_stacks = [0, 0]
	focus_mark_done = [false, false]
	ace_killed = [false, false]
	tide_pulse_next = [7 * TPS, 7 * TPS]

	_spawn_side(snap_a, 0)
	_spawn_side(snap_b, 1)
	side_traits[0] = TraitResolver.resolve(snap_a.get("units", []), String(ctx_a.get("contract_warband", "")), snap_a.get("cores", []), registry)
	side_traits[1] = TraitResolver.resolve(snap_b.get("units", []), String(ctx_b.get("contract_warband", "")), snap_b.get("cores", []), registry)
	for f: F in fighters:
		_apply_static_bonuses(f)
	_apply_item_auras()
	_apply_start_effects()

	# 空场判定
	var a_alive: int = _alive_count(0)
	var b_alive: int = _alive_count(1)
	if a_alive == 0 and b_alive == 0:
		return _finish(2)
	if a_alive == 0:
		return _finish(1)
	if b_alive == 0:
		return _finish(0)

	while tick < JUDGE_TICK:
		tick += 1
		_process_zones()
		_process_delayed()
		if tick >= HEAT_TICK and tick % TPS == 0:
			_apply_heat()
		for f: F in fighters:
			if f.alive:
				_act(f)
			elif f.revive_at == tick:
				_do_revive(f)
		a_alive = _alive_count(0)
		b_alive = _alive_count(1)
		if a_alive == 0 or b_alive == 0:
			if a_alive == 0 and b_alive == 0:
				return _finish(2)
			return _finish(0 if b_alive == 0 else 1)
	# 裁决：按存活分数判定
	var sa: int = _score(0)
	var sb: int = _score(1)
	if sa == sb:
		return _finish(2)
	return _finish(0 if sa > sb else 1)

func _alive_count(side: int) -> int:
	var n: int = 0
	for f: F in fighters:
		if f.alive and f.side == side:
			n += 1
	return n

func _score(side: int) -> int:
	var s: int = 0
	for f: F in fighters:
		if f.alive and f.side == side:
			s += [0, 1, 2, 4][f.star] + (1 if f.cost >= 3 else 0)
	return s

func _finish(winner: int) -> Dictionary:
	var surv_a: Array = []
	var surv_b: Array = []
	for f: F in fighters:
		if f.alive:
			(surv_a if f.side == 0 else surv_b).append(f.uid)
	# 每单位伤害/承伤统计（供回合结算展示）
	var unit_stats: Array = []
	for f: F in fighters:
		unit_stats.append({
			"uid": f.uid, "def_id": f.def_id, "name": f.name, "side": f.side,
			"star": f.star, "alive": f.alive,
			"dealt": int(f.dmg_dealt), "taken": int(f.dmg_taken),
		})
	_ev({"type": "end", "winner": winner})
	return {
		"winner": winner,
		"score_a": _score(0), "score_b": _score(1),
		"survivors_a": surv_a, "survivors_b": surv_b,
		"ace_killed_a": ace_killed[0], "ace_killed_b": ace_killed[1],
		"events": events, "end_tick": tick,
		"unit_stats": unit_stats,
	}

# ---------------------------------------------------------------- 生成与加成

func _spawn_side(snap: Dictionary, side: int) -> void:
	var star_hp: Array = registry.rules["star_hp_mult"]
	var star_ad: Array = registry.rules["star_ad_mult"]
	var ulist: Array = snap.get("units", [])
	for u: Dictionary in ulist:
		var udef: Dictionary = registry.units[u["def_id"]]
		var st: Dictionary = udef["stats"]
		var f := F.new()
		f.uid = ("a_" if side == 0 else "b_") + String(u["uid"])
		f.def_id = u["def_id"]
		f.name = udef["name"]
		f.side = side
		f.star = int(u["star"])
		f.cost = int(udef["cost"])
		f.warband = udef["warband"]
		f.klass = udef["class"]
		f.vet = int(u.get("vet", 0))
		f.cell = int(u["cell"]) if side == 0 else Hex.mirror(int(u["cell"]))
		var vet_mult: float = 1.0 + 0.02 * f.vet
		f.max_hp = float(st["hp"]) * float(star_hp[f.star - 1]) * vet_mult
		f.ad = float(st["ad"]) * float(star_ad[f.star - 1]) * vet_mult
		f.armor = float(st["armor"])
		f.mr = float(st["mr"])
		f.as_milli = int(st["as_milli"])
		f.rng_range = int(st["range"])
		f.mana = float(st["start_mana"])
		f.max_mana = int(st["max_mana"])
		f.skill = udef.get("skill", {})
		f.is_ace = String(snap.get("ace", "")) == String(u["uid"])
		for idef: Variant in u.get("item_defs", []):
			if String(idef) != "" and registry.items.has(String(idef)):
				f.items.append(String(idef))
		_apply_items(f)
		f.hp = f.max_hp
		fighters.append(f)
		by_uid[f.uid] = f
		occupied[f.cell] = f.uid
	# 固定行动顺序：按 uid 排序保证确定性
	fighters.sort_custom(func(x: F, y: F) -> bool: return x.uid < y.uid)

func _apply_items(f: F) -> void:
	for iid: String in f.items:
		var idef: Dictionary = registry.items[iid]
		var st: Dictionary = idef.get("stats", {})
		f.ad += float(st.get("ad", 0))
		f.sp += float(st.get("sp", 0))
		f.max_hp += float(st.get("hp", 0))
		f.armor += float(st.get("armor", 0))
		f.mr += float(st.get("mr", 0))
		f.as_bonus += int(st.get("as_pct", 0))
		f.crit_chance += int(st.get("crit_chance", 0))
		f.crit_damage += int(st.get("crit_damage", 0))
		f.omnivamp += int(st.get("omnivamp", 0))
		f.mana += float(st.get("start_mana", 0))
		f.rng_range += int(st.get("range", 0))
		f.ms_pct += int(st.get("ms_pct", 0))
		var sp_key: String = String(idef.get("special", ""))
		if sp_key != "":
			f.specials[sp_key] = true

func _apply_static_bonuses(f: F) -> void:
	var tr: Dictionary = side_traits[f.side]
	var wt: int = _tier(tr, "warbands", f.warband)
	var ct: int = _tier(tr, "classes", f.klass)
	var ctx: Dictionary = side_ctx[f.side]
	var cores: Array = ctx.get("cores", [])
	# 战团
	match f.warband:
		"iron_forge":
			if wt >= 1:
				f.armor += 15.0 if wt == 1 else 35.0
		"wild_horde":
			if wt >= 1:
				f.max_hp *= 1.08 if wt == 1 else 1.18
		"star_covenant":
			if wt >= 1:
				f.mana += 15.0 if wt == 1 else 30.0
			if wt >= 2:
				f.sp += 15.0
			if wt >= 3:
				f.first_cast_echo = maxi(f.first_cast_echo, 35)
		"ember_alliance":
			pass  # 灼烧在技能命中时处理
		"tide_pact":
			if wt >= 1:
				f.heal_shield_amp += 150
		"night_troupe":
			if wt >= 1:
				f.dmg_amp_low_hp = 12 if wt == 1 else 25
	# 职业
	match f.klass:
		"vanguard":
			if ct >= 1:
				var v: float = [0.0, 20.0, 45.0, 75.0][ct]
				f.armor += v
				f.mr += v
		"brawler":
			if ct >= 1:
				f.max_hp *= 1.08 if ct == 1 else 1.16
				f.ad *= 1.10 if ct == 1 else 1.22
		"ranger":
			if ct >= 1:
				f.as_bonus += [0, 150, 350, 600][ct]
		"warlock":
			if ct >= 1:
				f.sp += 20.0 if ct == 1 else 45.0
			if ct >= 2:
				f.mana += 10.0
		"assassin":
			if ct >= 1:
				f.crit_chance += 200 if ct == 1 else 350
				f.crit_damage += 200 if ct == 1 else 400
		"support":
			if ct >= 2:
				f.mana += 15.0
	# 辅助光环（全队）
	var sup_tier: int = _tier(tr, "classes", "support")
	if sup_tier >= 1:
		f.armor += 8.0 if sup_tier == 1 else 18.0
		f.mr += 8.0 if sup_tier == 1 else 18.0
		f.heal_shield_amp += 100 if sup_tier == 1 else 250
	# 双线教义：恰好 2 人职业加 35% 二档效果（简化为主属性）
	if cores.has("dual_doctrine"):
		var ccount: int = int(tr.get("classes", {}).get(f.klass, {}).get("count", 0))
		if ccount == 2:
			match f.klass:
				"vanguard":
					f.armor += 7.0
					f.mr += 7.0
				"brawler":
					f.max_hp *= 1.028
					f.ad *= 1.035
				"ranger":
					f.as_bonus += 52
				"warlock":
					f.sp += 7.0
				"assassin":
					f.crit_chance += 70
				"support":
					f.heal_shield_amp += 35
	# 阵核
	if cores.has("shared_arsenal") and f.items.size() == 1:
		f.max_hp *= 1.12
		f.ad *= 1.12
		f.sp += 12.0
	if cores.has("minimalist_force") and f.items.is_empty():
		f.max_hp *= 1.16
		f.as_bonus += 120
	if cores.has("last_stand") and int(ctx.get("player_health", 99)) <= 30:
		f.armor += 12.0
		f.mr += 12.0
	if cores.has("flexible_formation") and int(ctx.get("moved_count", 0)) >= 3:
		f.armor += 8.0
		f.mr += 8.0
		f.ms_pct += 50
	if cores.has("crossfire_protocol") and _is_back_two_rows(f):
		f.as_bonus += 180
		var left: int = Hex.key(Hex.col_of(f.cell) - 1, Hex.row_of(f.cell))
		var right: int = Hex.key(Hex.col_of(f.cell) + 1, Hex.row_of(f.cell))
		if occupied.has(left) and occupied.has(right):
			f.as_bonus += 80
	if cores.has("arcane_echo"):
		f.first_cast_echo = maxi(f.first_cast_echo, 30)
	if f.is_ace:
		f.max_hp *= 1.08
		f.ad *= 1.08
		f.sp += 8.0
	f.hp = f.max_hp

func _tier(tr: Dictionary, group: String, id: String) -> int:
	return int(tr.get(group, {}).get(id, {}).get("tier", 0))

func _is_front_row(f: F) -> bool:
	# 前排 = 离敌方最近的一行：side 0 取最小行，side 1 取最大行
	var best: int = 99 if f.side == 0 else -1
	for o: F in fighters:
		if o.side != f.side:
			continue
		var r: int = Hex.row_of(o.cell)
		if f.side == 0:
			best = mini(best, r)
		else:
			best = maxi(best, r)
	return Hex.row_of(f.cell) == best

func _is_back_two_rows(f: F) -> bool:
	var rows: Array = []
	for o: F in fighters:
		if o.side == f.side and not rows.has(Hex.row_of(o.cell)):
			rows.append(Hex.row_of(o.cell))
	rows.sort()
	var r: int = Hex.row_of(f.cell)
	if f.side == 0:
		return rows.size() <= 2 or r >= int(rows[rows.size() - 2])
	return rows.size() <= 2 or r <= int(rows[1])

## 团队装备光环：守阵军旗（相邻友军 +12 护甲/魔抗）、指挥战旗（同排友军 +12% 攻速）；同名不叠加。
func _apply_item_auras() -> void:
	var got_def: Dictionary = {}   # uid -> true（已吃到守阵军旗）
	var got_as: Dictionary = {}    # uid -> true（已吃到指挥战旗）
	for f: F in fighters:
		if f.specials.has("adjacent_defense_aura"):
			for nk: int in Hex.neighbors(f.cell):
				if occupied.has(nk):
					var o: F = by_uid[occupied[nk]]
					if o.side == f.side and not got_def.has(o.uid):
						got_def[o.uid] = true
						o.armor += 12.0
						o.mr += 12.0
		if f.specials.has("row_as_aura"):
			var row: int = Hex.row_of(f.cell)
			for o2: F in fighters:
				if o2 != f and o2.side == f.side and Hex.row_of(o2.cell) == row and not got_as.has(o2.uid):
					got_as[o2.uid] = true
					o2.as_bonus += 120

func _apply_start_effects() -> void:
	for f: F in fighters:
		var ctx: Dictionary = side_ctx[f.side]
		var cores: Array = ctx.get("cores", [])
		var tr: Dictionary = side_traits[f.side]
		_ev({"type": "spawn", "uid": f.uid, "side": f.side, "cell": f.cell, "def_id": f.def_id, "star": f.star, "hp": int(f.hp), "max_hp": int(f.max_hp), "name": f.name, "ace": f.is_ace})
		# 铁铸 5：全队开局护盾
		if _tier(tr, "warbands", "iron_forge") >= 3:
			_add_shield(f, 180.0, 5 * TPS, null)
		if cores.has("frontline_matrix") and _is_front_row(f):
			_add_shield(f, 160.0, 5 * TPS, null)
		var directive: String = String(ctx.get("directive", ""))
		if directive == "hold_ground" and _is_front_row(f):
			_add_shield(f, 100.0, 4 * TPS, null)
		if directive == "advance" and f.rng_range <= 1 and _is_front_row(f):
			f.first_move_extra = true
		# 刺客 4：跃向敌方后排
		if f.klass == "assassin" and _tier(tr, "classes", "assassin") >= 2:
			_leap_backline(f)
		# 相位战靴
		if f.specials.has("phase_retreat"):
			_phase_retreat(f)
		# 脉冲雷
		if f.specials.has("spark_mine"):
			delayed.append({"at": TPS, "type": "spark_mine", "src": f.uid})
		# 潮生瓶
		if f.specials.has("periodic_heal"):
			delayed.append({"at": 6 * TPS, "type": "periodic_heal", "src": f.uid})

func _leap_backline(f: F) -> void:
	# 目标：敌方最深行的空邻格
	var enemy_rows: Array = []
	for o: F in fighters:
		if o.side != f.side:
			enemy_rows.append(Hex.row_of(o.cell))
	if enemy_rows.is_empty():
		return
	enemy_rows.sort()
	var deep_row: int = int(enemy_rows[0]) if f.side == 0 else int(enemy_rows[enemy_rows.size() - 1])
	for col: int in Hex.COLS:
		var k: int = Hex.key(col, deep_row)
		if not occupied.has(k):
			_relocate(f, k)
			return

func _phase_retreat(f: F) -> void:
	var nearest: F = _nearest_enemy(f)
	if nearest == null:
		return
	var best_k: int = -1
	var best_d: int = Hex.distance(f.cell, nearest.cell)
	for nk: int in Hex.neighbors(f.cell):
		if occupied.has(nk):
			continue
		var d: int = Hex.distance(nk, nearest.cell)
		if d > best_d:
			best_d = d
			best_k = nk
	if best_k >= 0:
		_relocate(f, best_k)

func _relocate(f: F, new_cell: int) -> void:
	if occupied.has(new_cell) and String(occupied[new_cell]) != f.uid:
		return
	occupied.erase(f.cell)
	var from: int = f.cell
	f.cell = new_cell
	occupied[new_cell] = f.uid
	_ev({"type": "move", "uid": f.uid, "from": from, "to": new_cell})

# ---------------------------------------------------------------- 每 Tick 行动

func _act(f: F) -> void:
	_tick_statuses(f)
	if not f.alive:
		return
	if f.statuses.has("stun"):
		return
	# 施法中
	if f.cast_left >= 0:
		f.cast_left -= 1
		if f.cast_left < 0:
			_execute_skill(f)
			f.recover_left = int(f.skill.get("recovery_ticks", 4))
		return
	if f.recover_left > 0:
		f.recover_left -= 1
		return
	# 可以开始施法
	if not f.skill.is_empty() and f.mana >= float(f.max_mana) and f.max_mana > 0:
		f.mana = 0.0
		f.cast_left = int(f.skill.get("cast_ticks", 6))
		_ev({"type": "cast", "uid": f.uid, "skill": String(f.skill.get("name", ""))})
		return
	# 目标选择
	var tgt: F = _get_target(f)
	if tgt == null:
		return
	var dist: int = Hex.distance(f.cell, tgt.cell)
	if dist <= f.rng_range:
		if f.atk_cd > 0:
			f.atk_cd -= 1
			return
		_auto_attack(f, tgt)
		f.atk_cd = _attack_interval(f)
	else:
		if f.move_cd > 0:
			f.move_cd -= 1
			return
		_step_towards(f, tgt)
		f.move_cd = maxi(5, BASE_MOVE_CD * 1000 / (1000 + f.ms_pct))

func _attack_interval(f: F) -> int:
	var slow_pct: int = 0
	if f.statuses.has("slow"):
		slow_pct = int(f.statuses["slow"].get("power", 20))
	var eff: int = f.as_milli * (1000 + f.as_bonus + _buff_total(f, "as_pct")) / 1000
	eff = eff * (100 - slow_pct) / 100
	eff = clampi(eff, 100, 3000)
	return maxi(4, int(round(20000.0 / float(eff))))

func _buff_total(f: F, stat: String) -> int:
	var total: int = 0
	for b: Dictionary in f.buffs:
		if b["stat"] == stat:
			total += int(b["amount"])
	return total

func _eff_ad(f: F) -> float:
	var pct: int = _buff_total(f, "ad_pct")
	return (f.ad + float(_buff_total(f, "ad"))) * float(1000 + pct) / 1000.0

func _eff_sp(f: F) -> float:
	return f.sp + float(_buff_total(f, "sp")) + float(2 * mini(scavenger_stacks[f.side], 8) if f.is_ace else 0)

func _eff_armor(f: F) -> float:
	var v: float = f.armor + float(_buff_total(f, "armor"))
	if f.statuses.has("armor_shred"):
		v *= 1.0 - float(f.statuses["armor_shred"].get("power", 20)) / 100.0
	return maxf(0.0, v)

func _eff_mr(f: F) -> float:
	return maxf(0.0, f.mr + float(_buff_total(f, "mr")))

func _get_target(f: F) -> F:
	# 嘲讽优先
	if f.statuses.has("taunt"):
		var src: String = String(f.statuses["taunt"].get("src", ""))
		if by_uid.has(src) and (by_uid[src] as F).alive:
			f.target_uid = src
			return by_uid[src]
	if f.target_uid != "" and by_uid.has(f.target_uid):
		var cur: F = by_uid[f.target_uid]
		if cur.alive and not cur.statuses.has("untargetable"):
			return cur
	var best: F = _nearest_enemy(f)
	f.target_uid = best.uid if best != null else ""
	return best

func _nearest_enemy(f: F) -> F:
	var best: F = null
	var best_d: int = 999
	for o: F in fighters:
		if not o.alive or o.side == f.side or o.statuses.has("untargetable"):
			continue
		var d: int = Hex.distance(f.cell, o.cell)
		if d < best_d or (d == best_d and best != null and o.uid < best.uid):
			best_d = d
			best = o
	return best

func _step_towards(f: F, tgt: F) -> void:
	var path: Array = _bfs_path(f.cell, tgt.cell, f.rng_range)
	if path.is_empty():
		return
	var steps: int = 1
	if f.first_move_extra:
		f.first_move_extra = false
		steps = 2
	for s: int in steps:
		if path.size() <= s:
			break
		var nk: int = int(path[s])
		if occupied.has(nk):
			break
		_relocate(f, nk)

## BFS：找到能进入攻击范围的最短路径（返回路径不含起点）。
func _bfs_path(from: int, goal: int, atk_range: int) -> Array:
	if Hex.distance(from, goal) <= atk_range:
		return []
	var prev: Dictionary = {from: -1}
	var queue: Array = [from]
	var found: int = -1
	while not queue.is_empty():
		var cur: int = int(queue.pop_front())
		if Hex.distance(cur, goal) <= atk_range and cur != from:
			found = cur
			break
		for nk: int in Hex.neighbors(cur):
			if prev.has(nk):
				continue
			if occupied.has(nk) and nk != goal:
				continue
			prev[nk] = cur
			queue.append(nk)
	if found < 0:
		return []
	var path: Array = []
	var node: int = found
	while node != from:
		path.push_front(node)
		node = int(prev[node])
	return path

# ---------------------------------------------------------------- 普攻与伤害

func _auto_attack(f: F, tgt: F) -> void:
	f.attack_count += 1
	var dmg: float = _eff_ad(f)
	var is_crit: bool = rng.check_basis(f.crit_chance * 10)
	if is_crit:
		dmg *= float(f.crit_damage) / 1000.0
	_ev({"type": "attack", "uid": f.uid, "target": tgt.uid, "crit": is_crit})
	_deal_damage(f, tgt, dmg, "phys", true)
	# 集火调令：标记第一个被命中的敌人
	var directive: String = String(side_ctx[f.side].get("directive", ""))
	if directive == "focus_fire" and not focus_mark_done[f.side] and tgt.alive:
		focus_mark_done[f.side] = true
		tgt.statuses["focus_mark"] = {"expire": tick + 5 * TPS, "power": 8, "src_side": f.side}
	# 附魔攻击
	if f.statuses.has("bonus_magic_on_hit") and tgt.alive:
		_deal_damage(f, tgt, float(f.statuses["bonus_magic_on_hit"].get("power", 20)), "magic", false)
	# 迅捷齿轮：每第 4 次普攻
	if f.specials.has("every4_bonus_magic") and f.attack_count % 4 == 0 and tgt.alive:
		_deal_damage(f, tgt, 45.0, "magic", false)
	# 游侠 6：每第 4 次攻击额外箭
	if f.klass == "ranger" and _tier(side_traits[f.side], "classes", "ranger") >= 3 and f.attack_count % 4 == 0 and tgt.alive:
		_deal_damage(f, tgt, _eff_ad(f) * 0.6, "phys", false)
	_gain_mana(f, 10.0)

## 伤害主入口。dtype: phys/magic/true。基础减伤 100/(100+def)。
func _deal_damage(src: F, tgt: F, amount: float, dtype: String, _is_auto: bool) -> float:
	if tgt == null or not tgt.alive or amount <= 0.0:
		return 0.0
	var dmg: float = amount
	if src != null:
		# 暗幕：低血目标增伤
		if src.dmg_amp_low_hp > 0 and tgt.hp < tgt.max_hp * 0.5:
			dmg *= 1.0 + float(src.dmg_amp_low_hp) / 100.0
		# 巨构破坏器
		if src.specials.has("giant_slayer") and tgt.max_hp >= 1200.0:
			dmg *= 1.25
		# 猎手标记：来自标记者的伤害提高
		if tgt.statuses.has("hunter_mark") and String(tgt.statuses["hunter_mark"].get("src", "")) == src.uid:
			dmg *= 1.0 + float(tgt.statuses["hunter_mark"].get("power", 25)) / 100.0
		# 集火标记
		if tgt.statuses.has("focus_mark") and int(tgt.statuses["focus_mark"].get("src_side", -1)) == src.side:
			dmg *= 1.08
		# 背水一战
		if (side_ctx[src.side].get("cores", []) as Array).has("last_stand") and int(side_ctx[src.side].get("player_health", 99)) <= 30:
			dmg *= 1.12
	# 防御减伤
	if dtype == "phys":
		dmg *= 100.0 / (100.0 + _eff_armor(tgt))
	elif dtype == "magic":
		dmg *= 100.0 / (100.0 + _eff_mr(tgt))
	# 伤害减免状态
	if tgt.statuses.has("damage_reduction"):
		dmg *= 1.0 - float(tgt.statuses["damage_reduction"].get("power", 20)) / 100.0
	dmg = maxf(1.0, dmg)
	# 护盾吸收
	var remaining: float = dmg
	for sh: Dictionary in tgt.shields:
		if remaining <= 0.0:
			break
		var absorbed: float = minf(float(sh["amount"]), remaining)
		sh["amount"] = float(sh["amount"]) - absorbed
		remaining -= absorbed
	var broke: bool = false
	for i: int in range(tgt.shields.size() - 1, -1, -1):
		if float(tgt.shields[i]["amount"]) <= 0.0:
			tgt.shields.remove_at(i)
			broke = true
	if broke:
		_on_shield_end(tgt)
	tgt.hp -= remaining
	if src != null:
		src.dmg_dealt += dmg
	tgt.dmg_taken += dmg
	_ev({"type": "damage", "uid": tgt.uid, "amount": int(dmg), "hp": int(maxf(0.0, tgt.hp)), "dtype": dtype})
	# 受击回蓝
	_gain_mana(tgt, clampf(dmg * 10.0 / tgt.max_hp, 1.0, 12.0))
	# 全能吸血
	if src != null and src.omnivamp > 0:
		_heal(src, src, dmg * float(src.omnivamp) / 1000.0, false)
	# 镜面线圈：技能反射（非普攻魔法伤害近似技能）
	if src != null and tgt.specials.has("spell_reflect") and dtype == "magic" and tgt.alive:
		var refl: float = minf(dmg * 0.12, 100.0)
		if refl >= 1.0:
			tgt.specials["spell_reflect"] = false  # 防递归：先摘除再恢复
			_deal_damage(tgt, src, refl, "magic", false)
			tgt.specials["spell_reflect"] = true
	# 低血触发物
	_check_low_hp_triggers(tgt)
	if tgt.hp <= 0.0:
		_on_death(tgt, src)
	return dmg

func _check_low_hp_triggers(f: F) -> void:
	if not f.alive or f.hp <= 0.0:
		return
	var ratio: float = f.hp / f.max_hp
	if f.specials.has("low_hp_shield") and not f.lowhp_shield_used and ratio < 0.4:
		f.lowhp_shield_used = true
		_add_shield(f, 180.0, 4 * TPS, null)
	if f.specials.has("stealth_once") and not f.stealth_used and ratio < 0.5:
		f.stealth_used = true
		f.statuses["untargetable"] = {"expire": tick + int(1.2 * TPS)}
	# 荒原 5：首次低于 50% 生命 +30% 攻速
	if f.warband == "wild_horde" and not f.wild_rage_used and ratio < 0.5 and _tier(side_traits[f.side], "warbands", "wild_horde") >= 3:
		f.wild_rage_used = true
		f.as_bonus += 300
	# 紧急维修阵核
	if ratio < 0.3 and not emergency_used[f.side] and (side_ctx[f.side].get("cores", []) as Array).has("emergency_repair"):
		emergency_used[f.side] = true
		_heal(null, f, f.max_hp * 0.18, false)
		f.statuses.erase("slow")

func _on_shield_end(f: F) -> void:
	# 铁铸 4：护盾破裂/结束获得攻速
	if f.warband == "iron_forge" and _tier(side_traits[f.side], "warbands", "iron_forge") >= 2:
		f.buffs.append({"stat": "as_pct", "amount": 100, "expire": tick + 4 * TPS})

func _on_death(f: F, killer: F) -> void:
	# 复苏核心
	if f.specials.has("revive") and not f.revive_used:
		f.revive_used = true
		f.alive = false
		f.hp = 0.0
		occupied.erase(f.cell)
		f.revive_at = tick + 2 * TPS
		_ev({"type": "death", "uid": f.uid, "revive": true})
		return
	f.alive = false
	f.hp = 0.0
	occupied.erase(f.cell)
	_ev({"type": "death", "uid": f.uid})
	if f.is_ace:
		ace_killed[f.side] = true
	# 赤焰 5：灼烧目标死亡爆炸
	if f.statuses.has("burn") and _tier(side_traits[1 - f.side], "warbands", "ember_alliance") >= 3:
		for nk: int in Hex.neighbors(f.cell):
			if occupied.has(nk):
				var adj: F = by_uid[occupied[nk]]
				if adj.alive and adj.side == f.side:
					_deal_damage(null, adj, 120.0, "magic", false)
	# 猎手标记回蓝
	if f.statuses.has("hunter_mark"):
		var mk: Dictionary = f.statuses["hunter_mark"]
		var marker: F = by_uid.get(String(mk.get("src", "")), null)
		if marker != null and marker.alive and int(mk.get("on_death_mana", 0)) > 0:
			_gain_mana(marker, float(mk["on_death_mana"]))
	if killer != null and killer.alive:
		killer.kills += 1
		f.target_uid = ""
		var tr: Dictionary = side_traits[killer.side]
		# 暗幕 4：击杀回蓝；暗幕 5：首杀减伤
		if killer.warband == "night_troupe":
			if _tier(tr, "warbands", "night_troupe") >= 2:
				_gain_mana(killer, 15.0)
			if _tier(tr, "warbands", "night_troupe") >= 3 and not killer.night_dr_used:
				killer.night_dr_used = true
				var cur_dr: int = int(killer.statuses.get("damage_reduction", {}).get("power", 0))
				if cur_dr < 50:
					killer.statuses["damage_reduction"] = {"expire": tick + 2 * TPS, "power": 50}
	# 战场回收：敌人死亡为王牌充能
	var enemy_side: int = 1 - f.side
	if (side_ctx[enemy_side].get("cores", []) as Array).has("scavenger_protocol"):
		scavenger_stacks[enemy_side] = mini(scavenger_stacks[enemy_side] + 1, 8)
		for o: F in fighters:
			if o.side == enemy_side and o.is_ace and o.alive:
				_gain_mana(o, 8.0)

func _do_revive(f: F) -> void:
	# 原格被占则找邻近空格
	var cell: int = f.cell
	if occupied.has(cell):
		cell = -1
		for nk: int in Hex.neighbors(f.cell):
			if not occupied.has(nk):
				cell = nk
				break
	if cell < 0:
		return  # 无处复活
	f.alive = true
	f.hp = f.max_hp * 0.25
	f.cell = cell
	occupied[cell] = f.uid
	f.statuses.clear()
	f.revive_at = -1
	_ev({"type": "spawn", "uid": f.uid, "side": f.side, "cell": f.cell, "def_id": f.def_id, "star": f.star, "hp": int(f.hp), "max_hp": int(f.max_hp), "name": f.name, "ace": f.is_ace, "revived": true})

func _gain_mana(f: F, amount: float) -> void:
	if not f.alive or f.max_mana <= 0:
		return
	if f.statuses.has("mana_block"):
		amount *= 1.0 - float(f.statuses["mana_block"].get("power", 50)) / 100.0
	f.mana = minf(f.mana + amount, float(f.max_mana))

func _heal(src: F, tgt: F, amount: float, from_skill: bool) -> float:
	if tgt == null or not tgt.alive or amount <= 0.0:
		return 0.0
	var amp: int = tgt.heal_shield_amp if src == null else src.heal_shield_amp
	var healed: float = amount * float(1000 + amp) / 1000.0
	# 赤焰 4：灼烧降低治疗
	if tgt.statuses.has("burn") and int(tgt.statuses["burn"].get("heal_cut", 0)) > 0:
		healed *= 0.75
	var overheal: float = maxf(0.0, tgt.hp + healed - tgt.max_hp)
	tgt.hp = minf(tgt.max_hp, tgt.hp + healed)
	_ev({"type": "heal", "uid": tgt.uid, "amount": int(healed), "hp": int(tgt.hp)})
	# 潮汐 5：溢出治疗转护盾
	if overheal > 0.0 and _tier(side_traits[tgt.side], "warbands", "tide_pact") >= 3:
		var cap: float = tgt.max_hp * 0.2
		var cur: float = 0.0
		for sh: Dictionary in tgt.shields:
			cur += float(sh["amount"])
		if cur < cap:
			_add_shield(tgt, minf(overheal, cap - cur), 4 * TPS, null)
	elif overheal > 0.0 and from_skill and src != null:
		pass  # 单位技能自带 overheal_shield_pct 在动作里处理
	return healed

func _add_shield(f: F, amount: float, duration: int, src: F) -> void:
	if not f.alive or amount <= 0.0:
		return
	var amp: int = f.heal_shield_amp if src == null else src.heal_shield_amp
	var value: float = amount * float(1000 + amp) / 1000.0
	f.shields.append({"amount": value, "expire": tick + duration})
	_ev({"type": "shield", "uid": f.uid, "amount": int(value)})

func _apply_status(src: F, tgt: F, sid: String, power: int, duration: int, extra: Dictionary = {}) -> void:
	if tgt == null or not tgt.alive:
		return
	# 净化护符：首次被控制免疫
	if (sid == "stun" or sid == "taunt" or sid == "slow") and tgt.specials.has("cleanse_once") and not tgt.cleanse_used:
		tgt.cleanse_used = true
		tgt.statuses["cc_immune"] = {"expire": tick + 2 * TPS}
		return
	if (sid == "stun" or sid == "taunt" or sid == "slow") and tgt.statuses.has("cc_immune"):
		return
	var data: Dictionary = {"expire": tick + duration, "power": power}
	if src != null:
		data["src"] = src.uid
	data.merge(extra)
	# 同状态取更长持续
	if tgt.statuses.has(sid) and int(tgt.statuses[sid].get("expire", 0)) > int(data["expire"]):
		return
	tgt.statuses[sid] = data
	_ev({"type": "status", "uid": tgt.uid, "status": sid, "dur": duration})

func _apply_burn(src: F, tgt: F) -> void:
	# 赤焰羁绊灼烧：2%/4% 最大生命 4 秒
	var t: int = _tier(side_traits[src.side], "warbands", "ember_alliance")
	if t < 1 or tgt == null or not tgt.alive or tgt.side == src.side:
		return
	var pct: float = 0.02 if t == 1 else 0.04
	tgt.statuses["burn"] = {"expire": tick + 4 * TPS, "per_sec": tgt.max_hp * pct / 4.0, "heal_cut": (1 if t >= 2 else 0), "src": src.uid}

func _tick_statuses(f: F) -> void:
	# 护盾到期
	var expired: bool = false
	for i: int in range(f.shields.size() - 1, -1, -1):
		if tick >= int(f.shields[i]["expire"]):
			f.shields.remove_at(i)
			expired = true
	if expired:
		_on_shield_end(f)
	# Buff 到期
	for i: int in range(f.buffs.size() - 1, -1, -1):
		if tick >= int(f.buffs[i]["expire"]):
			f.buffs.remove_at(i)
	# 状态到期与周期效果
	var to_erase: Array = []
	for sid: Variant in f.statuses.keys():
		var st: Dictionary = f.statuses[sid]
		if String(sid) == "burn" and tick % TPS == 0:
			var burner: F = by_uid.get(String(st.get("src", "")), null)
			_deal_damage(null, f, float(st.get("per_sec", 0.0)), "magic", false)
			if burner != null and not f.alive:
				pass
			if not f.alive:
				return
		if tick >= int(st.get("expire", 0)):
			to_erase.append(sid)
	for sid: Variant in to_erase:
		f.statuses.erase(sid)
	# 灼热透镜持续伤（作为 skill_burn 状态处理于命中时）
	# 荒原 4：每 4 秒回复
	if f.warband == "wild_horde" and _tier(side_traits[f.side], "warbands", "wild_horde") >= 2 and tick > 0 and tick % (4 * TPS) == 0:
		_heal(null, f, f.max_hp * 0.015, false)
	# 潮汐 4：团队脉冲（只由每边第一个潮汐单位驱动一次）
	if tick == tide_pulse_next[f.side] and _tier(side_traits[f.side], "warbands", "tide_pact") >= 2:
		tide_pulse_next[f.side] = tick + 7 * TPS
		var low: F = _lowest_ratio(f.side, true)
		if low != null:
			low.statuses.erase("slow")
			low.statuses.erase("armor_shred")
			_heal(null, low, low.max_hp * 0.04, false)

func _lowest_ratio(side: int, ally: bool) -> F:
	var best: F = null
	var best_r: float = 99.0
	for o: F in fighters:
		if not o.alive:
			continue
		if ally and o.side != side:
			continue
		if not ally and o.side == side:
			continue
		var r: float = o.hp / o.max_hp
		if r < best_r or (r == best_r and best != null and o.uid < best.uid):
			best_r = r
			best = o
	return best

func _apply_heat() -> void:
	@warning_ignore("integer_division")
	var level: int = (tick - HEAT_TICK) / TPS + 1
	for f: F in fighters:
		if f.alive:
			_deal_damage(null, f, f.max_hp * 0.02 * float(level), "true", false)

# ---------------------------------------------------------------- 领域与延时效果

func _process_zones() -> void:
	for i: int in range(zones.size() - 1, -1, -1):
		var z: Dictionary = zones[i]
		if tick >= int(z["expire"]):
			zones.remove_at(i)
			continue
		if tick < int(z["next"]):
			continue
		z["next"] = tick + int(z["interval"])
		var src: F = by_uid.get(String(z["src"]), null)
		var center: int = int(z["cell"])
		if bool(z.get("follow_src", false)) and src != null and src.alive:
			center = src.cell
		var hits: int = 0
		for f: F in fighters:
			if not f.alive or f.side == int(z["side"]):
				continue
			if Hex.distance(f.cell, center) <= int(z["radius"]):
				_deal_damage(src, f, float(z["value"]), String(z["dtype"]), false)
				hits += 1
				if String(z.get("zstatus", "")) != "" and f.alive:
					_apply_status(src, f, String(z["zstatus"]), int(z.get("zpower", 0)), int(z["interval"]) + 4)
		# 炎狱军团长：每命中叠减伤
		if hits > 0 and int(z.get("self_dr_per_hit", 0)) > 0 and src != null and src.alive:
			var cur: int = int(src.statuses.get("damage_reduction", {}).get("power", 0))
			var add: int = mini(cur + int(z["self_dr_per_hit"]) * hits, int(z.get("self_dr_cap", 28)))
			src.statuses["damage_reduction"] = {"expire": int(z["expire"]), "power": add}

func _process_delayed() -> void:
	for i: int in range(delayed.size() - 1, -1, -1):
		var d: Dictionary = delayed[i]
		if tick < int(d["at"]):
			continue
		delayed.remove_at(i)
		var src: F = by_uid.get(String(d.get("src", "")), null)
		match String(d["type"]):
			"nova":
				if src != null:
					for f: F in fighters:
						if f.alive and f.side != int(d["side"]) and Hex.distance(f.cell, int(d["cell"])) <= int(d["radius"]):
							_deal_damage(src, f, float(d["value"]), String(d["dtype"]), false)
							_apply_skill_on_hit(src, f)
			"spark_mine":
				if src != null and src.alive:
					var near: F = _nearest_enemy(src)
					if near != null and Hex.distance(src.cell, near.cell) <= 2:
						_deal_damage(src, near, 120.0, "magic", false)
						for nk: int in Hex.neighbors(near.cell):
							if occupied.has(nk):
								var adj: F = by_uid[occupied[nk]]
								if adj.alive and adj.side != src.side:
									_deal_damage(src, adj, 120.0, "magic", false)
			"periodic_heal":
				if src != null and src.alive:
					_heal(src, src, 90.0, false)
					var low: F = null
					var low_hp: float = 1e18
					for nk2: int in Hex.neighbors(src.cell):
						if occupied.has(nk2):
							var adj2: F = by_uid[occupied[nk2]]
							if adj2.alive and adj2.side == src.side and adj2.hp < low_hp:
								low_hp = adj2.hp
								low = adj2
					if low != null:
						_heal(src, low, 90.0, false)
					delayed.append({"at": tick + 6 * TPS, "type": "periodic_heal", "src": src.uid})
			"echo":
				if src != null and src.alive:
					_run_actions(src, float(d["pct"]) / 100.0)
			"regen":
				if src != null and src.alive:
					_heal(null, src, float(d["value"]), false)
			"burn_tick":
				var victim: F = by_uid.get(String(d.get("victim", "")), null)
				if victim != null and victim.alive:
					_deal_damage(src, victim, float(d["value"]), "magic", false)

# ---------------------------------------------------------------- 技能执行

func _execute_skill(f: F) -> void:
	f.cast_count += 1
	# 时序齿轮：施法后攻速层数
	if f.specials.has("cast_haste"):
		var stacks: int = 0
		for b: Dictionary in f.buffs:
			if bool(b.get("chrono", false)):
				stacks += 1
		if stacks < 5:
			f.buffs.append({"stat": "as_pct", "amount": 80, "expire": tick + 60 * TPS, "chrono": true})
	# 法力棱镜：首次施法返还
	if f.specials.has("first_cast_refund") and not f.cast_refund_used:
		f.cast_refund_used = true
		_gain_mana(f, 20.0)
	_run_actions(f, 1.0)
	# 首次施法回声（星辉 5 / 奥术回声）
	if f.first_cast_echo > 0 and not f.echo_used:
		f.echo_used = true
		delayed.append({"at": tick + 6, "type": "echo", "src": f.uid, "pct": f.first_cast_echo})

## 依次执行技能动作。scale: 回声时数值缩放。
func _run_actions(f: F, scale: float) -> void:
	var picked: F = null
	var star_i: int = f.star - 1
	var sp_mult: float = (100.0 + _eff_sp(f)) / 100.0 * scale
	for act: Dictionary in f.skill.get("actions", []):
		if not f.alive:
			return
		var atype: String = String(act["type"])
		var targets: Array = _select(f, String(act.get("target", "self")), act, picked, star_i)
		match atype:
			"jump", "charge", "dash_behind":
				if targets.is_empty():
					continue
				picked = targets[0]
				if atype == "charge":
					var v: float = _act_value(act, star_i, f) * sp_mult
					for e: F in _enemies_between(f, picked):
						_deal_damage(f, e, v, String(act.get("dtype", "magic")), false)
						_apply_skill_on_hit(f, e)
					_deal_damage(f, picked, v, String(act.get("dtype", "magic")), false)
					_apply_skill_on_hit(f, picked)
				_move_to_melee(f, picked, atype == "dash_behind")
			"shield":
				for t: F in targets:
					_add_shield(t, _act_value(act, star_i, f) * sp_mult, int(act.get("duration_ticks", 80)), f)
			"status":
				for t: F in targets:
					var power: int = int(act.get("power", 0))
					if act.has("powers"):
						power = int((act["powers"] as Array)[star_i])
					var dur: int = int((act.get("durations", [60, 60, 60]) as Array)[star_i])
					var extra: Dictionary = {}
					if act.has("on_death_mana"):
						extra["on_death_mana"] = int(act["on_death_mana"])
					_apply_status(f, t, String(act["status"]), power, dur, extra)
			"buff":
				for t: F in targets:
					t.buffs.append({"stat": String(act["stat"]), "amount": int(float((act["values"] as Array)[star_i]) * scale), "expire": tick + int(act.get("duration_ticks", 80))})
			"mana":
				for t: F in targets:
					_gain_mana(t, float((act["values"] as Array)[star_i]) * scale)
			"heal":
				for t: F in targets:
					var amount: float = _act_value(act, star_i, f) * sp_mult
					if int(act.get("dispel", 0)) > 0:
						t.statuses.erase("slow")
						t.statuses.erase("armor_shred")
						t.statuses.erase("stun")
					var overheal: float = maxf(0.0, t.hp + amount - t.max_hp)
					_heal(f, t, amount, true)
					if act.has("overheal_shield_pct") and overheal > 0.0:
						_add_shield(t, overheal * float(act["overheal_shield_pct"]) / 100.0, 4 * TPS, f)
					if act.has("regen_pct"):
						var total: float = t.max_hp * float(act["regen_pct"]) / 100.0
						@warning_ignore("integer_division")
						var ticks_n: int = int(act.get("regen_ticks", 80)) / TPS
						for s: int in ticks_n:
							delayed.append({"at": tick + (s + 1) * TPS, "type": "regen", "src": t.uid, "value": total / float(ticks_n)})
			"pull":
				for t: F in targets:
					_pull_push(f, t, -int(act.get("cells", 1)))
			"push":
				for t: F in targets:
					_pull_push(f, t, int(act.get("cells", 1)))
			"delayed_nova":
				delayed.append({"at": tick + int(act.get("delay_ticks", 60)), "type": "nova", "src": f.uid, "side": f.side, "cell": f.cell, "radius": 1, "value": _act_value(act, star_i, f) * sp_mult, "dtype": String(act.get("dtype", "magic"))})
			"zone":
				var zcell: int = f.cell
				if String(act.get("target", "")) == "densest_enemy_1":
					var dc: F = _densest_enemy(f)
					if dc != null:
						zcell = dc.cell
				zones.append({
					"cell": zcell, "radius": 1, "side": f.side, "src": f.uid,
					"dtype": String(act.get("dtype", "magic")), "value": _act_value(act, star_i, f) * sp_mult,
					"interval": int(act.get("interval_ticks", 20)), "expire": tick + int(act.get("duration_ticks", 80)),
					"next": tick + 1, "zstatus": String(act.get("zone_status", "")), "zpower": int(act.get("zone_power", 0)),
					"self_dr_per_hit": int(act.get("self_dr_per_hit", 0)), "self_dr_cap": int(act.get("self_dr_cap", 28)),
					"follow_src": String(act.get("target", "")) == "self_zone",
				})
			"damage":
				_do_damage_action(f, act, targets, star_i, sp_mult)

## 伤害动作：处决/已损增伤/额外魔法/自疗/击杀重铸/弹射/溅射。
func _do_damage_action(f: F, act: Dictionary, targets: Array, star_i: int, sp_mult: float) -> void:
	var base: float = _act_value(act, star_i, f) * sp_mult
	var repeat: int = int(act.get("repeat", 1))
	for r: int in repeat:
		for tv: Variant in targets:
			var t: F = tv
			if not t.alive or not f.alive:
				continue
			var dmg: float = base
			if act.has("execute_below") and t.hp < t.max_hp * float(act["execute_below"]) / 100.0:
				dmg *= 1.0 + float(act.get("execute_bonus", 50)) / 100.0
			if act.has("missing_hp_amp"):
				var missing_pct: float = (1.0 - f.hp / f.max_hp) * 100.0
				dmg *= 1.0 + missing_pct * float(act["missing_hp_amp"]) / 10000.0
			var dealt: float = _deal_damage(f, t, dmg, String(act.get("dtype", "phys")), false)
			_apply_skill_on_hit(f, t)
			if act.has("extra_magic") and t.alive:
				_deal_damage(f, t, float(act["extra_magic"]) * sp_mult, "magic", false)
			if act.has("self_heal_pct"):
				var pct_v: float = float((act["self_heal_pct"] as Array)[star_i]) if act["self_heal_pct"] is Array else float(act["self_heal_pct"])
				_heal(f, f, dealt * pct_v / 100.0, false)
			if act.has("recast_on_kill_pct") and not t.alive:
				var next_t: F = _lowest_ratio(f.side, false)
				if next_t != null:
					_deal_damage(f, next_t, dmg * float(act["recast_on_kill_pct"]) / 100.0, String(act.get("dtype", "phys")), false)
					_apply_skill_on_hit(f, next_t)
			if act.has("bounce"):
				var bounce_n: int = int((act["bounce"] as Array)[star_i])
				var bounced: Array = [t.uid]
				var cur_from: F = t
				for bi: int in bounce_n:
					var nxt: F = _nearest_enemy_excluding(cur_from, bounced, f.side)
					if nxt == null:
						break
					bounced.append(nxt.uid)
					_deal_damage(f, nxt, base * float(act.get("bounce_pct", 70)) / 100.0, String(act.get("dtype", "magic")), false)
					_apply_skill_on_hit(f, nxt)
					cur_from = nxt
			if act.has("splash_pct") and targets.size() == 1:
				for nk: int in Hex.neighbors(t.cell):
					if occupied.has(nk):
						var adj: F = by_uid[occupied[nk]]
						if adj.alive and adj.side != f.side:
							_deal_damage(f, adj, base * float(act["splash_pct"]) / 100.0, String(act.get("dtype", "magic")), false)
							_apply_skill_on_hit(f, adj)

## 技能命中附带效果：赤焰灼烧与灼热透镜。
func _apply_skill_on_hit(f: F, t: F) -> void:
	if f == null or t == null or not t.alive or t.side == f.side:
		return
	_apply_burn(f, t)
	if f.specials.has("skill_burn") and not t.statuses.has("item_burn"):
		t.statuses["item_burn"] = {"expire": tick + 4 * TPS}
		for s: int in 4:
			delayed.append({"at": tick + (s + 1) * TPS, "type": "burn_tick", "src": f.uid, "victim": t.uid, "value": 22.5})

func _act_value(act: Dictionary, star_i: int, f: F) -> float:
	if act.has("ad_pct"):
		return _eff_ad(f) * float((act["ad_pct"] as Array)[star_i]) / 1000.0
	if act.has("values"):
		return float((act["values"] as Array)[star_i])
	return 0.0

## 移动到目标近身（behind=背后：靠近对方深处的邻格）。
func _move_to_melee(f: F, tgt: F, behind: bool) -> void:
	var cand: Array = []
	for nk: int in Hex.neighbors(tgt.cell):
		if not occupied.has(nk):
			cand.append(nk)
	if cand.is_empty():
		return
	cand.sort()
	var pick: int = int(cand[0])
	if behind:
		# 背后 = 比目标更深入敌方的那侧：side 0 取最小行，side 1 取最大行
		var best_row: int = 99 if f.side == 0 else -1
		for k: Variant in cand:
			var r: int = Hex.row_of(int(k))
			if (f.side == 0 and r < best_row) or (f.side == 1 and r > best_row):
				best_row = r
				pick = int(k)
	else:
		var best_d: int = 999
		for k: Variant in cand:
			var d: int = Hex.distance(f.cell, int(k))
			if d < best_d:
				best_d = d
				pick = int(k)
	_relocate(f, pick)
	f.target_uid = tgt.uid

func _enemies_between(f: F, tgt: F) -> Array:
	var result: Array = []
	var total: int = Hex.distance(f.cell, tgt.cell)
	for o: F in fighters:
		if not o.alive or o.side == f.side or o == tgt:
			continue
		if Hex.distance(f.cell, o.cell) + Hex.distance(o.cell, tgt.cell) == total:
			result.append(o)
	return result

## cells>0 推离施法者，cells<0 拉向施法者。
func _pull_push(f: F, t: F, cells: int) -> void:
	if not t.alive or cells == 0:
		return
	var dir: int = signi(cells)
	var steps: int = absi(cells)
	for s: int in steps:
		var best_k: int = -1
		var cur_d: int = Hex.distance(f.cell, t.cell)
		for nk: int in Hex.neighbors(t.cell):
			if occupied.has(nk):
				continue
			var nd: int = Hex.distance(f.cell, nk)
			if dir > 0 and nd > cur_d:
				best_k = nk
				break
			elif dir < 0 and nd < cur_d:
				best_k = nk
				break
		if best_k < 0:
			return
		_relocate(t, best_k)

func _nearest_enemy_excluding(from: F, exclude: Array, my_side: int) -> F:
	var best: F = null
	var best_d: int = 999
	for o: F in fighters:
		if not o.alive or o.side == my_side or exclude.has(o.uid) or o.statuses.has("untargetable"):
			continue
		var d: int = Hex.distance(from.cell, o.cell)
		if d < best_d or (d == best_d and best != null and o.uid < best.uid):
			best_d = d
			best = o
	return best

## 敌方密集度最高的单位（1 格内敌人数最多）。
func _densest_enemy(f: F) -> F:
	var best: F = null
	var best_n: int = -1
	for o: F in fighters:
		if not o.alive or o.side == f.side:
			continue
		var n: int = 0
		for e: F in fighters:
			if e.alive and e.side != f.side and Hex.distance(o.cell, e.cell) <= 1:
				n += 1
		if n > best_n or (n == best_n and best != null and o.uid < best.uid):
			best_n = n
			best = o
	return best

# ---------------------------------------------------------------- 目标选择器

func _select(f: F, sel: String, act: Dictionary, picked: F, star_i: int) -> Array:
	var enemies: Array = []
	var allies: Array = []
	for o: F in fighters:
		if not o.alive:
			continue
		if o.side == f.side:
			allies.append(o)
		elif not o.statuses.has("untargetable"):
			enemies.append(o)
	match sel:
		"self":
			return [f]
		"target":
			var t: F = _get_target(f)
			return [t] if t != null else []
		"picked":
			return [picked] if picked != null and picked.alive else []
		"adjacent_enemies", "around_self_1":
			return enemies.filter(func(e: F) -> bool: return Hex.distance(f.cell, e.cell) <= 1)
		"around_self_3":
			return enemies.filter(func(e: F) -> bool: return Hex.distance(f.cell, e.cell) <= 3)
		"around_target_1":
			var t2: F = _get_target(f)
			if t2 == null:
				return []
			var out: Array = enemies.filter(func(e: F) -> bool: return Hex.distance(t2.cell, e.cell) <= 1 and e != t2)
			out.push_front(t2)
			return out
		"around_picked_1":
			if picked == null:
				return []
			return enemies.filter(func(e: F) -> bool: return e != picked and Hex.distance(picked.cell, e.cell) <= 1)
		"line_to_target":
			var t3: F = _get_target(f)
			if t3 == null:
				return []
			var line: Array = _enemies_between(f, t3)
			line.push_front(t3)
			return line
		"line_to_farthest":
			var far: F = _farthest_enemy(f, enemies)
			if far == null:
				return []
			var line2: Array = _enemies_between(f, far)
			line2.push_front(far)
			return line2
		"farthest_enemy":
			var far2: F = _farthest_enemy(f, enemies)
			return [far2] if far2 != null else []
		"lowest_ratio_ally":
			var la: F = _lowest_of(allies, func(x: F) -> float: return x.hp / x.max_hp)
			return [la] if la != null else []
		"lowest_hp_ally":
			var lh: F = _lowest_of(allies, func(x: F) -> float: return x.hp)
			return [lh] if lh != null else []
		"lowest_ratio_enemy":
			var le: F = _lowest_of(enemies, func(x: F) -> float: return x.hp / x.max_hp)
			return [le] if le != null else []
		"lowest_ratio_enemy_2":
			var near2: Array = enemies.filter(func(e: F) -> bool: return Hex.distance(f.cell, e.cell) <= 2)
			if near2.is_empty():
				near2 = enemies
			var le2: F = _lowest_of(near2, func(x: F) -> float: return x.hp / x.max_hp)
			return [le2] if le2 != null else []
		"nearest_allies_2":
			var others: Array = allies.filter(func(a: F) -> bool: return a != f)
			others.sort_custom(func(x: F, y: F) -> bool:
				var dx: int = Hex.distance(f.cell, x.cell)
				var dy: int = Hex.distance(f.cell, y.cell)
				return dx < dy if dx != dy else x.uid < y.uid)
			return others.slice(0, 2)
		"lowest_mana_allies_2":
			var pool2: Array = allies.filter(func(a: F) -> bool: return a.max_mana > 0)
			pool2.sort_custom(func(x: F, y: F) -> bool:
				return x.mana < y.mana if x.mana != y.mana else x.uid < y.uid)
			return pool2.slice(0, 2)
		"densest_enemy_1":
			var dc: F = _densest_enemy(f)
			return [dc] if dc != null else []
		"n_enemies":
			var n: int = int((act.get("counts", [4, 5, 8]) as Array)[star_i])
			var sorted_e: Array = enemies.duplicate()
			sorted_e.sort_custom(func(x: F, y: F) -> bool:
				var dx: int = Hex.distance(f.cell, x.cell)
				var dy: int = Hex.distance(f.cell, y.cell)
				return dx < dy if dx != dy else x.uid < y.uid)
			return sorted_e.slice(0, n)
		"highest_ad_enemy":
			var ha: F = _highest_of(enemies, func(x: F) -> float: return x.ad)
			return [ha] if ha != null else []
		"highest_sp_enemy":
			var hs: F = _highest_of(enemies, func(x: F) -> float: return x.sp + x.mana)
			return [hs] if hs != null else []
		"self_zone":
			return []
	return []

func _farthest_enemy(f: F, enemies: Array) -> F:
	var best: F = null
	var best_d: int = -1
	for o: Variant in enemies:
		var e: F = o
		var d: int = Hex.distance(f.cell, e.cell)
		if d > best_d or (d == best_d and best != null and e.uid < best.uid):
			best_d = d
			best = e
	return best

func _lowest_of(arr: Array, keyf: Callable) -> F:
	var best: F = null
	var best_v: float = 1e18
	for o: Variant in arr:
		var e: F = o
		var v: float = keyf.call(e)
		if v < best_v or (v == best_v and best != null and e.uid < best.uid):
			best_v = v
			best = e
	return best

func _highest_of(arr: Array, keyf: Callable) -> F:
	var best: F = null
	var best_v: float = -1e18
	for o: Variant in arr:
		var e: F = o
		var v: float = keyf.call(e)
		if v > best_v or (v == best_v and best != null and e.uid < best.uid):
			best_v = v
			best = e
	return best
