class_name KeyboardFlips
extends RefCounted
## Each pair shares a column in the keyboard guide. Keep steering independent.

# Number keys keep their named moves regardless of stance.
const SECTORS := [6, 2, 0, 4, 5, 3, 7, 1]
const TRICKS := [
	TrickRun.Kind.KICKFLIP, TrickRun.Kind.HEELFLIP,
	TrickRun.Kind.IMPOSSIBLE, TrickRun.Kind.POP_SHUV,
	TrickRun.Kind.TRE_FLIP, TrickRun.Kind.LASER_FLIP,
	TrickRun.Kind.HARDFLIP, TrickRun.Kind.INWARD_HEEL,
]
const GRABS := [&"grab_melon", &"grab_nose", &"grab_indy"]
const TRUCKS := [&"grab_melon", &"grab_nose", &"grab_indy", &"smith", &"five_o", &"feeble"]
const TRUCK_KEYS := ["J", "K", "L", "U", "I", "O"]
const TRUCK_SECTORS := [7, 0, 1, 5, 4, 3]
static var actions: Array[StringName] = []
var selected := TrickRun.NONE
var _held_action: StringName
var _held_grab := TrickRun.NONE


static func register_actions() -> void:
	for i in TRUCKS.size():
		var key := InputEventKey.new()
		key.physical_keycode = [KEY_J, KEY_K, KEY_L, KEY_U, KEY_I, KEY_O][i]
		InputMap.add_action(TRUCKS[i])
		InputMap.action_add_event(TRUCKS[i], key)
	for i in TRICKS.size():
		var action := StringName("flip_%d" % (i + 1))
		actions.append(action)
		InputMap.add_action(action)
		for first in [KEY_1, KEY_KP_1]:
			var key := InputEventKey.new()
			key.physical_keycode = first + i
			InputMap.action_add_event(action, key)


func sample(airborne: bool, holding: bool, released: bool) -> int:
	if airborne:
		selected = TrickRun.NONE
		return TrickRun.NONE
	for i in actions.size():
		if Input.is_action_just_pressed(actions[i]):
			selected = TRICKS[i]
			break
	if released:
		var choice := selected
		selected = TrickRun.NONE
		return choice
	if not holding:
		selected = TrickRun.NONE
	return TrickRun.NONE


# Only a fresh press in flight can grab. A launch key can stay down past takeoff.
func air_grab(airborne: bool, balancing: bool) -> int:
	if not (airborne or balancing) or (_held_action != &"" and not Input.is_action_pressed(_held_action)):
		_held_action = &""
		_held_grab = TrickRun.NONE
	if not airborne:
		return _held_grab
	for i in actions.size():
		if Input.is_action_just_pressed(actions[i]):
			_held_action = actions[i]
			_held_grab = TrickRun.AIR_GRABS[SECTORS[i]]
	for i in GRABS.size():
		if Input.is_action_just_pressed(GRABS[i]):
			_held_action = GRABS[i]
			_held_grab = TrickRun.AIR_GRABS[TRUCK_SECTORS[i]]
	if Input.is_action_just_pressed("flip"):
		_held_action = &"flip"
		_held_grab = TrickRun.Grab.INDY
	return _held_grab
