class_name ControlsCatalog
extends RefCounted
## Shared control bindings shown in the Controls screen (main menu + pause).


static func rows() -> Array:
	## Each entry: [input_label, action_label]
	var controls := [
		["WASD / arrows / stick", "Move (W = farther)"],
		["Space / Cross (×)", "Hold to charge, release to ollie"],
		["F / Square (□)", "After an ollie, tap to kickflip"],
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
