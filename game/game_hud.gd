extends RefCounted
## The game screen's widgets: the header, the tower's viewport, the piece tray
## and the controls row. Built in code, to the Gameplay artboard in the Qubist
## designs (390×844 pt).
##
## build() makes them, lays them out under the screen and fills in the node
## references the rest of the screen reads (`score_label`, `tray_slots`,
## `tower`, …), then keeps the axis labels beside the tower as the view moves.
## Everything here reaches the screen through `host`, as DragController and
## ScoreFeedback do. The screen keeps its own behaviour: input, the game's
## signals, the menus and the settings.

const GameOverCard := preload("res://game/game_over_card.gd")
const Palette := preload("res://game/palette.gd")
const PerfCounters := preload("res://game/perf_counters.gd")
const PiecePreview := preload("res://game/piece_preview.gd")
const SkyBackdrop := preload("res://game/sky_backdrop.gd")
const SkyView := preload("res://game/sky_view.gd")
const SkyWeather := preload("res://game/sky_weather.gd")
const Swiper := preload("res://game/swiper.gd")
const TowerRender := preload("res://game/tower_render.gd")
const TowerView := preload("res://game/tower_view.gd")
const UI := preload("res://game/ui_style.gd")
const ViewMath := preload("res://game/view_math.gd")

# Layout, in points (one point is one pixel of the 390×844 base viewport).
const GAP := 8
const TRAY_HEIGHT := 140
const CONTROLS_HEIGHT := 72

## Axis labels around the tower's base (#53): small and quiet, so they don't
## compete with the blocks. They fade out while the tower turns.
const AXIS_LABEL_SIZE := 11
## White, to read on the island's brick rim and earth underside (#23).
const AXIS_LABEL_COLOR := Color(1, 1, 1, 0.92)
const AXIS_LABEL_GAP := 10.0
const AXIS_LABEL_FADE_SECONDS := 0.1

## The game screen (game/main.gd).
var host
## What the axis labels were last placed for (see _labels_moved), so idle
## frames skip them (#319). Read in place, so the check allocates nothing per
## frame (#376).
var _labels_camera := TowerRender.CameraView.new()
var _labels_viewport := Vector2i.ZERO
var _labels_grid := Vector3i.ZERO
var _labels_sizes := PackedVector2Array()


func _init(screen) -> void:
	host = screen


## Builds the screen's widgets and fills in its node references. The cards and
## menus that cover them are the screen's own (see main.gd).
func build() -> void:
	# The sky shows through the tower's viewport, behind the island (#23).
	host.add_child(SkyBackdrop.new())

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", UI.SIDE_MARGIN)
	margin.add_theme_constant_override("margin_right", UI.SIDE_MARGIN)
	margin.add_theme_constant_override("margin_top", UI.SAFE_TOP)
	margin.add_theme_constant_override("margin_bottom", UI.SAFE_BOTTOM)
	host.add_child(margin)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", GAP)
	margin.add_child(column)
	column.add_child(_build_header())
	column.add_child(_build_tower_area())
	column.add_child(_build_tray())
	column.add_child(_build_controls())

	# Over the tower, under the dragged piece, the cards and the menus.
	var weather := SkyWeather.new()
	host.weather = weather
	host.add_child(weather)

	var preview := PiecePreview.new()
	preview.size = Vector2(110, 110)
	preview.unit = 18.0
	preview.visible = false
	host.drag_preview = preview
	host.add_child(preview)


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = UI.HEADER_HEIGHT
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	# Home and Undo sit opposite Settings. Both sides get the same width,
	# so the score stays centered (#163).
	var left := _header_side(BoxContainer.ALIGNMENT_BEGIN)
	host.home_button = SkyView.by_night(UI.icon_button("home", "Home")) as Button
	host.home_button.pressed.connect(host.show_home)
	left.add_child(host.home_button)
	host.undo_button = SkyView.by_night(UI.icon_button("undo", "Undo")) as Button
	host.undo_button.pressed.connect(host.undo)
	left.add_child(host.undo_button)
	row.add_child(left)

	var scores := VBoxContainer.new()
	scores.alignment = BoxContainer.ALIGNMENT_CENTER
	scores.add_theme_constant_override("separation", 2)
	var score := UI.label("0", 36, UI.SKY_INK, HORIZONTAL_ALIGNMENT_CENTER)
	score.add_theme_font_override("font", UI.title_font(600))
	host.score_label = SkyView.ink(score) as Label
	host.best_label = SkyView.muted(UI.label("", 11, UI.SKY_MUTED)) as Label
	host.best_label.add_theme_font_override("font", UI.body_font(700, 1))
	var best_row := HBoxContainer.new()
	best_row.alignment = BoxContainer.ALIGNMENT_CENTER
	best_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	best_row.add_theme_constant_override("separation", 4)
	host.best_row = best_row
	var crown := GameOverCard.Crown.new()
	crown.custom_minimum_size = Vector2(12, 12)
	crown.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	best_row.add_child(crown)
	best_row.add_child(host.best_label)
	scores.add_child(host.score_label)
	scores.add_child(best_row)
	row.add_child(scores)

	var right := _header_side(BoxContainer.ALIGNMENT_END)
	host.settings_button = SkyView.by_night(UI.icon_button("settings", "Settings")) as Button
	host.settings_button.pressed.connect(host.show_settings)
	right.add_child(host.settings_button)
	row.add_child(right)
	return row


## One side of the header. Both sides expand equally around the score.
func _header_side(alignment: BoxContainer.AlignmentMode) -> HBoxContainer:
	var side := HBoxContainer.new()
	side.alignment = alignment
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 8)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return side


func _build_tower_area() -> Control:
	var area := Control.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.clip_contents = true
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.viewport_box = box
	area.add_child(box)

	var sub := SubViewport.new()
	sub.own_world_3d = true
	sub.transparent_bg = true
	TowerRender.apply_quality(sub)
	box.add_child(sub)
	host.tower_viewport = sub
	var tower := TowerView.new()
	host.tower = tower
	sub.add_child(tower)
	tower.setup(host.config.grid_size)
	# A resized or reshown viewport needs fresh frames even when idle. Two of
	# them (#359): the frame the viewport comes back on draws nothing, so a
	# single one would be spent on it and the tower would stay blank until
	# the idle refresh a second later.
	sub.size_changed.connect(func(): tower.request_render(2))
	box.visibility_changed.connect(func(): tower.request_render(2))
	host._apply_setting("grid_ticks")
	tower.rig.view_changed.connect(func(_step): host._refresh())
	tower.move_animation_finished.connect(host._on_move_animation_finished)
	tower.crumble_finished.connect(host._on_crumble_finished)

	for axis_name in Swiper.AXIS_NAMES:
		var axis_label := UI.label(
			axis_name, AXIS_LABEL_SIZE, AXIS_LABEL_COLOR, HORIZONTAL_ALIGNMENT_CENTER
		)
		area.add_child(axis_label)
		host.axis_labels.append(axis_label)

	var chip := UI.label("", 13, UI.SKY_ACCENT, HORIZONTAL_ALIGNMENT_CENTER)
	chip.add_theme_font_override("font", UI.body_font(700))
	chip.add_theme_stylebox_override("normal", UI.card(UI.WHITE, 16, Vector2(12, 6)))
	chip.position = Vector2(12, 12)
	chip.visible = false
	SkyView.by_night(chip)
	host.slice_chip = chip
	area.add_child(chip)

	var show_all := UI.text_button("Show all", 13)
	show_all.custom_minimum_size = Vector2(96, 44)
	show_all.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	show_all.offset_left = -108
	show_all.offset_right = -12
	show_all.offset_top = 8
	show_all.offset_bottom = 52
	show_all.pressed.connect(func(): host._set_slice_depth(0))
	show_all.visible = false
	SkyView.by_night(show_all)
	host.show_all_button = show_all
	area.add_child(show_all)

	# Rotate buttons sit in the bottom corners beside the base, so the swiper
	# can use the whole controls row (it has a third, Z, axis button the
	# design's row leaves out). Round white 56-point buttons, as designed.
	for dir in [-1, 1]:
		var b := UI.icon_button(
			"rotate_left" if dir < 0 else "rotate_right",
			"Rotate tower left" if dir < 0 else "Rotate tower right",
			56,
			28
		)
		b.set_anchors_preset(Control.PRESET_BOTTOM_LEFT if dir < 0 else Control.PRESET_BOTTOM_RIGHT)
		b.offset_left = 4 if dir < 0 else -60
		b.offset_right = 60 if dir < 0 else -4
		b.offset_top = -64
		b.offset_bottom = -8
		b.pressed.connect(host._turn.bind(dir))
		SkyView.by_night(b)
		area.add_child(b)
		host.rotate_buttons.append(b)
	return area


func _build_tray() -> Control:
	var tray := HBoxContainer.new()
	tray.custom_minimum_size.y = TRAY_HEIGHT
	tray.add_theme_constant_override("separation", 12)
	var cards: Array[StyleBoxFlat] = [tray_card(false), tray_card(true)]
	host.tray_cards = cards
	for i in range(host.config.tray_size):
		var slot := PanelContainer.new()
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.mouse_filter = Control.MOUSE_FILTER_STOP
		slot.add_theme_stylebox_override("panel", cards[1])
		slot.gui_input.connect(host._on_slot_input.bind(i))
		var preview := PiecePreview.new()
		preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		slot.add_child(preview)
		SkyView.by_night(slot)
		tray.add_child(slot)
		host.tray_slots.append(slot)
		host.tray_previews.append(preview)
	return tray


## A tray slot's card: white and raised when it holds a piece, a faint
## outline once the piece is placed. Both are built once, into the screen's
## tray_cards;
## SkyView.paint_night() gives whichever a slot takes its night colours.
static func tray_card(filled: bool) -> StyleBoxFlat:
	if filled:
		return UI.card(Palette.TRAY_CARD, 20)
	return UI.box(Color(1, 1, 1, 0.25), 20, Vector2.ZERO, Color(1, 1, 1, 0.7), 2)


func _build_controls() -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = CONTROLS_HEIGHT
	row.add_theme_constant_override("separation", 8)

	var bar := PanelContainer.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.custom_minimum_size.y = 56
	var bar_card := UI.card(UI.WHITE, 28, Vector2(6, 6))
	# Extra room past the slider's end, so the knob doesn't crowd the bar's
	# rounded edge.
	bar_card.content_margin_right = 18
	bar.add_theme_stylebox_override("panel", bar_card)
	host.swiper_bar = bar
	var inner := HBoxContainer.new()
	inner.add_theme_constant_override("separation", 10)
	bar.add_child(inner)

	# The axis toggle: a pale pill track with the chosen axis drawn as the
	# teal primary key, ledge and all (#162).
	var axes := HBoxContainer.new()
	var track := UI.segment_track(axes, 22)
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var group := ButtonGroup.new()
	for mode in [ViewMath.MODE_X, ViewMath.MODE_Y, ViewMath.MODE_Z]:
		var b := UI.segment_button(
			Swiper.AXIS_NAMES[mode], 15, UI.accent_key(20, UI.SKY_ACCENT, 3), UI.WHITE, UI.SKY_MUTED
		)
		b.add_theme_font_override("font", UI.title_font(600))
		b.button_group = group
		b.custom_minimum_size = Vector2(40, 40)
		b.add_theme_stylebox_override("hover", UI.box(Color(1, 1, 1, 0.6), 20))
		b.pressed.connect(host._set_slice_mode.bind(mode))
		b.pressed.connect(host._on_swiper_used)
		axes.add_child(b)
		host.axis_buttons.append(b)
	inner.add_child(track)

	# The chip over the tower names the slice, so the slider gets the bar's
	# full height and a large grabber to make it easy to hit with a thumb.
	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_FILL
	slider.min_value = 0
	slider.max_value = host.config.grid_size.y - 1
	slider.step = 1
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size.y = 40
	UI.style_slider(slider, UI.SKY_ACCENT, Palette.SLIDER_RAIL, 26)
	slider.value_changed.connect(
		func(v: float):
			host._set_slice_depth(int(v))
			host._on_swiper_used()
	)
	slider.drag_started.connect(host.swiper.begin_sweep)
	slider.drag_ended.connect(func(_changed: bool): host.swiper.end_sweep())
	host.slice_slider = slider
	inner.add_child(slider)
	# Navy at night, with the track, axis keys and slider inside it (#219).
	SkyView.by_night(bar)
	row.add_child(bar)

	return row


## Keeps the axis labels beside the base as the view zooms, resizes or turns.
## Only does the work while they fade or when what they sit beside has moved
## (#319).
func update_axis_labels(delta: float) -> void:
	# The front corner swaps halfway through a turn, so hide the labels until
	# the turn ends rather than have them jump.
	var target := 0.0 if host.tower.rig.is_turning() else 1.0
	var moved := _labels_moved()
	var fading := false
	for label in host.axis_labels:
		fading = fading or label.modulate.a != target
	if not fading and not moved:
		return
	var points: Array[Vector2] = host.tower.axis_label_points(AXIS_LABEL_GAP)
	for i in range(host.axis_labels.size()):
		var label: Label = host.axis_labels[i]
		label.modulate.a = move_toward(label.modulate.a, target, delta / AXIS_LABEL_FADE_SECONDS)
		label.position = points[i] - label.size * 0.5
	PerfCounters.bump(PerfCounters.LABEL_UPDATES, host.axis_labels.size())


## Whether anything the axis labels' places depend on has changed since they
## were last placed, remembering what it is now either way: the camera as the
## tower's renderer sees it (turn, height, zoom and shake;
## TowerRender.CameraView), the tower's viewport size and grid, and the
## labels' own sizes.
func _labels_moved() -> bool:
	var moved := _labels_camera.take(host.tower.rig)
	if _labels_viewport != host.tower_viewport.size:
		_labels_viewport = host.tower_viewport.size
		moved = true
	if _labels_grid != host.tower.grid_size:
		_labels_grid = host.tower.grid_size
		moved = true
	if _labels_sizes.size() != host.axis_labels.size():
		_labels_sizes.resize(host.axis_labels.size())
		moved = true
	# A count, not range(): an array per frame is what this check is avoiding.
	for i in host.axis_labels.size():
		if _labels_sizes[i] != host.axis_labels[i].size:
			_labels_sizes[i] = host.axis_labels[i].size
			moved = true
	return moved
