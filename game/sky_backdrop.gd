extends Control
## Sky backdrop for every screen: a vertical gradient with a few soft clouds
## near the top. Home (#72), the game, Stats and the loading view (#69) each
## add one.
##
## It shows the season and time of day in game/sky_view.gd (#168): the gradient,
## stars and northern lights, the sun or moon with its glow, clouds tinted to
## match, birds and morning mist. Back to front, as in the design. A change
## crossfades over SkyView.CROSSFADE_SECONDS. Falling petals, leaves, snow and
## fireflies go in front of the island, in game/sky_weather.gd.
##
## The clouds drift right and wrap around (#167). Fainter clouds read as
## farther away, so they move slower, and each one floats gently up and down.
## The motion runs off the engine clock rather than a per-node timer, so the
## clouds stay put when one screen's backdrop hands off to the next. Under
## Reduce Motion (SkyView.still) everything stands still.
##
## At Christmas (SkyView.christmas, #198) Santa's sleigh and three reindeer
## fly across now and then, in front of the clouds, leaving a trail of
## sparkles. The lead reindeer's nose glows, brighter at night.
##
## Each frame it also brings what sits on the sky into step with the time of
## day: text tagged with SkyView.ink(), muted() or on_sky() (#204), and cards
## and buttons tagged with SkyView.by_night() (#219).
##
## Positions are in the design's 390-point-wide frame: x stretches with the
## width, y is in points from the top.
##
## So it doesn't rebuild every shape every frame (#314), the backdrop draws
## only the gradient itself, and only when the view, the crossfade or the
## size changes. Everything else is a DrawUtil.Part child, drawn once and then
## moved, turned, pulsed and faded through its transform and modulate: the
## stars, sun, moon and their glows, the clouds and the mist. Only the shapes
## that change shape as they move (the aurora, the flapping birds and Santa's
## galloping team) are repainted each frame. Under Reduce Motion nothing is
## redrawn until the view or size changes.
##
## The gradient and glows could be drawn by a shader instead, but the gradient
## now redraws only on a change, and a glow is drawn once per view, so a
## shader wouldn't save anything per frame and would risk changing how they
## look.

const Palette := preload("res://game/palette.gd")
const SkyView := preload("res://game/sky_view.gd")
const PerfCounters := preload("res://game/perf_counters.gd")
const DrawUtil := preload("res://game/draw_util.gd")

## Clouds as [opacity, [center, radii]...], laid out on a 390-point-wide
## band that starts CLOUD_TOP points down. x stretches with the width.
const CLOUD_TOP := 70.0
const CLOUDS := [
	[
		0.85,
		[Vector2(54, 62), Vector2(38, 13)],
		[Vector2(74, 52), Vector2(22, 15)],
		[Vector2(44, 54), Vector2(15, 11)]
	],
	[
		0.7,
		[Vector2(330, 150), Vector2(44, 12)],
		[Vector2(312, 140), Vector2(20, 13)],
		[Vector2(344, 138), Vector2(17, 11)]
	],
	[0.55, [Vector2(300, 40), Vector2(24, 7)], [Vector2(292, 35), Vector2(11, 7)]],
]

## How fast the nearest cloud drifts, in points per second.
const DRIFT_SPEED := 12.0
## Opacities that map to full speed and to standing still. Speed scales
## linearly between them, so the 0.85 / 0.7 / 0.55 clouds move at
## 100% / 70% / 40% of DRIFT_SPEED.
const NEAR_OPACITY := 0.85
const FAR_OPACITY := 0.35
## How far past each edge (at 390 wide) a cloud travels before it wraps,
## so it's fully offscreen when it jumps.
const DRIFT_MARGIN := 100.0
## How far each cloud floats up and down, in points, and how many seconds
## one float takes.
const BOB_HEIGHT := 4.0
const BOB_PERIOD := 12.0
## Seconds between clouds in the float, so they don't rise together.
const BOB_STAGGER := 4.0

## Sun by time of day: [center, radius, light colour, deep colour].
const SUNS := Palette.SUNS
## The sun floats this far up and down over SUN_BOB_PERIOD seconds.
const SUN_BOB := 6.0
const SUN_BOB_PERIOD := 14.0
## The day sun's rays: one full turn takes this many seconds.
const RAY_TURN_SECONDS := 40.0
const MOON_CENTER := Vector2(316, 174)
const MOON_RADIUS := 22.0
const MOON := Palette.MOON
const MOON_CRATER := Palette.MOON_CRATER
const STAR_COUNT := 46
## Stars sit above this line, in points.
const STAR_BAND := 470.0
## Bird flocks (SkyView.FEATURES says which views have them); geese fly in a V.
const BIRDS := [Vector2(0, 0), Vector2(22, 12), Vector2(8, 26)]
const GEESE := [Vector2(0, 0), Vector2(16, 8), Vector2(-14, 10), Vector2(30, 16), Vector2(-28, 20)]
const BIRD_TOP := 230.0
const BIRD_CROSSING_SECONDS := 20.0
## Mist banks as [left, top, width, opacity].
const MIST := [[40.0, 420.0, 300.0, 0.55], [70.0, 470.0, 360.0, 0.45], [100.0, 520.0, 280.0, 0.5]]

## Santa (#198) crosses from SANTA_FROM to SANTA_TO (x at 390 wide) in
## SANTA_CROSSING_SECONDS, once every SANTA_EVERY_SECONDS. He starts halfway
## across, so he's in the sky when Reduce Motion stops the clock.
const SANTA_CROSSING_SECONDS := 16.0
const SANTA_EVERY_SECONDS := 40.0
const SANTA_FROM := -150.0
const SANTA_TO := 420.0
## He flies an arc: SANTA_LOW points down at either edge, SANTA_HIGH mid-sky.
const SANTA_LOW := 260.0
const SANTA_HIGH := 190.0
const SANTA_SCALE := 0.8
## Reindeer, nose to tail, in front of the sleigh: this far apart.
const REINDEER_COUNT := 3
const REINDEER_GAP := 30.0
const SANTA_RED := Palette.SANTA_RED
const SANTA_RED_DEEP := Palette.SANTA_RED_DEEP
const SANTA_GOLD := Palette.SANTA_GOLD
const SANTA_SKIN := Palette.SANTA_SKIN
const SANTA_WHITE := Palette.SANTA_WHITE
const SANTA_SACK := Palette.SANTA_SACK
const REINDEER := Palette.REINDEER
const REINDEER_DARK := Palette.REINDEER_DARK
const RED_NOSE := Palette.RED_NOSE
## Sparkles trail this many seconds behind the sleigh.
const SPARKLES := 10
const SPARKLE_GAP_SECONDS := 0.09

## The aurora's two bands: [height, depth, strength, ripple phase].
const AURORA_BANDS := [[205.0, 60.0, 1.0, 0.0], [160.0, 44.0, 0.6, 1.7]]
const AURORA_STEPS := 24
const STAR_RADII := [1.0, 1.0, 1.5, 2.0]
const CRATERS := [[Vector2(-8, -6), 4.0], [Vector2(4, 6), 5.0], [Vector2(7, -11), 2.5]]
## SkyView.layers() gives at most two views, the outgoing one first.
const SLOTS := 2

## Each star's [position at 390 wide, radius, seconds per twinkle, phase],
## worked out once.
static var _stars: Array = []
## The aurora's triangles: two quads per step, split as draw_polygon() would.
static var _aurora_indices := PackedInt32Array()
## The reindeer's body and head, built once.
static var _deer_body: DrawUtil.Shape
static var _deer_head: DrawUtil.Shape

## Per view slot (SkyView.layers() in order): the parts behind the clouds
## (sun, stars, aurora, moon) and in front of them (birds, mist), as
## {name: Part or Array of Parts}.
var _back: Array[Dictionary] = []
var _front: Array[Dictionary] = []
## Per view slot: its time of day, its weight, and whether its birds are geese.
var _slot_time: Array[String] = []
var _slot_alpha: Array[float] = []
var _slot_geese: Array[bool] = []
var _clouds: Array[DrawUtil.Part] = []
var _santa: DrawUtil.Part
## The clock, width scale and width of the last update, which the parts are
## painted from.
var _seconds := 0.0
var _k := -1.0
var _width := 0.0
## What the last update was for: [size, SkyView.version, blend, christmas,
## still]. Under Reduce Motion nothing moves, so nothing is done until it
## changes.
var _updated := []
## What the gradient and clouds were last coloured for: [size, version, blend].
var _colored := []


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_tables()
	# Children draw over the gradient in the order they're added, which is
	# the order the views and features are drawn in.
	for s in SLOTS:
		_slot_time.append("day")
		_slot_alpha.append(0.0)
		_slot_geese.append(false)
		var stars: Array[DrawUtil.Part] = []
		for i in STAR_COUNT:
			stars.append(_part(_paint_star.bind(i)))
		(
			_back
			. append(
				{
					"sun_glow": _part(_paint_sun_glow.bind(s)),
					"sun_rays": _part(_paint_sun_rays.bind(s)),
					"sun_disk": _part(_paint_sun_disk.bind(s)),
					"stars": stars,
					"aurora": _part(_paint_aurora.bind(s)),
					"moon_glow": _part(_paint_moon_glow),
					"moon": _part(_paint_moon),
				}
			)
		)
	for c in CLOUDS.size():
		_clouds.append(_part(_paint_cloud.bind(c)))
	_santa = _part(_paint_santa)
	for s in SLOTS:
		var mist: Array[DrawUtil.Part] = []
		for i in MIST.size():
			mist.append(_part(_paint_mist.bind(i)))
		_front.append({"birds": _part(_paint_birds.bind(s)), "mist": mist})


## A new part painted by `painter`, hidden until an update shows it.
func _part(painter: Callable) -> DrawUtil.Part:
	var part := DrawUtil.Part.new(painter)
	part.visible = false
	add_child(part)
	return part


static func _build_tables() -> void:
	if not _stars.is_empty():
		return
	for i in STAR_COUNT:
		(
			_stars
			. append(
				[
					Vector2(
						6.0 + 378.0 * DrawUtil.rand(i, 1), 8.0 + STAR_BAND * DrawUtil.rand(i, 2)
					),
					STAR_RADII[int(DrawUtil.rand(i, 3) * 4.0)],
					2.0 + 3.0 * DrawUtil.rand(i, 4),
					DrawUtil.rand(i, 5),
				]
			)
		)
	# draw_polygon() splits every aurora quad the same way, as they all wind
	# alike, so split one and reuse its corners.
	var quad := Geometry2D.triangulate_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	)
	var row := AURORA_STEPS + 1
	for s in AURORA_STEPS:
		var upper := [s, s + 1, row + s + 1, row + s]
		var lower := [row + s, row + s + 1, 2 * row + s + 1, 2 * row + s]
		for corners in [upper, lower]:
			for q in quad:
				_aurora_indices.append(corners[q])
	_deer_body = DrawUtil.Shape.new(DrawUtil.ellipse(Vector2.ZERO, Vector2(11, 5), 20))
	_deer_head = DrawUtil.Shape.new(DrawUtil.ellipse(Vector2.ZERO, Vector2(4.5, 3.2), 16))


func _process(_delta: float) -> void:
	SkyView.recolor_sky(get_tree())
	if is_visible_in_tree():
		refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_VISIBILITY_CHANGED:
		_updated = []


## Brings the sky up to date: recolours the gradient and clouds when the view,
## crossfade or size has changed, then moves, turns and fades the parts and
## repaints the few that change shape (aurora, birds, Santa). Under Reduce
## Motion it does nothing until something changes.
func refresh() -> void:
	var blend := SkyView.blend()
	var state := [size, SkyView.version, blend, SkyView.christmas, SkyView.still]
	if SkyView.still and state == _updated:
		return
	_updated = state
	var colored := [size, SkyView.version, blend]
	if colored != _colored:
		_colored = colored
		queue_redraw()
		for cloud in _clouds:
			cloud.queue_redraw()
	_width = size.x
	var k := _width / 390.0
	if k != _k:
		_k = k
		_lay_out(k)
	_seconds = SkyView.seconds()
	var layers := SkyView.layers()
	for s in SLOTS:
		_update_slot(s, layers[s] if s < layers.size() else null, k)
	for c in CLOUDS.size():
		_show(_clouds[c], true)
		_clouds[c].position = cloud_shift(c, _seconds, _width)
	var santa: bool = SkyView.christmas and santa_at(_seconds, _width).crossing
	_show(_santa, santa)
	if santa:
		_santa.queue_redraw()


## Places the parts that only move with the width, and repaints the ones
## whose shape stretches with it.
func _lay_out(k: float) -> void:
	for slot in _back:
		for i in STAR_COUNT:
			slot.stars[i].position = Vector2(_stars[i][0].x * k, _stars[i][0].y)
		slot.moon_glow.position = Vector2(MOON_CENTER.x * k, MOON_CENTER.y)
		slot.moon.position = slot.moon_glow.position
	for slot in _front:
		for bank in slot.mist:
			bank.queue_redraw()


## Shows `part` or hides it. Shown again, it repaints, as it may have
## missed a change while hidden.
static func _show(part: DrawUtil.Part, on: bool) -> void:
	if part.visible != on:
		part.visible = on
		if on:
			part.queue_redraw()


## Fades `part` to `alpha`. Its colours multiply by this, as each shape's
## own alpha did when they were drawn faded.
static func _fade(part: DrawUtil.Part, alpha: float) -> void:
	part.modulate = Color(1, 1, 1, alpha)


## Shows, moves and fades view slot `s`'s parts for `layer` (null for none).
func _update_slot(s: int, layer: SkyView.Layer, k: float) -> void:
	var back: Dictionary = _back[s]
	var front: Dictionary = _front[s]
	var features: Array[String] = []
	if layer != null:
		features = SkyView.features(layer.season, layer.time)
		_slot_alpha[s] = layer.weight
		_slot_geese[s] = features.has("geese")
		if layer.time != _slot_time[s]:
			_slot_time[s] = layer.time
			for key in ["sun_glow", "sun_rays", "sun_disk"]:
				back[key].queue_redraw()
	var alpha := _slot_alpha[s]
	var seconds := _seconds

	var sun := features.has("sun")
	_show(back.sun_glow, sun)
	_show(back.sun_disk, sun)
	_show(back.sun_rays, sun and _slot_time[s] == "day")
	if sun:
		var at: Vector2 = SUNS[_slot_time[s]].at
		var pulse := 0.5 - 0.5 * cos(TAU * seconds / 5.0)
		var bob := SUN_BOB * cos(TAU * seconds / SUN_BOB_PERIOD)
		var glow_center := Vector2(at.x * k, at.y)
		back.sun_glow.position = glow_center
		back.sun_glow.scale = Vector2.ONE * (1.0 + 0.08 * pulse)
		_fade(back.sun_glow, 0.7 * (0.55 + 0.35 * pulse) * alpha)
		back.sun_rays.position = glow_center
		back.sun_rays.rotation = TAU * seconds / RAY_TURN_SECONDS
		_fade(back.sun_rays, alpha)
		back.sun_disk.position = glow_center + Vector2(0, bob)
		_fade(back.sun_disk, alpha)

	var stars := features.has("stars")
	for i in STAR_COUNT:
		var star: DrawUtil.Part = back.stars[i]
		_show(star, stars)
		if stars:
			var twinkle := 0.6 - 0.4 * cos(TAU * (seconds / _stars[i][2] + _stars[i][3]))
			_fade(star, twinkle * alpha)

	var aurora := features.has("aurora")
	_show(back.aurora, aurora)
	if aurora:
		back.aurora.queue_redraw()

	var moon := features.has("moon")
	_show(back.moon_glow, moon)
	_show(back.moon, moon)
	if moon:
		var pulse := 0.5 - 0.5 * cos(TAU * seconds / 6.0)
		back.moon_glow.scale = Vector2.ONE * (1.0 + 0.08 * pulse)
		_fade(back.moon_glow, 0.35 * (0.55 + 0.35 * pulse) / 0.55 * alpha)
		_fade(back.moon, alpha)

	var birds := features.has("birds") or features.has("geese")
	_show(front.birds, birds)
	if birds:
		front.birds.queue_redraw()

	var mist := features.has("mist")
	for i in MIST.size():
		var bank: DrawUtil.Part = front.mist[i]
		_show(bank, mist)
		if mist:
			var drift := -36.0 * cos(PI * (seconds + i * 2.0) / (10.0 + i * 3.0))
			bank.position = Vector2((MIST[i][0] + MIST[i][2] * 0.5 + drift) * k, MIST[i][1] + 20.0)
			_fade(bank, alpha)


## The gradient, redrawn only when the view, the crossfade or the size
## changes. Everything else is in the parts over it.
func _draw() -> void:
	PerfCounters.bump(PerfCounters.SKY_SHAPE_REBUILDS)
	var w := size.x
	var stops := SkyView.gradient_stops()
	for i in range(1, stops.size()):
		var top := stops[i - 1] * size.y
		var bottom := stops[i] * size.y
		var a := SkyView.sky_color(stops[i - 1])
		var b := SkyView.sky_color(stops[i])
		draw_polygon(
			PackedVector2Array(
				[Vector2(0, top), Vector2(w, top), Vector2(w, bottom), Vector2(0, bottom)]
			),
			PackedColorArray([a, a, b, b])
		)


## How far cloud `index` has moved from where CLOUDS puts it, `seconds` in,
## on a backdrop `width` points wide. x drifts right and wraps once the
## cloud's first puff is DRIFT_MARGIN past the right edge; y floats.
static func cloud_shift(index: int, seconds: float, width: float) -> Vector2:
	var cloud: Array = CLOUDS[index]
	var stretch := width / 390.0
	var margin := DRIFT_MARGIN * maxf(stretch, 1.0)
	var home := (cloud[1][0] as Vector2).x * stretch
	var x := fposmod(home + margin + seconds * drift_speed(cloud[0]), width + 2.0 * margin) - margin
	var y := sin(TAU * (seconds + index * BOB_STAGGER) / BOB_PERIOD) * BOB_HEIGHT
	return Vector2(x - home, y)


## Drift speed, in points per second, for a cloud of this opacity.
static func drift_speed(opacity: float) -> float:
	return DRIFT_SPEED * clampf((opacity - FAR_OPACITY) / (NEAR_OPACITY - FAR_OPACITY), 0.0, 1.0)


## The gradient's color `y` points down.
func sky_color(y: float) -> Color:
	return SkyView.sky_color(y / maxf(size.y, 1.0))


## Where Santa's sleigh is at a moment.
class Santa:
	## Where the sleigh is, in the backdrop's own points.
	var position: Vector2
	## How far the team is nosed up or down, in radians.
	var tilt: float
	## Whether he's crossing the sky now, rather than away between visits.
	var crossing: bool

	func _init(for_position: Vector2, for_tilt: float, for_crossing: bool) -> void:
		position = for_position
		tilt = for_tilt
		crossing = for_crossing


## Where Santa's sleigh is, `seconds` in, on a backdrop `width` points wide.
static func santa_at(seconds: float, width: float) -> Santa:
	var t := fposmod(seconds + SANTA_CROSSING_SECONDS * 0.5, SANTA_EVERY_SECONDS)
	var p := t / SANTA_CROSSING_SECONDS
	var crossing := p <= 1.0
	p = minf(p, 1.0)
	var k := width / 390.0
	var x := lerpf(SANTA_FROM, SANTA_TO, p) * k
	var y := lerpf(SANTA_LOW, SANTA_HIGH, sin(PI * p)) + 4.0 * sin(TAU * seconds / 2.5)
	# The arc's slope, so the team noses up as it climbs and down as it falls.
	var dy := (SANTA_HIGH - SANTA_LOW) * PI * cos(PI * p)
	var dx := (SANTA_TO - SANTA_FROM) * k
	return Santa.new(Vector2(x, y), atan2(dy, dx) * 0.6, crossing)


# --- Painters: each draws one part around its own origin, at full opacity ---


func _paint_star(c: CanvasItem, i: int) -> void:
	c.draw_circle(Vector2.ZERO, _stars[i][1], Color.WHITE, true, -1.0, true)


## The sun's glow at its smallest; the part pulses and fades it.
func _paint_sun_glow(c: CanvasItem, s: int) -> void:
	var sun: Dictionary = SUNS[_slot_time[s]]
	DrawUtil.glow(c, Vector2.ZERO, sun.radius * 2.2, Color(sun.glow, 1.0))


## The day sun's rays; the part turns them.
func _paint_sun_rays(c: CanvasItem, s: int) -> void:
	var deep := Color(SUNS[_slot_time[s]].deep, 1.0)
	for i in 12:
		var dir := Vector2.UP.rotated(i * TAU / 12.0)
		c.draw_line(dir * 40.0, dir * 52.0, deep, 4.0, true)
		c.draw_circle(dir * 40.0, 2.0, deep, true, -1.0, true)
		c.draw_circle(dir * 52.0, 2.0, deep, true, -1.0, true)


func _paint_sun_disk(c: CanvasItem, s: int) -> void:
	var sun: Dictionary = SUNS[_slot_time[s]]
	var radius: float = sun.radius
	c.draw_circle(Vector2.ZERO, radius, Color(sun.deep, 1.0), true, -1.0, true)
	c.draw_circle(
		-Vector2(radius, radius) * 0.18, radius * 0.72, Color(sun.glow, 0.85), true, -1.0, true
	)


## Two rippling bands of green fading to violet (winter nights). They change
## shape as they ripple, so they're rebuilt each frame, as one triangle
## array per band.
func _paint_aurora(c: CanvasItem, s: int) -> void:
	var k := _k
	var seconds := _seconds
	var phase := sin(TAU * seconds / 9.0)
	var sway := 24.0 * phase
	var strength := (0.725 + 0.225 * phase) * _slot_alpha[s]
	var row := AURORA_STEPS + 1
	var edge := Color("#7CF5C4", 0.0)
	var foot := Color("#8E7CF5", 0.0)
	for band in AURORA_BANDS:
		var points := PackedVector2Array()
		points.resize(3 * row)
		var colors := PackedColorArray()
		colors.resize(3 * row)
		var glow := Color("#5FE3B0", 0.75 * strength * band[2])
		for step in row:
			var u := float(step) / AURORA_STEPS
			var x := (-35.0 + 460.0 * u) * k + sway * (1.0 - u)
			var y: float = band[0] + 40.0 * sin(TAU * u * 1.3 + band[3] + seconds * 0.2)
			points[step] = Vector2(x, y - band[1])
			points[row + step] = Vector2(x + sway * 0.3, y)
			points[2 * row + step] = Vector2(x, y + band[1] * 0.8)
			colors[step] = edge
			colors[row + step] = glow
			colors[2 * row + step] = foot
		RenderingServer.canvas_item_add_triangle_array(
			c.get_canvas_item(), _aurora_indices, points, colors
		)


## The moon's glow at its smallest; the part pulses and fades it.
func _paint_moon_glow(c: CanvasItem) -> void:
	DrawUtil.glow(c, Vector2.ZERO, 46.0, Color(MOON, 1.0))


func _paint_moon(c: CanvasItem) -> void:
	c.draw_circle(Vector2.ZERO, MOON_RADIUS, Color(MOON, 1.0), true, -1.0, true)
	for crater in CRATERS:
		c.draw_circle(crater[0], crater[1], Color(MOON_CRATER, 1.0), true, -1.0, true)


## Cloud `index`'s puffs where CLOUDS puts them; the part drifts it.
func _paint_cloud(c: CanvasItem, index: int) -> void:
	var cloud: Array = CLOUDS[index]
	var k := size.x / 390.0
	# Opaque, pre-blended with the sky behind it, so overlapping puffs
	# don't stack up brighter than the cloud as a whole.
	var color := sky_color(CLOUD_TOP + cloud[1][0].y).lerp(
		SkyView.cloud_color(), cloud[0] * SkyView.cloud_opacity()
	)
	for i in range(1, cloud.size()):
		var center: Vector2 = cloud[i][0]
		c.draw_colored_polygon(
			DrawUtil.ellipse(Vector2(center.x * k, CLOUD_TOP + center.y), cloud[i][1]), color
		)


## View slot `s`'s flock, flapping, so it's repainted each frame.
func _paint_birds(c: CanvasItem, s: int) -> void:
	var seconds := _seconds
	var color := Color("#3D4A5C" if _slot_time[s] == "day" else "#4A3346", _slot_alpha[s])
	var p := fposmod((seconds + 8.0) / BIRD_CROSSING_SECONDS, 1.0)
	var origin := Vector2((-90.0 + 570.0 * p) * _k, BIRD_TOP)
	var flock: Array = GEESE if _slot_geese[s] else BIRDS
	for i in flock.size():
		var flap := 0.25 + 0.75 * cos(TAU * (seconds / 0.6 - i * 0.28))
		var at: Vector2 = origin + flock[i] + Vector2(40, 20)
		var points := PackedVector2Array()
		for step in 9:
			var u := float(step) / 8.0
			var x := -7.0 + 14.0 * u
			var lift := sin(PI * fposmod(u * 2.0, 1.0)) * -3.75 * flap
			points.append(at + Vector2(x, lift))
		c.draw_polyline(points, color, 2.0, true)


## Mist bank `index`'s rings; the part drifts and fades them.
func _paint_mist(c: CanvasItem, index: int) -> void:
	var bank: Array = MIST[index]
	var rings := 8
	for r in rings:
		var f := 0.7 * (1.0 - float(r) / rings)
		c.draw_colored_polygon(
			DrawUtil.ellipse(Vector2.ZERO, Vector2(bank[2] * 0.5 * _k, 20.0) * f),
			Color(1, 1, 1, bank[3] / rings * 1.4)
		)


## Santa and his team, galloping, so they're repainted each frame he's in
## the sky.
func _paint_santa(c: CanvasItem) -> void:
	var seconds := _seconds
	var at := santa_at(seconds, _width)
	var night := SkyView.night_amount()
	# Lit like the island, so he isn't glaring at night.
	var light := Color.WHITE.lerp(SkyView.tint(), 0.7)

	for j in range(SPARKLES, 0, -1):
		var behind := santa_at(seconds - j * SPARKLE_GAP_SECONDS, _width).position
		var twinkle := 0.6 + 0.4 * sin(TAU * (seconds * 3.0 + DrawUtil.rand(j, 7)))
		var fade := (1.0 - float(j) / (SPARKLES + 1)) * twinkle
		var jitter := Vector2(DrawUtil.rand(j, 8) - 0.5, DrawUtil.rand(j, 9) - 0.5) * 8.0
		c.draw_circle(
			behind + Vector2(-18, 6) + jitter,
			1.2 + 1.3 * fade,
			Color(SANTA_GOLD, 0.85 * fade),
			true,
			-1.0,
			true
		)

	c.draw_set_transform(at.position, at.tilt, Vector2.ONE * SANTA_SCALE)
	var gallop := TAU * seconds / 0.7

	# Reins from the sleigh's front to the lead reindeer.
	var reins := PackedVector2Array([Vector2(16, -6)])
	var deer: Array[Vector2] = []
	for i in REINDEER_COUNT:
		var bob := 2.5 * sin(gallop - i * 0.9)
		deer.append(Vector2(44.0 + REINDEER_GAP * i, -10.0 + bob))
		reins.append(deer[i] + Vector2(-4, -2))
	c.draw_polyline(reins, Color(SANTA_GOLD * light, 1.0), 1.2, true)

	for i in REINDEER_COUNT:
		_paint_reindeer(c, deer[i], gallop - i * 0.9, i == REINDEER_COUNT - 1, light, night)

	# Sack, Santa, then the sleigh in front of him.
	c.draw_circle(Vector2(-15, -12), 7.5, SANTA_SACK * light, true, -1.0, true)
	c.draw_circle(Vector2(-4, -12), 7.0, SANTA_RED * light, true, -1.0, true)
	c.draw_circle(Vector2(-2, -22), 4.5, SANTA_SKIN * light, true, -1.0, true)
	c.draw_circle(Vector2(0, -19), 4.0, SANTA_WHITE * light, true, -1.0, true)
	c.draw_colored_polygon(
		PackedVector2Array([Vector2(-7, -24), Vector2(3, -25), Vector2(-9, -33)]), SANTA_RED * light
	)
	c.draw_rect(Rect2(-7.5, -26, 11, 2.5), SANTA_WHITE * light)
	c.draw_circle(Vector2(-9, -33), 2.0, SANTA_WHITE * light, true, -1.0, true)

	var sleigh := PackedVector2Array(
		[
			Vector2(-26, -16),
			Vector2(-21, -14),
			Vector2(-18, -4),
			Vector2(10, -4),
			Vector2(16, -10),
			Vector2(20, -8),
			Vector2(15, 4),
			Vector2(-20, 4),
			Vector2(-25, -2),
		]
	)
	c.draw_colored_polygon(sleigh, SANTA_RED_DEEP * light)
	c.draw_colored_polygon(
		PackedVector2Array([Vector2(-18, -4), Vector2(10, -4), Vector2(14, 0), Vector2(-19, 0)]),
		SANTA_RED * light
	)
	c.draw_polyline(
		PackedVector2Array([Vector2(-24, 10), Vector2(16, 10), Vector2(21, 7), Vector2(22, 3)]),
		SANTA_GOLD * light,
		2.0,
		true
	)
	for strut in [-14.0, 8.0]:
		c.draw_line(Vector2(strut, 4), Vector2(strut, 10), SANTA_GOLD * light, 1.5, true)
	c.draw_set_transform(Vector2.ZERO)


## One reindeer at `at`, facing right, legs swinging with `phase`.
func _paint_reindeer(
	c: CanvasItem, at: Vector2, phase: float, lead: bool, light: Color, night: float
) -> void:
	var swing := 0.5 * sin(phase)
	for leg in [
		[Vector2(-7, 2), 1.0], [Vector2(-4, 2), -1.0], [Vector2(5, 2), -1.0], [Vector2(8, 2), 1.0]
	]:
		var dir := Vector2.DOWN.rotated(swing * leg[1] + (0.6 if leg[0].x < 0 else -0.6))
		c.draw_line(at + leg[0], at + leg[0] + dir * 8.0, REINDEER_DARK * light, 1.6, true)
	DrawUtil.fill(c, _deer_body, Transform2D(0.0, at), REINDEER * light)
	c.draw_circle(at + Vector2(-11, -2), 2.0, SANTA_WHITE * light, true, -1.0, true)
	c.draw_line(at + Vector2(8, -2), at + Vector2(12, -8), REINDEER * light, 4.0, true)
	var head := at + Vector2(14, -9)
	DrawUtil.fill(c, _deer_head, Transform2D(0.0, head), REINDEER * light)
	for side in [-1.0, 1.0]:
		var base := head + Vector2(-1.5 + side * 1.2, -2.5)
		var tip := base + Vector2(-2.0 + side * 2.0, -7)
		c.draw_polyline(PackedVector2Array([base, tip]), REINDEER_DARK * light, 1.3, true)
		c.draw_line(
			base.lerp(tip, 0.5),
			base.lerp(tip, 0.5) + Vector2(side * 2.5 - 1.0, -1.5),
			REINDEER_DARK * light,
			1.1,
			true
		)
	var nose := head + Vector2(4.5, 0.5)
	if lead:
		var pulse := 0.5 + 0.5 * sin(TAU * _seconds / 1.2)
		var glow := lerpf(0.35, 0.8, night) * (0.7 + 0.3 * pulse)
		DrawUtil.glow(c, nose, 14.0 + 6.0 * night, Color(RED_NOSE, glow))
		c.draw_circle(nose, 2.0, RED_NOSE, true, -1.0, true)
	else:
		c.draw_circle(nose, 1.4, REINDEER_DARK * light, true, -1.0, true)
