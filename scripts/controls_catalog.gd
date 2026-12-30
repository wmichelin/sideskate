class_name ControlsCatalog
extends RefCounted
## One topic at a time. The flip and grind charts follow the actual board orientation.

enum Topic { QUICK, TIMED, PARKS, FLIPS, RAILS, MANUALS }
const PAGES := ["Quick Lines", "Timed runs", "Parks", "Flip / Grab", "Rails", "Manuals"]
const DIRECTIONS := ["up", "up-right", "right", "down-right", "down", "down-left", "left", "up-left"]


static func page(topic: Topic, touch: bool, mirrored: bool, left: bool, rear := false, trackpad := false) -> Array:
	match topic:
		Topic.QUICK: return _quick_lines(touch, trackpad)
		Topic.TIMED: return _timed(touch)
		Topic.PARKS:
			if trackpad:
				return _trackpad_parks(rear)
			return _rear_parks(touch) if rear else _parks(touch)
		Topic.FLIPS: return _wheel(touch, mirrored, left, rear, trackpad)
		Topic.RAILS: return _rails(touch, mirrored, left, rear)
		Topic.MANUALS: return _manuals(touch, rear)
	return []


static func _quick_lines(touch: bool, trackpad: bool) -> Array:
	var jump := "Trackpad or Space" if trackpad else "Space / Pad A"
	return [
		["Bridge Run", "Hold on the right. Lift in gold to jump."] if touch else
			["Bridge Run · " + jump, "Hold to roll. Release in gold to jump."],
		["Flip · Swipe as you lift", "Two different flips add 1 to the multiplier."] if touch else
			["Swipe or hold 1–8" if trackpad else "Hold 1–8 or Pad X / Y", "Two different flips add 1 to the multiplier."],
		["Drag on the left", "Steer on the ground. Spin in the air."] if touch else
			["WASD / arrows / left stick", "Steer on the ground. Spin in the air."],
		["Score / Line" if touch else "Score / Line · Tab / RB", "Beat your best or collect three marks."],
		["Next / Retry" if touch else "Next · C / D-pad ↑   Retry · R / LB", "Change course or restart a solo run."],
		["Neon Split", "Flip in mint for street. Gold links both rails."],
		["Pier Relay", "Hold again. Jump in gold to link three rails."],
		["2P Duel" if touch else "2P Duel · P / D-pad ↓", "Trade turns. Three tries each. High score wins."],
	]


static func _timed(touch: bool) -> Array:
	return [
		["Daily Spot · 20 seconds", "Your best landed combo counts."],
		["Retry" if touch else "Retry · R / Pad Y", "Choose Chase to beat a posted score."],
		["Watch mine / Watch #1", "Replay your line or the top score."],
		["Post best", "Confirm to share your score and replay."],
		["Trick Match · 60 seconds", "Match any of the three calls on screen."],
		["Kickflip + Indy", "Do both in one jump."],
		["Manual → Kickflip", "Link the moves in one combo."],
		["Keep your matches", "Land clean before time runs out."],
	]


static func _rear_parks(touch: bool) -> Array:
	return [
		["Left thumb ↑" if touch else "W / ↑ / Left stick ↑", "Push once. Lift to keep rolling."],
		["Carve ← →" if touch else "A / D · ← → · Left stick", "Nudge to adjust. Hold sideways to carve."],
		["Brake ↓" if touch else "S / ↓ / Left stick ↓", "Pull back to brake. Hold fully to reverse."],
		["Right thumb" if touch else "Space / Pad A", "Hold to build speed. Lift to ollie."],
		["Spin in the air", "Hold left or right through or after takeoff."],
		["Swipe on release" if touch else "Right stick / 1–8", "Flip on takeoff. Flick again in air to grab."],
		["Nose ↑    /    Tail ↓", "Flick directions stay the same in switch."],
		["Pause", "Switch views without ending the run."],
	]


static func _parks(touch: bool) -> Array:
	if touch:
		return [
			["Left half", "Drag to steer or spin. Lift to coast."],
			["Change lanes", "Drag up/down on ground. Spin in an ollie."],
			["Right half", "Hold to charge an ollie. Lift to jump."],
			["Flip on takeoff", "Swipe off ground, ramp, manual or rail."],
			["Grab in the air", "Swipe briefly or hold to extend."],
			["Link it up", "Flip, then swipe again in the air."],
			["Manual", "Keep holding as you land."],
			["Bank a combo", "Land on four wheels without holding."],
		]
	return [
		["W / S · ↑ / ↓ · Left stick ↑ / ↓", "Change lanes. Up moves farther away."],
		["A / D · ← → · Left stick", "Steer on ground, spin in air."],
		["Space / Pad A (Cross)", "Hold to charge, release to ollie."],
		["Left stick ↑ / ↓ in an ollie", "Spin. Center to stop spin and lane drift."],
		["Right stick", "Flick to flip on takeoff or grab in air."],
		["1–8", "Pick a flip during charge or grab in air."],
		["F / Pad X (Square)", "Kickflip on takeoff, Indy in air."],
		["Esc / Options", "Pause or go back."],
	]


static func _trackpad_parks(rear: bool) -> Array:
	return [
		["W / S", "Push or brake. Hold S to reverse." if rear else "Change lanes. W moves farther away."],
		["A / D", "Carve on the ground. Spin in the air." if rear else "Steer on the ground. Spin in the air."],
		["Trackpad · one finger", "Touch and hold to charge. No click needed."],
		["Ollie", "Lift your finger to jump."],
		["Flip", "Swipe as you lift. See Flip / Grab for directions."],
		["Grab", "Swipe again in the air. Hold to extend."],
		["Space + 1–8", "Hold Space, tap a number, then release Space."],
		["Esc", "Pause or go back."],
	]


static func _wheel(touch: bool, mirrored: bool, left: bool, rear: bool, trackpad: bool) -> Array:
	var entries := []
	for i in TrickRun.DIRECTIONS.size():
		var sector := TrickRun.board_sector(i, mirrored, left, rear)
		var label := "%s    %s %s" % [TrickRun.DIRECTIONS[i], "Swipe" if touch or trackpad else "Right stick", DIRECTIONS[i]]
		if not touch:
			label += "  /  %d" % (KeyboardFlips.SECTORS.find(sector) + 1)
		entries.append([label, "%s  /  %s" % [TrickRun.NAMES[TrickRun.TOUCH_FLIPS[sector]],
				TrickRun.GRAB_NAMES[TrickRun.AIR_GRABS[sector]]]])
	return entries


static func _pair(a: int, b: int, mirrored: bool, left: bool, rear: bool) -> String:
	return TrickRun.direction(a, mirrored, left, rear) + " / " + TrickRun.direction(b, mirrored, left, rear)


static func _rails(touch: bool, mirrored: bool, left: bool, rear: bool) -> Array:
	return [
		["Grind", "Land on top. Tap to pull onto a rail."] if touch else
			["Tap Space / Pad A in air", "Assist a rail landing. Hold to manual."],
		["Rail or curb", "Drag and hold on the right to change pose." if touch else "Hold Space or Pad A and tweak the grind."],
		["Hold " + _pair(0, 4, mirrored, left, rear) + ("" if touch else " or K / I"), "Nosegrind / 5-0"],
		["Hold " + _pair(7, 1, mirrored, left, rear) + ("" if touch else " or J / L"), "Crook / Overcrook"],
		["Hold " + _pair(5, 3, mirrored, left, rear) + ("" if touch else " or U / O"), "Smith / Feeble"],
		["Land sideways on rail", "Boardslide"],
		["Transfer", "Hold toward the next pipe before takeoff."] if touch else
			["P / T / RT (R2)", "Hold before takeoff to transfer."],
		["Deck-out", "Hold out with no pipe to cross to."],
	]


static func _manuals(touch: bool, rear: bool) -> Array:
	var nose := "Drag right thumb toward travel in air." if touch else "Hold the right stick toward travel."
	var keys := "Hold J riding left or L riding right in air."
	if rear:
		nose = "Drag right thumb ↑ through landing." if touch else "Hold right stick ↑ through landing."
		keys = "Hold K through landing."
	return [
		["Manual", "Hold on the right as you land." if touch else "Hold Space or Pad A through landing."],
		["Nose manual", nose],
		["Landing", "Keep holding until the nose touches."] if touch else
			["Keyboard nose manual", keys],
		["Pivot in a manual", "Trace a half-circle with your left thumb." if touch else "Half-circle on the left stick or WASD."],
		["Balance", "The same wheels stay down as you turn."],
		["Flat revert", "Same arc on four wheels, even crouched."],
		["Wallride", "Steer into a tall side wall at speed."],
		["Slappy", "Ride on. Steer as you pop off." if rear else "Ride on. Hold ↑ or ↓ as you pop off."],
	]
