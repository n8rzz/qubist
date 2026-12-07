extends Node
## Qubist's own counters in the editor's Debugger › Monitors tab (#327),
## next to the engine's, in debug builds only. Each is tied to a cost the
## perf fixes (#313–#320) are meant to change. The perf monitor reads the
## main ones for its `[perf]` lines and perf.csv.
##
## Counts that hooks bump through PerfCounters are turned into per-second
## rates here, once a second, so the hooks add no per-frame work. Every
## monitor returns 0 when what it counts isn't there (no drag, the tower
## hidden on Home). See docs/performance.md for what each one tells you.

const PerfCounters := preload("res://game/perf_counters.gd")
const SkyView := preload("res://game/sky_view.gd")

## Monitor id to the method that returns its value.
const MONITORS := {
	"qubist/tower/solid_cubes": "_solid_cubes",
	"qubist/tower/crumbling_cubes": "_crumbling_cubes",
	"qubist/tower/rubble": "_rubble",
	"qubist/tower/faded_cubes": "_faded_cubes",
	"qubist/tower/clearing_cubes": "_clearing_cubes",
	"qubist/tower/renders_per_sec": "_tower_renders_per_sec",
	"qubist/drag/snap_origins": "_snap_origins",
	"qubist/drag/snap_searches_per_sec": "_snap_searches_per_sec",
	"qubist/drag/snap_search_usec": "_snap_search_usec",
	"qubist/drag/spots_prepared_per_sec": "_spots_prepared_per_sec",
	"qubist/drag/start_usec": "_drag_start_usec",
	"qubist/sky/falling": "_sky_falling",
	"qubist/sky/crossfading": "_sky_crossfading",
	"qubist/sky/shape_rebuilds_per_sec": "_sky_shape_rebuilds_per_sec",
	"qubist/island/mesh_rebuilds_per_sec": "_island_mesh_rebuilds_per_sec",
	"qubist/ui/label_updates_per_sec": "_label_updates_per_sec",
	"qubist/frame/max_fps": "_max_fps",
	"qubist/frame/tweens": "_tweens",
}
## How often counts are turned into rates.
const RATE_SECONDS := 1.0

## The monitors registered by a CustomMonitors now in the tree, if any. A
## second one entering takes them over, so only one ever owns them.
static var _owner_id := 0

## The game screen (game/main.gd), for the tower and the drag. May be null:
## the tower and drag monitors then read 0.
var host
## Count name to its rate over the last RATE_SECONDS.
var _rates := {}
var _rate_started_usec := 0


func _init(p_host = null) -> void:
	host = p_host
	name = "CustomMonitors"
	# Just before the perf monitor (1000000), so the rates it samples are
	# up to date, and after everyone else's _process.
	process_priority = 999999


func _enter_tree() -> void:
	for id in MONITORS:
		if Performance.has_custom_monitor(id):
			Performance.remove_custom_monitor(id)
		Performance.add_custom_monitor(id, Callable(self, MONITORS[id]))
	_owner_id = get_instance_id()
	PerfCounters.enabled = true
	PerfCounters.take_counts()
	_rates.clear()
	_rate_started_usec = Time.get_ticks_usec()


func _exit_tree() -> void:
	if _owner_id == get_instance_id():
		unregister()


func _notification(what: int) -> void:
	# Freed without leaving the tree: don't leave monitors calling a dead node.
	if what == NOTIFICATION_PREDELETE and _owner_id == get_instance_id():
		unregister()


## Removes every monitor and turns the counters off.
static func unregister() -> void:
	for id in MONITORS:
		if Performance.has_custom_monitor(id):
			Performance.remove_custom_monitor(id)
	_owner_id = 0
	PerfCounters.reset()


## True while this node's monitors are the registered ones.
func is_registered() -> bool:
	return _owner_id == get_instance_id() and Performance.has_custom_monitor(MONITORS.keys()[0])


func _process(_delta: float) -> void:
	if _tower_renders_this_frame():
		PerfCounters.bump(PerfCounters.TOWER_RENDERS)
	var seconds := (Time.get_ticks_usec() - _rate_started_usec) / 1000000.0
	if seconds >= RATE_SECONDS:
		update_rates(seconds)


## Turns the counts since the last call into rates over `seconds`.
func update_rates(seconds: float) -> void:
	_rates.clear()
	var counts := PerfCounters.take_counts()
	for key in counts:
		_rates[key] = counts[key] / seconds if seconds > 0.0 else 0.0
	_rate_started_usec = Time.get_ticks_usec()


func rate(key: String) -> float:
	return float(_rates.get(key, 0.0))


## The tower view, or null when it's hidden.
func _tower():
	if host == null or host.tower == null or not _tower_shown():
		return null
	return host.tower


## The tower's SubViewport is on screen (not under Home).
func _tower_shown() -> bool:
	var box = host.viewport_box if host != null else null
	return box != null and (box as CanvasItem).is_visible_in_tree()


## Whether the tower's SubViewport will render this frame, from its update
## mode, so a change to when it renders (#313) shows up here.
func _tower_renders_this_frame() -> bool:
	if not _tower_shown() or host.viewport_box.get_child_count() == 0:
		return false
	var sub := host.viewport_box.get_child(0) as SubViewport
	if sub == null:
		return false
	return sub.render_target_update_mode != SubViewport.UPDATE_DISABLED


func _dragging() -> bool:
	return host != null and host.drag != null and host.drag.is_dragging()


func _solid_cubes() -> int:
	var tower = _tower()
	return tower.solid_count() if tower != null else 0


func _crumbling_cubes() -> int:
	var tower = _tower()
	return tower.crumble.crumbling_count() if tower != null else 0


func _rubble() -> int:
	var tower = _tower()
	return tower.crumble.rubble_count() if tower != null else 0


func _faded_cubes() -> int:
	var tower = _tower()
	return tower.faded_count() if tower != null else 0


func _clearing_cubes() -> int:
	var tower = _tower()
	return tower.burst.clearing_count() if tower != null else 0


func _tower_renders_per_sec() -> float:
	return rate(PerfCounters.TOWER_RENDERS)


func _snap_origins() -> int:
	return int(PerfCounters.value(PerfCounters.SNAP_ORIGINS)) if _dragging() else 0


func _snap_searches_per_sec() -> float:
	return rate(PerfCounters.SNAP_SEARCHES)


func _snap_search_usec() -> float:
	return PerfCounters.value(PerfCounters.SNAP_SEARCH_USEC) if _dragging() else 0.0


func _spots_prepared_per_sec() -> float:
	return rate(PerfCounters.SPOTS_PREPARED)


func _drag_start_usec() -> float:
	return PerfCounters.value(PerfCounters.DRAG_START_USEC) if _dragging() else 0.0


func _sky_falling() -> int:
	return int(PerfCounters.frame_total(PerfCounters.SKY_FALLING))


func _sky_crossfading() -> int:
	return 1 if SkyView.is_fading() else 0


func _sky_shape_rebuilds_per_sec() -> float:
	return rate(PerfCounters.SKY_SHAPE_REBUILDS)


func _island_mesh_rebuilds_per_sec() -> float:
	return rate(PerfCounters.ISLAND_MESH_REBUILDS)


func _label_updates_per_sec() -> float:
	return rate(PerfCounters.LABEL_UPDATES)


func _max_fps() -> int:
	return Engine.max_fps


func _tweens() -> int:
	return get_tree().get_processed_tweens().size() if is_inside_tree() else 0
