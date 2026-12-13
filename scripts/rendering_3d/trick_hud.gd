extends CanvasLayer
## Read the completed tick, including one-tick awards even at low render FPS.

@onready var player: Node = $"../Player"
@onready var guide: CanvasLayer = $"../LineGuide"
@onready var touch: TouchControls = $"../TouchControls"
var _caption := Label.new()
var _score := Label.new()
var _charge := ColorRect.new()
var _card := PanelContainer.new()
var _feedback := 0.0


func _ready() -> void:
	layer = 23
	process_physics_priority = 12
	add_child(_card)
	_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.offset_top = -36
	_card.offset_bottom = -36
	var style := UiChrome.button_style(UiChrome.INK, UiChrome.INK)
	style.set_corner_radius_all(5)
	style.border_color = UiChrome.MINT
	style.set_border_width_all(0)
	style.border_width_left = 5
	_card.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	_card.add_child(row)
	for label in [_caption, _score]:
		row.add_child(label)
		label.add_theme_font_override("font", UiChrome.BOLD)
		label.add_theme_font_size_override("font_size", 19)
	_score.add_theme_color_override("font_color", UiChrome.GOLD)
	_charge.color = UiChrome.GOLD
	_charge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_charge)


func _physics_process(delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null:
		return
	var run := sim.tricks
	_feedback = maxf(0.0, _feedback - delta)
	_score.text = "%05d" % run.score
	var active := run.active != TrickRun.NONE
	if guide.visible or sim.state.falling or not sim.state.alive:
		_feedback = 0
		visible = false
		return
	visible = true
	var mobile := touch.is_overlay_active()
	var can_flip := run.can_swipe(sim.state, sim.query) if mobile else run.can_flip(sim.state.velocity.z)
	if sim.ollie_charge > 0.0 or can_flip or (active and run.progress == 0.0):
		_feedback = 0.0
	if mobile and touch.aimed_trick() != TrickRun.NONE:
		_show(TrickRun.NAMES[touch.aimed_trick()], UiChrome.MINT)
	elif run.award > 0:
		var spin := "%d° " % (run.half_turns * 180) if run.half_turns else ""
		_show(spin + TrickRun.NAMES[run.landed] + "   +" + str(run.award), UiChrome.MINT)
		_feedback = 1.0
	elif run.too_late:
		_show("Flip earlier", UiChrome.GOLD)
		_feedback = 0.45
	elif _feedback <= 0.0 or (active and run.active != TrickRun.Kind.OLLIE):
		var flip := "Swipe up" if mobile else ("Square" if GameSession.using_gamepad else "F")
		if active or run.launch_speed > 0.0 or can_flip:
			var hint := "   ·   %s to kickflip" % flip if can_flip else ""
			if mobile and active and run.active > TrickRun.Kind.OLLIE:
				hint = "   ·   Swipe again" if can_flip else ""
				if run.chain.size() > 1:
					hint = "   ·   %d tricks" % run.chain.size()
			var launch := "Air-out" if sim.state.is_hanging() else "Air"
			_show((TrickRun.NAMES[run.active] if active else launch) + hint, UiChrome.GOLD)
		elif mobile:
			if sim.state.is_airborne():
				_show("Hold ← or → on the left to spin", UiChrome.MINT)
			elif sim.ollie_charge > 0.0:
				_show("Lift to ollie  ·  Swipe to flip", UiChrome.GOLD)
			else:
				_show("Hold Ollie  ·  Lift or swipe", Color.WHITE)
		else:
			var pop := "Cross" if GameSession.using_gamepad else "Space"
			_show("%s  Ollie   →   %s  Kickflip" % [pop, flip], Color.WHITE)
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2.ONE * (1.0 + 0.12 * smoothstep(0.82, 1.0, _feedback))
	_charge.position = _card.position + Vector2(0, _card.size.y)
	_charge.size = Vector2(_card.size.x * sim.ollie_charge, 4)


func _show(text: String, color: Color) -> void:
	if _caption.text == text:
		return
	_caption.text = text
	_caption.add_theme_color_override("font_color", color)
