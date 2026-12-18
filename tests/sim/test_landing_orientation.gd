extends RefCounted

const PLAYER := preload("res://scripts/player.gd")


func cases() -> Array:
	return ["momentum_coast", "pipe_return", "short_pipe_flip", "charged_pipe_flip",
			"stationary_spin", "ground_roll_reversal", "quick_relaunch", "spun_landing_continuity"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _check(ok: bool, reason: String) -> bool:
	if not ok:
		push_error(reason)
	return ok


func _fixture(side: String):
	var player = PLAYER.new()
	player.depth = PseudoDepthBody.new()
	player._sim = PlayerSim.new()
	player._sim.setup_from_text(FileAccess.get_file_as_string("res://tests/levels/runtime/flat.ssk"))
	var state: SimState = player._sim.state
	state.set_facing_side(side)
	state.mode = SimState.Mode.AIRBORNE
	state.air_launch_surface_id = state.surface_id
	state.surface_id = ""
	state.position.z = 4000.0
	state.reset_air_spin()
	_capture(player)
	return player


func _capture(player) -> Vector2:
	var state: SimState = player._sim.state
	player.visual_facing_h = state.visual_facing
	player.facing_yaw = state.facing_yaw + state.spin_yaw
	player._capture_pose_snapshots()
	var pose: LogicalPose = player._pose_curr
	return Vector2(pose.facing_yaw + (PI if pose.facing_h < 0 else 0.0), pose.board_yaw)


func _dispose(player) -> void:
	player.depth.free()
	player.free()


func momentum_coast() -> bool:
	for side in ["l", "r"]:
		var player = _fixture(side)
		var sim: PlayerSim = player._sim
		var speed := 300.0 if side == "l" else -300.0
		sim.state.position.z = 2.0
		sim.state.velocity = Vector3(speed, 0, -150)
		var before := _capture(player)
		for tick in 45:
			sim.set_input(Vector2.ZERO, false, false)
			sim.tick()
			var after := _capture(player)
			if not _check(sim.state.is_grounded() and not sim.state.falling
					and sim.state.facing != side and absf(sim.state.tangent_velocity.x - speed) < 0.01
					and absf(angle_difference(before.x + PI, after.x)) < 0.01
					and absf(angle_difference(before.y, after.y)) < 0.01,
					"Landing must face the roll without changing board yaw or speed: %s tick %s" % [side, tick]):
				_dispose(player)
				return false
		_dispose(player)
	return true


func pipe_return() -> bool:
	# Release a clockwise 180 on the way up, or hold a counterclockwise 360 through the apex.
	return _pipe_return(-PI) and _pipe_return(TAU)


func _pipe_return(target: float) -> bool:
	for direction in [-1.0, 1.0]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(FileAccess.get_file_as_string("res://tests/levels/runtime/pipe.ssk")):
			return false
		var riding_back := "l" if direction > 0.0 else "r"
		var launched := false
		var completed_spin := false
		var remounted := false
		for tick in 180:
			var s := sim.state
			var climbing := not launched and s.u < 0.89
			var spinning := launched and not completed_spin
			# A full rotation needs the extra height of a charged pipe ollie.
			var pop := target == TAU and not launched
			sim.set_input(Vector2(direction if climbing else 0.0, 0), false, false,
					pop and climbing, pop and not climbing, spinning and target > 0.0, spinning and target < 0.0)
			sim.tick()
			launched = launched or s.is_hanging()
			completed_spin = completed_spin or absf(s.spin_yaw) >= absf(target)
			if s.is_hanging() and not _check(is_zero_approx(s.facing_yaw)
					and s.visual_facing == s.spin_takeoff_facing and s.facing == s.facing_from_spin_yaw(),
					"Pipe apex added a turn to manual spin: spin=%s extra=%s" % [s.spin_yaw, s.facing_yaw]):
				return false
			if launched and s.is_grounded():
				if not remounted and not _check(completed_spin and sim.model.pipes.has(s.surface_id)
						and s.tangent_velocity.x < 0.0,
						"Spin must land downhill on the source pipe: direction=%s yaw=%s surface=%s" % [
							direction, s.spin_yaw, s.surface_id]):
					return false
				remounted = true
				if not _check(not s.falling and s.facing == riding_back,
						"Pipe return must face into the bowl from contact through coast: %s" % direction):
					return false
				if sim.model.patches.has(s.surface_id):
					break
		if not _check(remounted and sim.model.patches.has(sim.state.surface_id)
				and sim.state.tangent_velocity.x * direction < 0.0, "Pipe return must roll onto the flat"):
			return false
	return true


func short_pipe_flip() -> bool:
	return _flip_return(false)


func charged_pipe_flip() -> bool:
	return _flip_return(true)


func _flip_return(charged: bool) -> bool:
	for direction in [-1.0, 1.0]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(FileAccess.get_file_as_string("res://tests/levels/runtime/pipe.ssk")):
			return false
		var s := sim.state
		var source := ""
		var launch_u := 0.65 if charged else 0.15
		var landed := false
		for tick in 180:
			var climb := source.is_empty() and (not sim.model.pipes.has(s.surface_id) or s.u < launch_u)
			var flick := source.is_empty() and not climb
			if flick:
				source = s.surface_id
			var airborne := s.is_airborne()
			var height := s.position.z
			var speed := s.velocity.z
			sim.set_input(Vector2(direction if climb else 0.0, 0), false, false,
					charged and climb, flick, false, airborne, false, false, 0.0,
					TrickRun.Kind.KICKFLIP if flick else TrickRun.NONE)
			sim.tick()
			if s.falling or (landed and not s.is_grounded()):
				return _check(false, "Pipe flip must roll away without another launch")
			if airborne and s.is_airborne() and s.velocity.z > speed:
				return _check(false, "A pipe contact added lift during a flip")
			if airborne and s.is_grounded():
				landed = true
				if not _check(s.surface_id == source and s.tangent_velocity.x < 0.0
						and absf(s.tangent_velocity.x) <= sim.max_speed,
						"Pipe flip must return downhill on its own pipe within the speed limit"):
					return false
				var dt := SimTolerances.FIXED_DT
				var travel := absf(speed + SimTolerances.GRAVITY * dt) * dt
				if charged and height - s.position.z > travel + SimTolerances.CONTACT_EPS:
					return _check(false, "Air-out landing skipped the top of the pipe")
			if landed and sim.model.patches.has(s.surface_id):
				break
		if not _check(landed and sim.model.patches.has(s.surface_id) and s.tangent_velocity.x * direction < 0,
				"Pipe flip must finish rolling back into the bowl"):
			return false
	return true


func stationary_spin() -> bool:
	var player = _fixture("r")
	var sim: PlayerSim = player._sim
	sim.state.position.z = 2.0
	sim.state.velocity.z = -150.0
	sim.state.spin_yaw = PI
	sim.tick()
	var ok := _check(sim.state.is_grounded() and not sim.state.falling and sim.state.facing == "l",
			"A stationary 180 has no roll direction and keeps the completed turn")
	_dispose(player)
	return ok


func ground_roll_reversal() -> bool:
	for side in ["l", "r"]:
		var player = _fixture(side)
		var sim: PlayerSim = player._sim
		var direction := 1.0 if side == "r" else -1.0
		sim.state.position.z = 2.0
		sim.state.velocity = Vector3(direction * 300.0, 0, -150)
		sim.tick()
		for tick in 40:
			sim.set_input(Vector2(-direction, 0), false, false)
			sim.tick()
		if not _check(sim.state.is_grounded() and not sim.state.falling
				and sim.state.tangent_velocity.x * direction < -50.0
				and sim.state.facing != side,
				"Ground steering must still turn the rider when reversing a roll"):
			_dispose(player)
			return false
		_dispose(player)
	return true


func quick_relaunch() -> bool:
	var player = _fixture("r")
	var sim: PlayerSim = player._sim
	sim.state.position.z = 2.0
	sim.state.velocity = Vector3(300, 0, -150)
	sim.state.spin_yaw = deg_to_rad(112.0)
	var before := _capture(player)
	for tick in 40:
		sim.set_input(Vector2.ZERO, false, false, tick < 4, tick == 4)
		sim.tick()
		var after := _capture(player)
		if not _check((tick != 4 or sim.state.is_airborne())
				and absf(angle_difference(before.x, after.x)) < 0.16
				and absf(angle_difference(after.x + PI, after.y)) < 0.001,
				"Immediate ollie must carry the unfinished pivot without separating the board"):
			_dispose(player)
			return false
		before = after
	_dispose(player)
	return _check(absf(angle_difference(before.x, PI)) < 0.001, "Quick ollie must finish the pivot")


func spun_landing_continuity() -> bool:
	for side in ["l", "r"]:
		for turns in [-2, -1, 1, 2]:
			for residual in [-1.35, -0.15, 0.15, 1.35]:
				var player = _fixture(side)
				var sim: PlayerSim = player._sim
				var speed := 300.0 if side == "r" else -300.0
				sim.state.velocity = Vector3(speed, 0, 0)
				var target: float = turns * PI + residual
				var start := _capture(player)
				var previous := start
				# Drive real spin input in fixed ticks, including both half-turn crossings.
				while absf(sim.state.spin_yaw) < absf(target):
					sim.set_input(Vector2.ZERO, false, false, false, false, target > 0, target < 0)
					sim.tick()
					var current := _capture(player)
					if not _check(absf(angle_difference(previous.x, current.x)) < 0.15,
							"Continuous spin must not double-flip the rider at a half-turn"):
						_dispose(player)
						return false
					previous = current
				var contact_residual: float = sim.state.spin_yaw - turns * PI
				var board_target := previous.y - contact_residual
				sim.state.position.z = 2.0
				sim.state.velocity.z = -150.0
				for tick in 45:
					sim.set_input(Vector2.ZERO, false, false)
					sim.tick()
					var current := _capture(player)
					if not _check(sim.state.is_grounded() and not sim.state.falling
							and sim.state.facing == side
							and absf(angle_difference(previous.x, current.x)) < 0.15
							and absf(angle_difference(current.x - start.x, current.y - start.y)) < 0.001
							and absf(angle_difference(previous.y, current.y)) < 0.15,
							"Rider and board must complete the pivot together: %s turns %s tick %s" % [side, turns, tick]):
						_dispose(player)
						return false
					previous = current
				if not _check(absf(angle_difference(start.x + turns * PI, previous.x)) < 0.01
						and absf(angle_difference(board_target, previous.y)) < 0.01,
						"Rider and board must keep the completed spin"):
					_dispose(player)
					return false
				_dispose(player)
	return true
