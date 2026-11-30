extends "res://game/tower_effect.gd"
## The move animation: the placed piece drops into place, then the clear
## ripples out from it (#24). Each cleared cube flashes and swells, then
## cracks into stone chips with a puff of dust. Clearing more than one line at
## once makes a bigger burst and shakes the camera. Under Reduce Motion (#116)
## the placed cubes appear where they are and the cleared ones just fade.
##
## Owns the cubes it draws apart from the tower — the ones landing and the
## ones clearing — so the grid behind it can update straight away. TowerView
## holds one of these and passes play(), finish() and cancel() through (#235).

const UI := preload("res://game/ui_style.gd")

const FadingShader := preload("res://game/shaders/block_fading.gdshader")
const ClearingShader := preload("res://game/shaders/block_clearing.gdshader")

## A placed piece drops this far, in cubes, as it lands.
const DROP_HEIGHT := 0.6
const LAND_SECONDS := 0.1

## Delay between a cube and its neighbour one step further from the piece.
const RIPPLE_STEP_SECONDS := 0.025
const FLASH_COLOR := Palette.FLASH_COLOR
const FLASH_EDGE_COLOR := Palette.FLASH_EDGE_COLOR
## Under Reduce Motion (#116) cleared cubes light up, hold, then fade.
const STILL_FLASH_SECONDS := 0.15
const STILL_FADE_SECONDS := 0.35
## How long chips and dust last after a cube breaks.
const BURST_SECONDS := 0.5
const CHIPS_PER_CUBE := 5
const CHIP_GRAVITY := 11.0
## Clearing more than one line at once: extra chips and speed per extra line,
## and a camera shake.
const EXTRA_CHIPS_PER_LINE := 2
const BURST_PER_LINE := 0.35
const MAX_BURST := 2.0
const SHAKE_PER_LINE := 0.12
const MAX_SHAKE := 0.3
const SHAKE_SECONDS := 0.3

## Cubes of the piece being placed, drawn apart while they drop in.
var _landing: MultiMeshInstance3D
## Cubes being cleared, drawn apart so the grid can update straight away.
var _clearing: MultiMeshInstance3D
## Cleared cubes fading out under Reduce Motion.
var _fading: MultiMeshInstance3D
var _chips: MultiMeshInstance3D
var _dust: MultiMeshInstance3D
## Placed cells still landing; the view leaves them out of its solid set.
var _landing_set := {}
var _landing_cells: Array = []
var _clearing_cells: Array = []
## When each clearing cube starts to crack, in seconds from the move.
var _clearing_starts: Array[float] = []
## One entry per chip or dust puff: { "cube", "offset", "velocity", ... }.
var _chip_list: Array = []
var _dust_list: Array = []
## How much harder a multi-line clear throws its debris.
var _strength := 1.0
var _shake := 0.0
var _tween: Tween


## Builds the meshes for a grid this size. Landing cubes wear `stone`, the
## view's own placed-cube material, so they carry its snow (#168) too.
func setup(size: Vector3i, p_rig: CameraRig, stone: ShaderMaterial) -> void:
	grid_size = size
	rig = p_rig
	_landing = _add_layer(BlockArt.multimesh(), stone)
	_clearing = _add_layer(BlockArt.multimesh(true), _flash_material(ClearingShader))
	var fading := _flash_material(FadingShader)
	# Before swept cubes, like the dust, so their stencil is marked in time.
	fading.render_priority = -3
	_fading = _add_layer(BlockArt.multimesh(true), fading, false)
	_chips = _add_layer(BlockArt.multimesh(true, 1.0), BlockArt.chip_material())
	var dust := BlockArt.dust_material()
	# Before swept cubes, whose invisible faces would otherwise cut holes in
	# the puffs.
	dust.render_priority = -3
	_dust = _add_layer(BlockArt.multimesh(true, BlockArt.CUBE_SIZE, QuadMesh.new()), dust, false)


## A cube shader whose cleared cubes light up as they crack.
func _flash_material(shader: Shader) -> ShaderMaterial:
	var m := BlockArt.block_material(shader, BlockArt.BLOCK_COLOR, BlockArt.EDGE_COLOR)
	m.set_shader_parameter("flash_face_color", FLASH_COLOR)
	m.set_shader_parameter("flash_edge_color", FLASH_EDGE_COLOR)
	return m


## Plays the move: `placed` cubes (minus any in `skip`, such as sliced-away
## ones) drop into place, then `cleared` cubes break apart one after another,
## starting next to the placed piece. `line_count` lines cleared at once make
## a bigger burst and, above one, shake the camera.
func play(placed: Array, cleared: Array, skip: Dictionary, line_count := 1) -> void:
	cancel()
	if UI.reduce_motion():
		_play_still(cleared)
		return
	var cleared_set := {}
	for c in cleared:
		cleared_set[c] = true
	for c in placed:
		# Placed cubes that clear stay in the clearing set, so they land and
		# break in one place.
		if not cleared_set.has(c) and not skip.has(c):
			_landing_set[c] = true
			_landing_cells.append(c)
	_clearing_cells = cleared.duplicate()
	var total := LAND_SECONDS
	if not cleared.is_empty():
		var extra := maxi(line_count - 1, 0)
		_strength = minf(1.0 + BURST_PER_LINE * extra, MAX_BURST)
		_shake = minf(SHAKE_PER_LINE * extra, MAX_SHAKE)
		var steps := ViewMath.ripple_steps(cleared, placed)
		var last := 0.0
		for c in _clearing_cells:
			var start: float = LAND_SECONDS + steps[c] * RIPPLE_STEP_SECONDS
			_clearing_starts.append(start)
			last = maxf(last, start)
		_make_debris(CHIPS_PER_CUBE + EXTRA_CHIPS_PER_LINE * extra)
		total = last + CRACK_SECONDS + BURST_SECONDS
	_tween = _play_timeline(_set_time, total, _end)


## The move without motion. With nothing to clear it still takes
## LAND_SECONDS, so the game sees the same sequence either way.
func _play_still(cleared: Array) -> void:
	_clearing_cells = cleared.duplicate()
	var total := LAND_SECONDS if cleared.is_empty() else STILL_FLASH_SECONDS + STILL_FADE_SECONDS
	_tween = _play_timeline(_set_still_time, total, _end)


func _set_still_time(t: float) -> void:
	var alpha := 1.0 - clampf((t - STILL_FLASH_SECONDS) / STILL_FADE_SECONDS, 0.0, 1.0)
	var mm := _fading.multimesh
	mm.instance_count = _clearing_cells.size()
	for i in range(_clearing_cells.size()):
		mm.set_instance_transform(
			i, Transform3D(Basis(), ViewMath.to_world(_clearing_cells[i], grid_size))
		)
		mm.set_instance_color(i, Color(1.0, 1.0, 1.0, alpha))


func is_playing() -> bool:
	return _tween != null and _tween.is_valid()


## True while `cell` is still dropping in, so the view draws it here instead
## of among its placed cubes.
func is_landing(cell: Vector3i) -> bool:
	return _landing_set.has(cell)


## Cubes drawn breaking up in a line clear.
func clearing_count() -> int:
	return _clearing.multimesh.instance_count


## Jumps the animation to its end, emitting finished.
func finish() -> void:
	if is_playing():
		_tween.kill()
		_end(true)


## Stops the animation without emitting finished.
func cancel() -> void:
	if _tween != null:
		_tween.kill()
	_end(false)


func _end(notify: bool) -> void:
	_tween = null
	_landing_set.clear()
	_landing_cells.clear()
	_clearing_cells.clear()
	_clearing_starts.clear()
	_chip_list.clear()
	_dust_list.clear()
	_shake = 0.0
	_clear_layers()
	_reset_camera()
	changed.emit()
	if notify:
		finished.emit()


func _set_time(t: float) -> void:
	var land := clampf(t / LAND_SECONDS, 0.0, 1.0)
	var drop := Vector3(0, DROP_HEIGHT * (1.0 - ease(land, 0.4)), 0)
	var lmm := _landing.multimesh
	lmm.instance_count = _landing_cells.size()
	for i in range(_landing_cells.size()):
		lmm.set_instance_transform(
			i, Transform3D(Basis(), ViewMath.to_world(_landing_cells[i], grid_size) + drop)
		)

	# Clearing cubes sit still until the ripple reaches them, flash and swell,
	# then break into chips and dust.
	var whole: Array[int] = []
	for i in range(_clearing_cells.size()):
		if t < _clearing_starts[i] + CRACK_SECONDS:
			whole.append(i)
	var cmm := _clearing.multimesh
	cmm.instance_count = whole.size()
	for n in range(whole.size()):
		var i := whole[n]
		var crack := clampf((t - _clearing_starts[i]) / CRACK_SECONDS, 0.0, 1.0)
		var swell := Basis().scaled(Vector3.ONE * (1.0 + CRACK_SWELL * crack))
		cmm.set_instance_transform(
			n, Transform3D(swell, ViewMath.to_world(_clearing_cells[i], grid_size))
		)
		cmm.set_instance_color(n, Color(crack, crack, crack))
	_draw_chips(t)
	_draw_puffs(
		_dust.multimesh, _dust_list, _clearing_cells, _clearing_starts, t, BURST_SECONDS, 0.55
	)
	_draw_shake(t)


## Seconds since cube `i` broke, or -1 if it hasn't yet or its debris is gone.
func _burst_time(i: int, t: float) -> float:
	var since := t - _clearing_starts[i] - CRACK_SECONDS
	return since if since >= 0.0 and since < BURST_SECONDS else -1.0


## Rolls the chips and dust puffs for every clearing cube.
func _make_debris(chips_per_cube: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(_clearing_cells)
	for i in range(_clearing_cells.size()):
		for k in range(chips_per_cube):
			var offset := ViewMath.rand_vec3(rng, Vector3.ONE * 0.3)
			var out := Vector3(offset.x, 0.0, offset.z).normalized()
			if out == Vector3.ZERO:
				out = Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
			var speed := rng.randf_range(1.2, 2.6) * _strength
			var color := BlockArt.stone(rng, 0.82, 1.08)
			(
				_chip_list
				. append(
					{
						"cube": i,
						"offset": offset,
						"velocity":
						out * speed + Vector3.UP * rng.randf_range(1.5, 3.5) * _strength,
						"axis": ViewMath.rand_axis(rng),
						"spin": rng.randf_range(6.0, 14.0),
						"size":
						ViewMath.rand_size(
							rng, Vector3(0.16, 0.12, 0.16), Vector3(0.32, 0.26, 0.32)
						),
						"color": color,
					}
				)
			)
		for k in range(DUST_PER_CUBE):
			(
				_dust_list
				. append(
					{
						"cube": i,
						"offset": ViewMath.rand_vec3(rng, Vector3(0.25, 0.2, 0.25)),
						"rise": rng.randf_range(0.3, 0.7),
						"size": rng.randf_range(0.9, 1.3) * _strength,
					}
				)
			)


func _draw_chips(t: float) -> void:
	var live: Array = []
	for chip in _chip_list:
		var since: float = _burst_time(chip.cube, t)
		if since >= 0.0:
			live.append([chip, since])
	var mm := _chips.multimesh
	mm.instance_count = live.size()
	for n in range(live.size()):
		var chip: Dictionary = live[n][0]
		var since: float = live[n][1]
		var life := since / BURST_SECONDS
		# Chips keep their size for most of their flight, then shrink away.
		var fade := 1.0 - smoothstep(0.55, 1.0, life)
		var basis := Basis(chip.axis, chip.spin * since).scaled(chip.size * maxf(fade, 0.001))
		var origin: Vector3 = (
			ViewMath.to_world(_clearing_cells[chip.cube], grid_size)
			+ chip.offset
			+ chip.velocity * since
			+ Vector3.DOWN * 0.5 * CHIP_GRAVITY * since * since
		)
		mm.set_instance_transform(n, Transform3D(basis, origin))
		mm.set_instance_color(n, chip.color)


## Multi-line clears shake the camera from the first break, dying away.
func _draw_shake(t: float) -> void:
	if _shake <= 0.0 or _clearing_starts.is_empty():
		return
	var since: float = t - float(_clearing_starts.min()) - CRACK_SECONDS
	var left := 1.0 - clampf(since / SHAKE_SECONDS, 0.0, 1.0) if since >= 0.0 else 0.0
	_camera_shake(_shake * left * left, since)
