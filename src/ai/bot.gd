class_name Bot
extends RefCounted
## 规则 AI（文档 13 章）：5 种人格的运营、购买、站位与选择决策。
## 只通过 MatchController 公开命令操作，保证与人类玩家同规则。

## 阵核偏好（按人格排序，靠前优先）。
const CORE_PREF: Dictionary = {
	"balanced": ["veteran_training", "frontline_matrix", "last_stand", "shop_patron", "arcane_echo"],
	"fast_level": ["reserve_interest", "shop_patron", "crossfire_protocol", "trait_patch", "momentum_bank"],
	"reroll": ["shop_patron", "loss_insurance", "reforge_master", "veteran_training", "minimalist_force"],
	"trait_loyal": ["trait_patch", "dual_doctrine", "arcane_echo", "frontline_matrix", "veteran_training"],
	"adaptive": ["momentum_bank", "ace_bounty", "scavenger_protocol", "emergency_repair", "last_stand"],
}

static func choose_contract(mc: MatchController, pid: int) -> void:
	var options: Array = mc.contract_options.get(pid, [])
	if options.is_empty():
		return
	mc.select_contract(pid, options[pid % options.size()])

## 处理待选项（阵核三选一 / 装备三选一）。
static func handle_choices(mc: MatchController, pid: int) -> void:
	var p: PlayerState = mc.players[pid]
	if mc.core_options.has(pid):
		var opts: Array = mc.core_options[pid]
		var pref: Array = CORE_PREF.get(p.personality, [])
		var pick: String = String(opts[0])
		for c: String in pref:
			if opts.has(c):
				pick = c
				break
		mc.select_core(pid, pick)
	if mc.item_options.has(pid):
		var iopts: Array = mc.item_options[pid]
		mc.select_item(pid, iopts[0])

## 备战阶段完整决策入口。
static func play_preparation(mc: MatchController, pid: int) -> void:
	var p: PlayerState = mc.players[pid]
	if p.eliminated:
		return
	handle_choices(mc, pid)
	var reserve: int = _gold_reserve(p, mc.round_index)
	# 购买-刷新循环
	var rerolls_left: int = _reroll_budget(p, mc.round_index)
	for pass_i: int in 8:
		_buy_from_shop(mc, pid, reserve)
		_buy_xp_policy(mc, pid, reserve)
		if rerolls_left > 0 and p.gold >= reserve + int(mc.rules["manual_reroll_cost"]) + 4 and _wants_reroll(mc, p):
			if mc.reroll_shop(pid)["ok"]:
				rerolls_left -= 1
				continue
		break
	_sell_surplus(mc, pid)
	_field_units(mc, pid)
	_equip_items(mc, pid)
	_manage_ace(mc, pid)
	if mc.is_finale() and p.directive_id == "":
		var directives: Array[String] = ["hold_ground", "advance", "focus_fire"]
		mc.select_directive(pid, directives[pid % 3])

static func _gold_reserve(p: PlayerState, round_index: int) -> int:
	match p.personality:
		"fast_level":
			return 4 if round_index >= 5 else 0
		"reroll":
			return 8 if round_index >= 6 else 2
		_:
			if round_index <= 3:
				return 0
			return 20 if round_index >= 8 else 10

static func _reroll_budget(p: PlayerState, round_index: int) -> int:
	match p.personality:
		"reroll":
			return 4
		"fast_level":
			return 0
		_:
			return 2 if round_index >= 6 else 1

static func _wants_reroll(mc: MatchController, p: PlayerState) -> bool:
	# 商店里已无想买的牌才刷新
	for i: int in p.shop.size():
		if p.shop[i] != "" and _unit_score(mc, p, p.shop[i]) >= 2.0 and p.gold >= int(mc.registry.units[p.shop[i]]["cost"]):
			return false
	return p.bench_free_slot() >= 0

## 单位购买评分：合成进度 > 战团羁绊 > 高费质量。
static func _unit_score(mc: MatchController, p: PlayerState, def_id: String) -> float:
	var udef: Dictionary = mc.registry.units[def_id]
	var cost: int = int(udef["cost"])
	var score: float = float(cost) * 0.5
	var own1: int = p.count_same(def_id, 1).size()
	var own2: int = p.count_same(def_id, 2).size()
	if own1 == 2:
		score += 6.0  # 立即合成
	elif own1 == 1:
		score += 2.5
	if own2 == 2:
		score += 8.0
	# 战团人数加成
	var wb: String = udef["warband"]
	var wb_count: int = 0
	var seen: Dictionary = {}
	for uid: String in p.all_unit_uids():
		var d: String = (p.units[uid] as UnitInstance).def_id
		if seen.has(d):
			continue
		seen[d] = true
		if String(mc.registry.units[d]["warband"]) == wb:
			wb_count += 1
	if wb_count >= 1:
		score += float(wb_count) * (1.5 if p.personality == "trait_loyal" else 0.6)
	if p.personality == "trait_loyal" and wb_count == 0 and mc.round_index >= 4:
		score -= 2.0
	return score

static func _buy_from_shop(mc: MatchController, pid: int, reserve: int) -> void:
	var p: PlayerState = mc.players[pid]
	for loop_i: int in 5:
		var best_slot: int = -1
		var best_score: float = 1.4  # 低于此分不买
		for i: int in p.shop.size():
			if p.shop[i] == "":
				continue
			var cost: int = int(mc.registry.units[p.shop[i]]["cost"])
			var keep: int = reserve
			var s: float = _unit_score(mc, p, p.shop[i])
			if s >= 6.0:
				keep = 0  # 合成不受储蓄限制
			if p.gold - cost < keep:
				continue
			if s > best_score:
				best_score = s
				best_slot = i
		if best_slot < 0:
			return
		if not mc.buy_unit(pid, best_slot)["ok"]:
			return

static func _buy_xp_policy(mc: MatchController, pid: int, reserve: int) -> void:
	var p: PlayerState = mc.players[pid]
	var xp_cost: int = int(mc.rules["buy_xp_cost"])
	var times: int = 0
	match p.personality:
		"fast_level":
			while p.level < 8 and p.gold >= xp_cost and mc.round_index >= 2 and times < 4:
				if not mc.buy_xp(pid)["ok"]:
					break
				times += 1
		"reroll":
			if mc.round_index >= 9 and p.gold >= reserve + xp_cost:
				mc.buy_xp(pid)
		_:
			while mc.round_index >= 4 and p.gold >= reserve + xp_cost + 4 and times < 2:
				if not mc.buy_xp(pid)["ok"]:
					break
				times += 1

static func _sell_surplus(mc: MatchController, pid: int) -> void:
	var p: PlayerState = mc.players[pid]
	if p.bench_free_slot() >= 0 and mc.round_index < 7:
		return
	# 卖掉备战席上无合成前景的低分 1 星单位
	for i: int in p.bench.size():
		if p.bench_free_slot() >= 2:
			return
		var uid: String = p.bench[i]
		if uid == "":
			continue
		var inst: UnitInstance = p.units[uid]
		if inst.star > 1 or uid == p.ace_unit_uid or not inst.item_uids.is_empty():
			continue
		if p.count_same(inst.def_id, 1).size() >= 2:
			continue
		if _unit_score(mc, p, inst.def_id) < 2.0:
			mc.sell_unit(pid, uid)

## 上阵与站位：近战前排（4 行），远程后排（6 行）。
static func _field_units(mc: MatchController, pid: int) -> void:
	var p: PlayerState = mc.players[pid]
	# 1. 若备战席有明显更强单位则替换棋盘最弱者
	for swap_i: int in 3:
		var weakest_uid: String = ""
		var weakest_v: float = 1e9
		for cell: Variant in p.board.keys():
			var v: float = _power(mc, p, p.board[cell])
			if v < weakest_v:
				weakest_v = v
				weakest_uid = p.board[cell]
		var best_bench: String = ""
		var best_v: float = weakest_v + 1.0
		for uid: String in p.bench:
			if uid != "" and _power(mc, p, uid) > best_v:
				best_v = _power(mc, p, uid)
				best_bench = uid
		if best_bench == "" or weakest_uid == "":
			break
		var wslot: Dictionary = p.find_unit_slot(weakest_uid)
		mc.move_unit(pid, best_bench, {"where": "board", "key": wslot["key"]})
	# 2. 补满人口
	while p.board_count() < p.level:
		var pick: String = ""
		var pick_v: float = -1.0
		for uid: String in p.bench:
			if uid != "" and _power(mc, p, uid) > pick_v:
				pick_v = _power(mc, p, uid)
				pick = uid
		if pick == "":
			break
		var cell: int = _placement_cell(mc, p, pick)
		if cell < 0 or not mc.move_unit(pid, pick, {"where": "board", "key": cell})["ok"]:
			break

static func _power(mc: MatchController, p: PlayerState, uid: String) -> float:
	var inst: UnitInstance = p.units[uid]
	var cost: int = int(mc.registry.units[inst.def_id]["cost"])
	return float(cost) * pow(3.0, float(inst.star - 1)) + float(inst.item_uids.size()) * 0.5

static func _placement_cell(mc: MatchController, p: PlayerState, uid: String) -> int:
	var inst: UnitInstance = p.units[uid]
	var udef: Dictionary = mc.registry.units[inst.def_id]
	var rng_range: int = int(udef["stats"]["range"])
	var rows: Array = [4, 5, 6] if rng_range <= 1 else ([6, 5, 4] if rng_range >= 3 else [5, 4, 6])
	var col_order: Array = [3, 4, 2, 5, 1, 6, 0, 7]
	for row: Variant in rows:
		for col: Variant in col_order:
			var k: int = Hex.key(int(col), int(row))
			if not p.board.has(k):
				return k
	return -1

static func _equip_items(mc: MatchController, pid: int) -> void:
	var p: PlayerState = mc.players[pid]
	# 未装备的装备给棋盘上最强单位
	var equipped: Dictionary = {}
	for uid: String in p.all_unit_uids():
		for iu: String in (p.units[uid] as UnitInstance).item_uids:
			equipped[iu] = true
	var order: Array = p.item_bag.keys()
	order.sort()
	for item_uid: Variant in order:
		if equipped.has(item_uid):
			continue
		# 按强度降序尝试装备
		var cands: Array = []
		for cell: Variant in p.board.keys():
			cands.append(p.board[cell])
		cands.sort_custom(func(a: String, b: String) -> bool: return _power(mc, p, a) > _power(mc, p, b))
		for uid: Variant in cands:
			if mc.equip_item(pid, String(item_uid), String(uid))["ok"]:
				break

static func _manage_ace(mc: MatchController, pid: int) -> void:
	var p: PlayerState = mc.players[pid]
	if mc.round_index < int(mc.rules["ace_unlock_round"]):
		return
	if p.ace_unit_uid != "" and p.units.has(p.ace_unit_uid):
		return
	var best: String = ""
	var best_v: float = -1.0
	for cell: Variant in p.board.keys():
		var v: float = _power(mc, p, p.board[cell])
		if v > best_v:
			best_v = v
			best = p.board[cell]
	if best != "":
		mc.assign_ace(pid, best)
