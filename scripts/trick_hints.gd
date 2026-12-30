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


static func current(sim: PlayerSim, mirrored: bool, left: bool, pad: bool, touch: bool, card := -1, trackpad := false) -> String:
	var game := sim.trick_match
	if card < 0:
		card = game.step_slot
	var task := game.target(card)
	var air := sim.state.is_airborne()
	var run := sim.tricks
	var swipe := touch or trackpad
	var jump := "trackpad" if trackpad else ("right side" if touch else ("Cross" if pad else "Space"))
	var steer := "left thumb" if touch else ("left stick" if pad else "A / D")
	var axis := "Swipe" if swipe else "Right stick"
	var in_progress: Array = run.combo(sim.state.spin_yaw).names.slice(game.seen_parts) if air else []
	# Show the next action only. The cue changes as the jump develops.
	for move in task.split(TrickMatch.TOGETHER):
		if pad and move.ends_with("°") and air and sim.rotate_left != sim.rotate_right:
			return "Center to stop at " + move
		if TrickMatch.matches_move(move, in_progress) or (move == "Air-out" and game.air_out):
			continue
		var slot := TrickRun.TOUCH_FLIPS.find(TrickRun.NAMES.find(move))
		if slot >= 0:
			if pad or swipe:
				var flick := axis + " " + TrickRun.direction(slot, mirrored, left, sim.carving)
				if pad and sim.ollie_pressed:
					flick += " on release"
				return flick
			return "Hold Space, tap %d, release" % (KeyboardFlips.SECTORS.find(slot) + 1)
		slot = TrickRun.AIR_GRABS.find(TrickRun.GRAB_NAMES.find(move))
		if slot >= 0 or move == TrickMatch.ANY_GRAB:
			var grab: String
			if swipe or pad:
				grab = axis + " " + (TrickRun.direction(slot, mirrored, left, sim.carving) if slot >= 0 else "any way")
			else:
				grab = "Tap %d" % (KeyboardFlips.SECTORS.find(slot) + 1) if slot >= 0 else "Tap 1–8"
			if not air and move == task:
				grab = "Ollie, then " + grab.to_lower()
			elif pad and run.active > TrickRun.Kind.OLLIE:
				grab = "Center   /   " + grab
			return grab + " in air"
		if move.ends_with("°"):
			if sim.carving:
				return "Hold ← / → in the air for " + move
			if pad and not air and task == move:
				return "Hold left stick ↑ through ollie for " + move
			return "Spin " + move + " with " + ("left stick ↑ / ↓" if pad and sim.state.ollie_in_flight else steer)
		match move:
			"Ollie": return "Hold %s, then release" % jump
			"Spine": return "Hold toward the next pipe through takeoff"
			"Air-out": return "Coast over a pipe lip"
			"Wallride": return "Steer into a tall side wall at speed"
			"Slappy": return "Roll onto a low curb"
			"Rail grind": return "Ollie onto a raised rail"
			"Grind": return "Land on a rail or curb"
			"50-50": return "Land centered on a rail or curb"
			"Boardslide": return "Spin 90° onto a rail or curb"
			"Manual", "Nose Manual": return _balance(move, left, jump, pad, touch, sim.carving)
			_:
				var truck := GrindSolver.TWEAKS.find(TrickRun.GRIND_NAMES.find(move))
				var index := KeyboardFlips.TRUCK_SECTORS.find(truck)
				if index >= 0:
					var hold: String = KeyboardFlips.TRUCK_KEYS[index]
					if pad or swipe:
						hold = TrickRun.direction(KeyboardFlips.TRUCK_SECTORS[index], mirrored, left, sim.carving)
					return "Drag " + hold + " on rail or curb" if swipe else "Hold %s + %s on rail or curb" % [jump, hold]
	var steps := game.prompt(card).split(TrickMatch.LINK)
	var next := game.step_for(card) + 1
	if next < steps.size():
		var following := steps[next]
		if following in ["Manual", "Nose Manual"]:
			return _balance(following, left, jump, pad, touch, sim.carving)
		if following == "50-50":
			return "Land centered on a rail or curb"
		return "Land in " + following
	return "Land clean to bank"


static func _balance(move: String, left: bool, jump: String, pad: bool, touch: bool, rear: bool) -> String:
	if move == "Manual":
		return "Hold %s through landing" % jump
	var toward := "↑" if rear else ("←" if left else "→")
	var control := "right thumb" if touch else "right stick"
	if not touch and not pad:
		return "Hold %s through landing" % ("K" if rear else ("J" if left else "L"))
	return "Hold %s %s through landing" % [control, toward]


## The endless curb never rolls out by itself. A steering input on release
## carries the jump into the next lane so the rider can bank on pavement.
static func match_tip(sim: PlayerSim, pad: bool, touch: bool, trackpad := false) -> String:
	var game := sim.trick_match
	var bank := "LAND FOR +%d" % game.pending if game.pending else "EXIT"
	if sim.state.is_grinding():
		# A truck change still belongs to this rail. Finish it before leaving.
		if game.step and game.target(game.step_slot) in TrickRun.GRIND_NAMES:
			return combo_heading(game.prompt(game.step_slot).split(TrickMatch.LINK), game.step)
		if sim.model.wrap_x > 0 and sim.model.rails[sim.state.grind_rail_id].curb:
			var exit := "Hold ↑ or ↓ and release Space"
			if touch:
				exit = "Hold ↑ or ↓ on the left and lift on the right"
			elif trackpad:
				exit = "Hold ↑ or ↓ and lift your finger"
			elif pad:
				exit = "Hold ↑ or ↓ and release Cross"
			if sim.carving:
				exit = exit.replace("↑ or ↓", "← or →")
			return bank + "    /    " + exit
		return bank + "    /    Jump clear or ride off the end"
	if game.pending:
		if sim.tricks.stance != TrickRun.Stance.RIDE:
			return bank + "    /    Jump and land without holding"
		return bank
	if game.step:
		return combo_heading(game.prompt(game.step_slot).split(TrickMatch.LINK), game.step)
	var together := game.calls.any(func(card: String): return TrickMatch.TOGETHER in card)
	var linked := game.calls.any(func(card: String): return TrickMatch.LINK in card)
	var message := "LAND ANY ONE"
	if touch and not together and not linked:
		message += "    /    Swipe on the right"
	if together:
		message += "    /    +   One jump"
	if linked:
		message += "    /    →   One continuous line"
	return message
