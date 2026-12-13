extends CanvasLayer
## Displays the completed physics tick. Retry reloads the authored start.

enum Crossing { APPROACH, AIR_OUT, TRANSFER, COMPLETE, MISSED }

@onready var _level: RampLevel = $"../RampLevel"
@onready var _player: Node = $"../Player"
@onready var _markings: ParkMarkings = $"../World3D/ParkMarkings"
@onready var _touch: TouchControls = $"../TouchControls"
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint
@onready var _retry: Button = %Retry
@onready var _charge: ProgressBar = %Charge
@onready var _next_park: Button = %NextPark

@onready var _steps: HBoxContainer = %Steps
@onready var _pause: CanvasLayer = $"../PauseMenu"

var _full_charge := false
var _tried_jump := false
var _warm_step := 0
var _finished := false
var _holding_finish := false
var _settle_ticks := 0
var _crossing := Crossing.APPROACH
var _changing_level := false
var _touch_layout := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	for button in [_retry, _next_park]:
		button.add_theme_font_override("font", UiChrome.BOLD)
		button.add_theme_stylebox_override("hover", UiChrome.button_style(UiChrome.GOLD, UiChrome.GOLD))
		button.add_theme_color_override("font_hover_color", UiChrome.INK)
		button.add_theme_stylebox_override("pressed", UiChrome.button_style(UiChrome.GOLD, UiChrome.GOLD))
		button.add_theme_color_override("font_pressed_color", UiChrome.INK)
	_retry.add_theme_stylebox_override("normal", UiChrome.button_style(Color("#242f4e"), Color("#506080")))
	_next_park.add_theme_stylebox_override("normal", UiChrome.button_style(UiChrome.MINT, UiChrome.MINT))
	_next_park.add_theme_color_override("font_color", UiChrome.INK)
	_retry.pressed.connect(func(): _change_level(_level.level_path))
	_next_park.pressed.connect(_advance)
	_size_controls(false)
	process_physics_priority = 5
	_warm_step = GameSession.warm_up_step


func _input(event: InputEvent) -> void:
	if not visible or _pause.is_open() or _changing_level:
		return
	if _holding_finish and (event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel")):
		_pause.open_pause()
	elif event.is_action_pressed("retry_line"):
		_change_level(_level.level_path)
	elif _next_park.visible and event.is_action_pressed("tutorial_next_park") \
			and not (_player.is_airborne() and event.is_action("flip")):
		_advance()
	else:
		return
	get_viewport().set_input_as_handled()


func _advance() -> void:
	match _level.level_path:
		GameSession.WARM_UP_LEVEL:
			_change_level(GameSession.RAIL_LEVEL)
		GameSession.RAIL_LEVEL:
			_change_level(GameSession.AIR_OUT_LEVEL)
		GameSession.AIR_OUT_LEVEL:
			_change_level(GameSession.SUNSET_LEVEL)


func _change_level(path: String) -> void:
	if not _changing_level and not _pause.is_open():
		_changing_level = true
		get_tree().paused = false
		GameSession.play_level(path)


func _size_controls(touch: bool) -> void:
	_touch_layout = touch
	_title.add_theme_font_size_override("font_size", 24 if touch else 21)
	_hint.add_theme_font_size_override("font_size", 28 if touch else 22)
	for button in [_retry, _next_park]:
		button.add_theme_font_size_override("font_size", 22 if touch else 16)
		button.custom_minimum_size = Vector2(108, 84) if touch else Vector2(104, 44)


func _physics_process(_delta: float) -> void:
	var sim: PlayerSim = _player.get_sim()
	if sim == null or _pause.is_open() or _changing_level:
		return
	var practice := sim.rail_line != null
	var warm_up := _level.level_path == GameSession.WARM_UP_LEVEL
	visible = warm_up or practice or _level.level_path == GameSession.AIR_OUT_LEVEL
	if not visible:
		return
	var touch := _touch.is_overlay_active()
	if touch != _touch_layout:
		_size_controls(touch)
	var pop := "Ollie" if touch else ("Cross" if GameSession.using_gamepad else "Space")
	var grind := "Grind" if touch else ("Triangle" if GameSession.using_gamepad else "R")
	var transfer := "Transfer" if touch else ("R2" if GameSession.using_gamepad else "T")
	_retry.text = "Retry" if touch else ("Retry · Select" if GameSession.using_gamepad else "Retry · Backspace")
	if _holding_finish or _settle_ticks > 0:
		# A fresh steering or ollie press returns to practice in this park.
		if Input.is_action_just_pressed("ollie") or Input.is_action_just_pressed("stick_left") \
				or Input.is_action_just_pressed("stick_right") or Input.is_action_just_pressed("move_left") \
				or Input.is_action_just_pressed("move_right"):
			_settle_ticks = 0
			_holding_finish = false
			get_tree().paused = false
		elif _settle_ticks > 0:
			_settle_ticks -= 1
			if _settle_ticks == 0 and sim.state.is_grounded() and not sim.state.falling:
				_holding_finish = true
				get_tree().paused = true
	_charge.visible = (practice and sim.rail_line.phase == RailLine.Phase.APPROACH) or (warm_up and not sim.state.is_airborne() and _warm_step < 3)
	if warm_up:
		_show_warm_up(sim, pop, touch)
		_next_park.visible = _warm_step == 3
	elif practice:
		_show_tutorial(sim, pop, grind, touch)
		_next_park.visible = _level.level_path == GameSession.RAIL_LEVEL and sim.rail_line.phase == RailLine.Phase.COMPLETE
	else:
		_show_crossing(sim, transfer, touch)
		_next_park.visible = _crossing == Crossing.COMPLETE
	var step := mini(_warm_step, 2) if warm_up else (3 if practice else 4)
	if _next_park.visible:
		if not _finished:
			_finished = true
			# Let the rider and camera settle onto the landing before holding it.
			_settle_ticks = 10
		_touch.show_lesson(TouchControls.Lesson.WARM_UP if warm_up else TouchControls.Lesson.NONE)
		var destination := ["Next · Rail", "Next · Transfer", "Sunset Run"][step - 2] as String
		_next_park.text = destination if touch else destination + (" · Square" if GameSession.using_gamepad else " · Enter")
		if _holding_finish or _settle_ticks > 0:
			_hint.text = "Hold %s to keep skating here." % pop
	else:
		_touch.show_lesson([TouchControls.Lesson.WARM_UP, TouchControls.Lesson.RAIL, TouchControls.Lesson.AIR_OUT][maxi(0, step - 2)])
	_update_steps(step)
	if touch:
		var demo := &""
		if not _finished and not sim.state.falling:
			if warm_up:
				if not sim.state.is_airborne():
					demo = [&"hold", &"up", &"pair"][_warm_step]
				elif _warm_step == 2 and sim.tricks.chain == [TrickRun.Kind.KICKFLIP]:
					demo = &"down"
			elif practice:
				if sim.rail_line.phase == RailLine.Phase.APPROACH:
					demo = &"hold"
				elif sim.rail_line.phase == RailLine.Phase.POPPED:
					demo = &"catch"
			elif _crossing in [Crossing.APPROACH, Crossing.AIR_OUT]:
				demo = &"transfer" if sim.state.position.x < _markings.release_x else &"catch"
		_touch.demonstrate(demo)


func _update_steps(step: int) -> void:
	for index in _steps.get_child_count():
		var label := _steps.get_child(index) as Label
		var done := index < step or (index == step and _finished)
		var color := UiChrome.MINT if done else (UiChrome.GOLD if index == step else Color("#a3acc4"))
		if label.modulate != color:
			label.modulate = color
			label.text = ("%s  " % ("✓" if done else str(index + 1))) + ["OLLIE", "FLIP", "COMBO", "RAIL", "TRANSFER"][index]
	var accent := UiChrome.MINT if _finished else UiChrome.GOLD
	_title.modulate = accent


func _show_warm_up(sim: PlayerSim, pop: String, touch: bool) -> void:
	var run := sim.tricks
	var keyboard := not touch and not GameSession.using_gamepad
	var airborne := sim.state.is_airborne()
	_charge.value = sim.ollie_charge
	if run.award > 0:
		var kick: String = TrickRun.NAMES[TrickRun.Kind.KICKFLIP]
		var heel: String = TrickRun.NAMES[TrickRun.Kind.HEELFLIP]
		if _warm_step == 0 and _full_charge and run.landed == TrickRun.Kind.OLLIE:
			_warm_step = 1
		elif _warm_step == 1 and kick in run.parts:
			_warm_step = 2
		elif _warm_step == 2 and (run.parts.slice(0, 2) == [kick, heel] or (
				not touch and run.parts.slice(0, 2) == [kick, kick])):
			_warm_step = 3
		GameSession.warm_up_step = mini(2, _warm_step)
	if not airborne:
		_full_charge = sim.ollie_charge >= 1.0
	if sim.state.falling:
		_title.text = "Find your feet"
		_hint.text = "Let go of steering. Try again on the flat."
	elif _warm_step == 3:
		_title.text = "Combo landed!"
		_hint.text = "Next, catch the rail."
	elif _warm_step == 2:
		_title.text = "Kickflip landed  ·  Link two flips"
		_hint.text = "Charge, swipe up, then swipe down in air." if touch else "Release Cross and tap Square twice in the air."
		if keyboard:
			_hint.text = "Hold Space, tap 1, release Space, then tap 2 in air."
			if airborne:
				_hint.text = "Tap 1 for a kickflip, then 2 for a heelflip."
		if airborne and run.active > TrickRun.Kind.OLLIE:
			_title.text = " + ".join(run.combo().names)
			_hint.text = "Coast to land." if run.chain.size() >= 2 or run.queued != TrickRun.NONE else (
					"Swipe down on Flip now." if touch else ("Tap 2 for a heelflip now." if keyboard else "Tap Square again now."))
	elif _warm_step == 1:
		_title.text = "Ollie landed  ·  Try a kickflip"
		_hint.text = "Charge Ollie, then swipe up to release." if touch else "Release Cross, then tap Square in the air."
		if keyboard:
			_hint.text = "Hold Space, tap 1, then release Space."
			if airborne:
				_hint.text = "Tap 1 to kickflip."
			elif _player.keyboard_flips.selected == TrickRun.Kind.KICKFLIP:
				_hint.text = "Kickflip ready  ·  Release Space."
		if airborne and run.active == TrickRun.Kind.KICKFLIP:
			_title.text = "Kickflip"
			_hint.text = "Coast to land."
	elif airborne:
		_tried_jump = true
		_title.text = "Land the ollie"
		_hint.text = "Keep steering centered until the wheels touch down."
	elif _full_charge:
		_title.text = "Jump"
		_hint.text = "Lift without swiping." if touch else "Release %s to jump. Let the board land." % pop
	else:
		_title.text = "Hold a little longer" if _tried_jump else "Your first ollie"
		_hint.text = "Hold %s to roll and fill the gold bar." % pop


func _show_tutorial(sim: PlayerSim, pop: String, grind: String, touch: bool) -> void:
	match sim.rail_line.phase:
		RailLine.Phase.APPROACH:
			_charge.value = sim.ollie_charge
			if sim.ollie_charge < 1.0:
				_title.text = "1/4 · Charge an ollie"
				_hint.text = "Hold Ollie. Lift at the gold stripes and hold Grind." if touch else (
						"Hold %s. At the gold stripes, release it and hold %s." % [pop, grind])
			else:
				_title.text = "2/4 · Jump at the stripes"
				_hint.text = "At the gold stripes, lift off Ollie and hold Grind." if touch else (
						"At the gold stripes, release %s and hold %s." % [pop, grind])
				var to_stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w) - sim.state.position.x
				if absf(to_stripe) <= sim.model.cell_w:
					_title.text = "2/4 · Jump now"
					_hint.text = "Lift off Ollie now and hold Grind." if touch else (
							"Release %s and hold %s to catch the rail." % [pop, grind])
		RailLine.Phase.POPPED:
			_title.text = "3/4 · Catch the rail"
			_hint.text = "Hold %s. Let go of steering." % grind
		RailLine.Phase.GRIND:
			_title.text = "3/4 · Balance"
			_hint.text = "Keep steering centered and coast off the end of the rail."
		RailLine.Phase.RUNOUT:
			_title.text = "4/4 · Roll away"
			_hint.text = "Coast through the green arrows."
		RailLine.Phase.MISSED:
			_show_rail_miss(sim.rail_line.miss_reason, pop, grind, touch)
		RailLine.Phase.COMPLETE:
			_title.text = "Rail complete"
			_hint.text = "Next, air out over a pipe and transfer to the other side."


func _show_rail_miss(reason: RailLine.MissReason, pop: String, grind: String, touch: bool) -> void:
	match reason:
		RailLine.MissReason.LANDED_SHORT:
			_title.text = "Landed short"
			_hint.text = "Keep %s held until your board reaches the gold stripes." % pop
		RailLine.MissReason.GRIND_NOT_HELD:
			_title.text = "Missed the rail catch"
			_hint.text = "Hold %s while your board is in the air over the rail." % grind
		RailLine.MissReason.LOST_BALANCE:
			_title.text = "Lost balance"
			_hint.text = "Let go of steering as soon as you catch the rail." if touch else (
					"Center the stick as soon as you catch the rail." if GameSession.using_gamepad else "Release the direction keys as soon as you catch the rail.")
		RailLine.MissReason.MISALIGNED:
			_title.text = "Passed beside the rail"
			_hint.text = "Line up between the dashed lane markings before you jump."
		RailLine.MissReason.MISSED_RUNOUT:
			_title.text = "Missed the roll-away"
			_hint.text = "Coast off the far end of the rail and roll through the green arrows."
		RailLine.MissReason.NO_POP:
			_title.text = "Rolled past the jump"
			_hint.text = "Hold %s to charge, then release it at the gold stripes." % pop
		_:
			_title.text = "Run interrupted"
			_hint.text = "Retry to line up with the gold stripes again."


func _show_crossing(sim: PlayerSim, transfer: String, touch: bool) -> void:
	var source := _markings.crossing_source
	var target := _markings.crossing_target
	var state := sim.state
	var steer := "Push right" if GameSession.using_gamepad else "Skate right with D"
	var release := "Center the stick" if GameSession.using_gamepad else "Release D"
	if touch:
		steer = "Press →"
		release = "Lift your left thumb"
	# Follow the actual air-out and transfer. Reaching the other side by a
	# fly-out or a deck ride-off does not demonstrate this lesson.
	if _crossing == Crossing.COMPLETE:
		_hint.text = "You landed on the green pipe. Try Sunset Run when you’re ready."
		return
	if _crossing == Crossing.MISSED:
		return
	if state.falling:
		_miss_crossing("Stay centered and let the pipe carry you up.")
	elif _crossing == Crossing.TRANSFER:
		if state.is_grounded() and state.surface_id == target.id:
			_crossing = Crossing.COMPLETE
			_title.text = "Tutorial complete"
			_hint.text = "You landed on the green pipe. Try Sunset Run when you’re ready."
	elif _crossing == Crossing.AIR_OUT and state.has_maneuver() and state.maneuver.dest_pipe_id == target.id:
		_crossing = Crossing.TRANSFER
		_title.text = "Coast"
		_hint.text = "Let go of %s and coast down the green pipe." % transfer
	elif state.is_hanging() and sim.model.edges[state.hang_edge_id].from_surface_id == source.id:
		_crossing = Crossing.AIR_OUT
		_title.text = "Air-out"
		_hint.text = "Hold %s to cross to the green pipe." % transfer
	elif _crossing == Crossing.AIR_OUT and state.is_grounded():
		_miss_crossing("Hold %s as you air out. Stay in the center lane." % transfer)
	elif state.is_airborne() or state.position.x > source.coping_x_at(state.position.y):
		_miss_crossing("%s at the gold stripes. Let the pipe launch you straight up." % release)
	elif state.tangent_velocity.x < -SimTolerances.FACING_SPEED_EPS:
		_miss_crossing("Build speed by skating right until you reach the gold stripes.")
	elif state.position.x >= _markings.release_x:
		_title.text = "Air out"
		_hint.text = "%s now. Keep holding %s as the pipe launches you." % [release, transfer]
	else:
		_title.text = "Approach the pipe"
		_hint.text = "%s and hold %s. %s at the gold stripes." % [steer, transfer, release]


func _miss_crossing(hint: String) -> void:
	_crossing = Crossing.MISSED
	_title.text = "Missed the crossing · Retry"
	_hint.text = hint
