extends "res://tests/q_test.gd"
## The game screen's widgets (#371): build() lays them out, fills in every node
## reference the screen reads and wires its controls back to the screen. The
## screen is faked here; smoke_main.gd builds the real one.

const Config := preload("res://core/config.gd")
const GameHud := preload("res://game/game_hud.gd")
const Palette := preload("res://game/palette.gd")
const SkyBackdrop := preload("res://game/sky_backdrop.gd")
const Swiper := preload("res://game/swiper.gd")
const ViewMath := preload("res://game/view_math.gd")

## Every node reference build() fills in. The screen declares them and the
## rest of it reads them, so one left unset is a bug.
const REFERENCES := [
	"tower",
	"tower_viewport",
	"viewport_box",
	"weather",
	"drag_preview",
	"score_label",
	"best_label",
	"best_row",
	"home_button",
	"undo_button",
	"settings_button",
	"slice_chip",
	"show_all_button",
	"swiper_bar",
	"slice_slider",
]


## Stands in for the game screen (game/main.gd): what the HUD fills in, and
## the methods its widgets call, recorded in `calls`.
class FakeScreen:
	extends Control

	var config := Config.new()
	var swiper: Swiper = Swiper.new(config.grid_size)
	var hud
	var tower
	var tower_viewport
	var viewport_box
	var weather
	var drag_preview
	var score_label
	var best_label
	var best_row
	var home_button
	var undo_button
	var settings_button
	var slice_chip
	var show_all_button
	var swiper_bar
	var slice_slider
	var axis_labels: Array[Label] = []
	var axis_buttons: Array[Button] = []
	var rotate_buttons: Array[Button] = []
	var tray_slots: Array[PanelContainer] = []
	var tray_previews: Array = []
	var tray_cards: Array[StyleBoxFlat] = []
	var calls: Array[String] = []

	func show_home() -> void:
		calls.append("show_home")

	func show_settings() -> void:
		calls.append("show_settings")

	func undo() -> void:
		calls.append("undo")

	func _turn(quarter_turns: int) -> void:
		calls.append("_turn(%d)" % quarter_turns)

	func _set_slice_mode(mode: int) -> void:
		calls.append("_set_slice_mode(%d)" % mode)

	func _set_slice_depth(depth: int) -> void:
		calls.append("_set_slice_depth(%d)" % depth)

	func _on_swiper_used() -> void:
		calls.append("_on_swiper_used")

	func _on_slot_input(_event: InputEvent, index: int) -> void:
		calls.append("_on_slot_input(%d)" % index)

	func _refresh() -> void:
		calls.append("_refresh")

	func _apply_setting(key: String) -> void:
		calls.append("_apply_setting(%s)" % key)

	func _on_move_animation_finished() -> void:
		calls.append("_on_move_animation_finished")

	func _on_crumble_finished() -> void:
		calls.append("_on_crumble_finished")


## A faked screen with its widgets built, as main.gd's _ready() builds them.
## Freeing it frees everything the HUD made.
func _built() -> FakeScreen:
	var screen := FakeScreen.new()
	screen.hud = GameHud.new(screen)
	screen.hud.build()
	screen.calls.clear()
	return screen


func test_build_fills_in_every_node_reference() -> void:
	var screen := _built()
	for name in REFERENCES:
		check(screen.get(name) != null, "%s was left unset" % name)
	check_eq(screen.axis_labels.size(), Swiper.AXIS_NAMES.size(), "an axis label per axis")
	screen.free()


## The sky shows through the tower (#23) and the dragged piece floats over
## everything the HUD builds.
func test_the_backdrop_is_at_the_back_and_the_dragged_piece_at_the_front() -> void:
	var screen := _built()
	check(screen.get_child(0).get_script() == SkyBackdrop, "the sky is behind the rest")
	check_eq(screen.get_child(screen.get_child_count() - 1), screen.drag_preview)
	screen.free()


func test_the_tray_holds_a_slot_and_a_preview_for_each_dealt_piece() -> void:
	var screen := _built()
	check_eq(screen.tray_slots.size(), screen.config.tray_size)
	check_eq(screen.tray_previews.size(), screen.config.tray_size)
	for i in range(screen.tray_slots.size()):
		var slot: PanelContainer = screen.tray_slots[i]
		check_eq(slot.get_child(0), screen.tray_previews[i], "slot %d holds its preview" % i)
	check_eq(screen.tray_cards.size(), 2, "the empty and filled cards, built once")
	screen.free()


func test_a_touch_on_a_slot_goes_to_the_screen() -> void:
	var screen := _built()
	screen.tray_slots[1].gui_input.emit(InputEventScreenTouch.new())
	check_eq(screen.calls, ["_on_slot_input(1)"] as Array[String])
	screen.free()


func test_the_header_buttons_reach_the_screen() -> void:
	var screen := _built()
	screen.home_button.pressed.emit()
	screen.undo_button.pressed.emit()
	screen.settings_button.pressed.emit()
	check_eq(screen.calls, ["show_home", "undo", "show_settings"] as Array[String])
	screen.free()


func test_the_rotate_buttons_turn_the_view_both_ways() -> void:
	var screen := _built()
	check_eq(screen.rotate_buttons.size(), 2)
	for b in screen.rotate_buttons:
		b.pressed.emit()
	check_eq(screen.calls, ["_turn(-1)", "_turn(1)"] as Array[String])
	screen.free()


func test_show_all_puts_the_whole_tower_back() -> void:
	var screen := _built()
	screen.show_all_button.pressed.emit()
	check_eq(screen.calls, ["_set_slice_depth(0)"] as Array[String])
	screen.free()


func test_the_swiper_has_a_button_per_axis_and_a_slider_over_the_layers() -> void:
	var screen := _built()
	check_eq(screen.axis_buttons.size(), Swiper.AXIS_NAMES.size())
	screen.axis_buttons[ViewMath.MODE_Z].pressed.emit()
	check_eq(
		screen.calls, ["_set_slice_mode(%d)" % ViewMath.MODE_Z, "_on_swiper_used"] as Array[String]
	)
	check_eq(screen.slice_slider.min_value, 0.0)
	check_eq(screen.slice_slider.max_value, float(screen.config.grid_size.y - 1))
	check_eq(screen.slice_slider.step, 1.0)
	screen.free()


## The grid ticks setting is the tower's, so the HUD asks for it as it builds
## the tower (see main.gd's _apply_setting).
func test_the_tower_area_asks_the_screen_for_the_grid_ticks_setting() -> void:
	var screen := FakeScreen.new()
	GameHud.new(screen).build()
	check(screen.calls.has("_apply_setting(grid_ticks)"), "got %s" % [screen.calls])
	screen.free()


func test_a_filled_tray_card_is_raised_and_an_empty_one_is_an_outline() -> void:
	var filled := GameHud.tray_card(true)
	check_eq(filled.bg_color, Palette.TRAY_CARD)
	check(filled.shadow_size > 0, "the filled card is raised")
	var empty := GameHud.tray_card(false)
	check_eq(empty.bg_color, Color(1, 1, 1, 0.25))
	check_eq(empty.border_width_top, 2, "the empty card is an outline")
