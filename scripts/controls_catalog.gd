class_name ControlsCatalog
extends RefCounted
## Shared control bindings shown in the Controls screen (main menu + pause).


static func rows() -> Array:
	## Each entry: [input_label, action_label]
	var controls := [
		["W / S · ↑ / ↓", "Change depth (W or ↑ = farther)"],
		["A / D · ← → · Left stick", "Steer on ground, spin in air"],
		["Hold out over the lip", "Transfer toward a nearby pipe or deck out."],
		["Space / Cross (×)", "Hold to charge, release to ollie"],
		["1–8 while holding Space", "Pick a flip, then release Space"],
		["1–8 in the air", "Flip again or switch tricks"],
	]
	for i in range(0, KeyboardFlips.TRICKS.size(), 2):
		controls.append(["%d / %d" % [i + 1, i + 2], "%s / %s" % [
			TrickRun.NAMES[KeyboardFlips.TRICKS[i]], TrickRun.NAMES[KeyboardFlips.TRICKS[i + 1]]]])
	controls.append_array([
		["Right stick ← → / ↓", "Kickflip / Double kickflip"],
		["Hold ↖ ↑ ↗ or J K L", "Melon / Nosegrab / Indy in air"],
		["F / Square (□)", "Kickflip (↑ tre, ↓ double)"],
		["P / T / R2", "Hold before takeoff to transfer"],
		["Q / L1 · E / R1", "Spin left / right"],
		["Hold Space / Cross on landing", "Coast in manual. Slopes add a revert."],
		["Hold Space / Cross in air", "Grind a rail. Release to ollie off."],
		["J / K / L on a rail", "Crook / Nosegrind / Overcrook"],
		["Hold right stick ↑ / ↓", "Nosegrind / 5-0"],
		["Hold ↖ / ↗", "Crook / Overcrook"],
		["Hold ↙ / ↘", "Smith / Feeble"],
		["Land sideways on rail", "Boardslide"],
		["Esc / Options", "Pause / back"],
		["Engine credits", "godotengine.org/license"],
		["Cross (×) / Circle (○)", "Confirm / cancel in menus"],
	])
	if DebugTools.available:
		controls.append(["Y", "Debug fall"])
	return controls


static func touch_rows() -> Array:
	return [
		["Left half", "Drag to steer or spin. Lift to coast."],
		["Change lanes", "Drag up or down on the left."],
		["Right half", "Hold to charge Ollie. Lift or swipe to pop."],
		["Swipe ↖ ↑ ↗", "FS shove-it / Impossible / BS shove-it"],
		["Hold ↖ ↑ ↗ in air", "Melon / Nosegrab / Indy"],
		["Swipe → ↓ ←", "Kickflip / Heelflip / Double heelflip"],
		["↘  /  ↙", "360 hardflip / 360 inward heel"],
		["Deck out", "Hold out with no pipe to cross to."],
		["Manual", "Hold on landing. Steer lanes on the left."],
		["Grind", "Hold Ollie in air. Lift or swipe out."],
		["Hold right drag ↑ / ↓", "Nosegrind / 5-0"],
		["Hold ↖ / ↗", "Crook / Overcrook"],
		["Hold ↙ / ↘", "Smith / Feeble"],
		["Land sideways on rail", "Boardslide"],
		["Transfer", "Hold toward the next pipe before takeoff."],
		["Engine credits", "godotengine.org/license"],
	]
