extends RefCounted
## Remembers which pieces fit the tower, for one grid revision (#368).
##
## `Dealer.deal()` rerolls up to six trays and `Game.check_game_over()` then
## asks about the whole tray again, so the same piece is tested again and
## again against a tower that cannot change between those questions. There
## are only 81 distinct pieces and a rerolled tray draws from the same bag,
## so one answer per piece is enough.
##
## Every answer is dropped as soon as `Grid.revision` moves, so an answer is
## never given for a tower it was not worked out on. One memo is shared by
## the dealer and the game-over check, which is what lets the check after a
## refill reuse the deal's own answers.

const Rules := preload("res://core/rules.gd")

## The revision the answers in `_fits` were worked out on. Starts before any
## real revision, so the first question always drops through.
var _revision := -1
## Piece id to whether that piece fits anywhere on that revision's tower.
var _fits := {}


## Whether `piece` fits anywhere on `grid`, from the memo when it is known
## and from `Rules` otherwise.
func has_any_legal(grid, piece) -> bool:
	_sync(grid)
	if _fits.has(piece.id):
		return _fits[piece.id]
	var fits := Rules.has_any_legal(grid, piece)
	_fits[piece.id] = fits
	return fits


## Takes an answer worked out elsewhere, so the search does not run twice.
## `DragController.prepare()` already finds every spot for each tray piece on
## idle frames (#355); handing the result here means the game-over check does
## not ask the same question again.
func note(grid, piece, fits: bool) -> void:
	_sync(grid)
	_fits[piece.id] = fits


## How many answers are held right now. For the tests and the perf monitors.
func size() -> int:
	return _fits.size()


## Drops every answer once the tower has moved on. `Grid.set_filled()` only
## moves the revision on a real change, so an unchanged tower keeps its
## answers.
func _sync(grid) -> void:
	if grid.revision != _revision:
		_revision = grid.revision
		_fits.clear()
