extends "res://tests/q_test.gd"

const SkyBackdrop := preload("res://game/sky_backdrop.gd")
const SkyView := preload("res://game/sky_view.gd")
const DrawUtil := preload("res://game/draw_util.gd")
const SkyClock := preload("res://core/sky_clock.gd")
const Palette := preload("res://game/palette.gd")

## #356: every part is built once in _init() and kept for the life of the
## screen, so a backdrop's child count is fixed. tests/smoke_main.gd's node
## budget and the figures in docs/performance.md are built on it, so keep
## all three in step.
const PARTS_PER_BACKDROP := 116


## Where cloud `index`'s first puff sits on screen, `seconds` in.
func _first_puff_x(index: int, seconds: float, width: float) -> float:
	var home: float = SkyBackdrop.CLOUDS[index][1][0].x * width / 390.0
	return home + SkyBackdrop.cloud_shift(index, seconds, width).x


func test_clouds_start_where_clouds_lists_them() -> void:
	for i in SkyBackdrop.CLOUDS.size():
		check(
			is_zero_approx(SkyBackdrop.cloud_shift(i, 0.0, 390.0).x),
			"cloud %d should start at its CLOUDS x" % i
		)


func test_fainter_clouds_drift_slower() -> void:
	check(
		is_equal_approx(SkyBackdrop.drift_speed(0.85), SkyBackdrop.DRIFT_SPEED),
		"the nearest cloud should move at full speed"
	)
	check(
		SkyBackdrop.drift_speed(0.7) < SkyBackdrop.drift_speed(0.85),
		"a 0.7 cloud should be slower than a 0.85 one"
	)
	check(
		SkyBackdrop.drift_speed(0.55) < SkyBackdrop.drift_speed(0.7),
		"a 0.55 cloud should be slower than a 0.7 one"
	)
	check(SkyBackdrop.drift_speed(0.55) > 0.0, "every cloud should still move")


func test_clouds_drift_right() -> void:
	for i in SkyBackdrop.CLOUDS.size():
		check(
			_first_puff_x(i, 1.0, 390.0) > _first_puff_x(i, 0.0, 390.0),
			"cloud %d should move right" % i
		)


func test_clouds_wrap_fully_offscreen() -> void:
	var margin := SkyBackdrop.DRIFT_MARGIN
	for width in [320.0, 390.0, 820.0]:
		var m: float = margin * maxf(width / 390.0, 1.0)
		for i in SkyBackdrop.CLOUDS.size():
			for step in range(0, 600):
				var x := _first_puff_x(i, step * 1.7, width)
				check(
					x >= -m - 0.001 and x <= width + m + 0.001,
					"cloud %d at width %d left the wrap band: %f" % [i, width, x]
				)


func test_clouds_come_back_around() -> void:
	# The slowest cloud crosses 390 + 2 * 100 points at 40% speed.
	var lap: float = (390.0 + 2.0 * SkyBackdrop.DRIFT_MARGIN) / SkyBackdrop.drift_speed(0.55)
	var x := _first_puff_x(2, lap, 390.0)
	check(
		is_equal_approx(x, _first_puff_x(2, 0.0, 390.0)),
		"cloud 2 should be back home after one lap, got %f" % x
	)


func test_bob_stays_within_its_height() -> void:
	for i in SkyBackdrop.CLOUDS.size():
		for step in range(0, 200):
			var y := SkyBackdrop.cloud_shift(i, step * 0.37, 390.0).y
			check(absf(y) <= SkyBackdrop.BOB_HEIGHT + 0.001, "cloud %d bobbed %f" % [i, y])


func test_clouds_bob_out_of_step() -> void:
	# Two clouds can pass the same height at a moment, so look across a float.
	var apart := 0.0
	for step in range(0, 12):
		apart = maxf(
			apart,
			absf(
				(
					SkyBackdrop.cloud_shift(0, step, 390.0).y
					- SkyBackdrop.cloud_shift(1, step, 390.0).y
				)
			)
		)
	check(apart > 1.0, "neighboring clouds shouldn't float in sync")


func test_santa_is_mid_sky_when_the_clock_stands_still() -> void:
	# Reduce Motion stops the clock at 0, so he has to be on screen then.
	var at := SkyBackdrop.santa_at(0.0, 390.0)
	check(at.crossing, "Santa should be crossing at second 0")
	check(
		at.position.x > 0.0 and at.position.x < 390.0,
		"Santa should be on screen at second 0: %f" % at.position.x
	)


func test_santa_flies_right_and_starts_and_ends_offscreen() -> void:
	var half := SkyBackdrop.SANTA_CROSSING_SECONDS * 0.5
	var start := SkyBackdrop.santa_at(-half + 0.001, 390.0)
	var end := SkyBackdrop.santa_at(half - 0.001, 390.0)
	check(
		start.position.x < -100.0,
		"Santa should come in from past the left edge: %f" % start.position.x
	)
	check(end.position.x > 390.0, "Santa should leave past the right edge: %f" % end.position.x)
	check(
		SkyBackdrop.santa_at(1.0, 390.0).position.x > SkyBackdrop.santa_at(0.0, 390.0).position.x,
		"Santa should fly right"
	)


func test_santa_only_comes_by_now_and_then() -> void:
	var crossing := 0
	var steps := 400
	for i in steps:
		if SkyBackdrop.santa_at(i * SkyBackdrop.SANTA_EVERY_SECONDS / steps, 390.0).crossing:
			crossing += 1
	var share := float(crossing) / steps
	check(
		share > 0.3 and share < 0.5, "Santa should be in the sky about 40%% of the time: %f" % share
	)
	var later := SkyBackdrop.santa_at(SkyBackdrop.SANTA_EVERY_SECONDS, 390.0)
	check(
		is_equal_approx(later.position.x, SkyBackdrop.santa_at(0.0, 390.0).position.x),
		"Santa should come back around"
	)


# --- Cached parts (#314) ---


## A backdrop the phone's size, not in the tree, showing `season` and
## `time` with the clock stopped. Free it with _done().
func _still_backdrop(season: String, time: String) -> SkyBackdrop:
	SkyView.still = true
	SkyView.christmas = false
	SkyView.show(season, time, true)
	var backdrop := SkyBackdrop.new()
	# Out of the tree, so size it by hand rather than by its anchors.
	backdrop.set_anchors_preset(Control.PRESET_TOP_LEFT)
	backdrop.size = Vector2(390, 844)
	backdrop.refresh()
	return backdrop


func _done(backdrop: SkyBackdrop) -> void:
	backdrop.free()
	SkyView.still = false
	SkyView.show("spring", "day", true)


func test_parts_follow_the_view() -> void:
	var backdrop := _still_backdrop("winter", "night")
	var back: Dictionary = backdrop._back[0]
	check(back.stars.all(func(s): return s.visible), "stars out at night")
	check(back.aurora.visible, "aurora on a winter night")
	check(back.moon.visible and back.moon_glow.visible, "moon out at night")
	check(not back.sun_disk.visible and not back.sun_glow.visible, "no sun at night")
	check(not backdrop._back[1].moon.visible, "no second view without a crossfade")
	SkyView.show("summer", "day", true)
	backdrop.refresh()
	check(back.sun_disk.visible and back.sun_rays.visible, "the day sun has rays")
	check(not back.stars.any(func(s): return s.visible), "no stars by day")
	check(not back.aurora.visible, "no aurora by day")
	check(backdrop._front[0].birds.visible, "birds on a summer day")
	SkyView.show("summer", "sunset", true)
	backdrop.refresh()
	check(back.sun_disk.visible and not back.sun_rays.visible, "only the day sun has rays")
	_done(backdrop)


func test_a_still_sky_waits_for_a_change() -> void:
	var backdrop := _still_backdrop("spring", "night")
	var star: Node2D = backdrop._back[0].stars[0]
	star.modulate = Color.RED
	backdrop.refresh()
	check_eq(star.modulate, Color.RED, "nothing changed, so nothing was touched")
	SkyView.show("fall", "night", true)
	backdrop.refresh()
	check(star.modulate != Color.RED, "a new view updates the parts")
	star.modulate = Color.RED
	backdrop.size = Vector2(500, 844)
	backdrop.refresh()
	check(star.modulate != Color.RED, "a new size updates the parts")
	_done(backdrop)


func test_stars_sit_and_twinkle_as_before() -> void:
	var backdrop := _still_backdrop("winter", "night")
	var k := 1.0
	for i in SkyBackdrop.STAR_COUNT:
		var star: Node2D = backdrop._back[0].stars[i]
		# The pre-#314 formula, at second 0.
		var at := Vector2(
			(6.0 + 378.0 * DrawUtil.rand(i, 1)) * k, 8.0 + 470.0 * DrawUtil.rand(i, 2)
		)
		var twinkle := 0.6 - 0.4 * cos(TAU * DrawUtil.rand(i, 5))
		var radius: float = [1.0, 1.0, 1.5, 2.0][int(DrawUtil.rand(i, 3) * 4.0)]
		check(star.position.is_equal_approx(at), "star %d sits where it did" % i)
		check(is_equal_approx(star.modulate.a, twinkle), "star %d twinkles as it did" % i)
		check_eq(SkyBackdrop._stars[i][1], radius, "star %d keeps its size" % i)
	_done(backdrop)


func test_glows_fade_as_before() -> void:
	# A glow's rings are drawn at full strength and faded by the part, which
	# multiplies each ring's alpha just as drawing them faded did.
	var backdrop := _still_backdrop("spring", "day")
	var glow: Node2D = backdrop._back[0].sun_glow
	var pulse := 0.0
	check(is_equal_approx(glow.modulate.a, 0.7 * (0.55 + 0.35 * pulse)), "sun glow strength")
	check(glow.scale.is_equal_approx(Vector2.ONE * (1.0 + 0.08 * pulse)), "sun glow size")
	var sun: Dictionary = Palette.SUNS["day"]
	check_eq(sun.keys(), ["at", "radius", "glow", "deep"], "the sun names its fields")
	check(glow.position.is_equal_approx(sun.at), "sun glow sits on the sun")
	var disk: Node2D = backdrop._back[0].sun_disk
	check(disk.position.is_equal_approx(sun.at + Vector2(0, SkyBackdrop.SUN_BOB)), "sun bobs")
	_done(backdrop)


func test_aurora_splits_every_quad() -> void:
	SkyBackdrop._build_tables()
	var indices: PackedInt32Array = SkyBackdrop._aurora_indices
	check_eq(indices.size(), SkyBackdrop.AURORA_STEPS * 2 * 6, "two triangles per quad")
	var row := SkyBackdrop.AURORA_STEPS + 1
	for i in indices:
		check(i >= 0 and i < 3 * row, "index %d is on a band" % i)


func test_a_backdrop_holds_a_fixed_number_of_parts() -> void:
	var backdrop := _still_backdrop("spring", "day")
	# Per view slot: the sun's glow, rays and disk, the stars, the aurora,
	# the moon's glow and body, the birds and the mist banks. Shared by both
	# slots: the clouds and Santa.
	var per_slot := 3 + SkyBackdrop.STAR_COUNT + 1 + 2 + 1 + SkyBackdrop.MIST.size()
	var want: int = SkyBackdrop.SLOTS * per_slot + SkyBackdrop.CLOUDS.size() + 1
	check_eq(want, PARTS_PER_BACKDROP, "the parts a backdrop is made of")
	check_eq(backdrop.get_child_count(), PARTS_PER_BACKDROP, "parts under the backdrop")
	for child in backdrop.get_children():
		check(child is DrawUtil.Part, "a backdrop's children are all parts, not %s" % child)
	check_eq(backdrop._back.size(), SkyBackdrop.SLOTS, "one back slot per view")
	check_eq(backdrop._front.size(), SkyBackdrop.SLOTS, "one front slot per view")
	_done(backdrop)


## Views, crossfades and Christmas move, fade and repaint the parts that are
## already there (#314). None of them builds another one, and none is freed
## when a view stops using it, so the node count can't drift (#356).
func test_views_and_crossfades_never_add_or_free_parts() -> void:
	var backdrop := _still_backdrop("spring", "day")
	for christmas in [false, true]:
		SkyView.christmas = christmas
		for season in SkyClock.SEASONS:
			for time in SkyClock.TIMES:
				# Not instant, so the view crossfades and both slots are in use.
				SkyView.show(season, time)
				backdrop.refresh()
				check_eq(
					backdrop.get_child_count(),
					PARTS_PER_BACKDROP,
					(
						"%s %s%s left the backdrop with another part count"
						% [season, time, " at Christmas" if christmas else ""]
					)
				)
	SkyView.christmas = false
	_done(backdrop)
