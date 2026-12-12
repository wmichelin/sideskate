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

var _crossing := Crossing.APPROACH
var _changing_level := false
var _touch_layout := false


func _ready() -> void:
	visible = false
	_retry.pressed.connect(func(): _change_level(_level.level_path))
	_next_park.pressed.connect(_advance)
	_size_controls(false)
	process_physics_priority = 5


func _input(event: InputEvent) -> void:
	if not visible or get_tree().paused:
		return
	if event.is_action_pressed("retry_line"):
		_change_level(_level.level_path)
	elif _next_park.visible and event.is_action_pressed("tutorial_next_park") \
			and not (_player.is_airborne() and event.is_action("flip")):
		_advance()
	else:
		return
	get_viewport().set_input_as_handled()


func _advance() -> void:
	_change_level(GameSession.AIR_OUT_LEVEL if _level.level_path == GameSession.TUTORIAL_LEVEL else GameSession.SUNSET_LEVEL)


func _change_level(path: String) -> void:
	if not _changing_level and not get_tree().paused:
		_changing_level = true
		GameSession.play_level(path)


func _size_controls(touch: bool) -> void:
	_touch_layout = touch
	_title.add_theme_font_size_override("font_size", 24 if touch else 21)
	_hint.add_theme_font_size_override("font_size", 28 if touch else 22)
	for button in [_retry, _next_park]:
		button.add_theme_font_size_override("font_size", 25 if touch else 18)
		button.custom_minimum_size = Vector2(108, 84) if touch else Vector2(104, 44)


func _physics_process(_delta: float) -> void:
	var sim: PlayerSim = _player.get_sim()
	if sim == null:
		return
	var practice := sim.rail_line != null
	visible = practice or _level.level_path == GameSession.AIR_OUT_LEVEL
	if not visible:
		return
	var touch := _touch.is_overlay_active()
	if touch != _touch_layout:
		_size_controls(touch)
	var pop := "Ollie" if touch else ("Cross" if GameSession.using_gamepad else "Space")
	var grind := "Grind" if touch else ("Triangle" if GameSession.using_gamepad else "R")
	var transfer := "Transfer" if touch else ("R2" if GameSession.using_gamepad else "T")
	_retry.text = "Retry" if touch else ("Retry · Select" if GameSession.using_gamepad else "Retry · Backspace")
	_charge.visible = practice and sim.rail_line.phase == RailLine.Phase.APPROACH
	if practice:
		_show_tutorial(sim, pop, grind, touch)
		_next_park.visible = _level.level_path == GameSession.TUTORIAL_LEVEL and sim.rail_line.phase == RailLine.Phase.COMPLETE
	else:
		_show_crossing(sim, transfer, touch)
		_next_park.visible = _crossing == Crossing.COMPLETE
	if _next_park.visible:
		_touch.show_lesson(TouchControls.Lesson.NONE)
		var destination := "Part 2" if practice else "Skate Sunset Run"
		_next_park.text = destination if touch else destination + (" · Square" if GameSession.using_gamepad else " · Enter")
	else:
		_touch.show_lesson(TouchControls.Lesson.RAIL if practice else TouchControls.Lesson.AIR_OUT)


func _show_tutorial(sim: PlayerSim, pop: String, grind: String, touch: bool) -> void:
	match sim.rail_line.phase:
		RailLine.Phase.APPROACH:
			_charge.value = sim.ollie_charge
			if sim.ollie_charge < 1.0:
				_title.text = "Part 1 · Rail 1/4 · Charge an ollie"
				_hint.text = "Hold Ollie to roll. At the gold stripes, slide up to Grind and hold." if touch else (
						"Hold %s to roll and charge. At the gold stripes, release it and hold %s." % [pop, grind])
			else:
				_title.text = "Part 1 · Rail 2/4 · Jump at the stripes"
				_hint.text = "At the gold stripes, slide from Ollie to Grind and hold." if touch else (
						"At the gold stripes, release %s and hold %s." % [pop, grind])
				var to_stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w) - sim.state.position.x
				if absf(to_stripe) <= sim.model.cell_w:
					_title.text = "Part 1 · Rail 2/4 · Jump now"
					_hint.text = "Slide up to Grind now and hold it." if touch else (
							"Release %s and hold %s to catch the rail." % [pop, grind])
		RailLine.Phase.POPPED:
			_title.text = "Part 1 · Rail 3/4 · Catch the rail"
			_hint.text = "Hold %s in the air and let go of steering." % grind
		RailLine.Phase.GRIND:
			_title.text = "Part 1 · Rail 3/4 · Balance"
			_hint.text = "Keep steering centered and coast off the end of the rail."
		RailLine.Phase.RUNOUT:
			_title.text = "Part 1 · Rail 4/4 · Roll away"
			_hint.text = "Let the board land and roll through the green arrows."
		RailLine.Phase.MISSED:
			_show_rail_miss(sim.rail_line.miss_reason, pop, grind, touch)
		RailLine.Phase.COMPLETE:
			_title.text = "Part 1 complete"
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
	if _crossing in [Crossing.COMPLETE, Crossing.MISSED]:
		return
	if state.falling:
		_miss_crossing("Stay centered and let the pipe carry you up.")
	elif _crossing == Crossing.TRANSFER:
		if state.is_grounded() and state.surface_id == target.id:
			_crossing = Crossing.COMPLETE
			_title.text = "Tutorial complete"
			_hint.text = "You landed on the green pipe. Keep skating or try Sunset Run."
	elif _crossing == Crossing.AIR_OUT and state.has_maneuver() and state.maneuver.dest_pipe_id == target.id:
		_crossing = Crossing.TRANSFER
		_title.text = "Part 2 · Transfer"
		_hint.text = "Let go of %s and coast down the green pipe." % transfer
	elif state.is_hanging() and sim.model.edges[state.hang_edge_id].from_surface_id == source.id:
		_crossing = Crossing.AIR_OUT
		_title.text = "Part 2 · Air-out"
		_hint.text = "Hold %s to cross to the green pipe." % transfer
	elif _crossing == Crossing.AIR_OUT and state.is_grounded():
		_miss_crossing("Hold %s as you air out. Stay in the center lane." % transfer)
	elif state.is_airborne() or state.position.x > source.coping_x_at(state.position.y):
		_miss_crossing("%s at the gold stripes. Let the pipe launch you straight up." % release)
	elif state.tangent_velocity.x < -SimTolerances.FACING_SPEED_EPS:
		_miss_crossing("Build speed by skating right until you reach the gold stripes.")
	elif state.position.x >= _markings.release_x:
		_title.text = "Part 2 · Air out"
		_hint.text = "%s now. Keep holding %s as the pipe launches you." % [release, transfer]
	else:
		_title.text = "Part 2 · Air out and transfer"
		_hint.text = "%s and hold %s. %s at the gold stripes to air out. Keep holding %s." % [steer, transfer, release, transfer]


func _miss_crossing(hint: String) -> void:
	_crossing = Crossing.MISSED
	_title.text = "Missed the crossing · Retry"
	_hint.text = hint
