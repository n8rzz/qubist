extends "res://tests/q_test.gd"

const CustomMonitors := preload("res://game/custom_monitors.gd")
const PerfCounters := preload("res://game/perf_counters.gd")
const PerfWindow := preload("res://game/perf_window.gd")


## The test runner has no running tree, so entering and leaving it is
## called by hand.
func _enter(node: Node) -> void:
	node._enter_tree()


func _leave(node: Node) -> void:
	node._exit_tree()


func _registered() -> Array[String]:
	var out: Array[String] = []
	for id in CustomMonitors.MONITORS:
		if Performance.has_custom_monitor(id):
			out.append(id)
	return out


func _cleanup() -> void:
	CustomMonitors.unregister()


func test_monitors_are_named_and_backed() -> void:
	var node := CustomMonitors.new()
	for id in CustomMonitors.MONITORS:
		check(id.begins_with("qubist/"), "%s should be under qubist/" % id)
		check(node.has_method(CustomMonitors.MONITORS[id]), "%s has no method" % id)
	node.free()


func test_registers_on_enter_and_removes_on_exit() -> void:
	_cleanup()
	var node := CustomMonitors.new()
	_enter(node)
	check_eq(_registered().size(), CustomMonitors.MONITORS.size(), "every monitor registered")
	check(node.is_registered(), "the node owns its monitors")
	check(PerfCounters.enabled, "entering turns the counters on")
	for id in CustomMonitors.MONITORS:
		var value = Performance.get_custom_monitor(id)
		check(value is int or value is float, "%s should return a number" % id)
	_leave(node)
	check_eq(_registered().size(), 0, "leaving removes every monitor")
	check(not PerfCounters.enabled, "leaving turns the counters off")
	# The same node added again registers again.
	_enter(node)
	check_eq(_registered().size(), CustomMonitors.MONITORS.size(), "re-adding registers again")
	node.free()
	check_eq(_registered().size(), 0, "freeing removes every monitor")
	_cleanup()


func test_added_twice() -> void:
	_cleanup()
	var first := CustomMonitors.new()
	var second := CustomMonitors.new()
	_enter(first)
	_enter(second)
	check_eq(_registered().size(), CustomMonitors.MONITORS.size(), "one set, not two")
	check(second.is_registered() and not first.is_registered(), "the newer node takes them over")
	_leave(first)
	check_eq(_registered().size(), CustomMonitors.MONITORS.size(), "the old node leaves them be")
	_leave(second)
	check_eq(_registered().size(), 0, "the owner removes them")
	first.free()
	second.free()
	_cleanup()


func test_without_a_host_reads_zero() -> void:
	_cleanup()
	var node := CustomMonitors.new()
	_enter(node)
	for id in [
		"qubist/tower/solid_cubes",
		"qubist/tower/renders_per_sec",
		"qubist/drag/snap_origins",
		"qubist/sky/falling",
	]:
		check_eq(float(Performance.get_custom_monitor(id)), 0.0, "%s without a game" % id)
	check_eq(int(Performance.get_custom_monitor("qubist/frame/max_fps")), Engine.max_fps)
	node.free()
	_cleanup()


func test_counts_become_rates() -> void:
	_cleanup()
	var node := CustomMonitors.new()
	_enter(node)
	PerfCounters.bump(PerfCounters.ISLAND_MESH_REBUILDS, 6)
	PerfCounters.bump(PerfCounters.ISLAND_MESH_REBUILDS)
	PerfCounters.bump(PerfCounters.ISLAND_MESH_REBUILDS)
	node.update_rates(2.0)
	check_eq(
		float(Performance.get_custom_monitor("qubist/island/mesh_rebuilds_per_sec")),
		4.0,
		"8 rebuilds over 2 s"
	)
	node.update_rates(1.0)
	check_eq(node.rate(PerfCounters.ISLAND_MESH_REBUILDS), 0.0, "counts start over each time")
	node.free()
	_cleanup()


func test_counters_off_by_default() -> void:
	PerfCounters.reset()
	PerfCounters.bump(PerfCounters.SNAP_SEARCHES)
	PerfCounters.set_value(PerfCounters.SNAP_ORIGINS, 12)
	PerfCounters.add_this_frame(PerfCounters.SKY_FALLING, 5)
	check(PerfCounters.take_counts().is_empty(), "no counts while off")
	check_eq(PerfCounters.value(PerfCounters.SNAP_ORIGINS), 0.0, "no values while off")
	check_eq(PerfCounters.frame_total(PerfCounters.SKY_FALLING), 0.0, "no totals while off")


func test_frame_totals_sum_within_a_frame() -> void:
	PerfCounters.reset()
	PerfCounters.enabled = true
	PerfCounters.add_this_frame(PerfCounters.SKY_FALLING, 5)
	PerfCounters.add_this_frame(PerfCounters.SKY_FALLING, 3)
	check_eq(PerfCounters.frame_total(PerfCounters.SKY_FALLING), 8.0, "two views in one frame")
	PerfCounters.reset()


func test_perf_window_has_the_new_fields() -> void:
	for field in ["nodes", "orphan_nodes", "texture_mb", "solid_cubes", "tower_renders_per_sec"]:
		check(field in PerfWindow.FIELDS, "%s should be logged" % field)
	var w := PerfWindow.new("drag")
	w.add({"frame_ms": 16.0, "snap_origins": 40, "orphan_nodes": 2})
	var line := PerfWindow.describe(w.summary())
	check("snaps 40" in line and "orphans 2" in line, "the line shows them: %s" % line)
