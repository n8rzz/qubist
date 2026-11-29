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


## A borderless card: `color` with rounded corners and a soft ledge `drop`
## points deep below it.
static func card(color: Color, radius: int, padding := Vector2.ZERO, drop: int = 3) -> StyleBoxFlat:
	var b := box(color, radius, padding)
	b.shadow_color = CARD_SHADOW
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
		b.add_theme_stylebox_override("normal", accent_key(22))
		b.add_theme_stylebox_override("hover", accent_key(22, SKY_ACCENT.lightened(0.06)))
		b.add_theme_stylebox_override("pressed", accent_key(22, SKY_ACCENT.darkened(0.08), 1))
	else:
		style_card_button(b, 22)
	return b


## The teal primary face with its dark ledge `drop` points deep, shared by
## primary buttons and the swiper's chosen axis.
static func accent_key(radius: int, face: Color = SKY_ACCENT, drop: int = 4) -> StyleBoxFlat:
	var style := box(face, radius)
	style.shadow_color = ACCENT_LEDGE
	style.shadow_size = 1
	style.shadow_offset = Vector2(0, drop)
	return style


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
