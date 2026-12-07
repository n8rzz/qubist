extends "res://tests/q_test.gd"
## The drag's snap cache (#316): legal spots worked out once per drag, screen
## points projected again only when the camera moves, and the same snap as
## searching from scratch. The game screen is faked; smoke_main.gd drives the
## real one.

const Config := preload("res://core/config.gd")
const Game := preload("res://core/game.gd")
const Rules := preload("res://core/rules.gd")
const DragController := preload("res://game/drag_controller.gd")
const PerfCounters := preload("res://game/perf_counters.gd")
const ViewMath := preload("res://game/view_math.gd")

const VIEW_SIZE := Vector2(400, 400)
const PROBE_STEP := 16


## A camera whose view is a yaw and a zoom, with the two Camera3D methods the
## drag reads to notice a move.
class FakeCamera:
	extends RefCounted
	var yaw := 0.6
	var zoom := 17.0

	func get_camera_transform() -> Transform3D:
		return Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)

	func get_camera_projection() -> Projection:
		return Projection.create_orthogonal_aspect(zoom, 1.0, 0.1, 200.0, false)


class FakeRig:
	extends RefCounted
	var camera := FakeCamera.new()

	func view_step() -> int:
		return 0


class FakeViewport:
	extends RefCounted
	var size := VIEW_SIZE

	func get_visible_rect() -> Rect2:
		return Rect2(Vector2.ZERO, size)


class FakeTower:
	extends RefCounted
	var rig := FakeRig.new()
	var viewport := FakeViewport.new()
	var ghost: Array = []

	func get_viewport() -> FakeViewport:
		return viewport

	func project_point(p: Vector3) -> Vector2:
		var cam: FakeCamera = rig.camera
		var q := Basis(Vector3.UP, -cam.yaw) * p
		var scale := viewport.size.y / cam.zoom
		return viewport.size * 0.5 + Vector2(q.x, -q.y + q.z * 0.5) * scale

	func show_ghost(cells: Array) -> void:
		ghost = cells

	func hide_ghost() -> void:
		ghost = []


class FakePreview:
	extends RefCounted
	var visible := false
	var position := Vector2.ZERO
	var size := Vector2(40, 40)
	var modulate := Color.WHITE

	func set_piece(_piece, _step: int) -> void:
		pass

	func queue_redraw() -> void:
		pass


class FakeBox:
	extends RefCounted

	func get_global_rect() -> Rect2:
		return Rect2(Vector2.ZERO, VIEW_SIZE)


class FakeHost:
	extends RefCounted
	var config := Config.new()
	var game
	var tower := FakeTower.new()
	var drag_preview := FakePreview.new()
	var tray_previews := [FakePreview.new(), FakePreview.new(), FakePreview.new()]
	var viewport_box := FakeBox.new()


## A host over a started game with a few cubes on the bottom layer, so some
## spots are blocked and others sit on top.
func _host() -> FakeHost:
	var host := FakeHost.new()
	host.game = Game.new(host.config, 316)
	host.game.start()
	host.game.grid.clear_all()
	fill(
		host.game.grid, [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(2, 3, 0), Vector3i(4, 4, 0)]
	)
	host.game.tray = [BAR2_X, "cube2", BAR4_UP].map(func(k): return find_piece(host.config, k))
	return host


## The snap search as it was before the cache: legal_positions and a fresh
## projection of every spot.
func _uncached_snap(drag, piece, point: Vector2) -> Array:
	var host = drag.host
	var best_distance := DragController.SNAP_RADIUS
	var best := Vector3i.ZERO
	var found := false
	for origin in Rules.legal_positions(host.game.grid, piece):
		if drag.allowed_origins != null and not origin in drag.allowed_origins:
			continue
		var center := ViewMath.cells_center(piece.cells_at(origin), host.config.grid_size)
		var d: float = host.tower.project_point(center).distance_to(point)
		if d < best_distance:
			best_distance = d
			best = origin
			found = true
	return [found, best]


## The finger position that puts the lifted piece on `origin`'s center.
func _finger_on(host: FakeHost, piece, origin: Vector3i) -> Vector2:
	var center := ViewMath.cells_center(piece.cells_at(origin), host.config.grid_size)
	return host.tower.project_point(center) + Vector2(0, DragController.LIFT)


## Probes the whole viewport and checks the cached search agrees with the
## uncached one everywhere.
func _check_same_as_uncached(drag, piece, note: String) -> void:
	var mismatches := 0
	var snapped := 0
	for y in range(0, int(VIEW_SIZE.y), PROBE_STEP):
		for x in range(0, int(VIEW_SIZE.x), PROBE_STEP):
			var point := Vector2(x, y)
			var found: bool = drag._find_snap(point)
			var fresh := _uncached_snap(drag, piece, point)
			if found != fresh[0] or (found and drag._snap_origin != fresh[1]):
				mismatches += 1
			if fresh[0]:
				snapped += 1
	check_eq(mismatches, 0, note)
	check(snapped > 0, "%s: some probe should snap" % note)


func test_legal_spots_are_scanned_once_per_drag() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var piece = host.game.tray[0]
	PerfCounters.enabled = true
	PerfCounters.take_counts()
	drag.start(0, Vector2(100, 200))
	for i in 30:
		drag.update(Vector2(100 + i * 9, 120 + i * 7))
	var counts := PerfCounters.take_counts()
	var origins := PerfCounters.value(PerfCounters.SNAP_ORIGINS)
	PerfCounters.reset()
	check_eq(int(counts.get(PerfCounters.SNAP_SEARCHES, 0)), 1, "legal_positions runs")
	check_eq(drag.projections, 1, "projections with the camera still")
	check_eq(int(origins), Rules.legal_positions(host.game.grid, piece).size(), "snap_origins")


func test_a_camera_move_reprojects_the_spots() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var piece = host.game.tray[0]
	var cam: FakeCamera = host.tower.rig.camera
	drag.start(0, Vector2(200, 300))
	check_eq(drag.projections, 1)

	cam.zoom = 12.0
	drag.update(Vector2(210, 300))
	check_eq(drag.projections, 2, "after a zoom")
	drag.update(Vector2(220, 300))
	check_eq(drag.projections, 2, "nothing moved since")

	cam.yaw += 0.3
	var origin: Vector3i = Rules.legal_positions(host.game.grid, piece)[5]
	drag.update(_finger_on(host, piece, origin))
	check_eq(drag.projections, 3, "after a turn")
	check(drag._has_target, "snaps after the turn")
	check_eq(drag._target, origin, "snaps to the spot under the finger in the new view")

	host.tower.viewport.size = Vector2(300, 500)
	drag.update(Vector2(220, 300))
	check_eq(drag.projections, 4, "after the viewport resized")


func test_cached_snap_matches_the_uncached_search() -> void:
	var host := _host()
	var cam: FakeCamera = host.tower.rig.camera
	for slot in range(host.game.tray.size()):
		var drag := DragController.new(host)
		var piece = host.game.tray[slot]
		drag.start(slot, Vector2.ZERO)
		_check_same_as_uncached(drag, piece, "slot %d" % slot)
		cam.zoom = 11.0
		cam.yaw += 0.4
		_check_same_as_uncached(drag, piece, "slot %d after a camera move" % slot)
		cam.zoom = 17.0
		drag.clear()


func test_allowed_origins_still_limit_the_cached_spots() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var piece = host.game.tray[0]
	var legal := Rules.legal_positions(host.game.grid, piece)
	drag.allowed_origins = [legal[3]]
	drag.start(0, Vector2.ZERO)
	_check_same_as_uncached(drag, piece, "one allowed spot")
	drag.update(_finger_on(host, piece, legal[4]))
	check(drag._target != legal[4] or not drag._has_target, "a spot not allowed")
	drag.update(_finger_on(host, piece, legal[3]))
	check(drag._has_target and drag._target == legal[3], "the allowed spot")
	# The tutorial widens the list once the target is found, which can be
	# mid-drag.
	drag.allowed_origins = null
	drag.update(_finger_on(host, piece, legal[4]))
	check(drag._has_target and drag._target == legal[4], "any spot once the limit lifts")
	drag.allowed_origins = []
	drag.update(_finger_on(host, piece, legal[4]))
	check(not drag._has_target, "an empty list snaps nowhere")


func test_clear_drops_the_cache_and_the_next_drag_sees_the_new_grid() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var piece = host.game.tray[0]
	var origin: Vector3i = Rules.legal_positions(host.game.grid, piece)[0]
	drag.start(0, _finger_on(host, piece, origin))
	check(drag._has_target and drag._target == origin, "snaps before the spot fills")
	drag.clear()
	check(drag._legal.is_empty() and drag._points.is_empty(), "clear empties the cache")

	fill(host.game.grid, piece.cells_at(origin))
	drag.start(0, _finger_on(host, piece, origin))
	check(not drag._has_target or drag._target != origin, "the filled spot is gone")
	check_eq(drag.projections, 2, "one projection per drag")
	_check_same_as_uncached(drag, piece, "the second drag")
	drag.clear()


## prepare() works out one tray piece per call and stops once it has them
## all, so the game screen can call it every quiet frame (#355).
func test_prepare_does_one_piece_per_call() -> void:
	var host := _host()
	var drag := DragController.new(host)
	PerfCounters.enabled = true
	PerfCounters.take_counts()
	for i in range(host.game.tray.size()):
		check(drag.prepare(), "call %d prepares a piece" % i)
	check(not drag.prepare(), "nothing left to prepare")
	var counts := PerfCounters.take_counts()
	PerfCounters.reset()
	check_eq(
		int(counts.get(PerfCounters.SPOTS_PREPARED, 0)),
		host.game.tray.size(),
		"one search per piece, counted apart from the drag's own"
	)
	check_eq(int(counts.get(PerfCounters.SNAP_SEARCHES, 0)), 0, "no drag-start search")


## The whole point: a drag that starts on prepared spots runs no search on
## its first frame, and snaps exactly where a searching drag would.
func test_a_prepared_drag_starts_without_a_search() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var piece = host.game.tray[0]
	while drag.prepare():
		pass
	PerfCounters.enabled = true
	PerfCounters.take_counts()
	var origin: Vector3i = Rules.legal_positions(host.game.grid, piece)[4]
	drag.start(0, _finger_on(host, piece, origin))
	var counts := PerfCounters.take_counts()
	var start_usec := PerfCounters.value(PerfCounters.DRAG_START_USEC)
	PerfCounters.reset()
	check_eq(int(counts.get(PerfCounters.SNAP_SEARCHES, 0)), 0, "the start searched nothing")
	check_eq(drag.prepared_starts, 1, "the start used the prepared spots")
	check(start_usec > 0.0, "the start's own cost is measured")
	check(drag._has_target and drag._target == origin, "snaps to the spot under the finger")
	_check_same_as_uncached(drag, piece, "a prepared drag")


## Prepared spots only hold for the tower they were worked out on, so a
## placement drops them and the next drag searches again (#355).
func test_a_changed_tower_drops_the_prepared_spots() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var piece = host.game.tray[0]
	while drag.prepare():
		pass
	var origin: Vector3i = Rules.legal_positions(host.game.grid, piece)[0]
	fill(host.game.grid, piece.cells_at(origin))
	PerfCounters.enabled = true
	PerfCounters.take_counts()
	drag.start(0, _finger_on(host, piece, origin))
	var counts := PerfCounters.take_counts()
	PerfCounters.reset()
	check_eq(int(counts.get(PerfCounters.SNAP_SEARCHES, 0)), 1, "it searched the new tower")
	check_eq(drag.prepared_starts, 0, "the stale spots were not used")
	check(not drag._has_target or drag._target != origin, "the filled spot is gone")
	_check_same_as_uncached(drag, piece, "after the tower changed")
	drag.clear()
	check(drag.prepare(), "prepare starts over on the new tower")


## clear() drops the drag's spots without emptying the prepared entry they
## came from, so the next drag can still start without a search.
func test_clear_leaves_the_prepared_spots_alone() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var piece = host.game.tray[0]
	while drag.prepare():
		pass
	var legal := Rules.legal_positions(host.game.grid, piece)
	drag.start(0, Vector2.ZERO)
	drag.clear()
	check(drag._legal.is_empty(), "the drag's own spots are dropped")
	drag.start(0, _finger_on(host, piece, legal[2]))
	check_eq(drag.prepared_starts, 2, "the second drag is prepared too")
	check_eq(drag._legal.size(), legal.size(), "with every spot still in the cache")
	check(drag._has_target and drag._target == legal[2], "and it still snaps")
	drag.clear()


## The search prepare() runs already knows whether a piece fits, so it hands
## that to the game's memo and the game-over check doesn't ask again (#368).
func test_prepare_feeds_the_fit_memo() -> void:
	var host := _host()
	var drag := DragController.new(host)
	var memo = host.game.fit_memo
	# start() deals and then checks for game over, so the memo already holds
	# that deal's answers: the two share it.
	check(memo.size() > 0, "the deal's answers were not kept")

	# Move the tower on, which voids them, and let prepare() fill it again.
	host.game.grid.set_filled(Vector3i(0, 0, 0), true)
	while drag.prepare():
		pass
	check_eq(memo.size(), host.game.tray.size(), "one answer per tray piece")

	# Every answer the memo took from the search agrees with Rules.
	for piece in host.game.tray:
		check_eq(
			memo.has_any_legal(host.game.grid, piece),
			Rules.has_any_legal(host.game.grid, piece),
			"%s: the noted answer disagrees with Rules" % piece.id
		)

	# And the game-over check now costs no search at all.
	PerfCounters.enabled = true
	PerfCounters.take_counts()
	check(not host.game.check_game_over(), "the game ended with pieces that fit")
	var counts := PerfCounters.take_counts()
	PerfCounters.reset()
	check_eq(int(counts.get(PerfCounters.SNAP_SEARCHES, 0)), 0, "the check ran a search")


## A game that is over is never dragged, so there is nothing to prepare.
func test_prepare_stops_on_a_finished_game() -> void:
	var host := _host()
	var drag := DragController.new(host)
	host.game.is_over = true
	check(not drag.prepare(), "nothing prepared once the game is over")
