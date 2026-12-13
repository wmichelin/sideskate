class_name ControlsCatalog
extends RefCounted
## Shared control bindings shown in the Controls screen (main menu + pause).


static func rows() -> Array:
	## Each entry: [input_label, action_label]
	var controls := [
		["WASD / ↑ ↓", "Move (W or ↑ = farther)"],
		["← → / Left stick", "Steer on ground, spin in air"],
		["Space / Cross (×)", "Hold to charge, release to ollie"],
		["1–8 while holding Space", "Pick a flip, then release Space"],
		["1–8 in the air", "Flip again or switch tricks"],
	]
	for i in range(0, KeyboardFlips.TRICKS.size(), 2):
		controls.append(["%d / %d" % [i + 1, i + 2], "%s / %s" % [
			TrickRun.NAMES[KeyboardFlips.TRICKS[i]], TrickRun.NAMES[KeyboardFlips.TRICKS[i + 1]]]])
	controls.append_array([
		["Right stick ← / →", "Kickflip"],
		["Right stick ↑ / ↓", "Tre flip / double kickflip"],
		["F / Square (□)", "Kickflip (↑ tre, ↓ double)"],
		["P / T / R2", "Spine (rising) / acid drop (falling)"],
		["Q / L1 · E / R1", "Spin left / right"],
		["Hold Space / Cross on landing", "Manual on flat, revert into manual on slopes"],
		["Hold Space / Cross in air", "Grind a rail. Release to ollie off."],
		["Esc / Options", "Pause / back"],
		["Cross (×) / Circle (○)", "Confirm / cancel in menus"],
	])
	if DebugTools.available:
		controls.append(["Y", "Debug fall"])
	return controls


static func touch_rows() -> Array:
	return [
		["Steer", "Hold ← or →. Lift to coast."],
		["Change lanes", "Drag up or down on the steering strip."],
		["Ollie", "Hold through landing to charge. Lift to jump."],
		["Flip", "Swipe off Ollie. Swipe again in the air."],
		["↑  /  ↓", "Kickflip / Heelflip"],
		["→  /  ←", "Double kickflip / Double heelflip"],
		["↗  /  ↖", "Tre flip / Laser flip"],
		["↘  /  ↙", "360 hardflip / 360 inward heel"],
		["Spin", "Hold ← or → in the air. Lift to stop."],
		["Manual", "Hold Ollie on landing. Slopes add a revert."],
		["Grind", "Hold Ollie again in the air. Lift to jump off."],
		["Transfer", "Hold Transfer as you ride up the pipe."],
	]
