extends RefCounted
## Dragging a piece from the tray onto the tower: the floating preview, snapping
## to the nearest legal spot and which blocks to fade so they don't hide the ghost.
##
## The game screen routes input here and does the placing itself, when
## `dropped` fires. Reads the screen's game, tower and widgets through `host`,
## since the game is replaced on every new game.

## The ghost moved, appeared or went away, so the blocks need redrawing.
signal target_changed
## The piece was let go over a legal spot.
signal dropped(index: int, origin: Vector3i)

const Rules := preload("res://core/rules.gd")
const PerfCounters := preload("res://game/perf_counters.gd")
const ViewMath := preload("res://game/view_math.gd")

## A dragged piece floats this far above the finger so the finger doesn't
## cover it.
const LIFT := 64.0
## How close, in points, the finger must be to a legal spot for the ghost to
## snap to it.
const SNAP_RADIUS := 72.0
## Screen distance, in cubes, within which a nearer block counts as hiding
## the ghost.
const OCCLUDE_RADIUS := 1.1

## The game screen (game/main.gd).
var host
## Where the piece may snap: null for any legal spot, or a list of origins
## (the tutorial's target, #29). An empty list lets it snap nowhere.
var allowed_origins = null
## Times the cached snap centers were projected to the screen: once per drag,
## plus once each time the camera moved mid-drag. For the tests.
var projections := 0
var _index := -1
var _has_target := false
var _target := Vector3i.ZERO
## The dragged piece's legal origins (before `allowed_origins`) and their
## piece centers in world space, worked out once in start(): the grid can't
## change during a drag (#316).
var _legal: Array[Vector3i] = []
var _centers := PackedVector3Array()
## `_centers` projected into the tower viewport, and the camera state they
## were projected with. Projected again only when that state changes.
var _points := PackedVector2Array()
var _points_view: Array = []


func _init(screen) -> void:
	host = screen


func is_dragging() -> bool:
	return _index >= 0


func start(index: int, finger: Vector2) -> void:
	_index = index
	host.drag_preview.set_piece(host.game.tray[index], host.tower.rig.view_step())
	host.drag_preview.visible = true
	host.tray_previews[index].modulate.a = 0.25
	_cache_snaps(host.game.tray[index])
	update(finger)


func update(finger: Vector2) -> void:
	var preview = host.drag_preview
	var lifted := finger - Vector2(0, LIFT)
	preview.position = lifted - preview.size * 0.5

	var rect: Rect2 = host.viewport_box.get_global_rect()
	var over_tower := rect.has_point(lifted)
	var found := false
	var origin := Vector3i.ZERO
	if over_tower:
		var snap: Array = _find_snap(lifted - rect.position)
		found = snap[0]
		origin = snap[1]

	if found != _has_target or origin != _target:
		_has_target = found
		_target = origin
		if found:
			host.tower.show_ghost(host.game.tray[_index].cells_at(origin))
		else:
			host.tower.hide_ghost()
		target_changed.emit()

	preview.modulate.a = 0.55 if found else 1.0
	preview.queue_redraw()


## Lets go at `finger`. Emits `dropped` if the piece was over a legal spot.
func end(finger: Vector2) -> void:
	update(finger)
	var index := _index
	var place := _has_target
	var origin := _target
	clear()
	if place:
		dropped.emit(index, origin)


## Drops the piece back in the tray without placing it.
func clear() -> void:
	if _index >= 0 and _index < host.tray_previews.size():
		host.tray_previews[_index].modulate.a = 1.0
	_index = -1
	_has_target = false
	_legal.clear()
	_centers.clear()
	_points.clear()
	_points_view = []
	if host.drag_preview != null:
		host.drag_preview.visible = false
	if host.tower != null:
		host.tower.hide_ghost()


## Adds to `faded` the cells of `filled` that sit in front of the ghost and
## would hide it. Does nothing unless the piece is snapped to a spot.
func fade_occluders(faded: Dictionary, filled: Array) -> void:
	if _index < 0 or not _has_target:
		return
	var tower = host.tower
	var ghost: Array = host.game.tray[_index].cells_at(_target)
	var radius: float = tower.cube_pixels() * OCCLUDE_RADIUS
	var ghost_points: Array = []
	var ghost_depths: Array = []
	for q in ghost:
		ghost_points.append(tower.project_cell(q))
		ghost_depths.append(tower.depth_of(q))
	for c in filled:
		if faded.has(c):
			continue
		var p: Vector2 = tower.project_cell(c)
		var depth: float = tower.depth_of(c)
		for i in range(ghost.size()):
			if depth < ghost_depths[i] and p.distance_to(ghost_points[i]) < radius:
				faded[c] = true
				break


## The legal origins the piece may snap to, after `allowed_origins`.
func snap_origins(piece) -> Array[Vector3i]:
	var legal := _legal_positions(piece)
	if allowed_origins == null:
		return legal
	var out: Array[Vector3i] = []
	for origin in legal:
		if origin in allowed_origins:
			out.append(origin)
	return out


## Rules.legal_positions, timed and counted for the snap monitors.
func _legal_positions(piece) -> Array[Vector3i]:
	var started := Time.get_ticks_usec() if PerfCounters.enabled else 0
	var legal := Rules.legal_positions(host.game.grid, piece)
	if PerfCounters.enabled:
		PerfCounters.set_value(PerfCounters.SNAP_SEARCH_USEC, Time.get_ticks_usec() - started)
		PerfCounters.bump(PerfCounters.SNAP_SEARCHES)
	return legal


## Works out where `piece` may go and each spot's piece center, for the
## whole drag. The screen points are projected on the first search.
func _cache_snaps(piece) -> void:
	_legal = _legal_positions(piece)
	_centers.resize(_legal.size())
	for i in range(_legal.size()):
		_centers[i] = ViewMath.cells_center(piece.cells_at(_legal[i]), host.config.grid_size)
	_points.clear()
	_points_view = []


## What the tower's projection depends on: the camera's transform (with the
## shake offsets), its projection (zoom) and the viewport size. Changes while
## the view turns, zooms or shakes.
func _view_state() -> Array:
	var tower = host.tower
	var camera = tower.rig.camera
	return [
		camera.get_camera_transform(),
		camera.get_camera_projection(),
		tower.get_viewport().get_visible_rect().size,
	]


## Projects the cached centers again if the camera moved since the last time.
func _update_points() -> void:
	var view := _view_state()
	if view == _points_view and _points.size() == _centers.size():
		return
	_points_view = view
	_points.resize(_centers.size())
	for i in range(_centers.size()):
		_points[i] = host.tower.project_point(_centers[i])
	projections += 1


## Nearest legal origin whose piece center projects within SNAP_RADIUS of
## `point` (in the tower viewport). Returns [found: bool, origin: Vector3i].
## Uses the spots cached in start().
func _find_snap(point: Vector2) -> Array:
	_update_points()
	var best_distance := SNAP_RADIUS
	var best := Vector3i.ZERO
	var found := false
	var count := 0
	for i in range(_legal.size()):
		if allowed_origins != null and not _legal[i] in allowed_origins:
			continue
		count += 1
		var d: float = _points[i].distance_to(point)
		if d < best_distance:
			best_distance = d
			best = _legal[i]
			found = true
	PerfCounters.set_value(PerfCounters.SNAP_ORIGINS, count)
	return [found, best]
