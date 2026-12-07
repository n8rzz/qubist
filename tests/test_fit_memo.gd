extends "res://tests/q_test.gd"

const Config := preload("res://core/config.gd")
const Grid := preload("res://core/grid.gd")
const Rules := preload("res://core/rules.gd")
const Dealer := preload("res://core/dealer.gd")
const FitMemo := preload("res://core/fit_memo.gd")


## A grid that counts the cell reads a search makes, so a test can tell a
## real search from a memo hit without timing anything.
class CountingGrid:
	extends Grid
	var reads := 0

	func is_filled(c: Vector3i) -> bool:
		reads += 1
		return super.is_filled(c)


func _ids(pieces: Array) -> Array:
	return pieces.map(func(p): return p.id)


func _piece(cfg, key):
	return find_piece(cfg, key)


func test_the_first_question_searches_and_the_second_does_not() -> void:
	var cfg := Config.new()
	var grid := CountingGrid.new(6, 6, 12)
	var memo = FitMemo.new()
	var piece = _piece(cfg, BAR2_X)

	var first: bool = memo.has_any_legal(grid, piece)
	check(grid.reads > 0, "the first question ran a search")

	grid.reads = 0
	var second: bool = memo.has_any_legal(grid, piece)
	check_eq(grid.reads, 0, "the second question searched again")
	check_eq(second, first, "the memo gave a different answer")


## The whole memo goes when the tower moves on, so an answer is never given
## for a tower it wasn't worked out on.
func test_a_changed_tower_drops_every_answer() -> void:
	var cfg := Config.new()
	var grid := CountingGrid.new(6, 6, 12)
	var memo = FitMemo.new()
	var piece = _piece(cfg, BAR2_X)

	memo.has_any_legal(grid, piece)
	check_eq(memo.size(), 1, "one answer is held")

	grid.set_filled(Vector3i(0, 0, 0), true)
	check_eq(memo.size(), 1, "the memo is only emptied when it is next asked")
	grid.reads = 0
	memo.has_any_legal(grid, piece)
	check(grid.reads > 0, "the changed tower was not searched again")
	check_eq(memo.size(), 1, "the dropped answers were not replaced by one")


## Grid.set_filled() leaves the revision alone when nothing really changes,
## so the answers still hold.
func test_an_unchanged_tower_keeps_its_answers() -> void:
	var cfg := Config.new()
	var grid := CountingGrid.new(6, 6, 12)
	var memo = FitMemo.new()
	var piece = _piece(cfg, BAR2_X)

	grid.set_filled(Vector3i(0, 0, 0), true)
	memo.has_any_legal(grid, piece)
	grid.set_filled(Vector3i(0, 0, 0), true)

	grid.reads = 0
	memo.has_any_legal(grid, piece)
	check_eq(grid.reads, 0, "an unchanged tower was searched again")


## note() is how DragController.prepare()'s idle-frame search is handed over
## (#355), so the game-over check doesn't repeat it.
func test_a_noted_answer_is_used_without_searching() -> void:
	var cfg := Config.new()
	var grid := CountingGrid.new(6, 6, 12)
	var memo = FitMemo.new()
	var piece = _piece(cfg, BAR2_X)

	memo.note(grid, piece, true)
	grid.reads = 0
	check_eq(memo.has_any_legal(grid, piece), true, "the noted answer was not used")
	check_eq(grid.reads, 0, "a noted answer still ran a search")


func test_a_noted_answer_goes_with_the_revision() -> void:
	var cfg := Config.new()
	var grid := CountingGrid.new(6, 6, 12)
	var memo = FitMemo.new()
	var piece = _piece(cfg, BAR2_X)

	memo.note(grid, piece, true)
	grid.set_filled(Vector3i(0, 0, 0), true)
	grid.reads = 0
	memo.has_any_legal(grid, piece)
	check(grid.reads > 0, "a stale noted answer was reused")


## The memo must not change any answer, only save the work: check all 81
## pieces against Rules on an empty, a part-filled and a full tower.
func test_every_answer_matches_rules() -> void:
	var cfg := Config.new()
	for case in ["empty", "checkerboard", "full"]:
		var grid := Grid.new(6, 6, 12)
		if case == "checkerboard":
			checkerboard(grid)
		elif case == "full":
			for h in range(grid.height):
				for y in range(grid.depth):
					for x in range(grid.width):
						grid.set_filled(Vector3i(x, y, h), true)
		var memo = FitMemo.new()
		var wrong := 0
		for piece in cfg.pieces:
			# Twice, so the memo's own answer is checked too.
			if memo.has_any_legal(grid, piece) != Rules.has_any_legal(grid, piece):
				wrong += 1
			elif memo.has_any_legal(grid, piece) != Rules.has_any_legal(grid, piece):
				wrong += 1
		check_eq(wrong, 0, "%s: pieces the memo got wrong" % case)
		check_eq(memo.size(), cfg.pieces.size(), "%s: one answer per piece" % case)


## The dealer's rerolls are the point of #368: six attempts of three pieces
## drawn from 81 means the same piece comes up again and again.
func test_the_dealer_tests_no_piece_twice() -> void:
	var cfg := Config.new()
	var grid := CountingGrid.new(2, 2, 2)
	for h in range(2):
		for y in range(2):
			for x in range(2):
				grid.set_filled(Vector3i(x, y, h), true)
	var memo = FitMemo.new()
	# A full tower: every reroll fails, so this is the worst case.
	var dealer := Dealer.new(cfg.pieces, 3, 5, 11)
	dealer.deal(grid, memo)
	var distinct := memo.size()
	check(distinct > 0, "the deal asked nothing")
	check(distinct <= (5 + 1) * 3, "more answers than pieces drawn")

	# Asking about everything it drew again costs no further search.
	grid.reads = 0
	var again := Dealer.new(cfg.pieces, 3, 5, 11)
	for _i in range((5 + 1) * 3):
		memo.has_any_legal(grid, again.pick())
	check_eq(grid.reads, 0, "a piece the deal already tested was tested again")
	check_eq(memo.size(), distinct, "the second pass learnt something new")


## The memo saves work; it must not change which tray comes out.
func test_a_memo_does_not_change_the_tray() -> void:
	var cfg := Config.new()
	for fill_grid in [false, true]:
		var plain := Grid.new(2, 2, 2)
		var memoed := Grid.new(2, 2, 2)
		if fill_grid:
			for h in range(2):
				for y in range(2):
					for x in range(2):
						plain.set_filled(Vector3i(x, y, h), true)
						memoed.set_filled(Vector3i(x, y, h), true)
		var a := Dealer.new(cfg.pieces, 3, 5, 7)
		var b := Dealer.new(cfg.pieces, 3, 5, 7)
		var memo = FitMemo.new()
		for _round in range(5):
			check_eq(
				_ids(b.deal(memoed, memo)),
				_ids(a.deal(plain)),
				"full=%s: the memo changed the tray" % fill_grid
			)
		check_eq(b.rng.state, a.rng.state, "full=%s: the memo changed the draws" % fill_grid)
