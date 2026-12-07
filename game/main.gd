extends Control
## The game screen, layout D: header, tower, piece tray, controls.
##
## Connects input to the core game and holds the screen's state, its cards and
## its menus. GameHud builds the widgets and fills in the node references the
## rest of this script reads.

enum Screen { GAME, HOME, SETTINGS, STATS }

const Config := preload("res://core/config.gd")
const Game := preload("res://core/game.gd")
const ViewMath := preload("res://game/view_math.gd")
const TowerView := preload("res://game/tower_view.gd")
const SkyView := preload("res://game/sky_view.gd")
const SkyWeather := preload("res://game/sky_weather.gd")
const PiecePreview := preload("res://game/piece_preview.gd")
const GameHud := preload("res://game/game_hud.gd")
const UI := preload("res://game/ui_style.gd")
const Stats := preload("res://core/stats.gd")
const SaveFile := preload("res://core/save_file.gd")
const Settings := preload("res://core/settings.gd")
const SettingsSheet := preload("res://game/settings_sheet.gd")
const StatsScreen := preload("res://game/stats_screen.gd")
const HomeScreen := preload("res://game/home_screen.gd")
const Swiper := preload("res://game/swiper.gd")
const DragController := preload("res://game/drag_controller.gd")
const ScoreFeedback := preload("res://game/score_feedback.gd")
const GameOverCard := preload("res://game/game_over_card.gd")
const Haptics := preload("res://game/haptics.gd")
const Audio := preload("res://game/audio.gd")
const Onboarding := preload("res://core/onboarding.gd")
const TutorialRun := preload("res://game/tutorial_run.gd")
const TutorialOverlay := preload("res://game/tutorial_overlay.gd")
const HintToast := preload("res://game/hint_toast.gd")
const Analytics := preload("res://core/analytics.gd")
const ErrorReporter := preload("res://game/error_reporter.gd")
const FramePacer := preload("res://game/frame_pacer.gd")
const PerfMonitor := preload("res://game/perf_monitor.gd")
const CustomMonitors := preload("res://game/custom_monitors.gd")
const PerfCounters := preload("res://game/perf_counters.gd")
## Loaded only in debug builds, so release builds never reach it (#326).
const BENCH_RUN_PATH := "res://game/bench_run.gd"

const TRAY_FADE_SECONDS := 0.2
## A longer buzz as the tower starts to crumble (#132).
const CRUMBLE_VIBRATE_MS := 300
## How far below the tower area's top edge hints appear.
const HINT_TOP := 64.0

var config: Config = Config.new()
var game: Game
## Lifetime stats (#32), loaded from and saved to `stats_path`.
var stats: Stats = Stats.new()
## Set before the node enters the tree to keep tests off the real save.
var stats_path := "user://stats.json"
## Player settings, loaded from and saved to `settings_path`.
var settings: Settings = Settings.new()
var settings_path := Settings.PATH
## Whether the tutorial and each one-time hint have been shown (#29).
var onboarding: Onboarding = Onboarding.new()
var onboarding_path := "user://onboarding.json"
## Taps and pulses on placements and clears (#27), off with the setting.
var haptics: Haptics = Haptics.new()
## Clacks, crumbles, the combo chime and the music (#26), off with the settings.
var audio: Audio = Audio.new()
## Anonymous gameplay events and error reports (#31), off with the settings.
## No provider yet: debug builds print them, release builds drop them.
var analytics: Analytics = Analytics.new()
## The in-progress game and camera, saved after every placement and when the
## app goes to the background, and resumed on launch (#18).
var game_save_path := "user://game.json"
## Adds the perf monitor (#321): debug builds with a screen only, so release
## builds and the headless tests never run it.
var perf_enabled := OS.is_debug_build() and DisplayServer.get_name() != "headless"
var perf_monitor: PerfMonitor
## The qubist/* counters in Debugger › Monitors (#327), with the perf monitor.
var custom_monitors: CustomMonitors
## The benchmark (game/bench_run.gd, #326) while one is running.
var bench: Node
## The "+points" pop, the combo/streak banner and the header count-up.
var score_feedback := ScoreFeedback.new(self)
## The score the header shows; trails game.score while the counter ticks up.
var shown_score: int:
	get:
		return score_feedback.shown_score

## Builds the screen's widgets and keeps the axis labels beside the tower.
var hud := GameHud.new(self)

var tower: TowerView
var viewport_box: SubViewportContainer
## The SubViewport the tower draws into, under viewport_box.
var tower_viewport: SubViewport
## Petals, leaves, snow and fireflies over the tower (#168).
var weather: SkyWeather
var score_label: Label
## The header's crown and best score.
var best_row: HBoxContainer
var best_label: Label
var tray_slots: Array[PanelContainer] = []
var tray_previews: Array = []
## The two tray cards, built once and shared by the slots: empty at 0,
## filled at 1. A refresh assigns one instead of building one (#374).
var tray_cards: Array[StyleBoxFlat] = []
var drag_preview: PiecePreview
var slice_chip: Label
var show_all_button: Button
var slice_slider: HSlider
var axis_buttons: Array[Button] = []
## Turn left, turn right.
var rotate_buttons: Array[Button] = []
var swiper_bar: PanelContainer
var settings_button: Button
## Back to Home from the game (#163); the game stays saved for Continue.
var home_button: Button
## Takes back the last move (#184). Dimmed when there is nothing to undo.
var undo_button: Button
## Axis labels on the tower, indexed by ViewMath mode.
var axis_labels: Array[Label] = []
var game_over_card: GameOverCard
var settings_sheet: SettingsSheet
var stats_screen: StatsScreen
var home: HomeScreen
var tutorial_overlay: TutorialOverlay
var hint_toast: HintToast

## Slice mode, depth and the sweep plane's fade.
var swiper: Swiper = Swiper.new(config.grid_size)

## Dragging a piece from the tray onto the tower.
var drag := DragController.new(self)
## The three-move tutorial (#29), played on this screen.
var tutorial := TutorialRun.new(self)

## The game already added to `stats`, so it is never counted twice.
var _recorded_game: Game
## The last game a game_quit was sent for, so leaving it twice sends once.
var _quit_sent_game: Game
## Which screen is showing (#240). Set only by _show_screen().
var _screen: Screen = Screen.GAME
## GAME or HOME: what the Settings sheet and the Stats screen sit over
## and close back to. Set only by _show_screen().
var _base_screen: Screen = Screen.GAME
## Stats was opened from the Settings sheet, so Back returns there; from
## Home, Back just closes it.
var _stats_from_settings := false
var _touches := {}
var _pinch_distance := 0.0
## Game over arrived while the move animation was playing; show it after.
var _pending_game_over := false
## True while game.place() runs, so a game over it raises waits for the
## move's animation, which starts just after.
var _placing := false
## Whether each tray slot held a piece when its card was last written, so
## the card and its night colours are only written when that changes (#374).
var _tray_filled: Array[bool] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	stats.from_dict(SaveFile.read(stats_path))
	settings.from_dict(SaveFile.read(settings_path))
	onboarding.from_dict(SaveFile.read(onboarding_path))
	SkyView.start(settings)
	# Before add_child(audio) and the ErrorReporter, so neither starts on a
	# default the player has turned off.
	for key in settings.to_dict():
		_apply_setting(key)
	add_child(audio)
	if analytics.backend == null and OS.is_debug_build():
		analytics.backend = Analytics.LogBackend.new()
	add_child(ErrorReporter.new(analytics))
	drag.target_changed.connect(_refresh_blocks)
	drag.dropped.connect(_place)
	hud.build()
	# Every slot starts out with the filled card (see _tray_filled).
	_tray_filled.resize(tray_slots.size())
	_tray_filled.fill(true)
	_build_screens()
	if perf_enabled:
		custom_monitors = CustomMonitors.new(self)
		add_child(custom_monitors)
		perf_monitor = PerfMonitor.new(perf_scene, viewport_box.get_child(0))
		add_child(perf_monitor)
	if not resume_game():
		new_game()
	show_home()
	# After the first blocks are drawn, so the real fill doesn't end the pass
	# before it has drawn a frame (#355).
	tower.warm_passes()
	if OS.is_debug_build():
		var bench_run := load(BENCH_RUN_PATH)
		var args: PackedStringArray = bench_run.command_line()
		if bench_run.requested(args):
			var options: Dictionary = bench_run.options_from(args)
			start_benchmark.call_deferred(options)


func _notification(what: int) -> void:
	if (
		what
		in [
			NOTIFICATION_APPLICATION_PAUSED,
			NOTIFICATION_APPLICATION_FOCUS_OUT,
			NOTIFICATION_WM_CLOSE_REQUEST
		]
	):
		save_game()
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		_send_quit(Analytics.QUIT_BACKGROUNDED)


## Sends game_quit if a game is in progress (not the tutorial's), once per
## game.
func _send_quit(reason: String) -> void:
	if tutorial.is_active() or bench_running() or not can_continue() or _quit_sent_game == game:
		return
	_quit_sent_game = game
	analytics.game_quit(game, reason)


func new_game() -> void:
	_send_quit(Analytics.QUIT_NEW_GAME)
	var fresh := Game.new(config)
	_use_game(fresh)
	fresh.start()
	_refresh()
	save_game()


## Picks up the saved game and camera. Returns false, leaving nothing
## resumed, if there is no save or it doesn't fit the current config.
func resume_game() -> bool:
	var data := SaveFile.read(game_save_path)
	if data.is_empty():
		return false
	var saved := Game.new(config)
	if not saved.from_dict(data.get("game", {})):
		SaveFile.remove(game_save_path)
		return false
	if saved.is_over:
		# The app closed before the game-over screen counted it.
		game = saved
		_record_finished_game()
		return false
	_use_game(saved)
	var view: Dictionary = data.get("view", {})
	tower.rig.restore(int(view.get("step", 0)), float(view.get("zoom", tower.rig.camera.size)))
	_refresh()
	return true


## Writes the current game and camera to `game_save_path`. A finished game
## that is already in the stats is not saved, so it can't be counted again.
## Nothing is written during the tutorial: the player's game was saved as it
## started and is put back after.
func save_game() -> void:
	if game == null or tutorial.is_active() or bench_running():
		return
	if _recorded_game == game:
		SaveFile.remove(game_save_path)
		return
	(
		SaveFile
		. write(
			game_save_path,
			{
				"game": game.to_dict(),
				"view": {"step": tower.rig.view_step(), "zoom": tower.rig.camera.size},
			}
		)
	)


func _use_game(next: Game) -> void:
	drag.clear()
	tower.cancel_move_animation()
	tower.clear_crumble()
	_pending_game_over = false
	game = next
	# The tutorial hands back a game that is already connected.
	if not game.game_over.is_connected(_on_game_over):
		game.game_over.connect(_on_game_over)
		game.tray_refilled.connect(_on_tray_refilled)
	game_over_card.close()
	score_feedback.snap()


func _process(delta: float) -> void:
	hud.update_axis_labels(delta)
	tutorial.update()
	# Undo depends on drags, menus and animations, so it is checked each frame
	# and written only when it changes.
	var undo_off := not can_undo()
	if undo_button.disabled != undo_off:
		undo_button.disabled = undo_off
	update_sky(delta)
	if swiper.update_sweep(delta, tower.rig.is_turning()):
		tower.set_sweep_alpha(swiper.sweep_alpha())
	if drag.is_dragging() or tower.is_animating() or tower.rig.is_turning() or SkyView.is_fading():
		FramePacer.mark_active()
	FramePacer.update()
	if _can_prepare_spots():
		drag.prepare()
	_update_tower_rendering(delta)


## Whether this frame is quiet enough to work out the next drag's snap spots
## (#355): one tray piece a frame while nothing is being dragged or animated,
## so the drag's own first frame doesn't run the search. An idle frame has
## almost no other work in it (see docs/performance.md), and everything
## prepared is dropped as soon as the grid changes.
func _can_prepare_spots() -> bool:
	return (
		not drag.is_dragging()
		and not game.is_over
		and not tower.is_animating()
		and not tower.is_crumbling()
		and not tower.rig.is_turning()
	)


## Lets the tower's SubViewport draw only on the frames that need it (#313):
## every frame while the frame pacer is active, otherwise only when the tower
## asks (see TowerView.should_render). The custom monitors count renders
## from the update mode set here.
func _update_tower_rendering(delta: float) -> void:
	var active := FramePacer.current_target() == FramePacer.ACTIVE_FPS
	var wanted := tower.should_render(active, delta)
	if tower.is_warming():
		# The warm-up pass (#355) has to draw while Home still covers the
		# game, where UPDATE_WHEN_VISIBLE would draw nothing. UPDATE_ONCE
		# clears itself on the renderer's side, so set it every frame.
		tower_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		return
	var mode := SubViewport.UPDATE_WHEN_VISIBLE if wanted else SubViewport.UPDATE_DISABLED
	if tower_viewport.render_target_update_mode != mode:
		tower_viewport.render_target_update_mode = mode


## Follows the clock when Settings says the sky follows the day, but never
## while a piece is being dragged (#168). Applies the current sky's light,
## snow and night (#253) to the game. The score's colours follow the sky through SkyView.ink()
## and muted() (#204).
func update_sky(delta: float) -> void:
	SkyView.follow_clock(delta, drag.is_dragging() or bench_running())
	var tint := SkyView.tint()
	if viewport_box.modulate != tint:
		viewport_box.modulate = tint
		PerfCounters.bump(PerfCounters.LABEL_UPDATES)
	var snow := SkyView.snow_amount()
	if not is_equal_approx(tower.snow_amount(), snow):
		tower.set_snow(snow)
	var night := SkyView.night_amount()
	if not is_equal_approx(tower.night_amount(), night):
		tower.set_night(night)


# --- Input ---


func _input(event: InputEvent) -> void:
	# The benchmark drives the drag and the view itself.
	if bench_running():
		return
	if drag.is_dragging():
		if event is InputEventMouseMotion:
			drag.update(event.position)
			get_viewport().set_input_as_handled()
		elif (
			event is InputEventMouseButton
			and event.button_index == MOUSE_BUTTON_LEFT
			and not event.pressed
		):
			drag.end(event.position)
			_refresh()
			get_viewport().set_input_as_handled()
		return
	if menu_open():
		return
	_handle_zoom(event)


func _on_slot_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		start_drag(index, event.global_position)
		accept_event()


func _handle_zoom(event: InputEvent) -> void:
	var over_tower := false
	if event is InputEventMouse:
		over_tower = viewport_box.get_global_rect().has_point(event.position)
	if event is InputEventMouseButton and event.pressed and over_tower:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0 / 1.1)
	elif event is InputEventMagnifyGesture:
		_zoom(event.factor)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		_pinch_distance = _touch_spread()
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _touches.size() == 2:
			var spread := _touch_spread()
			if _pinch_distance > 0.0 and spread > 0.0:
				_zoom(spread / _pinch_distance)
			_pinch_distance = spread


## Zooms the view and reminds the player that the view zooms.
func _zoom(factor: float) -> void:
	tower.rig.zoom_by(factor)
	show_hint("zoom")


func _touch_spread() -> float:
	if _touches.size() != 2:
		return 0.0
	var points: Array = _touches.values()
	return (points[0] as Vector2).distance_to(points[1])


# --- Dragging a piece ---


## A finger went down on tray slot `index`. Does nothing while a move can't
## start.
func start_drag(index: int, finger: Vector2) -> void:
	if game.is_over or _board_covered() or game.tray[index] == null:
		return
	drag.start(index, finger)


## The dragged piece was let go over a legal spot.
func _place(index: int, origin: Vector3i) -> void:
	_placing = true
	var result: Dictionary = game.place(index, origin)
	_placing = false
	if result.ok:
		haptics.tap()
		audio.land()
		if not result.lines.is_empty():
			# Pulse and crumble as the cleared cubes start to break, after they land.
			var lines: int = result.lines.size()
			var cubes_break := get_tree().create_timer(TowerView.LAND_SECONDS).timeout
			cubes_break.connect(haptics.clear.bind(lines))
			cubes_break.connect(audio.clear.bind(lines))
		# Sliced-away cubes stay faded instead of animating.
		tower.play_move(
			result.placed,
			result.cleared,
			_faded_cells(game.grid.filled_cells()),
			result.lines.size()
		)
		score_feedback.show_gain(result)
		if tutorial.is_active():
			tutorial.placed()
		elif game.moves == 1:
			analytics.game_started()
		save_game()


## True when the Undo button may take back the last move: not during the
## tutorial, a drag or a move animation, and not with anything covering the
## game.
func can_undo() -> bool:
	return (
		game != null
		and game.can_undo()
		and not tutorial.is_active()
		and not drag.is_dragging()
		and not _board_covered()
	)


## Takes back the last move (#184): the piece goes back to its slot and the
## tower, score and tray are redrawn as they were, without animation.
func undo() -> void:
	if not can_undo() or not game.undo():
		return
	haptics.tap()
	score_feedback.snap()
	_refresh()
	save_game()


# --- View controls ---


func _turn(quarter_turns: int) -> void:
	tower.rig.turn(quarter_turns)
	tutorial.view_used()
	show_hint("rotate")
	_refresh()


## The player moved the swiper's slider or picked its axis.
func _on_swiper_used() -> void:
	swiper.bump()
	if swiper.is_sliced():
		tutorial.view_used()
	show_hint("swiper")


func _set_slice_mode(mode: int) -> void:
	swiper.mode = mode
	_refresh()


func _set_slice_depth(depth: int) -> void:
	swiper.depth = depth
	if int(slice_slider.value) != depth:
		slice_slider.set_value_no_signal(depth)
	_refresh()


# --- Drawing state ---


func _refresh() -> void:
	if game == null:
		return
	score_feedback.tick_to(game.score)

	var step := tower.rig.view_step()
	for i in range(tray_slots.size()):
		var piece = game.tray[i] if i < game.tray.size() else null
		tray_previews[i].set_piece(piece, step)
		# The slot keeps its card until it fills or empties; a card swapped
		# in needs its night colours (#374).
		var filled := piece != null
		if filled != _tray_filled[i]:
			_tray_filled[i] = filled
			tray_slots[i].add_theme_stylebox_override("panel", tray_cards[int(filled)])
			SkyView.paint_night(tray_slots[i])

	swiper.fit(step)
	slice_slider.max_value = swiper.layer_count(step) - 1
	slice_slider.set_value_no_signal(swiper.depth)
	slice_chip.visible = swiper.is_sliced()
	show_all_button.visible = swiper.is_sliced()
	slice_chip.text = swiper.chip_text(step)
	PerfCounters.bump(PerfCounters.LABEL_UPDATES)
	for i in range(axis_buttons.size()):
		axis_buttons[i].set_pressed_no_signal(i == swiper.mode)

	_refresh_blocks()


func _refresh_blocks() -> void:
	var filled: Array = game.grid.filled_cells()
	var faded := _faded_cells(filled)
	var step := tower.rig.view_step()
	var shade := swiper.shade(filled, faded, step)
	tower.update_blocks(filled, faded, shade.behind)
	tower.set_sweep(swiper.plane(step), swiper.toward_viewer(step), shade.cap)


## Which of `filled` to draw see-through: those the swiper has cut away,
## plus, while dragging, those that would hide the ghost.
func _faded_cells(filled: Array) -> Dictionary:
	var faded := swiper.faded_cells(filled, tower.rig.view_step())
	drag.fade_occluders(faded, filled)
	return faded


func _on_move_animation_finished() -> void:
	_refresh_blocks()
	tutorial.move_finished()
	if _pending_game_over:
		_pending_game_over = false
		_on_game_over(game.score)


## Skips any running animation, the crumble included. Used by the smoke
## test.
func finish_animations() -> void:
	tower.finish_move_animation()
	tower.finish_crumble()
	score_feedback.snap()


## Once the last move has played out, the tower crumbles (#132), then the
## game-over card comes up. Under Reduce Motion the tower stays standing and
## the card comes up straight away.
func _on_game_over(_final_score: int) -> void:
	if _placing or tower.is_animating():
		_pending_game_over = true
		return
	_record_finished_game()
	if not tower.has_crumbled():
		Input.vibrate_handheld(CRUMBLE_VIBRATE_MS)
		if UI.reduce_motion():
			_open_game_over_card()
		else:
			tower.play_crumble(game.grid.filled_cells())
	elif not tower.is_crumbling():
		_open_game_over_card()


func _on_crumble_finished() -> void:
	# Left for Home mid-crumble: the card would cover it.
	if game.is_over and not menu_open():
		_open_game_over_card()


func _open_game_over_card() -> void:
	# Above the last move's score pop and banner. Menus can't open while the
	# card is up, so it never covers them.
	game_over_card.move_to_front()
	game_over_card.open(game, stats.best_score)


## Adds the finished game to the lifetime stats and saves them, once per game.
func _record_finished_game() -> void:
	if _recorded_game == game or not game.is_over or bench_running():
		return
	_recorded_game = game
	stats.record_game(game)
	score_feedback.refresh_best()
	analytics.game_over(game)
	SaveFile.write(stats_path, stats.to_dict())
	SaveFile.remove(game_save_path)


## True while Home, the Settings sheet or the Stats screen covers the game.
func menu_open() -> bool:
	return _screen != Screen.GAME


## True while the board can't be used: a menu or the game-over card is over
## it, or the last move is still animating — no new move until that one has
## finished, so the grid and the view stay in step. Both `start_drag()` and
## `can_undo()` go through this, so a new overlay only has to be listed here.
func _board_covered() -> bool:
	return game_over_card.visible or menu_open() or tower.is_animating()


## What is on screen, for the perf monitor's log (#321).
## The benchmark's phase while it runs (#326).
func perf_scene() -> String:
	return bench.scene_name() if bench_running() else _screen_name()


func _screen_name() -> String:
	match _screen:
		Screen.HOME:
			return "home"
		Screen.STATS:
			return "stats"
		Screen.SETTINGS:
			return "settings"
	if game_over_card != null and game_over_card.visible:
		return "game_over"
	if tutorial.is_active():
		return "tutorial"
	if drag.is_dragging():
		return "drag"
	if FramePacer.current_target() == FramePacer.ACTIVE_FPS:
		return "game_active"
	return "game_idle"


## True if there's a game worth resuming: started and not over.
func can_continue() -> bool:
	return game != null and not game.is_over and game.moves > 0


## Shows one screen and hides the others, the 3D viewport included (#240).
## GAME and HOME are the screens the player is on; SETTINGS and STATS
## open over whichever of those is showing and leave it behind them, so
## closing them returns there. Nothing is drawn behind Home, so the 3D
## view rests while it is up.
func _show_screen(which: Screen) -> void:
	if which == Screen.GAME or which == Screen.HOME:
		_base_screen = which
	_screen = which
	home.visible = _base_screen == Screen.HOME
	viewport_box.visible = _base_screen == Screen.GAME
	settings_sheet.visible = which == Screen.SETTINGS
	stats_screen.visible = which == Screen.STATS


## Shows Home over the game (#72). The game stays saved, ready for Continue.
func show_home() -> void:
	drag.clear()
	save_game()
	game_over_card.close()
	var resume := can_continue()
	home.open(
		stats.best_score if stats.has_best() else -1,
		game.score if resume else -1,
		game.grid.filled_cells() if resume else []
	)
	_show_screen(Screen.HOME)


func _leave_home() -> void:
	_show_screen(Screen.GAME)
	_refresh()


func _on_home_new_game() -> void:
	# A new player gets the tutorial first, then this fresh game (#29).
	var teach := onboarding.should_auto_start(stats.games_played, can_continue())
	new_game()
	_leave_home()
	if teach:
		start_tutorial()


func _on_home_continue() -> void:
	_leave_home()


func _on_home_stats() -> void:
	_stats_from_settings = false
	stats_screen.open(stats)
	_show_screen(Screen.STATS)


## Plays the tutorial over whatever is showing (#29). Home's How to play
## returns to Home after; Settings' Replay tutorial returns to where the
## sheet was opened from.
func start_tutorial(on_done := Callable()) -> void:
	drag.clear()
	hint_toast.dismiss()
	_show_screen(Screen.GAME)
	tutorial.start(on_done)


func _on_replay_tutorial() -> void:
	start_tutorial(show_home if _base_screen == Screen.HOME else Callable())


func _save_onboarding() -> void:
	SaveFile.write(onboarding_path, onboarding.to_dict())


## The tutorial was finished or skipped: it won't start on its own again.
func onboarding_done() -> void:
	onboarding.tutorial_done = true
	_save_onboarding()


## Shows one-time hint `key` (core/onboarding.gd HINTS) if the player hasn't
## had it yet. Not during the tutorial, which teaches the same controls, nor
## with Settings › Tips off (#164); a hint skipped that way stays unseen.
func show_hint(key: String) -> void:
	if (
		not settings.tips
		or tutorial.is_active()
		or bench_running()
		or menu_open()
		or not onboarding.see(key)
	):
		return
	_save_onboarding()
	hint_toast.show_hint(key, viewport_box.get_global_rect(), HINT_TOP)


func _on_tutorial_finished(completed: bool) -> void:
	if completed and not menu_open():
		hint_toast.show_hint("tutorial_done", viewport_box.get_global_rect(), HINT_TOP)


## Starts the benchmark (#326) with `options` (BenchRun.options_from()), in
## debug builds only, unless one is running or the tutorial is. Returns it,
## or null.
func start_benchmark(options := {}) -> Node:
	if not OS.is_debug_build() or bench_running() or tutorial.is_active():
		return null
	bench = load(BENCH_RUN_PATH).new(self, options)
	add_child(bench)
	return bench


func bench_running() -> bool:
	return bench != null and is_instance_valid(bench) and bench.is_running()


func show_settings() -> void:
	drag.clear()
	settings_sheet.open(_base_screen == Screen.GAME)
	_show_screen(Screen.SETTINGS)


## The sheet closed itself (its close button, the dim behind it or the
## benchmark button), so the screen under it is on show again.
func _on_settings_closed() -> void:
	_show_screen(_base_screen)


## Hands setting `key` to whatever it drives: every key at startup, and one
## again each time the player changes it. A new setting is applied here only.
## At startup the screen isn't built yet, so the builders apply what they own.
func _apply_setting(key: String) -> void:
	var value = settings.get(key)
	match key:
		"music", "sound_effects", "music_volume", "sound_effects_volume":
			audio.set(key, value)
		"haptics":
			haptics.enabled = value
		"analytics":
			analytics.enabled = value
		"grid_ticks":
			if tower != null:
				tower.set_grid_ticks(value)
		"tips":
			if not value and hint_toast != null:
				hint_toast.dismiss()
		"sky_follows_day", "sky_season", "sky_time", "sky_christmas":
			SkyView.follow(settings)


## Changes one on/off setting (#20), applies it and saves the settings.
## `key` is a Settings field name.
func set_setting(key: String, on: bool) -> void:
	settings.set(key, on)
	settings_sheet.set_switch(key, on)
	if key == "sky_follows_day" and not on:
		# Start the pickers on what's showing, so nothing jumps.
		for choice in [["sky_season", SkyView.season], ["sky_time", SkyView.time_of_day]]:
			settings.set(choice[0], choice[1])
			settings_sheet.set_choice(choice[0], choice[1])
		settings.sky_christmas = SkyView.christmas
		settings_sheet.set_switch("sky_christmas", SkyView.christmas)
	_apply_setting(key)
	_save_settings()


## Picks a season or time of day for the sky (#168), shows it and saves the
## settings. `key` is "sky_season" or "sky_time".
func set_choice(key: String, value: String) -> void:
	if not (Settings.CHOICES[key] as Array).has(value):
		return
	settings.set(key, value)
	settings_sheet.set_choice(key, value)
	_apply_setting(key)
	_save_settings()


## Changes the music or sound effects volume (#165), applies it and saves the
## settings. `key` is "music_volume" or "sound_effects_volume"; `value` is 0–1.
func set_volume(key: String, value: float) -> void:
	settings.set(key, clampf(value, 0.0, 1.0))
	_apply_setting(key)
	_save_settings()


func _save_settings() -> void:
	SaveFile.write(settings_path, settings.to_dict())


func show_stats() -> void:
	_stats_from_settings = true
	stats_screen.open(stats)
	_show_screen(Screen.STATS)


func _on_stats_back() -> void:
	if _stats_from_settings:
		show_settings()
	else:
		_show_screen(_base_screen)


## New pieces fade into their slots, one after another.
func _on_tray_refilled(_tray: Array) -> void:
	for i in range(tray_previews.size()):
		var preview: Control = tray_previews[i]
		preview.modulate.a = 0.0
		var tween := preview.create_tween()
		tween.tween_interval(i * 0.06)
		tween.tween_property(preview, "modulate:a", 1.0, TRAY_FADE_SECONDS)


# --- The cards and menus ---


## The cards and menus that cover the game screen, in the order they sit in.
## The widgets under them are the HUD's (game/game_hud.gd).
func _build_screens() -> void:
	game_over_card = GameOverCard.new()
	game_over_card.play_again_pressed.connect(new_game)
	game_over_card.home_pressed.connect(show_home)
	add_child(game_over_card)
	# Under Home and the menus, so they cover it.
	hint_toast = HintToast.new()
	add_child(hint_toast)

	home = HomeScreen.new()
	home.island.pieces = config.pieces
	home.new_game_pressed.connect(_on_home_new_game)
	home.continue_pressed.connect(_on_home_continue)
	home.stats_pressed.connect(_on_home_stats)
	home.settings_pressed.connect(show_settings)
	home.how_to_play_pressed.connect(start_tutorial.bind(show_home))
	add_child(home)

	settings_sheet = SettingsSheet.new()
	settings_sheet.stats_pressed.connect(show_stats)
	settings_sheet.home_pressed.connect(show_home)
	settings_sheet.closed.connect(_on_settings_closed)
	settings_sheet.setting_toggled.connect(set_setting)
	settings_sheet.volume_changed.connect(set_volume)
	settings_sheet.choice_changed.connect(set_choice)
	settings_sheet.next_track_pressed.connect(audio.next_track)
	audio.track_changed.connect(settings_sheet.set_now_playing)
	settings_sheet.set_now_playing(audio.track_title(), audio.track_artist())
	settings_sheet.tutorial_pressed.connect(_on_replay_tutorial)
	settings_sheet.benchmark_pressed.connect(func(): start_benchmark())
	settings_sheet.show_settings(settings)
	add_child(settings_sheet)
	stats_screen = StatsScreen.new()
	stats_screen.back_pressed.connect(_on_stats_back)
	add_child(stats_screen)

	tutorial_overlay = TutorialOverlay.new()
	tutorial_overlay.skip_pressed.connect(tutorial.skip)
	tutorial.finished.connect(_on_tutorial_finished)
	add_child(tutorial_overlay)


# --- Test hooks ---


## Turns the view as the rotate buttons do. With `instant`, the turn ends at
## once instead of animating. Used by the smoke test.
func turn(quarter_turns: int, instant := false) -> void:
	_turn(quarter_turns)
	if instant:
		tower.rig.finish_turn()


## Sets the swiper's axis and depth, as its buttons and slider do, without
## the hints they show. Used by the smoke test.
func set_slice(mode: int, depth: int) -> void:
	_set_slice_mode(mode)
	_set_slice_depth(depth)


## Places a piece through the same drag path a finger would take: presses the
## tray slot, moves to where the ghost would snap, releases. Returns true if a
## move was made. Used by the smoke test.
func autoplay_one_move() -> bool:
	for i in range(game.tray.size()):
		var piece = game.tray[i]
		if piece == null:
			continue
		var options := drag.snap_origins(piece)
		if options.is_empty():
			continue
		var origin: Vector3i = options[options.size() >> 1]
		var center := ViewMath.cells_center(piece.cells_at(origin), config.grid_size)
		var finger := (
			viewport_box.get_global_rect().position
			+ tower.project_point(center)
			+ Vector2(0, DragController.LIFT)
		)
		var before := game.moves
		start_drag(i, finger)
		if not drag.is_dragging():
			return false
		drag.update(finger)
		drag.end(finger)
		_refresh()
		return game.moves == before + 1
	return false
