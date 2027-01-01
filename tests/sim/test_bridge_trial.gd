extends RefCounted

func cases() -> Array:
	return ["steer_then_coast", "turn_away", "ground_turn", "landing_window", "regrinds", "curb_boardslide", "must_reach_a_rail", "score_repeated_hops", "immediate_exit", "mix", "records"]


func run() -> bool:
	return steer_then_coast() and turn_away() and ground_turn() and landing_window() and regrinds() and curb_boardslide() and must_reach_a_rail() and score_repeated_hops() and immediate_exit() and mix() and records()


func steer_then_coast() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
		return false
	var run := BridgeTrial.new(sim.model)
	for i in 8:
		run.step(sim, false, false, TrickRun.NONE, 0, Vector2(-1, 1))
	var heading := sim.state.tangent_velocity.normalized()
	var depth := sim.state.position.y
	if not run.started or heading.x <= 0 or depth <= sim.model.spawn_z or sim.ollie_charge != 0.0:
		return false
	for i in 6:
		run.step(sim, false, false)
	if sim.last_wish != Vector2.ZERO or not sim.state.tangent_velocity.normalized().is_equal_approx(heading) or sim.state.position.y <= depth:
		return false
	for i in 16:
		run.step(sim, false, false, TrickRun.NONE, 0, Vector2.RIGHT)
	return sim.state.tangent_velocity.y < 0 and sim.state.facing == "r" and not run.finished


func turn_away() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
		return false
	var run := BridgeTrial.new(sim.model)
	for i in 480:
		run.step(sim, false, false, TrickRun.NONE, 0, Vector2(0.0, -0.6))
	return run.finished and run.timed_out and not run.bank and not run.marks


func ground_turn() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
		return false
	var run := BridgeTrial.new(sim.model)
	for i in 7:
		run.step(sim, false, false, TrickRun.NONE, 0, Vector2.RIGHT.rotated(i * PI / 6))
	for i in 50:
		run.step(sim, false, false)
		if sim.tricks.award == 100:
			return not run.finished and run.bank == 0 and run.marks == 0
	return false


func landing_window() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
		return false
	var run := BridgeTrial.new(sim.model)
	for i in 15:
		run.step(sim, false, false)
	if sim.state.tick != 0 or run.started:
		return false
	for first in range(87, 112):
		for style in 4:
			sim.setup_from_model(sim.model)
			run = BridgeTrial.new(sim.model)
			for i in 345:
				var trick := TrickRun.NONE
				if i == first and style & 1:
					trick = TrickRun.Kind.KICKFLIP
				elif i == 189 and style & 2:
					trick = TrickRun.Kind.HEELFLIP
				var second: bool = (style & 2) != 0 and i == 189
				run.step(sim, i < first or (i >= 154 and i < 189 and (style & 2) != 0), i == first or second, trick)
				if run.finished:
					break
			var expected := 0 if first < 88 or first > 109 else (1 | style << 1)
			if first == 87 and QuickLineTips.miss_detail(run) != "4 cm before gold":
				return false
			var park := sim.tricks.combo()
			var flips := int(bool(style & 1)) + int(bool(style & 2))
			var points: int = (park.points + 200 * flips) * (park.multiplier + int(flips == 2))
			if not run.finished or run.marks != expected or run.bank != (points if expected else 0):
				print("Unexpected run ", first, " ", style, " ", run.marks, " ", run.names, " ", run.bank)
				return false
			var tick := sim.state.tick
			run.step(sim, true, false)
			if tick != sim.state.tick:
				return false
	return true


func regrinds() -> bool:
	var sim := PlayerSim.new()
	for before in [true, false]:
		if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
			return false
		var trial := BridgeTrial.new(sim.model)
		for tick in 345:
			var release := tick == 96 or tick == (36 if before else 151)
			var trick := TrickRun.NONE if before and tick == 96 else TrickRun.Kind.KICKFLIP
			trial.step(sim, not release and tick < (96 if before else 151), release, trick)
			if trial.finished:
				break
		var contacts := "Slappy" if before else "Grind"
		var expected := BridgeTrial.LINK if before else BridgeTrial.LINK | BridgeTrial.FLIP_IN
		if trial.names.count(contacts) != 2 or trial.marks != expected:
			print("Bad regrind ", trial.names, " marks ", trial.marks)
			return false
	return true


# A spinning flip can land sideways on the curb before the gap.
# Only the move between that contact and the raised rail earns Flip in.
func curb_boardslide() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
		return false
	for flip_in in [false, true]:
		sim.setup_from_model(sim.model)
		var trial := BridgeTrial.new(sim.model)
		for tick in 345:
			var release := tick in [11, 95]
			var flip := TrickRun.Kind.KICKFLIP if tick == 11 or flip_in else TrickRun.NONE
			trial.step(sim, not release and tick < 95, release, flip, 1)
			if trial.finished:
				break
		var expected := BridgeTrial.LINK | (BridgeTrial.FLIP_IN if flip_in else 0)
		if "Boardslide" not in trial.names or trial.marks != expected:
			print("Bad curb entry ", trial.names, " contacts ", sim.tricks.rails, " marks ", trial.marks)
			return false
	return true


func must_reach_a_rail() -> bool:
	var sim := PlayerSim.new()
	for course in BridgeTrial.COURSES:
		if not sim.setup_from_text(FileAccess.get_file_as_string(course)):
			return false
		# The shorter approach on Pier Relay can actually reach its
		# first rail at this cadence. On every course, just holding fails.
		for rapid in ([false] if course == BridgeTrial.RELAY else [false, true]):
			sim.setup_from_model(sim.model)
			var trial := BridgeTrial.new(sim.model)
			for tick in 480:
				var pop: bool = rapid and tick > 0 and tick % 10 == 0
				trial.step(sim, not pop, pop, TrickRun.Kind.IMPOSSIBLE, 1)
				if trial.finished:
					break
			if not trial.finished or trial.caught or trial.bank or trial.marks:
				print("Scored without a rail ", course, " ", trial.names, " bank ", trial.bank)
				return false
			if sim.tricks.best_combo == 0:
				return false # The curb still scores in regular skating.
	return true


func score_repeated_hops() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
		return false
	for spin in [0, 1]:
		sim.setup_from_model(sim.model)
		var trial := BridgeTrial.new(sim.model)
		var previous := 0
		for tick in 480:
			var pop := tick > 0 and tick % 9 == 0
			var grinds := sim.tricks.rails.size()
			trial.step(sim, not pop, pop, TrickRun.Kind.IMPOSSIBLE, spin)
			if sim.tricks.rails.size() > grinds:
				var mult := trial.multiplier(sim.tricks.combo())
				var repeats: bool = grinds > 0 and sim.tricks.rails[-1] == sim.tricks.rails[-2]
				if (repeats and mult != previous) or (not repeats and mult <= previous):
					return false
				previous = mult
			if trial.finished:
				break
		var final := sim.tricks.combo()
		# These hops bank 1,200 in repeated flips, plus 200 in repeat
		# rotations with spin held. None of those points multiply.
		var flat: int = 1200 + 200 * spin
		if not trial.repeated_grind() or trial.mixed or trial.bank <= 0 or trial.bank >= sim.tricks.award \
				or trial.bank != (final.points - flat) * (previous + 1 + spin) + flat:
			print("Unexpected multiplier ", trial.bank, " ", previous, " ", final)
			return false
	return true


# On tick 201 the rider can jump again before traveling any distance
# on the second contact. That must count as returning to the same rail.
func immediate_exit() -> bool:
	var sim := PlayerSim.new()
	for course in [BridgeTrial.COURSE, BridgeTrial.SPLIT]:
		if not sim.setup_from_text(FileAccess.get_file_as_string(course)):
			return false
		for exit_tick in [201, 202]:
			sim.setup_from_model(sim.model)
			var trial := BridgeTrial.new(sim.model)
			for tick in 300:
				var pop := tick in [96, 156, exit_tick]
				var flip := TrickRun.Kind.HEELFLIP if tick == 156 else TrickRun.Kind.KICKFLIP
				trial.step(sim, not pop and tick < exit_tick, pop, flip)
				if trial.finished:
					break
			var expected := 6412 if exit_tick == 201 else 6456
			var marks := BridgeTrial.ALL if course == BridgeTrial.COURSE else 0
			if not trial.finished or not trial.repeated_grind() or trial.mixed or trial.marks != marks \
					or trial.multiplier(sim.tricks.combo()) != 4 or trial.bank != expected:
				print("Immediate exit ", sim.model.name, " ", exit_tick, " ", trial.names, " ", trial.marks, " ", trial.bank)
				return false
	return true


# The two face buttons on a controller can match any swipe pairing.
func mix() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.COURSE)):
		return false
	for first in TrickRun.TOUCH_FLIPS:
		for second in [first, TrickRun.Kind.KICKFLIP, TrickRun.Kind.HEELFLIP]:
			sim.setup_from_model(sim.model)
			var trial := BridgeTrial.new(sim.model)
			for tick in 270:
				var pop := tick in [96, 189]
				trial.step(sim, not pop and tick < 189, pop, first if tick == 96 else second, 1)
				if trial.finished:
					break
			var expected := 13212 if first == second else 15414
			if not trial.finished or trial.bank != expected or trial.mixed != (first != second):
				print("Flip parity ", first, " ", second, " ", trial.names, " ", trial.bank)
				return false
			# Regular park scoring still distinguishes the original trick values.
			var raw: int = 1602 + TrickRun.POINTS[first] + TrickRun.POINTS[second]
			if sim.tricks.award != raw * 6:
				return false
	return true


func records() -> bool:
	var path := "user://test-bridge-%d.cfg" % Time.get_ticks_usec()
	var profile := ParkProgress.new(path)
	profile.finish_match("Park", 4)
	profile.finish_bridge(3086, 0)
	profile.finish_bridge(0, BridgeTrial.LINK | BridgeTrial.FLIP_IN)
	profile.finish_bridge(412, BridgeTrial.LINK | BridgeTrial.FLIP_OUT)
	var loaded := ParkProgress.new(path)
	var ok := loaded.bridge_record() == {"best": 3086, "marks": BridgeTrial.ALL} and loaded.match_best("Park") == 4
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(path + suffix)
	return ok
