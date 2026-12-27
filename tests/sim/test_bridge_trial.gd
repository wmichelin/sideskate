extends RefCounted

func cases() -> Array:
	return ["landing_window", "regrinds", "records"]


func run() -> bool:
	return landing_window() and regrinds() and records()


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
			if not run.finished or run.marks != expected or run.bank != sim.tricks.best_combo:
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
