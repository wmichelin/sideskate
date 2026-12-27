class_name BridgeHud
extends Control
## Bridge Run input and feedback. Both goals use the same fixed-step BridgeTrial.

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
const BAR := Rect2(276, 577, 728, 15)

var trial: BridgeTrial
var player: Node
var held_pad := -1
var _line := false
var _best := 0
var _before := 0
var _previous := -1.0
var _film := 0
var _switch := -1
var _restart := false
var _finger := -1
var _spin_finger := -1
var _origin := Vector2.ZERO
var _key := KEY_NONE
var _selected := TrickRun.NONE
var _release := false
var _held := false
var _touch := false
var _combo := 0
var _caption := ""
var _where := 0.0
var _on_rail := false
var _air := false
var _go_again := false
var _pad := false
var _pad_button := -1
var _leaving := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(1280, 720)
	_pad = GameSession.using_gamepad
	_touch = not _pad and PlatformCaps.should_show_touch_controls()
	var record := GameSession.progress.bridge_record()
	_best = record.best
	_film = record.marks
	_layout()
	get_viewport().size_changed.connect(_layout)


func _layout() -> void:
	var bounds := UiChrome.safe_area(get_viewport())
	scale = Vector2.ONE * minf(bounds.size.x / 1280.0, bounds.size.y / 720.0)
	position = bounds.get_center() - size * scale / 2


func _home() -> void:
	if not _leaving:
		_leaving = true
		GameSession.return_to_menu()


func _input(event: InputEvent) -> void:
	if _leaving or GameSession._loading.visible:
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		_home()
	elif event is InputEventJoypadButton:
		if event.pressed:
			_pad = true
			_touch = false
		_pad_input(event)
	elif event is InputEventKey and not event.echo:
		if event.is_command_or_control_pressed() or event.alt_pressed:
			return
		_pad = false
		var code: Key = event.physical_keycode
		if event.pressed and code in [KEY_R, KEY_TAB, KEY_M]:
			if code == KEY_M:
				GameSession.audio.toggle_mute()
				queue_redraw()
			elif code == KEY_TAB:
				_switch = int(not _line)
			else:
				_restart = true
		elif code == KEY_SPACE or (code >= KEY_1 and code <= KEY_8):
			_touch = false
			if event.pressed and _finger == -1 and _pad_button == -1:
				if _key == KEY_NONE:
					_key = code
					_begin_hold()
				if code != KEY_SPACE:
					_selected = KeyboardFlips.TRICKS[code - KEY_1]
			elif not event.pressed and code == _key:
				_key = KEY_NONE
				_held = false
				_release = true
		else:
			return
	elif event is InputEventScreenTouch:
		_pad = false
		_touch = true
		_pointer(event.index, event.pressed, event.canceled, make_canvas_position_local(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		_pad = false
		_pointer(-2, event.pressed, event.canceled, make_canvas_position_local(event.position))
	elif event is InputEventScreenDrag and _finger == event.index or event is InputEventMouseMotion and _finger == -2:
		_aim(make_canvas_position_local(event.position))
	else:
		return
	GameSession.note_device(event)
	get_viewport().set_input_as_handled()


func _begin_hold() -> void:
	_held = true
	# A lift followed by a new press can arrive in the same physics interval.
	# Only the new press should start the next run.
	if trial != null and trial.finished:
		_go_again = true
		_release = false
		_selected = TrickRun.NONE


func _pad_input(event: InputEventJoypadButton) -> void:
	var button := event.button_index
	if button == JOY_BUTTON_LEFT_SHOULDER and event.pressed:
		_restart = true
	elif button == JOY_BUTTON_RIGHT_SHOULDER and event.pressed:
		_switch = int(not _line)
	elif button in [JOY_BUTTON_A, JOY_BUTTON_X, JOY_BUTTON_Y]:
		if event.pressed and _finger == -1 and _key == KEY_NONE and _pad_button == -1:
			_pad_button = button
			held_pad = event.device
			_begin_hold()
			if button != JOY_BUTTON_A:
				_selected = TrickRun.Kind.KICKFLIP if button == JOY_BUTTON_X else TrickRun.Kind.HEELFLIP
		elif not event.pressed and button == _pad_button and event.device == held_pad:
			_pad_button = -1
			held_pad = -1
			_held = false
			_release = true
	queue_redraw()


func _pointer(id: int, down: bool, cancelled: bool, point: Vector2) -> void:
	if down:
		if HOME.has_point(point):
			_home()
		elif SCORE.has_point(point) or LINE.has_point(point):
			_switch = int(LINE.has_point(point))
		elif SOUND.has_point(point):
			GameSession.audio.toggle_mute()
			queue_redraw()
		elif RETRY.has_point(point):
			_restart = true
		elif _touch and trial != null and trial.started and not trial.finished and SPIN.has_point(point):
			if _spin_finger == -1:
				_spin_finger = id
				queue_redraw()
		elif _finger == -1 and _key == KEY_NONE and _pad_button == -1:
			_origin = point
			_finger = id
			_begin_hold()
	elif id == _spin_finger:
		_spin_finger = -1
		queue_redraw()
	elif id == _finger:
		_aim(point)
		_finger = -1
		_held = false
		_release = not cancelled
		_restart = _restart or cancelled


func _aim(point: Vector2) -> void:
	var delta := point - _origin
	if delta.length() >= TouchControls.FLIP_SWIPE:
		var screen := TrickRun.sector(delta.normalized())
		var sector := TrickRun.board_sector(screen, player.mirrored_tricks(), player.tricks_left())
		_selected = TrickRun.TOUCH_FLIPS[sector]


func interrupt() -> void:
	# A line can still be running between presses. Only unfinished lines
	# return to ready. Keep the result even if a thumb was still down.
	if _pad and not GameSession.using_gamepad:
		_pad = false
		_touch = PlatformCaps.should_show_touch_controls()
	_clear_input()
	_go_again = false
	_switch = -1
	_restart = trial != null and trial.started and not trial.finished
	queue_redraw()


func _clear_input() -> void:
	held_pad = -1
	_pad_button = -1
	_spin_finger = -1
	_key = KEY_NONE
	_finger = -1
	_held = false
	_selected = TrickRun.NONE
	_release = false


func reset_pending() -> bool:
	return _restart or _switch >= 0 or _go_again


func reset_trial(sim: PlayerSim) -> void:
	if _switch >= 0:
		_line = bool(_switch)
	if _restart or _switch >= 0:
		_clear_input()
	_restart = false
	_go_again = false
	_switch = -1
	trial = BridgeTrial.new(sim.model)
	_before = _best
	_combo = 0
	_caption = ""
	_where = trial.start
	_air = false
	_on_rail = false
	queue_redraw()


## Called only by Player on the physics clock. A fresh press after landing
## starts another line using the existing compiled park, camera and audio.
func play_tick(sim: PlayerSim) -> bool:
	if _leaving:
		return false
	if trial == null:
		reset_trial(sim)
	if trial.finished or (not trial.started and not _held):
		_release = false
		if not _held:
			_selected = TrickRun.NONE
		return false
	var spin := int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left"))
	if _spin_finger != -1:
		spin = 1
	trial.step(sim, _held, _release, _selected, spin)
	if _release:
		_selected = TrickRun.NONE
		_release = false
	var state := sim.state
	_air = state.is_airborne()
	_on_rail = state.is_grinding() and trial.caught
	_where = state.position.x
	var live := sim.tricks.combo(state.spin_yaw if _air else 0.0)
	_combo = trial.bank if trial.finished else live.total
	_caption = "  +  ".join(trial.names if trial.finished else live.names).replace("Grind", "50-50")
	if trial.finished:
		_spin_finger = -1
		_previous = trial.takeoff
		if _line:
			_film |= trial.marks
		else:
			_best = maxi(_best, trial.bank)
		GameSession.progress.finish_bridge(_best, _film)
	queue_redraw()
	return true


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
	_panel(SCORE, INK if _line else GOLD, 7)
	_panel(LINE, MINT if _line else INK, 7)
	_label("SCORE", 26, 76, 144, 32, PAPER if _line else INK)
	_label("LINE", 170, 76, 125, 32, INK if _line else PAPER)
	_panel(RETRY, INK, 7)
	_label("LB  RETRY" if _pad else ("RETRY" if _touch else "R  RETRY"), 971, 76, 126, 29)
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
	if _line:
		_route()
	else:
		_score()
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if trial.finished:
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


func _score() -> void:
	var better := _combo > _before and _before > 0
	var status := "BRIDGE RUN" if not trial.started else "LIVE COMBO"
	if better:
		status = "LAND FOR A RECORD"
	if trial.finished:
		status = "NEW BEST" if trial.bank > _before else ("LANDED" if trial.bank else "NO SCORE")
	_label(status, 360, 46, 243, 17, GOLD, BOLD)
	_label(str(_combo) if trial.started else "CURB + RAIL", 360, 92, 243, 41, MINT if better else PAPER)
	draw_line(Vector2(633,35), Vector2(625,90), Color("#555179"), 2)
	var right := "YOUR BEST"
	var value := str(_best) if _best else "—"
	if trial.finished and _before:
		right = "VS BEST"
		value = "%+d" % (trial.bank - _before)
	_label(right, 660, 46, 250, 17, FADE, BOLD)
	_label(value, 660, 92, 250, 41, MINT if better else PAPER)


func _route() -> void:
	var title := "CURB   →   RAIL   →   LAND"
	_label(title, 350, 45, 580, 17, MINT, BOLD)
	for i in 3:
		var stamp := 1 << i
		var color := MINT if _film & stamp else PAPER
		var x := 356 + 190 * i
		var hit := trial.finished and trial.marks & stamp
		draw_circle(Vector2(x+18, 78), 11, GOLD if hit else color, bool(_film & stamp), -1 if _film & stamp else 2, true)
		if _film & stamp:
			_label("✓", x+8, 84, 20, 16, INK, BOLD)
		_label(["LINK", "FLIP IN", "FLIP OUT"][i], x + 36, 90, 120, 29, GOLD if hit else color)


func _controls(tint: Color) -> void:
	_panel(Rect2(188, 506, 904, 164), Color(INK,0.95), 22)
	if not trial.started:
		_label("LINK THE CURB AND RAIL" if _line else "BEAT YOUR BEST COMBO", 236, 557, 810, 38, tint)
		_meter(true)
		var help := "Hold anywhere. Lift in gold. Swipe up to flip." if _touch else "Hold SPACE or click. Release in gold. Try 1 to kickflip."
		if _pad:
			help = "Hold A or X. Release in gold. RB changes goals."
		elif _previous >= trial.start and _previous <= trial.edge:
			help = "Pink marks your last jump. Hold and release in gold."
		_label(help, 216, 643, 848, 24, PAPER, BOLD)
		return
	if trial.takeoff < 0 or _on_rail:
		var in_zone := _where >= trial.edge - BridgeTrial.WINDOW and _where < trial.edge
		var prompt := "LIFT NOW" if _touch else "RELEASE NOW"
		if _on_rail:
			prompt = "FLIP OUT" if _held else "RIDE IT OUT  /  ADD A FLIP"
		elif _where >= trial.edge:
			prompt = "PAST THE EDGE"
		elif not in_zone:
			prompt = "HOLD FOR GOLD"
		_label(prompt, 230, 557, 820, 39, GOLD if in_zone else PAPER)
		_meter(not _on_rail)
		var sub := _caption if _caption else "Curb ahead"
		if not _caption and _previous >= trial.start and _previous <= trial.edge:
			sub = "Pink marks your last jump"
		if _on_rail and not _held:
			sub = "Swipe up before the rail ends" if _touch else "Hold 2 and release before the rail ends"
		if _on_rail and not _held and _pad:
			sub = "Hold Y and release before the rail ends"
		if _selected != TrickRun.NONE:
			sub += "   /   " + TrickRun.NAMES[_selected]
		_label(sub, 220, 642, 840, 25, MINT, BOLD)
	else:
		_label("JUMP TO THE RAIL" if not trial.caught else "STICK THE LANDING", 230, 562, 820, 40, tint)
		_label(_caption, 224, 630, 832, 30)


func _meter(approach: bool) -> void:
	var lo := trial.start if approach else trial.rail_start
	var hi := trial.edge if approach else trial.end
	var span := hi - lo
	var band := BridgeTrial.WINDOW if approach else 240.0
	var progress := clampf((_where - lo) / span, 0.0, 1.0)
	var x := BAR.position.x + progress * BAR.size.x
	draw_rect(BAR, Color("#4b4671"))
	draw_rect(Rect2(BAR.position, Vector2(progress * BAR.size.x, BAR.size.y)), MINT)
	draw_rect(Rect2(BAR.end.x - BAR.size.x * band / span, BAR.position.y, BAR.size.x * band / span, BAR.size.y), GOLD)
	if approach and _previous >= lo and _previous <= hi:
		var last := BAR.position.x + BAR.size.x * (_previous - lo) / span
		draw_line(Vector2(last, BAR.position.y - 4), Vector2(last, BAR.end.y + 5), PINK, 5)
	draw_line(Vector2(x, BAR.position.y - 6), Vector2(x, BAR.end.y + 6), PAPER, 7)


func _results() -> void:
	var linked := bool(trial.marks & BridgeTrial.LINK)
	var heading := "LINE LANDED" if linked else ("TOO EARLY" if trial.early else "TOO LATE")
	var color := MINT if linked else PINK
	var hint := "Hold longer. Lift inside the gold strip." if trial.early else "Lift before the curb ends."
	if not _line and not linked and trial.bank:
		heading = "CURB LANDED" if trial.names.has("Slappy") else "TRICK LANDED"
		color = PAPER
		hint = "Release a little later to reach the rail." if trial.early else "Release sooner to jump onto the rail."
	if linked:
		if trial.marks == BridgeTrial.ALL:
			heading = "FLIP IN   /   FLIP OUT"
			hint = "Try a new swipe direction." if _touch else "Try a different flip with keys 1–8."
			if not _line:
				hint = "Hold SPIN with your other thumb as you jump." if _touch else "Hold an arrow in the air to add a spin."
		elif not trial.marks & BridgeTrial.FLIP_IN:
			hint = "Swipe up in gold to flip onto the rail." if _touch else "Hold 1 instead of SPACE to flip onto the rail."
		else:
			hint = "Add a swipe off the rail." if _touch else "Hold and release 2 on the rail to flip out."
		if _pad:
			if not trial.marks & BridgeTrial.FLIP_IN:
				hint = "Hold X to kickflip onto the rail."
			elif not trial.marks & BridgeTrial.FLIP_OUT:
				hint = "Hold and release Y on the rail to flip out."
			else:
				hint = "Try swapping X and Y for a different line."
		if not _line:
			if trial.bank > _before:
				heading = "NEW BEST    /    %d" % trial.bank
			elif trial.bank == _before:
				heading = "TIED YOUR BEST"
			else:
				heading = "%d TO BEAT YOUR BEST" % (_before + 1 - trial.bank)
	_panel(Rect2(176, 456, 928, 226), Color(INK,0.96), 28)
	_label(heading, 236, 518, 808, 51, color)
	_label(_caption if _caption else "Missed the rail", 215, 558, 850, 23, PAPER, BOLD)
	_label(hint, 212, 602, 856, 24, GOLD, BOLD)
	_label("HOLD A, X OR Y TO GO AGAIN" if _pad else ("HOLD TO GO AGAIN" if _touch else "HOLD SPACE OR 1–8 TO GO AGAIN"), 212, 657, 856, 29, PAPER)
