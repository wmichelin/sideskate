class_name TrickMatchHud
extends CanvasLayer
## Each row is immediately playable. Control hints follow stance and input device.

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const PAPER := Color("#fff9f6")
const SUBDUED := Color("#c9c6e2")
const WIDTH := 960.0
const SIDE := 116.0
const TITLE_SIZE := 26
const HINT_SIZE := 22
const ROW := 34.0
const BODY := TrickMatch.SLOTS * ROW
const STRIP := 32.0
@onready var player: Node = $"../Player"
@onready var touch: TouchControls = $"../TouchControls"
var banner := Control.new()
var _best := 0
var _credited := 0
var _flash := 0
var _last_calls := []
var _last_match := ""
var _tip := ""
var _hints := PackedStringArray()
var _results: Control


func _ready() -> void:
	layer = 25
	process_physics_priority = 14
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.size = Vector2(WIDTH, BODY + STRIP + 4)
	banner.draw.connect(_draw_banner)
	add_child(banner)


func _physics_process(_delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null or sim.trick_match == null:
		return
	var game := sim.trick_match
	if game.ticks_left == TrickMatch.DURATION - 1:
		GameSession.stats.play.start("TrickMatch")
	if sim.tricks.award > 0:
		GameSession.stats.play.landed()
	if game.ticks_left == 0:
		_finish(sim)
		return
	if _last_calls.is_empty():
		_best = GameSession.progress.match_best(sim.model.name)
	elif game.cleared > _credited:
		var banked := game.cleared - _credited
		_last_match = "LINE LANDED   +%d" % banked
		if banked == 1:
			for slot in TrickMatch.SLOTS:
				if _last_calls[slot] != game.prompt(slot):
					_last_match = _last_calls[slot].to_upper() + "   +1"
		_flash = 48
	_credited = game.cleared
	_flash = maxi(0, _flash - 1)
	if game.calls != _last_calls:
		_last_calls = game.calls.duplicate()
	var pad := GameSession.using_gamepad
	var mobile := touch.is_overlay_active() and not pad
	var mirrored: bool = player.mirrored_tricks()
	var left: bool = player.tricks_left()
	_hints.clear()
	for slot in TrickMatch.SLOTS:
		_hints.append(TrickHints.current(sim, mirrored, left, pad, mobile, slot, GameSession.using_trackpad))
	_tip = TrickHints.match_tip(sim, pad, mobile, GameSession.using_trackpad)
	var safe := UiChrome.safe_area(get_viewport())
	var width := minf(WIDTH, safe.size.x - 2.0 * (touch._root.pause.size.x + 36 if touch.is_overlay_active() else 32))
	banner.scale = Vector2.ONE * width / WIDTH
	banner.position = Vector2(safe.get_center().x - width * 0.5, safe.position.y + 10)
	banner.queue_redraw()


func _fit(measured: float, width: float, size: int) -> int:
	return maxi(12, floori(size * width / measured)) if measured > width else size


func _text(value: String, x: float, y: float, width: float, size: int, color: Color, font := UiChrome.BOLD) -> void:
	var measured := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	banner.draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_CENTER, width, _fit(measured, width, size), color)


func _draw_banner() -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null or sim.trick_match == null or _hints.size() != TrickMatch.SLOTS:
		return
	var game := sim.trick_match
	var secs := ceili(game.ticks_left / 60.0)
	var clock_color := UiChrome.highlight if secs > 10 else Color("#ff749b")
	var panel := Color(UiChrome.panel, 0.84)
	banner.draw_rect(Rect2(SIDE, 0, WIDTH - 2 * SIDE, BODY), Color(UiChrome.ink, 0.80))
	banner.draw_rect(Rect2(0, 0, SIDE, BODY), panel)
	banner.draw_rect(Rect2(WIDTH - SIDE, 0, SIDE, BODY), UiChrome.accent if _flash else panel)
	_text("TRICK MATCH", 4, 23, SIDE - 8, 16, PAPER)
	_text("1:00" if secs == 60 else "0:%02d" % secs, 0, 80, SIDE, 44, clock_color, DISPLAY)
	_text("MATCHED", WIDTH - SIDE, 22, SIDE, 16, UiChrome.ink if _flash else PAPER)
	_text(str(game.cleared), WIDTH - SIDE, 68, SIDE, 40, UiChrome.ink if _flash else UiChrome.accent, DISPLAY)
	var goal := "BEST   %d" % _best
	if game.pending:
		goal = "+%d LIVE" % game.pending
	elif game.cleared > _best:
		goal = "NEW BEST"
	_text(goal, WIDTH - SIDE, 93, SIDE, 16, UiChrome.ink if _flash else UiChrome.highlight)
	for slot in TrickMatch.SLOTS:
		_draw_call(game, slot)
	banner.draw_rect(Rect2(0, BODY, WIDTH, 4), UiChrome.panel)
	banner.draw_rect(Rect2(0, BODY, WIDTH * game.ticks_left / TrickMatch.DURATION, 4), clock_color)
	# Keep actionable cues, but clear the introductory prompt once play is underway.
	var tip := _tip
	if not game.pending and not game.step and not sim.state.is_grinding():
		if _flash:
			tip = _last_match
		elif game.ticks_left <= TrickMatch.DURATION - 180 and not game.calls.any(TrickHints.is_combo):
			return
	var width := minf(WIDTH, UiChrome.BOLD.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x + 32)
	var x := (WIDTH - width) / 2
	banner.draw_rect(Rect2(x, BODY + 4, width, STRIP), Color(UiChrome.ink, 0.83))
	_text(tip, x + 8, BODY + 27, width - 16, 21, UiChrome.accent)


func _draw_call(game: TrickMatch, slot: int) -> void:
	var y := ROW * slot
	var current := game.step_for(slot)
	var fill := Color("#302954cc") if current else Color(UiChrome.panel, 0.34 if slot % 2 else 0.0)
	banner.draw_rect(Rect2(SIDE, y, WIDTH - 2 * SIDE, ROW), fill)
	banner.draw_rect(Rect2(SIDE, y + 4, 5, ROW - 8), UiChrome.accent if current else Color("#635595"))
	var hint := _hints[slot]
	var title := game.prompt(slot).to_upper()
	var x := SIDE + 18
	var room := WIDTH - 2 * x
	var name_width := DISPLAY.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, TITLE_SIZE).x
	var hint_width := UiChrome.BOLD.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_SIZE).x
	var left := minf(name_width, room - 24 - minf(hint_width, room * 0.45))
	var right := room - left - 24
	var size := _fit(name_width, left, TITLE_SIZE)
	var steps := title.split(TrickMatch.LINK)
	for index in steps.size():
		var text := steps[index] + (TrickMatch.LINK if index + 1 < steps.size() else "")
		var color := PAPER if index == current else (UiChrome.accent if index < current else SUBDUED)
		banner.draw_string(DISPLAY, Vector2(x, y + ROW / 2 + size * 0.4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
		x += DISPLAY.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var hint_size := _fit(hint_width, right, HINT_SIZE)
	banner.draw_string(UiChrome.BOLD, Vector2(WIDTH - SIDE - 18 - right, y + ROW / 2 + hint_size * 0.37), hint,
			HORIZONTAL_ALIGNMENT_RIGHT, right, hint_size, UiChrome.highlight)


func _finish(sim: PlayerSim) -> void:
	set_physics_process(false)
	banner.hide()
	touch.hide()
	touch.process_mode = Node.PROCESS_MODE_DISABLED
	layer = 115
	process_mode = Node.PROCESS_MODE_ALWAYS
	var count := sim.trick_match.cleared
	GameSession.stats.play.finish(count, _best)
	var record := GameSession.progress.finish_match(sim.model.name, count)
	var dim := ColorRect.new()
	dim.color = Color(UiChrome.ink, 0.88)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_results = VBoxContainer.new()
	_results.add_theme_constant_override("separation", 14)
	add_child(_results)
	_result_label("TRICK MATCH    /    " + sim.model.name.to_upper(), 26, PAPER)
	_result_label("%d MATCHED" % count, 74, UiChrome.accent, DISPLAY)
	var best := GameSession.progress.match_best(sim.model.name)
	var result := "NEW PARK BEST" if record else "PARK BEST   %d" % best
	if record and GameSession.progress.save_failed:
		result = "BEST THIS SESSION    /    COULD NOT SAVE"
	elif record and _best:
		result += "    /    +%d" % (count - _best)
	elif not record and best:
		result += "    /    %d MORE TO BEAT IT" % (best + 1 - count)
	elif not count:
		result = "LAND ANY ONE OF THE THREE TRICKS"
	_result_label(result, 26, UiChrome.highlight)
	_result_label("Score   %d     /     Best combo   %d" % [sim.tricks.score, sim.tricks.best_combo], 23, PAPER)
	var retry := Button.new()
	var home := Button.new()
	for button in [retry, home]:
		UiChrome.apply_menu_button(button, 28, Vector2(540, 94))
		_results.add_child(button)
	retry.text = "Play again"
	home.text = "Main menu"
	retry.pressed.connect(GameSession.play_level.bind(GameSession.pending_level_path, true))
	home.pressed.connect(GameSession.return_to_menu)
	get_viewport().size_changed.connect(_place_results)
	_place_results()
	retry.grab_focus()
	get_tree().paused = true


func _result_label(value: String, size: int, color: Color, font := UiChrome.BOLD) -> void:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	_results.add_child(label)


func _place_results() -> void:
	var safe := UiChrome.safe_area(get_viewport()).grow(-20)
	_results.reset_size()
	var fit := minf(1.0, minf(safe.size.x / _results.size.x, safe.size.y / _results.size.y))
	_results.scale = Vector2.ONE * fit
	_results.position = safe.get_center() - _results.size * fit / 2


func _unhandled_input(event: InputEvent) -> void:
	if _results != null and (event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		GameSession.return_to_menu()
