extends CanvasLayer
## Read the completed tick, including one-tick awards even at low render FPS.

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const MOVE_SIZE := 23
const GAP := 18

@onready var player: Node = $"../Player"
@onready var guide: CanvasLayer = $"../LineGuide"
@onready var touch: TouchControls = $"../TouchControls"
var _caption := Label.new()
var _score := Label.new()
var _math := Label.new()
var _charge := ColorRect.new()
var _card := PanelContainer.new()
var _keys := FlipKeyGuide.new()
var _feedback := 0.0
var _medal_time := 0.0
var _medal_text := ""
var _objective := ""
var best_line := ""
var _rolled := false
var _card_safe := Rect2()
var _card_lower := false


func _ready() -> void:
	layer = 23
	player.medals_earned.connect(_celebrate)
	process_physics_priority = 12
	add_child(_keys)
	add_child(_card)
	_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.offset_top = 22
	_card.offset_bottom = 22
	var style := UiChrome.button_style(Color(UiChrome.ink, 0.79), UiChrome.ink)
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.border_width_bottom = 3
	style.border_color = UiChrome.accent
	style.skew = Vector2(0.16, 0)
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	_card.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", GAP)
	_card.add_child(row)
	for label: Label in [_score, _caption, _math]:
		row.add_child(label)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", DISPLAY)
		label.uppercase = true
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_font_size_override("font_size", 19 if label == _score else MOVE_SIZE)
	_score.add_theme_color_override("font_color", UiChrome.highlight)
	_charge.color = UiChrome.accent
	_charge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_charge)


func _celebrate(flags: int) -> void:
	var earned := PackedStringArray()
	for i in 3:
		if flags & (1 << i):
			earned.append(ParkGoals.MEDALS[i])
	# Use glyphs in Anton. A system fallback search for the check mark
	# used to block the first medal during a landing.
	_medal_text = " + ".join(earned) + " earned"
	_medal_time = 2.5
	_objective = ""


func _physics_process(delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null:
		return
	var run := sim.tricks
	var daily := sim.daily_elapsed >= 0
	if sim.daily_elapsed == 0:
		_feedback = 0.0
		best_line = ""
	var watching: bool = daily and player.daily.watching
	var lower := guide.visible or sim.trick_match != null or daily
	_feedback = maxf(0.0, _feedback - delta)
	_medal_time = maxf(0.0, _medal_time - delta)
	var score := "SCORE   %05d" % run.score
	var speed := sim.state.tangent_velocity.length() if sim.carving else absf(sim.state.tangent_velocity.x)
	_rolled = _rolled or speed > 50.0
	if GameSession.rear_view and not _rolled and not lower:
		if sim.model.plaza != null:
			score = "Hold Ollie to roll    ·    Lift at gold    ·    Hold again to link"
		else:
			score = "↑  Push once     ← →  Carve     ↓  Brake     ·     Pause to switch views"
	elif _medal_time > 0.0:
		score += "     " + _medal_text
	elif not daily and sim.trick_match == null and sim.goals != null and _feedback <= 0 and sim.state.is_grounded() and not sim.ollie_charge:
		if _objective.is_empty():
			_objective = "All medals earned"
			var flags: int = GameSession.progress.record(sim.model.name).medals
			for i in 3:
				if not (flags & (1 << i)):
					_objective = ParkGoals.MEDALS[i] + "  ·  " + ParkGoals.TASKS[sim.model.name][i]
					break
		score += "      " + _objective
	visible = not sim.state.falling and sim.state.alive
	if not visible:
		_feedback = 0
		return
	var mobile := touch.is_overlay_active()
	var swipe := mobile or GameSession.using_trackpad
	var aimed: int = touch.aimed_trick() if swipe else player.keyboard_flips.selected
	if watching:
		aimed = TrickRun.NONE
	if mobile or GameSession.using_gamepad or lower:
		_keys.hide()
	else:
		_keys.show_keys(sim, aimed, player)
	# Preserve banked feedback until the timer expires. Only publish each
	# final label once, so a held combo won't invalidate layout every tick.
	var caption := _caption.text
	var points := _math.text
	if aimed != TrickRun.NONE:
		_feedback = 0
		caption = TrickRun.NAMES[aimed]
		points = ""
	elif run.award > 0 or not run.parts.is_empty() or run.active != TrickRun.NONE or run.last_grab != TrickRun.NONE:
		_feedback = 1.4 if run.award > 0 else 0.0
		var line := run.combo(sim.state.spin_yaw if sim.state.is_airborne() else 0.0)
		# Manuals can link arbitrarily long lines. Keep the newest moves in view.
		var names: Array = line.names
		# Keep the original recorded combo name for replay compatibility.
		for i in names.size():
			if names[i] == "Grind":
				names[i] = "50-50 Grind"
		caption = " + ".join(names) if names.size() <= 4 else "… + " + " + ".join(names.slice(-3))
		if daily and run.award > 0 and run.award == run.best_combo:
			best_line = caption
		points = ""
		if line.points > 0:
			points = "%d × %d    %s%d PTS" % [line.points, line.multiplier, "+" if run.award else "", line.total]
	elif run.too_late:
		caption = "Flip earlier"
		points = ""
		_feedback = 0.45
	elif _feedback <= 0 or sim.ollie_charge > 0:
		caption = ""
		points = ""
		if watching:
			caption = "Charging" if sim.ollie_charge > 0.0 else ""
		elif not guide.visible:
			# The training card already explains the next input.
			if sim.ollie_charge > 0.0:
				caption = "Lift to ollie  ·  Swipe to flip" if swipe else "Release to ollie"
			elif sim.state.is_airborne():
				caption = "Swipe to grab" if swipe else ("Right stick to grab" if GameSession.using_gamepad else "1–8 to grab")
	_set_labels(score, caption, points, lower, daily)
	_math.modulate = UiChrome.accent if _feedback > 0 else UiChrome.highlight
	_charge.visible = not guide.visible and _card.visible
	_card.scale = Vector2.ONE * (1.0 + 0.04 * smoothstep(1.20, 1.4, _feedback))
	_charge.size = Vector2(_card.size.x * sim.ollie_charge, 4)


func _set_labels(score: String, caption: String, points: String, lower: bool, daily: bool) -> void:
	var safe := UiChrome.safe_area(get_viewport())
	var show_score := not daily and (not lower or not points.is_empty())
	if _card_safe == safe and _card_lower == lower and _score.visible == show_score \
			and _caption.text == caption and _score.text == score and _math.text == points:
		return
	_card_safe = safe
	_card_lower = lower
	_score.text = score
	_caption.text = caption
	_math.text = points
	_caption.visible = not caption.is_empty()
	_math.visible = not points.is_empty()
	_score.visible = show_score
	# Keep even long lines clear of the pause button and screen edges.
	var width := DISPLAY.get_string_size(caption.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, MOVE_SIZE).x
	var limit := minf(760, safe.size.x - 340)
	for label in [_score, _math]:
		if label.visible:
			limit -= label.get_combined_minimum_size().x + GAP
	limit = maxf(128, limit)
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if width > limit else TextServer.AUTOWRAP_OFF
	_caption.custom_minimum_size.x = limit if width > limit else 0.0
	_card.reset_size()
	_card.position.x = safe.get_center().x - _card.size.x * 0.5
	_card.position.y = safe.end.y - _card.size.y - 14 if lower else safe.position.y + 10
	_card.visible = _caption.visible or _score.visible
	_card.pivot_offset = _card.size * 0.5
	_charge.position = _card.position + Vector2(0, _card.size.y)
