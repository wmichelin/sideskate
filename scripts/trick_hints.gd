class_name TrickHints
extends RefCounted
## Translate the active step using the same board sectors as input and Controls.

static func is_combo(prompt: String) -> bool:
	return TrickMatch.TOGETHER in prompt or TrickMatch.LINK in prompt


static func combo_heading(steps: PackedStringArray, step: int) -> String:
	var heading := "COMBO"
	if steps.size() > 1:
		heading += "    /    STEP %d OF %d" % [step + 1, steps.size()]
	if TrickMatch.TOGETHER in steps[step]:
		heading += "    /    ONE JUMP"
	return heading


static func current(sim: PlayerSim, mirrored: bool, left: bool, pad: bool, touch: bool, card := -1) -> String:
	var game := sim.trick_match
	if card < 0:
		card = game.step_slot
	var task := game.target(card)
	var air := sim.state.is_airborne()
	var run := sim.tricks
	var jump := "right side" if touch else ("Cross" if pad else "Space")
	var steer := "left thumb" if touch else ("left stick" if pad else "A / D")
	var axis := "Swipe" if touch else "Right stick"
	var inputs := PackedStringArray()
	var in_progress: Array = run.combo(sim.state.spin_yaw).names.slice(game.seen_parts) if air else []
	for move in task.split(TrickMatch.TOGETHER):
		if pad and move.ends_with("°") and air and sim.rotate_left != sim.rotate_right:
			inputs.append("Center to stop at " + move)
			continue
		if TrickMatch.matches_move(move, in_progress) or (move == "Air-out" and game.air_out):
			continue
		var slot := TrickRun.TOUCH_FLIPS.find(TrickRun.NAMES.find(move))
		if slot >= 0:
			if pad or touch:
				var flick := axis + " " + TrickRun.direction(slot, mirrored, left)
				if pad and sim.ollie_pressed:
					flick += " on release"
				inputs.append(flick)
			else:
				inputs.append("Hold Space, tap %d, release" % (KeyboardFlips.SECTORS.find(slot) + 1))
			continue
		slot = TrickRun.AIR_GRABS.find(TrickRun.GRAB_NAMES.find(move))
		if slot >= 0 or move == TrickMatch.ANY_GRAB:
			var grab: String
			if touch or pad:
				grab = axis + " " + (TrickRun.direction(slot, mirrored, left) if slot >= 0 else "any way")
			else:
				grab = "Tap %d" % (KeyboardFlips.SECTORS.find(slot) + 1) if slot >= 0 else "Tap 1–8"
			if not air and move == task:
				grab = "Ollie, then " + grab
			elif pad and run.active > TrickRun.Kind.OLLIE:
				grab = "Center, then " + grab
			inputs.append(grab + " in air")
			continue
		if move.ends_with("°"):
			if pad and not air and task == move:
				inputs.append("Hold left stick ↑ through ollie for " + move)
			else:
				inputs.append("Spin " + move + " with " + ("left stick ↑ / ↓" if pad and sim.state.ollie_in_flight else steer))
			continue
		match move:
			"Ollie": inputs.append("Hold %s, then release" % jump)
			"Spine": inputs.append("Hold toward the next pipe through takeoff")
			"Air-out": inputs.append("Coast over a pipe lip")
			"Wallride": inputs.append("Steer into a tall side wall at speed")
			"Slappy": inputs.append("Roll onto a low curb")
			"Rail grind": inputs.append("Ollie onto a raised rail")
			"Grind": inputs.append("Land on a rail or curb")
			"50-50": inputs.append("Land centered on a rail or curb")
			"Boardslide": inputs.append("Spin 90° onto a rail or curb")
			"Manual", "Nose Manual": inputs.append(_balance(move, left, jump, pad, touch))
			_:
				var truck := GrindSolver.TWEAKS.find(TrickRun.GRIND_NAMES.find(move))
				var index := KeyboardFlips.TRUCK_SECTORS.find(truck)
				if index >= 0:
					var hold: String = KeyboardFlips.TRUCK_KEYS[index]
					if pad or touch:
						hold = TrickRun.direction(KeyboardFlips.TRUCK_SECTORS[index], mirrored, left)
					inputs.append("Drag " + hold + " on rail or curb" if touch else "Hold %s + %s on rail or curb" % [jump, hold])
	if not inputs.is_empty():
		return "   ·   ".join(inputs)
	var steps := game.prompt(card).split(TrickMatch.LINK)
	var next := game.step_for(card) + 1
	if next < steps.size():
		var following := steps[next]
		if following in ["Manual", "Nose Manual"]:
			return _balance(following, left, jump, pad, touch)
		if following == "50-50":
			return "Land centered on a rail or curb"
		return "Land in " + following
	return "Land clean to bank"


static func _balance(move: String, left: bool, jump: String, pad: bool, touch: bool) -> String:
	if move == "Manual":
		return "Hold %s through landing" % jump
	var toward := "←" if left else "→"
	var control := "right thumb" if touch else "right stick"
	if not touch and not pad:
		return "Hold %s through landing" % ("J" if left else "L")
	return "Hold %s %s through landing" % [control, toward]
