extends RefCounted
## Colours and widget builders shared by the game screen, the Settings sheet,
## the Stats screen and Home, following the Qubist designs canvas.

const IconButton := preload("res://game/icon_button.gd")
const Palette := preload("res://game/palette.gd")

## Fredoka for titles and numbers, Inter for UI text. Both are variable fonts,
## so each weight is a FontVariation on the one file. Inter at 400 is also the
## project's default font, set in assets/ui_theme.tres.
const FREDOKA: FontFile = preload("res://assets/fonts/Fredoka-Variable.ttf")
const INTER: FontFile = preload("res://assets/fonts/Inter-Variable.ttf")

const WHITE := Color.WHITE
## Fully transparent, for a box with no fill or border.
const CLEAR := Color(0, 0, 0, 0)
const DIM_INK := Palette.DIM_INK
const SKY_INK := Palette.INK
const SKY_MUTED := Palette.MUTED
const SKY_ACCENT := Palette.ACCENT
const ACCENT_LEDGE := Palette.ACCENT_LEDGE
const CARD_SHADOW := Palette.CARD_SHADOW
const CARD_HOVER := Palette.CARD_HOVER
const CARD_PRESSED := Palette.CARD_PRESSED
const SEGMENT_TRACK := Palette.SEGMENT_TRACK
const SLIDER_RAIL := Palette.SLIDER_RAIL
const SWITCH_OFF := Palette.SWITCH_OFF
const TRAY_CARD := Palette.TRAY_CARD

## Points kept clear of the notch and the home indicator (390×844 iPhone).
const SAFE_TOP := 54
const SAFE_BOTTOM := 34
const SIDE_MARGIN := 16
## The top bar's height on every screen, so its buttons don't move between
## them (#333).
const HEADER_HEIGHT := 56

static var _fonts := {}

## Tests set this to 1 or 0 to force Reduce Motion on or off; -1 asks the
## device.
static var motion_override := -1


## Whether iOS Reduce Motion is on (#116). Everything that moves on its own
## checks this and holds still, fades or jumps to its end instead.
static func reduce_motion() -> bool:
	if motion_override >= 0:
		return motion_override == 1
	# 1 is on; 0 is off and -1 is unknown, which shouldn't freeze anything.
	return DisplayServer.accessibility_should_reduce_animation() == 1


## Fredoka at `weight` (300–700), for titles, the wordmark and scores.
## `spacing` adds that many pixels between glyphs.
static func title_font(weight: int = 600, spacing: int = 0) -> FontVariation:
	return _font(FREDOKA, weight, spacing)


## Inter at `weight` (100–900), for everything else.
static func body_font(weight: int = 400, spacing: int = 0) -> FontVariation:
	return _font(INTER, weight, spacing)


## One shared FontVariation per family, weight and spacing, so screens that
## ask for the same font reuse its glyph cache.
static func _font(base: FontFile, weight: int, spacing: int) -> FontVariation:
	var key := "%s:%d:%d" % [base.resource_path, weight, spacing]
	if not _fonts.has(key):
		var font := FontVariation.new()
		font.base_font = base
		font.variation_opentype = {
			TextServerManager.get_primary_interface().name_to_tag("wght"): weight
		}
		font.spacing_glyph = spacing
		_fonts[key] = font
	return _fonts[key]


## A rounded `bg` box. It has no border unless `width` and `border` are given.
static func box(
	bg: Color, radius: int, padding := Vector2.ZERO, border := CLEAR, width: int = 0
) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(width)
	b.set_corner_radius_all(radius)
	b.content_margin_left = padding.x
	b.content_margin_right = padding.x
	b.content_margin_top = padding.y
	b.content_margin_bottom = padding.y
	b.anti_aliasing = true
	return b


static func label(
	text: String, font_size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT
) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A borderless card: `color` with rounded corners and a soft `shadow` ledge
## `drop` points deep below it.
static func card(
	color: Color, radius: int, padding := Vector2.ZERO, drop: int = 3, shadow: Color = CARD_SHADOW
) -> StyleBoxFlat:
	var b := box(color, radius, padding)
	b.shadow_color = shadow
	b.shadow_size = 1
	b.shadow_offset = Vector2(0, drop)
	return b


## Sets a button's normal, hover and pressed styles to a white card whose
## ledge shrinks while pressed.
static func style_card_button(b: Button, radius: int, padding := Vector2.ZERO) -> void:
	b.add_theme_stylebox_override("normal", card(WHITE, radius, padding))
	b.add_theme_stylebox_override("hover", card(CARD_HOVER, radius, padding))
	b.add_theme_stylebox_override("pressed", card(CARD_PRESSED, radius, padding, 1))
	b.add_theme_stylebox_override("disabled", card(WHITE, radius, padding))


## Sets a button's normal, hover and pressed styles to a raised key: a `face`
## over a solid `ledge` `drop` points deep, which shrinks to a single point
## while pressed. Hover lightens the face and pressed darkens it.
static func style_raised_button(
	b: Button, face: Color, ledge: Color, radius: int, drop: int = 4
) -> void:
	b.add_theme_stylebox_override("normal", card(face, radius, Vector2.ZERO, drop, ledge))
	b.add_theme_stylebox_override(
		"hover", card(face.lightened(0.06), radius, Vector2.ZERO, drop, ledge)
	)
	b.add_theme_stylebox_override(
		"pressed", card(face.darkened(0.08), radius, Vector2.ZERO, 1, ledge)
	)


## A raised button `height` points tall, styled by style_raised_button()
## (#243): the one builder behind Home's New game and Continue, the game-over
## card's Play again and primary text buttons.
static func raised_button(
	face: Color, ledge: Color, radius: int, height: int, drop: int = 4
) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = height
	style_raised_button(b, face, ledge, radius, drop)
	return b


## A white icon tile. Pass `radius` = side / 2 for a round button. In a row
## taller than `side` it stays square, centered (#255).
static func icon_button(
	kind: String, tooltip: String, side: int = 44, radius: int = 14
) -> IconButton:
	var b := IconButton.new(kind, tooltip)
	b.icon_color = SKY_INK
	b.custom_minimum_size = Vector2(side, side)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	style_card_button(b, radius)
	return b


## Maps the designs' 24-unit icon grid onto `rect` for draw_icon(): the grid
## stays square, spans `rect`'s shorter side and sits in the middle of it, so
## grid point (12, 12) lands on `rect`'s centre.
static func icon_grid(rect: Rect2) -> Transform2D:
	var unit := minf(rect.size.x, rect.size.y) / 24.0
	return Transform2D(0.0, Vector2(unit, unit), 0.0, rect.get_center() - Vector2(12, 12) * unit)


## Draws the `kind` line icon on `canvas` in `color`, on the designs' 24-unit
## grid scaled onto `rect` (#246), so the UI needs no icon assets. Strokes are
## `width` points thick whatever the icon's size, as the designs have them. An
## unknown `kind` draws nothing.
##
## `kind` is one of "home", "back", "chevron", "close", "settings", "stats",
## "undo", "next", "replay", "rotate_left", "rotate_right", "music", "sound",
## "haptics", "grid", "sky", "tree", "tip", "share" or "trophy".
static func draw_icon(
	canvas: CanvasItem, kind: String, rect: Rect2, color: Color, width := 2.0
) -> void:
	var grid := icon_grid(rect)
	var unit: float = grid.get_scale().x
	# Each shape below is a run of x, y pairs on the grid: `path` strokes it,
	# `line` strokes one segment and `arc` a circle or part of one.
	var points := func(coords: Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for i in range(0, coords.size(), 2):
			out.append(grid * Vector2(coords[i], coords[i + 1]))
		return out
	var path := func(coords: Array, aa := true) -> void:
		canvas.draw_polyline(points.call(coords), color, width, aa)
	var line := func(from: Vector2, to: Vector2, aa := true) -> void:
		canvas.draw_line(grid * from, grid * to, color, width, aa)
	var arc := func(center: Vector2, radius: float, from: float, to: float, steps := 24) -> void:
		canvas.draw_arc(grid * center, radius * unit, from, to, steps, color, width, true)
	match kind:
		"home":
			# A roof over an open-bottomed house.
			path.call([4, 11, 12, 4, 20, 11])
			path.call([6, 9.5, 6, 20, 18, 20, 18, 9.5])
		"back":
			path.call([16, 4, 8, 12, 16, 20])
		"chevron":
			path.call([9, 5, 16, 12, 9, 19])
		"close":
			line.call(Vector2(6, 6), Vector2(18, 18))
			line.call(Vector2(18, 6), Vector2(6, 18))
		"settings":
			# Two sliders, each with its knob.
			line.call(Vector2(4, 8), Vector2(20, 8), false)
			line.call(Vector2(4, 16), Vector2(20, 16), false)
			canvas.draw_circle(grid * Vector2(15, 8), 3.0 * unit, color)
			canvas.draw_circle(grid * Vector2(9, 16), 3.0 * unit, color)
		"stats":
			path.call([5, 20, 5, 10])
			path.call([12, 20, 12, 4])
			path.call([19, 20, 19, 13])
		"undo":
			# A hook arrow: a line runs left into an arrowhead, its tail
			# curving back up and round from the right.
			arc.call(Vector2(13, 13), 6.0, -PI * 0.5, PI * 0.5)
			line.call(Vector2(13, 7), Vector2(5, 7))
			line.call(Vector2(13, 19), Vector2(8, 19))
			path.call([9, 3, 5, 7, 9, 11])
		"next":
			# Skip to the next track (#166): a play triangle up against a bar.
			canvas.draw_colored_polygon(points.call([6, 5.5, 15, 12, 6, 18.5]), color)
			canvas.draw_line(
				grid * Vector2(17.5, 5.5), grid * Vector2(17.5, 18.5), color, 2.4, true
			)
		"replay":
			# A circle left open at the top left, with an arrow into the gap.
			arc.call(Vector2(12, 12), 8.0, PI, -2.4)
			path.call([4, 4, 4, 9, 9, 9])
			path.call([10.5, 9.5, 14.5, 12, 10.5, 14.5, 10.5, 9.5])
		"rotate_left", "rotate_right":
			# An open circle with an L-shaped arrowhead at its top-left (or
			# top-right).
			var flip := 1.0 if kind == "rotate_left" else -1.0
			var start := PI if kind == "rotate_left" else 0.0
			arc.call(Vector2(12, 12), 8.0, start, start - deg_to_rad(312.5) * flip, 40)
			var corner := []
			for p: Vector2 in [Vector2(-8, -8), Vector2(-8, -3), Vector2(-3, -3)]:
				corner.append_array([12 + p.x * flip, 12 + p.y])
			path.call(corner)
		"music":
			# Two quavers under one beam.
			path.call([9, 18, 9, 6, 19, 4, 19, 16])
			arc.call(Vector2(6.5, 18), 2.5, 0.0, TAU)
			arc.call(Vector2(16.5, 16), 2.5, 0.0, TAU)
		"sound":
			# A speaker cone with two waves off its right-hand side.
			path.call([4, 10, 4, 14, 8, 14, 13, 18, 13, 6, 8, 10, 4, 10])
			arc.call(Vector2(13.85, 12), 4.0, -0.85, 0.85)
			arc.call(Vector2(13.9, 12), 7.5, -0.82, 0.82)
		"haptics":
			# A phone shaking, with a line of air either side. Its four
			# rounded corners are drawn clockwise from the top left.
			arc.call(Vector2(10, 5), 2.0, PI, PI * 1.5)
			arc.call(Vector2(14, 5), 2.0, PI * 1.5, TAU)
			arc.call(Vector2(14, 19), 2.0, 0.0, PI * 0.5)
			arc.call(Vector2(10, 19), 2.0, PI * 0.5, PI)
			path.call([10, 3, 14, 3])
			path.call([16, 5, 16, 19])
			path.call([14, 21, 10, 21])
			path.call([8, 19, 8, 5])
			path.call([4, 8, 4, 16])
			path.call([20, 8, 20, 16])
		"grid":
			# Two axes with ticks along them, the middle one longer.
			path.call([4, 4, 4, 20, 20, 20])
			for t: float in [8.0, 12.0, 16.0]:
				var tick := 5.0 if t == 12.0 else 3.0
				path.call([t, 20, t, 20 - tick])
				path.call([4, t, 4 + tick, t])
		"sky":
			# A sun half over the horizon, with three rays.
			arc.call(Vector2(12, 16), 5.0, PI, TAU)
			path.call([3, 16, 21, 16])
			path.call([6, 20, 18, 20])
			path.call([12, 4, 12, 7])
			path.call([4.8, 8.8, 6.9, 10.9])
			path.call([19.2, 8.8, 17.1, 10.9])
		"tree":
			# A Christmas tree: two tiers, a trunk and a star.
			path.call([12, 6, 7, 12, 9.5, 12, 5, 18, 19, 18, 14.5, 12, 17, 12, 12, 6])
			path.call([12, 18, 12, 21])
			path.call([12, 1.5, 12, 4])
			path.call([10.8, 2.75, 13.2, 2.75])
		"tip":
			# A light bulb in its holder.
			arc.call(Vector2(12, 10), 6.0, PI * 0.75, PI * 2.25)
			path.call([7.8, 14.2, 9.5, 16, 9.5, 17.5, 14.5, 17.5, 14.5, 16, 16.2, 14.2])
			path.call([10, 20.5, 14, 20.5])
		"share":
			# A tray with an arrow going up out of it.
			path.call([8, 10, 5, 10, 5, 20, 19, 20, 19, 10, 16, 10])
			path.call([12, 15, 12, 3])
			path.call([8, 7, 12, 3, 16, 7])
		"trophy":
			# A cup with a rim, straight sides and a round bottom, two
			# handles, a stem and a base.
			var cup := [8, 9, 8, 4, 16, 4, 16, 9]
			for i in range(1, 8):
				var a := PI * i / 8.0
				cup.append_array([12 + 4 * cos(a), 9 + 4 * sin(a)])
			cup.append_array([8, 9])
			path.call(cup)
			arc.call(Vector2(8, 8), 2.5, PI * 0.5, PI * 1.5, 8)
			arc.call(Vector2(16, 8), 2.5, -PI * 0.5, PI * 0.5, 8)
			line.call(Vector2(12, 13), Vector2(12, 17))
			line.call(Vector2(8, 20), Vector2(16, 20))


## A text button: a white card with ink text, or teal with white text when
## `primary`.
static func text_button(text: String, font_size: int, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_font_override("font", body_font(600))
	var fg := WHITE if primary else SKY_INK
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(state, fg)
	if primary:
		style_raised_button(b, SKY_ACCENT, ACCENT_LEDGE, 22)
	else:
		style_card_button(b, 22)
	return b


## The teal primary face with its dark ledge `drop` points deep, for the
## swiper's chosen axis. Buttons take the same face from raised_button().
static func accent_key(radius: int, face: Color = SKY_ACCENT, drop: int = 4) -> StyleBoxFlat:
	return card(face, radius, Vector2.ZERO, drop, ACCENT_LEDGE)


## One choice of a segmented toggle: `on_style` and `on_color` text while
## picked, no fill and `off_color` text otherwise. The caller gives the
## buttons of a toggle one ButtonGroup.
static func segment_button(
	text: String, font_size: int, on_style: StyleBox, on_color: Color, off_color: Color
) -> Button:
	var b := text_button(text, font_size)
	b.toggle_mode = true
	var off := box(CLEAR, 0)
	for state in ["normal", "hover", "disabled"]:
		b.add_theme_stylebox_override(state, off)
	for state in ["pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(state, on_style)
	for state in ["font_color", "font_hover_color"]:
		b.add_theme_color_override(state, off_color)
	for state in ["font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, on_color)
	return b


## The pale pill around a segmented toggle's `row` of segment_button()s.
static func segment_track(row: HBoxContainer, radius: int) -> PanelContainer:
	row.add_theme_constant_override("separation", 0)
	var track := PanelContainer.new()
	track.add_theme_stylebox_override("panel", box(SEGMENT_TRACK, radius, Vector2(2, 2)))
	track.add_child(row)
	return track


## Styles a `slider` as the designs draw one: a rounded `rail` `track_height`
## points thick, filled in `fill` up to a round white knob `knob_diameter`
## points across. The knob stays put while the slider is disabled, as the
## Settings volume sliders are while their switch is off.
static func style_slider(
	slider: Slider, fill: Color, rail: Color, knob_diameter: int, track_height: int = 10
) -> void:
	var half := track_height / 2
	var filled := box(fill, half, Vector2(0, half))
	slider.add_theme_stylebox_override("slider", box(rail, half, Vector2(0, half)))
	slider.add_theme_stylebox_override("grabber_area", filled)
	slider.add_theme_stylebox_override("grabber_area_highlight", filled)
	var knob := _knob_texture(knob_diameter)
	for icon in ["grabber", "grabber_highlight", "grabber_disabled"]:
		slider.add_theme_icon_override(icon, knob)


## A round white knob `diameter` points across with a soft grey rim, like the
## Settings switch's, as a radial gradient so it needs no image assets.
static func _knob_texture(diameter: int) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.78, 0.86, 0.96, 1.0])
	gradient.colors = PackedColorArray(
		[WHITE, WHITE, Color(0.79, 0.84, 0.86), Color(0.79, 0.84, 0.86, 0.5), Color(1, 1, 1, 0)]
	)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = diameter
	texture.height = diameter
	return texture


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Thousands separators: 5272 -> "5,272".
static func format_number(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if n < 0 else "") + digits + out
