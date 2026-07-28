class_name Hex
extends RefCounted
## odd-r 偏移六边形坐标工具（文档 4.2 / T17）。纯静态函数。

const COLS: int = 8
const ROWS: int = 7

static func key(col: int, row: int) -> int:
	return row * 100 + col

static func col_of(k: int) -> int:
	return k % 100

static func row_of(k: int) -> int:
	@warning_ignore("integer_division")
	return k / 100

static func in_bounds(col: int, row: int) -> bool:
	return col >= 0 and col < COLS and row >= 0 and row < ROWS

## odd-r -> cube 坐标。
static func to_cube(col: int, row: int) -> Vector3i:
	@warning_ignore("integer_division")
	var q: int = col - (row - (row & 1)) / 2
	var r: int = row
	return Vector3i(q, r, -q - r)

static func distance(k1: int, k2: int) -> int:
	var a: Vector3i = to_cube(col_of(k1), row_of(k1))
	var b: Vector3i = to_cube(col_of(k2), row_of(k2))
	return (absi(a.x - b.x) + absi(a.y - b.y) + absi(a.z - b.z)) >> 1

## 六个邻居（odd-r 偏移规则）。
static func neighbors(k: int) -> Array[int]:
	var col: int = col_of(k)
	var row: int = row_of(k)
	var odd: bool = (row & 1) == 1
	var deltas: Array = []
	if odd:
		deltas = [[1, 0], [-1, 0], [0, -1], [1, -1], [0, 1], [1, 1]]
	else:
		deltas = [[1, 0], [-1, 0], [-1, -1], [0, -1], [-1, 1], [0, 1]]
	var result: Array[int] = []
	for d: Array in deltas:
		var nc: int = col + int(d[0])
		var nr: int = row + int(d[1])
		if in_bounds(nc, nr):
			result.append(key(nc, nr))
	return result

## 指定半径内所有格（含自身）。
static func cells_within(k: int, radius: int) -> Array[int]:
	var result: Array[int] = []
	for row: int in ROWS:
		for col: int in COLS:
			var k2: int = key(col, row)
			if distance(k, k2) <= radius:
				result.append(k2)
	return result

## 屏幕像素坐标（pointy-top，odd-r 奇数行右移）。
static func to_pixel(k: int, size: float) -> Vector2:
	var col: int = col_of(k)
	var row: int = row_of(k)
	var w: float = sqrt(3.0) * size
	var x: float = w * (float(col) + (0.5 if (row & 1) == 1 else 0.0))
	var y: float = size * 1.5 * float(row)
	return Vector2(x, y)

## 镜像到对面半区（行 r -> ROWS-1-r，列同时镜像保持对位感）。
static func mirror(k: int) -> int:
	return key(COLS - 1 - col_of(k), ROWS - 1 - row_of(k))
