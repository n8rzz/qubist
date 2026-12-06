extends Node
## A scripted worst case for profiling (#326). It runs only in debug builds.
##
## It takes over the game screen (game/main.gd) and plays the heaviest work
## the game does, the same way every time, in named phases:
##
##   sky         winter night with Santa and snow, crossfading to a fall
##               sunrise and back (the sky, weather and island crossfades)
##   tower_full  a nearly full tower, turning, then sliced
##   clear       one move that clears 9 lines, over and over
##   drag        a piece dragged over a mid-game tower, sliced, so the snap
##               spots are prepared and reused at each drag's start (#316,
##               #355) and the ghost shows
##   crumble     the loss crumble of the nearly full tower, over and over
##
## Every phase after the sky keeps the winter night, the heaviest backdrop.
## Each phase sets up, waits a few frames, takes a snapshot (BenchReport),
## runs for its time at the active frame cap, puts things back, waits, and
## takes another snapshot. Growth between the two is flagged as a leak.
## Before the first run, a short pass through every phase that isn't
## measured gives shaders time to compile and caches time to fill.
##
## While it runs, the perf monitor files frames under bench_<phase>. At the
## end it prints a table, writes user://bench/<start time>.json and puts the
## player's game back. It never touches the saves, stats, onboarding or
## analytics.
##
## Start it from Settings › Debug › Run benchmark, or launch with
## --benchmark (also as Xcode scheme arguments). Options:
##   --runs=N           measured runs, reported as the median (default 1)
##   --bench-seconds=S  seconds per measured run (default 60)
##   --commit=SHA       the commit, for the report (desktop reads git)
##   --bench-quit       quit when done

signal finished(report: Dictionary)

enum Stage { IDLE, SETTLE_IN, MEASURE, SETTLE_OUT, DONE }

const BenchReport := preload("res://game/bench_report.gd")
const PerfWindow := preload("res://game/perf_window.gd")
const FramePacer := preload("res://game/frame_pacer.gd")
const SkyView := preload("res://game/sky_view.gd")
const ViewMath := preload("res://game/view_math.gd")
const CameraRig := preload("res://game/camera_rig.gd")
const DragController := preload("res://game/drag_controller.gd")
const Game := preload("res://core/game.gd")
const Grid := preload("res://core/grid.gd")
const Rules := preload("res://core/rules.gd")
const UI := preload("res://game/ui_style.gd")
const ScoreFeedback := preload("res://game/score_feedback.gd")

const PHASES: Array[String] = ["sky", "tower_full", "clear", "drag", "crumble"]
## Each phase's share of a run's seconds.
const PHASE_SHARES := {"sky": 0.2, "tower_full": 0.15, "clear": 0.2, "drag": 0.25, "crumble": 0.2}
const RUN_SECONDS := 60.0
## Seconds per phase in the warm-up pass.
const WARMUP_PHASE_SECONDS := 1.5
## Frames to let things settle before each snapshot.
const SETTLE_FRAMES := 3
## After the clear, the last move's score pop and banner free themselves
## once they have faded; wait that long, so they don't count as a leak.
const CLEAR_SETTLE_SECONDS := ScoreFeedback.BANNER_SECONDS + 0.6
## Seeds the game and the mid-game tower, so every run plays the same.
const SEED := 326
const MID_GAME_MOVES := 25
## The clear: a 4-long bar flat on the floor, with every line through it
## full but for the bar. Clears 1 + 4 + 4 lines (along it, across it and up
## each of its columns).
const CLEAR_PIECE_SIZE := Vector3i(4, 1, 1)
const CLEAR_ORIGIN := Vector3i(1, 2, 0)
## The tray for the drag: the shapes with the most rotations.
const DRAG_SHAPES: Array[String] = ["L4", "S4", "T4"]
## The drag switches to the next tray piece this often.
const DRAG_PIECE_SECONDS := 3.5
## The finger's path, as a share of the tower area, and its speed.
const DRAG_REACH := Vector2(0.38, 0.3)
const DRAG_SPEED := Vector2(1.3, 0.9)
## The slice used by tower_full and drag.
const SLICE_MODE := ViewMath.MODE_X
const SLICE_DEPTH := 2
## A pause between one clear or crumble and the next.
const REPEAT_PAUSE := 0.25
const OVERLAY_FONT_SIZE := 12

## The game screen.
var main
var runs := 1
var run_seconds := RUN_SECONDS
var warmup_phase_seconds := WARMUP_PHASE_SECONDS
var commit := ""
var quit_when_done := false
## Where the report goes; empty to only print it.
var out_dir := BenchReport.DIR
## The report's path once written.
var report_path := ""
var report := {}

## The phase running, and the run: 0 for the warm-up.
var phase := ""
var run := 0
var _stage := Stage.IDLE
var _steps: Array = []
var _step := -1
var _settle := 0
var _settle_seconds := 0.0
var _t := 0.0
var _last_t := 0.0
var _duration := 0.0
var _window: PerfWindow
var _start_snapshot := {}
## Phase name to {"runs": [summary], "snapshots": [...], "leaks": [...]}.
var _results := {}
var _started := ""
var _aborted := false
var _game: Game
var _board: Array[Vector3i] = []
var _mid_game: Array[Vector3i] = []
var _clear_piece
var _drag_pieces: Array = []
var _drag_slot := 0
var _wait := 0.0
## What the screen had before, to put back.
var _saved := {}
var _overlay: CanvasLayer
var _overlay_label: Label


## `options` as from options_from().
func _init(screen, options := {}) -> void:
	main = screen
	name = "BenchRun"
	runs = maxi(int(options.get("runs", 1)), 1)
	run_seconds = maxf(float(options.get("seconds", RUN_SECONDS)), 0.1)
	warmup_phase_seconds = maxf(float(options.get("warmup_phase_seconds", WARMUP_PHASE_SECONDS)), 0)
	commit = str(options.get("commit", ""))
	quit_when_done = bool(options.get("quit", false))
	out_dir = str(options.get("out_dir", BenchReport.DIR))


## True if the command line asks for a benchmark.
static func requested(args: PackedStringArray) -> bool:
	return "--benchmark" in args


## The options in `args` (command-line arguments), for _init().
static func options_from(args: PackedStringArray) -> Dictionary:
	var out := {}
	for arg in args:
		var parts := arg.trim_prefix("--").split("=", true, 1)
		var value := parts[1] if parts.size() > 1 else ""
		match parts[0]:
			"runs":
				out["runs"] = int(value)
			"bench-seconds":
				out["seconds"] = float(value)
			"commit":
				out["commit"] = value
			"bench-quit":
				out["quit"] = true
	return out


## Every command-line argument, before and after "--": Xcode's scheme
## arguments arrive before it.
static func command_line() -> PackedStringArray:
	var args := OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	return args


func _ready() -> void:
	if not OS.is_debug_build():
		push_warning("The benchmark only runs in debug builds.")
		queue_free()
		return
	_begin()


func is_running() -> bool:
	return _stage != Stage.IDLE and _stage != Stage.DONE


## The name the perf monitor files frames under.
func scene_name() -> String:
	return "bench_warmup" if run == 0 else "bench_" + phase


## Stops early. The report keeps what was measured, marked as stopped.
func stop() -> void:
	if not is_running():
		return
	_aborted = true
	_teardown(phase)
	_finish()


# --- Running ---


func _begin() -> void:
	_started = Time.get_datetime_string_from_system()
	print("[bench] starting: %d run(s) of %.0fs, seed %d" % [runs, run_seconds, SEED])
	_take_over()
	_prepare_boards()
	if warmup_phase_seconds > 0.0:
		for p in PHASES:
			_steps.append([0, p])
	for r in range(1, runs + 1):
		for p in PHASES:
			_steps.append([r, p])
	for p in PHASES:
		_results[p] = {"runs": [], "snapshots": [], "leaks": []}
	if main.perf_monitor != null:
		main.perf_monitor.sampled.connect(_on_sampled)
	_build_overlay()
	_next_step()


func _next_step() -> void:
	_step += 1
	if _step >= _steps.size():
		_finish()
		return
	run = _steps[_step][0]
	phase = _steps[_step][1]
	_duration = (warmup_phase_seconds if run == 0 else run_seconds * float(PHASE_SHARES[phase]))
	_setup(phase)
	_stage = Stage.SETTLE_IN
	_settle = SETTLE_FRAMES
	_update_overlay()


func _process(delta: float) -> void:
	if not is_running():
		return
	FramePacer.mark_active()
	match _stage:
		Stage.SETTLE_IN:
			_settle -= 1
			if _settle <= 0:
				_start_snapshot = BenchReport.snapshot()
				_window = PerfWindow.new(scene_name())
				_t = 0.0
				_last_t = 0.0
				_stage = Stage.MEASURE
		Stage.MEASURE:
			_last_t = _t
			_t += delta
			_tick(phase, delta)
			if main.perf_monitor == null:
				# No monitor (headless): frame times only.
				_on_sampled(scene_name(), _bare_sample(delta))
			if _t >= _duration:
				_stage = Stage.SETTLE_OUT
				_settle = SETTLE_FRAMES
				_settle_seconds = CLEAR_SETTLE_SECONDS if phase == "clear" and run > 0 else 0.0
				_teardown(phase)
		Stage.SETTLE_OUT:
			_settle -= 1
			_settle_seconds -= delta
			if _settle <= 0 and _settle_seconds <= 0.0:
				_end_phase()
				_next_step()


func _on_sampled(_scene: String, values: Dictionary) -> void:
	if _stage == Stage.MEASURE and run > 0 and _window != null:
		_window.add(values)


func _bare_sample(delta: float) -> Dictionary:
	return {
		"frame_ms": delta * 1000.0,
		"target_fps": Engine.max_fps,
		"memory_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / BenchReport.MIB,
	}


func _end_phase() -> void:
	if run == 0:
		return
	var end := BenchReport.snapshot()
	var result: Dictionary = _results[phase]
	result.runs.append(_window.summary())
	result.snapshots.append({"run": run, "start": _start_snapshot, "end": end})
	for leak in BenchReport.leaks(_start_snapshot, end):
		leak["run"] = run
		result.leaks.append(leak)
		push_warning(
			"[bench] %s run %d: %s grew %s -> %s" % [phase, run, leak.metric, leak.start, leak.end]
		)


func _finish() -> void:
	_stage = Stage.DONE
	if main.perf_monitor != null and main.perf_monitor.sampled.is_connected(_on_sampled):
		main.perf_monitor.sampled.disconnect(_on_sampled)
	report = _make_report()
	for line in BenchReport.describe(report):
		print("[bench] " + line)
	if out_dir != "":
		report_path = BenchReport.write(report, out_dir)
		if report_path != "":
			print("[bench] wrote " + ProjectSettings.globalize_path(report_path))
	_give_back()
	if _overlay != null:
		_overlay.queue_free()
	finished.emit(report)
	if quit_when_done:
		get_tree().quit(0)
	queue_free()


func _make_report() -> Dictionary:
	var phases: Array = []
	for p in PHASES:
		var result: Dictionary = _results[p]
		if result.runs.is_empty():
			continue
		(
			phases
			. append(
				{
					"name": p,
					"seconds": run_seconds * float(PHASE_SHARES[p]),
					"summary": BenchReport.median_summary(result.runs),
					"runs": result.runs,
					"snapshots": result.snapshots,
					"leaks": result.leaks,
				}
			)
		)
	return {
		"bench_version": BenchReport.VERSION,
		"meta": _meta(),
		"aborted": _aborted,
		"phases": phases,
	}


## Who ran it on what, so files can be told apart later.
func _meta() -> Dictionary:
	var sub: SubViewport = main.viewport_box.get_child(0)
	return {
		"started": _started,
		"device": OS.get_model_name(),
		"os": OS.get_name(),
		"os_version": OS.get_version(),
		"cpu": "%s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()],
		"godot": Engine.get_version_info().string,
		"rendering":
		(
			"%s %s"
			% [
				RenderingServer.get_current_rendering_driver_name(),
				RenderingServer.get_current_rendering_method()
			]
		),
		"commit": commit if commit != "" else _git_commit(),
		"seed": SEED,
		"runs": runs,
		"run_seconds": run_seconds,
		"settings":
		{
			"reduce_motion": UI.reduce_motion(),
			"idle_fps": FramePacer.IDLE_FPS,
			"active_fps": FramePacer.ACTIVE_FPS,
			"msaa_3d": sub.msaa_3d,
			"scaling_3d_scale": sub.scaling_3d_scale,
			"screen": var_to_str(main.get_viewport().get_visible_rect().size),
			"window": var_to_str(DisplayServer.window_get_size()),
			"perf_monitor": main.perf_monitor != null,
		},
	}


## The checkout's commit, on a desktop running from the project folder.
## "unknown" elsewhere; pass --commit= on a phone.
static func _git_commit() -> String:
	var root := ProjectSettings.globalize_path("res://")
	var git := root.path_join(".git")
	if not (DirAccess.dir_exists_absolute(git) or FileAccess.file_exists(git)):
		return "unknown"
	var output: Array = []
	if OS.execute("git", ["-C", root, "rev-parse", "--short", "HEAD"], output) != 0:
		return "unknown"
	return str(output[0]).strip_edges() if not output.is_empty() else "unknown"


# --- The screen ---


## Saves what the player had and clears the screen for the benchmark.
func _take_over() -> void:
	main.drag.clear()
	main.hint_toast.dismiss()
	main.finish_animations()
	main.tower.clear_crumble()
	_saved = {
		"game": main.game,
		"step": main.tower.rig.view_step(),
		"zoom": main.tower.rig.camera.size,
		"mode": main.swiper.mode,
		"depth": main.swiper.depth,
		"haptics": main.haptics.enabled,
		"analytics": main.analytics.enabled,
		"home": main.home.visible,
	}
	main.haptics.enabled = false
	main.analytics.enabled = false
	main.game_over_card.close()
	main._show_screen(main.Screen.GAME)
	_game = Game.new(main.config, SEED)
	_game.auto_refill = false
	_game.start()
	main._use_game(_game)
	main.tower.rig.restore(0, CameraRig.DEFAULT_ZOOM)
	main.set_slice(SLICE_MODE, 0)
	SkyView.christmas = true
	SkyView.show("winter", "night", true)


## Puts the player's game, view and settings back, and returns to where the
## benchmark was started from.
func _give_back() -> void:
	main.tower.cancel_move_animation()
	main.tower.clear_crumble()
	main.drag.clear()
	main.haptics.enabled = _saved.get("haptics", main.haptics.enabled)
	main.analytics.enabled = _saved.get("analytics", main.analytics.enabled)
	var player = _saved.get("game")
	if player != null:
		main._use_game(player)
	main.tower.rig.restore(
		int(_saved.get("step", 0)), float(_saved.get("zoom", CameraRig.DEFAULT_ZOOM))
	)
	main.set_slice(int(_saved.get("mode", SLICE_MODE)), int(_saved.get("depth", 0)))
	SkyView.follow(main.settings, true)
	main.score_feedback.snap()
	main._refresh()
	if _saved.get("home", true):
		main.show_home()


## Works out the boards once: the nearly full one (see CLEAR_PIECE_SIZE) and
## a mid-game one from seeded random moves.
func _prepare_boards() -> void:
	_clear_piece = main.config.piece_by_size(CLEAR_PIECE_SIZE)
	_board = clear_board(main.config.grid_size, _clear_piece.cells_at(CLEAR_ORIGIN))
	_mid_game = mid_game_cells(main.config, SEED, MID_GAME_MOVES)
	_drag_pieces.clear()
	for shape in DRAG_SHAPES:
		var piece = main.config.piece_by_id(shape + "_00")
		if piece != null:
			_drag_pieces.append(piece)


## The fullest tower in which no line is full, but every line through `gap`
## is full except for `gap`: fill `gap` and they all clear. Each line that
## doesn't pass through `gap` gets an empty cell, off the lines that do and
## shared with other lines where possible.
static func clear_board(size: Vector3i, gap: Array) -> Array[Vector3i]:
	var grid := Grid.new(size.x, size.y, size.z)
	var cells: Array[Vector3i] = []
	for z in size.z:
		for y in size.y:
			for x in size.x:
				cells.append(Vector3i(x, y, z))
	for c in cells:
		grid.set_filled(c, true)
	var gap_set := {}
	for c in gap:
		gap_set[c] = true
		grid.set_filled(c, false)
	# The lines through the gap, to keep full.
	var keep := {}
	for c in gap:
		for axis in Rules.AXES:
			keep[_line_key(axis, c)] = true
	for axis in Rules.AXES:
		for c in cells:
			if keep.has(_line_key(axis, c)) or _line_start(axis, c) != c:
				continue
			var line := Rules.line_cells(grid, axis, c)
			if not Rules.is_full(grid, line):
				continue
			# Off the kept lines first, then the cell that also breaks the
			# most other full lines, so one gap does for up to three.
			var best: Vector3i = line[0]
			var best_cost := 1 << 30
			for cell in line:
				var cost := 0
				for other in Rules.AXES:
					if other == axis:
						continue
					if keep.has(_line_key(other, cell)):
						cost += 100
					elif Rules.is_full(grid, Rules.line_cells(grid, other, cell)):
						cost -= 1
				if cost < best_cost:
					best_cost = cost
					best = cell
			grid.set_filled(best, false)
	return grid.filled_cells()


static func _line_key(axis: int, c: Vector3i) -> Vector3i:
	match axis:
		Rules.AXIS_X:
			return Vector3i(-1, c.y, c.z)
		Rules.AXIS_Y:
			return Vector3i(c.x, -1, c.z)
	return Vector3i(c.x, c.y, -1)


## The first cell of the line along `axis` through `c`.
static func _line_start(axis: int, c: Vector3i) -> Vector3i:
	match axis:
		Rules.AXIS_X:
			return Vector3i(0, c.y, c.z)
		Rules.AXIS_Y:
			return Vector3i(c.x, 0, c.z)
	return Vector3i(c.x, c.y, 0)


## The filled cells after `moves` random legal moves of a game seeded with
## `seed_value`, as the CPU benchmark's mid-game tower.
static func mid_game_cells(config, seed_value: int, moves: int) -> Array[Vector3i]:
	var game := Game.new(config, seed_value)
	game.start()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i in moves:
		var slots: Array = []
		for s in game.tray.size():
			if game.tray[s] != null and Rules.has_any_legal(game.grid, game.tray[s]):
				slots.append(s)
		if slots.is_empty() or game.is_over:
			break
		var slot: int = slots[rng.randi() % slots.size()]
		var spots := Rules.legal_positions(game.grid, game.tray[slot])
		game.place(slot, spots[rng.randi() % spots.size()])
	return game.grid.filled_cells()


func _show_cells(cells: Array, tray: Array) -> void:
	_game.grid.clear_all()
	for c in cells:
		_game.grid.set_filled(c, true)
	_game.tray = tray.duplicate()
	main._refresh()


# --- Phases ---


func _setup(p: String) -> void:
	_wait = 0.0
	_drag_slot = 0
	match p:
		"sky":
			_show_cells([], [])
			SkyView.show("winter", "night", true)
		"tower_full", "crumble":
			_show_cells(_board, [])
		"clear":
			_show_cells(_board, [_clear_piece, null, null])
		"drag":
			_show_cells(_mid_game, _drag_pieces)
			main.set_slice(SLICE_MODE, SLICE_DEPTH)


## True once, on the frame the phase passes `share` of its time.
func _at(share: float) -> bool:
	var at := share * _duration
	return _last_t < at and _t >= at


func _tick(p: String, delta: float) -> void:
	match p:
		"sky":
			# Winter night, a crossfade to a fall sunrise (leaves), and one back
			# (snow), each held a third of the phase.
			if _at(1.0 / 3.0):
				SkyView.show("fall", "sunrise")
			elif _at(2.0 / 3.0):
				SkyView.show("winter", "night")
		"tower_full":
			# Four quarter turns, so it ends where it started, sliced halfway.
			for share in [0.15, 0.35, 0.65, 0.85]:
				if _at(share):
					main.tower.rig.turn(1)
			if _at(0.5):
				main.set_slice(SLICE_MODE, SLICE_DEPTH)
		"clear":
			_wait -= delta
			if _wait <= 0.0 and not main.tower.is_animating():
				_show_cells(_board, [_clear_piece, null, null])
				main._place(0, CLEAR_ORIGIN)
				_wait = REPEAT_PAUSE
		"drag":
			_tick_drag()
		"crumble":
			_wait -= delta
			if _wait <= 0.0 and not main.tower.is_crumbling():
				if main.tower.has_crumbled():
					main.tower.clear_crumble()
					main._refresh_blocks()
					_wait = REPEAT_PAUSE
				else:
					main.tower.play_crumble(_game.grid.filled_cells())


func _tick_drag() -> void:
	if _drag_pieces.is_empty():
		return
	var slot := int(_t / DRAG_PIECE_SECONDS) % _drag_pieces.size()
	if not main.drag.is_dragging() or slot != _drag_slot:
		# A finger has to come off the screen before the next piece is
		# picked up, so the drag is dropped for a frame before the next one
		# starts. That frame is where the game screen prepares the next
		# drag's snap spots (#355), so this phase covers the path a player
		# takes rather than one only the benchmark could.
		if main.drag.is_dragging():
			main.drag.clear()
			return
		_drag_slot = slot
		main.start_drag(slot, _finger())
	if main.drag.is_dragging():
		main.drag.update(_finger())


## Where the finger is: a loop over the tower area.
func _finger() -> Vector2:
	var rect: Rect2 = main.viewport_box.get_global_rect()
	var wave := Vector2(sin(_t * DRAG_SPEED.x), sin(_t * DRAG_SPEED.y + 1.0))
	return rect.get_center() + rect.size * DRAG_REACH * wave + Vector2(0, DragController.LIFT)


## Ends phase `p` the way it started.
func _teardown(p: String) -> void:
	match p:
		"sky":
			SkyView.show("winter", "night", true)
		"tower_full":
			main.tower.rig.finish_turn()
			main.set_slice(SLICE_MODE, 0)
		"clear":
			main.tower.finish_move_animation()
			main.score_feedback.snap()
			_show_cells(_board, [_clear_piece, null, null])
		"drag":
			main.drag.clear()
			main.set_slice(SLICE_MODE, 0)
			main._refresh()
		"crumble":
			main.tower.finish_crumble()
			main.tower.clear_crumble()
			main._refresh_blocks()


# --- Overlay ---


## A small label naming the phase, with a Stop button. It also keeps taps
## off the game while the benchmark plays it.
func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 127
	add_child(_overlay)
	var blocker := Control.new()
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(blocker)
	var row := HBoxContainer.new()
	row.position = Vector2(UI.SIDE_MARGIN, UI.SAFE_TOP)
	row.add_theme_constant_override("separation", 8)
	blocker.add_child(row)
	_overlay_label = Label.new()
	_overlay_label.add_theme_font_size_override("font_size", OVERLAY_FONT_SIZE)
	_overlay_label.add_theme_color_override("font_color", Color.WHITE)
	_overlay_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_overlay_label.add_theme_constant_override("outline_size", 4)
	row.add_child(_overlay_label)
	var stop_button := Button.new()
	stop_button.text = "Stop"
	stop_button.add_theme_font_size_override("font_size", OVERLAY_FONT_SIZE)
	stop_button.pressed.connect(stop)
	row.add_child(stop_button)


func _update_overlay() -> void:
	if _overlay_label == null:
		return
	var which := "warm-up" if run == 0 else "run %d/%d" % [run, runs]
	_overlay_label.text = "Benchmark %s: %s" % [which, phase]
