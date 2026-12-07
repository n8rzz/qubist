extends "res://tests/q_test.gd"
## When the tower asks its SubViewport to draw (#313), and how it follows the
## camera. The two effects it plays live in their own scripts; their shared
## parts are covered by test_tower_effect.gd and the rest by smoke_main.gd.

const TowerView := preload("res://game/tower_view.gd")
const CameraRig := preload("res://game/camera_rig.gd")
const FloatingIsland := preload("res://game/floating_island.gd")
const Palette := preload("res://game/palette.gd")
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


## set_night() fades every line material it handed out from its own day
## colour to its own night one (#253), each pair kept in a NightLine (#376).
func test_night_lines_fade_between_their_own_two_colours() -> void:
	var view := TowerView.new()
	var guide := view._night_lines_material(Palette.GUIDE_COLOR, Palette.GUIDE_NIGHT_COLOR)
	var tick := view._night_lines_material(view.TICK_COLOR, view.TICK_NIGHT_COLOR)
	check(guide.albedo_color.is_equal_approx(Palette.GUIDE_COLOR), "by day, the day colour")
	view.set_night(1.0)
	check(guide.albedo_color.is_equal_approx(Palette.GUIDE_NIGHT_COLOR), "at night, the night one")
	check(tick.albedo_color.is_equal_approx(view.TICK_NIGHT_COLOR), "each keeps its own pair")
	view.set_night(0.5)
	check(
		guide.albedo_color.is_equal_approx(
			Palette.GUIDE_COLOR.lerp(Palette.GUIDE_NIGHT_COLOR, 0.5)
		),
		"halfway, halfway between"
	)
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


## The dirty checks that follow the camera — this one and the axis labels'
## (#319) — read the rig into one record rather than build an array of the
## same fields to compare every frame (#376).
func test_camera_view_reads_a_rig_in_place() -> void:
	var seen := TowerRender.CameraView.new()
	check(not seen.take(null), "no rig at all reads as no move")
	var rig := CameraRig.new()
	check(seen.take(rig), "the first read counts as a move")
	check(not seen.take(rig), "the same view does not")
	rig.rotation.y += 0.1
	check(seen.take(rig), "a turn")
	rig.position.y += 1.0
	check(seen.take(rig), "a height")
	rig.camera.position.z += 1.0
	check(seen.take(rig), "the camera pulling back")
	rig.camera.size += 1.0
	check(seen.take(rig), "a zoom")
	rig.camera.h_offset = 0.2
	check(seen.take(rig), "a shake sideways")
	rig.camera.v_offset = 0.3
	check(seen.take(rig), "a shake up")
	check(not seen.take(rig), "and then it holds still")
	check(seen.take(null), "the rig going away")
	check(not seen.take(null), "and staying away")
	rig.free()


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


## The warm-up pass (#355) draws one of each pass a drag turns on, for a
## couple of frames while the game screen is still covered, then takes the
## geometry away again.
func test_warm_up_draws_the_drag_passes_then_clears_them() -> void:
	var view := TowerView.new()
	view.setup(Vector3i(6, 6, 12))
	check(not view.is_warming(), "no pass before it is asked for")
	view.warm_passes()
	check(view.is_warming(), "the pass is running")
	check_eq(view.faded_count(), 1, "a faded cube to draw")
	check(view._ghost_fill.visible and view._ghost_lines.visible, "and a ghost")
	for i in TowerView.WARM_FRAMES:
		view._process(0.016)
		check(view.is_warming(), "frame %d still has it to draw" % i)
	view._process(0.016)
	check(not view.is_warming(), "then the pass is over")
	check_eq(view.faded_count(), 0, "the faded cube is gone")
	check(not view._ghost_fill.visible and not view._ghost_lines.visible, "the ghost too")
	view.free()


## A real fill of either pass ends the warm-up, so the warm-up geometry and
## the game's own never draw in the same frame.
func test_real_blocks_end_the_warm_up() -> void:
	var view := TowerView.new()
	view.setup(Vector3i(6, 6, 12))
	view.warm_passes()
	view.update_blocks([Vector3i(1, 1, 0)], {})
	check(not view.is_warming(), "update_blocks ends it")
	check_eq(view.solid_count(), 1, "and draws the real cubes")
	check_eq(view.faded_count(), 0, "with no warm-up cube left over")
	check(not view._ghost_fill.visible, "the warm-up ghost is gone")
	view.warm_passes()
	view.show_ghost([Vector3i(2, 2, 0)])
	check(not view.is_warming(), "show_ghost ends it too")
	check(view._ghost_fill.visible, "and shows the real ghost")
	view.free()


## The block multimeshes are sized for the whole grid once at setup, so a
## fill only moves the visible count (#355). Growing the buffer is what the
## faded cubes used to do on the drag's first frame.
func test_block_buffers_are_sized_once() -> void:
	var size := Vector3i(6, 6, 12)
	var cells := size.x * size.y * size.z
	var view := TowerView.new()
	view.setup(size)
	for node in [view._solid, view._behind, view._faded]:
		var mm: MultiMesh = node.multimesh
		check_eq(mm.instance_count, cells, "sized for every cell the grid holds")
		check_eq(mm.visible_instance_count, 0, "and draws none of them yet")
	view.update_blocks([Vector3i(0, 0, 0), Vector3i(1, 0, 0)], {Vector3i(1, 0, 0): true})
	check_eq(view.solid_count(), 1, "one cube drawn solid")
	check_eq(view.faded_count(), 1, "one drawn faded")
	check_eq(view._solid.multimesh.instance_count, cells, "the buffer stayed as it was")
	view.free()
