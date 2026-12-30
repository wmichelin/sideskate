class_name LessonHud
extends CanvasLayer
## A cue above the skyline, an optional thumb demonstration and a clean
## middle for the rider. Progress, contact and retry timing belong to the sim.

const L = preload("res://scripts/sim/skate_lesson.gd")
const Cue = LessonCoach.Cue
const Device = LessonCoach.Device
const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const INK := Color("#100e2be9")
const CHALK := Color("#fffaec")
const GOLD := UiChrome.highlight
const MINT := UiChrome.accent
const CORAL := Color("#ff8d87")

@onready var player: Node = $"../Player"
@onready var pause: Node = $"../PauseMenu"
@onready var touch: TouchControls = $"../TouchControls"
var thumbs: ThumbGuide
var spots := Button.new()
var retry := Button.new()
var next := Button.new()
var _art := Control.new()
var _coach: LessonCoach
var _safe := Rect2()
var _left := 0.0
var _right := 0.0
var _time := 0.0
var _done := false
var _caption := ""
var _rows := PackedStringArray()
var _px := 0
var _width := 0.0


func _ready() -> void:
	layer = 26
	pause.visibility_changed.connect(func(): visible = not pause.is_open())
	add_child(_art)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art.draw.connect(_draw)
	_action(spots, "Spots", pause.open_spots)
	_action(retry, "Retry", player.retry_lesson)
	_action(next, "Next", _advance)
	next.hide()
	if ThumbGuide.for_touch() and not GameSession.progress.thumbs_seen:
		thumbs = ThumbGuide.new()
		thumbs.finished.connect(_end_intro)
		add_child(thumbs)
		_art.hide()
		spots.hide()
		retry.hide()


func _end_intro(remember := true) -> void:
	if remember:
		GameSession.progress.learn_thumbs()
	thumbs.hide()
	thumbs.queue_free()
	thumbs = null
	_art.show()
	spots.show()
	retry.show()


func _action(button: Button, title: String, callback: Callable) -> void:
	button.name = title
	button.pressed.connect(callback)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", UiChrome.BOLD)
	button.add_theme_font_size_override("font_size", 23)
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var idle := state == "normal" and button != next
		var bg := INK if idle else (GOLD if state != "normal" else MINT)
		var style := UiChrome.button_style(bg, Color.TRANSPARENT)
		style.set_content_margin_all(3)
		style.set_corner_radius_all(8)
		if button != next:
			style.expand_margin_top = -10
			style.expand_margin_bottom = -10
		button.add_theme_stylebox_override(state, style)
		button.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color",
				CHALK if idle else UiChrome.ink)
	add_child(button)


func _arrange(device: LessonCoach.Device) -> void:
	_safe = UiChrome.safe_area(get_viewport()).grow(-18)
	var h := maxf(UiChrome.touch_size(get_viewport()), 85)
	var pad := device == Device.PAD
	var mobile := device == Device.TOUCH
	var margin := maxf(UiChrome.touch_size(get_viewport(), 56), 96) + 12 if mobile else 0.0
	var w := (116 if _safe.size.x < 1110 else 142) if mobile else 171
	spots.size = Vector2(w, h)
	spots.position = _safe.position + Vector2(margin, 0)
	retry.size = Vector2(w, h)
	retry.position = Vector2(_safe.end.x - w, _safe.position.y)
	next.size = Vector2(282, maxf(h, 102))
	next.position = _safe.end - next.size - Vector2(25, 32)
	spots.text = "SPOTS" if mobile else ("VIEW   SPOTS" if pad else "TAB   SPOTS")
	retry.text = ("AGAIN" if _done else "RETRY") if mobile else (
			("Y" if pad else "R") + ("    AGAIN" if _done else "    RETRY"))
	var action := "NEXT" if GameSession.lesson_id + 1 < L.NAMES.size() else "FREE SKATE"
	next.text = action + "   →" if mobile else (("A    " if pad else "ENTER    ") + action)
	next.visible = _done
	_caption = ""
	_left = spots.get_global_rect().end.x + 21
	_right = retry.position.x - 21
	_art.queue_redraw()


func _advance() -> void:
	if player.lesson == null or player.lesson.result != L.Result.LANDED:
		return
	if player.lesson.move + 1 < L.NAMES.size():
		GameSession.play_lesson(player.lesson.move + 1)
	else:
		GameSession.play_level(GameSession.selected_park, false)


func blocks_touch(pos: Vector2) -> bool:
	return thumbs != null or player.lesson == null or player.lesson.result != L.Result.RIDING \
			or retry.get_global_rect().has_point(pos) or spots.get_global_rect().has_point(pos)


func _input(event: InputEvent) -> void:
	if GameSession._loading.visible or pause.is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and not event.is_command_or_control_pressed() and not event.alt_pressed:
		match event.physical_keycode:
			KEY_TAB: pause.open_spots()
			KEY_R: player.retry_lesson()
			KEY_ENTER, KEY_KP_ENTER when _done: _advance()
			_: return
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_BACK: pause.open_spots()
			JOY_BUTTON_Y: player.retry_lesson()
			JOY_BUTTON_A when _done: _advance()
			_: return
	else:
		return
	GameSession.note_device(event)
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	var spot: SkateLesson = player.lesson
	if spot == null:
		return
	var device := Device.PAD if GameSession.using_gamepad else (
			Device.TOUCH if touch.is_overlay_active() else Device.KEYS)
	if GameSession.using_trackpad:
		device = Device.TRACKPAD
	if thumbs != null:
		if ThumbGuide.for_touch() and spot.elapsed == 0:
			return
		# A controller or keyboard can take over without completing the touch lesson.
		_end_intro(false)
	var done := spot.result == L.Result.LANDED
	if _coach == null or _coach.device != device or done != _done \
			or _safe != UiChrome.safe_area(get_viewport()).grow(-18):
		_coach = LessonCoach.new(spot.move, device)
		_done = done
		_arrange(device)
	_coach.update(spot, player.get_sim())
	_time += delta
	_art.queue_redraw()


func _draw() -> void:
	if _coach == null or player.lesson == null:
		return
	var spot: SkateLesson = player.lesson
	var miss := spot.result == L.Result.MISSED
	var idle := spot.elapsed == 0
	var title := "%02d    %s" % [spot.move + 1, L.NAMES[spot.move].to_upper()]
	var line := _coach.line
	var color := GOLD if _coach.gold else MINT
	if _done:
		title = "CLEARED    /    " + title
		line = "Up next   ·   " + L.NAMES[spot.move + 1] if spot.move + 1 < L.NAMES.size() else "Take it to the park"
		if GameSession.progress.save_failed:
			line = "Can’t save on this device"
		color = MINT
	elif miss:
		line = spot.reason
		color = CORAL
	var room := _right - _left
	# Keep font shaping out of the repeating thumb animation.
	if line != _caption:
		_caption = line
		_px = 28 if idle else 31
		while _text_width(line, _px) > room - 42 and _px > 23:
			_px -= 1
		_rows = _wrap(line, room - 42, _px)
		_width = 0.0
		for row in _rows:
			_width = maxf(_width, _text_width(row, _px))
	var y := _safe.position.y
	var w := minf(room, maxf(436.0, _width + 48))
	var x := clampf(_safe.get_center().x - w * 0.5, _left, _right - w)
	var center := x + w * 0.5
	var h := 100.0 + (_rows.size() - 1) * 29
	_panel(Vector2(x, y), Vector2(w, h), INK)
	var header := DISPLAY.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 29).x
	_art.draw_string(DISPLAY, Vector2(center - header * 0.5, y + 38), title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 29, color)
	for i in _rows.size():
		_art.draw_string(UiChrome.BOLD, Vector2(x + 12, y + 80 + i * 29), _rows[i], HORIZONTAL_ALIGNMENT_CENTER,
				w - 24, _px, GOLD if _coach.gold and not miss and not _done else CHALK)
	_art.draw_line(Vector2(x - 6, y + h - 1), Vector2(x + w - 7, y + h - 1), color, 4)
	if idle and not player.last_tip.is_empty():
		var tip: String = player.last_tip
		var tw := _text_width(tip, 23) + 46
		var p := Vector2(center - tw / 2, y + h + 8)
		_panel(p, Vector2(tw, 45), INK)
		_art.draw_string(UiChrome.BOLD, p + Vector2(5, 30), tip, HORIZONTAL_ALIGNMENT_CENTER, tw - 10, 23, CORAL)
	if not miss and not _done and _coach.device == Device.TOUCH:
		if idle:
			_reminder(true)
			_reminder(false)
		_demo(_coach.cue)


func _reminder(left: bool) -> void:
	var label := "LEFT   /   MOVE" if left else "RIGHT   /   TRICKS"
	var width := _text_width(label, 21) + 32.0
	var center := _safe.position + _safe.size * Vector2(0.16 if left else 0.84, 0.84)
	_panel(center - Vector2(width / 2, 21), Vector2(width, 42), INK)
	_art.draw_string(UiChrome.BOLD, center + Vector2(-width / 2, 8), label, HORIZONTAL_ALIGNMENT_CENTER,
			width, 21, MINT if left else GOLD)


func _wrap(text: String, room: float, px: int) -> PackedStringArray:
	if _text_width(text, px) <= room:
		return PackedStringArray([text])
	# Prefer a step boundary. On a small tablet split a long cue at a word.
	var cut := -1
	var best := INF
	for i in range(1, text.length() - 1):
		if text[i] != " " and text[i] != "›":
			continue
		var left := text.left(i).strip_edges()
		var right := text.substr(i + 1).strip_edges()
		var width := maxf(_text_width(left, px), _text_width(right, px))
		var cost := width - (60.0 if text[i] == "›" and width <= room else 0.0)
		if cost < best:
			best = cost
			cut = i
	return PackedStringArray([text.left(cut).strip_edges(), text.substr(cut + 1).strip_edges()])


func _text_width(text: String, px: int) -> float:
	return UiChrome.BOLD.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func _panel(p: Vector2, size: Vector2, color: Color) -> void:
	_art.draw_colored_polygon(PackedVector2Array([p + Vector2(7, 0), p + Vector2(size.x + 7, 0),
			p + size - Vector2(7, 0), p + Vector2(-7, size.y)]), color)


func _demo(cue: LessonCoach.Cue) -> void:
	if cue == Cue.NONE:
		return
	if cue == Cue.BOTH:
		_demo(Cue.PUSH)
		_demo(Cue.PRESS)
		return
	var left := cue in [Cue.PUSH, Cue.RIGHT, Cue.BRAKE, Cue.ARC]
	var center := _safe.position + _safe.size * Vector2(0.16 if left else 0.84, 0.65)
	var phase := fmod(_time * 0.8, 1.0)
	var t := smoothstep(0.12, 0.66, phase)
	var tip := center
	var color := MINT if left else GOLD
	if cue == Cue.PRESS:
		_art.draw_circle(center, 45, Color(UiChrome.ink, 0.56))
		_art.draw_arc(center, 36 + phase * 16, 0, TAU, 48, Color(color, 1.0 - phase), 5, true)
	elif cue == Cue.ARC:
		for width in [13, 6]:
			_art.draw_arc(center, 53, -PI, 0, 36, INK if width == 13 else color, width, true)
		tip += Vector2.RIGHT.rotated(-PI * t) * 53
	else:
		var dir := Vector2.RIGHT if cue in [Cue.FLICK, Cue.RIGHT] else (
				Vector2.DOWN if cue == Cue.BRAKE else Vector2.UP)
		var a := center - dir * 44
		var b := center + dir * 44
		var head := PackedVector2Array([b - dir.rotated(0.67) * 27, b, b - dir.rotated(-0.67) * 27])
		for width in [14, 7]:
			var tint := INK if width == 14 else color
			_art.draw_line(a, b, tint, width, true)
			_art.draw_polyline(head, tint, width, true)
		tip = a.lerp(b, t)
	_art.draw_circle(tip, 22, INK, true, -1, true)
	_art.draw_circle(tip, 16, color, true, -1, true)
	_art.draw_circle(tip, 9, CHALK, true, -1, true)
