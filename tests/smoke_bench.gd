extends SceneTree
## Smoke test for the benchmark scene (#326). Runs every phase headless, on
## short timings, and checks that it finishes, writes its report and gives
## the player's game back untouched. Timings aren't checked: CI machines
## vary too much, and headless has no GPU.
##
##   godot --headless --path . --script res://tests/smoke_bench.gd

const SaveFile := preload("res://core/save_file.gd")
const SmokeSaves := preload("res://tests/support/smoke_saves.gd")
const BenchReport := preload("res://game/bench_report.gd")
const BenchRun := preload("res://game/bench_run.gd")
const UI := preload("res://game/ui_style.gd")
const Analytics := preload("res://core/analytics.gd")

## Seconds per measured run; each phase gets its share.
const RUN_SECONDS := 4.0
const RUNS := 2
## Frames before giving up.
const MAX_FRAMES := 5000

var main
var saves := SmokeSaves.new("bench")
var failures: Array[String] = []
var frame := 0
var bench
var report := {}
var played_before := {}
var events: Analytics.MemoryBackend
var events_before := 0
var report_path := ""
var _done := false


func _initialize() -> void:
	saves.clear()
	UI.motion_override = 0
	main = load("res://scenes/main.tscn").instantiate()
	saves.use_on(main)
	events = Analytics.MemoryBackend.new()
	main.analytics.backend = events
	root.add_child(main)


func _process(_delta: float) -> bool:
	frame += 1
	if _done:
		return false
	if frame == 5:
		_start()
	elif not report.is_empty():
		_check_after()
		_end()
	elif frame >= MAX_FRAMES:
		failures.append("the benchmark didn't finish in %d frames" % MAX_FRAMES)
		_end()
	elif frame > 5:
		_check_while_running()
	return false


## Frees the screen and gives the audio thread a moment to drop its sounds
## before quitting, as the game screen's smoke test does.
func _end() -> void:
	_done = true
	main.queue_free()
	create_timer(0.25).timeout.connect(saves.finish.bind(self, failures, "benchmark smoke test"))


func _start() -> void:
	# A game in progress, so there's something to give back.
	main.new_game()
	main._leave_home()
	main.autoplay_one_move()
	main.finish_animations()
	main.show_home()
	played_before = SaveFile.read(saves.game_path)
	events_before = events.events.size()
	if played_before.is_empty():
		failures.append("the player's game should be saved before the benchmark")
	bench = (
		main
		. start_benchmark(
			{
				"runs": RUNS,
				"seconds": RUN_SECONDS,
				"warmup_phase_seconds": 0.2,
				"out_dir": saves.dir.path_join("bench"),
				"commit": "smoke",
			}
		)
	)
	if bench == null:
		failures.append("start_benchmark() should start one in a debug build")
		report = {"phases": []}
		return
	bench.finished.connect(
		func(r):
			report = r
			report_path = bench.report_path
	)
	if main.start_benchmark() != null:
		failures.append("a second benchmark shouldn't start while one runs")


func _check_while_running() -> void:
	if not main.bench_running():
		return
	var scene: String = main.perf_scene()
	if not scene.begins_with("bench_"):
		failures.append("perf_scene() should be bench_<phase>, got %s" % scene)
	if main.home.visible:
		failures.append("Home should be hidden during the benchmark")


func _check_after() -> void:
	var names: Array = report.get("phases", []).map(func(p): return p.name)
	if names != Array(BenchRun.PHASES):
		failures.append("every phase should be reported, got %s" % [names])
	for phase in report.get("phases", []):
		if phase.runs.size() != RUNS:
			failures.append("%s: %d runs, expected %d" % [phase.name, phase.runs.size(), RUNS])
		if int(phase.summary.get("frames", 0)) <= 0:
			failures.append("%s: no frames measured" % phase.name)
		if phase.snapshots.size() != RUNS:
			failures.append("%s: a snapshot pair per run" % phase.name)
		for leak in phase.leaks:
			# Reported, not failed: headless churn isn't the device's.
			print(
				"note: %s run %d %s grew by %s" % [phase.name, leak.run, leak.metric, leak.growth]
			)
	var meta: Dictionary = report.get("meta", {})
	for key in ["device", "os", "godot", "commit", "seed", "settings"]:
		if not meta.has(key):
			failures.append("the report's meta should have %s" % key)
	if meta.get("commit", "") != "smoke":
		failures.append("--commit should reach the report")
	var path := report_path
	var written := BenchReport.read(path) if path != "" else {}
	if written.is_empty():
		failures.append("the report should be written to %s" % saves.dir.path_join("bench"))
	else:
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(saves.dir.path_join("bench"))

	if main.bench_running():
		failures.append("the benchmark should be over")
	if not main.home.visible:
		failures.append("it should go back to Home, where it started")
	if main.haptics.enabled != main.settings.haptics:
		failures.append("haptics should be put back")
	if main.analytics.enabled != main.settings.analytics:
		failures.append("analytics should be put back")
	if main.perf_scene() != "home":
		failures.append("perf_scene() should be back to home, got %s" % main.perf_scene())
	if SaveFile.read(saves.game_path).get("game", {}) != played_before.get("game", {}):
		failures.append("the player's saved game should be unchanged")
	if main.game.moves != int(played_before.get("game", {}).get("moves", -1)):
		failures.append("the player's game should be back on screen")
	if FileAccess.file_exists(saves.stats_path):
		failures.append("the benchmark shouldn't write stats")
	if FileAccess.file_exists(saves.onboarding_path):
		failures.append("the benchmark shouldn't show or save hints")
	var sent: Array = events.names().slice(events_before)
	if not sent.is_empty():
		failures.append("no analytics during the benchmark, got %s" % [sent])
