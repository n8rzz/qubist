extends Node3D
## What the tower's two effects have in common (#235): the line-clear burst
## (game/clear_burst.gd) and the loss crumble (game/tower_crumble.gd). Each
## one owns its own meshes, state and timeline; this holds the parts they
## play the same way — the tween that drives a timeline, the camera-facing
## dust puffs and the camera shake — and the timings a cracking cube shares.
##
## TowerView holds one of each as a child and passes play, finish and clear
## through to them.

## Emitted whenever what's drawn has changed and the view should draw again.
signal changed
## Emitted when the effect's timeline runs out, or is skipped to its end.
## Not emitted when it is cancelled or cleared.
signal finished

const ViewMath := preload("res://game/view_math.gd")
const BlockArt := preload("res://game/block_art.gd")
const CameraRig := preload("res://game/camera_rig.gd")
const Palette := preload("res://game/palette.gd")

## How long a cube takes to crack apart once its turn comes.
const CRACK_SECONDS := 0.08
## A cube swells by this much just before it breaks.
const CRACK_SWELL := 0.09
## Puffs of dust each broken cube leaves behind.
const DUST_PER_CUBE := 2
const DUST_COLOR := Palette.DUST_COLOR

var grid_size := Vector3i(6, 6, 12)
## The view's camera rig: dust puffs turn to face it and shakes move it.
var rig: CameraRig


## Adds a MultiMeshInstance3D child drawing `mm` with `material`, one of the
## layers this effect draws. Built in setup(), so an effect that hasn't been
## set up owns nothing.
func _add_layer(mm: MultiMesh, material: Material, shadows := true) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	if not shadows:
		BlockArt.no_shadows(node)
	add_child(node)
	return node


## Empties every layer, so the effect draws nothing.
func _clear_layers() -> void:
	for node in get_children():
		(node as MultiMeshInstance3D).multimesh.instance_count = 0


## Calls `setter` with the time from 0 to `total` seconds, then `on_done(true)`.
func _play_timeline(setter: Callable, total: float, on_done: Callable) -> Tween:
	setter.call(0.0)
	var tween := create_tween()
	tween.tween_method(setter, 0.0, total, total)
	tween.finished.connect(on_done.bind(true))
	return tween


## Dust puffs that grow, rise and fade over `life_seconds` once their cube
## breaks. `starts` holds when each cube in `cells` starts to crack.
func _draw_puffs(
	mm: MultiMesh,
	puffs: Array,
	cells: Array,
	starts: Array[float],
	t: float,
	life_seconds: float,
	alpha: float
) -> void:
	var live: Array = []
	for puff in puffs:
		var since: float = t - starts[puff.cube] - CRACK_SECONDS
		if since >= 0.0 and since < life_seconds:
			live.append([puff, since])
	# Puffs face the camera.
	var facing := rig.camera.global_transform.basis.orthonormalized()
	mm.instance_count = live.size()
	for n in range(live.size()):
		var puff: Dictionary = live[n][0]
		var life: float = live[n][1] / life_seconds
		var size: float = puff.size * (0.5 + ease(life, 0.4) * 0.9)
		var origin: Vector3 = (
			ViewMath.to_world(cells[puff.cube], grid_size)
			+ puff.offset
			+ Vector3.UP * puff.rise * life
		)
		mm.set_instance_transform(n, Transform3D(facing.scaled(Vector3.ONE * size), origin))
		mm.set_instance_color(n, Color(DUST_COLOR, alpha * (1.0 - life) * minf(life * 8.0, 1.0)))


func _camera_shake(amount: float, t: float) -> void:
	rig.camera.h_offset = amount * sin(t * 71.0)
	rig.camera.v_offset = amount * cos(t * 53.0)


func _reset_camera() -> void:
	if rig != null:
		rig.camera.h_offset = 0.0
		rig.camera.v_offset = 0.0
