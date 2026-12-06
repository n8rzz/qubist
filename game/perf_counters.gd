extends RefCounted
## Game-side counters for the custom monitors (#327), kept in static vars so
## any script can bump one without a reference to the monitor node.
##
## Everything here does nothing until `enabled` is set, which only
## game/custom_monitors.gd does, in debug builds with a screen. A hook in a
## hot path costs one static call and one bool check in release builds.
##
## Three kinds of value:
## - Counts (`bump`): events since the monitor last took them. The monitor
##   turns them into a rate once a second (`take_counts`).
## - Values (`set_value`): the last reading, such as how long the last snap
##   search took.
## - Frame totals (`add_this_frame`): summed over one frame and read back as 0
##   once nothing has added to them for a frame, such as how many petals
##   were drawn.

## Count names, so hooks and the monitor can't drift apart.
const TOWER_RENDERS := "tower_renders"
const SNAP_SEARCHES := "snap_searches"
const SPOTS_PREPARED := "spots_prepared"
const SKY_SHAPE_REBUILDS := "sky_shape_rebuilds"
const ISLAND_MESH_REBUILDS := "island_mesh_rebuilds"
const LABEL_UPDATES := "label_updates"
## Value names.
const SNAP_ORIGINS := "snap_origins"
const SNAP_SEARCH_USEC := "snap_search_usec"
const DRAG_START_USEC := "drag_start_usec"
## Frame total names.
const SKY_FALLING := "sky_falling"

static var enabled := false
static var _counts := {}
static var _values := {}
## Frame total name to [process frame, total].
static var _frame_totals := {}


## Adds `by` to count `key`.
static func bump(key: String, by := 1) -> void:
	if enabled:
		_counts[key] = int(_counts.get(key, 0)) + by


## Every count since the last call, then starts them over.
static func take_counts() -> Dictionary:
	var out := _counts
	_counts = {}
	return out


static func set_value(key: String, value: float) -> void:
	if enabled:
		_values[key] = value


static func value(key: String) -> float:
	return float(_values.get(key, 0.0))


## Adds `amount` to this frame's total for `key`.
static func add_this_frame(key: String, amount: float) -> void:
	if not enabled:
		return
	var frame := Engine.get_process_frames()
	var entry: Array = _frame_totals.get(key, [-1, 0.0])
	if entry[0] != frame:
		entry = [frame, 0.0]
	entry[1] += amount
	_frame_totals[key] = entry


## This frame's total for `key`, or the last frame's while this one has
## nothing yet. 0 once nothing has added to it for a whole frame.
static func frame_total(key: String) -> float:
	var entry: Array = _frame_totals.get(key, [-1, 0.0])
	return entry[1] if Engine.get_process_frames() - int(entry[0]) <= 1 else 0.0


## Clears everything and turns the counters off.
static func reset() -> void:
	enabled = false
	_counts = {}
	_values = {}
	_frame_totals = {}
