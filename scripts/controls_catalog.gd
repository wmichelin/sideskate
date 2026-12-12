class_name ControlsCatalog
extends RefCounted
## Shared control bindings shown in the Controls screen (main menu + pause).


static func rows() -> Array:
	## Each entry: [input_label, action_label]
	var controls := [
		["WASD / arrows / stick", "Move (W = farther)"],
		["Space / Cross (×)", "Hold to charge, release to ollie"],
		["F / Square (□)", "Kickflip off a pipe or ollie"],
		["Up / down + flip", "Tre flip / double kickflip"],
		["P / T / R2", "Spine (rising) / acid drop (falling)"],
		["Q / L1 · E / R1", "Air spin left (CCW) / right (CW)"],
		["R / Triangle (△)", "Grind lock (airborne near rail)"],
		["Esc / Options", "Pause / back"],
		["Cross (×)", "Confirm / select in menus"],
		["Circle (○)", "Cancel / close menus"],
	]
	if DebugTools.available:
		controls.append(["Y", "Debug fall"])
	return controls


static func touch_rows() -> Array:
	return [
		["Steer", "Hold ← or →. Lift to coast."],
		["Change lanes", "Drag up or down on the steering strip."],
		["Ollie", "Hold to charge. Lift to jump."],
		["Kickflip", "Tap the same button when it says Flip."],
		["Tre / double flip", "Steer up / down as you tap Flip."],
		["Spin", "Slide sideways on the trick button. Lift to stop."],
		["Grind", "Slide from Ollie up to Grind and hold near a rail."],
		["Transfer", "Hold Transfer as you ride up the pipe."],
	]
