extends RefCounted

func run() -> bool:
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
