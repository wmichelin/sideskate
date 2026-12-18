class_name ControlsCatalog
extends RefCounted
## Eight rows per page in the home and pause menus.


static func _wheel(touch: bool, mirrored: bool, left: bool) -> Array:
	var entries := []
	for i in TrickRun.DIRECTIONS.size():
		var sector := TrickRun.board_sector(i, mirrored, left)
		var label: String = TrickRun.DIRECTIONS[i]
		if not touch:
			label += "    Stick  /  %d" % (KeyboardFlips.SECTORS.find(sector) + 1)
		entries.append([label, "%s  /  %s" % [TrickRun.NAMES[TrickRun.TOUCH_FLIPS[sector]],
				TrickRun.GRAB_NAMES[TrickRun.AIR_GRABS[sector]]]])
	return entries


static func _pair(a: int, b: int, mirrored: bool, left: bool) -> String:
	return TrickRun.direction(a, mirrored, left) + " / " + TrickRun.direction(b, mirrored, left)


static func rows(mirrored := false, left := false) -> Array:
	return [
		["W / S · ↑ / ↓ · Left stick ↑ / ↓", "Change lanes. Up moves farther away."],
		["A / D · ← → · Left stick", "Steer on ground, spin in air"],
		["Space / Cross (×)", "Hold to charge, release to ollie"],
		["Left stick ↑ / ↓ in an ollie", "Spin. Center to stop spin and lane drift."],
		["Right stick", "Flick to flip on takeoff or grab in air"],
		["1–8", "Pick a flip during charge or grab in air."],
		["F / Square (□)", "Kickflip on takeoff, Indy in air"],
		["Next page", "Flip / Grab · Riding %s" % ("left" if left else "right")],
	] + _wheel(false, mirrored, left) + [
		["Tap Space / Cross in air", "Assist a rail landing. Hold to manual."],
		["Hold %s or K / I" % _pair(0, 4, mirrored, left), "Nosegrind / 5-0"],
		["Hold %s or J / L" % _pair(7, 1, mirrored, left), "Crook / Overcrook"],
		["Hold %s or U / O" % _pair(5, 3, mirrored, left), "Smith / Feeble"],
		["Land sideways on rail", "Boardslide"],
		["P / T / R2", "Hold before takeoff to transfer"],
		["Esc / Options", "Pause / back"],
		["Rolling turns", "Next page for manuals and pivots"],
		["Nose manual", "Hold the right stick toward travel."],
		["Keyboard nose manual", "Hold J riding left or L riding right in air."],
		["Pivot in a manual", "Half-circle on the left stick or WASD."],
		["Balance", "The same wheels stay down as you turn."],
		["Flat revert", "Same arc on four wheels, even crouched."],
		["Wallride", "Steer into a tall side wall at speed."],
		["Slappy", "Ride on. Hold ↑ or ↓ as you pop off."],
		["Engine credits", "godotengine.org/license"],
	]


static func touch_rows(mirrored := false, left := false) -> Array:
	return [
		["Left half", "Drag to steer or spin. Lift to coast."],
		["Change lanes", "Drag up/down on ground. Spin in an ollie."],
		["Right half", "Hold to charge Ollie. Lift to jump."],
		["Flip on takeoff", "Swipe off ground, ramp, manual or rail."],
		["Grab in the air", "Swipe briefly or hold to extend."],
		["Link it up", "Flip, then swipe again in the air."],
		["Manual", "Keep holding as you land."],
		["Next page", "Flip / Grab · Riding %s" % ("left" if left else "right")],
	] + _wheel(true, mirrored, left) + [
		["Grind", "Land on top. Tap to pull onto rail."],
		["Hold %s" % _pair(0, 4, mirrored, left), "Nosegrind / 5-0"],
		["Hold %s" % _pair(7, 1, mirrored, left), "Crook / Overcrook"],
		["Hold %s" % _pair(5, 3, mirrored, left), "Smith / Feeble"],
		["Land sideways on rail", "Boardslide"],
		["Transfer", "Hold toward the next pipe before takeoff."],
		["Deck out", "Hold out with no pipe to cross to."],
		["Rolling turns", "Next page for manuals and pivots"],
		["Nose manual", "Drag right thumb toward travel in air."],
		["Landing", "Keep holding until the nose touches."],
		["Pivot in a manual", "Trace a half-circle with your left thumb."],
		["Balance", "The same wheels stay down as you turn."],
		["Flat revert", "Same arc on four wheels, even crouched."],
		["Wallride", "Steer into a tall side wall at speed."],
		["Slappy", "Ride on. Hold ↑ or ↓ as you pop off."],
		["Engine credits", "godotengine.org/license"],
	]
