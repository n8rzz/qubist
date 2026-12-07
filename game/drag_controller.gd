extends RefCounted
## Dragging a piece from the tray onto the tower: the floating preview, snapping
## to the nearest legal spot and which blocks to fade so they don't hide the ghost.
##
## The game screen routes input here and does the placing itself, when
## `dropped` fires. Reads the screen's game, tower and widgets through `host`,
## since the game is replaced on every new game.
##
## The legal spots are searched for once per drag, not per touch-move (#316),
## and prepare() does that search ahead of the drag, on the game screen's
## quiet frames, so the drag's first frame costs almost nothing (#355).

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
## Drags that started from spots prepare() had already worked out, so no
## search ran on the drag's first frame (#355). For the tests.
var prepared_starts := 0
var _index := -1
var _has_target := false
var _target := Vector3i.ZERO
## Where _find_snap() last landed, meaningful only when it returned true. A
## field rather than part of a returned record because it runs on every
## frame of a drag (#376).
var _snap_origin := Vector3i.ZERO
## The dragged piece's legal origins (before `allowed_origins`) and their
## piece centers in world space, worked out once per drag: the grid can't
## change during a drag (#316). Usually prepare() worked them out before the
## drag began (#355). Never changed in place; see clear().
var _legal: Array[Vector3i] = []
var _centers := PackedVector3Array()
## `_centers` projected into the tower viewport, and the camera state they
## were projected with, held field by field rather than as an array built
## per frame to compare (#376). Projected again only when that state changes.
var _points := PackedVector2Array()
var _points_transform := Transform3D()
var _points_projection := Projection()
var _points_viewport := Vector2.ZERO
## Whether `_points` belongs to an earlier piece, so a new drag projects its
## own spots even when the camera hasn't moved since the last one.
var _points_stale := true
## Spots worked out before the drag by prepare(), so its first frame doesn't
## pay for the search (#355): piece to its Spots, as _spots() returns them.
## Held by reference, never changed in place, so start() can take them
## without a copy.
var _ready_spots := {}
## The grid revision (Grid.revision) `_ready_spots` was worked out from. The
## whole lot is dropped as soon as the tower changes, since a search only
## holds for the grid it ran on.
var _ready_revision := -1


func _init(screen) -> void:
	host = screen


func is_dragging() -> bool:
	return _index >= 0


func start(index: int, finger: Vector2) -> void:
	var started := Time.get_ticks_usec() if PerfCounters.enabled else 0
	_index = index
	host.drag_preview.set_piece(host.game.tray[index], host.tower.rig.view_step())
	host.drag_preview.visible = true
	host.tray_previews[index].modulate.a = 0.25
	_cache_snaps(host.game.tray[index])
	update(finger)
	if PerfCounters.enabled:
		PerfCounters.set_value(PerfCounters.DRAG_START_USEC, Time.get_ticks_usec() - started)


func update(finger: Vector2) -> void:
	var preview = host.drag_preview
	var lifted := finger - Vector2(0, LIFT)
	preview.position = lifted - preview.size * 0.5

	var rect: Rect2 = host.viewport_box.get_global_rect()
	var found := rect.has_point(lifted) and _find_snap(lifted - rect.position)
	var origin := _snap_origin if found else Vector3i.ZERO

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
	# Dropped, not emptied: the spots may be an entry of `_ready_spots`, and
	# clearing one in place would empty the prepared entry with it.
	_legal = []
	_centers = PackedVector3Array()
	_points.clear()
	_points_stale = true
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


## Works out one tray piece's spots before it is dragged, so the drag's first
## frame doesn't run the search (#355). The game screen calls it on quiet
## frames; it does at most one piece per call and returns true when it did
## one, so a caller can tell when there is nothing left to prepare.
##
## Everything prepared is dropped as soon as the grid changes, so a piece
## placed or a line cleared is never snapped against a stale tower.
func prepare() -> bool:
	if host.game == null or host.game.is_over:
		return false
	var grid = host.game.grid
	if grid.revision != _ready_revision:
		_ready_revision = grid.revision
		_ready_spots = {}
	for piece in host.game.tray:
		if piece == null or _ready_spots.has(piece):
			continue
		_ready_spots[piece] = _spots(piece, PerfCounters.SPOTS_PREPARED)
		return true
	return false


## Rules.legal_positions, timed and counted for the snap monitors. `count`
## is the count to bump: a search at a drag's start or one prepare() ran
## ahead of time.
func _legal_positions(piece, count := PerfCounters.SNAP_SEARCHES) -> Array[Vector3i]:
	var started := Time.get_ticks_usec() if PerfCounters.enabled else 0
	var legal := Rules.legal_positions(host.game.grid, piece)
	if PerfCounters.enabled:
		PerfCounters.set_value(PerfCounters.SNAP_SEARCH_USEC, Time.get_ticks_usec() - started)
		PerfCounters.bump(count)
	return legal


## Where a piece may go and each spot's piece center in world space, the
## two lined up by index. Named fields rather than a two-element array, so a
## typo in an index is a compile error (#376).
class Spots:
	var origins: Array[Vector3i] = []
	var centers := PackedVector3Array()

	func _init(for_origins: Array[Vector3i], for_centers: PackedVector3Array) -> void:
		origins = for_origins
		centers = for_centers


## Where `piece` may go and each spot's piece center. Neither field is
## changed afterwards, so a prepared pair can be handed straight to a drag.
func _spots(piece, count := PerfCounters.SNAP_SEARCHES) -> Spots:
	var legal := _legal_positions(piece, count)
	# The search already knows whether the piece fits anywhere, so hand that
	# to the memo and the game-over check won't ask again (#368).
	host.game.fit_memo.note(host.game.grid, piece, not legal.is_empty())
	var centers := PackedVector3Array()
	centers.resize(legal.size())
	for i in range(legal.size()):
		centers[i] = ViewMath.cells_center(piece.cells_at(legal[i]), host.config.grid_size)
	return Spots.new(legal, centers)


## Takes the spots for `piece` for the whole drag: prepare()'s, when it got
## to this piece and the tower hasn't changed since, or a fresh search. The
## screen points are projected on the first search.
func _cache_snaps(piece) -> void:
	var ready: Spots = null
	if _ready_revision == host.game.grid.revision:
		ready = _ready_spots.get(piece)
	if ready == null:
		ready = _spots(piece)
	else:
		prepared_starts += 1
	_legal = ready.origins
	_centers = ready.centers
	_points.clear()
	_points_stale = true


## Whether what the tower's projection depends on has changed since the
## points were projected, remembering what it is now either way: the
## camera's transform (with the shake offsets), its projection (zoom) and
## the viewport size. Changes while the view turns, zooms or shakes.
func _view_moved() -> bool:
	var tower = host.tower
	var camera = tower.rig.camera
	var transform: Transform3D = camera.get_camera_transform()
	var projection: Projection = camera.get_camera_projection()
	var viewport: Vector2 = tower.get_viewport().get_visible_rect().size
	var moved := (
		transform != _points_transform
		or projection != _points_projection
		or viewport != _points_viewport
	)
	_points_transform = transform
	_points_projection = projection
	_points_viewport = viewport
	return moved


## Projects the cached centers again if the camera moved since the last time.
func _update_points() -> void:
	var moved := _view_moved()
	if not moved and not _points_stale and _points.size() == _centers.size():
		return
	_points_stale = false
	_points.resize(_centers.size())
	for i in range(_centers.size()):
		_points[i] = host.tower.project_point(_centers[i])
	projections += 1


## Snaps to the nearest legal origin whose piece center projects within
## SNAP_RADIUS of `point` (in the tower viewport), from the spots cached in
## start(). Returns whether there was one and, when there was, leaves it in
## `_snap_origin`.
##
## The origin comes back in a field rather than a returned record because a
## drag calls this on every frame, and a record would allocate on each of
## them (#376).
func _find_snap(point: Vector2) -> bool:
	_update_points()
	var best_distance := SNAP_RADIUS
	var found := false
	var count := 0
	for i in range(_legal.size()):
		if allowed_origins != null and not _legal[i] in allowed_origins:
			continue
		count += 1
		var d: float = _points[i].distance_to(point)
		if d < best_distance:
			best_distance = d
			_snap_origin = _legal[i]
			found = true
	PerfCounters.set_value(PerfCounters.SNAP_ORIGINS, count)
	return found
