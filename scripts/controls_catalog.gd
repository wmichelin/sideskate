class_name ControlsCatalog
extends RefCounted
## One topic at a time. The flip and grind charts follow the actual board orientation.

enum Topic { QUICK, TIMED, PARKS, FLIPS, RAILS, MANUALS }
const PAGES := ["Quick Lines", "Timed runs", "Parks", "Flip / Grab", "Rails", "Manuals"]
const DIRECTIONS := ["up", "up-right", "right", "down-right", "down", "down-left", "left", "up-left"]


static func page(topic: Topic, touch: bool, mirrored: bool, trackpad := false) -> Array:
	match topic:
		Topic.QUICK: return _quick_lines(touch, trackpad)
		Topic.TIMED: return _timed(touch)
		Topic.PARKS:
			if trackpad:
				return _trackpad_parks()
			return _parks(touch)
		Topic.FLIPS: return _wheel(touch, mirrored, trackpad)
		Topic.RAILS: return _rails(touch, mirrored)
		Topic.MANUALS: return _manuals(touch)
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


static func _parks(touch: bool) -> Array:
	return [
		["Left thumb ↑" if touch else "W / ↑ / Left stick ↑", "Push once. Lift to keep rolling."],
		["Carve ← →" if touch else "A / D · ← → · Left stick", "Nudge to adjust. Hold sideways to carve."],
		["Brake ↓" if touch else "S / ↓ / Left stick ↓", "Pull back to brake. Hold fully to reverse."],
		["Right thumb" if touch else "Space / Pad A", "Hold to build speed. Lift to ollie."],
		["Spin in the air", "Hold left or right through or after takeoff."],
		["Swipe on release" if touch else "Right stick / 1–8", "Flip on takeoff. Flick again in air to grab."],
		["Nose ↑    /    Tail ↓", "Flick directions stay the same in switch."],
		["Pause", "Open the tutorial or choose another park."],
	]


static func _trackpad_parks() -> Array:
	return [
		["W / S", "Push or brake. Hold S to reverse."],
		["A / D", "Carve on the ground. Spin in the air."],
		["Trackpad · one finger", "Touch and hold to charge. No click needed."],
		["Ollie", "Lift your finger to jump."],
		["Flip", "Swipe as you lift. See Flip / Grab for directions."],
		["Grab", "Swipe again in the air. Hold to extend."],
		["Space + 1–8", "Hold Space, tap a number, then release Space."],
		["Esc", "Pause or go back."],
	]


static func _wheel(touch: bool, mirrored: bool, trackpad: bool) -> Array:
	var entries := []
	for i in TrickRun.DIRECTIONS.size():
		var sector := TrickRun.board_sector(i, mirrored)
		var label := "%s    %s %s" % [TrickRun.DIRECTIONS[i], "Swipe" if touch or trackpad else "Right stick", DIRECTIONS[i]]
		if not touch:
			label += "  /  %d" % (KeyboardFlips.SECTORS.find(sector) + 1)
		entries.append([label, "%s  /  %s" % [TrickRun.NAMES[TrickRun.TOUCH_FLIPS[sector]],
				TrickRun.GRAB_NAMES[TrickRun.AIR_GRABS[sector]]]])
	return entries


static func _pair(a: int, b: int, mirrored: bool) -> String:
	return TrickRun.direction(a, mirrored) + " / " + TrickRun.direction(b, mirrored)


static func _rails(touch: bool, mirrored: bool) -> Array:
	return [
		["Grind", "Land on top. Tap to pull onto a rail."] if touch else
			["Tap Space / Pad A in air", "Assist a rail landing. Hold to manual."],
		["Rail or curb", "Drag and hold on the right to change pose." if touch else "Hold Space or Pad A and tweak the grind."],
		["Hold " + _pair(0, 4, mirrored) + ("" if touch else " or K / I"), "Nosegrind / 5-0"],
		["Hold " + _pair(7, 1, mirrored) + ("" if touch else " or J / L"), "Crook / Overcrook"],
		["Hold " + _pair(5, 3, mirrored) + ("" if touch else " or U / O"), "Smith / Feeble"],
		["Land sideways on rail", "Boardslide"],
		["Transfer", "Hold toward the next pipe before takeoff."] if touch else
			["P / T / RT (R2)", "Hold before takeoff to transfer."],
		["Deck-out", "Hold out with no pipe to cross to."],
	]


static func _manuals(touch: bool) -> Array:
	var nose := "Drag right thumb ↑ through landing." if touch else "Hold right stick ↑ through landing."
	var keys := "Hold K through landing."
	return [
		["Manual", "Hold on the right as you land." if touch else "Hold Space or Pad A through landing."],
		["Nose manual", nose],
		["Landing", "Keep holding until the nose touches."] if touch else
			["Keyboard nose manual", keys],
		["Pivot in a manual", "Trace a half-circle with your left thumb." if touch else "Half-circle on the left stick or WASD."],
		["Balance", "The same wheels stay down as you turn."],
		["Flat revert", "Same arc on four wheels, even crouched."],
		["Wallride", "Steer into a tall side wall at speed."],
		["Slappy", "Ride on. Steer as you pop off."],
	]
