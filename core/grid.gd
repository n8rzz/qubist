extends RefCounted
## The tower's cells: which of width × depth × height positions hold a block.
##
## Positions are Vector3i(x, y, h); h = 0 is the floor (stored in .z).

var width: int
var depth: int
var height: int
## Goes up by one on every change to the cells, so work cached from the grid
## can tell that the tower has moved on (#355). It never goes back, so two
## different towers never share a number.
var revision := 0

var _cells := PackedByteArray()
## How many cells hold a block, kept in step with `_cells` so the count does
## not cost a pass over the grid: `Rules` asks for it on every search (#368).
var _filled := 0
## The empty cells, in the same floor-up order as `filled_cells()`, worked
## out once per revision. `Rules` drives its search from these when the tower
## is full enough for there to be fewer holes than candidate origins (#368).
## Handed out by reference and never changed in place, like the spots
## `DragController` prepares.
var _empty: Array[Vector3i] = []
## The revision `_empty` was worked out on, or -1 before the first time.
var _empty_revision := -1


func _init(w: int = 6, d: int = 6, h: int = 12) -> void:
	width = w
	depth = d
	height = h
	_cells.resize(w * d * h)
	_cells.fill(0)


func size() -> Vector3i:
	return Vector3i(width, depth, height)


func cell_count() -> int:
	return _cells.size()


func in_bounds(c: Vector3i) -> bool:
	return c.x >= 0 and c.x < width and c.y >= 0 and c.y < depth and c.z >= 0 and c.z < height


## True if the cell holds a block. Cells outside the grid are never filled.
func is_filled(c: Vector3i) -> bool:
	return in_bounds(c) and _cells[_index(c)] != 0


func set_filled(c: Vector3i, filled: bool) -> void:
	assert(in_bounds(c), "Cell %s is outside the grid" % c)
	var value := 1 if filled else 0
	var i := _index(c)
	if _cells[i] == value:
		return
	_cells[i] = value
	_filled += 1 if filled else -1
	revision += 1


func filled_count() -> int:
	return _filled


## How many cells hold no block. Free, and `Rules` asks on every search.
func empty_count() -> int:
	return _cells.size() - _filled


func filled_cells() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for h in range(height):
		for y in range(depth):
			for x in range(width):
				var c := Vector3i(x, y, h)
				if _cells[_index(c)] != 0:
					out.append(c)
	return out


## The cells that hold no block, floor-up then y then x, the same order as
## `filled_cells()`. Worked out once per revision and then handed back as it
## is, so callers must not change it.
##
## `Rules` turns each hole into a candidate origin by subtracting one of the
## piece's own offsets. Subtracting the same offset from every hole keeps
## this order, which is why the search can still report its spots floor-up
## without sorting them (#368).
func empty_cells() -> Array[Vector3i]:
	if _empty_revision == revision:
		return _empty
	_empty_revision = revision
	var out: Array[Vector3i] = []
	# x runs fastest in `_cells`, so the flat index just counts up: walking it
	# alongside the loops saves a call to _index() for all 432 cells.
	var i := 0
	for h in range(height):
		for y in range(depth):
			for x in range(width):
				if _cells[i] == 0:
					out.append(Vector3i(x, y, h))
				i += 1
	_empty = out
	return _empty


func clear_all() -> void:
	_cells.fill(0)
	_filled = 0
	revision += 1


## Flat list of 0/1 values, x fastest, then y, then h. JSON-safe.
func to_array() -> Array:
	return Array(_cells)


func load_array(values: Array) -> void:
	assert(
		values.size() == _cells.size(),
		"Saved grid has %d cells, expected %d" % [values.size(), _cells.size()]
	)
	_filled = 0
	for i in range(_cells.size()):
		var value := 1 if int(values[i]) != 0 else 0
		_cells[i] = value
		_filled += value
	revision += 1


func _index(c: Vector3i) -> int:
	return c.x + c.y * width + c.z * width * depth
