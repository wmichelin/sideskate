class_name AudioControls
extends Control
## Shared by the title screen and the paused game. Keep the same mix in both.

signal settings_toggled(open: bool)

var settings := Button.new()
var mute := Button.new()
var shortcuts := VBoxContainer.new()
var _page := ColorRect.new()
var _panel := VBoxContainer.new()
var _page_mute := Button.new()
var _info := Button.new()
var _notices: GameNotices
var _game := HSlider.new()
var _music := HSlider.new()
var _warning: Label
var _safe := Rect2()


func _ready() -> void:
	name = "AudioControls"
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(shortcuts)
	shortcuts.add_theme_constant_override("separation", 12)
	_button(shortcuts, settings, "Settings", open_settings, 184)
	_button(shortcuts, mute, "Mute", _toggle_mute, 184)
	_page.color = Color(UiChrome.ink, 0.97)
	add_child(_page)
	_page.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_page.hide()
	_page.add_child(_panel)
	_panel.add_theme_constant_override("separation", 16)
	var title := _label(_panel, "SETTINGS", 62)
	title.add_theme_font_override("font", preload("res://assets/street/Anton-Regular.ttf"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slider(_game, "Game", UiChrome.accent)
	_slider(_music, "Music", UiChrome.highlight)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 20)
	_panel.add_child(actions)
	_button(actions, _page_mute, "Mute", _toggle_mute, 200, 24)
	_button(actions, _info, "Privacy & credits", _open_notices, 280, 24)
	_button(actions, Button.new(), "Back", close_settings, 200, 24)
	# The wide slider can otherwise win Godot's left/right focus search.
	_music.focus_neighbor_bottom = _music.get_path_to(_info)
	var buttons := actions.get_children()
	for i in buttons.size():
		var button: Button = buttons[i]
		button.focus_neighbor_left = button.get_path_to(buttons[i - 1])
		button.focus_neighbor_right = button.get_path_to(buttons[(i + 1) % buttons.size()])
		button.focus_neighbor_top = button.get_path_to(_music)
	_warning = _label(self, "", 20)
	_warning.mouse_filter = MOUSE_FILTER_IGNORE
	_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning.add_theme_color_override("font_color", UiChrome.highlight)
	var caution := UiChrome.button_style(UiChrome.ink, UiChrome.highlight)
	caution.content_margin_left = 6
	caution.content_margin_right = 6
	_warning.add_theme_stylebox_override("normal", caution)
	visibility_changed.connect(_sync_warning)
	_sync_mute()
	_layout()


func _button(parent: Control, button: Button, caption: String, action: Callable, width: float, font_size := 26) -> void:
	button.text = caption
	UiChrome.apply_menu_button(button, font_size, Vector2(width, 88))
	parent.add_child(button)
	button.pressed.connect(action)


func _label(parent: Control, caption: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_override("font", UiChrome.BOLD)
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _slider(slider: HSlider, caption: String, color: Color) -> void:
	var row := HBoxContainer.new()
	_panel.add_child(row)
	_label(row, caption, 32).size_flags_horizontal = SIZE_EXPAND_FILL
	var percent := _label(row, "", 32)
	percent.modulate = color
	slider.name = caption + "Volume"
	slider.accessibility_name = caption + " volume"
	slider.custom_minimum_size = Vector2(720, 88)
	slider.scrollable = false
	slider.focus_entered.connect(slider.queue_redraw)
	slider.focus_exited.connect(slider.queue_redraw)
	slider.draw.connect(func():
		if slider.has_focus():
			slider.draw_rect(Rect2(Vector2.ZERO, slider.size).grow(2), Color(color, 0.6), false, 2.0))
	slider.step = 1
	for state in ["grabber", "grabber_highlight"]:
		slider.add_theme_icon_override(state, preload("res://assets/audio/knob.svg"))
	for state in ["slider", "grabber_area", "grabber_area_highlight"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#49406f") if state == "slider" else color
		style.content_margin_top = 8
		style.content_margin_bottom = 8
		style.set_corner_radius_all(8)
		slider.add_theme_stylebox_override(state, style)
	_panel.add_child(slider)
	slider.value_changed.connect(func(value: float):
		percent.text = "%d%%" % int(value)
		if slider == _game:
			GameSession.audio.game_level = int(value)
		else:
			GameSession.audio.music_level = int(value)
		GameSession.audio.apply_levels())
	slider.drag_ended.connect(func(changed: bool):
		if changed:
			GameSession.audio.save()
			_sync_warning())
	slider.value = GameSession.audio.game_level if slider == _game else GameSession.audio.music_level
	percent.text = "%d%%" % int(slider.value)


func _toggle_mute() -> void:
	GameSession.audio.toggle_mute()
	_sync_mute()
	_sync_warning()


func _sync_mute() -> void:
	mute.text = "Unmute" if GameSession.audio.muted else "Mute"
	_page_mute.text = "Unmute all" if GameSession.audio.muted else "Mute all"


func _sync_warning() -> void:
	if not is_visible_in_tree():
		return
	var park := not is_open() and GameSession.daily_day < 0 and GameSession.progress.save_failed
	_warning.text = UiChrome.save_warning(park, GameSession.audio.save_failed, " " if is_open() else "\n")
	_warning.visible = _notices == null and not _warning.text.is_empty()
	if not _warning.visible:
		return
	# Keep the sliders and buttons stationary if saving fails mid-gesture.
	_warning.scale = shortcuts.scale
	_warning.size = Vector2(720 if is_open() else 184, 0)
	if is_open():
		_warning.position = _panel.position + Vector2(0, _panel.size.y + 16) * _panel.scale
	else:
		_warning.position = shortcuts.position + Vector2(0, 200) * shortcuts.scale


func is_open() -> bool:
	return _page.visible


func open_settings() -> void:
	shortcuts.hide()
	_page.show()
	settings_toggled.emit(true)
	_layout()
	_game.grab_focus()


func _open_notices() -> void:
	_panel.hide()
	_notices = GameNotices.new()
	_notices.closed.connect(_close_notices)
	_page.add_child(_notices)
	_layout()


func _close_notices() -> void:
	_notices.hide()
	_notices.queue_free()
	_notices = null
	_panel.show()
	_sync_warning()
	_info.grab_focus()


func close_settings() -> void:
	if _notices != null:
		_close_notices()
	GameSession.audio.save()
	_page.hide()
	shortcuts.show()
	_sync_warning()
	settings_toggled.emit(false)
	settings.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if is_open() and (event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel")):
		if _notices != null:
			_close_notices()
		else:
			close_settings()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if is_visible_in_tree() and _safe != UiChrome.safe_area(get_viewport()):
		_layout()


func _layout() -> void:
	_safe = UiChrome.safe_area(get_viewport())
	var fit := minf(_safe.size.x / 1280.0, _safe.size.y / 720.0)
	shortcuts.scale = Vector2.ONE * fit
	shortcuts.position = Vector2(_safe.end.x - 212 * fit, _safe.position.y + 28 * fit)
	_panel.reset_size()
	_panel.scale = Vector2.ONE * fit
	_panel.position = _safe.get_center() - _panel.size * fit / 2.0
	if _notices != null:
		_notices.scale = Vector2.ONE * fit
		_notices.position = _safe.get_center() - _notices.size * fit / 2.0
	_sync_warning()
