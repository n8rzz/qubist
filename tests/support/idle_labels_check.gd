extends RefCounted
## Part of the game screen smoke test (tests/smoke_main.gd): idle frames write
## no axis label or light (#319); a zoom, a shake or a turn still moves the
## labels, and a turn fades them.

const GameHud := preload("res://game/game_hud.gd")
const PerfCounters := preload("res://game/perf_counters.gd")
const SkyView := preload("res://game/sky_view.gd")


## Checks `main`, a game screen in the tree, adding to `failures`.
static func run(main, failures: Array[String]) -> void:
	main.show_home()
	main.home.new_game_button.pressed.emit()
	if main.tutorial.is_active():
		main.tutorial.skip()
	main.finish_animations()
	var was_enabled := PerfCounters.enabled
	PerfCounters.enabled = true
	var labels: Array[Label] = main.axis_labels
	var rig = main.tower.rig
	var settle := func() -> void:
		for i in 3:
			main.hud.update_axis_labels(1.0)
			main.update_sky(0.0)
	# Each label beside its point and fully shown.
	var placed := func() -> bool:
		var points: Array[Vector2] = main.tower.axis_label_points(GameHud.AXIS_LABEL_GAP)
		for i in labels.size():
			if labels[i].position.distance_to(points[i] - labels[i].size * 0.5) > 0.01:
				return false
			if labels[i].modulate.a != 1.0:
				return false
		return true

	settle.call()
	PerfCounters.take_counts()
	settle.call()
	var idle := int(PerfCounters.take_counts().get(PerfCounters.LABEL_UPDATES, 0))
	if idle != 0:
		failures.append("idle frames still made %d label updates" % idle)
	if not main.viewport_box.modulate.is_equal_approx(SkyView.tint()):
		failures.append("the tower does not wear the sky's light")

	rig.zoom_by(1.3)
	settle.call()
	if not placed.call():
		failures.append("the axis labels did not follow a zoom")
	rig.camera.h_offset = 0.2
	settle.call()
	if not placed.call():
		failures.append("the axis labels did not follow a camera shake")
	rig.camera.h_offset = 0.0
	rig.zoom_by(1.0 / 1.3)

	main.turn(1, false)
	main.hud.update_axis_labels(0.05)
	if labels[0].modulate.a >= 1.0:
		failures.append("the axis labels did not fade during a turn")
	rig.finish_turn()
	settle.call()
	if not placed.call():
		failures.append("the axis labels did not come back after a turn")
	main.turn(-1, true)
	PerfCounters.take_counts()
	PerfCounters.enabled = was_enabled
