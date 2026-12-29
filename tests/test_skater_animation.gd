extends RefCounted

const MODEL := preload("res://assets/street/street_skater.glb")
const DT := 1.0 / 60.0


func cases() -> Array:
	return ["distinct_footwork", "charge_holds_and_cancels", "successful_ollie_and_landing", "hang_ollie_clock_follows_launch", "kickflip_follows_flat_flight", "charged_ramp_ollie_flips", "kickflip_roll_and_catch", "rear_flip_timing", "airborne_flip_rotations", "kickflip_front_leg_tracks_nose", "short_ollies_clear_the_floor", "ride_off_and_fall_recovery", "two_wheel_balance", "planted_feet_and_board", "benihana_kick", "pop_slides_with_rear_foot_planted", "knees_and_pop_sequence", "ollie_upper_body_balance", "elbows_flex_forward", "board_follows_baked_pose", "descent_prepares_and_landing_compresses", "held_crouch_stays_alive_and_planted"]


func run() -> bool:
	var ok := true
	for test in cases():
		ok = bool(call(test)) and ok
	return ok


func _fixture() -> Dictionary:
	var node := MODEL.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(node)
	var player := node.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var skeleton := node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var controller := SkaterAnimationController.new()
	controller.configure(player)
	return {"node": node, "player": player, "skeleton": skeleton, "controller": controller}


func _check(ok: bool, reason: String) -> bool:
	if not ok:
		push_error(reason)
	return ok


func charge_holds_and_cancels() -> bool:
	var f := _fixture()
	var controller: SkaterAnimationController = f.controller
	var skeleton: Skeleton3D = f.skeleton
	var pelvis := skeleton.find_bone("pelvis")
	var ride_height := skeleton.get_bone_pose_position(pelvis).y
	for i in 90:
		controller.tick(DT, false, false, 1.0, false, false, 0.0)
	var crouch_height := skeleton.get_bone_pose_position(pelvis).y
	var ok := _check(controller.pose_name == controller.CHARGE_HOLD and ride_height - crouch_height > 0.12,
		"Holding charge must hold a visibly lower pelvis without replaying the crouch")
	for i in 15:
		controller.tick(DT, false, false, 0.0, false, false, 0.0)
	ok = _check(controller.pose_name == controller.RIDE and absf(skeleton.get_bone_pose_position(pelvis).y - ride_height) < 0.015,
		"Cancelled charge must return to the ride pose") and ok
	f.node.free()
	return ok


func successful_ollie_and_landing() -> bool:
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	c.tick(DT, false, false, 1.0, false, false, 0)
	c.tick(DT, true, false, 0, true, false, 450)
	var ok := _check(c.pose_name == c.OLLIE, "A charged ollie starts with the pop")
	for i in 30:
		c.tick(DT, true, false, 0, false, false, -100)
	ok = _check(c.pose_name == c.AIR, "A descending ollie must extend for landing") and ok
	c.tick(DT, false, false, 0, false, false, 0)
	ok = _check(c.pose_name == c.LAND, "Real airborne-to-ground contact must trigger landing") and ok
	for i in 30:
		c.tick(DT, false, false, 0, false, false, 0)
	ok = _check(c.pose_name == c.RIDE, "Landing must settle back into riding") and ok
	f.node.free()
	return ok


func hang_ollie_clock_follows_launch() -> bool:
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	var player: AnimationPlayer = f.player
	var ok := true
	for ascent_ticks in [9, 32]:
		c.reset()
		var launch_speed := float(ascent_ticks) * 32.0
		var tracks_arc := true
		var at_apex := 0.0
		var after_apex := 0.0
		var skeleton: Skeleton3D = f.skeleton
		var pelvis := _bone(skeleton, "pelvis")
		for tick in range(ascent_ticks * 2 + 1):
			var speed := launch_speed - tick * 32.0
			c.tick(DT, true, false, 0.0, tick == 0, false, speed)
			var rising := speed > 0.0
			var clip := c.OLLIE if rising else c.AIR
			var fraction := 1.0 - speed / launch_speed if rising else -speed / launch_speed
			var position := player.current_animation_position / player.get_animation(clip).length
			tracks_arc = tracks_arc and c.pose_name == clip and absf(position - fraction) < 0.001
			if tick == ascent_ticks:
				at_apex = skeleton.get_bone_global_pose(pelvis).origin.y
			if tick == ascent_ticks + ceili(float(ascent_ticks) / 4.0):
				after_apex = skeleton.get_bone_global_pose(pelvis).origin.y
		ok = _check(after_apex - at_apex > 0.015, "Landing preparation must already be moving in the first quarter of descent") and ok
		ok = _check(tracks_arc, "A %d-tick ascent must finish the pop at its physical apex and extend over its own descent" % ascent_ticks) and ok
		c.tick(DT, false, false, 0.0, false, false, 0.0)
		var landing := c.HEAVY_LAND if launch_speed > c.HEAVY_SPEED else c.LAND
		ok = _check(c.pose_name == landing, "Contact must interrupt the air clock immediately") and ok
		c.tick(DT, true, false, 0.0, false, false, -325.0)
		var ride_off_time := player.current_animation_position / player.get_animation(c.AIR).length
		ok = _check(c.pose_name == c.AIR and absf(ride_off_time - 0.5) < 0.001,
				"A new ride-off must use ordinary fall speed after landing") and ok
	# A new rise, fall or reset can also interrupt an ollie without a landing.
	for interruption in ["rise", "fall", "reset"]:
		c.tick(DT, true, false, 0.0, true, false, 320.0)
		c.tick(DT, true, false, 0.0, false, false, -80.0)
		match interruption:
			"rise":
				c.tick(DT, true, false, 0.0, false, false, 160.0)
			"fall":
				c.tick(DT, true, true, 0.0, true, false, 320.0)
				ok = _check(c.pose_name == c.FALL, "A fall must take priority over a pop") and ok
			"reset":
				c.reset()
		c.tick(DT, true, false, 0.0, false, false, -325.0)
		var air_time := player.current_animation_position / player.get_animation(c.AIR).length
		ok = _check(c.pose_name == c.AIR and absf(air_time - 0.5) < 0.001,
				"%s must discard the previous ollie's descent speed" % interruption) and ok
	f.node.free()
	return ok


func kickflip_follows_flat_flight() -> bool:
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	var player: AnimationPlayer = f.player
	var ok := true
	for charge_ticks in [2, 3, 15]:
		var sim := PlayerSim.new()
		if not sim.setup_from_path("res://tests/levels/runtime/flat.ssk"):
			f.node.free()
			return false
		c.reset()
		var launched := false
		var landed := false
		var launch_speed := 0.0
		var last_progress := 0.0
		var seen_apex := false
		for tick in range(charge_ticks + 120):
			sim.set_input(Vector2.ZERO, false, false, tick < charge_ticks, tick == charge_ticks,
					false, false, false, tick == charge_ticks)
			sim.tick()
			var air := sim.state.is_airborne()
			var popped := sim.ollie_just_popped
			sim.ollie_just_popped = false
			var speed := sim.state.velocity.z
			c.tick(DT, air, false, sim.ollie_charge, popped, false, speed,
					sim.tricks)
			if popped:
				launched = true
				launch_speed = speed
			if launched and not air:
				landed = c.pose_name == c.LAND
				break
			if air and launch_speed < c.MIN_SNAP_SPEED:
				ok = _check(c.pose_name == c.AIR, "A weak tap must use the restrained air pose") and ok
			elif air:
				var progress := player.current_animation_position / player.get_animation(c.KICKFLIP).length
				var expected := clampf(0.5 * (1.0 - speed / launch_speed), 0.0, 1.0)
				ok = _check(c.pose_name == c.KICKFLIP and absf(progress - expected) < 0.001
						and progress >= last_progress, "The kickflip must follow the measured air arc continuously") and ok
				seen_apex = seen_apex or (last_progress <= 0.5 and progress >= 0.5)
				last_progress = progress
		ok = _check(launched and landed, "Each jump must hand off to landing on real contact") and ok
		if charge_ticks >= 3:
			ok = _check(seen_apex and last_progress > 0.94, "The flip must span the apex and reach its catch before contact") and ok
	# A pop during a hang or transfer and a stale airborne release keep their normal poses.
	c.reset()
	c.tick(DT, true, false, 0.0, true, false, 480.0)
	ok = _check(c.pose_name == c.OLLIE, "A pop during a hang or transfer must retain its normal pose") and ok
	c.tick(DT, true, false, 0.0, true, false, 480.0)
	ok = _check(c.pose_name == c.OLLIE, "An airborne charge release must not start a kickflip") and ok
	c.reset()
	var tricks := TrickRun.new()
	var state := SimState.new()
	state.mode = SimState.Mode.AIRBORNE
	state.velocity.z = 480.0
	tricks.observe(state, true, 0.0, true, 0.0)
	c.tick(DT, true, false, 0.0, true, false, 480.0, tricks)
	for speed in [-480.0, -520.0, -600.0]:
		state.velocity.z = speed
		tricks.observe(state, false, 0.0, false, 0.0)
		c.tick(DT, true, false, 0.0, false, false, speed, tricks)
		ok = _check(c.pose_name == c.KICKFLIP and is_equal_approx(player.current_animation_position,
				player.get_animation(c.KICKFLIP).length), "A lower landing must hold the completed catch") and ok
	c.tick(DT, true, true, 0.0, false, false, -620.0, tricks)
	ok = _check(c.pose_name == c.FALL, "A fall must interrupt a flip") and ok
	f.node.free()
	return ok


func charged_ramp_ollie_flips() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_path("res://tests/levels/runtime/ramp.ssk"):
		return false
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	var flipped := false
	for tick in range(180):
		var release := sim.state.is_grounded() and sim.model.ramps.has(sim.state.surface_id) and sim.state.u > 0.15
		sim.set_input(Vector2.RIGHT, false, false, not release, release, false, false, false, release)
		sim.tick()
		c.tick(DT, sim.state.is_airborne(), sim.state.falling, sim.ollie_charge,
				sim.ollie_just_popped, false, sim.state.velocity.z, sim.tricks)
		if release:
			flipped = sim.ollie_just_popped and sim.model.ramps.has(sim.state.air_launch_surface_id) and c.pose_name == c.KICKFLIP
			break
	f.node.free()
	return _check(flipped, "A flip press with a charged ramp pop must start the full flip")


func kickflip_roll_and_catch() -> bool:
	var f := _fixture()
	var player: AnimationPlayer = f.player
	var skel: Skeleton3D = f.skeleton
	var marker := _bone(skel, "board_pose")
	var front := _bone(skel, "foot.L")
	var rear := _bone(skel, "foot.R")
	var front_sole := _sole_contacts(f.node, skel, front)
	var rear_sole := _sole_contacts(f.node, skel, rear)
	var clip := SkaterAnimationController.KICKFLIP
	var duration := player.get_animation(clip).length
	player.play(clip, 0.0)
	var previous_roll := 0.0
	var total_roll := 0.0
	var nose_forward := true
	var cleared_inversion := false
	var rear_first := false
	var caught := true
	for tick in range(61):
		player.seek(duration * tick / 60.0, true)
		player.advance(0.0)
		var board := _board_pose(skel, marker)
		var nose := board.basis.x.normalized()
		var remove_pitch := Quaternion(Vector3.RIGHT, nose).inverse()
		var normal := remove_pitch * board.basis.y.normalized()
		var roll := atan2(normal.z, normal.y)
		total_roll += wrapf(roll - previous_roll, -PI, PI)
		previous_roll = roll
		nose_forward = nose_forward and nose.dot(Vector3.RIGHT) > 0.7
		var lead := skel.get_bone_global_pose(front)
		var trail := skel.get_bone_global_pose(rear)
		if normal.y < -0.9:
			cleared_inversion = cleared_inversion or ((remove_pitch * lead.origin).y > 0.28
					and (remove_pitch * trail.origin).y > 0.28)
		var lead_seated := _touches_deck(front_sole, board.affine_inverse() * lead, 0.012)
		var rear_seated := _touches_deck(rear_sole, board.affine_inverse() * trail, 0.012)
		if tick >= 38 and absf(total_roll) > TAU * 0.96:
			rear_first = rear_first or (rear_seated and not lead_seated)
		if tick >= 52:
			caught = caught and lead_seated and rear_seated and normal.y > 0.98
	var ok := _check(nose_forward and absf(total_roll + TAU) < 0.08,
			"The board must roll once toward its toe edge about its longitudinal axis")
	ok = _check(cleared_inversion, "Both feet must lift clear while the deck is upside down") and ok
	ok = _check(rear_first and caught, "The rear sole must catch first, with both soles seated before landing") and ok
	f.node.free()
	return ok


func rear_flip_timing() -> bool:
	var f := _fixture()
	var controller: SkaterAnimationController = f.controller
	var skeleton: Skeleton3D = f.skeleton
	var marker := _bone(skeleton, "board_pose")
	var ok := true
	for kind in [TrickRun.Kind.KICKFLIP, TrickRun.Kind.HEELFLIP]:
		for attempt in 4:
			var charge := 16 if attempt % 2 else 0
			var riding_switch := attempt >= 2
			controller.reset()
			var sim := PlayerSim.new()
			sim.setup_from_path("res://tests/levels/runtime/flat.ssk")
			var arc := 0
			var roll := 0.0
			var peak := 0.0
			var turning := 0
			var caught := false
			for tick in 80:
				sim.set_input(Vector2.ZERO, false, false, tick < charge, tick == charge,
						false, false, false, false, NAN, kind if tick == charge else TrickRun.NONE)
				sim.carving = true
				sim.tick()
				controller.tick(DT, sim.state.is_airborne(), false, sim.ollie_charge, sim.ollie_just_popped,
						false, sim.state.velocity.z, sim.tricks, false, true, riding_switch)
				sim.ollie_just_popped = false
				if tick < charge:
					continue
				if not sim.state.is_airborne():
					break
				arc += 1
				var deck := controller.board_rotation(Skateboard.marker_rotation(skeleton, marker))
				var normal := Quaternion(deck.x.normalized(), Vector3.RIGHT) * deck.y
				# The board's length points back at the camera after a 180.
				if riding_switch:
					normal = Basis(Vector3.UP, PI) * normal
				var step := angle_difference(roll, atan2(normal.z, normal.y))
				roll += step
				peak = maxf(peak, absf(step))
				if absf(step) > deg_to_rad(1.0):
					turning += 1
				if not caught and sim.tricks.progress >= TrickRun.CATCH:
					caught = true
					ok = _check(normal.y >= 0.98, "The board must level before the first possible grab") and ok
			var spin := TAU if kind == TrickRun.Kind.HEELFLIP else -TAU
			ok = _check(caught and absf(roll - spin) < 0.08 and sim.tricks.landed == kind,
					"Rear flips must complete one signed roll and bank the trick") and ok
			ok = _check(arc >= (44 if charge else 35) and turning >= (22 if charge else 17)
					and peak < deg_to_rad(32.0), "Keep the roll readable on a quick flick and a full pop") and ok
	f.node.free()
	return ok


func airborne_flip_rotations() -> bool:
	# Signed turns in regular stance: roll (kick negative), yaw (backside negative).
	const ROTATIONS := {
		TrickRun.Kind.OLLIE: Vector2i(0, 0),
		TrickRun.Kind.KICKFLIP: Vector2i(-1, 0),
		TrickRun.Kind.HEELFLIP: Vector2i(1, 0),
		TrickRun.Kind.DOUBLE_KICKFLIP: Vector2i(-2, 0),
		TrickRun.Kind.DOUBLE_HEELFLIP: Vector2i(2, 0),
		TrickRun.Kind.TRE_FLIP: Vector2i(-1, -1),
		TrickRun.Kind.LASER_FLIP: Vector2i(1, 1),
		TrickRun.Kind.HARD_FLIP_360: Vector2i(-1, 1),
		TrickRun.Kind.INWARD_HEEL_360: Vector2i(1, -1),
	}
	var f := _fixture()
	var controller: SkaterAnimationController = f.controller
	var skeleton: Skeleton3D = f.skeleton
	var marker := _bone(skeleton, "board_pose")
	var ok := true
	for kind in TrickRun.Kind.values():
		var sim := PlayerSim.new()
		sim.setup_from_path("res://tests/levels/runtime/flat.ssk")
		controller.reset()
		var roll := 0.0
		var yaw := 0.0
		var deck := Basis.IDENTITY
		var pitch := 0.0
		var wrap := 0.0
		for tick in 70:
			var flip: bool = tick == 24 and kind != TrickRun.Kind.OLLIE
			sim.set_input(Vector2.ZERO, false, false, tick < 16, tick == 16,
					false, false, false, false, NAN, kind if flip else TrickRun.NONE)
			sim.tick()
			if tick > 16 and sim.state.is_grounded():
				break
			controller.tick(DT, sim.state.is_airborne(), false, sim.ollie_charge,
					sim.ollie_just_popped, false, sim.state.velocity.z, sim.tricks)
			sim.ollie_just_popped = false
			deck = controller.board_rotation(Skateboard.marker_rotation(skeleton, marker))
			if kind == TrickRun.Kind.IMPOSSIBLE:
				pitch += angle_difference(pitch, atan2(deck.x.y, deck.x.x))
				wrap = maxf(wrap, skeleton.get_bone_global_pose(marker).origin.z)
				continue
			# Remove the shove and nose pitch to measure rotation around the long axis.
			yaw += angle_difference(yaw, atan2(-deck.x.z, deck.x.x))
			var level := Basis(Vector3.UP, -yaw) * deck
			var normal := Quaternion(level.x.normalized(), Vector3.RIGHT) * level.y
			roll += angle_difference(roll, atan2(normal.z, normal.y))
		if kind == TrickRun.Kind.IMPOSSIBLE:
			ok = _check(absf(pitch - TAU) < 0.08 and wrap > 0.25 and deck.y.y > 0.99,
					"Impossible must wrap forward of the rear shin once and finish level") and ok
			continue
		if kind in [TrickRun.Kind.FS_SHOVE, TrickRun.Kind.BS_SHOVE, TrickRun.Kind.POP_SHUV]:
			var expected := PI if kind == TrickRun.Kind.FS_SHOVE else -PI
			controller.tick(DT, false, false, 0, false, false, 0)
			ok = _check(absf(yaw - expected) < 0.08 and absf(roll) < 0.08 and deck.y.y > 0.99
					and controller.board_rotation(Basis.IDENTITY).x.x < -0.99,
					"Shove-it must turn 180 degrees and keep the nose swapped after landing") and ok
			continue
		if kind in [TrickRun.Kind.INWARD_HEEL, TrickRun.Kind.HARDFLIP]:
			var direction := 1 if kind == TrickRun.Kind.HARDFLIP else -1
			ok = _check(absf(yaw - PI * direction) < 0.08 and absf(roll + TAU * direction) < 0.08
					and deck.y.y > 0.99, "Hardflip and inward heel require opposite half-turns and full rolls") and ok
			continue
		var turns: Vector2i = ROTATIONS[kind]
		ok = _check(absf(roll - TAU * turns.x) < 0.08 and absf(yaw - TAU * turns.y) < 0.08
				and deck.y.y > 0.99, "%s roll %.2f, yaw %.2f, must finish upright" % [
					TrickRun.NAMES[kind], roll, yaw]) and ok
	f.node.free()
	return ok


func kickflip_front_leg_tracks_nose() -> bool:
	var f := _fixture()
	var player: AnimationPlayer = f.player
	var skeleton: Skeleton3D = f.skeleton
	var clip := SkaterAnimationController.KICKFLIP
	player.play(clip, 0.0)
	var chambered := false
	var kicked := false
	var hips_open := true
	var lateral_drift := 0.0
	for tick in range(11, 31):
		player.seek(player.get_animation(clip).length * tick / 60.0, true)
		player.advance(0.0)
		var hip := skeleton.get_bone_global_pose(_bone(skeleton, "thigh.L")).origin
		var rear_hip := skeleton.get_bone_global_pose(_bone(skeleton, "thigh.R")).origin
		var knee := skeleton.get_bone_global_pose(_bone(skeleton, "shin.L")).origin
		var ankle := skeleton.get_bone_global_pose(_bone(skeleton, "foot.L")).origin
		var belt := hip - rear_hip
		hips_open = hips_open and atan2(-belt.z, belt.x) > deg_to_rad(20.0)
		var kick_line := Vector2(ankle.x - hip.x, ankle.z - hip.z).normalized()
		var knee_offset := Vector2(knee.x - hip.x, knee.z - hip.z)
		lateral_drift = maxf(lateral_drift, absf(kick_line.cross(knee_offset)))
		chambered = chambered or knee.x > ankle.x + 0.035
		var knee_angle := (hip - knee).angle_to(ankle - knee)
		kicked = kicked or (chambered and ankle.x > knee.x + 0.15 and knee_angle > deg_to_rad(105.0))
	var ok := _check(hips_open, "The hips must face partway toward the nose during the kick")
	ok = _check(lateral_drift < 0.06, "The front knee must stay in line with the hip and shoe") and ok
	ok = _check(kicked, "The knee must lead before the lower leg extends toward the nose") and ok
	f.node.free()
	return ok


func short_ollies_clear_the_floor() -> bool:
	var presenter := LogicalPosePresenter3D.new()
	presenter.skater_mesh = MODEL
	presenter.skater_yaw_offset = PI
	(Engine.get_main_loop() as SceneTree).root.add_child(presenter)
	var ok := true
	for charge_ticks in [1, 2, 3]:
		var sim := PlayerSim.new()
		if not sim.setup_from_path("res://tests/levels/runtime/flat.ssk"):
			ok = false
			break
		presenter._skater_animator.reset()
		var pose := LogicalPose.new()
		var rose := false
		var lowest := INF
		var pitch := 0.0
		for tick in range(charge_ticks + 60):
			var previous_height := sim.state.position.z
			sim.set_input(Vector2.ZERO, false, false, tick < charge_ticks, tick == charge_ticks)
			sim.tick()
			var air := sim.state.is_airborne()
			presenter._skater_animator.tick(DT, air, false, sim.ollie_charge, sim.ollie_just_popped, false, sim.state.velocity.z)
			sim.ollie_just_popped = false
			# The follow view interpolates between these two measured heights.
			# Its lower endpoint is the worst-case clearance on a level floor.
			pose.feet_height = minf(previous_height, sim.state.position.z)
			pose.airborne = air
			presenter.apply_pose(pose)
			var half := presenter.board_size * 0.5
			for x in [-half.x, half.x]:
				for z in [-half.z, half.z]:
					lowest = minf(lowest, presenter._board.to_global(Vector3(x, -half.y, z)).y)
			pitch = maxf(pitch, absf(presenter._board.global_basis.x.normalized().y))
			if rose and not air:
				break
			rose = rose or air
		ok = _check(rose and lowest >= -0.001,
				"A %d-tick charge must jump with its deck above the floor (lowest corner %.3f m)" % [charge_ticks, lowest]) and ok
		if charge_ticks == 3:
			ok = _check(pitch > sin(deg_to_rad(30.0)), "A three-tick charge already has clearance for the full snap") and ok
	presenter.free()
	return ok


func ride_off_and_fall_recovery() -> bool:
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	c.tick(DT, true, false, 0, false, false, 300)
	var ok := _check(c.pose_name == c.AIR, "Ride-off without a successful pop must use free-air pose")
	c.tick(DT, true, true, 0, false, false, -100)
	ok = _check(c.pose_name == c.FALL, "Wipeout must interrupt airborne animation") and ok
	c.reset()
	c.tick(DT, false, false, 0, false, false, 0)
	ok = _check(c.pose_name == c.RIDE, "Recovery must clear the old airborne bout") and ok
	c.tick(DT, true, false, 0, false, false, -300)
	c.tick(DT, false, false, 0.05, false, true, 0)
	ok = _check(c.pose_name == c.GRIND, "Rail contact must use the balance pose") and ok
	c.tick(DT, false, false, 1.0, false, true, 0)
	ok = _check(c.pose_name == c.GRIND, "A full rail charge must keep the balance pose") and ok
	c.tick(DT, true, false, 0, true, false, 350)
	ok = _check(c.pose_name == c.OLLIE, "A charged rail ollie starts with a plain pop") and ok
	f.node.free()
	return ok


func two_wheel_balance() -> bool:
	var f := _fixture()
	var controller: SkaterAnimationController = f.controller
	var skeleton: Skeleton3D = f.skeleton
	var hips := _bone(skeleton, "pelvis")
	var front := _bone(skeleton, "hand.L")
	var back := _bone(skeleton, "hand.R")
	var run := TrickRun.new()
	run.stance = TrickRun.Stance.MANUAL
	var ok := true
	for nose in [false, true]:
		for switched in [false, true]:
			run.nose_manual = nose
			var load_front: bool = nose != switched
			controller.reset()
			var balanced := true
			for t in 110:
				controller.tick(DT, false, false, 1.0, false, false, 0.0, run, false, true, switched)
				if t < 12:
					continue
				var spread := skeleton.get_bone_global_pose(front).origin - skeleton.get_bone_global_pose(back).origin
				var offset := skeleton.get_bone_global_pose(hips).origin.x
				balanced = balanced and absf(spread.z) > 0.64 and offset * (1.0 if load_front else -1.0) > 0.06
			var expected := controller.NOSE_MANUAL if load_front else controller.MANUAL
			ok = _check(balanced and controller.pose_name == expected,
				"Balance over the loaded truck with both hands visible from behind") and ok
	f.node.free()
	return ok


func planted_feet_and_board() -> bool:
	var f := _fixture()
	var player: AnimationPlayer = f.player
	var skeleton: Skeleton3D = f.skeleton
	var ok := true
	var marker := skeleton.find_bone("board_pose")
	if not _check(marker >= 0, "Export must retain the authored board pose"):
		f.node.free()
		return false
	for clip in SkaterAnimationController.REQUIRED:
		if clip == SkaterAnimationController.OLLIE:
			continue
		player.play(clip, 0.0)
		var duration := player.get_animation(clip).length
		var seated := true
		var level_charge := true
		for tick in range(ceili(duration / DT) + 1):
			player.seek(minf(tick * DT, duration), true)
			player.advance(0.0)
			# Flick and scoop clips must reseat both soles after the front catch.
			if clip in SkaterAnimationController.FLIPS and tick > 0 and tick < 50:
				continue
			var board := _board_pose(skeleton, marker)
			if clip in [SkaterAnimationController.CHARGE, SkaterAnimationController.CHARGE_HOLD]:
				level_charge = level_charge and board.basis.y.angle_to(Vector3.UP) < deg_to_rad(1.0)
			for side in ["L", "R"]:
				var index := _bone(skeleton, "foot." + side)
				var foot := board.affine_inverse() * skeleton.get_bone_global_pose(index).origin
				var bolt := Vector3(0.32 if side == "L" else -0.32, 0.13, 0.0)
				var free: bool = (clip == &"one_foot_tail" and side == "L") or (clip == &"benihana" and side == "R")
				var drift := foot.distance_to(bolt)
				seated = seated and (drift > 0.25 if free else drift < 0.012)
		ok = _check(seated, "%s: only the intended shoe may leave its bolts" % clip) and ok
		ok = _check(level_charge, "%s: charging must keep the board flat on the rail" % clip) and ok
	f.node.free()
	var presenter := LogicalPosePresenter3D.new()
	presenter._build_meshes()
	var pose := LogicalPose.new()
	pose.airborne = true
	pose.feet_height = 250
	presenter.apply_pose(pose)
	var board := presenter.get_node("Board") as Node3D
	ok = _check(is_equal_approx(board.position.y, presenter.board_clearance + presenter.board_size.y * 0.5),
		"Bone animation must never add a second jump offset to the board") and ok
	presenter.free()
	return ok


func benihana_kick() -> bool:
	var f := _fixture()
	var player: AnimationPlayer = f.player
	var skeleton: Skeleton3D = f.skeleton
	var marker := skeleton.find_bone("board_pose")
	player.play(&"benihana", 0.0)
	var duration := player.get_animation(&"benihana").length
	var kick := true
	var spread := true
	var start_height := 0.0
	var grip := true
	for tick in range(ceili(duration / DT) + 1):
		player.seek(minf(tick * DT, duration), true)
		player.advance(0.0)
		var front := skeleton.get_bone_global_pose(_bone(skeleton, "foot.L")).origin
		var rear := skeleton.get_bone_global_pose(_bone(skeleton, "foot.R")).origin
		var hip := skeleton.get_bone_global_pose(_bone(skeleton, "thigh.R")).origin
		var wrist := skeleton.get_bone_global_pose(_bone(skeleton, "hand.R")).origin
		var tail := _board_pose(skeleton, marker) * Vector3(-0.57, 0.035, 0.015)
		if tick == 0:
			start_height = front.y
		if tick >= 12:
			kick = kick and front.x - hip.x > 0.68 and start_height - front.y > 0.16
		spread = spread and hip.y - rear.y > 0.26 and rear.z - hip.z > 0.28 and front.x - rear.x > 1.10
		grip = grip and wrist.distance_to(tail) < 0.11
	f.node.free()
	var ok := _check(kick, "Benihana must drive the nose down during extension")
	ok = _check(spread, "Benihana must spread the legs and extend the back foot down and toward the toes") and ok
	return _check(grip, "Benihana must keep the back hand on the raised tail") and ok


func _board_pose(skeleton: Skeleton3D, marker: int) -> Transform3D:
	return skeleton.get_bone_global_pose(marker) * skeleton.get_bone_global_rest(marker).affine_inverse()


func _sole_contacts(model: Node, skeleton: Skeleton3D, foot: int) -> PackedVector3Array:
	# Only the shoe soles touch the floor in the exported rest mesh. Keep their
	# real contact vertices in foot-bone space so a twisting shoe cannot pass
	# merely because its ankle stayed at the correct height.
	var contacts := PackedVector3Array()
	var rest := skeleton.get_bone_global_rest(foot)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var to_skeleton := skeleton.global_transform.affine_inverse() * mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				var point := to_skeleton * vertex
				if absf(point.y) < 0.001 and signf(point.x) == signf(rest.origin.x):
					contacts.append(rest.affine_inverse() * point)
	return contacts


func _touches_deck(contacts: PackedVector3Array, foot_on_board: Transform3D, tolerance: float) -> bool:
	if contacts.is_empty():
		return false
	for point in contacts:
		if absf((foot_on_board * point).y) > tolerance:
			return false
	return true


func pop_slides_with_rear_foot_planted() -> bool:
	var f := _fixture()
	var player: AnimationPlayer = f.player
	var skeleton: Skeleton3D = f.skeleton
	var marker := _bone(skeleton, "board_pose")
	var front := _bone(skeleton, "foot.L")
	var rear := _bone(skeleton, "foot.R")
	var lead_sole := _sole_contacts(f.node, skeleton, front)
	var rear_sole := _sole_contacts(f.node, skeleton, rear)
	var clip := SkaterAnimationController.OLLIE
	var duration := player.get_animation(clip).length
	var last := ceili(duration / DT)
	var slide_tick := -1
	var return_tick := -1
	var feet_on_deck := true
	var seated_at_ends := true
	var peak_pitch := 0.0
	var pitch_after_midpoint := 0.0
	var last_pitch := 0.0
	player.play(clip, 0.0)
	for tick in range(last + 1):
		player.seek(minf(tick * DT, duration), true)
		player.advance(0.0)
		var board := _board_pose(skeleton, marker)
		var inverse := board.affine_inverse()
		var front_pose := inverse * skeleton.get_bone_global_pose(front)
		var rear_pose := inverse * skeleton.get_bone_global_pose(rear)
		var lead := front_pose.origin
		var trail := rear_pose.origin
		var lead_seated := lead.distance_to(Vector3(0.32, 0.13, 0.0)) < 0.012
		var rear_rotation := rear_pose.basis * skeleton.get_bone_global_rest(rear).basis.inverse()
		feet_on_deck = (feet_on_deck and _touches_deck(lead_sole, front_pose, 0.004) and _touches_deck(rear_sole, rear_pose, 0.003)
				and rear_rotation.get_rotation_quaternion().get_angle() < deg_to_rad(1.0)
				and trail.distance_to(Vector3(-0.32, 0.13, 0.0)) < 0.004
				and absf(lead.y - 0.13) < 0.01 and absf(lead.z) < 0.012 and 0.30 < lead.x and lead.x < 0.47)
		if slide_tick < 0 and lead.x >= 0.39:
			slide_tick = tick
		if slide_tick >= 0 and return_tick < 0 and lead_seated:
			return_tick = tick
		last_pitch = asin(clampf(board.basis.x.normalized().y, -1.0, 1.0))
		peak_pitch = maxf(peak_pitch, last_pitch)
		if tick == ceili(last * 0.6):
			pitch_after_midpoint = last_pitch
		if tick == 0 or tick == last:
			seated_at_ends = seated_at_ends and lead_seated
	var ok := _check(feet_on_deck, "Ollie soles must stay on the deck and the rear foot must stay over its bolts")
	ok = _check(slide_tick > 0 and return_tick > slide_tick,
			"The front foot must slide noseward and return to its bolts (slide %d, return %d)" %
			[slide_tick, return_tick]) and ok
	ok = _check(seated_at_ends, "Both feet must be seated at load and again before the descent") and ok
	ok = _check(peak_pitch > deg_to_rad(30.0) and pitch_after_midpoint > deg_to_rad(5.0)
			and absf(last_pitch) < deg_to_rad(2.0), "The nose must rise, then level late for the apex") and ok
	f.node.free()
	return ok


func _bone(skeleton: Skeleton3D, name: String) -> int:
	var index := skeleton.find_bone(name)
	return index if index >= 0 else skeleton.find_bone(name.replace(".", "_"))


func ollie_upper_body_balance() -> bool:
	var f := _fixture()
	var skeleton: Skeleton3D = f.skeleton
	var player: AnimationPlayer = f.player
	var ok := true
	for clip in [SkaterAnimationController.CHARGE, SkaterAnimationController.AIR]:
		player.play(clip, 0.0)
		# The loaded pose ends the charge clip. The tucked apex starts the air clip.
		player.seek(player.get_animation(clip).length if clip == SkaterAnimationController.CHARGE else 0.0, true)
		player.advance(0.0)
		var lead := skeleton.get_bone_global_pose(_bone(skeleton, "upper_arm.L")).origin
		var rear := skeleton.get_bone_global_pose(_bone(skeleton, "upper_arm.R")).origin
		var hips := skeleton.get_bone_global_pose(_bone(skeleton, "pelvis")).origin
		var toe_side := (lead.z + rear.z) * 0.5 - hips.z
		ok = _check(toe_side < 0.11, "%s: shoulders pitched too far over the toes (%s m)" % [clip, toe_side]) and ok
		if clip == SkaterAnimationController.AIR:
			var front_hand := skeleton.get_bone_global_pose(_bone(skeleton, "hand.L")).origin
			var trailing_hand := skeleton.get_bone_global_pose(_bone(skeleton, "hand.R")).origin
			ok = _check(front_hand.y - trailing_hand.y > 0.08, "The trailing wrist should sit below the lead wrist at the apex") and ok
	f.node.free()
	return ok


func elbows_flex_forward() -> bool:
	var f := _fixture()
	var skeleton: Skeleton3D = f.skeleton
	var player: AnimationPlayer = f.player
	var ok := true
	for side in ["L", "R"]:
		var shoulder := _bone(skeleton, "upper_arm." + side)
		var elbow := _bone(skeleton, "forearm." + side)
		var wrist := _bone(skeleton, "hand." + side)
		var rest := skeleton.get_bone_global_rest(shoulder)
		var rest_arm := rest.origin.direction_to(skeleton.get_bone_global_rest(elbow).origin)
		# The rider faces +Z in the exported rest pose. Carry that bend direction
		# with the upper arm so turning the shoulders cannot reverse the test.
		var forward := rest.basis.inverse() * Vector3.BACK.slide(rest_arm).normalized()
		for clip in SkaterAnimationController.REQUIRED:
			player.play(clip, 0.0)
			var duration := player.get_animation(clip).length
			var min_flex := PI
			for tick in range(roundi(duration / DT) + 1):
				player.seek(minf(tick * DT, duration), true)
				player.advance(0.0)
				var upper := skeleton.get_bone_global_pose(shoulder)
				var joint := skeleton.get_bone_global_pose(elbow).origin
				var forearm := joint.direction_to(skeleton.get_bone_global_pose(wrist).origin)
				var flex := atan2(forearm.dot(upper.basis * forward), forearm.dot(upper.origin.direction_to(joint)))
				min_flex = minf(min_flex, flex)
			var minimum_degrees := 15.0 if clip == SkaterAnimationController.CHARGE_HOLD else -5.0
			ok = _check(rad_to_deg(min_flex) >= minimum_degrees,
				"%s elbow %s reached %.1f° of flexion (minimum %.1f°)" % [clip, side, rad_to_deg(min_flex), minimum_degrees]) and ok
	f.node.free()
	return ok


func knees_and_pop_sequence() -> bool:
	var f := _fixture()
	var skeleton: Skeleton3D = f.skeleton
	var player: AnimationPlayer = f.player
	var ok := true
	# Inspect the exported knees, not just the authoring control locations.
	for clip in ["ollie_charge", "ollie_charge_hold", "airborne", "landing"]:
		player.play(clip, 0.0)
		for sample in 11:
			player.seek(player.get_animation(clip).length * sample / 10.0, true)
			player.advance(0.0)
			var pelvis := skeleton.get_bone_global_pose(_bone(skeleton, "pelvis")).origin
			if pelvis.y > 0.7:
				continue
			for side in ["L", "R"]:
				var sign_x := 1.0 if side == "L" else -1.0
				var knee := skeleton.get_bone_global_pose(_bone(skeleton, "shin." + side)).origin
				var foot := skeleton.get_bone_global_pose(_bone(skeleton, "foot." + side)).origin
				var lateral_offset := sign_x * (knee.x - foot.x)
				ok = _check(lateral_offset > -0.09 and lateral_offset < 0.025,
					"Deep crouch knees must track inside the stance without splaying outward: %s %s %s" % [clip, side, knee]) and ok
	player.play("ollie_pop", 0.0)
	player.seek(2.0 / 30.0, true)
	player.advance(0.0)
	var front := skeleton.get_bone_global_pose(_bone(skeleton, "shin.L")).origin
	var rear := skeleton.get_bone_global_pose(_bone(skeleton, "shin.R")).origin
	ok = _check(front.y > rear.y + 0.07, "The front knee must lead the ollie pop") and ok
	f.node.free()
	return ok


func board_follows_baked_pose() -> bool:
	var presenter := LogicalPosePresenter3D.new()
	presenter.skater_mesh = MODEL
	presenter.skater_yaw_offset = PI
	(Engine.get_main_loop() as SceneTree).root.add_child(presenter)
	var player := presenter._skater_anim
	player.play("ollie_pop", 0.0)
	player.seek(2.0 / 30.0, true)
	player.advance(0.0)
	var ok := true
	for facing in [-1.0, 1.0]:
		for yaw in [0.0, 0.7]:
			var pose := LogicalPose.new()
			pose.airborne = true
			pose.feet_height = 250
			pose.facing_h = facing
			pose.facing_yaw = yaw
			pose.board_yaw = yaw
			presenter.apply_pose(pose)
			var board := presenter._board
			var top := board.position + board.basis.y * presenter.board_size.y * 0.5
			ok = _check(top.distance_to(presenter._skater.position) < 0.001,
				"Ollie board must pivot beneath the soles without an extra jump offset") and ok
			ok = _check(board.basis.y.dot(Vector3.UP) < 0.99,
				"Board must display the authored pop tilt in either facing: bone=%s basis=%s" % [presenter._board_pose_bone, board.basis]) and ok
	presenter.free()
	return ok


func descent_prepares_and_landing_compresses() -> bool:
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	var skeleton: Skeleton3D = f.skeleton
	var pelvis := _bone(skeleton, "pelvis")
	for tick in 12:
		c.tick(DT, true, false, 0, false, false, 0)
	var tucked := skeleton.get_bone_global_pose(pelvis).origin.y
	for tick in 20:
		c.tick(DT, true, false, 0, false, false, -float(tick + 1) * 32.5)
	var prepared := skeleton.get_bone_global_pose(pelvis).origin.y
	var ok := _check(prepared - tucked > 0.12,
		"Descent must extend the tucked legs in preparation for contact")
	var previous := prepared
	var compressed := prepared
	var deepest_tick := 0
	var largest_drop := 0.0
	for tick in range(1, 15):
		c.tick(DT, false, false, 0, false, false, 0)
		var height := skeleton.get_bone_global_pose(pelvis).origin.y
		largest_drop = maxf(largest_drop, previous - height)
		if height < compressed:
			compressed = height
			deepest_tick = tick
		previous = height
	ok = _check(c.pose_name == c.LAND and prepared - compressed > 0.12
			and deepest_tick >= 8 and deepest_tick <= 12 and largest_drop < 0.038,
			"Landing must absorb impact progressively: deepest at tick %d, largest single drop %.3f m" %
			[deepest_tick, largest_drop]) and ok
	for tick in 24:
		c.tick(DT, false, false, 0, false, false, 0)
	ok = _check(c.pose_name == c.RIDE and skeleton.get_bone_global_pose(pelvis).origin.y - compressed > 0.2,
		"Impact compression must recover smoothly into riding") and ok
	f.node.free()
	return ok


func held_crouch_stays_alive_and_planted() -> bool:
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	var skeleton: Skeleton3D = f.skeleton
	var pelvis := _bone(skeleton, "pelvis")
	var left := _bone(skeleton, "upper_arm.L")
	var right := _bone(skeleton, "upper_arm.R")
	var low := INF
	var high := -INF
	var centered := true
	var ok := true
	for tick in 108:
		c.tick(DT, false, false, minf(float(tick + 1) / 15.0, 1.0), false, false, 0)
		var shoulders := skeleton.get_bone_global_pose(left).origin.lerp(skeleton.get_bone_global_pose(right).origin, 0.5)
		var hips := skeleton.get_bone_global_pose(pelvis).origin
		centered = centered and absf(shoulders.z) < 0.045 and shoulders.x > hips.x + 0.02
		if tick < 18:
			continue
		var height := hips.y
		low = minf(low, height)
		high = maxf(high, height)
		for side in ["L", "R"]:
			var foot := skeleton.get_bone_global_pose(_bone(skeleton, "foot." + side)).origin
			ok = _check(absf(foot.y - 0.13) < 0.01 and absf(absf(foot.x) - 0.32) < 0.01,
				"Held crouch balance must keep both soles planted") and ok
	ok = _check(centered, "Charging must keep the shoulders over the grip and ahead of the hips") and ok
	ok = _check(high - low > 0.008 and high - low < 0.04,
		"Full charge must retain gentle balance motion instead of freezing or replaying the crouch") and ok
	c.tick(DT, true, false, 0, true, false, 650)
	ok = _check(c.pose_name == c.OLLIE, "Release must pop directly from the held crouch") and ok
	f.node.free()
	return ok

func distinct_footwork() -> bool:
	var f := _fixture()
	var c: SkaterAnimationController = f.controller
	var skeleton: Skeleton3D = f.skeleton
	var front := _bone(skeleton, "foot.L")
	var rear := _bone(skeleton, "foot.R")
	var shoes := []
	for kind in [TrickRun.Kind.KICKFLIP, TrickRun.Kind.HEELFLIP, TrickRun.Kind.TRE_FLIP]:
		var run := TrickRun.new()
		run.active = kind
		run.progress = 0.42
		for tick in 6:
			c.tick(DT, true, false, 0, false, false, -100, run)
		shoes.append([skeleton.get_bone_global_pose(front).origin, skeleton.get_bone_global_pose(rear).origin])
	c.tick(DT, true, false, 0, false, false, -980)
	c.tick(DT, false, false, 0, false, false, 0)
	var ok := _check(shoes[0][0].distance_to(shoes[1][0]) > 0.12 and shoes[0][1].distance_to(shoes[2][1]) > 0.12
			and c.pose_name == c.HEAVY_LAND, "Heel flick, rear scoop and hard landing must use distinct footwork")
	f.node.free()
	return ok
