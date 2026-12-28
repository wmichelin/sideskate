class_name DailySpotHud
extends CanvasLayer
## Read the banked combo after each physics tick. Live combo math stays below
## the board in TrickHud, separate from the one best line that counts.

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const PAPER := Color("#fff9f6")
const PINK := Color("#ff568c")
const MEDALS := [Color("#ffae76"), Color("#c5dbff"), UiChrome.highlight]
const WIDTH := 654.0
const HEIGHT := 60.0
@onready var player: Node = $"../Player"
@onready var touch: TouchControls = $"../TouchControls"
var _banner := Control.new()
var _retry := Button.new()
var _dim := ColorRect.new()
var _results: VBoxContainer
var _spot: Dictionary
var _chase: DailyChase
var _flash := 0


func _ready() -> void:
	layer = 25
	process_physics_priority = 14
	_spot = GameSession.daily_spot
	_chase = DailyChase.new(GameSession.daily_best(), _spot.medals)
	_banner.size = Vector2(WIDTH, HEIGHT + 38)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.draw.connect(_draw_banner)
	add_child(_banner)
	_retry.name = "Retry"
	UiChrome.apply_menu_button(_retry, 22, Vector2(144, UiChrome.touch_size(get_viewport())))
	_retry.add_theme_stylebox_override("normal", UiChrome.button_style(Color(UiChrome.ink, 0.76), Color.TRANSPARENT))
	_retry.focus_mode = Control.FOCUS_NONE
	_retry.pressed.connect(_restart)
	add_child(_retry)
	_dim.color = Color(UiChrome.ink, 0.84)
	add_child(_dim)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.hide()
	_layout()
	get_viewport().size_changed.connect(_layout)


# Retry can restore a hidden overlay one frame before its next visibility poll.
func _mobile() -> bool:
	return PlatformCaps.should_show_touch_controls() and not GameSession.using_gamepad


func _restart() -> void:
	_restart_against(_chase.rival)


func _restart_against(rival: Dictionary) -> void:
	if GameSession._loading.visible or GameSession.daily_day < 0 or player.daily == null:
		return
	if not GameSession.can_play_daily(GameSession.daily_day):
		GameSession.daily_back()
		return
	GameSession.stats.play.reset()
	player.retry_daily()
	_chase = DailyChase.new(GameSession.daily_best(), _spot.medals, rival)
	_flash = 0
	if _results == null:
		return
	_dim.hide()
	_results.queue_free()
	_results = null
	_banner.show()
	_retry.show()
	touch.process_mode = Node.PROCESS_MODE_ALWAYS
	touch.visible = _mobile()
	layer = 25
	process_mode = Node.PROCESS_MODE_INHERIT
	set_physics_process(true)
	_layout()
	get_tree().paused = false


func _input(event: InputEvent) -> void:
	if GameSession.daily_day < 0 or GameSession._loading.visible:
		return
	if _results != null and event is InputEventScreenTouch and event.pressed:
		PlatformCaps.note_screen_touch()
	var keyboard: bool = event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_R and not event.is_command_or_control_pressed() and not event.alt_pressed
	var pad: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y
	if keyboard or pad:
		if keyboard:
			PlatformCaps.note_keyboard_gameplay()
		GameSession.note_device(event)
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
	_banner.position = Vector2(safe.get_center().x - width / 2.0, safe.position.y - 8)


func _physics_process(_delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	var daily: DailyRun = player.daily
	if GameSession.daily_day < 0 or sim == null or daily == null or GameSession._loading.visible:
		return
	if not daily.watching:
		if sim.daily_elapsed == 1:
			GameSession.stats.play.start_daily(GameSession.daily_day != DailySpots.day_now(), not _chase.rival.is_empty())
		if sim.tricks.award > 0:
			GameSession.stats.play.landed()
		if daily.finished(sim):
			GameSession.stats.play.finish(sim.tricks.best_combo, _chase.before, _chase.target)
		_chase.observe(sim, daily.finished(sim))
	if daily.finished(sim):
		_finish(sim, daily)
		return
	_retry.text = "Retry" if _mobile() else ("Y   Retry" if GameSession.using_gamepad else "R   Retry")
	if daily.watching:
		_retry.text = "Skate"
	_flash = 32 if sim.tricks.award > 0 and sim.tricks.award == sim.tricks.best_combo else maxi(0, _flash - 1)
	_banner.queue_redraw()


func _text(value: String, x: float, y: float, width: float, size: int, color: Color, font := UiChrome.BOLD) -> void:
	var measured := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if measured > width:
		size = maxi(12, floori(size * width / measured))
	_banner.draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _draw_banner() -> void:
	var sim: PlayerSim = player.get_sim()
	var daily: DailyRun = player.daily
	if GameSession.daily_day < 0 or sim == null or daily == null or daily.finished(sim):
		return
	var best := sim.tricks.best_combo
	var index := _chase.medal(best)
	var remaining := daily.duration - sim.daily_elapsed
	var clock := PINK if remaining <= 300 and not daily.watching else UiChrome.highlight
	var panel := Color(UiChrome.panel, 0.84)
	_banner.draw_rect(Rect2(0, 0, 100, HEIGHT), panel)
	_banner.draw_rect(Rect2(100, 0, 414, HEIGHT), Color(UiChrome.ink, 0.80))
	_banner.draw_rect(Rect2(514, 0, 140, HEIGHT), UiChrome.accent if _flash else panel)
	_text("0:%02d" % ceili(remaining / 60.0), 0, 44, 100, 34, clock, DISPLAY)
	var spot: String = _spot.name
	if daily.watching:
		_text("LINE REPLAY", 100, 20, 414, 16, UiChrome.accent)
		_text(spot.to_upper(), 110, 52, 394, 28, PAPER, DISPLAY)
	else:
		var reached := _chase.gap(best) == 0
		var target_color := UiChrome.accent if reached else UiChrome.highlight
		var goal := "PRIOR BEST" if _chase.before else "BRONZE"
		if not _chase.rival.is_empty():
			goal = "RIVAL"
			spot = _chase.rival.name
		_text(goal, 104, 20, 140, 16, target_color)
		_text(str(_chase.target), 104, 53, 140, 29, PAPER, DISPLAY)
		_banner.draw_line(Vector2(248, 8), Vector2(248, 52), Color("#635595"), 2)
		_text(spot.to_upper(), 258, 20, 246, 16, Color("#dedaf9"))
		_text(_chase.status(best), 258, 52, 246, 27, UiChrome.accent if _chase.can_land or reached else PAPER, DISPLAY)
	var title: String = "BEST LINE" if index < 0 else ParkGoals.MEDALS[index].to_upper()
	var color: Color = PAPER if index < 0 else MEDALS[index]
	_text(title, 514, 20, 140, 16, UiChrome.ink if _flash else color)
	_text(str(best), 518, 53, 132, 29, UiChrome.ink if _flash else UiChrome.accent, DISPLAY)
	_banner.draw_rect(Rect2(0, HEIGHT, WIDTH, 4), UiChrome.panel)
	_banner.draw_rect(Rect2(0, HEIGHT, WIDTH * remaining / daily.duration, 4), clock)
	if sim.daily_elapsed == 0 and not daily.watching:
		_banner.draw_rect(Rect2(0, HEIGHT + 4, WIDTH, 34), Color(UiChrome.ink, 0.82))
		var tip := "Arrows to steer. F to flip. Best combo wins."
		if _mobile():
			tip = "Steer on the left. Swipe on the right to flip."
		elif GameSession.using_gamepad:
			tip = "Left stick to steer. Flick the right stick to flip."
		_text(tip, 8, HEIGHT + 28, WIDTH - 16, 20, PAPER)


func _finish(sim: PlayerSim, daily: DailyRun) -> void:
	set_physics_process(false)
	_banner.hide()
	_retry.hide()
	var mobile := _mobile()
	touch.hide()
	touch.process_mode = Node.PROCESS_MODE_DISABLED
	$"../TrickHud".hide()
	layer = 115
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dim.show()
	_results = VBoxContainer.new()
	_results.name = "Results"
	_results.add_theme_constant_override("separation", 14)
	_dim.add_child(_results)
	var best := sim.tricks.best_combo
	var medal := _chase.medal(best)
	var heading := "DAILY SPOT" if not daily.watching else "LINE REPLAY"
	_result_label(heading + "    /    " + _spot.name.to_upper(), 24, PAPER)
	if daily.invalid:
		_result_label("REPLAY UNAVAILABLE", 56, PINK, DISPLAY)
		_result_label("This line could not be reproduced.", 22, PAPER)
	else:
		var title: String = "BEST LINE" if not daily.watching else "REPLAY SCORE"
		if not daily.watching and best > _chase.before:
			title = "NEW PERSONAL BEST"
		if medal >= 0:
			title += "    /    " + ParkGoals.MEDALS[medal].to_upper()
		_result_label(title, 26, MEDALS[medal] if medal >= 0 else UiChrome.highlight)
		_result_label(str(best), 80, UiChrome.accent, DISPLAY)
		if best > 0:
			_result_label($"../TrickHud".best_line, 21, PAPER)
		if not daily.watching:
			var stats := _chase.result(best)
			if not stats.is_empty():
				_result_label(stats, 22, PAPER)
			_result_label(_chase.tip(best, mobile, GameSession.using_gamepad, _spot.hint),
					23, UiChrome.highlight)
	var record := maxi(_chase.before, best)
	var retry := _action("Skate this spot" if daily.watching else "Retry", _restart)
	if not daily.watching and record > 0:
		if not _chase.rival.is_empty() and _chase.gap(record) > 0:
			retry.text = "Retry    /    Beat %d" % _chase.target
			_action("Chase your best    /    %d" % record, _restart_against.bind({}))
		else:
			retry.text = "Retry    /    Beat %d" % record
			var rival := DailyChase.next_rival(GameSession.daily_rivals, record)
			if not rival.is_empty():
				_action("Chase %s    /    %d" % [rival.name, rival.score], _restart_against.bind(rival))
	_action("Back to Daily Spot", GameSession.daily_back)
	_layout()
	retry.grab_focus()
	get_tree().paused = true


func _action(title: String, action: Callable) -> Button:
	var button := Button.new()
	UiChrome.apply_menu_button(button, 28, Vector2(520, 88))
	button.text = title
	button.pressed.connect(action)
	_results.add_child(button)
	return button


func _result_label(value: String, size: int, color: Color, font := UiChrome.BOLD) -> void:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	_results.add_child(label)
