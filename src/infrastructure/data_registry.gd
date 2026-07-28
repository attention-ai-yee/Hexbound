extends Node
## DataRegistry: 只读配置索引（Autoload）。
## 启动时加载并全量校验 data/*.json，失败时聚合错误。

var rules: Dictionary = {}
var units: Dictionary = {}          # id -> unit def
var unit_ids: Array[String] = []
var warbands: Dictionary = {}       # id -> warband def
var classes: Dictionary = {}        # id -> class def
var items: Dictionary = {}          # id -> item def
var item_ids: Array[String] = []
var cores: Dictionary = {}          # id -> core def
var core_ids: Array[String] = []
var contracts: Array = []
var directives: Array = []
var load_errors: PackedStringArray = []

func _ready() -> void:
	load_all()
	if not load_errors.is_empty():
		push_error("配置校验失败:\n" + "\n".join(load_errors))

func load_all() -> void:
	load_errors.clear()
	rules = _load_json("res://data/game_rules.json")
	var traits_data: Dictionary = _load_json("res://data/traits.json")
	var units_data: Dictionary = _load_json("res://data/units.json")
	var items_data: Dictionary = _load_json("res://data/items.json")
	var cores_data: Dictionary = _load_json("res://data/cores.json")

	warbands.clear()
	for w: Dictionary in traits_data.get("warbands", []):
		warbands[w["id"]] = w
	classes.clear()
	for c: Dictionary in traits_data.get("classes", []):
		classes[c["id"]] = c

	units.clear()
	unit_ids.clear()
	for u: Dictionary in units_data.get("units", []):
		var uid: String = u["id"]
		if units.has(uid):
			load_errors.append("重复单位 ID: %s" % uid)
		units[uid] = u
		unit_ids.append(uid)

	items.clear()
	item_ids.clear()
	for it: Dictionary in items_data.get("items", []):
		if items.has(it["id"]):
			load_errors.append("重复装备 ID: %s" % it["id"])
		items[it["id"]] = it
		item_ids.append(it["id"])

	cores.clear()
	core_ids.clear()
	for co: Dictionary in cores_data.get("cores", []):
		if cores.has(co["id"]):
			load_errors.append("重复阵核 ID: %s" % co["id"])
		cores[co["id"]] = co
		core_ids.append(co["id"])
	contracts = cores_data.get("contracts", [])
	directives = cores_data.get("directives", [])

	_validate()

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		load_errors.append("文件不存在: %s" % path)
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		load_errors.append("JSON 解析失败: %s" % path)
		return {}
	return parsed

func _validate() -> void:
	# 商店概率合计 10000 基点
	var odds: Dictionary = rules.get("shop_odds", {})
	for level: String in odds.keys():
		var total: int = 0
		for v: Variant in odds[level]:
			total += int(v)
		if total != 10000:
			load_errors.append("等级 %s 商店概率合计 %d != 10000" % [level, total])
	# 单位交叉引用与费用
	for uid: String in unit_ids:
		var u: Dictionary = units[uid]
		if not warbands.has(u.get("warband", "")):
			load_errors.append("单位 %s 引用不存在的战团 %s" % [uid, u.get("warband", "")])
		if not classes.has(u.get("class", "")):
			load_errors.append("单位 %s 引用不存在的职业 %s" % [uid, u.get("class", "")])
		var cost: int = int(u.get("cost", 0))
		if cost < 1 or cost > 5:
			load_errors.append("单位 %s 费用非法: %d" % [uid, cost])
		var skill: Dictionary = u.get("skill", {})
		for act: Dictionary in skill.get("actions", []):
			if act.has("values") and (act["values"] as Array).size() != 3:
				load_errors.append("单位 %s 技能数值必须 3 档" % uid)
	# 每档费用至少 1 名单位
	for cost_key: String in ["1", "2", "3", "4", "5"]:
		var found: bool = false
		for uid: String in unit_ids:
			if int(units[uid]["cost"]) == int(cost_key):
				found = true
				break
		if not found:
			load_errors.append("费用 %s 没有任何单位" % cost_key)
	# 契约引用战团
	for c: Dictionary in contracts:
		if not warbands.has(c.get("warband_id", "")):
			load_errors.append("契约 %s 引用不存在战团" % c.get("id", "?"))

func units_of_cost(cost: int) -> Array[String]:
	var result: Array[String] = []
	for uid: String in unit_ids:
		if int(units[uid]["cost"]) == cost:
			result.append(uid)
	return result

func units_of_warband(warband_id: String, cost: int = -1) -> Array[String]:
	var result: Array[String] = []
	for uid: String in unit_ids:
		var u: Dictionary = units[uid]
		if u["warband"] == warband_id and (cost < 0 or int(u["cost"]) == cost):
			result.append(uid)
	return result
