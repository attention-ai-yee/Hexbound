class_name MatchController
extends RefCounted
## 比赛控制器：回合状态机、玩家命令、经济、商店、合成、配对与结算。
## 领域层入口，不依赖场景与帧率；所有随机来自 DeterministicRng。

enum Phase { CONTRACT, PREPARATION, COMBAT, RESULT, GAME_OVER }

var registry: Node = null
var rules: Dictionary = {}
var match_seed: int = 0
var round_index: int = 0
var phase: int = Phase.CONTRACT
var players: Array[PlayerState] = []
var pool: SharedUnitPool = null
var rng_shop: DeterministicRng = null
var rng_match: DeterministicRng = null
var rng_choice: DeterministicRng = null
var _next_uid: int = 1

var pairing_history: Array = []          # 每回合 Array[[pid_a, pid_b]]，幽灵为 [pid, -ghost_owner-1]
var current_pairings: Array = []
var contract_options: Dictionary = {}    # pid -> Array[contract_id]
var core_options: Dictionary = {}        # pid -> Array[core_id]
var core_reroll_used: Dictionary = {}
var item_options: Dictionary = {}        # pid -> Array[item_id]
var last_results: Dictionary = {}        # pid -> {"win": bool, "dmg": int, "ghost": bool}
var emergency_item_done: Dictionary = {} # pid -> true 应急补给已触发
var final_duel_item_done: bool = false
var battle_reports: Array = []           # 本回合战报（供 UI 展示）
var rankings: Array = []                 # 结算名次 [pid...] 第一名在前

func _err(code: String) -> Dictionary:
	return {"ok": false, "error": code}

func _ok(data: Dictionary = {}) -> Dictionary:
	var r: Dictionary = {"ok": true}
	r.merge(data)
	return r

# ---------------------------------------------------------------- 初始化

func start_match(p_registry: Node, seed_value: int, human_name: String) -> void:
	registry = p_registry
	rules = registry.rules
	match_seed = seed_value
	var root_rng := DeterministicRng.new(seed_value)
	rng_shop = root_rng.fork_stream(1)
	rng_match = root_rng.fork_stream(2)
	rng_choice = root_rng.fork_stream(3)
	round_index = 0
	phase = Phase.CONTRACT
	_next_uid = 1
	pairing_history.clear()
	rankings.clear()

	pool = SharedUnitPool.new()
	pool.setup(registry.units, rules["pool_counts"])

	var bot_names: Array[String] = ["铁手·康拉德", "疾风·薇拉", "星语·墨林", "烬心·萨莎", "潮痕·奥登"]
	var personalities: Array[String] = ["balanced", "fast_level", "reroll", "trait_loyal", "adaptive"]
	players.clear()
	for i: int in int(rules["player_count"]):
		var is_human: bool = i == 0
		var p := PlayerState.new(i, human_name if is_human else bot_names[i - 1], is_human)
		p.health = int(rules["starting_health"])
		p.gold = int(rules["starting_gold"])
		p.level = int(rules["starting_level"])
		p.reforge_charges = int(rules["starting_reforge_charges"])
		if not is_human:
			p.personality = personalities[i - 1]
		players.append(p)

	# 赛前契约三选一
	contract_options.clear()
	for p: PlayerState in players:
		var ids: Array = []
		for c: Dictionary in registry.contracts:
			ids.append(c["id"])
		rng_choice.shuffle_array(ids)
		contract_options[p.player_id] = ids.slice(0, 3)

func gen_uid(prefix: String) -> String:
	var uid: String = "%s%05d" % [prefix, _next_uid]
	_next_uid += 1
	return uid

# ---------------------------------------------------------------- 契约

func select_contract(pid: int, contract_id: String) -> Dictionary:
	if phase != Phase.CONTRACT:
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	if p.contract_id != "":
		return _err("CHOICE_ALREADY_MADE")
	if not (contract_options[pid] as Array).has(contract_id):
		return _err("INVALID_CHOICE")
	var cdef: Dictionary = {}
	for c: Dictionary in registry.contracts:
		if c["id"] == contract_id:
			cdef = c
			break
	p.contract_id = contract_id
	# 发放随机 1 费同战团单位
	var candidates: Array[String] = registry.units_of_warband(cdef["warband_id"], 1)
	candidates.sort()
	var avail: Array[String] = []
	for def_id: String in candidates:
		if pool.remaining(def_id) > 0:
			avail.append(def_id)
	if not avail.is_empty():
		var def_id: String = avail[rng_choice.randi_range_ex(avail.size())]
		pool.take(def_id)
		_grant_unit(p, def_id)
	return _ok()

func all_contracts_selected() -> bool:
	for p: PlayerState in players:
		if p.contract_id == "":
			return false
	return true

func _grant_unit(p: PlayerState, def_id: String) -> String:
	var uid: String = gen_uid("u")
	var inst := UnitInstance.new(uid, def_id, 1)
	p.units[uid] = inst
	var slot: int = p.bench_free_slot()
	if slot >= 0:
		p.bench[slot] = uid
	else:
		# 备战席满：直接放棋盘空格（极端情况），否则退回卡池
		var cell: int = _first_free_deploy_cell(p)
		if cell >= 0 and p.board_count() < p.level:
			p.board[cell] = uid
		else:
			p.units.erase(uid)
			pool.give_back(def_id)
			return ""
	_try_merge(p, def_id)
	return uid

func _first_free_deploy_cell(p: PlayerState) -> int:
	for row: int in [4, 5, 6]:
		for col: int in Hex.COLS:
			var k: int = Hex.key(col, row)
			if not p.board.has(k):
				return k
	return -1

# ---------------------------------------------------------------- 回合开始与收入

func begin_round() -> void:
	round_index += 1
	phase = Phase.PREPARATION
	battle_reports.clear()
	for p: PlayerState in players:
		if p.eliminated:
			continue
		p.paid_rerolls_this_round = 0
		p.moved_units_this_round.clear()
		p.directive_id = ""
		_apply_income(p)
		_gain_xp(p, int(rules["passive_xp_per_round"]))
		# 契约到期返还金币
		if round_index == 5 and p.contract_id != "":
			p.gold = mini(p.gold + 2, int(rules["gold_cap"]))
		# 免费商店轮换（锁定则保留并解锁）
		if p.shop_locked:
			p.shop_locked = false
		else:
			_reroll_shop_internal(p)
	_setup_round_choices()
	# 对局日志：回合开始时全员快照
	var log_parts: Array[String] = []
	for p: PlayerState in players:
		if not p.eliminated:
			log_parts.append("%s HP%d 金%d Lv%d" % [p.display_name, p.health, p.gold, p.level])
	MatchLog.log_event("回合%d" % round_index, "开始 | " + " / ".join(log_parts))

func _apply_income(p: PlayerState) -> void:
	if round_index == 1:
		return  # 首回合使用初始金币
	var last: Dictionary = last_results.get(p.player_id, {})
	var income: int = int(rules["base_income"])
	if p.income_penalty_rounds > 0:
		income -= 1
		p.income_penalty_rounds -= 1
	# 利息
	var cap: int = int(rules["default_interest_cap"])
	if p.cores.has("reserve_interest"):
		cap = 4
	@warning_ignore("integer_division")
	income += mini(cap, p.gold / 10)
	# 连胜/连败
	var streak: int = maxi(p.win_streak, p.loss_streak)
	var bonus: int = 0
	for tier: Array in rules["streak_bonus"]:
		if streak >= int(tier[0]) and streak <= int(tier[1]):
			bonus = int(tier[2])
	if p.cores.has("momentum_bank") and p.win_streak >= 6:
		bonus += 1
	income += bonus
	# 上一战胜利奖励
	if bool(last.get("win", false)):
		income += int(rules["win_gold"])
	p.gold = mini(p.gold + income, int(rules["gold_cap"]))
	# 败局保险
	if p.cores.has("loss_insurance"):
		for mark: int in [3, 5, 7]:
			if p.loss_streak >= mark and not p.loss_insurance_paid.has(mark):
				p.loss_insurance_paid[mark] = true
				p.gold = mini(p.gold + 2, int(rules["gold_cap"]))

func _gain_xp(p: PlayerState, amount: int) -> void:
	var table: Dictionary = rules["xp_table"]
	if p.level >= int(rules["max_level"]):
		return
	p.xp += amount
	while p.level < int(rules["max_level"]):
		var need: int = int(table.get(str(p.level), 999))
		if p.xp >= need:
			p.xp -= need
			p.level += 1
		else:
			break
	if p.level >= int(rules["max_level"]):
		p.xp = 0

func _setup_round_choices() -> void:
	core_options.clear()
	core_reroll_used.clear()
	# 保留上一回合结算时授予但尚未选择的应急/决战补给；仅清理已淘汰玩家的遗留项
	for pid: Variant in item_options.keys():
		if players[int(pid)].eliminated:
			item_options.erase(pid)
	var core_rounds: Array = rules["core_rounds"]
	var item_rounds: Array = rules["item_rounds"]
	for p: PlayerState in players:
		if p.eliminated:
			continue
		if core_rounds.has(round_index):
			core_options[p.player_id] = _roll_core_options(p)
		if item_rounds.has(round_index) and not item_options.has(p.player_id):
			item_options[p.player_id] = _roll_item_options(p, false)

func _roll_core_options(p: PlayerState) -> Array:
	var candidates: Array = []
	for cid: String in registry.core_ids:
		if not p.cores.has(cid):
			candidates.append(cid)
	rng_choice.shuffle_array(candidates)
	return candidates.slice(0, 3)

func _roll_item_options(p: PlayerState, defensive_only: bool) -> Array:
	var candidates: Array = []
	for iid: String in registry.item_ids:
		if defensive_only:
			var cat: String = registry.items[iid]["cat"]
			if cat != "防御" and cat != "团队":
				continue
		candidates.append(iid)
	rng_choice.shuffle_array(candidates)
	return candidates.slice(0, 3)

func reroll_core_options(pid: int) -> Dictionary:
	if not core_options.has(pid):
		return _err("INVALID_PHASE")
	if core_reroll_used.get(pid, false):
		return _err("CHOICE_ALREADY_MADE")
	core_reroll_used[pid] = true
	core_options[pid] = _roll_core_options(players[pid])
	return _ok()

func select_core(pid: int, core_id: String) -> Dictionary:
	if not core_options.has(pid):
		return _err("INVALID_PHASE")
	if not (core_options[pid] as Array).has(core_id):
		return _err("INVALID_CHOICE")
	var p: PlayerState = players[pid]
	p.cores.append(core_id)
	core_options.erase(pid)
	if core_id == "reserve_interest":
		p.income_penalty_rounds = 2
	elif core_id == "reforge_master":
		p.reforge_charges += 2
	return _ok()

func select_item(pid: int, item_id: String) -> Dictionary:
	if not item_options.has(pid):
		return _err("INVALID_PHASE")
	if not (item_options[pid] as Array).has(item_id):
		return _err("INVALID_CHOICE")
	var p: PlayerState = players[pid]
	var item_uid: String = gen_uid("i")
	p.item_bag[item_uid] = item_id
	item_options.erase(pid)
	return _ok({"item_uid": item_uid})

func has_pending_choice(pid: int) -> bool:
	return core_options.has(pid) or item_options.has(pid)

# ---------------------------------------------------------------- 商店

## 经济操作（买卖/刷新/经验/装备）在备战与战斗回放期均可用：
## 战斗结果已预先模拟，这些操作不影响本回合战况；但场上棋子不可操作。
func _econ_phase_ok() -> bool:
	return phase == Phase.PREPARATION or phase == Phase.COMBAT or phase == Phase.RESULT

func _shop_return_unsold(p: PlayerState) -> void:
	for i: int in p.shop.size():
		if p.shop[i] != "":
			pool.give_back(p.shop[i])
			p.shop[i] = ""

func _reroll_shop_internal(p: PlayerState) -> void:
	_shop_return_unsold(p)
	var odds: Array = rules["shop_odds"][str(p.level)]
	for i: int in int(rules["shop_size"]):
		var tier_idx: int = rng_shop.pick_weighted(odds)
		var def_id: String = _draw_from_tier(tier_idx + 1)
		if def_id == "":
			# 该档位无库存：从有库存的档位顺延
			for alt: int in [1, 2, 3, 4, 5]:
				def_id = _draw_from_tier(alt)
				if def_id != "":
					break
		if def_id != "":
			pool.take(def_id)
			p.shop[i] = def_id

func _draw_from_tier(cost: int) -> String:
	var stock: Dictionary = pool.stock_of_cost(cost, registry.units)
	if stock.is_empty():
		return ""
	var ids: Array = stock.keys()
	ids.sort()
	var weights: Array = []
	for id: String in ids:
		weights.append(stock[id])
	var idx: int = rng_shop.pick_weighted(weights)
	return ids[idx] if idx >= 0 else ""

func reroll_shop(pid: int) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	var cost: int = int(rules["manual_reroll_cost"])
	if p.cores.has("shop_patron") and p.paid_rerolls_this_round == 0:
		cost = 1
	if p.gold < cost:
		return _err("NOT_ENOUGH_GOLD")
	p.gold -= cost
	p.paid_rerolls_this_round += 1
	_reroll_shop_internal(p)
	if pid == 0:
		MatchLog.log_event("刷新", "-%d金 剩%d金" % [cost, p.gold])
	return _ok()

func toggle_shop_lock(pid: int) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	p.shop_locked = not p.shop_locked
	return _ok({"locked": p.shop_locked})

func buy_xp(pid: int) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	if p.level >= int(rules["max_level"]):
		return _err("MAX_LEVEL")
	if p.gold < int(rules["buy_xp_cost"]):
		return _err("NOT_ENOUGH_GOLD")
	p.gold -= int(rules["buy_xp_cost"])
	_gain_xp(p, int(rules["buy_xp_amount"]))
	if pid == 0:
		MatchLog.log_event("买经验", "-%d金 剩%d金 Lv%d XP%d" % [int(rules["buy_xp_cost"]), p.gold, p.level, p.xp])
	return _ok()

func buy_unit(pid: int, slot: int) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	if slot < 0 or slot >= p.shop.size() or p.shop[slot] == "":
		return _err("SHOP_SLOT_EMPTY")
	var def_id: String = p.shop[slot]
	var cost: int = int(registry.units[def_id]["cost"])
	if p.gold < cost:
		return _err("NOT_ENOUGH_GOLD")
	var free_slot: int = p.bench_free_slot()
	var will_merge: bool = p.count_same(def_id, 1).size() >= 2
	if free_slot < 0 and not will_merge:
		return _err("BENCH_FULL")
	p.gold -= cost
	p.shop[slot] = ""
	var uid: String = gen_uid("u")
	var inst := UnitInstance.new(uid, def_id, 1)
	p.units[uid] = inst
	if free_slot >= 0:
		p.bench[free_slot] = uid
	_try_merge(p, def_id)
	# 无空位且合成未发生的兜底（理论上不会出现）
	if free_slot < 0 and p.units.has(uid) and p.find_unit_slot(uid)["where"] == "none":
		p.units.erase(uid)
		pool.give_back(def_id)
		p.gold += cost
		return _err("BENCH_FULL")
	if pid == 0:
		MatchLog.log_event("购买", "%s -%d金 剩%d金" % [String(registry.units[def_id]["name"]), cost, p.gold])
	return _ok({"uid": uid})

func sell_unit(pid: int, uid: String) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	if not p.units.has(uid):
		return _err("UNIT_NOT_FOUND")
	# 战斗期不可出售场上棋子
	if phase != Phase.PREPARATION and p.find_unit_slot(uid)["where"] == "board":
		return _err("UNIT_IN_BATTLE")
	var inst: UnitInstance = p.units[uid]
	var cost: int = int(registry.units[inst.def_id]["cost"])
	var price: int = cost
	var cards: int = 1
	if inst.star == 2:
		price = maxi(3, 3 * cost - 1)
		cards = 3
	elif inst.star == 3:
		price = maxi(9, 9 * cost - 4)
		cards = 9
	# 装备回包
	for iu: String in inst.item_uids:
		pass  # item_bag 中记录保留，仅解除绑定
	inst.item_uids.clear()
	if p.ace_unit_uid == uid:
		p.ace_unit_uid = ""
	var slot: Dictionary = p.find_unit_slot(uid)
	if slot["where"] == "board":
		p.board.erase(slot["key"])
	elif slot["where"] == "bench":
		p.bench[slot["key"]] = ""
	p.units.erase(uid)
	pool.give_back(inst.def_id, cards)
	p.gold = mini(p.gold + price, int(rules["gold_cap"]))
	if pid == 0:
		MatchLog.log_event("出售", "%s %d★ +%d金 剩%d金" % [String(registry.units[inst.def_id]["name"]), inst.star, price, p.gold])
	return _ok()

# ---------------------------------------------------------------- 合成（T13）

func _try_merge(p: PlayerState, def_id: String) -> void:
	# 注意：战斗期买入第 3 张同名牌触发合成时，会吸收场上同名棋子（UNIT_IN_BATTLE 的合成例外，
	# 自走棋惯例）；战斗结果不受影响，因开打前已冻结 last_board_snapshot。
	for star: int in [1, 2]:
		var same: Array[String] = p.count_same(def_id, star)
		if same.size() >= 3:
			var keep: String = _pick_keep(p, same)
			var absorbed: Array[String] = []
			for uid: String in same:
				if uid != keep and absorbed.size() < 2:
					absorbed.append(uid)
			var keep_inst: UnitInstance = p.units[keep]
			for uid: String in absorbed:
				var inst: UnitInstance = p.units[uid]
				# 装备转移（按 UID 顺序，超过 3 件回装备栏）
				for iu: String in inst.item_uids:
					if keep_inst.item_uids.size() < int(rules["max_items_per_unit"]) and not _has_same_item(p, keep_inst, iu):
						keep_inst.item_uids.append(iu)
				if p.ace_unit_uid == uid:
					p.ace_unit_uid = keep
				var slot: Dictionary = p.find_unit_slot(uid)
				if slot["where"] == "board":
					p.board.erase(slot["key"])
				elif slot["where"] == "bench":
					p.bench[slot["key"]] = ""
				p.units.erase(uid)
			keep_inst.star += 1
			if p.player_id == 0:
				MatchLog.log_event("升星", "%s 升至 %d★" % [String(registry.units[def_id]["name"]), keep_inst.star])
			_try_merge(p, def_id)  # 级联合成
			return

func _has_same_item(p: PlayerState, inst: UnitInstance, item_uid: String) -> bool:
	var def_id: String = p.item_bag.get(item_uid, "")
	for iu: String in inst.item_uids:
		if p.item_bag.get(iu, "") == def_id:
			return true
	return false

## 保留优先级：王牌 > 装备多 > 在棋盘 > UID 小。
func _pick_keep(p: PlayerState, uids: Array[String]) -> String:
	var best: String = uids[0]
	for uid: String in uids:
		if uid == best:
			continue
		var a: UnitInstance = p.units[uid]
		var b: UnitInstance = p.units[best]
		var a_ace: int = 1 if p.ace_unit_uid == uid else 0
		var b_ace: int = 1 if p.ace_unit_uid == best else 0
		if a_ace != b_ace:
			if a_ace > b_ace:
				best = uid
			continue
		if a.item_uids.size() != b.item_uids.size():
			if a.item_uids.size() > b.item_uids.size():
				best = uid
			continue
		var a_board: int = 1 if p.find_unit_slot(uid)["where"] == "board" else 0
		var b_board: int = 1 if p.find_unit_slot(best)["where"] == "board" else 0
		if a_board != b_board:
			if a_board > b_board:
				best = uid
			continue
		if uid < best:
			best = uid
	return best

# ---------------------------------------------------------------- 移动与装备

## to: {"where": "board"/"bench", "key": hex_key 或 bench index}
func move_unit(pid: int, uid: String, to: Dictionary) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	if not p.units.has(uid):
		return _err("UNIT_NOT_FOUND")
	var from: Dictionary = p.find_unit_slot(uid)
	if from["where"] == "none":
		return _err("UNIT_NOT_FOUND")
	# 战斗期仅允许备战席内换位，不可动场上棋子或上/下阵
	if phase != Phase.PREPARATION and (from["where"] != "bench" or String(to["where"]) != "bench"):
		return _err("UNIT_IN_BATTLE")
	if to["where"] == "board":
		var cell: int = int(to["key"])
		var row: int = Hex.row_of(cell)
		if not Hex.in_bounds(Hex.col_of(cell), row) or row < 4:
			return _err("INVALID_BOARD_CELL")
		var occupant: String = p.board.get(cell, "")
		if occupant != "" and occupant != uid:
			# 交换位置
			if from["where"] == "board":
				p.board[from["key"]] = occupant
			else:
				p.bench[from["key"]] = occupant
			p.board[cell] = uid
			p.moved_units_this_round[uid] = true
			p.moved_units_this_round[occupant] = true
			return _ok()
		# 上阵人口检查（从备战席移入且目标空格）
		if from["where"] == "bench" and occupant == "" and p.board_count() >= p.level:
			return _err("BOARD_CAP_REACHED")
		if from["where"] == "board":
			p.board.erase(from["key"])
		else:
			p.bench[from["key"]] = ""
		p.board[cell] = uid
		p.moved_units_this_round[uid] = true
		return _ok()
	elif to["where"] == "bench":
		var idx: int = int(to["key"])
		if idx < 0 or idx >= p.bench.size():
			return _err("INVALID_BOARD_CELL")
		var occupant2: String = p.bench[idx]
		if occupant2 != "" and occupant2 != uid:
			if from["where"] == "board":
				p.board[from["key"]] = occupant2
			else:
				p.bench[from["key"]] = occupant2
			p.bench[idx] = uid
			return _ok()
		if from["where"] == "board":
			p.board.erase(from["key"])
		else:
			p.bench[from["key"]] = ""
		p.bench[idx] = uid
		return _ok()
	return _err("INVALID_BOARD_CELL")

func equip_item(pid: int, item_uid: String, unit_uid: String) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	if not p.item_bag.has(item_uid):
		return _err("ITEM_NOT_FOUND")
	if not p.units.has(unit_uid):
		return _err("UNIT_NOT_FOUND")
	var target: UnitInstance = p.units[unit_uid]
	# 先校验目标再卸下，保证失败时不改变状态
	if target.item_uids.has(item_uid):
		return _err("ITEM_LIMIT")
	if target.item_uids.size() >= int(rules["max_items_per_unit"]):
		return _err("ITEM_LIMIT")
	if _has_same_item(p, target, item_uid):
		return _err("ITEM_LIMIT")
	# 已装备在其他单位上则先卸下
	for uid: String in p.all_unit_uids():
		var inst: UnitInstance = p.units[uid]
		if inst.item_uids.has(item_uid):
			inst.item_uids.erase(item_uid)
			break
	target.item_uids.append(item_uid)
	return _ok()

func unequip_item(pid: int, item_uid: String) -> Dictionary:
	if not _econ_phase_ok():
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	for uid: String in p.all_unit_uids():
		var inst: UnitInstance = p.units[uid]
		if inst.item_uids.has(item_uid):
			inst.item_uids.erase(item_uid)
			return _ok()
	return _err("ITEM_NOT_FOUND")

# ---------------------------------------------------------------- 王牌（6.3）

func assign_ace(pid: int, unit_uid: String) -> Dictionary:
	if phase != Phase.PREPARATION:
		return _err("INVALID_PHASE")
	if round_index < int(rules["ace_unlock_round"]):
		return _err("ACE_CHANGE_LOCKED")
	var p: PlayerState = players[pid]
	if not p.units.has(unit_uid):
		return _err("UNIT_NOT_FOUND")
	if p.ace_unit_uid == unit_uid:
		return _ok()
	if p.ace_unit_uid == "":
		# 首次任命免费
		p.ace_unit_uid = unit_uid
		p.ace_assigned_round = round_index
		return _ok()
	# 每 4 回合 1 次免费改任
	var free: bool = p.ace_assigned_round > 0 and round_index - p.ace_assigned_round >= 4
	if not free:
		if p.gold < 3:
			return _err("ACE_CHANGE_LOCKED")
		p.gold -= 3
	p.ace_unit_uid = unit_uid
	p.ace_assigned_round = round_index
	return _ok()

# ---------------------------------------------------------------- 重组（6.4）

func use_reforge(pid: int, mode: String, target_uid: String = "") -> Dictionary:
	if phase != Phase.PREPARATION:
		return _err("INVALID_PHASE")
	var p: PlayerState = players[pid]
	if p.reforge_charges <= 0:
		return _err("NO_REFORGE_CHARGE")
	match mode:
		"shop":
			p.reforge_charges -= 1
			_reroll_shop_internal(p)
			return _ok()
		"unit":
			if not p.units.has(target_uid):
				return _err("UNIT_NOT_FOUND")
			var inst: UnitInstance = p.units[target_uid]
			var cost: int = int(registry.units[inst.def_id]["cost"])
			var cards: int = [0, 1, 3, 9][inst.star]
			# 从同费卡池选择另一单位（排除同名），库存必须足够
			var candidates: Array = []
			for def_id: String in registry.units_of_cost(cost):
				if def_id != inst.def_id and pool.remaining(def_id) >= cards:
					candidates.append(def_id)
			candidates.sort()
			if candidates.is_empty():
				return _err("POOL_INSUFFICIENT")
			var new_def: String = candidates[rng_choice.randi_range_ex(candidates.size())]
			pool.give_back(inst.def_id, cards)
			pool.take(new_def, cards)
			inst.def_id = new_def
			inst.veteran_stacks = 0
			p.reforge_charges -= 1
			_try_merge(p, new_def)
			return _ok({"new_def": new_def})
		"item":
			if not p.item_bag.has(target_uid):
				return _err("ITEM_NOT_FOUND")
			var old_def: String = p.item_bag[target_uid]
			var pool_ids: Array = []
			for iid: String in registry.item_ids:
				if iid != old_def:
					pool_ids.append(iid)
			var new_item: String = pool_ids[rng_choice.randi_range_ex(pool_ids.size())]
			p.item_bag[target_uid] = new_item
			# 同名冲突时卸下
			for uid: String in p.all_unit_uids():
				var u_inst: UnitInstance = p.units[uid]
				if u_inst.item_uids.has(target_uid):
					var dup: int = 0
					for iu: String in u_inst.item_uids:
						if p.item_bag.get(iu, "") == new_item:
							dup += 1
					if dup > 1:
						u_inst.item_uids.erase(target_uid)
			p.reforge_charges -= 1
			return _ok({"new_item": new_item})
	return _err("INVALID_CHOICE")

# ---------------------------------------------------------------- 终局预判（6.5）

func is_finale() -> bool:
	return round_index >= int(rules["finale_round"]) or alive_players().size() <= 3

func select_directive(pid: int, directive_id: String) -> Dictionary:
	if phase != Phase.PREPARATION:
		return _err("INVALID_PHASE")
	if not is_finale():
		return _err("INVALID_PHASE")
	var valid: bool = false
	for d: Dictionary in registry.directives:
		if d["id"] == directive_id:
			valid = true
	if not valid and directive_id != "":
		return _err("INVALID_CHOICE")
	players[pid].directive_id = directive_id
	return _ok()

func prep_seconds() -> int:
	if round_index >= int(rules["heat_round"]):
		return 14
	if is_finale():
		return 16 if alive_players().size() <= 2 else 18
	for tier: Array in rules["prep_seconds"]:
		if round_index >= int(tier[0]) and round_index <= int(tier[1]):
			return int(tier[2])
	return 24

# ---------------------------------------------------------------- 配对（11 章）

func alive_players() -> Array[PlayerState]:
	var result: Array[PlayerState] = []
	for p: PlayerState in players:
		if not p.eliminated:
			result.append(p)
	return result

func make_pairings() -> void:
	current_pairings.clear()
	var alive: Array[PlayerState] = alive_players()
	var ids: Array = []
	for p: PlayerState in alive:
		ids.append(p.player_id)
	var round_rng: DeterministicRng = rng_match.fork_stream(round_index)
	round_rng.shuffle_array(ids)
	# 最近两轮对手表
	var recent: Dictionary = {}
	var hist_count: int = pairing_history.size()
	for h: int in range(maxi(0, hist_count - 2), hist_count):
		for pair: Array in pairing_history[h]:
			if int(pair[1]) >= 0:
				recent[str(pair[0]) + "_" + str(pair[1])] = true
				recent[str(pair[1]) + "_" + str(pair[0])] = true
	# 贪心配对：优先避开最近对手
	var unpaired: Array = ids.duplicate()
	var pairs: Array = []
	while unpaired.size() >= 2:
		var a: int = unpaired.pop_front()
		var pick_idx: int = -1
		for i: int in unpaired.size():
			if not recent.has(str(a) + "_" + str(unpaired[i])):
				pick_idx = i
				break
		if pick_idx < 0:
			pick_idx = 0
		var b: int = unpaired[pick_idx]
		unpaired.remove_at(pick_idx)
		pairs.append([a, b])
	# 奇数：幽灵战（对手为其他存活玩家上一轮快照）
	if unpaired.size() == 1:
		var solo: int = unpaired[0]
		var ghost_owner: int = -1
		for p: PlayerState in alive:
			if p.player_id != solo and not p.last_board_snapshot.is_empty():
				ghost_owner = p.player_id
				if not recent.has(str(solo) + "_" + str(p.player_id)):
					break
		pairs.append([solo, -ghost_owner - 2] if ghost_owner >= 0 else [solo, -1])  # 负数编码: -2-owner；-1=轮空
	current_pairings = pairs
	pairing_history.append(pairs.duplicate(true))

## 返回玩家本回合对手信息 {pid, is_ghost, snapshot}
func opponent_of(pid: int) -> Dictionary:
	for pair: Array in current_pairings:
		if int(pair[0]) == pid or int(pair[1]) == pid:
			var other: int = int(pair[1]) if int(pair[0]) == pid else int(pair[0])
			if other == -1:
				return {}  # 轮空
			if other <= -2:
				var owner: int = -other - 2
				return {"pid": owner, "is_ghost": true, "snapshot": players[owner].last_board_snapshot if owner >= 0 else {}}
			return {"pid": other, "is_ghost": false, "snapshot": players[other].last_board_snapshot}
	return {}

# ---------------------------------------------------------------- 战斗与结算

func contract_warband_active(p: PlayerState) -> String:
	if p.contract_id != "" and round_index <= 4:
		for c: Dictionary in registry.contracts:
			if c["id"] == p.contract_id:
				return c["warband_id"]
	return ""

## 执行本回合所有战斗；返回战报数组。keep_events_pid: 保留事件用于播放的玩家。
func run_battles(keep_events_pid: int = 0) -> Array:
	phase = Phase.COMBAT
	battle_reports.clear()
	# 冻结所有玩家快照
	for p: PlayerState in alive_players():
		p.last_board_snapshot = p.snapshot_board()
	for pair: Array in current_pairings:
		var a_pid: int = int(pair[0])
		var b_raw: int = int(pair[1])
		if b_raw == -1:
			continue  # 无可用幽灵快照，轮空
		var is_ghost: bool = b_raw <= -2
		var b_pid: int = (-b_raw - 2) if is_ghost else b_raw
		var pa: PlayerState = players[a_pid]
		var snap_a: Dictionary = pa.last_board_snapshot
		var snap_b: Dictionary = players[b_pid].last_board_snapshot
		var battle_seed: int = rng_match.next_int()
		var keep_events: bool = a_pid == keep_events_pid or (not is_ghost and b_pid == keep_events_pid)
		var engine := BattleEngine.new()
		var ctx_a: Dictionary = _battle_context(pa)
		var ctx_b: Dictionary = _battle_context(players[b_pid])
		var result: Dictionary = engine.run(registry, snap_a, snap_b, ctx_a, ctx_b, battle_seed, round_index, keep_events)
		result["a_pid"] = a_pid
		result["b_pid"] = b_pid
		result["is_ghost"] = is_ghost
		battle_reports.append(result)
	_resolve_results()
	if phase != Phase.GAME_OVER:
		phase = Phase.RESULT
	return battle_reports

func _battle_context(p: PlayerState) -> Dictionary:
	return {
		"cores": p.cores.duplicate(),
		"contract_warband": contract_warband_active(p),
		"directive": p.directive_id,
		"player_health": p.health,
		"moved_count": p.moved_units_this_round.size(),
	}

func _round_base_damage() -> int:
	var base: int = 2
	for tier: Array in rules["round_base_damage"]:
		if round_index >= int(tier[0]) and round_index <= int(tier[1]):
			base = int(tier[2])
	if round_index >= int(rules["heat_round"]):
		base += (round_index - int(rules["heat_round"]) + 1) * 4
	return base

func _resolve_results() -> void:
	last_results.clear()
	for report: Dictionary in battle_reports:
		var a_pid: int = report["a_pid"]
		var b_pid: int = report["b_pid"]
		var is_ghost: bool = report["is_ghost"]
		var winner: int = report["winner"]  # 0=A 1=B 2=平局
		var pa: PlayerState = players[a_pid]
		var base_dmg: int = _round_base_damage()
		if winner == 0:
			var dmg_b: int = base_dmg + mini(int(rules["unit_score_cap"]), int(report["score_a"]))
			_apply_battle_outcome(pa, true, 0, is_ghost)
			if not is_ghost:
				_apply_battle_outcome(players[b_pid], false, dmg_b, false)
		elif winner == 1:
			var dmg_a: int = base_dmg + mini(int(rules["unit_score_cap"]), int(report["score_b"]))
			if is_ghost:
				dmg_a = maxi(1, int(floor(float(dmg_a) * 0.8)))
			_apply_battle_outcome(pa, false, dmg_a, is_ghost)
			if not is_ghost:
				_apply_battle_outcome(players[b_pid], true, 0, false)
		else:
			_apply_battle_outcome(pa, false, 0, is_ghost, true)
			if not is_ghost:
				_apply_battle_outcome(players[b_pid], false, 0, false, true)
		# 王牌悬赏与老兵训练
		_apply_post_battle_cores(pa, report, true)
		if not is_ghost:
			_apply_post_battle_cores(players[b_pid], report, false)
		# 对局日志：每场战斗结果与扣血
		var b_name: String = players[b_pid].display_name + ("(幽灵)" if is_ghost else "")
		var outcome: String = "平局"
		if winner == 0:
			outcome = pa.display_name + " 胜"
		elif winner == 1:
			outcome = b_name + " 胜"
		var dmg_note: String = ""
		if winner == 0 and not is_ghost:
			dmg_note = "，%s -%d血→%d" % [players[b_pid].display_name, int(last_results[b_pid]["dmg"]), players[b_pid].health]
		elif winner == 1:
			dmg_note = "，%s -%d血→%d" % [pa.display_name, int(last_results[a_pid]["dmg"]), pa.health]
		MatchLog.log_event("战斗", "%s vs %s → %s%s" % [pa.display_name, b_name, outcome, dmg_note])
	_check_eliminations()

func _apply_battle_outcome(p: PlayerState, win: bool, damage: int, is_ghost: bool, draw: bool = false) -> void:
	last_results[p.player_id] = {"win": win, "dmg": damage, "ghost": is_ghost}
	if draw:
		p.win_streak = 0
		p.loss_streak = 0
		return
	if win:
		if is_ghost:
			return  # 幽灵战胜利不计连胜收益（文档 11.2）
		p.win_streak += 1
		p.loss_streak = 0
	else:
		p.health -= damage
		if p.cores.has("momentum_bank") and p.win_streak > 0:
			@warning_ignore("integer_division")
			p.win_streak = p.win_streak / 2
		else:
			p.win_streak = 0
		p.loss_streak += 1

func _apply_post_battle_cores(p: PlayerState, report: Dictionary, is_side_a: bool) -> void:
	var survivors: Array = report["survivors_a"] if is_side_a else report["survivors_b"]
	if p.cores.has("veteran_training"):
		for uid: String in survivors:
			var raw: String = uid.substr(2)  # 去掉引擎的 "a_"/"b_" 前缀
			if p.units.has(raw):
				var inst: UnitInstance = p.units[raw]
				inst.veteran_stacks = mini(inst.veteran_stacks + 1, 5)
	if p.cores.has("ace_bounty"):
		var killed_key: String = "ace_killed_b" if is_side_a else "ace_killed_a"
		if bool(report.get(killed_key, false)):
			p.gold = mini(p.gold + 2, int(rules["gold_cap"]))

func _check_eliminations() -> void:
	for p: PlayerState in players:
		if p.eliminated or p.health > 0:
			continue
		p.eliminated = true
		p.eliminated_round = round_index
		rankings.push_front(p.player_id)
		MatchLog.log_event("淘汰", "%s 于回合%d 出局" % [p.display_name, round_index])
		# 单位归还卡池
		for uid: String in p.all_unit_uids():
			var inst: UnitInstance = p.units[uid]
			pool.give_back(inst.def_id, [0, 1, 3, 9][inst.star])
		_shop_return_unsold(p)
		p.units.clear()
		p.board.clear()
		p.bench.fill("")
	# 应急补给：首次跌破 30 血
	for p: PlayerState in alive_players():
		if p.health < 30 and not emergency_item_done.has(p.player_id):
			emergency_item_done[p.player_id] = true
			item_options[p.player_id] = _roll_item_options(p, true)
	# 最终两人装备补给
	if alive_players().size() == 2 and not final_duel_item_done:
		final_duel_item_done = true
		for p: PlayerState in alive_players():
			item_options[p.player_id] = _roll_item_options(p, false)
	# 比赛结束判定
	var alive: Array[PlayerState] = alive_players()
	if alive.size() <= 1:
		phase = Phase.GAME_OVER
		if alive.size() == 1 and not rankings.has(alive[0].player_id):
			rankings.push_front(alive[0].player_id)
		var rank_names: Array[String] = []
		for rpid: int in rankings:
			rank_names.append(players[rpid].display_name)
		MatchLog.log_event("终局", "回合%d 名次：%s" % [round_index, " > ".join(rank_names)])

func is_game_over() -> bool:
	return phase == Phase.GAME_OVER
