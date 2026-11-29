extends "res://tests/q_test.gd"
## The island recolours its tops through their materials, without rebuilding
## the mesh (#317).

const FloatingIsland := preload("res://game/floating_island.gd")
const SkyView := preload("res://game/sky_view.gd")
const SkyClock := preload("res://core/sky_clock.gd")
const PerfCounters := preload("res://game/perf_counters.gd")

const SIZE := Vector3i(6, 6, 12)


func _island() -> FloatingIsland:
	var island := FloatingIsland.new()
	island.setup(SIZE)
	return island


func _reset() -> void:
	SkyView.show("spring", "day", true)
	PerfCounters.enabled = false
	PerfCounters.reset()


## What the shader saw before #317, in linear space: the season's colour in
## the vertices times a TOP_TINT albedo.
func _old_lit(color: Color) -> Color:
	var c := SkyView.island_color(color).srgb_to_linear() * FloatingIsland.TOP_TINT.srgb_to_linear()
	return Color(c, 1.0)


func _new_lit(albedo: Color) -> Color:
	return Color(albedo.srgb_to_linear(), 1.0)


func _close(a: Color, b: Color, tolerance: float) -> bool:
	return (
		absf(a.r - b.r) < tolerance and absf(a.g - b.g) < tolerance and absf(a.b - b.b) < tolerance
	)


func _check_matches_old(island: FloatingIsland, tolerance: float, label: String) -> void:
	var colors := island.top_colors()
	for i in FloatingIsland.TOP_COLORS.size():
		var old := _old_lit(FloatingIsland.TOP_COLORS[i])
		check(
			_close(_new_lit(colors[i]), old, tolerance),
			"%s surface %d: %s, was %s" % [label, i, _new_lit(colors[i]), old]
		)


func test_tops_light_as_before_in_every_view() -> void:
	var island := _island()
	for season in SkyClock.SEASONS:
		for time in SkyClock.TIMES:
			SkyView.show(season, time, true)
			island.paint()
			_check_matches_old(island, 0.0005, "%s %s" % [season, time])
	island.free()
	_reset()


func test_tops_light_as_before_mid_fade() -> void:
	SkyView.show("spring", "day", true)
	var island := _island()
	SkyView.show("winter", "night")
	SkyView._changed_msec = Time.get_ticks_msec() - int(SkyView.CROSSFADE_SECONDS * 500.0)
	check(SkyView.is_fading(), "mid-fade")
	island.paint()
	# The fade runs on the real clock, so allow for a few ms between the two.
	_check_matches_old(island, 0.01, "spring to winter")
	var grass := island.top_colors()[0]
	check(
		not grass.is_equal_approx(
			FloatingIsland.tinted_top(SkyView.season_color("spring", FloatingIsland.TOP_COLORS[0]))
		),
		"grass has left spring"
	)
	island.free()
	_reset()


func test_a_fade_keeps_the_mesh() -> void:
	SkyView.show("spring", "day", true)
	PerfCounters.reset()
	PerfCounters.enabled = true
	var island := _island()
	check_eq(
		int(PerfCounters.take_counts().get(PerfCounters.ISLAND_MESH_REBUILDS, 0)), 1, "built once"
	)
	var mesh := island.tops_mesh()
	check_eq(mesh.get_surface_count(), FloatingIsland.TOP_COLORS.size(), "a surface per colour")
	var spring := island.top_colors()
	SkyView.show("winter", "day")
	SkyView._changed_msec = Time.get_ticks_msec() - int(SkyView.CROSSFADE_SECONDS * 500.0)
	var repaints := [0]
	island.changed.connect(func(): repaints[0] += 1)
	for i in 5:
		island._process(0.016)
	check(repaints[0] >= 5, "repaints every frame of the fade")
	check(island.tops_mesh() == mesh, "the same mesh")
	check(island.top_colors() != spring, "in new colours")
	check_eq(
		int(PerfCounters.take_counts().get(PerfCounters.ISLAND_MESH_REBUILDS, 0)),
		0,
		"no rebuilds while fading"
	)
	island.free()
	_reset()


func test_tops_have_no_vertex_colours() -> void:
	var island := _island()
	var mesh := island.tops_mesh()
	for i in mesh.get_surface_count():
		check(
			not mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR,
			"surface %d takes its colour from the material" % i
		)
	island.free()
	_reset()
