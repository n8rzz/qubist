extends RefCounted
## Small drawing helpers shared by the sky, its weather and the island arts
## (#208): repeatable random numbers, ellipse outlines and soft glows, and
## shapes and parts built once and reused (#314).

const PerfCounters := preload("res://game/perf_counters.gd")


## A repeatable random number in [0, 1) for item `i`, draw `k`.
static func rand(i: int, k: int) -> float:
	var v := sin(i * 12.9898 + k * 78.233) * 43758.5453
	return v - floorf(v)


## The outline of an ellipse around `center` with these `radii`, as
## `segments` points, for draw_colored_polygon().
static func ellipse(center: Vector2, radii: Vector2, segments := 32) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(segments):
		var a := i * TAU / segments
		points.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return points


## Draws a soft round glow on `canvas`: `color` in the middle, fading out by
## 70% of `radius`.
static func glow(canvas: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	var rings := 10
	for i in rings:
		var r := radius * 0.7 * (1.0 - float(i) / rings)
		canvas.draw_circle(center, r, Color(color, color.a / rings * 1.6), true, -1.0, true)


## A filled outline, triangulated once (#314), so it can be drawn again and
## again at any position, turn and scale without being built or triangulated
## each time. fill() draws it exactly as draw_colored_polygon() would draw the
## moved outline: the triangles don't change when the outline is moved,
## turned or scaled.
class Shape:
	extends RefCounted
	var points: PackedVector2Array
	var indices: PackedInt32Array

	func _init(outline: PackedVector2Array) -> void:
		points = outline
		indices = Geometry2D.triangulate_polygon(outline)


## Draws `shape` on `canvas` in `color`, moved by `xform`.
static func fill(canvas: CanvasItem, shape: Shape, xform: Transform2D, color: Color) -> void:
	RenderingServer.canvas_item_add_triangle_array(
		canvas.get_canvas_item(), shape.indices, xform * shape.points, PackedColorArray([color])
	)


## One piece of the sky that is drawn once and then moved, turned, scaled and
## faded through its transform and modulate (#314), so it doesn't rebuild its
## shapes every frame. `paint` draws it, given the part; queue_redraw() it
## when what it draws changes.
class Part:
	extends Node2D
	## For tools/benchmark.gd: while `timing`, every part's draw time adds up
	## in `draw_usec`.
	static var timing := false
	static var draw_usec := 0

	var paint: Callable

	func _init(painter: Callable) -> void:
		paint = painter

	func _draw() -> void:
		var t := Time.get_ticks_usec() if timing else 0
		PerfCounters.bump(PerfCounters.SKY_SHAPE_REBUILDS)
		paint.call(self)
		if timing:
			draw_usec += Time.get_ticks_usec() - t
