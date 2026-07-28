class_name DeterministicRng
extends RefCounted
## 可序列化确定性随机数（文档 T06）。
## 领域层与战斗核心的唯一随机来源，禁止使用全局 randf/randi。

var _state: int = 0

const _GOLD: int = 0x1E3779B97F4A7C15
const _MIX1: int = 0x3F58476D1CE4E5B9
const _MIX2: int = 0x14D049BB133111EB
const _FORK: int = 0x224BAED4963EE407

func _init(seed_value: int = 1) -> void:
	_state = seed_value if seed_value != 0 else 0x9E3779B9

## SplitMix64 变体（常量限制在 63 位内），纯整数运算保证跨平台一致。
func next_int() -> int:
	_state = (_state + _GOLD) & 0x7FFFFFFFFFFFFFFF
	var z: int = _state
	z = ((z ^ (z >> 30)) * _MIX1) & 0x7FFFFFFFFFFFFFFF
	z = ((z ^ (z >> 27)) * _MIX2) & 0x7FFFFFFFFFFFFFFF
	return (z ^ (z >> 31)) & 0x7FFFFFFFFFFFFFFF

## [0, bound) 区间整数。
func randi_range_ex(bound: int) -> int:
	if bound <= 0:
		return 0
	return next_int() % bound

## 闭区间 [lo, hi]。
func randi_between(lo: int, hi: int) -> int:
	if hi <= lo:
		return lo
	return lo + randi_range_ex(hi - lo + 1)

## 万分比判定。
func check_basis(basis_points: int) -> bool:
	return randi_range_ex(10000) < basis_points

## 从权重数组中选择索引。
func pick_weighted(weights: Array) -> int:
	var total: int = 0
	for w: Variant in weights:
		total += int(w)
	if total <= 0:
		return -1
	var roll: int = randi_range_ex(total)
	var acc: int = 0
	for i: int in weights.size():
		acc += int(weights[i])
		if roll < acc:
			return i
	return weights.size() - 1

## 原地洗牌（Fisher-Yates）。
func shuffle_array(arr: Array) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = randi_range_ex(i + 1)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

## 派生独立随机流。
func fork_stream(tag: int) -> DeterministicRng:
	return DeterministicRng.new((_state ^ (tag * _FORK)) & 0x7FFFFFFFFFFFFFFF)

func get_state() -> int:
	return _state

func set_state(s: int) -> void:
	_state = s
