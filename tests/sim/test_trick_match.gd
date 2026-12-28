extends RefCounted


func cases() -> Array:
	return ["level_pools", "varied_opening", "immediate_clock", "clean_landings", "same_jump", "any_grab", "grab_requirements",
			"grind_changes", "contact_priority", "keep_line", "grind_limit", "manual_limit", "choice_restore", "old_recording", "specific_call",
			"manual_chain", "wallride_and_spine", "match_replay", "hints", "choice_hints", "curb_exit", "combo_prompts", "records"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _park(path := GameSession.ALLEY_LEVEL) -> PlayerSim:
	var sim := PlayerSim.new()
	sim.setup_from_text(FileAccess.get_file_as_string(path))
	sim.trick_match = TrickMatch.new(sim.model, 17)
	return sim


func level_pools() -> bool:
	for path in GameSession.PARKS + [GameSession.TURNTABLE_LEVEL]:
		var sim := _park(path)
		var game := sim.trick_match
		var pool := game.obstacles
		if ("Spine" in pool) != (path in [GameSession.PARK_LEVEL, GameSession.MEXICO_LEVEL]) \
				or ("Air-out" in pool) != (path not in [GameSession.ALLEY_LEVEL, GameSession.TURNTABLE_LEVEL]) \
				or ("Rail grind" in pool) != (path != GameSession.ALLEY_LEVEL) \
				or ("Slappy" in pool) != (path != GameSession.NYC_LEVEL) \
				or ("Wallride" in pool) != (path != GameSession.TURNTABLE_LEVEL) or "Boardslide" not in pool:
			print(path, pool)
			return false
		var other := TrickMatch.new(sim.model, game.run_seed)
		for i in 150:
			sim.state.facing = "l"
			sim.state.position.x += 55
			var old := game.calls.duplicate()
			var slot := (i * 17 + i / 5) % TrickMatch.SLOTS
			game._refill(slot)
			other._refill(slot)
			if game.calls != other.calls or not _playable(game, old[slot]):
				return false
			for unchanged in TrickMatch.SLOTS:
				if unchanged != slot and game.prompt(unchanged) != old[unchanged]:
					return false
	var flat := ParkModel.new()
	return TrickMatch.new(flat, 2).obstacles.is_empty()


func _playable(game: TrickMatch, replaced := "") -> bool:
	var simple := false
	var starts := []
	if replaced:
		starts.append(replaced.split(TrickMatch.LINK)[0].split(TrickMatch.TOGETHER)[0])
	for move: String in game.calls:
		var first := move.split(TrickMatch.LINK)[0].split(TrickMatch.TOGETHER)[0]
		if first in starts:
			return false
		starts.append(first)
		if move == "Ollie" or TrickRun.NAMES.find(move) in TrickRun.TOUCH_FLIPS:
			simple = true
	return simple and game.calls.size() == 3


func varied_opening() -> bool:
	var model := _park().model
	var seen := {}
	for seed_value in 128:
		var game := TrickMatch.new(model, seed_value)
		for slot in 2:
			var move := game.prompt(slot)
			var flip := TrickRun.NAMES.find(move) in TrickRun.TOUCH_FLIPS
			var grab := TrickRun.GRAB_NAMES.find(move) in TrickRun.AIR_GRABS
			if move != "Ollie" and not flip and not grab:
				return false
		seen[game.prompt()] = true
		if not _playable(game) or game.prompt(2) not in game.obstacles:
			return false
		var opening := game.calls.duplicate()
		var slot := seed_value % TrickMatch.SLOTS
		game._refill(slot)
		game.ticks_left -= 1
		var restored := TrickMatch.new(model, 999)
		if not restored.restore(SimSnapshot.fields(game, TrickMatch.FIELDS), 0):
			return false
		if restored.calls != game.calls or not _playable(restored):
			return false
		restored.cancel_line()
		if restored.calls != opening:
			return false
		restored._refill(slot)
		if restored.calls != game.calls:
			return false
	return seen.size() == 1 + TrickRun.TOUCH_FLIPS.size() + TrickRun.AIR_GRABS.size()


func immediate_clock() -> bool:
	var sim := _park()
	var game := sim.trick_match
	sim.tick()
	if game.ticks_left != 3599:
		return false
	sim.begin_fall()
	for i in 3599:
		sim.tick()
	var last := sim.gameplay_hash()
	sim.tick()
	return game.ticks_left == 0 and sim.gameplay_hash() == last and game.cleared == 0


func _launch(sim: PlayerSim, kind: int) -> void:
	for i in 16:
		sim.set_input(Vector2.ZERO, false, false, true)
		sim.tick()
	sim.set_input(Vector2.ZERO, false, false, false, true, false, false, false, false, 0, kind)
	sim.tick()


func _pop(sim: PlayerSim, kind: int, hold := false) -> void:
	_launch(sim, kind)
	for i in 65:
		sim.set_input(Vector2.ZERO, false, false, hold)
		sim.tick()
		if sim.state.is_grounded():
			return


func clean_landings() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Kickflip", "Heelflip", "Pop shuv-it"]
	_pop(sim, TrickRun.Kind.IMPOSSIBLE)
	if game.cleared != 0:
		return false
	_pop(sim, TrickRun.Kind.HEELFLIP)
	if game.cleared != 1 or game.prompt() != "Kickflip" or game.prompt(1) == "Heelflip":
		return false
	var before := game.calls.duplicate()
	_pop(sim, TrickRun.Kind.POP_SHUV, true)
	if game.cleared != 1 or game.pending != 1 or game.prompt(2) == "Pop shuv-it":
		return false
	sim.begin_fall()
	if game.cleared != 1 or game.pending or game.calls != before:
		return false
	for i in 130:
		sim.tick()
	_pop(sim, TrickRun.Kind.POP_SHUV, true)
	_pop(sim, TrickRun.Kind.KICKFLIP)
	return game.cleared == 3 and game.pending == 0 and game.prompt(1) == before[1]


func same_jump() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Kickflip + Indy + 180°", "Heelflip", "Slappy"]
	var run := sim.tricks
	run.stance = TrickRun.Stance.MANUAL
	run.parts = ["Kickflip", "Manual"]
	game.observe(sim.model, sim.state, run, -1)
	run.parts.append_array(["Indy", "180°"])
	run.stance = TrickRun.Stance.RIDE
	game.observe(sim.model, sim.state, run, -1)
	if game.cleared:
		return false
	run.parts = ["Kickflip", "Indy", "180°"]
	game.ticks_left = 1
	game.observe(sim.model, sim.state, run, -1)
	return game.cleared == 1 and game.ticks_left == 0


func any_grab() -> bool:
	var prompt := "360 flip + Any grab + 180°"
	for kind in TrickRun.AIR_GRABS:
		var sim := _park()
		var game := sim.trick_match
		if prompt not in game.lines:
			return false
		game.calls[0] = prompt
		_launch(sim, TrickRun.Kind.TRE_FLIP)
		if "Swipe any way in air" not in TrickHints.current(sim, false, false, false, true) \
				or "Right stick any way in air" not in TrickHints.current(sim, false, false, true, false) \
				or "Tap 1–8 in air" not in TrickHints.current(sim, false, false, false, false):
			return false
		# Buffer the grab during the flip and stop spinning at a half turn.
		for i in 65:
			sim.set_input(Vector2.ZERO, false, false, false, false, false, i < 24, false, false, 0,
					TrickRun.NONE, Vector2.ZERO, kind if i == 2 else TrickRun.NONE)
			sim.tick()
			if i == 25 and TrickHints.current(sim, false, false, false, true) != "Land clean to bank":
				return false
			if sim.state.is_grounded():
				break
		if game.cleared != 1 or sim.tricks.parts != ["360 flip", TrickRun.GRAB_NAMES[kind], "180°"]:
			return false
	return true


func grab_requirements() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["360 flip + Any grab + 180°", "Heelflip", "Slappy"]
	for incomplete in [["360 flip", "180°"], ["360 flip", "Indy"], ["Kickflip", "Indy", "180°"]]:
		sim.tricks.parts = incomplete
		game.observe(sim.model, sim.state, sim.tricks, -1)
	sim.tricks.stance = TrickRun.Stance.MANUAL
	sim.tricks.parts = ["Indy", "Manual"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	sim.tricks.stance = TrickRun.Stance.RIDE
	sim.tricks.parts.append_array(["360 flip", "180°"])
	game.observe(sim.model, sim.state, sim.tricks, -1)
	game.calls[0] = "Method + 180°"
	sim.tricks.parts = ["Indy", "180°"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	return game.cleared == 0


func contact_priority() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Kickflip", "Indy", "Kickflip + Indy"]
	sim.tricks.parts = ["Kickflip", "Indy"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	if game.cleared != 1 or game.prompt() != "Kickflip" or game.prompt(1) != "Indy" or game.prompt(2) == "Kickflip + Indy":
		return false
	# One jump to manual can progress a linked call without also taking a single.
	game.calls = ["Kickflip", "Manual", "Kickflip → Manual → Heelflip"]
	sim.tricks.parts = ["Kickflip", "Manual"]
	sim.tricks.stance = TrickRun.Stance.MANUAL
	game.observe(sim.model, sim.state, sim.tricks, -1)
	if game.step_slot != 2 or game.step != 2 or game.pending:
		return false
	# A completed line wins a tie with a matching single.
	game.calls[0] = "Heelflip"
	sim.tricks.parts.append("Heelflip")
	sim.tricks.stance = TrickRun.Stance.RIDE
	game.observe(sim.model, sim.state, sim.tricks, -1)
	return game.cleared == 2 and game.prompt() == "Heelflip" and game.prompt(2) != "Kickflip → Manual → Heelflip"


func specific_call() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Ollie", "Indy", "Kickflip"]
	sim.tricks.parts = ["Ollie", "Indy"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	if game.cleared != 1 or game.prompt() != "Ollie" or game.prompt(1) == "Indy":
		return false
	game.calls = ["Grind", "Kickflip", "Nosegrind"]
	sim.state.mode = SimState.Mode.GRINDING
	sim.state.grind_rail_id = sim.model.all_rail_ids()[0]
	sim.state.grind_kind = SimState.Grind.NOSEGRIND
	sim.tricks.parts = ["Nosegrind"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	return game.pending == 1 and game.prompt() == "Grind" and game.prompt(2) != "Nosegrind"


func keep_line() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Kickflip", "Manual → Kickflip", "Heelflip"]
	sim.tricks.stance = TrickRun.Stance.MANUAL
	sim.tricks.parts = ["Manual"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	sim.state.mode = SimState.Mode.AIRBORNE
	game.observe(sim.model, sim.state, sim.tricks, -1)
	sim.state.mode = SimState.Mode.GROUNDED
	sim.tricks.parts.append("Heelflip")
	game.observe(sim.model, sim.state, sim.tricks, -1)
	if game.step_slot != 1 or game.step != 1 or game.pending != 1:
		return false
	var copy := TrickMatch.new(sim.model, 99)
	if not copy.restore(SimSnapshot.fields(game, TrickMatch.FIELDS), 2):
		return false
	sim.tricks.stance = TrickRun.Stance.RIDE
	sim.state.mode = SimState.Mode.AIRBORNE
	for challenge in [game, copy]:
		challenge.observe(sim.model, sim.state, sim.tricks, -1)
	sim.state.mode = SimState.Mode.GROUNDED
	sim.tricks.parts.append("Kickflip")
	for challenge in [game, copy]:
		challenge.observe(sim.model, sim.state, sim.tricks, -1)
	return game.cleared == 2 and game.prompt() == "Kickflip" and game.prompt(1) != "Manual → Kickflip" \
			and game.calls == copy.calls and game.cleared == copy.cleared


func grind_limit() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Grind", "Nosegrind", "Kickflip"]
	var initial := game.calls.duplicate()
	sim.state.mode = SimState.Mode.GRINDING
	sim.state.grind_rail_id = sim.model.all_rail_ids()[0]
	sim.tricks.parts = ["Grind"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	for i in 10:
		var old := sim.state.grind_kind
		sim.state.grind_kind = SimState.Grind.NOSEGRIND if i % 2 == 0 else SimState.Grind.FIFTY_FIFTY
		game.observe(sim.model, sim.state, sim.tricks, old)
	if game.pending != 1 or game.cleared or game.prompt(1) != "Nosegrind":
		return false
	game.ticks_left = 1
	game.observe(sim.model, sim.state, sim.tricks, sim.state.grind_kind)
	return game.calls == initial and not game.pending and not game.cleared


func manual_limit() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Kickflip", "Manual", "Nose Manual"]
	for i in 42:
		sim.set_input(Vector2.RIGHT, false, false, true)
		sim.tick()
	_pop(sim, TrickRun.NONE, true)
	if game.pending != 1 or sim.tricks.stance != TrickRun.Stance.MANUAL:
		return false
	sim.turn_just = 1
	for i in 30:
		sim.tick()
	if not sim.tricks.nose_manual or game.pending != 1 or game.prompt(2) != "Nose Manual":
		return false
	# A fresh landing may still bank both moves in one line.
	_pop(sim, TrickRun.Kind.KICKFLIP)
	return game.cleared == 2 and not game.pending


func choice_restore() -> bool:
	var sim := _park()
	var snapshot := sim.gameplay_snapshot()
	var original := sim.gameplay_hash()
	for mutation in [{"calls": []}, {"calls": ["Kickflip", "Kickflip", "Grind"]},
			{"calls": ["Kickflip", "Spine", "Mystery"]}, {"step_slot": 3}, {"step": 16},
			{"calls": ["Kickflip", "Kickflip + Indy", "Slappy"]}, {"contact_slot": 3},
			{"pending": 1, "ticks_left": 3500}, {"saved_calls": [123]}, {"contact_slot": 1}]:
		var bad := snapshot.duplicate(true)
		bad.trick_match.merge(mutation, true)
		if sim.restore_snapshot(bad) or sim.gameplay_hash() != original:
			return false
	var changed := snapshot.duplicate(true)
	changed.trick_match.calls.reverse()
	return sim.restore_snapshot(changed) and sim.gameplay_hash() != original


func old_recording() -> bool:
	# Strict-queue debug captures lack enough information to restore the
	# player's choices. Reject those while continuing to load free skate.
	var sim := _park()
	var snapshot := sim.gameplay_snapshot()
	snapshot.trick_match = SimSnapshot.fields(sim.trick_match,
			["run_seed", "ticks_left", "cleared", "pending", "step", "seen_parts", "air_out"])
	var target := PlayerSim.new()
	if not target.setup_from_model(sim.model):
		return false
	var before := target.gameplay_hash()
	if target.restore_snapshot(snapshot) or target.gameplay_hash() != before:
		return false
	snapshot.erase("trick_match")
	return target.restore_snapshot(snapshot) and target.trick_match == null


func grind_changes() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls[0] = "Kickflip → 50-50 → Nosegrind → Heelflip + Indy"
	sim.state.mode = SimState.Mode.GRINDING
	sim.state.grind_rail_id = sim.model.all_rail_ids()[0]
	sim.tricks.parts = ["Kickflip"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	if game.step != 2 or "STEP 3 OF 4" not in TrickHints.match_tip(sim, false, true):
		return false
	sim.state.grind_kind = SimState.Grind.NOSEGRIND
	sim.tricks.parts.append("Nosegrind")
	game.observe(sim.model, sim.state, sim.tricks, SimState.Grind.FIFTY_FIFTY)
	if game.step != 3 or game.cleared:
		return false
	sim.state.mode = SimState.Mode.GROUNDED
	sim.tricks.parts.append_array(["Heelflip", "Indy", "180°"])
	game.observe(sim.model, sim.state, sim.tricks, SimState.Grind.NOSEGRIND)
	return game.cleared == 1


func manual_chain() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls[0] = "Kickflip → Manual → Heelflip"
	_pop(sim, TrickRun.Kind.KICKFLIP, true)
	if game.step != 2:
		return false
	sim.begin_fall()
	if game.step or game.pending or game.cleared:
		return false
	for i in 130:
		sim.tick()
	_pop(sim, TrickRun.Kind.KICKFLIP, true)
	_pop(sim, TrickRun.Kind.HEELFLIP)
	return game.cleared == 1


func wallride_and_spine() -> bool:
	var sim := _park(GameSession.PARK_LEVEL)
	var game := sim.trick_match
	game.calls[0] = "Wallride → Kickflip"
	sim.state.mode = SimState.Mode.WALLRIDE
	sim.tricks.parts = ["Wallride"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	sim.state.mode = SimState.Mode.GROUNDED
	sim.tricks.parts.append("Kickflip")
	game.observe(sim.model, sim.state, sim.tricks, -1)
	game.calls[1] = "Spine + Indy"
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.tricks.parts = ["Spine"]
	game.observe(sim.model, sim.state, sim.tricks, -1)
	sim.state.mode = SimState.Mode.GROUNDED
	sim.tricks.parts.append("Indy")
	game.observe(sim.model, sim.state, sim.tricks, -1)
	return game.cleared == 2


func match_replay() -> bool:
	var sim := _park()
	var first := sim.trick_match.prompt()
	var kind := TrickRun.NAMES.find(first)
	if kind <= TrickRun.Kind.OLLIE:
		kind = TrickRun.NONE
	_launch(sim, kind)
	for i in 65:
		var grab := TrickRun.GRAB_NAMES.find(first) if i == 3 else TrickRun.NONE
		sim.set_input(Vector2.ZERO, false, false, true, false, false, false, false, false,
				0, TrickRun.NONE, Vector2.ZERO, grab)
		sim.tick()
		if sim.state.is_grounded():
			break
	if sim.trick_match.pending != 1 or not sim.start_recording():
		return false
	_pop(sim, TrickRun.Kind.HEELFLIP)
	var data := sim.stop_recording()
	var copy := PlayerSim.new()
	copy.setup_from_model(sim.model)
	var result := SimTrace.replay(data, copy)
	if not result.ok or sim.gameplay_hash() != copy.gameplay_hash():
		return false
	var broken := sim.gameplay_snapshot()
	broken.trick_match.step = 12
	return not copy.restore_snapshot(broken) and sim.gameplay_hash() == copy.gameplay_hash()


func hints() -> bool:
	var sim := _park()
	sim.trick_match.calls[0] = "Kickflip"
	for mirror in [true, false]:
		for left in [true, false]:
			var arrow := "↑" if left == mirror else "↓"
			if TrickHints.current(sim, mirror, left, true, false) != "Right stick " + arrow \
					or TrickHints.current(sim, mirror, left, false, true) != "Swipe " + arrow:
				return false
	var game := sim.trick_match
	game.calls[0] = "180°"
	if not TrickHints.current(sim, false, false, true, false).contains("left stick ↑ through ollie"):
		return false
	for prompt in game.singles + game.obstacles + game.pairs + game.lines:
		game.calls[0] = prompt
		for index in prompt.split(TrickMatch.LINK).size():
			game.step = index
			for device in 3:
				var cue := TrickHints.current(sim, false, false, device == 1, device == 2)
				if cue == "Land clean to bank" or cue.is_empty():
					return false
	game.calls[0] = "Kickflip → Manual → Heelflip"
	game.step = 0
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.tricks.active = TrickRun.Kind.KICKFLIP
	return TrickHints.current(sim, false, false, false, false) == "Hold Space through landing"


func choice_hints() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Pop shuv-it", "Kickflip → Manual → Heelflip", "360 flip + Any grab + 180°"]
	var rules := TrickHints.match_tip(sim, false, true)
	if "LAND ANY ONE" not in rules or "One jump" not in rules or "continuous line" not in rules:
		return false
	_launch(sim, TrickRun.Kind.KICKFLIP)
	if TrickHints.current(sim, false, false, false, true, 1) != "Hold right side through landing":
		return false
	for i in 65:
		sim.set_input(Vector2.ZERO, false, false, true)
		sim.tick()
		if sim.state.is_grounded():
			break
	if game.step_slot != 1 or "STEP 3 OF 3" not in TrickHints.match_tip(sim, false, true):
		return false
	if TrickHints.current(sim, false, false, false, true, 0) != "Swipe ←" \
			or TrickHints.current(sim, false, false, false, true, 1) != "Swipe ↓" \
			or TrickHints.current(sim, false, false, false, true, 2) != "Swipe ↖":
		return false
	if "Right stick ↓" not in TrickHints.current(sim, false, false, true, false) \
			or "tap 2" not in TrickHints.current(sim, false, false, false, false):
		return false
	_pop(sim, TrickRun.Kind.HEELFLIP, true)
	return game.pending == 1 and "without holding" in TrickHints.match_tip(sim, false, true)


func curb_exit() -> bool:
	var sim := _park()
	var game := sim.trick_match
	game.calls = ["Pop shuv-it", "Indy", "Slappy"]
	for i in 127:
		sim.set_input(Vector2.RIGHT if i < 62 else Vector2.UP, false, false, true)
		sim.tick()
		if sim.state.is_grinding():
			break
	if not sim.state.is_grinding() or game.pending != 1 or game.cleared or game.prompt(2) == "Slappy":
		return false
	for device in 3:
		var cue := TrickHints.match_tip(sim, device == 1, device == 2)
		if "LAND FOR +1" not in cue or "Hold ↑ or ↓" not in cue or ["Space", "Cross", "lift on the right"][device] not in cue:
			return false
	for i in 90:
		sim.set_input(Vector2.DOWN, false, false, false, i == 0)
		sim.tick()
		if sim.state.is_grounded():
			break
	return sim.state.is_grounded() and game.cleared == 1 and not game.pending \
			and game.prompt(0) == "Pop shuv-it" and game.prompt(1) == "Indy"


func combo_prompts() -> bool:
	var game := _park(GameSession.PARK_LEVEL).trick_match
	for prompt in game.singles + game.obstacles:
		if TrickHints.is_combo(prompt):
			return false
	for prompt: String in game.pairs + game.lines:
		if not TrickHints.is_combo(prompt):
			return false
		var steps := prompt.split(TrickMatch.LINK)
		for step in steps.size():
			var heading := TrickHints.combo_heading(steps, step)
			if not heading.begins_with("COMBO"):
				return false
			if ("ONE JUMP" in heading) != (TrickMatch.TOGETHER in steps[step]):
				return false
			if steps.size() > 1 and ("STEP %d OF %d" % [step + 1, steps.size()]) not in heading:
				return false
	return true


func records() -> bool:
	var path := "user://match_%d.cfg" % OS.get_process_id()
	var progress := ParkProgress.new(path)
	var ok := progress.finish_match("A", 5) and not progress.finish_match("A", 4)
	progress = ParkProgress.new(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return ok and progress.match_best("A") == 5 and progress.match_best("B") == 0 and progress.record("A").score == 0
