class_name DailySpotHud
extends CanvasLayer
## Read the banked combo after each physics tick. Live combo math stays below
## the board in TrickHud, separate from the one best line that counts.

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const PAPER := Color("#fff9f6")
const PINK := Color("#ff568c")
const MEDALS := [Color("#ffae76"), Color("#c5dbff"), UiChrome.highlight]
const WIDTH := 720.0
@onready var player: Node = $"../Player"
@onready var touch: TouchControls = $"../TouchControls"
var _banner := Control.new()
var _retry := Button.new()
var _results: VBoxContainer
var _best_before := 0
var _flash := 0


func _ready() -> void:
	layer = 25
	process_physics_priority = 14
	_best_before = GameSession.daily_best()
	_banner.size = Vector2(WIDTH, 136)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.draw.connect(_draw_banner)
	add_child(_banner)
	_retry.name = "Retry"
	UiChrome.apply_menu_button(_retry, 22, Vector2(144, UiChrome.touch_size(get_viewport())))
	_retry.focus_mode = Control.FOCUS_NONE
	_retry.pressed.connect(_restart)
	add_child(_retry)
	_layout()
	get_viewport().size_changed.connect(_layout)


func _restart() -> void:
	if not GameSession._loading.visible:
		GameSession.daily_retry()


func _input(event: InputEvent) -> void:
	if GameSession._loading.visible:
		return
	var keyboard: bool = event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_R and not event.is_command_or_control_pressed() and not event.alt_pressed
	var pad: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y
	if keyboard or pad:
		get_viewport().set_input_as_handled()
		_restart()
	elif _results != null and (event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		GameSession.daily_back()


func _layout() -> void:
	var safe := UiChrome.safe_area(get_viewport()).grow(-18)
	if _results != null:
		_results.reset_size()
		var fit := minf(1.0, minf(safe.size.x / _results.size.x, safe.size.y / _results.size.y))
		_results.scale = Vector2.ONE * fit
		_results.position = safe.get_center() - _results.size * fit * 0.5
		return
	_retry.size = Vector2(154, maxf(70, UiChrome.touch_size(get_viewport())))
	_retry.position = Vector2(safe.end.x - _retry.size.x, safe.position.y)
	var width := minf(WIDTH, safe.size.x - 2 * (_retry.size.x + 16))
	_banner.scale = Vector2.ONE * width / WIDTH
	_banner.position = Vector2(safe.get_center().x - width / 2.0, safe.position.y)


func _physics_process(_delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	var daily: DailyRun = player.daily
	if sim == null or daily == null or GameSession._loading.visible:
		return
	if daily.finished(sim):
		_finish(sim, daily)
		return
	_retry.text = "Retry" if touch.is_overlay_active() else ("Y   Retry" if GameSession.using_gamepad else "R   Retry")
	if daily.watching:
		_retry.text = "Skate"
	_flash = 32 if sim.tricks.award > 0 and sim.tricks.award == sim.tricks.best_combo else maxi(0, _flash - 1)
	_banner.queue_redraw()


func _text(value: String, x: float, y: float, width: float, size: int, color: Color, font := UiChrome.BOLD) -> void:
	var measured := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if measured > width:
		size = maxi(12, floori(size * width / measured))
	_banner.draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _medal(score: int) -> int:
	for i in [2, 1, 0]:
		if score >= GameSession.daily_spot.medals[i]:
			return i
	return -1


func _draw_banner() -> void:
	var sim: PlayerSim = player.get_sim()
	var daily: DailyRun = player.daily
	if sim == null or daily == null or daily.finished(sim):
		return
	var best := sim.tricks.best_combo
	var index := _medal(best)
	var remaining := daily.duration - sim.daily_elapsed
	var clock := PINK if remaining <= 300 and not daily.watching else UiChrome.highlight
	_banner.draw_rect(Rect2(0, 0, WIDTH, 80), Color(UiChrome.ink, 0.94))
	_banner.draw_rect(Rect2(0, 0, 118, 80), UiChrome.panel)
	_banner.draw_rect(Rect2(WIDTH - 162, 0, 162, 80), UiChrome.accent if _flash else UiChrome.panel)
	_text("0:%02d" % ceili(remaining / 60.0), 0, 58, 118, 40, clock, DISPLAY)
	var spot: String = GameSession.daily_spot.name
	_text("LINE REPLAY" if daily.watching else "DAILY SPOT", 118, 24, 440, 16, UiChrome.accent)
	_text(spot.to_upper(), 130, 65, 416, 33, PAPER, DISPLAY)
	var title: String = "BEST LINE" if index < 0 else ParkGoals.MEDALS[index].to_upper()
	var color: Color = PAPER if index < 0 else MEDALS[index]
	_text(title, 558, 24, 162, 16, UiChrome.ink if _flash else color)
	_text(str(best), 566, 67, 146, 37, UiChrome.ink if _flash else UiChrome.accent, DISPLAY)
	_banner.draw_rect(Rect2(0, 80, WIDTH, 5), UiChrome.panel)
	_banner.draw_rect(Rect2(0, 80, WIDTH * remaining / daily.duration, 5), clock)
	if sim.daily_elapsed == 0 and not daily.watching:
		_banner.draw_rect(Rect2(0, 85, WIDTH, 44), UiChrome.ink)
		var target := "Land your best combo in 20 seconds."
		if _best_before > 0:
			target = "Beat %d in one combo." % _best_before
		_text("Move or ollie to start. " + target, 8, 114, WIDTH - 16, 20, PAPER)


func _finish(sim: PlayerSim, daily: DailyRun) -> void:
	set_physics_process(false)
	_banner.hide()
	_retry.hide()
	touch.hide()
	touch.process_mode = Node.PROCESS_MODE_DISABLED
	$"../TrickHud".hide()
	layer = 115
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.color = Color(UiChrome.ink, 0.84)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_results = VBoxContainer.new()
	_results.name = "Results"
	_results.add_theme_constant_override("separation", 14)
	add_child(_results)
	var best := sim.tricks.best_combo
	var medal := _medal(best)
	var heading := "DAILY SPOT" if not daily.watching else "LINE REPLAY"
	_result_label(heading + "    /    " + GameSession.daily_spot.name.to_upper(), 24, PAPER)
	if daily.invalid:
		_result_label("REPLAY UNAVAILABLE", 56, PINK, DISPLAY)
		_result_label("This line could not be reproduced.", 22, PAPER)
	else:
		var title: String = "BEST LINE" if not daily.watching else "REPLAY SCORE"
		if not daily.watching and best > _best_before:
			title = "NEW PERSONAL BEST"
		if medal >= 0:
			title += "    /    " + ParkGoals.MEDALS[medal].to_upper()
		_result_label(title, 26, MEDALS[medal] if medal >= 0 else UiChrome.highlight)
		_result_label(str(best), 80, UiChrome.accent, DISPLAY)
		if best > 0:
			_result_label($"../TrickHud".best_line, 21, PAPER)
		if not daily.watching:
			var stats := PackedStringArray()
			if _best_before > 0 and best <= _best_before:
				stats.append("Personal best   %d" % _best_before)
			if medal < 2:
				stats.append("%d more for %s" % [GameSession.daily_spot.medals[medal + 1] - best,
						ParkGoals.MEDALS[medal + 1]])
			if not stats.is_empty():
				_result_label("     /     ".join(stats), 21, PAPER)
	var retry := Button.new()
	var back := Button.new()
	for button in [retry, back]:
		UiChrome.apply_menu_button(button, 28, Vector2(520, 88))
		_results.add_child(button)
	retry.text = "Skate this spot" if daily.watching else "Retry"
	retry.pressed.connect(_restart)
	back.text = "Back to Daily Spot"
	back.pressed.connect(GameSession.daily_back)
	_layout()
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
