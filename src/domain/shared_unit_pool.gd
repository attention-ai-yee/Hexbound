class_name SharedUnitPool
extends RefCounted
## 共享单位池（文档 5.2 / T08）。唯一允许改变库存的服务。

var _stock: Dictionary = {}   # def_id -> 剩余张数

func setup(registry_units: Dictionary, pool_counts: Dictionary) -> void:
	_stock.clear()
	for def_id: Variant in registry_units.keys():
		var cost: int = int(registry_units[def_id]["cost"])
		_stock[def_id] = int(pool_counts[str(cost)])

func remaining(def_id: String) -> int:
	return int(_stock.get(def_id, 0))

func take(def_id: String, amount: int = 1) -> bool:
	if remaining(def_id) < amount:
		return false
	_stock[def_id] = _stock[def_id] - amount
	return true

func give_back(def_id: String, amount: int = 1) -> void:
	_stock[def_id] = int(_stock.get(def_id, 0)) + amount

## 按费用汇总剩余（商店抽取权重用）。
func stock_of_cost(cost: int, registry_units: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for def_id: Variant in _stock.keys():
		if int(registry_units[def_id]["cost"]) == cost and _stock[def_id] > 0:
			result[def_id] = _stock[def_id]
	return result

func total_remaining() -> int:
	var total: int = 0
	for v: Variant in _stock.values():
		total += int(v)
	return total
