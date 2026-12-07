extends RefCounted
## When the tower's SubViewport draws, and how much each draw costs (#313).
##
## The tower only changes when the player does something, an animation
## runs, the camera moves or the sky changes, so most idle frames would
## draw the same picture again. TowerView asks request() whenever it changes
## what's on screen, and main.gd sets the SubViewport's update mode from
## should_render() once a frame.

# Render cost knobs, applied to the SubViewport by apply_quality(). Compare
# them on device before changing them.
## The 3D scene renders at this fraction of the SubViewport's size and is
## scaled up to fill it. 1.0 is full native resolution.
const RENDER_SCALE := 0.75
const MSAA := Viewport.MSAA_2X
## The directional shadow atlas's size in pixels, or -1 to keep the
## project's setting (the engine defaults to 2048 on mobile, 4096 on desktop).
const SHADOW_ATLAS_SIZE := -1
## A RenderingServer.ShadowQuality for the directional shadow's filter, or -1
## to keep the project's setting (the engine defaults to hard shadows on
## mobile and soft low on desktop).
const SHADOW_FILTER_QUALITY := -1
## While the game is idle and nothing has changed, the tower still draws
## this often, as a safety net for a change that forgot to call request().
## 0 turns it off.
const IDLE_REFRESH_SECONDS := 1.0

## Frames still owed: how many more draws requests have asked for. A frame
## that draws nothing spends one of them, so a request that has to survive
## such a frame asks for more than one (see request()).
var _requested := 1
var _since_draw := 0.0
## The camera as should_render() last saw it, to tell when it moved. Read
## in place, so the check costs nothing but the comparison (#376).
var _seen := CameraView.new()


## Applies the render cost knobs to the SubViewport the tower draws into.
## The shadow settings are global to the renderer.
static func apply_quality(sub: SubViewport) -> void:
	sub.msaa_3d = MSAA
	sub.scaling_3d_scale = RENDER_SCALE
	if SHADOW_ATLAS_SIZE > 0:
		RenderingServer.directional_shadow_atlas_set_size(
			SHADOW_ATLAS_SIZE,
			ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/16_bits")
		)
	if SHADOW_FILTER_QUALITY >= 0:
		RenderingServer.directional_soft_shadow_filter_set_quality(SHADOW_FILTER_QUALITY)


## Asks for a draw on each of the next `frames` frames. One is enough for a
## change to what's already on screen. A viewport that has just been shown
## or resized asks for two (#359): the frame it comes back on draws nothing,
## so a single request would be spent on it and the picture would wait for
## the IDLE_REFRESH_SECONDS net.
func request(frames := 1) -> void:
	_requested = maxi(_requested, frames)


func is_requested() -> bool:
	return _requested > 0


## Whether to draw this frame, `delta` seconds after the last call. Draws
## every frame while `active` (the frame pacer's active state) or `busy` (an
## animation or a turn is running); otherwise only after request(), when
## `rig`'s camera has moved since the last call, or every
## IDLE_REFRESH_SECONDS.
func should_render(active: bool, delta: float, rig: Node3D, busy := false) -> bool:
	_since_draw += delta
	var moved := _seen.take(rig)
	var want := (
		active
		or busy
		or _requested > 0
		or moved
		or (IDLE_REFRESH_SECONDS > 0.0 and _since_draw >= IDLE_REFRESH_SECONDS)
	)
	if want:
		_requested = maxi(_requested - 1, 0)
		_since_draw = 0.0
	return want


## What a camera rig's camera sees from: the rig's turn and height, the zoom
## and the shake offsets. A dirty check keeps one of these and reads the rig
## into it with take(), rather than building an array of the same fields to
## compare every frame (#376).
class CameraView:
	var rotation := Vector3.ZERO
	var position := Vector3.ZERO
	var camera_position := Vector3.ZERO
	## The orthographic camera's size, which is the zoom.
	var size := 0.0
	var h_offset := 0.0
	var v_offset := 0.0
	## Whether a rig has been read at all, so the first read counts as a move.
	var present := false

	## Reads what `rig` sees from, and returns whether any of it has changed
	## since the last read. A null rig reads as nothing.
	func take(rig: Node3D) -> bool:
		if rig == null:
			var had := present
			present = false
			return had
		var camera: Camera3D = rig.camera
		var moved := (
			not present
			or rotation != rig.rotation
			or position != rig.position
			or camera_position != camera.position
			or size != camera.size
			or h_offset != camera.h_offset
			or v_offset != camera.v_offset
		)
		rotation = rig.rotation
		position = rig.position
		camera_position = camera.position
		size = camera.size
		h_offset = camera.h_offset
		v_offset = camera.v_offset
		present = true
		return moved
