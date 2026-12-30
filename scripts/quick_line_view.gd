class_name QuickLineView
extends Control
## Read-only presentation of the last published Quick Lines tick.

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const BOLD := UiChrome.BOLD
const INK := Color("#100e2b")
const PAPER := Color("#fffaf1")
const GOLD := UiChrome.highlight
const MINT := UiChrome.accent
const PINK := Color("#ff5088")
const FADE := Color("#bfbbd7")
# Hit areas include the space around the visible buttons. Anchor both to the
# safe edges so a wider phone or a taller tablet opens up the middle of the park.
const SCORE := Rect2(12, 0, 120, 94)
const LINE := Rect2(132, 0, 110, 94)
const SOUND := Rect2(892, 0, 100, 94)
const RETRY := Rect2(992, 0, 144, 94)
const HOME := Rect2(1136, 0, 132, 94)
const DUEL := Rect2(12, 568, 140, 140)
const NEXT := Rect2(1120, 568, 148, 140)
const HEADER := Rect2(424, 12, 432, 62)
const GUIDE := Rect2(307, 610, 666, 96)
const BAR := Rect2(347, 650, 586, 11)
const RESULT := Rect2(247, 590, 786, 116)
const FLIGHT := Rect2(340, 650, 600, 52)
const SHADE := Color(INK, 0.84)
# Bridge Run has room for an extra flip before the skater reaches the curb.
# Distances from spawn in cm. The band is coaching only.
const CURB_FROM := 50.0
const CURB_TO := 260.0

var _room := Vector2.ZERO
var trial: BridgeTrial
var _line := false
var _best := 0
var _before := 0
var _street := 0
var _rails := 0
var _new_marks := 0
var _new_board := false
var _previous := -1.0
var _film := 0
var _steering_finger := -1
var _steering_start := Vector2.ZERO
var _thumb := Vector2.ZERO
var _selected := TrickRun.NONE
var _held := false
var _touch := false
var _combo := 0
var _multiplier := 1
var _caption := ""
var _curb_cue := ""
var _where := 0.0
var _on_rail := false
var _air := false
var _go_again := false
var _pad := false
var duel: QuickDuel


func _between_runs() -> bool:
	return trial != null and (not trial.started or trial.finished) and not _held and not _go_again


func _next_index() -> int:
	return (BridgeTrial.COURSES.find(trial.course) + 1) % BridgeTrial.COURSES.size()


# Glyph advances round at each font size. A single proportional estimate
# can still clip the final letter of a long line, especially after adding Mix.
func _label_size(value: String, width: float, font_size: int, font: Font) -> int:
	while font_size > 1 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	return font_size


func _label(value: String, x: float, y: float, width: float, font_size: int, color := PAPER, font := DISPLAY) -> void:
	font_size = _label_size(value, width, font_size, font)
	draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, color)


func _panel(rect: Rect2, color: Color, skew := 14.0) -> void:
	var a := rect.position
	var b := rect.end
	draw_colored_polygon(PackedVector2Array([Vector2(a.x + skew, a.y), Vector2(b.x + skew, a.y),
			Vector2(b.x - skew, b.y), Vector2(a.x - skew, b.y)]), color)


func _fit(bounds: Rect2) -> void:
	scale = Vector2.ONE * minf(bounds.size.x / size.x, bounds.size.y / size.y)
	position = bounds.get_center() - size * scale * 0.5
	_room = (bounds.size / scale - size) * 0.5
	queue_redraw()


func _button_area(rect: Rect2) -> Rect2:
	return Rect2(rect.position + (rect.get_center() - size * 0.5).sign() * _room, rect.size)


func _draw() -> void:
	if trial == null:
		return
	var tint := MINT if _line else GOLD
	if duel != null:
		tint = GOLD if duel.player() == 0 else MINT
	_top_buttons(tint)
	draw_set_transform(Vector2(0, -_room.y))
	_panel(HEADER, SHADE, 7)
	_panel(Rect2(417, HEADER.end.y, HEADER.size.x, 3), tint, 0.5)
	if duel != null:
		_duel_score()
	elif _line:
		_route()
	else:
		_score()
	if _between_runs():
		var warning := UiChrome.save_warning(duel == null and GameSession.progress.save_failed, GameSession.audio.save_failed)
		if warning:
			_panel(Rect2(335, 82, 610, 36), INK, 5)
			_label(warning, 351, 108, 578, 21, GOLD, BOLD)
	draw_set_transform(Vector2(0, _room.y))
	if trial.finished:
		if duel != null:
			_pass()
		else:
			_results()
	else:
		_controls(tint)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if _between_runs() and duel == null:
		_next_button()
		_duel_button()
	if _steering_finger != -1 and not _between_runs():
		var margin := Vector2.ONE * 60 - _room
		var center := _steering_start.clamp(margin, size - margin)
		TouchControls.Pad.draw_steering_hint(self, center, _thumb, MINT if _air else PAPER)


func _top_button(hit: Rect2, title: String, width: float, bg := SHADE, ink := PAPER) -> void:
	var c := _button_area(hit).get_center() - Vector2(0, 7)
	_panel(Rect2(c.x - width * 0.5, c.y - 26, width, 52), bg, 5)
	_label(title, c.x - width * 0.5 + 6, c.y + 10, width - 12, 24, ink)


func _top_buttons(tint: Color) -> void:
	var action := "LB  RETRY" if _pad else ("RETRY" if _touch else "R  RETRY")
	if duel != null:
		_top_button(SCORE.merge(LINE), "DUEL   /   %d OF %d" % [duel.attempt(), QuickDuel.TRIES], 210, tint, INK)
		action = ("DOWN  SOLO" if _pad else ("SOLO" if _touch else "P  SOLO")) if _between_runs() else ""
	else:
		_top_button(SCORE, "SCORE", 114, SHADE if _line else GOLD, PAPER if _line else INK)
		_top_button(LINE, "LINE", 104, MINT if _line else SHADE, INK if _line else PAPER)
	if action:
		_top_button(RETRY, action, 124)
	_top_button(HOME, "HOME", 112)
	var c := _button_area(SOUND).get_center() - Vector2(0, 7)
	_panel(Rect2(c.x - 39, c.y - 26, 78, 52), SHADE, 5)
	draw_rect(Rect2(c + Vector2(-12, -5), Vector2(8, 10)), PAPER)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-7,-5), c + Vector2(2,-13),
			c + Vector2(2,13), c + Vector2(-7,5)]), PAPER)
	if GameSession.audio.muted:
		draw_line(c+Vector2(-13,14), c+Vector2(16,-14), PINK, 4, true)
	else:
		for r in [10, 16]:
			draw_arc(c, r, -0.72, 0.72, 14, PAPER, 2.5, true)


func _next_button() -> void:
	var c := _button_area(NEXT).get_center()
	_panel(Rect2(c - Vector2(66, 42), Vector2(132, 84)), SHADE, 6)
	var key := "UP " if _pad else ("" if _touch else "C ")
	_label(key + "NEXT", c.x - 60, c.y - 6, 120, 21, MINT)
	_label(BridgeTrial.TITLES[_next_index()].to_upper(), c.x - 61, c.y + 24, 122, 23)


func _score_pair(left: String, value: String, right: String, other: String, better := false) -> void:
	_label(left, 439, 33, 190, 17, GOLD, BOLD)
	_label(value, 439, 66, 190, 30, MINT if better else PAPER)
	draw_line(Vector2(644,22), Vector2(635,65), Color("#756e94"), 2)
	_label(right, 652, 33, 188, 17, FADE, BOLD)
	_label(other, 652, 66, 188, 30, MINT if better else PAPER)


func _score() -> void:
	if not trial.started:
		if trial.course == BridgeTrial.SPLIT:
			_score_pair("STREET BEST", str(_street) if _street else "—", "BOTH RAILS", str(_rails) if _rails else "—")
			return
		var course := "PIER RELAY" if trial.course == BridgeTrial.RELAY else "BRIDGE RUN"
		var goal := "3 RAILS" if trial.course == BridgeTrial.RELAY else "CURB + RAIL"
		_score_pair(course, goal, "YOUR BEST", str(_best) if _best else "—")
		return
	var target := _before
	var right := "YOUR BEST"
	if trial.course == BridgeTrial.SPLIT:
		var position_x := trial.last_jump if _air and trial.last_jump >= 0.0 else _where
		var street := bool(trial.marks & BridgeTrial.STREET) if trial.finished else trial.split_choice() and position_x < trial.end - BridgeTrial.WINDOW
		if street:
			right = "STREET BEST"
			target = _street
		elif (trial.finished and trial.marks & BridgeTrial.BOTH) or not trial.finished:
			right = "BOTH RAILS"
			target = _rails
	var better := _combo > target and target > 0
	var status := ("MIX   /   ×%d" if trial.mixed else "LIVE COMBO   ×%d") % _multiplier
	var value := str(target) if target else "—"
	if better and trial.caught:
		status = "LAND FOR A RECORD"
	if trial.finished:
		status = "NEW BEST" if trial.bank > target else ("LANDED" if trial.bank else "NO SCORE")
		if trial.bank and trial.mixed:
			status += "   /   MIX ×%d" % _multiplier
		if trial.bank and target:
			right = "VS " + right.trim_prefix("YOUR ")
			value = "%+d" % (trial.bank - target)
		elif trial.bank:
			right = "IN THE LINE"
			value = "1 MOVE" if trial.names.size() == 1 else "%d MOVES" % trial.names.size()
	_score_pair(status, str(_combo), right, value, better)


func _route() -> void:
	var title: String = BridgeTrial.TITLES[BridgeTrial.COURSES.find(trial.course)].to_upper()
	_label(title + "   /   LINE", 444, 33, 392, 17, MINT, BOLD)
	var labels := QuickLineTips.stamps(trial.course)
	for i in 3:
		var stamp := 1 << i
		var color := MINT if _film & stamp else PAPER
		var x := 451 + 130 * i
		var hit := trial.finished and trial.marks & stamp
		draw_circle(Vector2(x + 13, 53), 9, GOLD if hit else color, bool(_film & stamp), -1 if _film & stamp else 2, true)
		if _film & stamp:
			_label("✓", x + 4, 58, 18, 14, INK, BOLD)
		_label(labels[i], x + 27, 64, 90, 23, GOLD if hit else color)


func _show_curb() -> bool:
	return trial.course == BridgeTrial.COURSE and (not _line or duel != null) \
			and (_best >= ParkProgress.BRIDGE_TARGET or _film == BridgeTrial.ALL)


func _controls(tint: Color) -> void:
	if not trial.started or _on_rail or trial.takeoff < 0:
		_panel(GUIDE, SHADE, 10)
	if not trial.started and duel != null:
		_duel_ready(tint)
		return
	if not trial.started:
		_ready_prompt(tint)
		return
	if _on_rail:
		_rail_prompt()
		return
	if trial.takeoff < 0:
		_approach()
		return
	var heading := "STICK THE LANDING"
	if not trial.caught:
		heading = "JUMP TO THE RAIL"
		if trial.course == BridgeTrial.COURSE and trial.takeoff <= trial.start + CURB_TO:
			heading = "ONTO THE CURB" if _held else "HOLD AGAIN FOR THE RAIL"
		elif trial.course != BridgeTrial.COURSE and not _held:
			heading = "HOLD AGAIN FOR THE NEXT JUMP"
	elif trial.has_next_rail() and trial.last_jump >= trial.end - BridgeTrial.WINDOW:
		heading = "READY FOR RAIL %d" % (trial.rail_number + 1) if _held else "NEXT RAIL   /   HOLD AGAIN"
	# There is no timing choice in the air. Keep the landing visible.
	_panel(FLIGHT, SHADE, 6)
	if _caption.is_empty():
		_label(heading, 355, 686, 570, 26, tint)
	else:
		_label(heading, 355, 686, 268, 24, tint)
		var moves := _caption.split("  +  ")
		_label(" + ".join(moves.slice(-2)), 635, 685, 285, 22)


# Riding straight onto the curb keeps the initial charge. An extra
# jump spends it, so the next takeoff needs a fresh hold.
func _gold_ready(approach: bool) -> bool:
	if approach:
		return _curb_cue.is_empty() and (not trial.started or trial.charged)
	return trial.charged or not trial.has_next_rail()


func _approach() -> void:
	var prompt := "HOLD FOR GOLD"
	var sub := _caption if _caption else "Curb ahead"
	var color := PAPER
	if not _caption and _previous >= trial.start and _previous <= trial.edge:
		sub = "Pink marks your last jump"
	if _where >= trial.edge:
		prompt = "PAST THE EDGE"
	elif _curb_cue:
		prompt = _curb_cue
		sub = "Line up with the yellow curb"
	elif not _held and trial.last_jump < 0:
		prompt = "HOLD ON THE RIGHT" if _touch else ("HOLD A" if _pad else "HOLD SPACE")
		if GameSession.using_trackpad:
			prompt = "HOLD THE TRACKPAD"
		sub = "Lift or swipe in gold" if _touch or GameSession.using_trackpad else "Release in gold to jump"
	elif not _gold_ready(true):
		prompt = "CHARGING" if _held else "HOLD AGAIN"
		sub = "Hold until gold lights up"
	elif _where >= trial.edge - BridgeTrial.WINDOW:
		prompt = "LIFT NOW" if _touch or GameSession.using_trackpad else "RELEASE NOW"
		color = GOLD
	elif _show_curb() and _where <= trial.start + CURB_TO:
		prompt = "EXTRA FLIP IN MINT"
		if _where >= trial.start + CURB_FROM:
			prompt = "FLIP ONTO THE CURB"
			color = MINT
		sub = "Or hold for gold to ride onto the curb"
	if _selected != TrickRun.NONE:
		sub += "   /   " + TrickRun.NAMES[_selected]
	_label(prompt, 326, 642, 628, 28, color)
	_meter(true)
	_label(sub, 324, 693, 632, 22, MINT, BOLD)


func _ready_prompt(tint: Color) -> void:
	var heading := "BEAT YOUR BEST COMBO" if _best else "LINK THE CURB AND RAIL"
	if trial.course == BridgeTrial.SPLIT:
		heading = "NEON SPLIT   /   ONE RAIL OR TWO?"
	elif trial.course == BridgeTrial.RELAY:
		heading = "PIER RELAY   /   LINK THREE RAILS"
	if _line:
		heading = QuickLineTips.task(trial.course, _film)
	_label(heading, 326, 642, 628, 28, tint)
	_meter(true)
	var help := "Steer on the left. Hold on the right. Lift or swipe in gold." if _touch else "Steer with WASD. Hold Space. Release in gold."
	if _pad:
		help = "Steer with the left stick. Release A or X in gold."
	elif GameSession.using_trackpad:
		help = "WASD to steer. Hold the trackpad. Lift or swipe in gold."
	if trial.course == BridgeTrial.SPLIT:
		help = "First jump in gold. Then flip in mint or wait for gold."
	elif trial.course == BridgeTrial.RELAY:
		help = "Hold on each rail. Release in gold to keep going."
	elif _show_curb():
		help = "Extra flip in mint onto the curb. Jump in gold to the rail."
	elif _previous >= trial.start and _previous <= trial.edge:
		help = "Pink marks your last jump. Hold and release in gold."
	_label(help, 324, 693, 632, 22, PAPER, BOLD)


func _rail_prompt() -> void:
	var prompt := "HOLD AGAIN"
	var hint := "Release in gold to reach the next rail."
	var remaining := trial.end - _where
	var tint := PAPER
	if not trial.has_next_rail():
		prompt = "FLIP OUT" if _held else "RIDE IT OUT  /  ADD A FLIP"
		var swipe := _touch or GameSession.using_trackpad
		hint = "Swipe up before the rail ends" if swipe else ("Hold Y and release before the rail ends" if _pad else "Hold 2 and release before the rail ends")
		if trial.first_flip != TrickRun.NONE and not trial.mixed and (not _line or duel != null):
			hint = QuickLineTips.mix(trial.first_flip, swipe, _pad)
	elif _held:
		if not trial.charged:
			prompt = "CHARGING"
		elif remaining <= BridgeTrial.WINDOW:
			prompt = "LIFT NOW" if _touch or GameSession.using_trackpad else "RELEASE NOW"
			tint = GOLD
		else:
			prompt = "HOLD FOR GOLD"
	if trial.split_choice():
		hint = "Mint  /  Flip to street       Gold  /  Catch both rails"
		if trial.charged and remaining >= BridgeTrial.STREET_NEAR and remaining <= BridgeTrial.STREET_FAR:
			prompt = "FLIP NOW FOR STREET"
			tint = MINT
	elif trial.course == BridgeTrial.RELAY and trial.has_next_rail():
		prompt = "RAIL %d OF 3   /   " % trial.rail_number + prompt
	if _selected != TrickRun.NONE:
		prompt += "   /   " + TrickRun.NAMES[_selected].to_upper()
	_label(prompt, 326, 642, 628, 28, tint)
	_meter(false)
	_label(hint, 324, 693, 632, 22, PAPER, BOLD)


func _meter(approach: bool) -> void:
	var lo := trial.start if approach else trial.rail_start
	var hi := trial.edge if approach else trial.end
	var span := hi - lo
	var band := BridgeTrial.WINDOW if approach or trial.has_next_rail() else BridgeTrial.EXIT_WINDOW
	var progress := clampf((_where - lo) / span, 0.0, 1.0)
	var x := BAR.position.x + progress * BAR.size.x
	var scale_x := BAR.size.x / span
	var ready := _gold_ready(approach)
	draw_rect(BAR, Color("#4b4671"))
	draw_rect(Rect2(BAR.position, Vector2(progress * BAR.size.x, BAR.size.y)), Color("#948adc"))
	draw_rect(Rect2(BAR.end.x - scale_x * band, BAR.position.y, scale_x * band, BAR.size.y), GOLD if ready else GOLD.darkened(0.58))
	if approach and _show_curb():
		var start := BAR.position.x + CURB_FROM * scale_x
		draw_rect(Rect2(start, BAR.position.y, (CURB_TO - CURB_FROM) * scale_x, BAR.size.y), MINT)
	if not approach and trial.split_choice():
		var start := BAR.end.x - BridgeTrial.STREET_FAR * scale_x
		var finish := BAR.end.x - BridgeTrial.STREET_NEAR * scale_x
		draw_rect(Rect2(start, BAR.position.y, finish - start, BAR.size.y), MINT if ready else MINT.darkened(0.58))
		for notch in [start, finish]:
			draw_line(Vector2(notch, BAR.position.y - 4), Vector2(notch, BAR.end.y + 4), INK, 4)
	if approach and _previous >= lo and _previous <= hi:
		var last := BAR.position.x + (_previous - lo) * scale_x
		draw_line(Vector2(last, BAR.position.y - 4), Vector2(last, BAR.end.y + 5), PINK, 5)
	draw_line(Vector2(x, BAR.position.y - 6), Vector2(x, BAR.end.y + 6), PAPER, 7)


# Use the exact record the player was chasing before this attempt.
func _result_target() -> int:
	if trial.course == BridgeTrial.SPLIT:
		if trial.marks & BridgeTrial.STREET:
			return _street
		if trial.marks & BridgeTrial.BOTH:
			return _rails
	return _before


func _hold_prompt() -> String:
	if GameSession.using_trackpad:
		return "HOLD THE TRACKPAD"
	return "HOLD A, X OR Y" if _pad else ("HOLD ON THE RIGHT" if _touch else "HOLD SPACE OR 1–8")


func _results() -> void:
	var heading := QuickLineTips.outcome(trial)
	var color := MINT if trial.marks else (PAPER if trial.bank else PINK)
	var hint := QuickLineTips.hint(trial, _touch, _pad, _line, _film, GameSession.using_trackpad)
	if _new_board and not GameSession.progress.save_failed:
		var design: int = BoardGraphics.PRIZES[trial.course]
		hint = "New board!   %s   /   My Skater → Boards" % BoardGraphics.NAMES[design]
	if _line:
		if _new_marks:
			heading = "NEW MARK   /   " + heading if _film != BridgeTrial.ALL else "ALL THREE MARKS"
	elif trial.bank:
		var target := _result_target()
		var label := "BEST"
		if trial.course == BridgeTrial.SPLIT:
			if trial.marks & BridgeTrial.STREET:
				label = "STREET BEST"
			elif trial.marks & BridgeTrial.BOTH:
				label = "TWO-RAIL BEST"
		if trial.bank > target:
			heading = "NEW %s    /    %d" % [label, trial.bank]
		elif trial.bank == target:
			heading = "TIED YOUR " + label
		else:
			heading = "%d TO BEAT YOUR %s" % [target + 1 - trial.bank, label]
	_summary(heading, color, _hold_prompt() + " TO GO AGAIN",
			_caption if trial.bank else QuickLineTips.miss_detail(trial), hint)


func _summary(heading: String, color: Color, action: String, detail: String, tip: String) -> void:
	_panel(RESULT, Color(INK, 0.9), 12)
	_label(heading, 266, 633, 436, 35, color)
	draw_line(Vector2(719, 604), Vector2(714, 635), FADE, 1.5)
	_label(action, 734, 629, 273, 23)
	_label(detail, 267, 664, 746, 21, PAPER, BOLD)
	_label(tip, 267, 693, 746, 21, GOLD, BOLD)


func _duel_button() -> void:
	var c := _button_area(DUEL).get_center()
	_panel(Rect2(c - Vector2(55, 42), Vector2(110, 84)), SHADE, 6)
	var key := "DOWN " if _pad else ("" if _touch else "P ")
	_label(key + "2P", c.x - 47, c.y - 5, 94, 22, GOLD)
	_label("DUEL", c.x - 47, c.y + 27, 94, 27)


func _duel_ready(tint: Color) -> void:
	_label("PLAYER %d   /   BEST LINE WINS" % (duel.player() + 1), 326, 642, 628, 28, tint)
	_meter(true)
	var help := "Three tries each. Hold on the right. Lift in gold." if _touch else "Three tries each. Hold Space. Release in gold."
	if _pad:
		help = "Three tries each. Hold A or X. Release in gold."
	elif GameSession.using_trackpad:
		help = "Three tries each. Hold the trackpad. Lift in gold."
	_label(help, 324, 693, 632, 22, PAPER, BOLD)


func _duel_score() -> void:
	if not trial.started or trial.finished:
		_score_pair("PLAYER 1", str(duel.best[0]), "PLAYER 2", str(duel.best[1]))
		return
	var other := 1 - duel.player()
	var target := duel.best[other]
	var label := "P%d   /   LIVE   ×%d" % [duel.player() + 1, _multiplier]
	if trial.caught and target > 0 and _combo > target and duel.best[duel.player()] <= target:
		label = "LAND TO LEAD"
	_score_pair(label, str(_combo), "P%d   /   BEST" % (other + 1), str(target), _combo > target)


func _pass() -> void:
	var player := duel.player()
	var tint := GOLD if player == 0 else MINT
	var heading := "PASS TO PLAYER %d" % (player + 1)
	var detail := "Player %d landed %d" % [2 - player, trial.bank] if trial.bank else "Player %d missed" % (2 - player)
	var target := duel.best[1 - player]
	var challenge := "Set the score to beat" if not target else "Beat %d to lead" % target
	if duel.best[player] > target:
		challenge = "You lead by %d" % (duel.best[player] - target)
	var tip := _caption
	if trial.bank and trial.mixed:
		tip = "MIX ×%d   /   " % _multiplier + tip.replace("  +  ", " + ")
	if not trial.caught or not trial.bank:
		tip = QuickLineTips.hint(trial, _touch, _pad, false, 0, GameSession.using_trackpad)
	var action := "NEXT RUN"
	if duel.finished():
		var winner := duel.winner()
		if winner >= 0:
			heading = "PLAYER %d WINS" % (winner + 1)
			tint = GOLD if winner == 0 else MINT
			challenge = "Won by %d" % absi(duel.best[0] - duel.best[1])
		else:
			heading = "TIE GAME"
			challenge = "Even scores" if target else "No scores"
		detail = "%d   vs   %d" % [duel.best[0], duel.best[1]]
		tip = "Player %d starts the rematch" % (2 - duel.lead)
		action = "REMATCH"
	_summary(heading, tint, _hold_prompt() + " FOR " + action, detail + "   /   " + challenge, tip)
