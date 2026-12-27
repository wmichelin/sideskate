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
	_banner.size = Vector2(WIDTH, 136)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.draw.connect(_draw_banner)
	add_child(_banner)
	_retry.name = "Retry"
	UiChrome.apply_menu_button(_retry, 22, Vector2(144, UiChrome.touch_size(get_viewport())))
	_retry.focus_mode = Control.FOCUS_NONE
	_retry.pressed.connect(_restart)
	add_child(_retry)
	_dim.color = Color(UiChrome.ink, 0.84)
	add_child(_dim)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.hide()
	_layout()
	get_viewport().size_changed.connect(_layout)


func _restart() -> void:
	if GameSession._loading.visible or GameSession.daily_day < 0 or player.daily == null:
		return
	if not GameSession.can_play_daily(GameSession.daily_day):
		GameSession.daily_back()
		return
	player.retry_daily()
	_chase = DailyChase.new(GameSession.daily_best(), _spot.medals)
	_flash = 0
	if _results == null:
		return
	_dim.hide()
	_results.queue_free()
	_results = null
	_banner.show()
	_retry.show()
	touch.process_mode = Node.PROCESS_MODE_ALWAYS
	touch.visible = PlatformCaps.should_show_touch_controls() and not GameSession.using_gamepad
	layer = 25
	process_mode = Node.PROCESS_MODE_INHERIT
	set_physics_process(true)
	_layout()
	get_tree().paused = false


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
	if GameSession.daily_day < 0 or sim == null or daily == null or GameSession._loading.visible:
		return
	if not daily.watching:
		_chase.observe(sim, daily.finished(sim))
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


func _draw_banner() -> void:
	var sim: PlayerSim = player.get_sim()
	var daily: DailyRun = player.daily
	if GameSession.daily_day < 0 or sim == null or daily == null or daily.finished(sim):
		return
	var best := sim.tricks.best_combo
	var index := _chase.medal(best)
	var remaining := daily.duration - sim.daily_elapsed
	var clock := PINK if remaining <= 300 and not daily.watching else UiChrome.highlight
	_banner.draw_rect(Rect2(0, 0, WIDTH, 80), Color(UiChrome.ink, 0.94))
	_banner.draw_rect(Rect2(0, 0, 118, 80), UiChrome.panel)
	_banner.draw_rect(Rect2(WIDTH - 162, 0, 162, 80), UiChrome.accent if _flash else UiChrome.panel)
	_text("0:%02d" % ceili(remaining / 60.0), 0, 58, 118, 40, clock, DISPLAY)
	var spot: String = _spot.name
	if daily.watching:
		_text("LINE REPLAY", 118, 24, 440, 16, UiChrome.accent)
		_text(spot.to_upper(), 130, 65, 416, 33, PAPER, DISPLAY)
	else:
		var reached := _chase.gap(best) == 0
		var target_color := UiChrome.accent if reached else UiChrome.highlight
		_text("PRIOR BEST" if _chase.before else "BRONZE", 122, 24, 159, 17, target_color)
		_text(str(_chase.target), 125, 66, 154, 37, PAPER, DISPLAY)
		_banner.draw_line(Vector2(283, 14), Vector2(283, 66), Color("#504575"), 2)
		_text(spot.to_upper(), 293, 24, 254, 17, Color("#cec6eb"))
		_text(_chase.status(best), 293, 65, 254, 32, UiChrome.accent if _chase.can_land or reached else PAPER, DISPLAY)
	var title: String = "BEST LINE" if index < 0 else ParkGoals.MEDALS[index].to_upper()
	var color: Color = PAPER if index < 0 else MEDALS[index]
	_text(title, 558, 24, 162, 16, UiChrome.ink if _flash else color)
	_text(str(best), 566, 67, 146, 37, UiChrome.ink if _flash else UiChrome.accent, DISPLAY)
	_banner.draw_rect(Rect2(0, 80, WIDTH, 5), UiChrome.panel)
	_banner.draw_rect(Rect2(0, 80, WIDTH * remaining / daily.duration, 5), clock)
	if sim.daily_elapsed == 0 and not daily.watching:
		_banner.draw_rect(Rect2(0, 85, WIDTH, 44), UiChrome.ink)
		var tip := "Arrows to steer. F to flip. Best combo wins."
		if touch.is_overlay_active():
			tip = "Steer on the left. Swipe on the right to flip."
		elif GameSession.using_gamepad:
			tip = "Left stick to steer. Flick the right stick to flip."
		_text(tip, 8, 114, WIDTH - 16, 20, PAPER)


func _finish(sim: PlayerSim, daily: DailyRun) -> void:
	set_physics_process(false)
	_banner.hide()
	_retry.hide()
	var mobile := touch.is_overlay_active()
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
	var retry := Button.new()
	var back := Button.new()
	for button in [retry, back]:
		UiChrome.apply_menu_button(button, 28, Vector2(520, 88))
		_results.add_child(button)
	retry.text = "Skate this spot" if daily.watching else "Retry"
	if not daily.watching and maxi(_chase.before, best) > 0:
		retry.text = "Retry    /    Beat %d" % maxi(_chase.before, best)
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
