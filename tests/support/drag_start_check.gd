extends RefCounted
## Part of the game screen smoke test (tests/smoke_main.gd): what the game
## screen does so a drag's first frame costs almost nothing (#355). It warms
## the ghost and faded passes while Home still covers the game, and works out
## the next drag's snap spots on its quiet frames.


## Checks `main`, a game screen in the tree, adding to `failures`.
static func run(main, failures: Array[String]) -> void:
	_warm_up_renders_under_home(main, failures)
	_drags_start_prepared(main, failures)


## The warm-up pass (#355) has to draw while Home still covers the game: the
## container is hidden there, so UPDATE_WHEN_VISIBLE would draw nothing and
## the ghost and faded passes would first be built on the drag's first frame.
static func _warm_up_renders_under_home(main, failures: Array[String]) -> void:
	main.show_home()
	var sub: SubViewport = main.tower_viewport
	# Hiding the viewport box owes it two frames (#359); drain them first.
	for i in range(4):
		main._update_tower_rendering(0.01)
	if sub.render_target_update_mode == SubViewport.UPDATE_ONCE:
		failures.append("the tower was forced to draw with no warm-up running")
	main.tower.warm_passes()
	if not main.tower.is_warming() or main.tower.faded_count() != 1:
		failures.append("the warm-up pass did not start")
	for i in range(main.tower.WARM_FRAMES):
		main._update_tower_rendering(0.01)
		if sub.render_target_update_mode != SubViewport.UPDATE_ONCE:
			failures.append("warm-up frame %d did not draw under Home" % i)
		main.tower._process(0.01)
	main.tower._process(0.01)
	if main.tower.is_warming():
		failures.append("the warm-up pass did not end")
	if main.tower.faded_count() != 0:
		failures.append("the warm-up left a faded cube behind")


## The game screen works out the next drag's snap spots on its quiet frames,
## so a drag starts without running the search on its first frame (#355).
static func _drags_start_prepared(main, failures: Array[String]) -> void:
	main.show_home()
	main.home.new_game_button.pressed.emit()
	if main.tutorial.is_active():
		main.tutorial.skip()
	main.finish_animations()
	var drag = main.drag
	# One piece per quiet frame, so the whole tray takes a few of them.
	for i in range(main.game.tray.size() + 1):
		if not main._can_prepare_spots():
			failures.append("frame %d was not quiet enough to prepare a drag" % i)
		main._process(0.01)
	if drag.prepare():
		failures.append("the screen left a tray piece unprepared")
	var prepared: int = drag.prepared_starts
	if not main.autoplay_one_move():
		failures.append("could not place a piece")
		return
	if drag.prepared_starts != prepared + 1:
		failures.append("the drag searched for its spots instead of using the prepared ones")
	# The move changed the tower, so the spots have to be worked out again.
	main.finish_animations()
	if not drag.prepare():
		failures.append("the placed piece did not drop the prepared spots")
