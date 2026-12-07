extends Control
## What drifts in front of the island (#168): cherry petals in spring,
## butterflies and fireflies and floating seeds in summer, falling leaves in
## fall and snow in winter, as game/sky_view.gd's season and time of day call for.
## Dimmed and slowed at night.
##
## Add it over the island and tower but under the cards and menus; it never
## takes input. Particles fall through the top FALL_SHARE of the screen, over
## the header and the tower, and fade out before the tray. Each one's
## position is worked out from the clock, so there's nothing to simulate and
## under Reduce Motion they simply stand still.
##
## Positions are in the design's 390 × 844 frame, stretched to the control.
##
## Everything here moves, so it's redrawn each frame, but cheaply (#314):
## each particle's random numbers are worked out once, and the petal, leaf
## and wing shapes are built and triangulated once and then placed with a
## transform. Under Reduce Motion it's only redrawn when the view or size
## changes.

const Palette := preload("res://game/palette.gd")
const SkyView := preload("res://game/sky_view.gd")
const DrawUtil := preload("res://game/draw_util.gd")
const PerfCounters := preload("res://game/perf_counters.gd")

## Particles fall through this share of the height, and fade out over the
## last FADE_SHARE of it.
const FALL_SHARE := 600.0 / 844.0
const FADE_SHARE := 0.12
## Opacity of petals and leaves at night.
const NIGHT_DIM := 0.55

## Falling petals and leaves are the spring and fall canopy colours (#210),
## so the tree and what drops from it can't drift apart. Leaves add a gold.
const PETALS: Array = SkyView.TREES["spring"]["canopy"]
const LEAVES: Array = SkyView.TREES["fall"]["canopy"] + [Palette.EXTRA_LEAF_GOLD]
const FIREFLY := Palette.FIREFLY
const FIREFLY_GLOW := Palette.FIREFLY_GLOW
const SEED := Palette.SEED
## Butterflies as [home, colour, seconds per loop].
const BUTTERFLIES := [
	[Vector2(60, 380), Color("#F5A3C7"), 9.0], [Vector2(250, 300), Color("#FFC94D"), 12.0]
]
const BUTTERFLY_BODY := Palette.BUTTERFLY_BODY

## Kinds of falling things: count, size, sideways drift range, turn range in
## degrees, seconds to fall. Each kind draws its own way.
const FALLING := {
	"petal": [16, Vector2(9, 6), Vector2(-60, 80), Vector2(180, 540), Vector2(9, 15)],
	"leaf": [14, Vector2(10, 7), Vector2(-80, 80), Vector2(200, 720), Vector2(8, 13)],
	"snow": [34, Vector2(4, 8), Vector2(-30, 30), Vector2(0, 0), Vector2(7, 14)],
	"seed": [10, Vector2(4, 4), Vector2(60, 160), Vector2(0, 0), Vector2(14, 20)],
}
## Each falling kind's salt, which keeps its particles out of step with the
## other kinds': 17 times its place in FALLING, counting from 1.
const SALTS := {"petal": 17, "leaf": 34, "snow": 51, "seed": 68}
const FIREFLIES := 14
const SNOW_SIZES := [4.0, 5.0, 6.0, 8.0]

## Per falling kind, each particle's [seconds to fall, start, drift, turn in
## radians, x, pick], worked out once (#314) rather than every frame.
static var _particles := {}
## The petal and leaf shapes, built once.
static var _blobs := {}
## A butterfly's wing at full spread, built once.
static var _wing: DrawUtil.Shape
## Each firefly's [seconds per loop, start, home].
static var _fireflies: Array = []

## What the last redraw was for: [size, SkyView.version, blend, still].
## Under Reduce Motion nothing moves, so nothing is redrawn until it changes.
var _drawn := []
## Falling particles on screen at the last redraw.
var _falling := 0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_tables()


static func _build_tables() -> void:
	if not _particles.is_empty():
		return
	for kind in FALLING:
		var spec: Array = FALLING[kind]
		var salt: int = SALTS[kind]
		var table: Array = []
		for i in int(spec[0]):
			(
				table
				. append(
					[
						lerpf(spec[4].x, spec[4].y, DrawUtil.rand(i + salt, 1)),
						DrawUtil.rand(i + salt, 2),
						lerpf(spec[2].x, spec[2].y, DrawUtil.rand(i + salt, 3)),
						deg_to_rad(lerpf(spec[3].x, spec[3].y, DrawUtil.rand(i + salt, 4))),
						380.0 * DrawUtil.rand(i + salt, 5),
						DrawUtil.rand(i + salt, 6),
					]
				)
			)
		_particles[kind] = table
	_blobs["petal"] = DrawUtil.Shape.new(blob(FALLING["petal"][1] * 0.5, 0.0))
	_blobs["leaf"] = DrawUtil.Shape.new(blob(FALLING["leaf"][1] * 0.5, 1.0))
	_wing = DrawUtil.Shape.new(DrawUtil.ellipse(Vector2.ZERO, Vector2(4.5, 5), 16))
	for i in FIREFLIES:
		(
			_fireflies
			. append(
				[
					3.0 + 3.0 * DrawUtil.rand(i + 300, 1),
					DrawUtil.rand(i + 300, 2),
					Vector2(
						30.0 + 330.0 * DrawUtil.rand(i + 300, 3),
						250.0 + 310.0 * DrawUtil.rand(i + 300, 4)
					),
				]
			)
		)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var state := [size, SkyView.version, SkyView.blend(), SkyView.still]
	if SkyView.still and state == _drawn:
		# Standing still, but still on screen.
		PerfCounters.add_this_frame(PerfCounters.SKY_FALLING, _falling)
		return
	_drawn = state
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_VISIBILITY_CHANGED:
		_drawn = []


func _draw() -> void:
	PerfCounters.bump(PerfCounters.SKY_SHAPE_REBUILDS)
	_falling = 0
	var k := Vector2(size.x / 390.0, size.y / 844.0)
	var seconds := SkyView.seconds()
	for layer in SkyView.layers():
		var night: bool = layer.time == "night"
		for feature in SkyView.features(layer.season, layer.time):
			match feature:
				"firefly":
					_draw_fireflies(k, seconds, layer.weight)
				"butterfly":
					_draw_butterflies(k, seconds, layer.weight)
				_:
					if FALLING.has(feature):
						_draw_falling(feature, night, k, seconds, layer.weight)


## One falling particle at a moment.
class Drop:
	## Where it is, in the design's 390 × 844 frame.
	var position: Vector2
	## How far it has turned, in radians.
	var turn: float
	## How far down its fall it is, 0 at the top to 1 at the bottom.
	var progress: float

	func _init(for_position: Vector2, for_turn: float, for_progress: float) -> void:
		position = for_position
		turn = for_turn
		progress = for_progress


## Where falling particle `i` of `kind` is, `seconds` into the sky's clock.
static func falling_at(kind: String, i: int, seconds: float) -> Drop:
	_build_tables()
	var at: Array = _particles[kind][i]
	var p := fposmod(seconds / at[0] + at[1], 1.0)
	return Drop.new(Vector2(at[4] + at[2] * p, -40.0 + 680.0 * p), at[3] * p, p)


func _draw_falling(kind: String, night: bool, k: Vector2, seconds: float, alpha: float) -> void:
	var table: Array = _particles[kind]
	var bottom := size.y * FALL_SHARE
	var fade_height := size.y * FADE_SHARE
	var dim := NIGHT_DIM if night else 1.0
	var drawn := 0
	for i in table.size():
		var at: Array = table[i]
		var p := fposmod(seconds / at[0] + at[1], 1.0)
		var pos := Vector2((at[4] + at[2] * p) * k.x, (-40.0 + 680.0 * p) * k.y)
		if pos.y > bottom:
			continue
		drawn += 1
		var fade := clampf((bottom - pos.y) / fade_height, 0.0, 1.0) * alpha
		var pick: float = at[5]
		match kind:
			"petal":
				var color: Color = PETALS[int(pick * PETALS.size())]
				color.a = dim * fade
				DrawUtil.fill(self, _blobs[kind], Transform2D(at[3] * p, pos), color)
			"leaf":
				var color: Color = LEAVES[int(pick * LEAVES.size())]
				color.a = dim * fade
				DrawUtil.fill(self, _blobs[kind], Transform2D(at[3] * p, pos), color)
			"snow":
				var diameter: float = SNOW_SIZES[int(pick * 4.0)]
				var opacity := (0.9 if diameter > 5.0 else 0.7) * (0.85 if night else 1.0)
				draw_circle(pos, diameter * 0.5, Color(1, 1, 1, opacity * fade), true, -1.0, true)
			"seed":
				draw_circle(pos, 3.5, Color(1, 1, 1, 0.25 * fade), true, -1.0, true)
				draw_circle(pos, 2.0, Color(SEED, SEED.a * fade), true, -1.0, true)
	_falling += drawn
	PerfCounters.add_this_frame(PerfCounters.SKY_FALLING, drawn)


## The outline of a petal (round, `point` 0) or leaf (pointed at both ends,
## `point` 1) with these `radii`, around the origin.
static func blob(radii: Vector2, point: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for s in 16:
		var a := s * TAU / 16.0
		var v := Vector2(cos(a) * radii.x, sin(a) * radii.y)
		# A leaf pinches toward two opposite corners.
		v.y *= lerpf(1.0, absf(cos(a)) * 0.4 + 0.6 * absf(sin(a)), point)
		points.append(v)
	return points


func _draw_fireflies(k: Vector2, seconds: float, alpha: float) -> void:
	for spec in _fireflies:
		var p := fposmod(seconds / spec[0] + spec[1], 1.0)
		# Out and back along a short diagonal, blinking twice on the way.
		var reach := 1.0 - absf(1.0 - 2.0 * p)
		var at: Vector2 = spec[2] + Vector2(14, -12) * reach
		var blink := 0.575 - 0.425 * cos(TAU * p * 2.0)
		var pos := Vector2(at.x * k.x, at.y * k.y)
		draw_circle(pos, 6.0, Color(FIREFLY_GLOW, 0.3 * blink * alpha), true, -1.0, true)
		draw_circle(pos, 2.5, Color(FIREFLY, blink * alpha), true, -1.0, true)


func _draw_butterflies(k: Vector2, seconds: float, alpha: float) -> void:
	for j in BUTTERFLIES.size():
		var spec: Array = BUTTERFLIES[j]
		var p := fposmod((seconds + j * 4.0) / spec[2], 1.0)
		# A loop: up and right, down, back under and home.
		var a := TAU * p
		var offset := Vector2(
			40.0 - 40.0 * cos(a), -30.0 * sin(a) if sin(a) > 0.0 else -24.0 * sin(a)
		)
		var at: Vector2 = spec[0] + offset
		var pos := Vector2(at.x * k.x, at.y * k.y)
		var wing := 0.6 + 0.4 * cos(TAU * seconds / 0.35)
		var color := Color(spec[1], alpha)
		for side in [-1.0, 1.0]:
			# The wing's shape, narrowed to `wing` of its full spread.
			var xform := Transform2D(
				0.0, Vector2(wing, 1.0), 0.0, pos + Vector2(4.5 * side * wing, -1)
			)
			DrawUtil.fill(self, _wing, xform, color)
		draw_rect(Rect2(pos - Vector2(0.8, 5), Vector2(1.6, 10)), Color(BUTTERFLY_BODY, alpha))
