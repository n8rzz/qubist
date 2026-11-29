extends "res://tests/q_test.gd"

const BenchReport := preload("res://game/bench_report.gd")
const BenchRun := preload("res://game/bench_run.gd")
const Config := preload("res://core/config.gd")
const Grid := preload("res://core/grid.gd")
const Rules := preload("res://core/rules.gd")


func _report(phases: Dictionary) -> Dictionary:
	var out: Array = []
	for phase_name in phases:
		out.append({"name": phase_name, "summary": phases[phase_name]})
	return {"meta": {}, "phases": out}


func test_snapshot_has_counters() -> void:
	var s := BenchReport.snapshot()
	for key in [
		"timestamp_ms",
		"nodes",
		"objects",
		"orphan_nodes",
		"static_memory_mib",
		"texture_memory_mib",
		"video_memory_mib",
		"buffer_memory_mib",
	]:
		check(s.has(key), "snapshot should have %s" % key)
	check(s.objects > 0, "there are always some objects")


func test_snapshot_reads_qubist_monitors() -> void:
	Performance.add_custom_monitor("qubist/test/answer", func(): return 42)
	Performance.add_custom_monitor("other/test/ignored", func(): return 1)
	var s := BenchReport.snapshot()
	Performance.remove_custom_monitor("qubist/test/answer")
	Performance.remove_custom_monitor("other/test/ignored")
	check_eq(int(s.get("qubist/test/answer", -1)), 42, "qubist/* monitors are kept")
	check(not s.has("other/test/ignored"), "other custom monitors are left out")


func test_leaks_flags_growth_past_tolerance() -> void:
	var start := {"nodes": 100, "objects": 1000, "orphan_nodes": 0, "static_memory_mib": 50.0}
	var same := BenchReport.leaks(start, start)
	check(same.is_empty(), "no growth is no leak, got %s" % [same])
	var small := BenchReport.leaks(
		start, {"nodes": 100, "objects": 1030, "orphan_nodes": 0, "static_memory_mib": 50.5}
	)
	check(small.is_empty(), "a little object and memory churn is allowed, got %s" % [small])
	var grown := BenchReport.leaks(
		start, {"nodes": 101, "objects": 1000, "orphan_nodes": 3, "static_memory_mib": 55.0}
	)
	var metrics: Array = grown.map(func(leak): return leak.metric)
	check_eq(metrics, ["nodes", "orphan_nodes", "static_memory_mib"])
	check_eq(grown[1].growth, 3.0)
	var shrunk := BenchReport.leaks(start, {"nodes": 50, "objects": 10})
	check(shrunk.is_empty(), "shrinking is never a leak")


func test_median_summary() -> void:
	var m := (
		BenchReport
		. median_summary(
			[
				{"scene": "bench_sky", "fps": 60.0, "frames": 10},
				{"scene": "bench_sky", "fps": 30.0, "frames": 30},
				{"scene": "bench_sky", "fps": 50.0, "frames": 20},
			]
		)
	)
	check_eq(m.scene, "bench_sky")
	check_eq(m.fps, 50.0)
	check_eq(m.frames, 20.0)
	check_eq(BenchReport.median(PackedFloat64Array([1.0, 4.0, 2.0, 3.0])), 2.5)
	check_eq(BenchReport.median_summary([]), {})


func test_compare_flags_worse() -> void:
	var a := _report({"drag": {"fps": 60.0, "busy_ms": 10.0, "draw_calls": 400.0}})
	var b := _report({"drag": {"fps": 50.0, "busy_ms": 10.5, "draw_calls": 300.0}})
	var rows := BenchReport.compare(a, b)
	var by_metric := {}
	for row in rows:
		by_metric[row.metric] = row
	check_eq(by_metric.size(), 3)
	check(by_metric.fps.worse, "fps down 17% is worse")
	check(not by_metric.busy_ms.worse, "busy up 5% is within 10%")
	check(not by_metric.draw_calls.worse, "fewer draws is better")
	check(is_equal_approx(by_metric.draw_calls.change, -0.25), "draws moved -25%")


func test_compare_matches_phases_by_name() -> void:
	var a := _report({"sky": {"busy_ms": 1.0}, "clear": {"busy_ms": 1.0}})
	var b := _report({"clear": {"busy_ms": 2.0}, "crumble": {"busy_ms": 2.0}})
	var rows := BenchReport.compare(a, b)
	check_eq(rows.size(), 1, "only phases in both")
	check_eq(rows[0].phase, "clear")
	check(rows[0].worse)


func test_compare_from_zero() -> void:
	var rows := BenchReport.compare(
		_report({"sky": {"tower_gpu_ms": 0.0}}), _report({"sky": {"tower_gpu_ms": 2.0}})
	)
	check(rows[0].worse, "something from nothing counts as worse")
	rows = BenchReport.compare(
		_report({"sky": {"tower_gpu_ms": 0.0}}), _report({"sky": {"tower_gpu_ms": 0.0}})
	)
	check(not rows[0].worse)


func test_write_and_read() -> void:
	var dir := "user://test_saves/bench_%d" % OS.get_process_id()
	var report := _report({"sky": {"fps": 30.0}})
	report.meta = {"started": "2026-11-28T10:20:30"}
	var path := BenchReport.write(report, dir)
	check_eq(path, dir.path_join("2026-11-28_10-20-30.json"))
	var back := BenchReport.read(path)
	check_eq(back.phases[0].name, "sky")
	check_eq(float(back.phases[0].summary.fps), 30.0)
	check(BenchReport.read(dir.path_join("missing.json")).is_empty())
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir)


func test_describe_lists_phases() -> void:
	var report := _report({"sky": {"fps": 30.0}, "drag": {"fps": 60.0}})
	report.phases[1]["leaks"] = [{"metric": "nodes"}, {"metric": "nodes"}]
	var lines := BenchReport.describe(report)
	check_eq(lines.size(), 4, "a header, column names and one row per phase")
	check(lines[2].begins_with("sky"))
	check(lines[3].ends_with("nodes"), "leaks are named once: %s" % lines[3])


func test_options_from_args() -> void:
	var args := PackedStringArray(
		["--path", ".", "--benchmark", "--runs=3", "--bench-seconds=20", "--commit=abc1234"]
	)
	check(BenchRun.requested(args))
	check(not BenchRun.requested(PackedStringArray(["--path", "."])))
	var o := BenchRun.options_from(args)
	check_eq(o.runs, 3)
	check_eq(o.seconds, 20.0)
	check_eq(o.commit, "abc1234")
	check(not o.has("quit"))
	check(BenchRun.options_from(PackedStringArray(["--bench-quit"])).quit)


## The clear board has no full line, and filling the gap clears every line
## through it.
func test_clear_board() -> void:
	var config := Config.new()
	var piece = config.piece_by_size(BenchRun.CLEAR_PIECE_SIZE)
	var gap: Array[Vector3i] = piece.cells_at(BenchRun.CLEAR_ORIGIN)
	var cells := BenchRun.clear_board(config.grid_size, gap)
	var size := config.grid_size
	var grid := Grid.new(size.x, size.y, size.z)
	fill(grid, cells)
	check(cells.size() > grid.cell_count() * 0.75, "nearly full, got %d cubes" % cells.size())
	for c in gap:
		check(not grid.is_filled(c), "the gap is empty")
	for c in grid.filled_cells():
		for axis in Rules.AXES:
			check(
				not Rules.is_full(grid, Rules.line_cells(grid, axis, c)),
				"no line is full before the move (%s through %s)" % [axis, c]
			)
	check(Rules.can_place(grid, piece, BenchRun.CLEAR_ORIGIN), "the piece fits the gap")
	fill(grid, gap)
	check_eq(Rules.full_lines_through(grid, gap).size(), 9, "the move clears 9 lines")


func test_mid_game_is_the_same_every_time() -> void:
	var config := Config.new()
	var a := BenchRun.mid_game_cells(config, BenchRun.SEED, BenchRun.MID_GAME_MOVES)
	var b := BenchRun.mid_game_cells(config, BenchRun.SEED, BenchRun.MID_GAME_MOVES)
	check(a.size() > 20, "some cubes placed, got %d" % a.size())
	check_eq(a, b)


func test_drag_shapes_exist() -> void:
	var config := Config.new()
	for shape in BenchRun.DRAG_SHAPES:
		check(config.piece_by_id(shape + "_00") != null, "%s_00 is a piece" % shape)


func test_phase_shares_add_up() -> void:
	var total := 0.0
	for phase in BenchRun.PHASES:
		total += float(BenchRun.PHASE_SHARES[phase])
	check(is_equal_approx(total, 1.0), "the phases fill the run, got %s" % total)
