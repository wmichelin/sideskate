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
const SCORE := Rect2(26, 19, 144, 86)
const LINE := Rect2(170, 19, 125, 86)
const RETRY := Rect2(962, 19, 144, 86)
const SOUND := Rect2(861, 19, 88, 86)
const HOME := Rect2(1119, 19, 136, 86)
const SPIN := Rect2(27, 514, 126, 132)
const NEXT := Rect2(1121, 514, 136, 132)
const BAR := Rect2(276, 577, 728, 15)
# Bridge Run has room for an extra flip before the skater reaches the curb.
# Distances from spawn in cm. The band is coaching only.
const CURB_FROM := 50.0
const CURB_TO := 260.0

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
var _spin_finger := -1
var _selected := TrickRun.NONE
var _held := false
var _touch := false
var _combo := 0
var _multiplier := 1
var _caption := ""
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


func _label(value: String, x: float, y: float, width: float, font_size: int, color := PAPER, font := DISPLAY) -> void:
	var w := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if w > width:
		font_size = floori(font_size * width / w)
	draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, color)


func _panel(rect: Rect2, color: Color, skew := 14.0) -> void:
	var a := rect.position
	var b := rect.end
	draw_colored_polygon(PackedVector2Array([Vector2(a.x + skew, a.y), Vector2(b.x + skew, a.y),
			Vector2(b.x - skew, b.y), Vector2(a.x - skew, b.y)]), color)


func _draw() -> void:
	if trial == null:
		return
	var tint := MINT if _line else GOLD
	var action := "LB  RETRY" if _pad else ("RETRY" if _touch else "R  RETRY")
	if duel != null:
		tint = GOLD if duel.player() == 0 else MINT
		_panel(Rect2(26, 19, 269, 86), tint, 7)
		_label("DUEL   /   %d OF %d" % [duel.attempt(), QuickDuel.TRIES], 30, 76, 260, 32, INK)
		action = ("DOWN  SOLO" if _pad else ("SOLO" if _touch else "P  SOLO")) if _between_runs() else ""
	else:
		_panel(SCORE, INK if _line else GOLD, 7)
		_panel(LINE, MINT if _line else INK, 7)
		_label("SCORE", 26, 76, 144, 32, PAPER if _line else INK)
		_label("LINE", 170, 76, 125, 32, INK if _line else PAPER)
	if action:
		_panel(RETRY, INK, 7)
		_label(action, 971, 76, 126, 29)
	_panel(HOME, INK, 7)
	_label("HOME", 1127, 76, 120, 29)
	_panel(SOUND, INK, 7)
	var c := SOUND.get_center()
	draw_rect(Rect2(c + Vector2(-15, -7), Vector2(10, 14)), PAPER)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-9,-6), c + Vector2(3,-17),
			c + Vector2(3,17), c + Vector2(-9,6)]), PAPER)
	if GameSession.audio.muted:
		draw_line(c+Vector2(-17,18), c+Vector2(20,-18), PINK, 5, true)
	else:
		for r in [14, 21]:
			draw_arc(c, r, -0.72, 0.72, 14, PAPER, 3, true)
	draw_set_transform(Vector2(59, 0), 0.0, Vector2(0.80, 1.0))
	_panel(Rect2(322, 18, 638, 90), Color(INK, 0.96))
	_panel(Rect2(309, 108, 637, 5), tint, 0.9)
	if duel != null:
		_duel_score()
	elif _line:
		_route()
	else:
		_score()
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if _between_runs():
		var warning := UiChrome.save_warning(duel == null and GameSession.progress.save_failed, GameSession.audio.save_failed)
		if warning:
			_panel(Rect2(335, 121, 610, 43), INK, 7)
			_label(warning, 351, 151, 578, 22, GOLD, BOLD)
		if duel == null:
			_next_button()
			_duel_button()
	if trial.finished and duel != null:
		_pass()
	elif trial.finished:
		_results()
	else:
		_controls(tint)
		if _touch and trial.started:
			var spinning := _spin_finger != -1
			_panel(SPIN, MINT if spinning else INK, 8)
			var color := INK if spinning else PAPER
			draw_arc(Vector2(90, 560), 23, -2.0, 2.6, 24, color, 5, true)
			draw_colored_polygon(PackedVector2Array([Vector2(56, 561), Vector2(65, 584), Vector2(83, 566)]), color)
			_label("SPIN", 38, 624, 103, 30, color)


func _next_button() -> void:
	var index := _next_index()
	_panel(NEXT, Color(INK, 0.96), 8)
	var key := "UP " if _pad else ("" if _touch else "C ")
	_label(key + "NEXT", 1122, 551, 135, 24, MINT)
	_label(BridgeTrial.TITLES[index].to_upper(), 1128, 591, 118, 26)
	for i in 3:
		var a := Vector2(1156 + 28 * i, 606)
		draw_line(a, a + Vector2(-6, 21), MINT if i == index else Color("#676285"), 11, true)


func _score_pair(left: String, value: String, right: String, other: String, better := false) -> void:
	_label(left, 354, 46, 260, 18, GOLD, BOLD)
	_label(value, 354, 92, 260, 41, MINT if better else PAPER)
	draw_line(Vector2(633,35), Vector2(625,90), Color("#555179"), 2)
	_label(right, 650, 46, 275, 18, FADE, BOLD)
	_label(other, 650, 92, 275, 41, MINT if better else PAPER)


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
	_label(title + "   /   LINE", 350, 45, 580, 18, MINT, BOLD)
	var labels := QuickLineTips.stamps(trial.course)
	for i in 3:
		var stamp := 1 << i
		var color := MINT if _film & stamp else PAPER
		var x := 356 + 190 * i
		var hit := trial.finished and trial.marks & stamp
		draw_circle(Vector2(x+18, 78), 11, GOLD if hit else color, bool(_film & stamp), -1 if _film & stamp else 2, true)
		if _film & stamp:
			_label("✓", x+8, 84, 20, 16, INK, BOLD)
		_label(labels[i], x + 36, 90, 120, 29, GOLD if hit else color)


func _show_curb() -> bool:
	return trial.course == BridgeTrial.COURSE and (not _line or duel != null) \
			and (_best >= ParkProgress.BRIDGE_TARGET or _film == BridgeTrial.ALL)


func _controls(tint: Color) -> void:
	_panel(Rect2(188, 506, 904, 164), Color(INK,0.95), 22)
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
	_label(heading, 230, 562, 820, 40, tint)
	_label(_caption, 224, 630, 832, 30)


# Riding straight onto the curb keeps the initial charge. An extra
# jump spends it, so the next takeoff needs a fresh hold.
func _gold_ready(approach: bool) -> bool:
	return trial.charged or (trial.last_jump < 0.0 if approach else not trial.has_next_rail())


func _approach() -> void:
	var prompt := "HOLD FOR GOLD"
	var sub := _caption if _caption else "Curb ahead"
	var color := PAPER
	if not _caption and _previous >= trial.start and _previous <= trial.edge:
		sub = "Pink marks your last jump"
	if _where >= trial.edge:
		prompt = "PAST THE EDGE"
	elif not _gold_ready(true):
		prompt = "CHARGING" if _held else "HOLD AGAIN"
		sub = "Hold until gold lights up"
	elif _where >= trial.edge - BridgeTrial.WINDOW:
		prompt = "LIFT NOW" if _touch else "RELEASE NOW"
		color = GOLD
	elif _show_curb() and _where <= trial.start + CURB_TO:
		prompt = "EXTRA FLIP IN MINT"
		if _where >= trial.start + CURB_FROM:
			prompt = "FLIP ONTO THE CURB"
			color = MINT
		sub = "Or hold for gold to ride onto the curb"
	if _selected != TrickRun.NONE:
		sub += "   /   " + TrickRun.NAMES[_selected]
	_label(prompt, 230, 557, 820, 39, color)
	_meter(true)
	_label(sub, 220, 642, 840, 25, MINT, BOLD)


func _ready_prompt(tint: Color) -> void:
	var heading := "BEAT YOUR BEST COMBO" if _best else "LINK THE CURB AND RAIL"
	if trial.course == BridgeTrial.SPLIT:
		heading = "NEON SPLIT   /   ONE RAIL OR TWO?"
	elif trial.course == BridgeTrial.RELAY:
		heading = "PIER RELAY   /   LINK THREE RAILS"
	if _line:
		heading = QuickLineTips.task(trial.course, _film)
	_label(heading, 236, 557, 810, 38, tint)
	_meter(true)
	var help := "Hold to roll. Lift in gold. Swipe up to flip." if _touch else "Hold Space or click. Release in gold. Try 1 to kickflip."
	if _pad:
		help = "Hold A or X. Release in gold. RB changes goals."
	if trial.course == BridgeTrial.SPLIT:
		help = "First jump in gold. Then flip in mint or wait for gold."
	elif trial.course == BridgeTrial.RELAY:
		help = "Hold on each rail. Release in gold to keep going."
	elif _show_curb():
		help = "Extra flip in mint onto the curb. Jump in gold to the rail."
	elif _previous >= trial.start and _previous <= trial.edge:
		help = "Pink marks your last jump. Hold and release in gold."
	_label(help, 216, 643, 848, 24, PAPER, BOLD)


func _rail_prompt() -> void:
	var prompt := "HOLD AGAIN"
	var hint := "Release in gold to reach the next rail."
	var remaining := trial.end - _where
	var tint := PAPER
	if not trial.has_next_rail():
		prompt = "FLIP OUT" if _held else "RIDE IT OUT  /  ADD A FLIP"
		hint = "Swipe up before the rail ends" if _touch else ("Hold Y and release before the rail ends" if _pad else "Hold 2 and release before the rail ends")
		if trial.first_flip != TrickRun.NONE and not trial.mixed and (not _line or duel != null):
			hint = QuickLineTips.mix(trial.first_flip, _touch, _pad)
	elif _held:
		if not trial.charged:
			prompt = "CHARGING"
		elif remaining <= BridgeTrial.WINDOW:
			prompt = "LIFT NOW" if _touch else "RELEASE NOW"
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
	_label(prompt, 230, 557, 820, 38, tint)
	_meter(false)
	_label(hint, 220, 642, 840, 24, PAPER, BOLD)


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


func _results() -> void:
	var heading := QuickLineTips.outcome(trial)
	var color := MINT if trial.marks else (PAPER if trial.bank else PINK)
	var hint := QuickLineTips.hint(trial, _touch, _pad, _line, _film)
	if _new_board and not GameSession.progress.save_failed:
		var design: int = BoardGraphics.PRIZES[trial.course]
		hint = "New board!   %s   /   My Skater → Boards" % BoardGraphics.NAMES[design]
	if _line:
		if _new_marks:
			heading = "NEW MARK   /   " + heading if _film != BridgeTrial.ALL else "ALL THREE MARKS"
	elif trial.bank:
		var target := _before
		var label := "BEST"
		if trial.course == BridgeTrial.SPLIT:
			if trial.marks & BridgeTrial.STREET:
				target = _street
				label = "STREET BEST"
			elif trial.marks & BridgeTrial.BOTH:
				target = _rails
				label = "TWO-RAIL BEST"
		if trial.bank > target:
			heading = "NEW %s    /    %d" % [label, trial.bank]
		elif trial.bank == target:
			heading = "TIED YOUR " + label
		else:
			heading = "%d TO BEAT YOUR %s" % [target + 1 - trial.bank, label]
	_panel(Rect2(176, 456, 928, 226), Color(INK,0.96), 28)
	_label(heading, 236, 518, 808, 51, color)
	_label(_caption if trial.bank else QuickLineTips.miss_detail(trial), 215, 558, 850, 23, PAPER, BOLD)
	_label(hint, 212, 602, 856, 24, GOLD, BOLD)
	_label("HOLD A, X OR Y TO GO AGAIN" if _pad else ("HOLD TO GO AGAIN" if _touch else "HOLD SPACE OR 1–8 TO GO AGAIN"), 212, 657, 856, 29, PAPER)


func _duel_button() -> void:
	_panel(SPIN, Color(INK, 0.96), 8)
	var key := "DOWN " if _pad else ("" if _touch else "P ")
	_label(key + "2P", 34, 556, 118, 27, GOLD)
	_label("DUEL", 33, 599, 114, 36)
	draw_line(Vector2(58, 612), Vector2(52, 630), GOLD, 12, true)
	draw_line(Vector2(113, 612), Vector2(107, 630), MINT, 12, true)
	_label("VS", 70, 628, 30, 17)


func _duel_ready(tint: Color) -> void:
	_label("PLAYER %d   /   BEST LINE WINS" % (duel.player() + 1), 230, 557, 820, 38, tint)
	_meter(true)
	var help := "Three tries each. Hold to roll. Lift in gold." if _touch else "Three tries each. Hold Space. Release in gold."
	if _pad:
		help = "Three tries each. Hold A or X. Release in gold."
	_label(help, 216, 643, 848, 24, PAPER, BOLD)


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
	_panel(Rect2(176, 456, 928, 226), Color(INK, 0.96), 28)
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
		tip = "MIX ×%d   /   " % _multiplier + tip
	if not trial.caught or not trial.bank:
		tip = QuickLineTips.hint(trial, _touch, _pad, false, 0)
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
	_label(heading, 235, 513, 810, 49, tint)
	_label(detail + "     /     " + challenge, 210, 556, 860, 25, PAPER, BOLD)
	_label(tip, 216, 602, 848, 23, tint, BOLD)
	var hold := "HOLD A, X OR Y" if _pad else ("HOLD" if _touch else "HOLD SPACE OR 1–8")
	_label(hold + " FOR " + action, 221, 656, 838, 35, PAPER)
