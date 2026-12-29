extends CanvasLayer
## In-level pause overlay. Stops the scene tree; Escape toggles / backs out of Controls.

signal resumed
signal quit_to_menu

const M = preload("res://scripts/sim/school_missions.gd")
const CONTROLS_SCENE := preload("res://scenes/controls_panel.tscn")

@onready var _root: Control = %Root
@onready var _pause_box: VBoxContainer = %PauseBox
@onready var _resume: Button = %ResumeButton
@onready var _controls: Button = %ControlsButton
@onready var _quit: Button = %QuitButton

@onready var _select: Button = %LevelSelectButton
var _audio := AudioControls.new()
var _view: Button
var _picker: ParkPicker
var _spots: LessonPicker
var _thumbs: ThumbGuide
var _from_riding := false
var _prior_selection := ""
var _controls_panel: Control = null
var _goals := Label.new()
var _missions := Button.new()
var _sheet := VBoxContainer.new()
var _safe := Rect2()
var _open: bool = false
var _was_paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.visible = false
	_goals.add_theme_font_override("font", UiChrome.BOLD)
	_goals.add_theme_font_size_override("font_size", 20)
	_goals.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_goals.modulate = UiChrome.highlight
	_root.add_child(_goals)
	_pause_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_missions.text = "Missions"
	_pause_box.add_child(_missions)
	_pause_box.move_child(_missions, 2)
	_missions.pressed.connect(_choose_lesson)
	if GameSession.daily_day >= 0:
		_select.hide()
		_quit.text = "Back to Daily Spot"
	elif GameSession.feel_index >= 0:
		_add_feel_choices()
	elif GameSession.can_change_view:
		# Keep the tutorial and all three medals inside the phone safe area.
		_pause_box.add_theme_constant_override("separation", 7)
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 12)
		_pause_box.add_child(row)
		_pause_box.move_child(row, _controls.get_index())
		_controls.reparent(row)
		_view = Button.new()
		_view.name = "SwitchView"
		_view.pressed.connect(_switch_view)
		row.add_child(_view)
	_root.add_child(_sheet)
	_sheet.add_theme_constant_override("separation", 16)
	_sheet.hide()
	_root.add_child(_audio)
	_audio.settings_toggled.connect(func(open: bool):
		if open:
			_pause_box.hide()
			_goals.hide()
		else:
			_show_pause_root())
	UiChrome.apply_menu_button(_resume)
	UiChrome.apply_menu_button(_controls)
	UiChrome.apply_menu_button(_quit)
	_resume.pressed.connect(close_pause)
	_controls.pressed.connect(_open_controls)
	_quit.pressed.connect(_on_quit)
	_select.pressed.connect(_open_picker)
	hide()


func _switch_view() -> void:
	GameSession.switch_park_view()
	get_node("../Player").cancel_controls()
	close_pause()


func _add_feel_choices() -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = "Restart with "
	label.add_theme_font_override("font", UiChrome.BOLD)
	label.add_theme_font_size_override("font_size", 20)
	row.add_child(label)
	for i in SkateFeel.PROFILES.size():
		var button := Button.new()
		button.text = SkateFeel.PROFILES[i].name
		UiChrome.apply_menu_button(button, 20, Vector2(125, UiChrome.touch_size(get_viewport())))
		if i == GameSession.feel_index:
			button.add_theme_stylebox_override("normal", UiChrome.button_style(UiChrome.ink, UiChrome.accent))
			button.add_theme_color_override("font_color", UiChrome.accent)
		button.pressed.connect(GameSession.restart_with_feel.bind(i))
		row.add_child(button)
	_pause_box.add_child(row)
	_pause_box.move_child(row, 2)


func is_open() -> bool:
	return _open


func open_pause() -> void:
	if _open:
		return
	_open = true
	_goals.text = ""
	_missions.visible = GameSession.can_change_view or GameSession.practising or \
			GameSession.pending_level_path in [GameSession.RAIL_LEVEL, GameSession.SPINE_LEVEL, GameSession.RAILS_LEVEL]
	_missions.text = "All Spots" if GameSession.practising else ("Tutorial" if GameSession.can_change_view else "Missions")
	var player := get_node_or_null("../Player")
	var sim: PlayerSim = player.get_sim() if player != null else null
	if GameSession.daily_day >= 0:
		var medals: Array = GameSession.daily_spot.medals
		_goals.text = "Bronze   %d     /     Silver   %d     /     Gold   %d" % medals
	elif sim != null and sim.goals != null:
		var name_key := sim.model.name
		var flags: int = GameSession.progress.record(name_key).medals
		var lines := PackedStringArray()
		for i in 3:
			var prefix: String = "✓ " if flags & (1 << i) else ""
			lines.append(prefix + ParkGoals.MEDALS[i] + "   ·   " + ParkGoals.TASKS[name_key][i])
		_goals.text = "\n".join(lines)
	_show_pause_root()
	_layout()
	show()
	_root.visible = true
	var tree := get_tree()
	if tree != null:
		_was_paused = tree.paused
		tree.paused = true
	_resume.grab_focus()


func close_pause() -> void:
	if not _open:
		return
	if _audio.is_open():
		_audio.close_settings()
	_close_picker()
	_close_spots(false)
	_close_controls_panel()
	_sheet.hide()
	_open = false
	_root.visible = false
	hide()
	var tree := get_tree()
	if tree != null:
		tree.paused = _was_paused
	resumed.emit()


func _open_picker() -> void:
	_audio.hide()
	_pause_box.hide()
	_goals.hide()
	_prior_selection = GameSession.selected_park
	_picker = ParkPicker.new()
	_root.add_child(_picker)
	_picker.closed.connect(_close_picker)
	_layout()


func _close_picker() -> void:
	if _picker == null:
		return
	_picker.hide()
	_picker.queue_free()
	_picker = null
	GameSession.selected_park = _prior_selection
	_show_pause_root()
	_layout()
	_select.grab_focus()


func _choose_lesson() -> void:
	if GameSession.practising:
		open_spots()
	elif GameSession.can_change_view:
		GameSession.start_training()
	else:
		_open_sheet()


func open_spots() -> void:
	if _spots != null or not GameSession.practising:
		return
	_from_riding = not _open
	open_pause()
	_audio.hide()
	_pause_box.hide()
	_goals.hide()
	_spots = LessonPicker.new()
	_spots.closed.connect(_close_spots)
	_spots.guide_requested.connect(_open_thumbs)
	_root.add_child(_spots)
	_layout()


func _open_thumbs() -> void:
	_spots.hide()
	_thumbs = ThumbGuide.new()
	_thumbs.finished.connect(_close_thumbs)
	_root.add_child(_thumbs)


func _close_thumbs() -> void:
	_thumbs.hide()
	_thumbs.queue_free()
	_thumbs = null
	_spots.show()
	_spots.guide.grab_focus()


func _close_spots(resume := true) -> void:
	if _thumbs != null:
		_close_thumbs()
	if _spots == null:
		return
	_spots.hide()
	_spots.queue_free()
	_spots = null
	if not resume:
		return
	if _from_riding:
		close_pause()
	else:
		_show_pause_root()
		_missions.grab_focus()


func toggle_pause() -> void:
	if _thumbs != null:
		_close_thumbs()
		return
	if _spots != null:
		_close_spots()
		return
	if _audio.is_open():
		_audio.close_settings()
		return
	if _picker != null:
		_close_picker()
		return
	if _sheet.visible:
		_close_sheet()
		return
	if _controls_panel != null and is_instance_valid(_controls_panel) and _controls_panel.visible:
		_close_controls_panel()
		_show_pause_root()
		_resume.grab_focus()
		return
	if _open:
		close_pause()
	else:
		open_pause()


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	# Controls panel owns Esc while visible (Back).
	if _controls_panel != null and is_instance_valid(_controls_panel) and _controls_panel.visible:
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		toggle_pause()
		get_viewport().set_input_as_handled()


func _show_pause_root() -> void:
	_audio.show()
	_goals.visible = not _goals.text.is_empty()
	_pause_box.visible = true


func _open_controls() -> void:
	_audio.hide()
	_goals.hide()
	_pause_box.visible = false
	if _controls_panel == null or not is_instance_valid(_controls_panel):
		_controls_panel = CONTROLS_SCENE.instantiate() as Control
		_root.add_child(_controls_panel)
		_controls_panel.closed.connect(_on_controls_closed)
	_controls_panel.visible = true


func _on_controls_closed() -> void:
	_close_controls_panel()
	_show_pause_root()
	_controls.grab_focus()


func _close_controls_panel() -> void:
	if _controls_panel != null and is_instance_valid(_controls_panel):
		_controls_panel.visible = false


func _on_quit() -> void:
	if _audio.is_open():
		_audio.close_settings()
	_close_picker()
	_close_spots(false)
	_close_controls_panel()
	_sheet.hide()
	_open = false
	_root.visible = false
	hide()
	var tree := get_tree()
	if tree != null:
		tree.paused = false
	quit_to_menu.emit()


func _process(_delta: float) -> void:
	if _open and _safe != UiChrome.safe_area(get_viewport()):
		_layout()


func _layout() -> void:
	_safe = UiChrome.safe_area(get_viewport())
	if _spots != null:
		_spots.arrange(_safe)
		return
	if _picker != null:
		var fit := minf(_safe.size.x / 1280.0, _safe.size.y / 720.0)
		_picker.scale = Vector2.ONE * fit
		_picker.position = _safe.get_center() - _picker.size * fit / 2
		_picker.queue_redraw()
		return
	var height := UiChrome.touch_size(get_viewport(), 44 if _view != null else 48)
	for button in [_resume, _controls, _missions, _select, _quit]:
		UiChrome.apply_menu_button(button, 26, Vector2(500, height))
	if _view != null:
		_view.text = "Use Side View" if GameSession.rear_view else "Use Rear View"
		for button in [_controls, _view]:
			UiChrome.apply_menu_button(button, 23, Vector2(244, height))
	_goals.reset_size()
	_pause_box.reset_size()
	var extra := _goals.size.y + 26.0 if _goals.visible else 0.0
	_pause_box.position = _safe.get_center() - (_pause_box.size + Vector2(0, extra)) * 0.5
	_goals.position = Vector2(_safe.get_center().x - _goals.size.x / 2, _pause_box.get_rect().end.y + 26)
	_sheet.reset_size()
	_sheet.position = _safe.get_center() - _sheet.size / 2


func _objective(id: int, run: TrickRun) -> String:
	match id:
		M.ROLL: return "Roll, then brake to a stop"
		M.OLLIE: return "Jump and land on the flat"
		M.FLIP: return "Land a swipe trick"
		M.GRIND: return "Hold ↑ or ↓ as you jump off the curb"
		M.GRAB: return "Land any grab"
		M.LINK: return "Flip into a grab in one jump"
		M.FIFTY: return "Land a straight grind"
		M.SLIDE: return "Catch the rail sideways"
		M.EXIT: return "Flip off a rail and land"
		M.CHAIN: return "Grind → manual → grind"
		M.CHANGE: return "Switch trucks on the curb"
		M.TRIO: return "Land 3 different grabs   %d/3" % mini(3, GameSession.training.grab_count())
		M.TRANSFER: return "Cross a spine and land"
		M.SPIN: return "Land a half-turn in the air"
		M.WALL: return "Ride the wall and land"
		M.COMBO: return "Best combo   %d / %d" % [run.best_combo, M.COMBO_TARGET]
		M.SCORE: return "Session   %d / %d" % [run.score, M.SCORE_TARGET]
	return ""


func open_missions() -> void:
	open_pause()
	_open_sheet()


func _open_sheet() -> void:
	_audio.hide()
	_pause_box.hide()
	for child in _sheet.get_children():
		child.free()
	var progress := GameSession.training
	var title := Label.new()
	var sim: PlayerSim = $"../Player".get_sim()
	var lesson := sim.school.lesson
	var labels := {M.STREET: "01   STREET", M.AIR: "02   SPINES", M.RAILS: "03   RAILS"}
	title.text = "%s     %d / %d     ·     Pick a hint in any order" % [
			labels[lesson],
			M.count(progress.completed & lesson), M.count(lesson)]
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", UiChrome.BOLD)
	title.add_theme_font_size_override("font_size", 28)
	_sheet.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	_sheet.add_child(grid)
	var opened := M.available(progress.completed)
	var run := sim.tricks
	var height := UiChrome.touch_size(get_viewport())
	var size := Vector2(374, maxf(84, height))
	for id in M.NAMES:
		if not id & lesson:
			continue
		var button := Button.new()
		var label: String = M.NAMES[id]
		var detail := _objective(id, run)
		var color := Color("#abbad5")
		if id & progress.completed:
			label = "✓  " + label
			detail = "Complete"
			color = UiChrome.accent
		elif id == progress.pinned:
			label = "★  " + label
		elif id & M.BASICS:
			label += "   ·   Basic"
		button.text = label + "\n" + detail
		button.disabled = not (id & opened)
		UiChrome.apply_menu_button(button, 21, size)
		if id & M.BASICS and not button.disabled:
			button.add_theme_stylebox_override("normal", UiChrome.button_style(UiChrome.ink, UiChrome.accent))
		button.add_theme_color_override("font_disabled_color", color)
		button.add_theme_stylebox_override("disabled", UiChrome.button_style(Color("#181335"), Color("#474275")))
		button.pressed.connect(_pin.bind(id))
		grid.add_child(button)
	var paths := {M.STREET: GameSession.RAIL_LEVEL, M.AIR: GameSession.SPINE_LEVEL, M.RAILS: GameSession.RAILS_LEVEL}
	for id in paths:
		if lesson == id:
			continue
		var other := Button.new()
		other.text = labels[id]
		if not GameSession.can_play(paths[id]):
			other.text += "\nFinish Street" if id == M.AIR else "\nFinish Spines"
			other.disabled = true
		UiChrome.apply_menu_button(other, 21, size)
		other.pressed.connect(_change_lesson.bind(paths[id]))
		grid.add_child(other)
	var back := Button.new()
	back.text = "Back"
	UiChrome.apply_menu_button(back, 24, size)
	back.pressed.connect(_close_sheet)
	grid.add_child(back)
	_sheet.show()
	_layout()
	back.grab_focus()


func _change_lesson(path: String) -> void:
	close_pause()
	GameSession.play_level(path)


func _pin(id: int) -> void:
	GameSession.training.pinned = 0 if GameSession.training.pinned == id else id
	close_pause()


func _close_sheet() -> void:
	_sheet.hide()
	_show_pause_root()
	_missions.grab_focus()
