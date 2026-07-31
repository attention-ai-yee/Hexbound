class_name PlayerState
extends RefCounted
## 玩家状态（文档 16.1）：经济、生命、商店、棋盘、备战席、装备与选择。

var player_id: int = 0
var display_name: String = ""
var is_human: bool = false
var personality: String = "balanced"   # AI 人格
var health: int = 100
var gold: int = 6
var level: int = 3
var xp: int = 0
var win_streak: int = 0
var loss_streak: int = 0

var board: Dictionary = {}             # hex_key(int, 己方 4-6 行) -> unit_uid
var bench: Array[String] = []          # 固定 9 格，"" 表示空
var units: Dictionary = {}             # unit_uid -> UnitInstance
var shop: Array[String] = []           # 5 格商店，"" 表示空，元素为 def_id
var shop_locked: bool = false
var paid_rerolls_this_round: int = 0

var item_bag: Dictionary = {}          # item_uid -> item def_id（未装备的在包里，已装备的也在这里登记）
var cores: Array[String] = []
var contract_id: String = ""
var ace_unit_uid: String = ""
var ace_free_changes: int = 0
var ace_assigned_round: int = -1
var reforge_charges: int = 2
var directive_id: String = ""          # 本回合终局调令
var eliminated: bool = false
var eliminated_round: int = 0
var moved_units_this_round: Dictionary = {}   # 机动阵型统计: unit_uid -> true
var income_penalty_rounds: int = 0     # 储备利息代价
var loss_insurance_paid: Dictionary = {}      # 档位 -> true
var last_board_snapshot: Dictionary = {}      # 上一战冻结阵容（终局预判展示 / 幽灵）
var damage_dealt_total: int = 0        # 统计

func _init(pid: int = 0, p_name: String = "", human: bool = false) -> void:
	player_id = pid
	display_name = p_name
	is_human = human
	bench.resize(9)
	bench.fill("")
	shop.resize(5)
	shop.fill("")

func board_count() -> int:
	return board.size()

func bench_free_slot() -> int:
	for i: int in bench.size():
		if bench[i] == "":
			return i
	return -1

func find_unit_slot(uid: String) -> Dictionary:
	# 返回 {"where": "board"/"bench"/"none", "key": hex_key 或 bench index}
	for k: Variant in board.keys():
		if board[k] == uid:
			return {"where": "board", "key": k}
	for i: int in bench.size():
		if bench[i] == uid:
			return {"where": "bench", "key": i}
	return {"where": "none", "key": -1}

func all_unit_uids() -> Array[String]:
	var result: Array[String] = []
	for uid: Variant in units.keys():
		result.append(uid)
	result.sort()
	return result

## 同名同星单位计数（合成判断用）。
func count_same(def_id: String, star: int, exclude_uid: String = "") -> Array[String]:
	var found: Array[String] = []
	for uid: String in all_unit_uids():
		if uid == exclude_uid:
			continue
		var inst: UnitInstance = units[uid]
		if inst.def_id == def_id and inst.star == star:
			found.append(uid)
	return found

## 冻结当前棋盘为快照（战斗输入 / 幽灵 / 终局情报）。
func snapshot_board() -> Dictionary:
	var snap: Dictionary = {"units": [], "ace": ace_unit_uid, "cores": cores.duplicate(), "directive": directive_id, "player_id": player_id, "name": display_name, "level": level}
	for k: Variant in board.keys():
		var inst: UnitInstance = units[board[k]]
		var u: Dictionary = inst.to_dict()
		u["cell"] = k
		var item_defs: Array[String] = []
		for iu: String in inst.item_uids:
			item_defs.append(item_bag.get(iu, ""))
		u["item_defs"] = item_defs
		snap["units"].append(u)
	return snap
