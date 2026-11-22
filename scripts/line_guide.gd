extends CanvasLayer
## Displays the completed physics tick. Retry reloads the authored start.

@onready var _level: RampLevel = $"../RampLevel"
@onready var _player: Node = $"../Player"
@onready var _markings: ParkMarkings = $"../World3D/ParkMarkings"
@onready var _touch: TouchControls = $"../TouchControls"
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint
@onready var _retry: Button = %Retry
@onready var _charge: ProgressBar = %Charge
@onready var _next_park: Button = %NextPark
var _changing_level := false
var _touch_layout := false


func _ready() -> void:
	visible = false
	_retry.pressed.connect(func(): _change_level(_level.level_path))
	_next_park.pressed.connect(_change_level.bind(GameSession.LAYERS_LEVEL))
	_size_controls(false)
	process_physics_priority = 5


func _input(event: InputEvent) -> void:
	if not visible or get_tree().paused:
		return
	if event.is_action_pressed("retry_line"):
		_change_level(_level.level_path)
	elif _next_park.visible and event.is_action_pressed("tutorial_next_park"):
		_change_level(GameSession.LAYERS_LEVEL)
	else:
		return
	get_viewport().set_input_as_handled()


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
	_touch.show_rail_lesson(_level.level_path == GameSession.TUTORIAL_LEVEL and practice and sim.rail_line.phase != RailLine.Phase.COMPLETE)
	visible = practice or sim.wall_return != null or _level.level_path == "res://levels/offset_demo.ssk"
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
	_next_park.visible = practice and _level.level_path == GameSession.TUTORIAL_LEVEL and sim.rail_line.phase == RailLine.Phase.COMPLETE
	if sim.wall_return != null:
		_show_wall_return(sim)
		return
	if not practice:
		_show_crossing(sim, transfer)
		return
	_show_tutorial(sim, pop, grind, touch)


func _show_tutorial(sim: PlayerSim, pop: String, grind: String, touch: bool) -> void:
	match sim.rail_line.phase:
		RailLine.Phase.APPROACH:
			_charge.value = sim.ollie_charge
			if sim.ollie_charge < 1.0:
				_title.text = "Tutorial 1/4 · Charge an ollie"
				_hint.text = "Hold %s to roll and charge. At gold, release it and hold %s." % [pop, grind]
			else:
				_title.text = "Tutorial 2/4 · Jump at the stripes"
				_hint.text = "At the gold stripes, release %s and hold %s." % [pop, grind]
				var to_stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w) - sim.state.position.x
				if absf(to_stripe) <= sim.model.cell_w:
					_title.text = "Tutorial 2/4 · Jump now"
					_hint.text = "Release %s and hold %s to catch the rail." % [pop, grind]
		RailLine.Phase.POPPED:
			_title.text = "Tutorial 3/4 · Catch the rail"
			_hint.text = "Hold %s in the air and let go of steering." % grind
		RailLine.Phase.GRIND:
			_title.text = "Tutorial 3/4 · Balance"
			_hint.text = "Keep steering centered and coast off the end of the rail."
		RailLine.Phase.RUNOUT:
			_title.text = "Tutorial 4/4 · Roll away"
			_hint.text = "Let the board land and roll through the green arrows."
		RailLine.Phase.MISSED:
			_show_rail_miss(sim.rail_line.miss_reason, pop, grind, touch)
		RailLine.Phase.COMPLETE:
			_title.text = "Tutorial complete"
			_hint.text = "Clean landing. Keep skating or try the next park."
			_next_park.text = "Skate Layers" if touch else ("Skate Layers · Square" if GameSession.using_gamepad else "Skate Layers · Enter")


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
			_hint.text = "Center the stick as soon as you catch the rail." if touch or GameSession.using_gamepad else "Release the direction keys as soon as you catch the rail."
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


func _show_crossing(sim: PlayerSim, transfer: String) -> void:
	var target := _markings.crossing_target
	if target == null:
		visible = false
		return
	var state := sim.state
	var runout := target.x_at_theta(state.position.y, 0.0)
	_title.text = "Offset Demo"
	if state.falling:
		_hint.text = "Retry to start at the gold lip."
	elif state.has_maneuver() and state.maneuver.dest_coping_id == target.coping_id:
		_hint.text = "Crossing to the green lip."
	elif state.surface_id == target.id or (state.is_hanging() and sim.model.edges[state.hang_edge_id].from_surface_id == target.id):
		_hint.text = "Coast down the green pipe into the bowl."
	elif state.is_grounded() and state.position.x >= runout:
		visible = state.position.x < runout + 6.0 * sim.model.cell_w
		_hint.text = "Keep rolling through the bowl, or retry the crossing."
	elif state.is_hanging():
		_hint.text = ("Press %s now to cross to green." % transfer) if state.velocity.z < 0.0 else "Wait for the top, then transfer on the way down."
	else:
		_hint.text = "Coast up the gold lip. Press %s on descent to cross to green." % transfer

func _show_wall_return(sim: PlayerSim) -> void:
	var outward := "right" if sim.wall_return.pipe.outward_sign() > 0.0 else "left"
	var inward := "left" if outward == "right" else "right"
	_title.text = "Layers · Wall return"
	match sim.wall_return.phase:
		WallReturnLine.Phase.FIND_BOWL:
			var wall := sim.wall_return.wall
			var middle := (wall.z_min + wall.z_max) * 0.5
			var depth := "down" if middle < sim.model.spawn_z else "up"
			var side := "left" if wall.position_at(middle, 1.0).x < sim.model.spawn_x else "right"
			_hint.text = "Roll %s-%s from the upper bowl. Follow the gold arrows." % [depth, side]
		WallReturnLine.Phase.APPROACH:
			_hint.text = "Hold %s up the gold stripes. Release at the wall." % outward
		WallReturnLine.Phase.CLIMB:
			_hint.text = "Release steering. Coast over the gold lip."
		WallReturnLine.Phase.AIR_OUT:
			_hint.text = "Air-out. Stay neutral to return to the same wall."
		WallReturnLine.Phase.REMOUNT:
			_hint.text = "Wall remount. Coast %s across the green stripe." % inward
		WallReturnLine.Phase.COMPLETE:
			_title.text = "Clean wall return"
			_hint.text = "Free skate or retry the line."
		WallReturnLine.Phase.MISSED:
			_hint.text = "Line missed. Retry from the upper bowl."
