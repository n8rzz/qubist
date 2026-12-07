extends SceneTree
## Times the game's per-frame CPU work headless (#321), so a change can be
## compared before and after on the same machine:
##
##   godot --headless --path . --script res://tools/benchmark.gd -- [options]
##
## Options (all optional):
##   --frames=N    frames per drawing case (default 120)
##   --calls=N     calls per function case (default 2000)
##   --fills=A,B   tower fills for the place section, as percentages
##                 (default 30,60,75)
##   --csv=PATH    also write the results as CSV to PATH
##   --only=a,b    run only these sections: sky, home_art, island, sky_view,
##                 snap, place, main (default all)
##
## Every row is one case: how many times it ran, and the average, 95th
## percentile and worst time of one run in microseconds. Headless has no GPU,
## so this only covers the CPU side; numbers from a desktop are several times
## lower than on a phone, so only compare runs on the same machine. See
## docs/performance.md.

const SkyBackdrop := preload("res://game/sky_backdrop.gd")
const SkyWeather := preload("res://game/sky_weather.gd")
const DrawUtil := preload("res://game/draw_util.gd")
const SkyView := preload("res://game/sky_view.gd")
const SkyClock := preload("res://core/sky_clock.gd")
const HomeTowerArt := preload("res://game/home_tower_art.gd")
const FloatingIsland := preload("res://game/floating_island.gd")
const PerfWindow := preload("res://game/perf_window.gd")
const Config := preload("res://core/config.gd")
const Game := preload("res://core/game.gd")
const Grid := preload("res://core/grid.gd")
const Rules := preload("res://core/rules.gd")
const SaveFile := preload("res://core/save_file.gd")
const UI := preload("res://game/ui_style.gd")
const SmokeSaves := preload("res://tests/support/smoke_saves.gd")

const SECTIONS := ["sky", "home_art", "island", "sky_view", "snap", "place", "main"]
## The phone's design size, which the sky and weather are laid out for.
const SCREEN := Vector2(390, 844)
## How far into a crossfade the fade cases hold the sky.
const FADE_HOLD_MSEC := 1500
## Random moves played to get a mid-game tower for the snap search.
const MID_GAME_MOVES := 25
## How full the tower is for the placement cases, as a share of its cells.
## All of that work gets dearer as the tower fills (#369).
const PLACE_FILLS := [0.3, 0.6, 0.75]
## Seeds the towers the placement cases are played on.
const PLACE_SEED := 369
## The tray the placement cases play with, in slot order: the piece whose
## move clears a line, a middling one and the 2x2x2 cube, the dearest of all
## to find a spot for. Fixed rather than dealt, since which pieces are in
## the tray moves the game-over check's cost more than the fill does.
const PLACE_TRAY := ["bar2_00", "L4_00", "cube2"]
## Where the clear move goes: slot 0's piece lands here, in a line that is
## full but for the two cells it takes.
const PLACE_CLEAR_ORIGIN := Vector3i(2, 2, 0)
## How often the stacker that builds those towers leaves a hole.
const PLACE_HOLE_CHANCE := 0.05
## Where the save case writes. Every worktree of the project shares one
## user:// folder, so the process id keeps two runs apart.
const PLACE_SAVE_DIR := "user://bench_place"

## [name, runs, avg, p95, max], times in microseconds.
var results: Array = []
var opts := {}


## Times its whole frame (#314): the update in _process, its own _draw (the
## gradient) and the draws of the parts it repainted. Each frame's time is
## added at the start of the next.
class TimedBackdrop:
	extends SkyBackdrop
	var times := PackedFloat32Array()
	## This frame's time so far, or -1 before the first.
	var _frame := -1.0

	func begin() -> void:
		times = PackedFloat32Array()
		_frame = -1.0
		DrawUtil.Part.timing = true
		DrawUtil.Part.draw_usec = 0

	func _process(delta: float) -> void:
		if _frame >= 0.0:
			times.append(_frame + DrawUtil.Part.draw_usec)
		DrawUtil.Part.draw_usec = 0
		var t := Time.get_ticks_usec()
		super(delta)
		_frame = Time.get_ticks_usec() - t

	func _draw() -> void:
		var t := Time.get_ticks_usec()
		super()
		if _frame >= 0.0:
			_frame += Time.get_ticks_usec() - t


class TimedWeather:
	extends SkyWeather
	var times := PackedFloat32Array()

	func _draw() -> void:
		var t := Time.get_ticks_usec()
		super()
		times.append(Time.get_ticks_usec() - t)


class TimedHomeArt:
	extends HomeTowerArt
	var times := PackedFloat32Array()

	func _draw() -> void:
		var t := Time.get_ticks_usec()
		super()
		times.append(Time.get_ticks_usec() - t)


## Processed after every other node; times from start() to its _process.
class FrameTimer:
	extends Node
	var times := PackedFloat32Array()
	var _start := 0

	func _init() -> void:
		process_priority = 1000000

	func start() -> void:
		_start = Time.get_ticks_usec()

	func _process(_delta: float) -> void:
		if _start > 0:
			times.append(Time.get_ticks_usec() - _start)


func _initialize() -> void:
	opts = _parse_args(OS.get_cmdline_user_args())
	UI.motion_override = 0
	SkyView.still = false
	_run()


func _run() -> void:
	var only: Array = opts.get("only", SECTIONS)
	print(
		"Benchmark on %s %s, Godot %s" % [OS.get_name(), _cpu(), Engine.get_version_info().string]
	)
	if "sky" in only:
		await _bench_sky()
	if "home_art" in only:
		await _bench_home_art()
	if "island" in only:
		_bench_island()
	if "sky_view" in only:
		_bench_sky_view()
	if "snap" in only:
		_bench_snap()
	if "place" in only:
		_bench_place()
	if "main" in only:
		await _bench_main()
	_report()
	quit(0)


# --- Sections ---


## The sky backdrop and weather, drawn for every season and time of day, then
## mid-crossfade and with Santa.
func _bench_sky() -> void:
	var box := _screen_box()
	var backdrop := TimedBackdrop.new()
	var weather := TimedWeather.new()
	box.add_child(backdrop)
	box.add_child(weather)
	for season in SkyClock.SEASONS:
		for time in SkyClock.TIMES:
			SkyView.show(season, time, true)
			await _time_draws([backdrop, weather], "%s %s" % [season, time])
	SkyView.show("spring", "day", true)
	SkyView.show("winter", "night")
	await _time_draws([backdrop, weather], "crossfade", true)
	SkyView.show("winter", "night", true)
	SkyView.christmas = true
	await _time_draws([backdrop, weather], "christmas")
	SkyView.christmas = false
	box.queue_free()


## Home's tower art, building and crumbling its loop.
func _bench_home_art() -> void:
	SkyView.show("spring", "day", true)
	var box := _screen_box()
	var art := TimedHomeArt.new()
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_child(art)
	art.play([])
	await _time_draws([art], "building")
	box.queue_free()


## The floating island's per-frame work, steady and mid-crossfade (when it
## repaints).
func _bench_island() -> void:
	var island := FloatingIsland.new()
	island.setup(Config.new().grid_size)
	root.add_child(island)
	var calls := int(opts.get("frames", 120))
	SkyView.show("spring", "day", true)
	_add_result("island process steady", _time_calls(calls, func(): island._process(0.016)))
	SkyView.show("winter", "night")
	_add_result("island process crossfade", _time_calls(calls, _faded_process.bind(island)))
	island.queue_free()


func _faded_process(island: FloatingIsland) -> void:
	_hold_fade()
	island._process(0.016)


## SkyView helpers the sky, weather and island call many times a frame.
func _bench_sky_view() -> void:
	var calls := int(opts.get("calls", 2000))
	var cases := {
		"layers": func(): SkyView.layers(),
		"features": func(): SkyView.features(SkyView.season, SkyView.time_of_day),
		"gradient_stops": func(): SkyView.gradient_stops(),
		"sky_color": func(): SkyView.sky_color(0.5),
		"tint": func(): SkyView.tint(),
		"island_color": func(): SkyView.island_color(Color("#7BC96F")),
	}
	SkyView.show("spring", "day", true)
	for key in cases:
		_add_result("sky_view %s steady" % key, _time_calls(calls, cases[key]))
	SkyView.show("winter", "night")
	_hold_fade()
	for key in cases:
		_add_result("sky_view %s crossfade" % key, _time_calls(calls, cases[key]))
	SkyView.show("winter", "night", true)


## The legal-spot search a drag runs on every touch-move (#316), for every
## piece, on an empty tower and a mid-game one.
func _bench_snap() -> void:
	var config := Config.new()
	var calls := maxi(int(opts.get("calls", 2000)) / 20, 10)
	var empty := Game.new(config, 1)
	empty.start()
	var mid := Game.new(config, 1)
	mid.start()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for i in MID_GAME_MOVES:
		var slots: Array = []
		for s in mid.tray.size():
			if mid.tray[s] != null and Rules.has_any_legal(mid.grid, mid.tray[s]):
				slots.append(s)
		if slots.is_empty() or mid.is_over:
			break
		var slot: int = slots[rng.randi() % slots.size()]
		var spots := Rules.legal_positions(mid.grid, mid.tray[slot])
		mid.place(slot, spots[rng.randi() % spots.size()])
	for entry in [["empty", empty], ["mid-game", mid]]:
		var grid = entry[1].grid
		var times := PackedFloat32Array()
		for piece in config.pieces:
			var run := _time_calls(calls, func(): Rules.legal_positions(grid, piece))
			times.append_array(run)
		_add_result("snap legal_positions %s (all pieces)" % entry[0], times)


## The frame the player drops a piece (#369): the placement itself and the
## work it drags in — the line scan, the game-over check, the next tray and
## the auto-save — on towers of a few fills, since all of it gets dearer as
## the tower fills.
##
## The cases that change the game are put back between calls, and the reset
## is not timed.
func _bench_place() -> void:
	var config := Config.new()
	var save_dir := "%s_%d" % [PLACE_SAVE_DIR, OS.get_process_id()]
	var save_path := save_dir.path_join("game.json")
	for fill in _place_fills():
		_bench_place_on(config, fill, save_path)
	SaveFile.remove(save_path)
	if DirAccess.dir_exists_absolute(save_dir):
		DirAccess.remove_absolute(save_dir)


## One tower's worth of the placement cases, named after the fill it
## reached. `Game.place()` is the whole of a move's core work: it snapshots
## the game for the undo, clears the lines through the piece and, since the
## tray still holds pieces, runs the game-over check. The rows under it are
## those parts on their own.
func _bench_place_on(config, fill: float, save_path: String) -> void:
	var calls := maxi(int(opts.get("calls", 2000)) / 20, 10)
	var clear_cells: Array = config.piece_by_id(PLACE_TRAY[0]).cells_at(PLACE_CLEAR_ORIGIN)
	var game := Game.new(config, PLACE_SEED)
	game.start()
	var grid = game.grid
	grid.load_array(place_board(config, clear_cells, fill).to_array())
	for i in mini(PLACE_TRAY.size(), game.tray.size()):
		game.tray[i] = config.piece_by_id(PLACE_TRAY[i])
	var tray: Array = game.tray.duplicate()
	var label := "place %d%%" % roundi(100.0 * grid.filled_count() / grid.cell_count())
	if not Rules.full_lines_through(grid, grid.filled_cells()).is_empty():
		print("%s: full lines left in, so this tower is a stress case, not a played one" % label)
	var snapshot := game.to_dict()
	var reset := func(): game.from_dict(snapshot)

	var clears := _clear_lines(grid, clear_cells)
	var quiet := _quiet_spot(grid, tray, clear_cells)
	_add_result(
		"%s Game.place (clears %d line%s)" % [label, clears, "" if clears == 1 else "s"],
		_time_calls_on(calls, reset, func(): game.place(0, PLACE_CLEAR_ORIGIN))
	)
	if quiet.is_empty():
		print("%s: every move the tray can make clears a line, so that case is left out" % label)
	else:
		var slot: int = quiet.slot
		var origin: Vector3i = quiet.origin
		_add_result(
			"%s Game.place (nothing clears)" % label,
			_time_calls_on(calls, reset, func(): game.place(slot, origin))
		)
	reset.call()

	for c in clear_cells:
		grid.set_filled(c, true)
	_add_result(
		"%s Rules.full_lines_through" % label,
		_time_calls(calls, func(): Rules.full_lines_through(grid, clear_cells))
	)
	for c in clear_cells:
		grid.set_filled(c, false)

	var legal := PackedFloat32Array()
	for piece in config.pieces:
		legal.append_array(
			_time_calls(maxi(calls / 40, 2), func(): Rules.has_any_legal(grid, piece))
		)
	_add_result("%s Rules.has_any_legal (all pieces)" % label, legal)
	# The check as the game ends: every tray piece asked and none fitting.
	# check_game_over() itself stops at the first piece that does fit, which
	# on any tower but the fullest is the first one it asks.
	_add_result(
		"%s Rules.has_any_legal (tray of %d)" % [label, tray.size()],
		_time_calls(calls, _scan_tray.bind(grid, tray))
	)
	_add_result(
		"%s Game.check_game_over (first fit)" % label,
		_time_calls_on(calls, func(): game.is_over = false, game.check_game_over)
	)
	_add_result("%s Dealer.deal" % label, _time_calls(calls, func(): game.dealer.deal(grid)))
	_add_result("%s Game.to_dict" % label, _time_calls(calls, game.to_dict))
	_add_result("%s Config.signature" % label, _time_calls(calls, config.signature))
	# The save as game/main.gd's save_game() writes it after every move. One
	# write first, untimed: the very first makes the folder, and the first
	# to a file the system hasn't seen costs several times the rest.
	var save_data := {"game": snapshot, "view": {"step": 2, "zoom": 12.0}}
	SaveFile.write(save_path, save_data)
	_add_result(
		"%s SaveFile.write" % label,
		_time_calls(maxi(calls / 5, 5), func(): SaveFile.write(save_path, save_data))
	)


## The fills to run the placement cases at, from --fills or PLACE_FILLS.
func _place_fills() -> Array:
	if not opts.has("fills"):
		return PLACE_FILLS
	var out: Array = []
	for part in opts["fills"]:
		var percent := float(part)
		if percent < 1.0 or percent > 99.0:
			push_warning("Ignoring --fills %s: give a percentage from 1 to 99" % part)
			continue
		out.append(percent / 100.0)
	return out if not out.is_empty() else PLACE_FILLS


## A tower `fill` full, as a share of its cells, in which the clear move
## (slot 0's piece at PLACE_CLEAR_ORIGIN, covering `clear_cells`) fills the
## last gap of one line and clears that line alone.
##
## Cells go in one at a time, at the bottom of a column picked at random, as
## play stacks them, with a hole left now and then: a piece may overhang,
## and a clear leaves what was above it floating, so a played tower is
## ragged rather than a flat stack. A cell that would fill a line is put
## back.
##
## No tower with a full line in it can be reached in play — the line clears
## the moment it fills — and that caps a tower at 10 of every 12 cells:
## every line of 6 needs an empty, so every 6x6 layer needs 6. A fill asked
## for above what the rule allows carries on without it, as a stress case
## rather than a state the game can be in; `place %d%%` in a row's name is
## the fill the tower actually reached.
static func place_board(config, clear_cells: Array, fill: float) -> Grid:
	var size: Vector3i = config.grid_size
	var grid := Grid.new(size.x, size.y, size.z)
	# The line the clear move completes: full but for the piece's own cells.
	for c in Rules.line_cells(grid, Rules.AXIS_X, clear_cells[0]):
		if not clear_cells.has(c):
			grid.set_filled(c, true)
	var columns: Array = []
	for y in size.y:
		for x in size.x:
			columns.append(Vector2i(x, y))
	# Cells no stack may ever take: the clear move's own and the holes left
	# behind as it goes.
	var holes := {}
	for c in clear_cells:
		holes[c] = true
	var rng := RandomNumberGenerator.new()
	rng.seed = PLACE_SEED
	var target := int(round(grid.cell_count() * fill))
	# Keeping every line short of full first, then, if the target is still
	# out of reach, the same again without that rule — so the cells the rule
	# turned down are blocked for that pass only. Each pass gives up once it
	# has drawn a tower's worth of columns with nothing left to take.
	for strict in [true, false]:
		var blocked := holes.duplicate()
		var misses := 0
		while grid.filled_count() < target and misses < columns.size():
			var cell := _next_cell(grid, columns[rng.randi() % columns.size()], blocked)
			if cell.z < 0:
				misses += 1
				continue
			if rng.randf() < PLACE_HOLE_CHANCE:
				holes[cell] = true
				blocked[cell] = true
				continue
			grid.set_filled(cell, true)
			if _takes(grid, cell, clear_cells, strict):
				misses = 0
				continue
			grid.set_filled(cell, false)
			blocked[cell] = true
	return grid


## The lowest cell of `column` a stack may take, or one with z = -1 when it
## has none left.
static func _next_cell(grid, column: Vector2i, blocked: Dictionary) -> Vector3i:
	for h in grid.height:
		var c := Vector3i(column.x, column.y, h)
		if not grid.is_filled(c) and not blocked.has(c):
			return c
	return Vector3i(column.x, column.y, -1)


## True when the tower may keep `cell`, which is already filled: the clear
## move still clears its one line, and in `strict` mode no line is full.
static func _takes(grid, cell: Vector3i, clear_cells: Array, strict: bool) -> bool:
	if _clear_lines(grid, clear_cells) > 1:
		return false
	return not strict or Rules.full_lines_through(grid, [cell]).is_empty()


## Asks of every piece in `tray` whether it fits, with no early exit: what
## the game-over check costs on the frame the game ends.
static func _scan_tray(grid, tray: Array) -> void:
	for piece in tray:
		Rules.has_any_legal(grid, piece)


## How many lines filling `cells` would clear on the tower as it stands.
static func _clear_lines(grid, cells: Array) -> int:
	for c in cells:
		grid.set_filled(c, true)
	var lines := Rules.full_lines_through(grid, cells)
	for c in cells:
		grid.set_filled(c, false)
	return lines.size()


## The first tray slot and origin whose move clears nothing, as { "slot",
## "origin" }, or {} when every move the tray can make clears a line.
static func _quiet_spot(grid, tray: Array, clear_cells: Array) -> Dictionary:
	for slot in tray.size():
		for origin in Rules.legal_positions(grid, tray[slot]):
			var cells: Array = tray[slot].cells_at(origin)
			if cells.any(func(c): return clear_cells.has(c)):
				continue
			if _clear_lines(grid, cells) == 0:
				return {"slot": slot, "origin": origin}
	return {}


## The whole game screen's process time per frame, on Home and in an idle
## game: every node's _process, from the start of the frame to the end of
## the last one. Headless never signals the end of drawing, so _draw time
## is left to the sky and home art cases.
func _bench_main() -> void:
	var saves := SmokeSaves.new("benchmark")
	saves.clear()
	var main = load("res://scenes/main.tscn").instantiate()
	saves.use_on(main)
	root.add_child(main)
	var frames := int(opts.get("frames", 120))
	for i in 10:
		await process_frame
	_add_result("main frame home (process)", await _process_times(frames))
	main._on_home_continue()
	for i in 10:
		await process_frame
	_add_result("main frame game idle (process)", await _process_times(frames))
	main.queue_free()
	await process_frame
	saves.clear()


# --- Timing helpers ---


## A Control the size of the phone screen, for the drawing cases.
func _screen_box() -> Control:
	var box := Control.new()
	box.size = SCREEN
	root.add_child(box)
	return box


## Runs the frames option's worth of frames, in which each of `nodes`
## redraws itself as in the game (they time their own _draw), and adds a row
## per node named after its class and `label`.
func _time_draws(nodes: Array, label: String, hold_fade := false) -> void:
	for node in nodes:
		if node.has_method("begin"):
			node.begin()
		else:
			node.times = PackedFloat32Array()
	for i in int(opts.get("frames", 120)):
		if hold_fade:
			_hold_fade()
		await process_frame
	DrawUtil.Part.timing = false
	for node in nodes:
		_add_result("%s draw %s" % [_kind(node), label], node.times)


## Microseconds from the start of each frame to the end of the last
## node's _process.
func _process_times(frames: int) -> PackedFloat32Array:
	var timer := FrameTimer.new()
	root.add_child(timer)
	process_frame.connect(timer.start)
	while timer.times.size() < frames:
		await process_frame
	process_frame.disconnect(timer.start)
	timer.queue_free()
	return timer.times


func _time_calls(calls: int, call: Callable) -> PackedFloat32Array:
	var times := PackedFloat32Array()
	for i in calls:
		var t := Time.get_ticks_usec()
		call.call()
		times.append(Time.get_ticks_usec() - t)
	return times


## Like _time_calls, but `setup` runs before every call without being timed:
## for the cases that change the game and have to be put back.
func _time_calls_on(calls: int, setup: Callable, call: Callable) -> PackedFloat32Array:
	var times := PackedFloat32Array()
	for i in calls:
		setup.call()
		var t := Time.get_ticks_usec()
		call.call()
		times.append(Time.get_ticks_usec() - t)
	return times


## Keeps the current crossfade halfway through.
func _hold_fade() -> void:
	SkyView._changed_msec = Time.get_ticks_msec() - FADE_HOLD_MSEC


func _kind(node: Node) -> String:
	if node is TimedBackdrop:
		return "sky backdrop"
	if node is TimedWeather:
		return "sky weather"
	return "home art"


# --- Output ---


func _add_result(label: String, times: PackedFloat32Array) -> void:
	var total := 0.0
	for t in times:
		total += t
	var avg := total / times.size() if times.size() > 0 else 0.0
	results.append(
		[
			label,
			times.size(),
			avg,
			PerfWindow.percentile(times, 0.95),
			PerfWindow.percentile(times, 1.0)
		]
	)


func _report() -> void:
	print("")
	print("%-48s %6s %10s %10s %10s" % ["case", "runs", "avg us", "p95 us", "max us"])
	for r in results:
		print("%-48s %6d %10.1f %10.1f %10.1f" % r)
	var path: String = opts.get("csv", "")
	if path == "":
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write %s" % path)
		return
	file.store_csv_line(PackedStringArray(["case", "runs", "avg_us", "p95_us", "max_us"]))
	for r in results:
		file.store_csv_line(
			PackedStringArray([r[0], str(r[1]), "%.1f" % r[2], "%.1f" % r[3], "%.1f" % r[4]])
		)
	print("\nWrote %s" % path)


func _cpu() -> String:
	return "%s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()]


func _parse_args(args: PackedStringArray) -> Dictionary:
	var out := {}
	for arg in args:
		var parts := arg.trim_prefix("--").split("=", true, 1)
		var key := parts[0]
		var value := parts[1] if parts.size() > 1 else ""
		if key in ["only", "fills"]:
			out[key] = Array(value.split(","))
		elif key in ["frames", "calls", "csv"]:
			out[key] = value
		else:
			push_warning("Unknown option --%s" % key)
	return out
