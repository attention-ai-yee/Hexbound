class_name UnitInstance
extends RefCounted
## 对局内单位实例（文档 16.1）。引用 DataRegistry 中的 UnitDef。

var uid: String = ""
var def_id: String = ""
var star: int = 1
var item_uids: Array[String] = []   # 装备实例 uid 列表，最多 3
var veteran_stacks: int = 0         # 老兵训练层数

func _init(p_uid: String = "", p_def_id: String = "", p_star: int = 1) -> void:
	uid = p_uid
	def_id = p_def_id
	star = p_star

func to_dict() -> Dictionary:
	return {"uid": uid, "def_id": def_id, "star": star, "items": item_uids.duplicate(), "vet": veteran_stacks}
