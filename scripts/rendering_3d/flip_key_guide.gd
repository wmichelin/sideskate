class_name FlipKeyGuide
extends PanelContainer
## Show the paired shortcuts at rest and during a jump, clear the view while cruising.

var _hint := Label.new()
var _names: Array[Label] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_bottom = -18
	var style := UiChrome.button_style(Color(UiChrome.ink, 0.91), UiChrome.ink)
	style.set_border_width_all(0)
	add_theme_stylebox_override("panel", style)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 7)
	add_child(stack)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_override("font", UiChrome.BOLD)
	_hint.add_theme_color_override("font_color", UiChrome.highlight)
	stack.add_child(_hint)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 24)
	stack.add_child(grid)
	_names.resize(KeyboardFlips.TRICKS.size())
	for i in [0, 2, 4, 6, 1, 3, 5, 7]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		grid.add_child(row)
		var key := Label.new()
		key.text = str(i + 1)
		key.custom_minimum_size.x = 25
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key.add_theme_font_override("font", UiChrome.BOLD)
		key.add_theme_color_override("font_color", UiChrome.ink)
		var cap := StyleBoxFlat.new()
		cap.bg_color = UiChrome.accent
		cap.set_corner_radius_all(4)
		key.add_theme_stylebox_override("normal", cap)
		row.add_child(key)
		var label := Label.new()
		label.text = TrickRun.NAMES[KeyboardFlips.TRICKS[i]]
		row.add_child(label)
		_names[i] = label


func show_keys(sim: PlayerSim, selection: int) -> void:
	var air := sim.state.is_airborne()
	visible = air or sim.ollie_charge > 0 or sim.state.tangent_velocity.length() < 1.0
	if not visible:
		return
	var run := sim.tricks
	if air:
		selection = run.queued if run.queued != TrickRun.NONE else run.active
		if run.queued != TrickRun.NONE:
			_hint.text = "Next  ·  " + TrickRun.NAMES[run.queued]
		elif not run.can_swipe(sim.state, sim.query):
			_hint.text = "Get ready to land"
		elif run.active > TrickRun.Kind.OLLIE:
			_hint.text = "Tap 1–8 again to link another flip"
		else:
			_hint.text = "Tap 1–8 to flip in the air"
	elif selection != TrickRun.NONE:
		_hint.text = "%s ready  ·  Release Space to jump" % TrickRun.NAMES[selection]
	else:
		_hint.text = "Hold Space  ·  Tap 1–8 for a flip  ·  Release Space to jump"
	for i in _names.size():
		_names[i].modulate = UiChrome.highlight if KeyboardFlips.TRICKS[i] == selection else Color.WHITE
