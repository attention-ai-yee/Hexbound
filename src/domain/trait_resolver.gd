class_name TraitResolver
extends RefCounted
## 战团/职业羁绊解析（文档 7.3 / T14）。纯函数，输入单位定义列表输出生效档位。

## snapshot_units: Array[Dictionary]，每项含 def_id。
## contract_warband: 契约提供 +1 的战团（第 1-4 回合），"" 表示无。
## cores: 玩家阵核列表（处理 trait_patch）。
## 返回 {"warbands": {id: {count, tier}}, "classes": {id: {count, tier}}}
static func resolve(snapshot_units: Array, contract_warband: String, cores: Array, registry: Node) -> Dictionary:
	var warband_counts: Dictionary = {}
	var class_counts: Dictionary = {}
	var seen_defs: Dictionary = {}
	for u: Dictionary in snapshot_units:
		var def_id: String = u["def_id"]
		if seen_defs.has(def_id):
			continue  # 同名单位只计 1 人
		seen_defs[def_id] = true
		var udef: Dictionary = registry.units[def_id]
		var wb: String = udef["warband"]
		var cl: String = udef["class"]
		warband_counts[wb] = int(warband_counts.get(wb, 0)) + 1
		class_counts[cl] = int(class_counts.get(cl, 0)) + 1

	if contract_warband != "":
		warband_counts[contract_warband] = int(warband_counts.get(contract_warband, 0)) + 1

	# 战团补位：最大人数战团 +1，但只可帮助达到 4 人档
	if cores.has("trait_patch") and not warband_counts.is_empty():
		var best_wb: String = ""
		var best_count: int = -1
		var wb_keys: Array = warband_counts.keys()
		wb_keys.sort()
		for wb: String in wb_keys:
			if warband_counts[wb] > best_count:
				best_count = warband_counts[wb]
				best_wb = wb
		if best_count + 1 <= 4:
			warband_counts[best_wb] = best_count + 1

	var result: Dictionary = {"warbands": {}, "classes": {}}
	for wb: Variant in warband_counts.keys():
		var tier: int = _tier_of(int(warband_counts[wb]), registry.warbands[wb]["thresholds"])
		result["warbands"][wb] = {"count": warband_counts[wb], "tier": tier}
	for cl: Variant in class_counts.keys():
		var tier2: int = _tier_of(int(class_counts[cl]), registry.classes[cl]["thresholds"])
		result["classes"][cl] = {"count": class_counts[cl], "tier": tier2}
	return result

## 返回达到的档位序号（1 起），0 表示未激活。
static func _tier_of(count: int, thresholds: Array) -> int:
	var tier: int = 0
	for i: int in thresholds.size():
		if count >= int(thresholds[i]):
			tier = i + 1
	return tier
