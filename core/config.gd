extends RefCounted
## Game settings and piece definitions, loaded from config/*.json.
##
## Pass dictionaries to the constructor to override the files (used by tests);
## anything left out falls back to the defaults below.

const Piece := preload("res://core/piece.gd")

const DEFAULT_GAME_PATH := "res://config/game.json"
const DEFAULT_PIECES_PATH := "res://config/pieces.json"

var grid_size := Vector3i(6, 6, 12)
var tray_size := 3
var max_rerolls := 5
var points_per_cube_cleared := 10
var streak_bonus := 50
var pieces: Array = []

var _by_id: Dictionary = {}
var _signature := ""


func _init(game_data: Dictionary = {}, pieces_data: Dictionary = {}) -> void:
	if game_data.is_empty():
		game_data = load_json(DEFAULT_GAME_PATH)
	if pieces_data.is_empty():
		pieces_data = load_json(DEFAULT_PIECES_PATH)
	apply(game_data, pieces_data)


static func load_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not read config file %s" % path)
		return {}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Config file %s is not a JSON object" % path)
		return {}
	return parsed


func apply(game_data: Dictionary, pieces_data: Dictionary) -> void:
	_signature = ""

	var grid: Dictionary = game_data.get("grid", {})
	grid_size = Vector3i(
		int(grid.get("width", 6)), int(grid.get("depth", 6)), int(grid.get("height", 12))
	)
	tray_size = int(game_data.get("tray_size", 3))

	var dealer: Dictionary = game_data.get("dealer", {})
	max_rerolls = int(dealer.get("max_rerolls", 5))

	var scoring: Dictionary = game_data.get("scoring", {})
	points_per_cube_cleared = int(scoring.get("points_per_cube_cleared", 10))
	streak_bonus = int(scoring.get("streak_bonus", 50))

	pieces.clear()
	_by_id.clear()
	for entry in pieces_data.get("pieces", []):
		if (entry.get("cells", []) as Array).is_empty():
			push_error("Piece '%s' has no cells" % str(entry.get("id", "")))
			continue
		for expanded in _expand(entry):
			var piece := Piece.new(expanded)
			if _by_id.has(piece.id):
				push_error("Duplicate piece id '%s'" % piece.id)
				continue
			pieces.append(piece)
			_by_id[piece.id] = piece


## An entry with `"orientations": "all"` becomes one entry per distinct
## rotation, with ids `<id>_00`, `<id>_01`, … that split the entry's weight
## evenly. Any other entry is used as written.
static func _expand(entry: Dictionary) -> Array:
	if str(entry.get("orientations", "")) != "all":
		return [entry]
	var raw := Piece.parse_cells(entry.get("cells", []))
	var id := str(entry.get("id", ""))
	var turns: Array = Piece.orientations(raw)
	var weight := float(entry.get("weight", 1.0)) / turns.size()
	var out: Array = []
	for i in turns.size():
		var cells: Array = []
		for c in turns[i]:
			cells.append([c.x, c.y, c.z])
		(
			out
			. append(
				{
					"id": "%s_%02d" % [id, i],
					"shape": str(entry.get("shape", id)),
					"weight": weight,
					"cells": cells,
				}
			)
		)
	return out


## Short fingerprint of everything a saved game depends on: grid size, tray
## size and every piece's id and cells. A save made under a different
## signature is not resumed (#18). Scoring numbers are left out, since a
## save still plays correctly when only they change.
##
## Hashing all 81 expanded pieces costs about 0.9 ms, and a save asks for the
## signature on every placement (#367), so it is worked out once and kept.
## Nothing mutates a config after it is built; `apply()` clears the field, so
## a config filled from different data still gets a fresh one.
func signature() -> String:
	if _signature.is_empty():
		var parts: Array = [grid_size, tray_size]
		for piece in pieces:
			parts.append([piece.id, piece.cells])
		_signature = str(parts).sha256_text().substr(0, 16)
	return _signature


## Returns the piece with this id, or null.
func piece_by_id(id: String):
	return _by_id.get(id)


## Returns the first piece whose bounding box is `size` (x, y, h), or null.
## Finds a piece in a given orientation without relying on the `_00`, `_01`
## ids that `"orientations": "all"` makes up.
func piece_by_size(size: Vector3i):
	for piece in pieces:
		if piece.size == size:
			return piece
	return null
