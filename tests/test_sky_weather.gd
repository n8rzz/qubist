extends "res://tests/q_test.gd"
## The weather's cached particles and shapes (#314) draw what they did before.

const SkyWeather := preload("res://game/sky_weather.gd")
const DrawUtil := preload("res://game/draw_util.gd")


func test_salts_follow_the_falling_order() -> void:
	check_eq(SkyWeather.SALTS.keys(), SkyWeather.FALLING.keys(), "a salt for every kind")
	for kind in SkyWeather.FALLING:
		check_eq(
			SkyWeather.SALTS[kind],
			17 * (SkyWeather.FALLING.keys().find(kind) + 1),
			"%s keeps its salt" % kind
		)


## falling_at() as it was before #314, working everything out each call.
func _falling_before(kind: String, i: int, seconds: float) -> Array:
	var spec: Array = SkyWeather.FALLING[kind]
	var salt := 17 * (SkyWeather.FALLING.keys().find(kind) + 1)
	var duration := lerpf(spec[4].x, spec[4].y, DrawUtil.rand(i + salt, 1))
	var p := fposmod(seconds / duration + DrawUtil.rand(i + salt, 2), 1.0)
	var drift := lerpf(spec[2].x, spec[2].y, DrawUtil.rand(i + salt, 3))
	var turn := deg_to_rad(lerpf(spec[3].x, spec[3].y, DrawUtil.rand(i + salt, 4)))
	var x := 380.0 * DrawUtil.rand(i + salt, 5) + drift * p
	return [Vector2(x, -40.0 + 680.0 * p), turn * p, p]


func test_particles_fall_where_they_did() -> void:
	for kind in SkyWeather.FALLING:
		for i in int(SkyWeather.FALLING[kind][0]):
			for seconds in [0.0, 3.7, 61.2, 1234.5]:
				var now := SkyWeather.falling_at(kind, i, seconds)
				var before := _falling_before(kind, i, seconds)
				check(now.position.is_equal_approx(before[0]), "%s %d at %s" % [kind, i, seconds])
				check(is_equal_approx(now.turn, before[1]), "%s %d turn" % [kind, i])
				check(is_equal_approx(now.progress, before[2]), "%s %d progress" % [kind, i])


func test_blobs_keep_their_shape() -> void:
	for point in [0.0, 1.0]:
		var radii := Vector2(5, 3.5)
		var outline := SkyWeather.blob(radii, point)
		check_eq(outline.size(), 16, "16 points")
		for s in 16:
			var a := s * TAU / 16.0
			var v := Vector2(cos(a) * radii.x, sin(a) * radii.y)
			v.y *= lerpf(1.0, absf(cos(a)) * 0.4 + 0.6 * absf(sin(a)), point)
			check(outline[s].is_equal_approx(v), "point %d of blob %s" % [s, point])
