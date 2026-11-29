extends "res://tests/q_test.gd"
## The helpers the line clear and the crumble share (#234). _draw_puffs and
## the timeline need the scene tree, so smoke_main.gd covers those.

const TowerView := preload("res://game/tower_view.gd")
const CameraRig := preload("res://game/camera_rig.gd")
const FloatingIsland := preload("res://game/floating_island.gd")
const TowerRender := preload("res://game/tower_render.gd")

const SEED := 234
const ROLLS := 200


func _rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	return rng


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


func test_rand_size_rolls_x_then_y_then_z() -> void:
	var view := TowerView.new()
	var rng := _rng()
	var expected := _rng()
	var x := expected.randf_range(1.0, 2.0)
	var y := expected.randf_range(3.0, 4.0)
	var z := expected.randf_range(5.0, 6.0)
	check_eq(view._rand_size(rng, Vector3(1, 3, 5), Vector3(2, 4, 6)), Vector3(x, y, z))
	check_eq(rng.state, expected.state, "three rolls and no more")
	_free_view(view)


func test_rand_vec3_stays_within_its_extent() -> void:
	var view := TowerView.new()
	var rng := _rng()
	var extent := Vector3(0.25, 0.2, 0.5)
	for i in ROLLS:
		var v: Vector3 = view._rand_vec3(rng, extent)
		check(
			v.abs().x <= extent.x and v.abs().y <= extent.y and v.abs().z <= extent.z,
			"%s is outside %s" % [v, extent]
		)
	_free_view(view)


func test_rand_axis_has_length_one() -> void:
	var view := TowerView.new()
	var rng := _rng()
	for i in ROLLS:
		check(view._rand_axis(rng).is_normalized(), "roll %d" % i)
	_free_view(view)


func test_stone_scales_the_block_colour_and_stays_opaque() -> void:
	var view := TowerView.new()
	var rng := _rng()
	var expected := _rng()
	for i in ROLLS:
		var shade := expected.randf_range(0.8, 1.06)
		var color: Color = view._stone(rng, 0.8, 1.06)
		var block := TowerView.BLOCK_COLOR
		check(
			color.is_equal_approx(Color(block.r * shade, block.g * shade, block.b * shade, 1.0)),
			"roll %d" % i
		)
		check_eq(color.a, 1.0, "alpha")
	_free_view(view)


func test_camera_shake_offsets_the_camera_until_reset() -> void:
	var view := TowerView.new()
	view.rig = CameraRig.new()
	view._camera_shake(0.2, 0.1)
	check(is_equal_approx(view.rig.camera.h_offset, 0.2 * sin(7.1)), "h_offset")
	check(is_equal_approx(view.rig.camera.v_offset, 0.2 * cos(5.3)), "v_offset")
	view._reset_camera()
	check_eq(view.rig.camera.h_offset, 0.0)
	check_eq(view.rig.camera.v_offset, 0.0)
	view.rig.free()
	_free_view(view)


func test_reset_camera_without_a_camera_does_nothing() -> void:
	var view := TowerView.new()
	view._reset_camera()
	check(view.rig == null)
	_free_view(view)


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
	view._camera_shake(0.2, 0.1)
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
