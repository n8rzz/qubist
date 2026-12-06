extends RefCounted
## Score feedback on the game screen: the floating "+points" over a clear, the
## combo/streak banner, and the header score counting up to the new total.
##
## Reads the screen's game, stats, tower and header labels through `host`,
## since the game is replaced on every new game. The pop and banner are added
## to `host` and free themselves when their tween ends.

const Palette := preload("res://game/palette.gd")
const ViewMath := preload("res://game/view_math.gd")
const UI := preload("res://game/ui_style.gd")
const PerfCounters := preload("res://game/perf_counters.gd")

const SCORE_POP_COLOR := Color.WHITE
const SCORE_POP_OUTLINE := Palette.SCORE_POP_OUTLINE
const BANNER_FILL := Palette.GOLD
const BANNER_LEDGE := Palette.BANNER_LEDGE
const BANNER_TEXT := Palette.BANNER_TEXT
const SCORE_POP_RISE := 56.0
const SCORE_POP_SECONDS := 0.9
const BANNER_SECONDS := 1.2
## The banner's entrances, cycled so two banners in a row never animate the
## same way (#279).
const BANNER_POP := "pop"
const BANNER_SWING := "swing"
const BANNER_DROP := "drop"
const BANNER_KINDS: Array[String] = [BANNER_POP, BANNER_SWING, BANNER_DROP]
## The banner rests at this tilt, out to BANNER_TILT_MAX on the loudest moves.
const BANNER_TILT := 3.0
const BANNER_TILT_MAX := 7.0
## A combo or streak this high gets the loudest entrance. 2 is the quietest
## move that shows a banner at all.
const BANNER_LOUD_LEVEL := 5
## How far above its resting spot a dropped-in banner starts.
const BANNER_DROP_RISE := 36.0
## How far past its tilt a loud banner shimmies once it lands.
const BANNER_SHIMMY := 3.0
## The score counter counts up to the new total over this long (#25).
const SCORE_TICK_SECONDS := 0.5

## The game screen (game/main.gd).
var host
## The score the header shows; trails game.score while the counter ticks up.
var shown_score := 0
var _tween: Tween
## How many banners this screen has shown; the entrance cycles with it (#279).
var _banner_index := 0


func _init(screen) -> void:
	host = screen


## Counts the header score up to `target`. A new gain mid-tick carries on from
## the number on screen, so the counter never jumps back. Under Reduce Motion
## it shows `target` at once.
func tick_to(target: int) -> void:
	if _tween != null and target != shown_score:
		_tween.kill()
		_tween = null
	if target == shown_score or UI.reduce_motion():
		_set_shown(target)
		return
	_tween = host.create_tween()
	(
		_tween
		. tween_method(
			func(v: float) -> void: _set_shown(roundi(v)),
			float(shown_score),
			float(target),
			SCORE_TICK_SECONDS
		)
		. set_ease(Tween.EASE_OUT)
		. set_trans(Tween.TRANS_CUBIC)
	)


## Stops any tick and shows the current score at once.
func snap() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	_set_shown(host.game.score if host.game != null else 0)


## Updates the header's best score, which stays hidden until a game has
## finished (#118).
func refresh_best() -> void:
	host.best_row.visible = host.stats.has_best()
	host.best_label.text = "BEST %s" % UI.format_number(maxi(host.stats.best_score, shown_score))
	PerfCounters.bump(PerfCounters.LABEL_UPDATES)


## The running count-up, or null. Tests step it by hand.
func tween() -> Tween:
	return _tween


func _set_shown(value: int) -> void:
	shown_score = value
	host.score_label.text = UI.format_number(value)
	PerfCounters.bump(PerfCounters.LABEL_UPDATES)
	refresh_best()


## Floating "+points" over the move, and a combo/streak banner when they apply.
## Only line clears score, so a move that clears nothing shows nothing. Under
## Reduce Motion both fade out where they appear.
func show_gain(result: Dictionary) -> void:
	if int(result.score.total) <= 0:
		return
	var rect: Rect2 = host.viewport_box.get_global_rect()
	var at: Vector2 = (
		rect.position
		+ host.tower.project_point(ViewMath.cells_center(result.cleared, host.config.grid_size))
	)
	var pop := UI.label(
		"+%s" % UI.format_number(int(result.score.total)),
		30,
		SCORE_POP_COLOR,
		HORIZONTAL_ALIGNMENT_CENTER
	)
	pop.add_theme_font_override("font", UI.title_font(700))
	pop.add_theme_color_override("font_outline_color", SCORE_POP_OUTLINE)
	pop.add_theme_constant_override("outline_size", 5)
	host.add_child(pop)
	pop.reset_size()
	pop.position = at - pop.size * 0.5
	var pt := pop.create_tween().set_parallel()
	if not UI.reduce_motion():
		(
			pt
			. tween_property(pop, "position:y", pop.position.y - SCORE_POP_RISE, SCORE_POP_SECONDS)
			. set_ease(Tween.EASE_OUT)
			. set_trans(Tween.TRANS_CUBIC)
		)
	pt.tween_property(pop, "modulate:a", 0.0, SCORE_POP_SECONDS).set_ease(Tween.EASE_IN)
	pt.chain().tween_callback(pop.queue_free)

	var text := banner_text(result)
	if text.is_empty():
		return
	var motion := banner_motion(banner_level(result), _banner_index)
	_banner_index += 1
	var banner := UI.label(text, 24, BANNER_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	banner.add_theme_font_override("font", UI.title_font(700))
	var style := UI.box(BANNER_FILL, 16, Vector2(20, 8))
	style.shadow_color = BANNER_LEDGE
	style.shadow_size = 1
	style.shadow_offset = Vector2(0, 4)
	banner.add_theme_stylebox_override("normal", style)
	host.add_child(banner)
	banner.reset_size()
	banner.position = Vector2(rect.get_center().x - banner.size.x * 0.5, rect.position.y + 56)
	banner.pivot_offset = banner.size * 0.5
	banner.rotation = deg_to_rad(float(motion.tilt))
	var bt := banner.create_tween()
	if not UI.reduce_motion():
		_banner_entrance(banner, bt, motion)
	bt.tween_interval(float(motion.hold))
	bt.tween_property(banner, "modulate:a", 0.0, 0.3)
	bt.tween_callback(banner.queue_free)


## Plays `motion`'s entrance on a banner that already sits in its resting spot
## and tilt. Every kind lands on that same pose, from somewhere else, and a
## loud one shimmies before it settles (#279).
func _banner_entrance(banner: Label, bt: Tween, motion: Dictionary) -> void:
	var tilt := deg_to_rad(float(motion.tilt))
	var seconds := float(motion.seconds)
	bt.set_parallel()
	match String(motion.kind):
		BANNER_DROP:
			var rest := banner.position
			banner.position = rest - Vector2(0.0, BANNER_DROP_RISE)
			banner.scale = Vector2(0.9, 0.9)
			(
				bt
				. tween_property(banner, "position", rest, seconds * 2.4)
				. set_trans(Tween.TRANS_BOUNCE)
				. set_ease(Tween.EASE_OUT)
			)
			_settle(bt.tween_property(banner, "scale", Vector2.ONE, seconds))
		BANNER_SWING:
			banner.scale = Vector2(0.85, 0.85)
			banner.rotation = -tilt * 2.5
			_settle(bt.tween_property(banner, "rotation", tilt, seconds * 2.0))
			_settle(bt.tween_property(banner, "scale", Vector2.ONE, seconds))
		_:
			var from := float(motion.scale)
			banner.scale = Vector2(from, from)
			_settle(bt.tween_property(banner, "scale", Vector2.ONE, seconds))
	bt.set_parallel(false)
	var shimmy := float(motion.shimmy)
	if shimmy > 0.0:
		bt.tween_property(banner, "rotation", tilt + deg_to_rad(shimmy), 0.09)
		bt.tween_property(banner, "rotation", tilt, 0.12).set_trans(Tween.TRANS_SINE)


## How the next banner enters: which entrance, the tilt it rests at, the scale
## a popped one starts from, how long the entrance and the hold take, and how
## far it shimmies. `index` counts the banners shown so far, so the entrance
## cycles and neighbours tilt opposite ways; `level` is the move's combo or
## streak, so a louder move starts smaller, tilts further and holds longer.
static func banner_motion(level: int, index: int) -> Dictionary:
	var loud := clampf(float(level - 2) / float(BANNER_LOUD_LEVEL - 2), 0.0, 1.0)
	var side := 1.0 if index % 2 == 0 else -1.0
	return {
		"kind": BANNER_KINDS[index % BANNER_KINDS.size()],
		"tilt": -side * lerpf(BANNER_TILT, BANNER_TILT_MAX, loud),
		"scale": lerpf(0.7, 0.45, loud),
		"seconds": lerpf(0.18, 0.26, loud),
		"hold": BANNER_SECONDS + 0.5 * loud,
		"shimmy": BANNER_SHIMMY * loud,
	}


## How loud a move's banner should be: its combo, or its streak when it cleared
## lines, whichever is higher.
static func banner_level(result: Dictionary) -> int:
	var level := int(result.score.combo)
	if result.lines.size() > 0:
		level = maxi(level, int(result.score.streak))
	return maxi(level, 1)


static func _settle(t: PropertyTweener) -> PropertyTweener:
	return t.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The banner's words for a move, or "" when there is no combo or streak.
static func banner_text(result: Dictionary) -> String:
	var parts: Array[String] = []
	if int(result.score.combo) > 1:
		parts.append("Combo ×%d" % int(result.score.combo))
	if result.lines.size() > 0 and int(result.score.streak) > 1:
		parts.append("Streak %d" % int(result.score.streak))
	return "  ·  ".join(parts)
