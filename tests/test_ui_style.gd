extends "res://tests/q_test.gd"

const UI := preload("res://game/ui_style.gd")
const Palette := preload("res://game/palette.gd")


func test_icon_button_is_not_stretched_by_a_taller_row() -> void:
	var b := UI.icon_button("home", "Home")
	check_eq(b.custom_minimum_size, Vector2(44, 44))
	check_eq(b.size_flags_vertical, Control.SIZE_SHRINK_CENTER)
	b.free()


## One builder behind every raised button (#243): Home's New game and
## Continue, Play again on the game-over card and primary text buttons.
func test_raised_button_sets_its_face_and_ledge() -> void:
	var b := UI.raised_button(UI.SKY_ACCENT, Palette.ACCENT_LEDGE, 22, 62)
	check_eq(b.custom_minimum_size.y, 62.0)
	check_eq(b.focus_mode, Control.FOCUS_NONE)
	var normal := b.get_theme_stylebox("normal") as StyleBoxFlat
	check_eq(normal.bg_color, UI.SKY_ACCENT)
	check_eq(normal.corner_radius_top_left, 22)
	check_eq(normal.shadow_color, Palette.ACCENT_LEDGE)
	check_eq(normal.shadow_offset, Vector2(0, 4), "a four-point ledge")
	var hover := b.get_theme_stylebox("hover") as StyleBoxFlat
	check_eq(hover.bg_color, UI.SKY_ACCENT.lightened(0.06), "hover lightens the face")
	check_eq(hover.shadow_offset, normal.shadow_offset, "and keeps the ledge")
	b.free()


func test_raised_button_shrinks_its_ledge_while_pressed() -> void:
	var b := UI.raised_button(UI.WHITE, Palette.CARD_SHADOW, 20, 54, 3)
	var normal := b.get_theme_stylebox("normal") as StyleBoxFlat
	check_eq(normal.shadow_offset, Vector2(0, 3), "Continue's shallower ledge")
	var pressed := b.get_theme_stylebox("pressed") as StyleBoxFlat
	check_eq(pressed.bg_color, UI.WHITE.darkened(0.08), "pressed darkens the face")
	check_eq(pressed.shadow_color, Palette.CARD_SHADOW)
	check_eq(pressed.shadow_offset, Vector2(0, 1), "and sinks onto a one-point ledge")
	b.free()


func test_card_takes_a_ledge_colour() -> void:
	check_eq(UI.card(UI.WHITE, 20).shadow_color, Palette.CARD_SHADOW, "the card shadow by default")
	var key := UI.card(UI.SKY_ACCENT, 20, Vector2.ZERO, 4, Palette.ACCENT_LEDGE)
	check_eq(key.shadow_color, Palette.ACCENT_LEDGE)
	check_eq(key.shadow_offset, Vector2(0, 4))


func test_style_slider_sizes_the_rail_and_the_knob() -> void:
	var s := HSlider.new()
	UI.style_slider(s, UI.SKY_ACCENT, Palette.SLIDER_RAIL, 26)
	var rail := s.get_theme_stylebox("slider") as StyleBoxFlat
	check_eq(rail.bg_color, Palette.SLIDER_RAIL)
	check_eq(rail.content_margin_top + rail.content_margin_bottom, 10.0, "10 points thick")
	var filled := s.get_theme_stylebox("grabber_area") as StyleBoxFlat
	check_eq(filled.bg_color, UI.SKY_ACCENT)
	check_eq(s.get_theme_stylebox("grabber_area_highlight"), filled, "one box for both")
	check_eq(s.get_theme_icon("grabber").get_size(), Vector2(26, 26))
	s.free()


func test_style_slider_takes_a_thinner_rail_and_keeps_the_knob_while_disabled() -> void:
	var s := HSlider.new()
	UI.style_slider(s, UI.SKY_ACCENT, Palette.SWITCH_OFF, 24, 6)
	var rail := s.get_theme_stylebox("slider") as StyleBoxFlat
	check_eq(rail.content_margin_top + rail.content_margin_bottom, 6.0, "6 points thick")
	check_eq(s.get_theme_icon("grabber").get_size(), Vector2(24, 24))
	check_eq(s.get_theme_icon("grabber_disabled"), s.get_theme_icon("grabber"))
	check_eq(s.get_theme_icon("grabber_highlight"), s.get_theme_icon("grabber"))
	s.free()


## The 24-unit grid every line icon is drawn on (#246).
func test_icon_grid_puts_the_grid_corner_to_corner_in_a_24_point_box() -> void:
	var grid := UI.icon_grid(Rect2(10, 10, 24, 24))
	check_eq(grid.get_scale(), Vector2.ONE, "24 points over 24 units")
	check_eq(grid * Vector2(0, 0), Vector2(10, 10), "the grid's corner is the box's")
	check_eq(grid * Vector2(12, 12), Vector2(22, 22), "and its middle the box's middle")
	check_eq(grid * Vector2(24, 24), Vector2(34, 34))


func test_icon_grid_scales_the_grid_onto_a_smaller_box() -> void:
	var grid := UI.icon_grid(Rect2(0, 0, 20, 20))
	check(is_equal_approx(grid.get_scale().x, 20.0 / 24.0), "20 points over 24 units")
	check((grid * Vector2(12, 12)).is_equal_approx(Vector2(10, 10)), "still centered")
	check((grid * Vector2(24, 12)).is_equal_approx(Vector2(20, 10)), "20 points wide")


## The icons keep their shape in a box that isn't square, so a caller can hand
## draw_icon() a whole control's rect.
func test_icon_grid_stays_square_in_a_taller_box() -> void:
	var grid := UI.icon_grid(Rect2(0, 0, 24, 48))
	check_eq(grid.get_scale(), Vector2.ONE, "the shorter side sets the scale")
	check_eq(grid * Vector2(12, 12), Vector2(12, 24), "centered either way")


func test_format_number_leaves_small_numbers_alone() -> void:
	check_eq(UI.format_number(0), "0")
	check_eq(UI.format_number(7), "7")
	check_eq(UI.format_number(999), "999")


func test_format_number_adds_thousands_separators() -> void:
	check_eq(UI.format_number(1000), "1,000")
	check_eq(UI.format_number(5272), "5,272")
	check_eq(UI.format_number(999999), "999,999")
	check_eq(UI.format_number(1000000), "1,000,000")
	check_eq(UI.format_number(1234567), "1,234,567")


func test_format_number_keeps_the_sign_in_front() -> void:
	check_eq(UI.format_number(-5), "-5")
	check_eq(UI.format_number(-999), "-999", "no separator after the sign")
	check_eq(UI.format_number(-1000), "-1,000")
	check_eq(UI.format_number(-1234567), "-1,234,567")
