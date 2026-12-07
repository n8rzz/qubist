extends "res://tests/q_test.gd"
## What the tower's two effects share (#235): the debris rolls and stone
## shades every chip and lump of rubble is built from, and the camera shake.
## _draw_puffs and the timeline need the scene tree, so smoke_main.gd covers
## those.

const ViewMath := preload("res://game/view_math.gd")
const BlockArt := preload("res://game/block_art.gd")
const TowerEffect := preload("res://game/tower_effect.gd")
const CameraRig := preload("res://game/camera_rig.gd")
const Palette := preload("res://game/palette.gd")

const SEED := 234
const ROLLS := 200


func _rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	return rng


## The order of the rolls is part of the contract: a seeded clear or crumble
## has to lay the same debris out every time.
func test_rand_size_rolls_x_then_y_then_z() -> void:
	var rng := _rng()
	var expected := _rng()
	var x := expected.randf_range(1.0, 2.0)
	var y := expected.randf_range(3.0, 4.0)
	var z := expected.randf_range(5.0, 6.0)
	check_eq(ViewMath.rand_size(rng, Vector3(1, 3, 5), Vector3(2, 4, 6)), Vector3(x, y, z))
	check_eq(rng.state, expected.state, "three rolls and no more")


func test_rand_vec3_stays_within_its_extent() -> void:
	var rng := _rng()
	var extent := Vector3(0.25, 0.2, 0.5)
	for i in ROLLS:
		var v := ViewMath.rand_vec3(rng, extent)
		check(
			v.abs().x <= extent.x and v.abs().y <= extent.y and v.abs().z <= extent.z,
			"%s is outside %s" % [v, extent]
		)


func test_rand_axis_has_length_one() -> void:
	var rng := _rng()
	for i in ROLLS:
		check(ViewMath.rand_axis(rng).is_normalized(), "roll %d" % i)


func test_stone_scales_the_block_colour_and_stays_opaque() -> void:
	var rng := _rng()
	var expected := _rng()
	for i in ROLLS:
		var shade := expected.randf_range(0.8, 1.06)
		var color := BlockArt.stone(rng, 0.8, 1.06)
		var block := Palette.BLOCK_COLOR
		check(
			color.is_equal_approx(Color(block.r * shade, block.g * shade, block.b * shade, 1.0)),
			"roll %d" % i
		)
		check_eq(color.a, 1.0, "alpha")


func test_camera_shake_offsets_the_camera_until_reset() -> void:
	var effect := TowerEffect.new()
	effect.rig = CameraRig.new()
	effect._camera_shake(0.2, 0.1)
	check(is_equal_approx(effect.rig.camera.h_offset, 0.2 * sin(7.1)), "h_offset")
	check(is_equal_approx(effect.rig.camera.v_offset, 0.2 * cos(5.3)), "v_offset")
	effect._reset_camera()
	check_eq(effect.rig.camera.h_offset, 0.0)
	check_eq(effect.rig.camera.v_offset, 0.0)
	effect.rig.free()
	effect.free()


func test_reset_camera_without_a_camera_does_nothing() -> void:
	var effect := TowerEffect.new()
	effect._reset_camera()
	check(effect.rig == null)
	effect.free()


## An effect that hasn't been set up draws nothing and owns no meshes, so a
## caller can build one and throw it away.
func test_an_effect_without_setup_has_no_layers() -> void:
	var effect := TowerEffect.new()
	check_eq(effect.get_child_count(), 0)
	effect._clear_layers()
	effect.free()
