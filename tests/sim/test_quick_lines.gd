extends RefCounted
## Feed only the assisted controls. No adjustments to the board or the park.

const K := TrickRun.Kind.KICKFLIP
const H := TrickRun.Kind.HEELFLIP
const WINDOW := BridgeTrial.WINDOW


func cases() -> Array:
	return ["choose_an_exit", "ride_or_regrind", "curb_retry", "relay", "personal_bests"]


func run() -> bool:
	return choose_an_exit() and ride_or_regrind() and curb_retry() and relay() and personal_bests()


func _model(path: String) -> ParkModel:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(path)):
		return null
	return sim.model


func _attempt(model: ParkModel, distances: Array, flips: Array, spin := 0) -> BridgeTrial:
	var sim := PlayerSim.new()
	if not sim.setup_from_model(model):
		return null
	var line := BridgeTrial.new(model)
	var pop_count := 0
	for tick in 480:
		var remaining := (line.end if line.caught else line.edge) - sim.state.position.x
		var release: bool = sim.state.is_grinding() and pop_count < distances.size() and remaining <= distances[pop_count]
		var flip: int = flips[pop_count] if release else TrickRun.NONE
		if release:
			pop_count += 1
		line.step(sim, not release and pop_count < distances.size(), release, flip, spin)
		if line.finished:
			break
	if not line.finished or line.bank != line.points(sim.tricks.combo()):
		return null
	var park := sim.tricks.combo()
	if park.total != sim.tricks.best_combo:
		return null
	# In an uninterrupted line, replace each park flip with 300 points.
	if not line.repeated_grind():
		var subtotal: int = park.points
		var seen := {}
		for kind in flips.slice(0, pop_count):
			if kind <= TrickRun.Kind.OLLIE:
				continue
			subtotal += 300 - TrickRun.POINTS[kind]
			seen[kind] = true
		if line.bank != subtotal * (park.multiplier + int(seen.size() > 1)):
			return null
	return line


func choose_an_exit() -> bool:
	var model := _model(BridgeTrial.SPLIT)
	if model == null:
		return false
	for entry in [WINDOW, 125.0, 14.0]:
		for exit in [BridgeTrial.STREET_FAR, 360.0, BridgeTrial.STREET_NEAR, WINDOW, 115.0, 16.0]:
			var street: bool = exit >= BridgeTrial.STREET_NEAR
			var mark := BridgeTrial.STREET if street else BridgeTrial.BOTH
			for spin in [0, 1]:
				var line := _attempt(model, [entry, exit], [K, H], spin)
				if line == null or line.course != BridgeTrial.SPLIT or line.bank <= 0 or line.marks != (mark | BridgeTrial.MIX):
					print("Expected ", mark, " at ", [entry, exit, spin], " got ", [line.marks, line.names] if line != null else null)
					return false
	var repeat := _attempt(model, [140, 360], [K, K])
	return repeat != null and repeat.marks == BridgeTrial.STREET


func ride_or_regrind() -> bool:
	var model := _model(BridgeTrial.SPLIT)
	if model == null:
		return false
	var ride := _attempt(model, [140], [K])
	var regrind := _attempt(model, [140, 560], [K, H])
	var clean := _attempt(model, [140, 120, 120], [K, H, K])
	return ride != null and ride.marks == 0 and ride.bank > 0 \
			and regrind != null and regrind.rail_number == 1 and regrind.names.count("Grind") == 2 and regrind.marks == 0 and regrind.repeated_grind() and not regrind.mixed \
			and clean != null and clean.rail_number == 2 and clean.marks == (BridgeTrial.BOTH | BridgeTrial.MIX) \
			and clean.names.back() == "Kickflip"


func curb_retry() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(BridgeTrial.SPLIT)):
		return false
	var trial := BridgeTrial.new(sim.model)
	for tick in 480:
		var release := tick in [36, 96, 189]
		trial.step(sim, not release and tick < 189, release, K)
		if trial.finished:
			break
	return trial.bank > 0 and trial.names.count("Slappy") == 2 \
			and trial.rail_number == 2 and trial.marks == BridgeTrial.BOTH


func relay() -> bool:
	var model := _model(BridgeTrial.RELAY)
	if model == null:
		return false
	for gap in [WINDOW, 130, 14]:
		for jumps in range(1, 5):
			for spin in [0, -1]:
				var line := _attempt(model, [gap, gap, gap, gap].slice(0, jumps), [K, H, K, H], spin)
				var stamps := BridgeTrial.PAIR if jumps >= 2 else 0
				if jumps >= 3:
					stamps |= BridgeTrial.TRIPLE
					if spin:
						stamps |= BridgeTrial.SPIN
				if line == null or line.course != BridgeTrial.RELAY or line.rail_number != mini(3, jumps) or line.marks != stamps:
					print("Relay ", [gap, jumps, spin], " got ", [line.marks, line.names] if line != null else null)
					return false
	return true


func personal_bests() -> bool:
	var path := "user://test-quick-%d.cfg" % Time.get_ticks_usec()
	var profile := ParkProgress.new(path)
	profile.finish_bridge(6008, BridgeTrial.FLIP_IN)
	profile.finish_bridge(9500, 0, BridgeTrial.SPLIT, BridgeTrial.BOTH)
	profile.finish_bridge(4900, 0, BridgeTrial.SPLIT, BridgeTrial.STREET)
	profile.finish_bridge(4901, 0, BridgeTrial.SPLIT, BridgeTrial.STREET | BridgeTrial.MIX)
	profile.finish_bridge(3400, 0, BridgeTrial.SPLIT, BridgeTrial.STREET)
	profile.finish_bridge(0, BridgeTrial.BOTH | BridgeTrial.MIX, BridgeTrial.SPLIT)
	profile.finish_bridge(18123, BridgeTrial.PAIR, BridgeTrial.RELAY)
	var saved := ParkProgress.new(path)
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	return saved.bridge_record() == {"best": 6008, "marks": BridgeTrial.FLIP_IN} \
			and saved.bridge_record(BridgeTrial.RELAY) == {"best": 18123, "marks": BridgeTrial.PAIR} \
			and saved.bridge_record(BridgeTrial.SPLIT) == {"best": 9500, "marks": BridgeTrial.BOTH | BridgeTrial.MIX} \
			and saved.split_best(true) == 4901 and saved.split_best(false) == 9500
