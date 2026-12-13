class_name KeyboardFlips
extends RefCounted
## Each pair shares a column in the keyboard guide. Keep steering independent.

const TRICKS := [
	TrickRun.Kind.KICKFLIP, TrickRun.Kind.HEELFLIP,
	TrickRun.Kind.DOUBLE_KICKFLIP, TrickRun.Kind.DOUBLE_HEELFLIP,
	TrickRun.Kind.TRE_FLIP, TrickRun.Kind.LASER_FLIP,
	TrickRun.Kind.HARD_FLIP_360, TrickRun.Kind.INWARD_HEEL_360,
]
const GRABS := [&"grab_melon", &"grab_nose", &"grab_indy"]
static var actions: Array[StringName] = []
var selected := TrickRun.NONE


static func register_actions() -> void:
	for i in GRABS.size():
		var key := InputEventKey.new()
		key.physical_keycode = [KEY_J, KEY_K, KEY_L][i]
		InputMap.add_action(GRABS[i])
		InputMap.action_add_event(GRABS[i], key)
	for i in TRICKS.size():
		var action := StringName("flip_%d" % (i + 1))
		actions.append(action)
		InputMap.add_action(action)
		for first in [KEY_1, KEY_KP_1]:
			var key := InputEventKey.new()
			key.physical_keycode = first + i
			InputMap.action_add_event(action, key)


func sample(airborne: bool, holding: bool, released: bool) -> int:
	# A tap during charge belongs to this release only. Air taps go directly
	# to the same fixed-tick catch queue as swipes, once per key press.
	var pressed := TrickRun.NONE
	for i in actions.size():
		if Input.is_action_just_pressed(actions[i]):
			pressed = TRICKS[i]
			break
	if airborne:
		selected = TrickRun.NONE
		return pressed
	if pressed != TrickRun.NONE:
		selected = pressed
	if released:
		var choice := selected
		selected = TrickRun.NONE
		return choice
	if not holding:
		selected = TrickRun.NONE
	return TrickRun.NONE
