extends "res://tests/q_test.gd"

const Grid := preload("res://core/grid.gd")


func test_starts_empty() -> void:
	var g := Grid.new(6, 6, 12)
	check_eq(g.cell_count(), 432)
	check_eq(g.filled_count(), 0)


func test_bounds() -> void:
	var g := Grid.new(6, 6, 12)
	check(g.in_bounds(Vector3i(0, 0, 0)))
	check(g.in_bounds(Vector3i(5, 5, 11)))
	check(not g.in_bounds(Vector3i(6, 0, 0)))
	check(not g.in_bounds(Vector3i(0, 6, 0)))
	check(not g.in_bounds(Vector3i(0, 0, 12)))
	check(not g.in_bounds(Vector3i(-1, 0, 0)))


func test_fill_and_clear() -> void:
	var g := Grid.new(6, 6, 12)
	g.set_filled(Vector3i(2, 3, 4), true)
	check(g.is_filled(Vector3i(2, 3, 4)))
	check(not g.is_filled(Vector3i(3, 2, 4)), "x and y must not be swapped")
	check(not g.is_filled(Vector3i(2, 3, 3)))
	g.set_filled(Vector3i(2, 3, 4), false)
	check_eq(g.filled_count(), 0)


func test_outside_is_never_filled() -> void:
	var g := Grid.new(6, 6, 12)
	check(not g.is_filled(Vector3i(0, 0, -1)))
	check(not g.is_filled(Vector3i(9, 9, 9)))


func test_array_round_trip() -> void:
	var g := Grid.new(6, 6, 12)
	g.set_filled(Vector3i(0, 0, 0), true)
	g.set_filled(Vector3i(5, 5, 11), true)
	var copy := Grid.new(6, 6, 12)
	copy.load_array(g.to_array())
	check(copy.is_filled(Vector3i(0, 0, 0)))
	check(copy.is_filled(Vector3i(5, 5, 11)))
	check_eq(copy.filled_count(), 2)
	check_eq(copy.filled_cells().size(), 2)


# Saves store to_array() as-is, so its order (x fastest, then y, then h) is
# part of the save format. A grid with distinct sizes catches swapped axes.
func test_array_order() -> void:
	var g := Grid.new(3, 4, 5)
	fill(g, [Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1)])
	var values := g.to_array()
	var filled: Array[int] = []
	for i in range(values.size()):
		if values[i] != 0:
			filled.append(i)
	var expected: Array[int] = [1, g.width, g.width * g.depth]
	check_eq(filled, expected)


func test_filled_cells_order() -> void:
	var g := Grid.new(3, 4, 5)
	var expected: Array[Vector3i] = [
		Vector3i(2, 0, 0),
		Vector3i(0, 1, 0),
		Vector3i(1, 1, 0),
		Vector3i(0, 0, 1),
		Vector3i(2, 3, 4),
	]
	var reversed := expected.duplicate()
	reversed.reverse()
	fill(g, reversed)
	check_eq(g.filled_cells(), expected)


## Work cached from the grid (the drag's snap spots, #355) tells the tower has
## moved on by the revision, so it has to change on every real change and
## stay put when nothing changed.
func test_revision_follows_real_changes() -> void:
	var g := Grid.new(3, 4, 5)
	var start := g.revision
	g.set_filled(Vector3i(1, 1, 1), true)
	var filled := g.revision
	check(filled > start, "filling a cell moves it on")
	g.set_filled(Vector3i(1, 1, 1), true)
	check_eq(g.revision, filled, "filling a filled cell changes nothing")
	g.set_filled(Vector3i(2, 2, 2), false)
	check_eq(g.revision, filled, "emptying an empty cell changes nothing")
	g.set_filled(Vector3i(1, 1, 1), false)
	check(g.revision > filled, "emptying a filled cell moves it on")
	var emptied := g.revision
	g.clear_all()
	check(g.revision > emptied, "clear_all moves it on")
	var cleared := g.revision
	g.load_array(Grid.new(3, 4, 5).to_array())
	check(g.revision > cleared, "a loaded save moves it on")


## filled_count() is a running total now, not a pass over the cells (#368),
## so every way the cells change has to keep it right.
func test_filled_count_follows_every_change() -> void:
	var g := Grid.new(4, 4, 6)
	check_eq(g.filled_count(), 0, "a new grid is empty")
	check_eq(g.empty_count(), g.cell_count(), "all cells start empty")

	g.set_filled(Vector3i(1, 1, 1), true)
	g.set_filled(Vector3i(2, 2, 2), true)
	check_eq(g.filled_count(), 2)
	# Filling a filled cell and emptying an empty one must not shift it.
	g.set_filled(Vector3i(1, 1, 1), true)
	g.set_filled(Vector3i(3, 3, 3), false)
	check_eq(g.filled_count(), 2, "a change that changes nothing moved the count")

	g.set_filled(Vector3i(1, 1, 1), false)
	check_eq(g.filled_count(), 1)
	check_eq(g.empty_count(), g.cell_count() - 1)

	g.clear_all()
	check_eq(g.filled_count(), 0, "clear_all left a count behind")

	var other := Grid.new(4, 4, 6)
	other.set_filled(Vector3i(0, 0, 0), true)
	other.set_filled(Vector3i(3, 3, 5), true)
	g.load_array(other.to_array())
	check_eq(g.filled_count(), 2, "load_array did not recount")
	check_eq(g.empty_count(), g.cell_count() - 2)
	# And a second load replaces the count rather than adding to it.
	g.load_array(other.to_array())
	check_eq(g.filled_count(), 2, "load_array added to the old count")

	# The long way round, as a backstop on the running total.
	check_eq(g.filled_count(), g.filled_cells().size(), "the total disagrees with the cells")


## empty_cells() is the holes in the same order as filled_cells(), which is
## what lets Rules report its spots floor-up without sorting them (#368).
func test_empty_cells_order_and_contents() -> void:
	var g := Grid.new(2, 2, 2)
	g.set_filled(Vector3i(0, 0, 0), true)
	g.set_filled(Vector3i(1, 1, 1), true)
	var expected: Array[Vector3i] = [
		Vector3i(1, 0, 0),
		Vector3i(0, 1, 0),
		Vector3i(1, 1, 0),
		Vector3i(0, 0, 1),
		Vector3i(1, 0, 1),
		Vector3i(0, 1, 1),
	]
	check_eq(g.empty_cells(), expected)
	check_eq(g.empty_cells().size(), g.empty_count(), "the holes disagree with the count")
	# Together the two lists are the whole grid, with nothing in both.
	check_eq(g.empty_cells().size() + g.filled_cells().size(), g.cell_count(), "cells went missing")
	for c in g.empty_cells():
		check(not g.is_filled(c), "%s is listed as a hole but is filled" % c)


## The holes are worked out once per revision and then handed back as they
## are, so a changed tower has to produce a fresh list.
func test_empty_cells_follow_the_revision() -> void:
	var g := Grid.new(2, 2, 2)
	check_eq(g.empty_cells().size(), 8)

	g.set_filled(Vector3i(0, 0, 0), true)
	check_eq(g.empty_cells().size(), 7, "the holes were stale after a fill")
	check(not (Vector3i(0, 0, 0) in g.empty_cells()), "a filled cell is still listed as a hole")

	g.set_filled(Vector3i(0, 0, 0), false)
	check_eq(g.empty_cells().size(), 8, "the holes were stale after an empty")

	g.clear_all()
	check_eq(g.empty_cells().size(), 8, "the holes were stale after clear_all")

	var full := Grid.new(2, 2, 2)
	for h in range(2):
		for y in range(2):
			for x in range(2):
				full.set_filled(Vector3i(x, y, h), true)
	g.load_array(full.to_array())
	check_eq(g.empty_cells().size(), 0, "the holes were stale after load_array")
