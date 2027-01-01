class_name FlipKeyGuide
extends PanelContainer
## Show the paired shortcuts at rest and during a jump, clear the view while cruising.

var _hint := Label.new()
var _names: Array[Label] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Keep the guide clear of the wheels.
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	grow_horizontal = Control.GROW_DIRECTION_END
	offset_left = 18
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
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	stack.add_child(grid)
	_names.resize(KeyboardFlips.TRICKS.size())
	var order := [0, 4, 1, 5, 2, 6, 3, 7]
	for i in order:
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


func show_keys(sim: PlayerSim, selection: int, player: Node) -> void:
	var air := sim.state.is_airborne()
	visible = air or sim.ollie_charge > 0 or sim.state.tangent_velocity.length() < 1.0
	if not visible:
		return
	var run := sim.tricks
	var trackpad := GameSession.using_trackpad
	if air:
		selection = run.grab if run.grab != TrickRun.NONE else run.pending_grab
		_hint.text = "Swipe to grab  ·  Hold to extend" if trackpad else "Tap 1–8 to grab  ·  Hold to extend"
	elif selection != TrickRun.NONE:
		_hint.text = "%s ready  ·  %s to jump" % [TrickRun.NAMES[selection], "Lift" if trackpad else "Release Space"]
	elif trackpad:
		_hint.text = "Hold trackpad  ·  Lift or swipe"
	else:
		_hint.text = "Hold Space  ·  1–8 to flip  ·  Release to jump"
	var mirrored: bool = trackpad and player.mirrored_tricks()
	for i in _names.size():
		var sector: int = KeyboardFlips.SECTORS[i]
		var kind: int = TrickRun.AIR_GRABS[sector] if air else KeyboardFlips.TRICKS[i]
		var arrow := TrickRun.direction(sector, mirrored) + "  " if trackpad else ""
		_names[i].text = arrow + (TrickRun.GRAB_NAMES[kind] if air else TrickRun.NAMES[kind])
		_names[i].modulate = UiChrome.highlight if kind == selection else Color.WHITE
