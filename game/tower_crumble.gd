extends "res://game/tower_effect.gd"
## The tower coming down on a loss (#132): it shakes as cracks spread through
## every cube, then breaks apart from the top down and the pieces fall into a
## heap of rubble on the island, which stays until the next game.
##
## Owns the whole cubes it draws shaking, the rubble they break into and
## their dust. TowerView holds one of these, hides its placed blocks while it
## runs, and passes play(), finish() and clear_rubble() through (#235).

const FloatingIsland := preload("res://game/floating_island.gd")

const CrumblingShader := preload("res://game/shaders/block_crumbling.gdshader")

## The shake before the first cube breaks.
const SHAKE_SECONDS := 0.8
## How far the tower sways and cubes rattle at the height of the shake.
const SWAY := 0.06
const RATTLE := 0.025
## Delay between one layer breaking and the one below, plus a random stagger
## within each layer.
const LAYER_SECONDS := 0.07
const JITTER_SECONDS := 0.08
const RUBBLE_PER_CUBE := 4
const RUBBLE_GRAVITY := 16.0
## Rubble left per broken cube, in cubic units, for sizing the heap.
const RUBBLE_FILL := 0.12
const RUBBLE_MIN_PEAK := 0.35
const RUBBLE_MAX_PEAK := 2.4
## The heap keeps this far inside the island's grass edge.
const RUBBLE_EDGE_MARGIN := 0.4
## How far each piece drifts from under its cube toward a random spot in the
## heap (0 lands straight down, 1 anywhere).
const RUBBLE_SCATTER := 0.7
const DUST_SECONDS := 0.7
## The camera rumbles while the tower comes down.
const RUMBLE := 0.12
const RUMBLE_FADE_SECONDS := 0.5

## Whole cubes shaking and cracking before they break.
var _crumbling: MultiMeshInstance3D
var _rubble: MultiMeshInstance3D
var _dust: MultiMeshInstance3D
## True from play() until clear_rubble(): the view hides its placed blocks.
var _crumbled := false
var _cells: Array = []
## When each cube breaks, in seconds from the start of the crumble.
var _breaks: Array[float] = []
## Per-cube seed in 0..1 for its crack pattern and rattle.
var _seeds: Array[float] = []
## One entry per rubble piece: { "start", "rest", "up", "fall", ... }.
var _rubble_list: Array = []
var _dust_list: Array = []
var _total := 0.0
var _tween: Tween


## Builds the meshes for a grid this size.
func setup(size: Vector3i, p_rig: CameraRig) -> void:
	grid_size = size
	rig = p_rig
	_crumbling = _add_layer(
		BlockArt.multimesh(true),
		BlockArt.block_material(CrumblingShader, BlockArt.BLOCK_COLOR, BlockArt.EDGE_COLOR)
	)
	_rubble = _add_layer(BlockArt.multimesh(true, 1.0), BlockArt.chip_material())
	var dust := BlockArt.dust_material()
	# Before swept cubes, whose invisible faces would otherwise cut holes in
	# the puffs.
	dust.render_priority = -3
	_dust = _add_layer(BlockArt.multimesh(true, BlockArt.CUBE_SIZE, QuadMesh.new()), dust, false)


## Plays the loss animation over `cells`, every placed cube. Emits finished
## when the rubble has settled, and leaves it where it lies until
## clear_rubble().
func play(cells: Array) -> void:
	clear_rubble()
	_crumbled = true
	_cells = cells.duplicate()

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(_cells)
	var jitter: Array = []
	for c in _cells:
		jitter.append(rng.randf())
		_seeds.append(rng.randf())
	for start in ViewMath.crumble_starts(_cells, jitter, LAYER_SECONDS, JITTER_SECONDS):
		_breaks.append(SHAKE_SECONDS + start)

	var rim := FloatingIsland.rim_half(grid_size)
	var radius := minf(rim.x, rim.y) - RUBBLE_EDGE_MARGIN
	var peak := ViewMath.rubble_peak(
		_cells.size(), radius, RUBBLE_FILL, RUBBLE_MIN_PEAK, RUBBLE_MAX_PEAK
	)
	_total = 0.0
	for i in range(_cells.size()):
		var center := ViewMath.to_world(_cells[i], grid_size)
		var broken := _breaks[i] + CRACK_SECONDS
		for k in range(RUBBLE_PER_CUBE):
			var start := center + ViewMath.rand_vec3(rng, Vector3.ONE * 0.28)
			var spot := Vector2.from_angle(rng.randf() * TAU) * radius * sqrt(rng.randf())
			var land := Vector2(start.x, start.z).lerp(spot, RUBBLE_SCATTER)
			if land.length() > radius:
				land = land.normalized() * radius
			var size := ViewMath.rand_size(
				rng, Vector3(0.26, 0.18, 0.26), Vector3(0.46, 0.34, 0.46)
			)
			var lift := (
				ViewMath.rubble_height(land.length(), peak, radius) * rng.randf_range(0.7, 1.0)
			)
			var rest := Vector3(land.x, lift + size.y * 0.5, land.y)
			var up := rng.randf_range(0.5, 2.5)
			var fall := ViewMath.fall_seconds(start.y - rest.y, up, RUBBLE_GRAVITY)
			var color := BlockArt.stone(rng, 0.8, 1.06)
			(
				_rubble_list
				. append(
					{
						"cube": i,
						"start": start,
						"rest": rest,
						"up": up,
						"fall": fall,
						"axis": ViewMath.rand_axis(rng),
						"spin": rng.randf_range(3.0, 8.0),
						"size": size,
						"color": color,
					}
				)
			)
			_total = maxf(_total, broken + fall)
		for k in range(DUST_PER_CUBE):
			(
				_dust_list
				. append(
					{
						"cube": i,
						"offset": ViewMath.rand_vec3(rng, Vector3(0.3, 0.2, 0.3)),
						"rise": rng.randf_range(0.2, 0.6),
						"size": rng.randf_range(1.0, 1.5),
					}
				)
			)
		_total = maxf(_total, broken + DUST_SECONDS)

	_tween = _play_timeline(_set_time, _total, _end)


func is_playing() -> bool:
	return _tween != null and _tween.is_valid()


## True from play() until clear_rubble(), the rubble included.
func has_crumbled() -> bool:
	return _crumbled


## Whole cubes drawn shaking before they break.
func crumbling_count() -> int:
	return _crumbling.multimesh.instance_count


## Rubble pieces drawn.
func rubble_count() -> int:
	return _rubble.multimesh.instance_count


## Where each rubble piece comes to rest, in the tower's space.
func rubble_rests() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for piece in _rubble_list:
		out.append(piece.rest)
	return out


## Jumps the crumble to its settled rubble, emitting finished.
func finish() -> void:
	if is_playing():
		_tween.kill()
		_set_time(_total)
		_end(true)


## Sweeps the rubble away, so the view can draw placed cubes again, without
## emitting finished.
func clear_rubble() -> void:
	if _tween != null:
		_tween.kill()
	_end(false)
	_crumbled = false
	_cells.clear()
	_breaks.clear()
	_seeds.clear()
	_rubble_list.clear()
	_dust_list.clear()
	_clear_layers()


## Leaves the rubble where it lies.
func _end(notify: bool) -> void:
	_tween = null
	_reset_camera()
	changed.emit()
	if notify:
		finished.emit()


func _set_time(t: float) -> void:
	_draw_cubes(t)
	_draw_rubble(t)
	_draw_puffs(_dust.multimesh, _dust_list, _cells, _breaks, t, DUST_SECONDS, 0.5)
	_draw_rumble(t)


## Cubes still standing sway with the tower and rattle on their own, cracking
## more the closer they are to breaking, and swell just before they go.
func _draw_cubes(t: float) -> void:
	var shake := smoothstep(0.0, SHAKE_SECONDS, t)
	var sway := Vector3(sin(t * 37.0), 0.0, cos(t * 29.0)) * SWAY * shake
	var standing: Array[int] = []
	for i in range(_cells.size()):
		if t < _breaks[i] + CRACK_SECONDS:
			standing.append(i)
	var mm := _crumbling.multimesh
	mm.instance_count = standing.size()
	for n in range(standing.size()):
		var i := standing[n]
		var cube_seed := _seeds[i]
		var cell: Vector3i = _cells[i]
		# Higher cubes sway further, as if the tower rocks on its base.
		var lean := sway * (0.3 + 0.7 * float(cell.z + 1) / grid_size.z)
		var rattle := (
			Vector3(
				sin(t * 61.0 + cube_seed * 40.0),
				0.5 * sin(t * 73.0 + cube_seed * 17.0),
				cos(t * 67.0 + cube_seed * 29.0)
			)
			* RATTLE
			* shake
		)
		var crack := clampf(t / _breaks[i], 0.0, 1.0)
		var swell := clampf((t - _breaks[i]) / CRACK_SECONDS, 0.0, 1.0)
		var basis := (
			Basis(
				Vector3(cube_seed - 0.5, 0.0, 0.5 - cube_seed).normalized(),
				0.04 * shake * sin(t * 41.0 + cube_seed * 9.0)
			)
			. scaled(Vector3.ONE * (1.0 + CRACK_SWELL * swell))
		)
		mm.set_instance_transform(
			n, Transform3D(basis, ViewMath.to_world(cell, grid_size) + lean + rattle)
		)
		mm.set_instance_color(n, Color(ease(crack, 0.6), cube_seed, 0.0))


## Pieces fly out from each broken cube and fall onto the heap, where they
## stay.
func _draw_rubble(t: float) -> void:
	var live: Array = []
	for piece in _rubble_list:
		var since: float = t - _breaks[piece.cube] - CRACK_SECONDS
		if since >= 0.0:
			live.append([piece, since])
	var mm := _rubble.multimesh
	mm.instance_count = live.size()
	for n in range(live.size()):
		var piece: Dictionary = live[n][0]
		var since: float = minf(live[n][1], piece.fall)
		var start: Vector3 = piece.start
		var rest: Vector3 = piece.rest
		var along := since / maxf(piece.fall, 0.001)
		var origin := Vector3(
			lerpf(start.x, rest.x, along),
			start.y + piece.up * since - 0.5 * RUBBLE_GRAVITY * since * since,
			lerpf(start.z, rest.z, along)
		)
		if since >= piece.fall:
			origin = rest
		var basis := Basis(piece.axis, piece.spin * since).scaled(piece.size)
		mm.set_instance_transform(n, Transform3D(basis, origin))
		mm.set_instance_color(n, piece.color)


## The camera rumbles from the shake until the last cube breaks, then settles.
func _draw_rumble(t: float) -> void:
	if rig == null or _breaks.is_empty():
		return
	var last: float = float(_breaks.max()) + CRACK_SECONDS
	var amount := RUMBLE * smoothstep(SHAKE_SECONDS * 0.5, SHAKE_SECONDS, t)
	if t > last:
		var left := 1.0 - clampf((t - last) / RUMBLE_FADE_SECONDS, 0.0, 1.0)
		amount *= left * left
	_camera_shake(amount, t)
