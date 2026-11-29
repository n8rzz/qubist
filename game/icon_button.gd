extends Button
## A button that draws one of UI.draw_icon()'s line icons instead of text, so
## the UI needs no icon assets. Set `kind` to "home", "settings", "stats",
## "back", "close", "undo", "next", "rotate_left" or "rotate_right".
## A disabled button draws its icon faded.

const UI := preload("res://game/ui_style.gd")

var kind: String
var icon_color := preload("res://game/palette.gd").INK:
	set(value):
		icon_color = value
		queue_redraw()


func _init(p_kind: String, label: String = "") -> void:
	kind = p_kind
	tooltip_text = label
	focus_mode = Control.FOCUS_NONE


func _draw() -> void:
	var ink := icon_color
	if disabled:
		ink.a *= 0.35
	# The rotate icons are drawn a shade bigger and heavier than the rest, as
	# designed; the others fill the 24-unit grid at 24 points.
	var rotating := kind.begins_with("rotate")
	var side := 26.0 if rotating else 24.0
	var box := Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side))
	UI.draw_icon(self, kind, box, ink, 2.2 if rotating else 2.0)
