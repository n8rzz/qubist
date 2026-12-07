extends "res://tests/q_test.gd"

const Config := preload("res://core/config.gd")
const Grid := preload("res://core/grid.gd")
const Rules := preload("res://core/rules.gd")

var cfg := Config.new()


func _grid():
	return Grid.new(6, 6, 12)


func _piece(key):
	return find_piece(cfg, key)


# --- Placement ---


func test_floor_placement_is_legal() -> void:
	check(Rules.can_place(_grid(), _piece(BAR2_X), Vector3i(0, 0, 0)))


func test_floating_placement_is_illegal() -> void:
	check(not Rules.can_place(_grid(), _piece(BAR2_X), Vector3i(0, 0, 1)))


func test_resting_on_a_block_is_legal() -> void:
	var g = _grid()
	fill(g, [Vector3i(0, 0, 0)])
	check(Rules.can_place(g, _piece(BAR2_X), Vector3i(0, 0, 1)))


func test_overhang_is_legal_with_one_supported_cube() -> void:
	var g = _grid()
	fill(g, [Vector3i(0, 0, 0)])
	check(Rules.can_place(g, _piece(BAR4_X), Vector3i(0, 0, 1)))


## The generated orientation of `shape` with exactly these cells.
func _oriented(shape: String, cells: Array) -> Variant:
	var want: Array[Vector3i] = []
	for c in cells:
		want.append(Vector3i(c[0], c[1], c[2]))
	want.sort()
	for piece in cfg.pieces:
		if piece.id.begins_with(shape + "_"):
			var have: Array[Vector3i] = piece.cells.duplicate()
			have.sort()
			if have == want:
				return piece
	return null


func test_corner_fills_a_notch() -> void:
	var g = _grid()
	# Floor fill with an L-shaped gap at (0..1, 0..1) minus (1, 1).
	fill(g, [Vector3i(1, 1, 0)])
	var corner = _oriented("corner3", [[0, 0, 0], [1, 0, 0], [0, 1, 0]])
	check(corner != null, "flat corner orientation exists")
	check(Rules.can_place(g, corner, Vector3i(0, 0, 0)))
	check(not Rules.can_place(g, corner, Vector3i(1, 0, 0)), "would overlap (1, 1)")


func test_upside_down_l_rests_on_its_stem() -> void:
	var g = _grid()
	# Stem at (0, 0, 0), arm runs along x one layer up, overhanging the floor.
	var l4 = _oriented("L4", [[0, 0, 0], [0, 0, 1], [1, 0, 1], [2, 0, 1]])
	check(l4 != null, "upside-down L orientation exists")
	check(Rules.can_place(g, l4, Vector3i(0, 0, 0)))
	check(not Rules.can_place(g, l4, Vector3i(0, 0, 1)), "nothing under the stem")
	fill(g, [Vector3i(0, 0, 0)])
	check(Rules.can_place(g, l4, Vector3i(0, 0, 1)), "stem on a block")


func test_side_contact_alone_is_illegal() -> void:
	var g = _grid()
	fill(g, [Vector3i(0, 0, 0), Vector3i(0, 0, 1)])
	# Touches the column's side at h = 1, but nothing is underneath.
	check(not Rules.can_place(g, _piece(BAR2_X), Vector3i(1, 0, 1)))


func test_own_cubes_do_not_support_each_other() -> void:
	check(not Rules.can_place(_grid(), _piece(BAR2_UP), Vector3i(0, 0, 1)))


func test_out_of_bounds_is_illegal() -> void:
	check(not Rules.can_place(_grid(), _piece(BAR4_X), Vector3i(3, 0, 0)))
	check(not Rules.can_place(_grid(), _piece(BAR2_Y), Vector3i(0, 5, 0)))
	check(not Rules.can_place(_grid(), _piece(BAR2_X), Vector3i(-1, 0, 0)))


func test_overlap_is_illegal() -> void:
	var g = _grid()
	fill(g, [Vector3i(1, 0, 0)])
	check(not Rules.can_place(g, _piece(BAR2_X), Vector3i(0, 0, 0)))


func test_nothing_above_the_top_layer() -> void:
	var g = _grid()
	for h in range(11):
		g.set_filled(Vector3i(0, 0, h), true)
	check(Rules.can_place(g, _piece(BAR2_X), Vector3i(0, 0, 11)), "top layer is usable")
	check(not Rules.can_place(g, _piece(BAR2_UP), Vector3i(0, 0, 11)), "would reach layer 13")


func test_legal_positions_on_empty_grid() -> void:
	# Only the floor is supported on an empty grid.
	check_eq(Rules.legal_positions(_grid(), _piece(BAR2_X)).size(), 5 * 6)
	check_eq(Rules.legal_positions(_grid(), _piece("cube2")).size(), 5 * 5)
	check_eq(Rules.legal_positions(_grid(), _piece(BAR4_UP)).size(), 6 * 6)


func test_no_legal_position_on_full_grid() -> void:
	var g = _grid()
	for h in range(12):
		for y in range(6):
			for x in range(6):
				g.set_filled(Vector3i(x, y, h), true)
	check(not Rules.has_any_legal(g, _piece(BAR2_X)))


func test_cube_blocked_by_checkerboard() -> void:
	var g = _grid()
	checkerboard(g)
	check(not Rules.has_any_legal(g, _piece("cube2")))
	check(not Rules.has_any_legal(g, _piece(BAR2_X)))
	check(Rules.has_any_legal(g, _piece(BAR2_UP)), "the empty columns still take an upright bar")


# --- Lines ---


func test_full_x_line() -> void:
	var g = _grid()
	for x in range(6):
		g.set_filled(Vector3i(x, 2, 0), true)
	var lines := Rules.full_lines_through(g, [Vector3i(3, 2, 0)])
	check_eq(lines.size(), 1)
	check_eq(lines[0].axis, Rules.AXIS_X)
	check_eq(lines[0].cells.size(), 6)


func test_full_y_line() -> void:
	var g = _grid()
	for y in range(6):
		g.set_filled(Vector3i(4, y, 3), true)
	var lines := Rules.full_lines_through(g, [Vector3i(4, 0, 3)])
	check_eq(lines.size(), 1)
	check_eq(lines[0].axis, Rules.AXIS_Y)


func test_full_vertical_line() -> void:
	var g = _grid()
	for h in range(12):
		g.set_filled(Vector3i(1, 1, h), true)
	var lines := Rules.full_lines_through(g, [Vector3i(1, 1, 5)])
	check_eq(lines.size(), 1)
	check_eq(lines[0].axis, Rules.AXIS_H)
	check_eq(lines[0].cells.size(), 12)


func test_incomplete_line_is_not_full() -> void:
	var g = _grid()
	for x in range(5):
		g.set_filled(Vector3i(x, 0, 0), true)
	check_eq(Rules.full_lines_through(g, [Vector3i(0, 0, 0)]).size(), 0)


func test_crossing_lines_are_both_found() -> void:
	var g = _grid()
	for i in range(6):
		g.set_filled(Vector3i(i, 0, 0), true)
		g.set_filled(Vector3i(0, i, 0), true)
	check_eq(Rules.full_lines_through(g, [Vector3i(0, 0, 0)]).size(), 2)


func test_each_line_listed_once() -> void:
	var g = _grid()
	for x in range(6):
		g.set_filled(Vector3i(x, 0, 0), true)
	var lines := Rules.full_lines_through(g, [Vector3i(1, 0, 0), Vector3i(2, 0, 0)])
	check_eq(lines.size(), 1)


func test_three_lines_through_one_cell() -> void:
	var g = _grid()
	var hub := Vector3i(2, 3, 5)
	for i in range(6):
		g.set_filled(Vector3i(i, hub.y, hub.z), true)
		g.set_filled(Vector3i(hub.x, i, hub.z), true)
	for h in range(12):
		g.set_filled(Vector3i(hub.x, hub.y, h), true)
	var lines := Rules.full_lines_through(g, [hub])
	check_eq(lines.size(), 3)
	var axes := []
	for line in lines:
		axes.append(line.axis)
		check(hub in line.cells, "axis %d line passes through the cell" % line.axis)
	axes.sort()
	check_eq(axes, [Rules.AXIS_X, Rules.AXIS_Y, Rules.AXIS_H], "one line per axis")


## The scan has two ways round the grid and picks by which is cheaper
## (#368), so the order has to be checked on a full tower too: the test
## above leaves 431 holes and so takes the all-origins path, while this one
## leaves 6 and takes the hole-driven path.
func test_legal_positions_run_from_the_floor_up_on_a_full_tower() -> void:
	var g = _grid()
	for h in range(g.height):
		for y in range(g.depth):
			for x in range(g.width):
				g.set_filled(Vector3i(x, y, h), true)
	# Three pairs of holes, each a spot for a flat 2-bar, at three heights.
	for c in [
		Vector3i(0, 2, 1),
		Vector3i(1, 2, 1),
		Vector3i(0, 0, 3),
		Vector3i(1, 0, 3),
		Vector3i(2, 1, 7),
		Vector3i(3, 1, 7)
	]:
		g.set_filled(c, false)
	check_eq(g.empty_count(), 6, "the tower has only the six holes")

	var positions := Rules.legal_positions(g, _piece(BAR2_X))
	check_eq(positions, [Vector3i(0, 2, 1), Vector3i(0, 0, 3), Vector3i(2, 1, 7)])
	for i in range(1, positions.size()):
		var a := positions[i - 1]
		var b := positions[i]
		check(Vector3i(a.z, a.y, a.x) < Vector3i(b.z, b.y, b.x), "%s comes before %s" % [a, b])


## Whichever way round the grid the scan goes, it must find the same spots in
## the same order. Checked for every piece, on towers from empty to full, on
## a small grid so the suite stays quick.
func test_both_scans_agree_for_every_piece() -> void:
	var rng := RandomNumberGenerator.new()
	var mismatched := 0
	var pieces_seen := 0
	for density in [0.0, 0.2, 0.5, 0.8, 0.95, 1.0]:
		rng.seed = int(density * 100.0) + 1
		var g := Grid.new(4, 4, 6)
		for h in range(g.height):
			for y in range(g.depth):
				for x in range(g.width):
					if rng.randf() < density:
						g.set_filled(Vector3i(x, y, h), true)
		for piece in cfg.pieces:
			var span := Vector3i(
				g.width - piece.size.x + 1, g.depth - piece.size.y + 1, g.height - piece.size.z + 1
			)
			if span.x < 1 or span.y < 1 or span.z < 1:
				# Too big for this grid; the scan must say so without trying.
				if not Rules.legal_positions(g, piece).is_empty():
					mismatched += 1
				continue
			pieces_seen += 1
			var by_origin: Array[Vector3i] = []
			var by_hole: Array[Vector3i] = []
			var any_origin: bool = Rules._scan_origins(g, piece, span, by_origin)
			var any_hole: bool = Rules._scan_holes(g, piece, span, by_hole)
			var picked := Rules.legal_positions(g, piece)
			if by_origin != by_hole or picked != by_origin:
				mismatched += 1
				continue
			# The question-only path (out == null) must agree with the list,
			# in both scans and through has_any_legal.
			var want: bool = not by_origin.is_empty()
			if any_origin != want or any_hole != want:
				mismatched += 1
			elif Rules._scan_origins(g, piece, span, null) != want:
				mismatched += 1
			elif Rules._scan_holes(g, piece, span, null) != want:
				mismatched += 1
			elif Rules.has_any_legal(g, piece) != want:
				mismatched += 1
	check(pieces_seen > 0, "no piece was checked")
	check_eq(mismatched, 0, "pieces where the two scans disagreed")


# main.autoplay_one_move relies on this order.
func test_legal_positions_run_from_the_floor_up() -> void:
	var g = _grid()
	fill(g, [Vector3i(2, 3, 0)])
	var positions := Rules.legal_positions(g, _piece(BAR2_X))
	# 30 floor origins minus the 2 that cover (2, 3, 0), plus 2 resting on it.
	check_eq(positions.size(), 30)
	check_eq(positions[0], Vector3i(0, 0, 0))
	check_eq(positions.slice(-2), [Vector3i(1, 3, 1), Vector3i(2, 3, 1)])
	for i in range(1, positions.size()):
		var a := positions[i - 1]
		var b := positions[i]
		check(Vector3i(a.z, a.y, a.x) < Vector3i(b.z, b.y, b.x), "%s comes before %s" % [a, b])
