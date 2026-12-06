extends "res://tests/q_test.gd"
## When the tower asks its SubViewport to draw (#313), and how it follows the
## camera. The two effects it plays live in their own scripts; their shared
## parts are covered by test_tower_effect.gd and the rest by smoke_main.gd.

const TowerView := preload("res://game/tower_view.gd")
const CameraRig := preload("res://game/camera_rig.gd")
const FloatingIsland := preload("res://game/floating_island.gd")
const TowerRender := preload("res://game/tower_render.gd")


## The view builds its nodes up front and only parents them in setup(), which
## these tests skip, so they're freed one by one. Only script variables are
## read: getting a Node3D's global_* properties outside the tree logs an
## engine error.
func _free_view(view: Node) -> void:
	for property in view.get_property_list():
		if not property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			continue
		var value = view.get(property.name)
		if is_instance_valid(value) and value is Node and value.get_parent() == null:
			value.free()
	view.free()


func test_renders_on_request_and_while_active_only() -> void:
	var view := TowerView.new()
	check(view.should_render(false, 0.0), "the first frame draws")
	check(not view.should_render(false, 0.01), "idle with nothing changed skips")
	view.request_render()
	check(view.should_render(false, 0.01), "a request draws once")
	check(not view.should_render(false, 0.01), "and only once")
	check(view.should_render(true, 0.01), "active draws every frame")
	check(view.should_render(true, 0.01), "still active, still draws")
	_free_view(view)


## A viewport that has just been shown asks for two frames, because the one
## it comes back on draws nothing (#359).
func test_a_reshown_viewport_asks_for_two_frames() -> void:
	var view := TowerView.new()
	view.should_render(false, 0.0)
	view.request_render(2)
	check(view.should_render(false, 0.01), "the frame it comes back on draws")
	check(view.should_render(false, 0.01), "and so does the next, which lands the picture")
	check(not view.should_render(false, 0.01), "then it goes back to idle")
	view.request_render(2)
	view.request_render()
	check(view.should_render(false, 0.01), "a one-frame request draws")
	check(view.should_render(false, 0.01), "and doesn't cut the two-frame one short")
	check(not view.should_render(false, 0.01), "then it goes back to idle")
	_free_view(view)


func test_changes_ask_for_a_render() -> void:
	var view := TowerView.new()
	view.should_render(false, 0.0)
	view.set_grid_ticks(true)
	check(view.should_render(false, 0.01), "grid ticks")
	# set_snow() needs setup()'s materials; smoke_main.gd runs the real view.
	view.set_night(0.5)
	check(view.should_render(false, 0.01), "night")
	view.set_sweep_alpha(0.3)
	check(view.should_render(false, 0.01), "sweep")
	view.hide_ghost()
	check(view.should_render(false, 0.01), "hiding the ghost")
	view.hide_ghost()
	check(not view.should_render(false, 0.01), "hiding a hidden ghost changes nothing")
	_free_view(view)


func test_idle_refresh_is_a_slow_safety_net() -> void:
	var view := TowerView.new()
	view.should_render(false, 0.0)
	var skipped := 0
	var step := 1.0 / 30.0
	var elapsed := 0.0
	while elapsed + step < TowerRender.IDLE_REFRESH_SECONDS:
		elapsed += step
		if not view.should_render(false, step):
			skipped += 1
	check(skipped > 20, "idle frames skip, %d did" % skipped)
	if TowerRender.IDLE_REFRESH_SECONDS > 0.0:
		check(view.should_render(false, step), "draws again after IDLE_REFRESH_SECONDS")
	_free_view(view)


func test_camera_moves_ask_for_a_render() -> void:
	var view := TowerView.new()
	view.rig = CameraRig.new()
	view.should_render(false, 0.0)
	check(not view.should_render(false, 0.01), "a still camera skips")
	view.rig.zoom_by(1.2)
	check(view.should_render(false, 0.01), "zooming draws")
	check(not view.should_render(false, 0.01), "then holds still")
	# An effect shaking the camera, as TowerEffect._camera_shake does.
	view.rig.camera.h_offset = 0.2
	check(view.should_render(false, 0.01), "a shake draws")
	view.rig.free()
	_free_view(view)


func test_sun_turns_only_when_the_view_yaw_changes() -> void:
	var view := TowerView.new()
	view.rig = CameraRig.new()
	check(is_nan(view._sun_yaw), "no yaw before the first follow")
	view._follow_view()
	check_eq(view._sun_yaw, view.rig.rotation.y)
	view.should_render(false, 0.0)
	view._follow_view()
	check(not view.render_requested(), "the same yaw leaves the sun alone")
	view.rig.rotation.y += 0.5
	view._follow_view()
	check_eq(view._sun_yaw, view.rig.rotation.y, "a new yaw turns the sun")
	check(view.render_requested(), "and asks for a render")
	view.rig.free()
	_free_view(view)


func test_island_holds_still_while_idle() -> void:
	var view := TowerView.new()
	var island := FloatingIsland.new()
	island.setup(Vector3i(6, 6, 12))
	view._island = island
	view.should_render(false, 0.0)
	check(not island.ambient_motion, "idle pauses the sway and glint")
	var sway := island.tree_sway()
	var glint := island.ripple_alpha()
	island._process(0.7)
	check_eq(island.tree_sway(), sway, "the tree holds still")
	check_eq(island.ripple_alpha(), glint, "the ripples hold still")
	view.should_render(true, 0.0)
	check(island.ambient_motion, "active lets them move")
	island._process(0.7)
	check(island.tree_sway() != sway, "the tree sways")
	check(island.ripple_alpha() != glint, "the ripples glint")
	_free_view(view)


func test_island_repaint_asks_for_a_render() -> void:
	var view := TowerView.new()
	var island := FloatingIsland.new()
	island.setup(Vector3i(6, 6, 12))
	view._island = island
	island.changed.connect(view.request_render)
	view.should_render(false, 0.0)
	island.paint()
	check(view.should_render(false, 0.01), "a repaint draws")
	_free_view(view)


func test_apply_quality_sets_the_knobs() -> void:
	var sub := SubViewport.new()
	TowerRender.apply_quality(sub)
	check_eq(sub.msaa_3d, TowerRender.MSAA)
	check(is_equal_approx(sub.scaling_3d_scale, TowerRender.RENDER_SCALE), "render scale")
	check(TowerRender.RENDER_SCALE > 0.0 and TowerRender.RENDER_SCALE <= 1.0, "scale in (0, 1]")
	sub.free()
