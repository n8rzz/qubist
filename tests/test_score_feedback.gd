extends "res://tests/q_test.gd"

const ScoreFeedback := preload("res://game/score_feedback.gd")


func _result(combo: int, streak: int, lines: int) -> Dictionary:
	var cleared_lines := []
	for i in range(lines):
		cleared_lines.append(i)
	return {"score": {"total": 100, "combo": combo, "streak": streak}, "lines": cleared_lines}


func test_no_banner_for_a_plain_clear() -> void:
	check_eq(ScoreFeedback.banner_text(_result(1, 1, 1)), "")


func test_banner_shows_combo() -> void:
	check_eq(ScoreFeedback.banner_text(_result(3, 1, 3)), "Combo ×3")


func test_banner_shows_streak() -> void:
	check_eq(ScoreFeedback.banner_text(_result(1, 4, 1)), "Streak 4")


func test_banner_shows_combo_and_streak() -> void:
	check_eq(ScoreFeedback.banner_text(_result(2, 5, 2)), "Combo ×2  ·  Streak 5")


func test_no_streak_without_lines() -> void:
	check_eq(ScoreFeedback.banner_text(_result(1, 4, 0)), "")


func test_banner_level_takes_the_louder_of_combo_and_streak() -> void:
	check_eq(ScoreFeedback.banner_level(_result(2, 5, 1)), 5)
	check_eq(ScoreFeedback.banner_level(_result(6, 3, 1)), 6)


func test_banner_level_ignores_the_streak_without_lines() -> void:
	check_eq(ScoreFeedback.banner_level(_result(2, 7, 0)), 2)


func test_banner_entrance_cycles() -> void:
	var kinds := []
	for i in range(ScoreFeedback.BANNER_KINDS.size() + 1):
		kinds.append(ScoreFeedback.banner_motion(2, i).kind)
	check_eq(kinds.slice(0, 3), ScoreFeedback.BANNER_KINDS.duplicate())
	check_eq(kinds[3], kinds[0], "the entrances start over")


func test_banner_tilt_alternates_sides() -> void:
	var first: float = ScoreFeedback.banner_motion(2, 0).tilt
	var second: float = ScoreFeedback.banner_motion(2, 1).tilt
	check(first < 0.0, "the first banner tilts the way it always has")
	check(second == -first, "the next banner tilts the other way, got %f" % second)


func test_a_quiet_banner_keeps_the_old_look() -> void:
	var motion: Dictionary = ScoreFeedback.banner_motion(2, 0)
	check(is_equal_approx(float(motion.tilt), -ScoreFeedback.BANNER_TILT), "tilt")
	check(is_equal_approx(float(motion.hold), ScoreFeedback.BANNER_SECONDS), "hold")
	check(float(motion.shimmy) == 0.0, "a quiet banner does not shimmy")


func test_a_louder_banner_pops_harder() -> void:
	var quiet: Dictionary = ScoreFeedback.banner_motion(2, 0)
	var loud: Dictionary = ScoreFeedback.banner_motion(ScoreFeedback.BANNER_LOUD_LEVEL, 0)
	check(absf(float(loud.tilt)) > absf(float(quiet.tilt)), "a loud banner tilts further")
	check(float(loud.scale) < float(quiet.scale), "a loud banner starts smaller")
	check(float(loud.hold) > float(quiet.hold), "a loud banner holds longer")
	check(float(loud.shimmy) > 0.0, "a loud banner shimmies")


func test_the_loudest_banner_is_capped() -> void:
	var top: Dictionary = ScoreFeedback.banner_motion(ScoreFeedback.BANNER_LOUD_LEVEL, 0)
	var over: Dictionary = ScoreFeedback.banner_motion(ScoreFeedback.BANNER_LOUD_LEVEL * 4, 0)
	check(is_equal_approx(float(over.tilt), float(top.tilt)), "tilt")
	check(is_equal_approx(float(over.hold), float(top.hold)), "hold")
	check(is_equal_approx(float(over.tilt), -ScoreFeedback.BANNER_TILT_MAX), "the tilt is capped")
