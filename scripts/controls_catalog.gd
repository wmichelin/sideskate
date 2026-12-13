class_name ControlsCatalog
extends RefCounted
## Shared control bindings shown in the Controls screen (main menu + pause).


static func rows() -> Array:
	## Each entry: [input_label, action_label]
	var controls := [
		["WASD / arrows", "Move (W = farther)"],
		["Left stick", "Steer on ground, spin ← / → in air"],
		["Space / Cross (×)", "Hold to charge, release to ollie"],
		["Right stick ← / →", "Kickflip"],
		["Right stick ↑ / ↓", "Tre flip / double kickflip"],
		["F / Square (□)", "Kickflip (↑ tre, ↓ double)"],
		["P / T / R2", "Spine (rising) / acid drop (falling)"],
		["Q / L1 · E / R1", "Spin left / right"],
		["R / Triangle (△)", "Grind lock (airborne near rail)"],
		["Esc / Options", "Pause / back"],
		["Cross (×) / Circle (○)", "Confirm / cancel in menus"],
	]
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
		["Grind", "Lift off Ollie, then hold Grind near a rail."],
		["Transfer", "Hold Transfer as you ride up the pipe."],
	]
