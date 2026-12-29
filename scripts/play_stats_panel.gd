class_name PlayStatsPanel
extends Control
## A player can inspect the choice without starting a network request.

signal closed

var on_launch := false
var _status: Label
var _notice: Label
var _id: Label
var _back := Button.new()
var _switch := Button.new()
var _copy := Button.new()
var _privacy := Button.new()


func _ready() -> void:
	size = Vector2(1280, 720)
	var title := _text("SHARE PLAY STATS?" if on_launch else "PLAY STATS", 44, 68)
	title.add_theme_font_override("font", preload("res://assets/street/Anton-Regular.ttf"))
	_status = _text("", 67, 32)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.visible = not on_launch
	var why := _text("Help us see where skaters get stuck or try again.", 166, 34)
	why.add_theme_color_override("font_color", UiChrome.accent)
	var body := _text("Share your game modes, results, retries, tutorial progress,\ntrick timing and board choices with GameAnalytics through Cloudflare.\nWe include a random ID for this install, session times, platform and version.\nThe connection may give a rough region. The game never uses GPS.\nPlay stats leave out your name, scores and replay inputs.", 224, 27)
	body.add_theme_font_override("font", preload("res://assets/fonts/DejaVuSans.ttf"))
	body.add_theme_constant_override("line_spacing", 5)
	_notice = _text("", 472 if on_launch else 420, 24)
	_id = _text("", 484, 24)
	_id.add_theme_color_override("font_color", UiChrome.accent)
	_button(_copy, "Copy ID", 960, 464, 204, _copy_id)
	if on_launch:
		_button(_back, "Keep off", 116, 558, 508, closed.emit)
		_button(_switch, "Share stats", 656, 558, 508, _toggle)
		_button(_privacy, "Privacy policy ↗", 842, 50, 322, _open_policy)
		for choice in [_back, _switch]:
			choice.custom_minimum_size.y = 104
			choice.add_theme_font_size_override("font_size", 32)
			choice.focus_neighbor_top = choice.get_path_to(_privacy)
	else:
		_button(_back, "Keep off", 116, 574, 322, closed.emit)
		_button(_privacy, "Privacy policy ↗", 479, 574, 322, _open_policy)
		_button(_switch, "Share stats", 842, 574, 322, _toggle)
		_switch.focus_neighbor_left = _switch.get_path_to(_privacy)
		_back.focus_neighbor_right = _back.get_path_to(_privacy)
		_copy.focus_neighbor_bottom = _copy.get_path_to(_switch)
	GameSession.stats.changed.connect(_sync)
	_sync()
	# Touch starts with equally styled choices. The first D-pad or key
	# press can still navigate from Keep off, even on a phone.
	_back.grab_focus(on_launch and PlatformCaps.should_show_touch_controls() and not GameSession.using_gamepad)


func _draw() -> void:
	draw_line(Vector2(116, 146), Vector2(1164, 146), Color("#49406f"), 2)


func _text(caption: String, y: float, font_size: int) -> Label:
	var label := Label.new()
	label.text = caption
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", UiChrome.BOLD)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#fffbed"))
	label.position = Vector2(116, y)
	label.size.x = 1048
	add_child(label)
	return label


func _button(button: Button, caption: String, x: float, y: float, width: float, action: Callable) -> void:
	button.text = caption
	button.position = Vector2(x, y)
	UiChrome.apply_menu_button(button, 26, Vector2(width, 88))
	button.pressed.connect(action)
	add_child(button)


func _sync() -> void:
	if is_queued_for_deletion():
		return
	var stats := GameSession.stats
	if on_launch and stats.enabled:
		closed.emit()
		return
	_status.text = "ON" if stats.enabled else "OFF"
	_status.add_theme_color_override("font_color", UiChrome.accent if stats.enabled else UiChrome.highlight)
	_back.text = "Back" if stats.enabled else ("Cancel" if stats.checking else "Keep off")
	_switch.text = "Turn off" if stats.enabled else ("Connecting…" if stats.checking else "Share stats")
	if stats.erase_failed:
		_switch.text = "Retry removal"
	_switch.disabled = stats.checking
	_copy.visible = stats.enabled
	_id.visible = stats.enabled
	_id.text = "Stats ID   " + stats.player_id() if stats.enabled else ""
	if not stats.message.is_empty():
		_notice.text = stats.message
	elif on_launch:
		_notice.text = "Optional. Play every mode either way. Change this in Settings → Play stats."
	elif stats.enabled:
		_notice.text = "Save your ID for data requests. Turning off clears it and stops sharing."
	else:
		_notice.text = "Optional. All modes work either way. Turn it off here anytime."
	_notice.add_theme_color_override("font_color", UiChrome.highlight)
	if stats.checking:
		_back.grab_focus()


func _toggle() -> void:
	if GameSession.stats.enabled or GameSession.stats.erase_failed:
		GameSession.stats.turn_off()
		if GameSession.stats.erase_failed:
			_back.grab_focus()
		else:
			# A second tap at this spot must never opt a player back in.
			_switch.disabled = true
			closed.emit()
	else:
		GameSession.stats.request_sharing()


func _copy_id() -> void:
	var id := GameSession.stats.player_id()
	if not id.is_empty() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(id)
		_notice.text = "Stats ID copied. Keep it private for data requests."
	else:
		_notice.text = "Copy unavailable. Save your ID before turning off."


func _open_policy() -> void:
	if OS.shell_open(GameNotices.POLICY_URL) != OK:
		_notice.text = "See Privacy & credits in Settings for the offline policy."
