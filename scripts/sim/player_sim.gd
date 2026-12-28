class_name PlayerSim
extends RefCounted
## Analytical simulation orchestrator — sole gameplay authority.


var model: ParkModel
var query: SurfaceQuery
var ground: GroundSolver
var air: AirSolver
var grind: GrindSolver
var planner: ManeuverPlanner
var crash: CrashClassifier
var state: SimState
var accel: float = SimTolerances.DEFAULT_ACCEL
## Zero shares the flat acceleration. A slower push on flats can otherwise
## leave the rider unable to climb against projected gravity on transitions.
var slope_accel := 0.0
const DEFAULT_MIN_FLIP_CHARGE := 0.20
# A short rear-view flick needs enough airtime to clear the shoes and
# catch the board. A plain ollie still uses its exact held charge.
const REAR_MIN_FLIP_CHARGE := 0.64
const REAR_FLIP_DURATION := 0.78
var min_flip_charge := DEFAULT_MIN_FLIP_CHARGE
var flip_duration := TrickRun.SWIPE_DURATION
var max_speed: float = SimTolerances.DEFAULT_MAX_SPEED
var max_speed_z: float = SimTolerances.DEFAULT_MAX_SPEED_Z
var ollie_accel: float = SimTolerances.DEFAULT_OLLIE_ACCEL
## Full-charge hold time in milliseconds (0 = instantly full while held).
var ollie_charge_ms: float = 250.0
## Peak ollie height at 100% charge on floor/deck (level units).
var ollie_height_flat: float = 150.0
## Peak ollie height at 100% charge on pipe/ramp/wall (level units).
var ollie_height_pipe: float = 200.0
## Upper pipe/ramp band (fraction of u from the lip) where ollie enters X-locked hang air.
## Ramps ignore this — peak/ollie leave is always free air.
## 0.50 = top 50% of the transition (u ≥ 0.50).
var ollie_lip_frac: float = 0.50
var brake: float = 1250.0
var friction: float = 0.0
var ramp_friction: float = 0.0
var last_wish: Vector2 = Vector2.ZERO
var action_just: bool = false
## Transfer button held (spine / acid). Used for hold-to-auto-transfer.
var action_held: bool = false
## Seconds of continuous transfer eligibility before hold auto-fires.
var transfer_hold_delay: float = 0.08
## Accumulated eligible time while held with a live transfer candidate.
var transfer_hold_eligible: float = 0.0
var ollie_pressed: bool = false
## A spent manual keeps the jump charge, but the same hold can't push off again.
var manual_stopped := false
const MANUAL_DRAG := 55.0
const REAR_MANUAL_DRAG := 8.0
var ollie_just_released: bool = false
## Air spin hold (Q/E). Ignored while falling; grounded no-ops in AirSolver.
var rotate_left: bool = false
var rotate_right: bool = false
## Retained for recordings made with the former separate grind input.
var grind_held: bool = false
## Briefly remember a tap in flight, then consume its release on the rail.
var rail_tap_ticks := 0
var tricks := TrickRun.new()
var goals: ParkGoals
var trick_match: TrickMatch
## -1 outside Daily Spot, 0 at rest, then one tick per step even during falls.
var daily_elapsed := -1
var flip_just := false
var flip_direction := 0.0
var swipe_kind := TrickRun.NONE
var grind_tweak := Vector2.ZERO
var manual_axis := 0.0
var stick_held := false
var carving := false
var grab_held := TrickRun.NONE
var turn_just := 0
var wrap_shift_x := 0.0 ## Presentation delta for this tick only.
var school: SchoolMissions
var rail_line: RailLine
## Presentation latch: set when an ollie impulse actually fires; consume via player.
var ollie_just_popped: bool = false
## Hold meter in [0, 1] while charging an available ollie.
var ollie_charge: float = 0.0
## Peak height snapshotted while grounded charging — kept through airborne release.
var ollie_charge_peak_height: float = 0.0
## Single jump charge — spent on release jump, restored on any grounded contact.
var ollie_available: bool = true
## Fall bout tunables (seconds). Synced from Player debug exports.
var fall_anim_duration: float = 0.15
var fall_stop_duration: float = 1.0
var fall_duration: float = 2.0
var debug: SimDebugSnapshot
var trace: SimTrace
## Safe floor/deck pose history for lava respawn. Oldest sample in the window
## (~CHECKPOINT_HISTORY_SEC of grounded floor/deck time) is the restore point.
var checkpoint_history: Array = []
## Convenience mirror of history[0] for tests / debug.
var checkpoint_surface_id: String = ""
var checkpoint_position: Vector3 = Vector3.ZERO
var checkpoint_facing: String = "r"
## Throttle solid-penetration push_error — spam on dense spine farms tanks FPS.
var _last_penetration_log_tick: int = -999999
const _PENETRATION_LOG_EVERY_TICKS := 60
var _inside_tick: bool = false


func setup_from_path(path: String) -> bool:
	model = IdlCompiler.compile_path(path)
	return _finish_setup()


func setup_from_text(text: String, name_hint: String = "") -> bool:
	model = IdlCompiler.compile_text(text, name_hint)
	return _finish_setup()


func setup_from_spec(spec: LevelSpec) -> bool:
	model = IdlCompiler.compile_spec(spec)
	return _finish_setup()


## Level bootstrap can share the same immutable model with mesh consumers.
func setup_from_model(compiled: ParkModel) -> bool:
	model = compiled
	return _finish_setup()


func _finish_setup() -> bool:
	if model == null or not model.is_valid():
		return false
	query = SurfaceQuery.new(model)
	crash = CrashClassifier.new(model, ollie_lip_frac)
	ground = GroundSolver.new(model, query)
	ground.crash = crash
	planner = ManeuverPlanner.new(model, query)
	air = AirSolver.new(model, query, planner, ground)
	air.crash = crash
	grind = GrindSolver.new(model, query)
	rail_tap_ticks = 0
	wrap_shift_x = 0.0
	school = SchoolMissions.new() if model.name == SchoolMissions.PARK else null
	if school != null and model.wrap_x > 0:
		if not model.pipes.is_empty():
			school.lesson = SchoolMissions.AIR
		elif not model.rails.is_empty() and not model.rails.values()[0].curb:
			school.lesson = SchoolMissions.RAILS
	rail_line = RailLine.new(model.rails[model.practice_rail_id], model.rails) if not model.practice_rail_id.is_empty() else null
	if rail_line != null:
		air.rail_crashed.connect(rail_line.note_rail_crash)
	tricks = TrickRun.new()
	manual_stopped = false
	trick_match = null
	daily_elapsed = -1
	goals = ParkGoals.new(model) if model.name in ParkGoals.TASKS else null
	flip_just = false
	flip_direction = 0.0
	swipe_kind = TrickRun.NONE
	grind_tweak = Vector2.ZERO
	manual_axis = 0.0
	stick_held = false
	carving = false
	grab_held = TrickRun.NONE
	turn_just = 0
	state = ground.spawn_state()
	_seed_checkpoint_from_state()
	ollie_available = state != null and state.is_grounded()
	ollie_charge = 0.0
	ollie_charge_peak_height = 0.0
	ollie_just_popped = false
	debug = SimDebugSnapshot.new()
	trace = SimTrace.new(model.model_hash, self)
	trace.record(self, {"kind": "initial"})
	return true


func set_input(
	wish: Vector2,
	action_down: bool,
	action_edge: bool,
	ollie_down: bool = false,
	ollie_released: bool = false,
	rotate_left_down: bool = false,
	rotate_right_down: bool = false,
	grind_down: bool = false,
	flip_edge: bool = false,
	flip_axis: float = NAN,
	swipe: int = TrickRun.NONE,
	tweak := Vector2.ZERO,
	grab: int = TrickRun.NONE,
	turn_direction := 0,
	manual_x := NAN,
	air_stick_held := false,
	carve := false,
) -> void:
	carving = carve
	last_wish = wish
	stick_held = air_stick_held
	action_held = action_down
	action_just = action_edge
	ollie_pressed = ollie_down
	ollie_just_released = ollie_released
	rotate_left = rotate_left_down
	rotate_right = rotate_right_down
	grind_held = grind_down
	swipe_kind = swipe
	grind_tweak = tweak
	manual_axis = tweak.x if is_nan(manual_x) else manual_x
	grab_held = grab
	turn_just = signi(turn_direction)
	flip_just = flip_edge
	flip_direction = (wish.y if is_nan(flip_axis) else flip_axis) if flip_edge else 0.0
	if not action_held:
		transfer_hold_eligible = 0.0


## Start a fall bout (Y key / business logic). No-op if already falling or dead.
func begin_fall() -> void:
	var event := trace.capture_event(self, "fall") if trace != null and not _inside_tick else {}
	_begin_fall()
	if not event.is_empty():
		trace.record(self, event)


func _begin_fall() -> void:
	if state == null or not state.alive or state.falling:
		return
	tricks.cancel()
	state.quarter_speed = 0.0
	if trick_match != null:
		trick_match.cancel_line()
	state.clear_hang()
	if state.is_wallriding():
		WallrideSolver.leave(model, state)
	if state.is_grinding():
		# Start a forced fall clear of the rail top, with the signed roll speed.
		state.position.z += 1.0
		var roll := grind.momentum(state)
		state.velocity = Vector3(roll.x, roll.y, 0.0)
		state.mode = SimState.Mode.AIRBORNE
		state.surface_id = ""
	state.clear_grind()
	state.maneuver = null
	ollie_charge = 0.0
	ollie_charge_peak_height = 0.0
	ollie_pressed = false
	ollie_just_released = false
	ollie_just_popped = false
	action_just = false
	action_held = false
	rotate_left = false
	rotate_right = false
	grind_held = false
	grind_tweak = Vector2.ZERO
	manual_axis = 0.0
	grab_held = TrickRun.NONE
	turn_just = 0
	transfer_hold_eligible = 0.0
	last_wish = Vector2.ZERO
	state.falling = true
	state.fall_elapsed = 0.0
	# Freeze mid-spin for fall presentation — do not continue land settle.
	state.cancel_spin_land_settle()
	# Support plane is the surface under the feet — never mid-air feet height
	# (that pinned the presentation FallBox and cancelled gravity).
	refresh_fall_support_plane()
	# Wall/feature crashes stamp approach-side lean so the fall box flops away
	# from the impact face (facing-into-wall used to tip the RigidBody into mesh).
	if not state.fall_lean_locked:
		state.fall_lean_sign = 1.0 if state.facing == "r" else -1.0
	state.fall_lean_locked = false
	if state.is_airborne():
		state.fall_start_vx = state.velocity.x
		state.fall_start_vy = state.velocity.y
	else:
		state.fall_start_vx = state.tangent_velocity.x
		state.fall_start_vy = state.tangent_velocity.y


## Keep FallBox support on the analytical surface under the sim feet.
## Preserves any stamped impact (wall approach) half-space.
func refresh_fall_support_plane() -> void:
	if state == null or query == null:
		return
	var impact_pt := (
		state.fall_impact_point if state.fall_has_impact_plane else Vector3.ZERO
	)
	var impact_n := (
		state.fall_impact_normal if state.fall_has_impact_plane else Vector3.ZERO
	)
	AirSolver.stamp_fall_planes_underfoot(state, query, impact_pt, impact_n)


## Remaining lockout fraction 1→0 over fall_duration.
func fall_cooldown_frac() -> float:
	if state == null or not state.falling:
		return 0.0
	if fall_duration <= 0.0:
		return 0.0
	return clampf(1.0 - state.fall_elapsed / fall_duration, 0.0, 1.0)


## Side-lean progress 0→1 over fall_anim_duration.
func fall_anim_frac() -> float:
	if state == null or not state.falling:
		return 0.0
	if fall_anim_duration <= 0.0:
		return 1.0
	return clampf(state.fall_elapsed / fall_anim_duration, 0.0, 1.0)


func tick(delta: float = SimTolerances.FIXED_DT) -> void:
	wrap_shift_x = 0.0
	if state == null or daily_elapsed == DailyRun.DURATION or (trick_match != null and trick_match.ticks_left == 0):
		return
	if daily_elapsed == 0 and last_wish == Vector2.ZERO and not ollie_pressed and swipe_kind == TrickRun.NONE:
		return
	var event := trace.capture_event(self, "tick", delta) if trace != null else {}
	if daily_elapsed >= 0:
		daily_elapsed += 1
	if not state.alive:
		if trick_match != null:
			trick_match.observe(model, state, tricks, -1)
		if trace != null:
			trace.record(self, event)
		return
	_inside_tick = true
	var previous_grind := state.grind_kind if state.is_grinding() else -1
	var quarter_air := state.quarter_speed > 0.0
	var previous_surface_id := state.surface_id
	var previous_position := state.position
	var previous_x := state.position.x
	var previous_yaw := state.spin_yaw
	var pivot_started := state.spin_settling or state.spin_pending_rebase
	var rail_distance := 0.0
	var started_supported := state.has_support()
	var air_tap := state.is_airborne() and ollie_just_released and ollie_charge == 0.0
	var pop_from_support := false
	state.tick += 1
	ground.carving = carving
	var falling := state.falling
	var keep_manual := ollie_pressed or grab_held != TrickRun.NONE
	if not keep_manual or falling or not state.is_grounded():
		manual_stopped = false
	var coasting := state.is_grounded() and not falling and keep_manual and not ollie_just_released \
			and (tricks.stance != TrickRun.Stance.RIDE or manual_stopped)
	var previous_roll := ground.roll_momentum(state) if coasting else Vector2.ZERO
	var wish := Vector2.ZERO if falling else WallrideSolver.exit_steer(model, state, last_wish, delta, stick_held)
	if coasting:
		if not carving:
			wish.x = 0.0
		if manual_stopped:
			wish = Vector2.ZERO
	if falling:
		ollie_just_released = false
		action_just = false
		action_held = false
		rotate_left = false
		rotate_right = false
		transfer_hold_eligible = 0.0
		ollie_pressed = false
		# Planar schedule before solvers so Reject/depenetrate can cut into-wall
		# speed. _tick_fall must not reinject fall_start afterward (that tunneled
		# through L0/L1 union walls after a crash).
		_apply_fall_planar()
	else:
		_update_ollie_charge(delta)
		_try_ollie_jump()
		pop_from_support = started_supported and state.is_airborne()
		if pop_from_support:
			state.ollie_in_flight = true
			# On a rail the skater can choose a side to jump to at release.
			# A wallride already supplies its own outward push.
			if previous_grind >= 0:
				var rail: RailSurface = model.rails.get(previous_surface_id)
				if rail != null:
					var across := Vector2(-rail.axis.y, rail.axis.x)
					var steer := wish.dot(across)
					if absf(steer) >= 0.15:
						var roll := Vector2(state.velocity.x, state.velocity.y)
						var aimed := roll + across * (steer * max_speed_z)
						if carving:
							aimed = aimed.normalized() * roll.length()
						state.velocity.x = aimed.x
						state.velocity.y = aimed.y
		if coasting:
			transfer_hold_eligible = 0.0
		else:
			_update_transfer_hold(delta)
			_try_actions()
	# Fly-out is consumed by the air solver in the same tick.
	var plan: ManeuverPlan = state.maneuver
	if crash != null:
		crash.set_ollie_lip_frac(ollie_lip_frac)
	if state.is_wallriding():
		WallrideSolver.step(model, state, delta)
		if not state.is_wallriding():
			ollie_charge = 0.0
			ollie_charge_peak_height = 0.0
	elif state.is_grinding():
		if grind != null:
			grind.step(state, delta, grind_tweak, ollie_accel if carving and ollie_pressed else 0.0, max_speed)
			# Riding off the end spends the rail charge. Lifting just after the
			# end should not launch another jump from empty air.
			if not state.is_grinding():
				ollie_charge = 0.0
				ollie_charge_peak_height = 0.0
			var rail: RailSurface = model.rails.get(previous_surface_id)
			if rail != null:
				# Exclude the exit nudge and any travel after popping off.
				rail_distance = previous_position.distance_to(rail.closest(state.position))
	elif state.is_grounded():
		ground.ollie_lip_frac = ollie_lip_frac
		var push := slope_accel if slope_accel > 0.0 and not model.patches.has(state.surface_id) else accel
		var drag := (REAR_MANUAL_DRAG if carving else MANUAL_DRAG) if coasting else 0.0
		ground.step(
			state,
			wish,
			delta,
			0.0 if carving and coasting else push,
			max_speed,
			max_speed_z,
			brake,
			friction + drag,
			ramp_friction + drag,
			ollie_pressed and not falling and (not coasting or (carving and not manual_stopped)),
			ollie_accel,
		)
		if state.is_grounded() and not pivot_started and _is_checkpoint_surface(state.surface_id):
			grind.try_slappy(state, previous_position, grind_tweak, carving, ollie_pressed)
	else:
		air.grind_tweak = grind_tweak
		air.rotate_left = rotate_left
		air.rotate_right = rotate_right
		air.transfer_pending = transfer_hold_eligible > 0.0
		state.tick_grind_remount_cooldown(delta)
		if not falling and grind != null:
			# A touch can start and end between physics ticks. Launch releases never count.
			if air_tap:
				rail_tap_ticks = SimTolerances.RAIL_TAP_TICKS
			var held := grind_held or (ollie_pressed and not ollie_just_released)
			if held or (rail_tap_ticks > 0 and state.velocity.z <= 0):
				if not grind.try_mount(state, true, grind_tweak, carving):
					grind.pull_down(state)
			elif rail_line != null and rail_line.phase == RailLine.Phase.POPPED and state.velocity.x > 0.0:
				rail_line.note_unheld_mount(grind.mount_candidate(state))
		if state.is_airborne():
			if state.wall_push > 0.0 and model.plaza == null:
				wish.y = -state.wall_side * 0.60
			elif not carving and state.ollie_in_flight and not falling and not stick_held and last_wish.length_squared() < 0.15 * 0.15:
				# Centering brakes depth once. A later spin cannot recreate it.
				state.velocity.y = 0.0
			air.step(state, wish, delta, max_speed, max_speed_z)
	if state.is_grinding() and not started_supported and ollie_pressed and not ollie_just_released:
		rail_tap_ticks = SimTolerances.RAIL_TAP_TICKS
	elif state.falling or (state.has_support() and not (state.is_grinding() and ollie_pressed)):
		rail_tap_ticks = 0
	else:
		rail_tap_ticks = maxi(0, rail_tap_ticks - 1)
	var contact_yaw := previous_yaw if state.is_grinding() or state.is_wallriding() else state.spin_yaw
	# Show the true contact angle for one tick before advancing the pivot.
	if pivot_started and not falling and not state.falling:
		state.step_spin_land_settle(delta)
	if state.request_fall:
		state.request_fall = false
		begin_fall()
		falling = state.falling
		_apply_fall_planar()
	if falling or state.falling:
		_tick_fall(delta)
	if state.alive and state.has_support():
		ollie_available = true
		# Count contact once, even if the hold began before touchdown.
		if not started_supported and not falling and ollie_pressed:
			_update_ollie_charge(delta)
	# Refresh charge peak after surface changes this tick (floor→pipe mount).
	_refresh_ollie_charge_peak()
	_apply_lava_kill()
	var held_landing := not started_supported and not falling and state.is_grounded() \
			and state.alive and not state.falling and not ollie_just_released \
			and (ollie_pressed or (tricks.grab != TrickRun.NONE and grab_held != TrickRun.NONE))
	var landing_stance := TrickRun.Stance.RIDE
	if held_landing:
		var id := state.surface_id
		if quarter_air or model.pipes.has(id) or model.ramps.has(id) or model.walls.has(id):
			state.begin_revert((int(rotate_left) - int(rotate_right)) * SimTolerances.SPIN_RATE)
			landing_stance = TrickRun.Stance.REVERT
		elif _is_checkpoint_surface(id):
			landing_stance = TrickRun.Stance.MANUAL
	elif coasting and state.is_grounded() and not state.falling:
		landing_stance = tricks.stance
		# Drop the wheels and bank before an uphill manual rolls backwards.
		var roll := ground.roll_momentum(state)
		var stopped := previous_roll.dot(roll) <= 0.0 if carving else previous_roll.x * roll.x <= 0.0
		if landing_stance == TrickRun.Stance.MANUAL and stopped:
			manual_stopped = true
			landing_stance = TrickRun.Stance.RIDE
	var start_turn := TrickRun.Turn.NONE
	if turn_just != 0 and started_supported and state.is_grounded() and state.alive \
			and not state.falling and not pivot_started and not ollie_just_released \
			and _is_checkpoint_surface(previous_surface_id) and _is_checkpoint_surface(state.surface_id) \
			and _rolling_speed() > SimTolerances.FACING_SPEED_EPS:
		if landing_stance == TrickRun.Stance.MANUAL:
			start_turn = TrickRun.Turn.PIVOT
		elif tricks.stance == TrickRun.Stance.RIDE:
			start_turn = TrickRun.Turn.FLAT_REVERT
		if start_turn != TrickRun.Turn.NONE:
			state.begin_revert(turn_just * SimTolerances.SPIN_RATE)
	tricks.observe(state, pop_from_support, contact_yaw, flip_just, flip_direction, plan, swipe_kind, query,
			previous_surface_id, rail_distance, landing_stance, nose_manual_input(), start_turn,
			maxf(flip_duration, REAR_FLIP_DURATION) if carving else flip_duration)
	if state.is_airborne() and not state.falling and state.alive:
		tricks.hold_grab(grab_held)
	if school != null:
		# A tweak on approach selects the initial grind. Only a change on the rail counts.
		var switched := previous_grind >= 0 and state.is_grinding() and previous_grind != state.grind_kind \
				and state.grind_kind != SimState.Grind.FIFTY_FIFTY
		school.observe(model, state, tricks, previous_position, wish,
				pop_from_support and model.patches.has(previous_surface_id),
				not started_supported and state.is_grounded(), switched)
	if trick_match != null:
		trick_match.observe(model, state, tricks, previous_grind)
	if goals != null:
		goals.observe(model, state, tricks, previous_x, started_supported and state.is_airborne(), held_landing)
	turn_just = 0
	flip_just = false
	flip_direction = 0.0
	swipe_kind = TrickRun.NONE
	if rail_line != null:
		rail_line.observe(state, _is_checkpoint_surface(state.surface_id))
	# Observe real travel first. Every point one period away has the same owner.
	if model.wrap_x > 0.0 and state.alive and not state.falling:
		var offset := state.position.x - model.width * 0.5
		if absf(offset) > model.wrap_x * 0.5:
			wrap_shift_x = -signf(offset) * model.wrap_x
			state.position.x += wrap_shift_x
	_note_checkpoint()
	_assert_finite()
	_assert_invariants(previous_surface_id, plan != null)
	debug.capture(state, model, query)
	action_just = false
	ollie_just_released = false
	_inside_tick = false
	if trace != null:
		trace.record(self, event)


## Time-based planar stop envelope (does not advance fall_elapsed).
func _apply_fall_planar() -> void:
	if state == null or not state.falling:
		return
	var stop_t := 1.0
	if fall_stop_duration > 0.0:
		stop_t = clampf(state.fall_elapsed / fall_stop_duration, 0.0, 1.0)
	var vx := lerpf(state.fall_start_vx, 0.0, stop_t)
	var vy := lerpf(state.fall_start_vy, 0.0, stop_t)
	if state.is_airborne():
		state.velocity.x = vx
		state.velocity.y = vy
	else:
		state.tangent_velocity.x = vx
		state.tangent_velocity.y = vy
		state.velocity = Vector3.ZERO


## After solvers: keep collision-cut planar speed and shrink the fall envelope so
## later ticks cannot reinject into-wall motion.
func _absorb_fall_planar_after_collision() -> void:
	if state == null or not state.falling:
		return
	var stop_t := 1.0
	if fall_stop_duration > 0.0:
		stop_t = clampf(state.fall_elapsed / fall_stop_duration, 0.0, 1.0)
	var remain := maxf(1.0 - stop_t, 0.001)
	if state.is_airborne():
		var cur_x := state.velocity.x
		var cur_y := state.velocity.y
		var tgt_x := lerpf(state.fall_start_vx, 0.0, stop_t)
		var tgt_y := lerpf(state.fall_start_vy, 0.0, stop_t)
		state.velocity.x = _fall_planar_keep_collision(cur_x, tgt_x)
		state.velocity.y = _fall_planar_keep_collision(cur_y, tgt_y)
		state.fall_start_vx = state.velocity.x / remain
		state.fall_start_vy = state.velocity.y / remain
	else:
		var cur_tx := state.tangent_velocity.x
		var cur_ty := state.tangent_velocity.y
		var tgt_tx := lerpf(state.fall_start_vx, 0.0, stop_t)
		var tgt_ty := lerpf(state.fall_start_vy, 0.0, stop_t)
		state.tangent_velocity.x = _fall_planar_keep_collision(cur_tx, tgt_tx)
		state.tangent_velocity.y = _fall_planar_keep_collision(cur_ty, tgt_ty)
		state.fall_start_vx = state.tangent_velocity.x / remain
		state.fall_start_vy = state.tangent_velocity.y / remain
		state.velocity = Vector3.ZERO


## Prefer post-collision planar when it is closer to zero than the schedule
## (same sign). Opposite/zero collision results clear the axis.
func _fall_planar_keep_collision(current: float, target: float) -> float:
	if absf(target) <= 0.0001:
		return 0.0
	if current * target <= 0.0:
		return 0.0
	if absf(current) < absf(target):
		return current
	return target


func _tick_fall(delta: float) -> void:
	if state == null or not state.falling:
		return
	_absorb_fall_planar_after_collision()
	refresh_fall_support_plane()
	state.fall_elapsed += delta
	# Checkpoint teleport — do not wait for a land. Crash walls (foreign lip,
	# bounds, deck solids) can Reject forever with planar stop, leaving the
	# skater airborne and never grounded.
	if state.fall_elapsed >= fall_duration:
		_restore_to_checkpoint()


func _update_ollie_charge(delta: float) -> void:
	if ollie_just_released:
		return
	if not ollie_pressed or not ollie_available:
		ollie_charge = 0.0
		ollie_charge_peak_height = 0.0
		return
	# Charge on all rideable supports.
	if state == null or not state.has_support():
		return
	if state.is_grinding() or state.is_wallriding():
		ollie_charge_peak_height = ollie_height_flat
	else:
		ollie_charge_peak_height = _ollie_peak_height_for_surface()
	if ollie_charge_ms <= 0.0:
		ollie_charge = 1.0
		return
	ollie_charge = minf(1.0, ollie_charge + (delta * 1000.0) / ollie_charge_ms)


## A charge held up a curved quarter can still be flicked on the rise.
## A new press in flight has no stored charge and stays a grab.
func quarter_release() -> bool:
	return state.quarter_speed > 0.0 and state.velocity.z > 0.0 and ollie_available and ollie_charge > 0.0


func _try_ollie_jump() -> void:
	if not ollie_just_released:
		return
	var frac := ollie_charge
	# A flick can start and finish between ticks. Give it enough airtime
	# for the catch, without boosting ordinary ollies or airborne releases.
	if swipe_kind != TrickRun.NONE and state.has_support():
		frac = maxf(frac, min_flip_charge)
		if carving:
			frac = maxf(frac, REAR_MIN_FLIP_CHARGE)
	var peak := ollie_charge_peak_height
	ollie_charge = 0.0
	ollie_charge_peak_height = 0.0
	if not ollie_available:
		return
	if state.is_wallriding():
		WallrideSolver.leave(model, state, _up_speed_for_height(frac * ollie_height_flat))
		ollie_available = false
		ollie_just_popped = true
		return
	# Finishing the tap that caught the rail must not immediately pop off.
	if state.is_grinding() and rail_tap_ticks > 0 and swipe_kind == TrickRun.NONE and not flip_just and frac < 1.0:
		return
	# Grind ollie-out: pop off the rail into free air.
	if state != null and state.is_grinding() and grind != null:
		if peak <= 0.0:
			peak = ollie_height_flat
		var height := frac * peak
		var pop_v := 0.0
		if height > 0.0:
			pop_v = sqrt(maxf(2.0 * absf(SimTolerances.GRAVITY) * height, 0.0))
		grind.ollie_out(state, pop_v)
		ollie_available = false
		ollie_just_popped = true
		return
	# Airborne release: launch surface wins over a stale flat snapshot from
	# earlier floor charging (hold through floor→pipe→air-out).
	if state != null and state.is_airborne() and model != null:
		var sid := state.air_launch_surface_id
		if state.quarter_speed > 0.0 or model.pipes.has(sid) or model.ramps.has(sid) or model.walls.has(sid):
			peak = ollie_height_pipe
		elif model.patches.has(sid):
			peak = ollie_height_flat
		elif peak <= 0.0:
			peak = _ollie_peak_height_for_surface()
	elif peak <= 0.0:
		peak = _ollie_peak_height_for_surface()
	var height := frac * peak
	if height <= 0.0:
		return
	ollie_available = false
	if rail_line != null and state.is_grounded():
		rail_line.start_pop(state.position.x)
	_apply_height_impulse(height)
	ollie_just_popped = true


## Floor/deck → flat height; pipe/ramp/wall → pipe height. Unknown → flat.
## Airborne release (charged on ground, then air-out) uses the launch surface.
func _ollie_peak_height_for_surface() -> float:
	if state == null or model == null:
		return ollie_height_flat
	if model.plaza != null and model.plaza.on_quarter(state.position):
		return ollie_height_pipe
	var sid := state.surface_id
	if sid.is_empty() and state.is_airborne():
		sid = state.air_launch_surface_id
	if model.pipes.has(sid) or model.ramps.has(sid) or model.walls.has(sid):
		return ollie_height_pipe
	if model.patches.has(sid):
		var patch: SupportPatch = model.patches[sid]
		if int(patch.kind) == SimKinds.SurfaceKind.DECK \
				or int(patch.kind) == SimKinds.SurfaceKind.FLOOR:
			return ollie_height_flat
	return ollie_height_flat


func _refresh_ollie_charge_peak() -> void:
	if not ollie_pressed or not ollie_available:
		return
	if state == null or not state.is_grounded():
		return
	ollie_charge_peak_height = _ollie_peak_height_for_surface()


## Ballistic peak height → initial up-speed under current gravity: v = √(2|g|h).
func _up_speed_for_height(height: float) -> float:
	var g := absf(SimTolerances.GRAVITY)
	if height <= 0.0 or g < 0.001:
		return 0.0
	return sqrt(2.0 * g * height)


## `height` is peak rise (charge × ollie_height_*). Grounded: enter-air impulse.
## Airborne: boost vz enough to reach launch-lip + height, keeping any faster
## residual leave speed (stack OK) without adding a second full pop on top.
func _apply_height_impulse(height: float) -> void:
	if state == null or not state.alive or height <= 0.0:
		return
	var up_speed := _up_speed_for_height(height)
	if state.is_grounded():
		ground.launch_height_impulse(state, up_speed, ollie_lip_frac)
		return
	state.maneuver = null
	if not state.is_hanging():
		state.clear_hang()
	var ref_z := _ollie_launch_lip_height()
	if is_nan(ref_z):
		ref_z = state.position.z
	var gap := (ref_z + height) - state.position.z
	var need := _up_speed_for_height(maxf(gap, 0.0))
	state.velocity.z = maxf(state.velocity.z, need)
	state.note_air_height(state.position.z)


## Coping / peak height of the air-launch pipe or ramp; NAN if unknown.
func _ollie_launch_lip_height() -> float:
	if state == null or model == null:
		return NAN
	if state.quarter_speed > 0.0:
		return model.plaza.height_at(state.position.x, state.position.y)
	var sid := state.air_launch_surface_id
	var z := state.position.y
	if model.pipes.has(sid):
		var pipe: PipeSurface = model.pipes[sid]
		var z_ref := clampf(z, pipe.z_min, pipe.z_max - 0.001)
		return pipe.height_at_theta(z_ref, PI * 0.5)
	if model.ramps.has(sid):
		var ramp: RampSurface = model.ramps[sid]
		var z_ref := clampf(z, ramp.z_min, ramp.z_max - 0.001)
		return ramp.height_at_theta(z_ref, PI * 0.5)
	if model.walls.has(sid):
		var wall: WallSurface = model.walls[sid]
		var sample := wall.sample_at_z(clampf(z, wall.z_min, wall.z_max - 0.001))
		if sample.is_empty():
			return NAN
		return float(sample.top_height)
	return NAN


## Grounded contact with any lethal pad kills (floor polys may still cover the
## same XZ as lava — touch is authoritative, not surface_id ownership).
func _apply_lava_kill() -> void:
	if state == null or not state.alive or not state.is_grounded():
		return
	var hit := query.lethal_at(state.position.x, state.position.y, state.position.z)
	if hit.is_empty():
		# Also die if already mounted on a lethal patch (spawn / seam).
		if model.patches.has(state.surface_id):
			var patch: SupportPatch = model.patches[state.surface_id]
			if patch.lethal:
				state.clear_fall()
				state.alive = false
		return
	state.surface_id = str(hit.surface_id)
	state.u = 0.0
	state.v = 0.0
	state.position.z = float(hit.height)
	state.tangent_velocity = Vector2.ZERO
	state.velocity = Vector3.ZERO
	state.clear_hang()
	state.clear_fall()
	state.alive = false


func _rolling_speed() -> float:
	if carving:
		return state.tangent_velocity.length() if state.is_grounded() else Vector2(state.velocity.x, state.velocity.y).length()
	return absf(ground.roll_momentum_x(state))


## The physical stick follows travel, independent of trick mirroring.
func nose_manual_input() -> bool:
	if carving:
		return manual_axis > 0.15 and _rolling_speed() > SimTolerances.FACING_SPEED_EPS
	var speed := ground.roll_momentum_x(state) if state.is_grounded() else state.velocity.x
	return absf(speed) > SimTolerances.FACING_SPEED_EPS and manual_axis * signf(speed) > 0.15


## Visual lead-in only. Actual contact still decides between rail, revert and manual.
func manual_landing_distance() -> float:
	if (not ollie_pressed and grab_held == TrickRun.NONE) or not state.is_airborne() or state.velocity.z >= 0.0 \
			or state.is_hanging() or state.has_maneuver() or state.falling or not state.alive:
		return INF
	var p := state.position
	var below := query.top_support(p.x, p.y, p.z)
	if below.is_empty() or not _is_checkpoint_surface(below.surface_id):
		return INF
	return maxf(0.0, p.z - float(below.height))


func _is_checkpoint_surface(surface_id: String) -> bool:
	if surface_id.is_empty() or surface_id == "__void_floor__":
		return false
	if not model.patches.has(surface_id):
		return false
	var patch: SupportPatch = model.patches[surface_id]
	if patch.lethal:
		return false
	var kind := int(patch.kind)
	return kind == SimKinds.SurfaceKind.FLOOR or kind == SimKinds.SurfaceKind.DECK


func _seed_checkpoint_from_state() -> void:
	checkpoint_history.clear()
	checkpoint_surface_id = ""
	checkpoint_position = Vector3.ZERO
	checkpoint_facing = model.spawn_facing if model != null else "r"
	if state == null:
		return
	var sid := ""
	var pos := Vector3(model.spawn_x, model.spawn_z, model.spawn_height)
	var facing := model.spawn_facing
	if state.is_grounded() and _is_checkpoint_surface(state.surface_id):
		sid = state.surface_id
		pos = state.position
		facing = state.facing
	else:
		var top := query.top_support(
			model.spawn_x, model.spawn_z, model.spawn_height + SimTolerances.CONTACT_EPS * 4.0
		)
		if not top.is_empty() and _is_checkpoint_surface(str(top.surface_id)):
			sid = str(top.surface_id)
			pos.z = float(top.height)
	_push_checkpoint_sample(sid, pos, facing)


func _checkpoint_history_limit() -> int:
	return maxi(
		int(ceil(SimTolerances.CHECKPOINT_HISTORY_SEC / SimTolerances.FIXED_DT)),
		2
	)


func _push_checkpoint_sample(surface_id: String, pos: Vector3, facing: String) -> void:
	if surface_id.is_empty() or not _is_checkpoint_surface(surface_id):
		return
	var face := facing if facing in ["l", "r"] else "r"
	checkpoint_history.append({
		"surface_id": surface_id,
		"position": pos,
		"facing": face,
	})
	var limit := _checkpoint_history_limit()
	while checkpoint_history.size() > limit:
		checkpoint_history.pop_front()
	_sync_checkpoint_mirror()


func _sync_checkpoint_mirror() -> void:
	if checkpoint_history.is_empty():
		checkpoint_surface_id = ""
		checkpoint_position = Vector3.ZERO
		checkpoint_facing = model.spawn_facing if model != null else "r"
		return
	var oldest: Dictionary = checkpoint_history[0]
	checkpoint_surface_id = str(oldest.get("surface_id", ""))
	checkpoint_position = oldest.get("position", Vector3.ZERO)
	checkpoint_facing = str(oldest.get("facing", "r"))


func _note_checkpoint() -> void:
	if state == null or not state.alive or not state.is_grounded() or state.falling:
		return
	if not _is_checkpoint_surface(state.surface_id):
		return
	_push_checkpoint_sample(state.surface_id, state.position, state.facing)


## Route a sideways hold carried through takeoff into a transfer. Once
## accepted, the same hold carries the crossing without adding a spin.
func directional_transfer(x: float) -> bool:
	if not state.is_airborne() or state.falling or is_zero_approx(x):
		return false
	if state.has_maneuver():
		return state.maneuver.kind == ManeuverPlan.Kind.TRANSFER and x * state.maneuver.travel_sign > 0.0
	if (x < 0.0) != (state.facing == "l"):
		return false
	return not query.transfer_candidates(state, max_speed, true).is_empty()


## Arm hold-to-auto-transfer only while pressed with a live candidate.
func _update_transfer_hold(delta: float) -> void:
	if state == null or not state.alive or state.falling or state.has_maneuver():
		transfer_hold_eligible = 0.0
		return
	if not action_held:
		transfer_hold_eligible = 0.0
		return
	if query.transfer_candidates(state, max_speed).is_empty():
		transfer_hold_eligible = 0.0
		return
	transfer_hold_eligible += maxf(delta, 0.0)


func _try_actions() -> void:
	if state.has_maneuver() or state.is_grinding():
		return
	# Transfer: tap immediate, or hold after eligible time ≥ delay.
	var hold_ready := (
		action_held
		and transfer_hold_eligible + 0.0001 >= maxf(transfer_hold_delay, 0.0)
	)
	if action_just or hold_ready:
		var tr := planner.try_transfer(state, max_speed)
		if bool(tr.get("ok", false)):
			var tplan: ManeuverPlan = tr.plan
			if state.is_grounded():
				_stamp_air_launch_from_current()
				state.mode = SimState.Mode.AIRBORNE
				state.surface_id = ""
				state.velocity = tplan.start_velocity
				state.tangent_velocity = Vector2.ZERO
				state.reset_air_spin()
			state.clear_hang()
			state.maneuver = tplan
			state.last_reject = ""
			transfer_hold_eligible = 0.0
			if not tplan.hold_facing.is_empty():
				state.facing = tplan.hold_facing
				state.visual_facing = tplan.hold_facing
				state.facing_yaw = 0.0
				# Keep bout spin reference aligned with held transfer facing.
				if absf(state.spin_yaw) < 0.0001:
					state.spin_takeoff_facing = tplan.hold_facing
			return
		state.last_reject = str(tr.get("reason", ""))
	# Fly-out: stick-only at OPEN coping while grounded OR hang-airing above it.
	var fly_eligible := (
		(
			state.is_grounded()
			and (model.pipes.has(state.surface_id) or model.walls.has(state.surface_id))
			# Finish the climb first. A near-lip sample inside CONTACT_EPS
			# must not consume the hold before the air-out can check a spine.
			and state.u >= 1.0
		)
		or state.is_hanging()
	)
	if not fly_eligible:
		return
	var fo := planner.try_fly_out(state, last_wish.x, last_wish.y)
	if bool(fo.get("ok", false)):
		var plan: ManeuverPlan = fo.plan
		# Same as GroundSolver._enter_air — keep launch ownership for same-slope
		# remount / crash carve-outs. Grounded stick fly-out used to clear
		# surface_id without stamping, so air-ollie return hit foreign-lip fall.
		var was_grounded := state.is_grounded()
		_stamp_air_launch_from_current()
		state.mode = SimState.Mode.AIRBORNE
		state.surface_id = ""
		state.clear_hang()
		state.maneuver = plan
		state.last_reject = ""
		if was_grounded:
			state.reset_air_spin()
		return
	state.last_reject = str(fo.get("reason", ""))


## Stamp `air_launch_surface_id` before clearing grounded / hang ownership.
func _stamp_air_launch_from_current() -> void:
	if state == null or model == null:
		return
	if state.is_grounded() and not state.surface_id.is_empty():
		state.air_launch_surface_id = state.surface_id
		return
	if not state.air_launch_surface_id.is_empty():
		return
	# Hang fly-out with a wiped launch id — recover from the hang edge source.
	var eid := state.hang_launch_edge_id
	if eid.is_empty():
		eid = state.hang_edge_id
	var edge: TopologyEdge = model.edges.get(eid)
	if edge == null:
		return
	var sid := edge.from_surface_id
	if model.walls.has(sid):
		var wall: WallSurface = model.walls[sid]
		if not wall.source_pipe_id.is_empty():
			sid = wall.source_pipe_id
	if not sid.is_empty():
		state.air_launch_surface_id = sid


const FINITE_STATE_FIELDS := [
	"position", "velocity", "tangent_velocity", "u", "v",
	"hang_launch_along", "hang_apex_timer", "hang_apex_from_yaw", "hang_apex_to_yaw",
	"fall_elapsed", "fall_start_vx", "fall_start_vy", "fall_lean_sign",
	"fall_support_point", "fall_support_normal", "fall_impact_point", "fall_impact_normal",
	"spin_yaw", "facing_yaw", "spin_settle_from", "spin_settle_to",
	"spin_settle_elapsed", "spin_settle_speed", "spin_land_momentum_x", "grind_along", "grind_balance",
	"grind_remount_cooldown", "quarter_speed",
] + SimState.WALL_FIELDS


func _assert_finite() -> bool:
	for field in FINITE_STATE_FIELDS:
		if not _finite_motion_value(state.get(field)):
			return _nonfinite(field)
	# -INF deliberately means no air peak has been observed this bout.
	if state.air_peak_height != -INF and not is_finite(state.air_peak_height):
		return _nonfinite("air_peak_height")
	for field in ["last_wish", "ollie_charge", "ollie_charge_peak_height", "checkpoint_position"]:
		if not _finite_motion_value(get(field)):
			return _nonfinite(field)
	if state.maneuver != null:
		for field in ManeuverPlan.SNAPSHOT_FIELDS:
			if not _finite_motion_value(state.maneuver.get(field)):
				return _nonfinite("maneuver." + field)
	return true


static func _finite_motion_value(value: Variant) -> bool:
	if value is Vector2 or value is Vector3:
		return value.is_finite()
	return not value is float or is_finite(value)


func _nonfinite(field: String) -> bool:
	push_error("PlayerSim non-finite motion at tick %d: %s" % [state.tick, field])
	return false


func _assert_invariants(previous_surface_id: String, planned_surface_change: bool) -> void:
	if not state.alive:
		return
	if state.is_wallriding():
		if not model.patches.has(state.surface_id) or absf(state.wall_side) != 1.0:
			push_error("PlayerSim wallride owner invariant at tick %d" % state.tick)
		return
	if state.is_grinding():
		if not model.rails.has(state.grind_rail_id) or state.surface_id != state.grind_rail_id:
			push_error(
				"PlayerSim grind owner invariant at tick %d: %s"
				% [state.tick, state.grind_rail_id]
			)
		return
	if state.is_grounded():
		var owners := int(model.patches.has(state.surface_id)) \
			+ int(model.pipes.has(state.surface_id)) \
			+ int(model.ramps.has(state.surface_id)) \
			+ int(model.walls.has(state.surface_id))
		if owners != 1:
			push_error(
				"PlayerSim grounded owner invariant at tick %d: %s"
				% [state.tick, state.surface_id]
			)
			return
		if (
			model.pipes.has(state.surface_id)
			or model.ramps.has(state.surface_id)
			or model.walls.has(state.surface_id)
		) and (state.u < -0.001 or state.u > 1.001):
			push_error(
				"PlayerSim surface coordinate invariant at tick %d: %s u=%.4f"
				% [state.tick, state.surface_id, state.u]
			)
			return
		# Full blocker_at every grounded tick is expensive on dense spine farms.
		# Sample sparsely — contract still fails loudly when a real leak shows up.
		if (state.tick % 30) == 0:
			var blocker := query.blocker_at(state.position)
			if not blocker.is_empty() \
					and str(blocker.get("surface_id", "")) != state.surface_id:
				if state.tick - _last_penetration_log_tick >= _PENETRATION_LOG_EVERY_TICKS:
					_last_penetration_log_tick = state.tick
					push_error(
						"PlayerSim solid penetration at tick %d: owner=%s hit=%s"
						% [state.tick, state.surface_id, str(blocker.get("reason", blocker.get("kind", "?")))]
					)
				return
	if model.pipes.has(previous_surface_id) and model.pipes.has(state.surface_id):
		var before: PipeSurface = model.pipes[previous_surface_id]
		var after: PipeSurface = model.pipes[state.surface_id]
		if before.side != after.side and not planned_surface_change:
			push_error(
				"PlayerSim unplanned opposite surface change at tick %d: %s -> %s"
				% [state.tick, previous_surface_id, state.surface_id]
			)


## Soft restore to oldest floor/deck checkpoint (lava respawn + fall recovery).
## Does not touch `alive` or death UI — callers own that.
func _restore_to_checkpoint() -> void:
	rail_tap_ticks = 0
	if model == null or query == null or ground == null:
		return
	tricks.cancel()
	if trick_match != null:
		trick_match.cancel_line()
	_sync_checkpoint_mirror()
	var sid := checkpoint_surface_id
	var pos := checkpoint_position
	var face := checkpoint_facing
	if not sid.is_empty() and model.patches.has(sid) and _is_checkpoint_surface(sid):
		var patch: SupportPatch = model.patches[sid]
		state = SimState.new()
		state.alive = true
		state.mode = SimState.Mode.GROUNDED
		state.surface_id = sid
		state.u = 0.0
		state.v = 0.0
		state.tangent_velocity = Vector2.ZERO
		state.velocity = Vector3.ZERO
		state.maneuver = null
		state.clear_hang()
		state.clear_air_peak()
		state.clear_fall()
		state.last_reject = ""
		state.set_facing_side(face)
		var px := clampf(pos.x, patch.x_min + 0.05, patch.x_max - 0.05)
		var pz := clampf(pos.y, patch.z_min + 0.05, patch.z_max - 0.05)
		if not patch.contains_xz(px, pz):
			px = clampf((patch.x_min + patch.x_max) * 0.5, 0.05, maxf(model.width - 0.05, 0.05))
			pz = clampf((patch.z_min + patch.z_max) * 0.5, 0.05, maxf(model.depth - 0.05, 0.05))
		state.position = Vector3(px, pz, patch.height_at(px, pz))
	else:
		state = ground.spawn_state()
		state.alive = true
		state.maneuver = null
		state.clear_hang()
		state.clear_fall()
		state.last_reject = ""
		_seed_checkpoint_from_state()
	ollie_available = state != null and state.is_grounded()
	ollie_charge = 0.0
	ollie_charge_peak_height = 0.0
	if debug != null:
		debug.capture(state, model, query)


func respawn() -> void:
	var event := trace.capture_event(self, "respawn") if trace != null else {}
	_restore_to_checkpoint()
	if trace != null:
		trace.record(self, event)


func pose_dict() -> Dictionary:
	return {
		"x": state.position.x,
		"z": state.position.y,
		"height": state.position.z,
		"facing": state.facing,
		"airborne": state.is_airborne(),
		"alive": state.alive,
		"surface_id": state.surface_id,
		"model_hash": model.model_hash if model else "",
	}


const INPUT_FIELDS := [
	"last_wish",
	"action_just",
	"action_held",
	"ollie_pressed",
	"ollie_just_released",
	"rotate_left",
	"rotate_right",
	"grind_held",
	"flip_just",
	"flip_direction",
	"swipe_kind",
	"grind_tweak",
	"manual_axis",
	"stick_held",
	"carving",
	"grab_held",
	"turn_just",
]


# Old v2 recordings used these values implicitly.
const LEGACY_TUNING := {
	"slope_accel": 0.0,
	"min_flip_charge": DEFAULT_MIN_FLIP_CHARGE,
	"flip_duration": TrickRun.SWIPE_DURATION,
}
const TUNING_FIELDS := [
	"slope_accel",
	"min_flip_charge",
	"flip_duration",
	"accel",
	"max_speed",
	"max_speed_z",
	"ollie_accel",
	"ollie_charge_ms",
	"ollie_height_flat",
	"ollie_height_pipe",
	"ollie_lip_frac",
	"brake",
	"friction",
	"ramp_friction",
	"transfer_hold_delay",
	"fall_anim_duration",
	"fall_stop_duration",
	"fall_duration",
]


const SNAPSHOT_FIELDS := [
	"daily_elapsed",
	"rail_tap_ticks",
	"manual_stopped",
	"transfer_hold_eligible",
	"ollie_just_popped",
	"ollie_charge",
	"ollie_charge_peak_height",
	"ollie_available",
	"checkpoint_history",
	"checkpoint_surface_id",
	"checkpoint_position",
	"checkpoint_facing",
]


func input_snapshot(legacy := false, without_swipe := false) -> Dictionary:
	var data := SimSnapshot.fields(self, INPUT_FIELDS)
	if without_swipe:
		data.erase("swipe_kind")
	if legacy:
		data.erase("flip_direction")
	return data


func restore_input(data: Dictionary) -> void:
	set_input(
		data.last_wish, data.action_held, data.action_just,
		data.ollie_pressed, data.ollie_just_released,
		data.rotate_left, data.rotate_right, data.grind_held, data.flip_just,
		data.get("flip_direction", data.last_wish.y), data.get("swipe_kind", TrickRun.NONE),
		data.get("grind_tweak", Vector2.ZERO), data.get("grab_held", TrickRun.NONE), data.get("turn_just", 0),
		data.get("manual_axis", NAN), data.get("stick_held", false), data.get("carving", false),
	)


func tuning_snapshot() -> Dictionary:
	return {"player": SimSnapshot.fields(self, TUNING_FIELDS), "global": {
		"FLY_OUT_ABOVE": SimTolerances.FLY_OUT_ABOVE,
		"CHECKPOINT_HISTORY_SEC": SimTolerances.CHECKPOINT_HISTORY_SEC,
		"FACING_COPING_CELLS": SimTolerances.FACING_COPING_CELLS,
		"ACID_COPING_CELLS": SimTolerances.ACID_COPING_CELLS,
		"GRAVITY": SimTolerances.GRAVITY,
		"APEX_FACING_DELAY": SimTolerances.APEX_FACING_DELAY,
		"SPIN_RATE": SimTolerances.SPIN_RATE,
		"LAND_SPIN_WINDOW": SimTolerances.LAND_SPIN_WINDOW,
		"SPIN_LAND_SETTLE": SimTolerances.SPIN_LAND_SETTLE,
		"RAIL_THICKNESS": SimTolerances.RAIL_THICKNESS,
	}}


static func _upgrade_tuning(data: Dictionary) -> Dictionary:
	if not data.get("player") is Dictionary:
		return data
	for field in LEGACY_TUNING:
		if data.player.has(field):
			return data
	var upgraded := data.duplicate(true)
	upgraded.player.merge(LEGACY_TUNING)
	return upgraded


static func _valid_jump_tuning(player: Dictionary) -> bool:
	return player.slope_accel >= 0.0 and player.flip_duration > 0.0 and 0.0 <= player.min_flip_charge and player.min_flip_charge <= 1.0


func apply_tuning(data: Dictionary) -> bool:
	data = _upgrade_tuning(data)
	if not SimSnapshot.same_shape(data, tuning_snapshot()) \
			or not SimSnapshot.all_numbers_finite(data) or not _valid_jump_tuning(data.player):
		return false
	SimSnapshot.restore_fields(self, data.player, TUNING_FIELDS)
	SimTolerances.FLY_OUT_ABOVE = data.global["FLY_OUT_ABOVE"]
	SimTolerances.CHECKPOINT_HISTORY_SEC = data.global["CHECKPOINT_HISTORY_SEC"]
	SimTolerances.FACING_COPING_CELLS = data.global["FACING_COPING_CELLS"]
	SimTolerances.ACID_COPING_CELLS = data.global["ACID_COPING_CELLS"]
	SimTolerances.GRAVITY = data.global["GRAVITY"]
	SimTolerances.APEX_FACING_DELAY = data.global["APEX_FACING_DELAY"]
	SimTolerances.SPIN_RATE = data.global["SPIN_RATE"]
	SimTolerances.LAND_SPIN_WINDOW = data.global["LAND_SPIN_WINDOW"]
	SimTolerances.SPIN_LAND_SETTLE = data.global["SPIN_LAND_SETTLE"]
	SimTolerances.RAIL_THICKNESS = data.global["RAIL_THICKNESS"]
	return true


## Includes every value needed to continue simulation, independently of the
## render shell. Model identity includes spawn; initial state can be seeded.
func gameplay_snapshot() -> Dictionary:
	var snapshot := {
		"version": SimSnapshot.VERSION,
		"model_hash": model.model_hash if model != null else "",
		"state": state.to_dict() if state != null else {},
		"sim": SimSnapshot.fields(self, SNAPSHOT_FIELDS),
		"tricks": SimSnapshot.fields(tricks, TrickRun.FIELDS),
		"input": input_snapshot(), "tuning": tuning_snapshot(),
	}
	if school != null:
		snapshot["school"] = SimSnapshot.fields(school, SchoolMissions.FIELDS)
	if rail_line != null:
		snapshot["rail_line"] = rail_line.snapshot()
	if goals != null:
		snapshot["goals"] = SimSnapshot.fields(goals, ParkGoals.FIELDS)
	if trick_match != null:
		snapshot["trick_match"] = SimSnapshot.fields(trick_match, TrickMatch.FIELDS)
	return snapshot


static func snapshot_hash(snapshot: Dictionary) -> String:
	var identity := snapshot.duplicate(true)
	for field in LEGACY_TUNING:
		if identity.tuning.player.get(field) == LEGACY_TUNING[field]:
			identity.tuning.player.erase(field)
	for key in SimState.PRESENTATION_LATCHES:
		identity.state.erase(key)
	identity.state.erase("last_reject")
	if identity.state.get("quarter_speed", 0.0) == 0.0:
		identity.state.erase("quarter_speed")
	if not identity.state.get("ollie_in_flight", false):
		identity.state.erase("ollie_in_flight")
	if identity.has("school"):
		if not identity.school.changed_grind:
			identity.school.erase("changed_grind")
		if not identity.school.grabs:
			identity.school.erase("grabs")
	if identity.state.get("spin_settle_speed") == 0.0:
		identity.state.erase("spin_settle_speed")
	for field in SimState.WALL_FIELDS:
		if identity.state.get(field) == 0.0:
			identity.state.erase(field)
	if identity.state.get("wall_exit_id") == "":
		identity.state.erase("wall_exit_id")
	if identity.state.get("grind_kind") == SimState.Grind.FIFTY_FIFTY:
		identity.state.erase("grind_kind")
	if identity.input.get("turn_just", 0) == 0:
		identity.input.erase("turn_just")
	if identity.input.get("grab_held") == TrickRun.NONE:
		identity.input.erase("grab_held")
	if identity.input.has("manual_axis") and identity.input.manual_axis == identity.input.grind_tweak.x:
		identity.input.erase("manual_axis")
	if identity.input.get("grind_tweak") == Vector2.ZERO:
		identity.input.erase("grind_tweak")
	identity.sim.erase("ollie_just_popped")
	if identity.sim.get("daily_elapsed", -1) == -1:
		identity.sim.erase("daily_elapsed")
	if identity.sim.get("rail_tap_ticks", 0) == 0:
		identity.sim.erase("rail_tap_ticks")
	if not identity.sim.get("manual_stopped", false):
		identity.sim.erase("manual_stopped")
	# Preserve v2 hashes when the flip direction is implied by movement.
	var input: Dictionary = identity.input
	if not input.get("carving", false):
		input.erase("carving")
	if not input.get("stick_held", false):
		input.erase("stick_held")
	if input.get("flip_direction") == (input.last_wish.y if input.flip_just else 0.0):
		input.erase("flip_direction")
	if input.get("swipe_kind") == TrickRun.NONE:
		input.erase("swipe_kind")
	if identity.tricks.chain.is_empty() and identity.tricks.queued == TrickRun.NONE:
		identity.tricks.erase("chain")
		identity.tricks.erase("queued")
	for key in TrickRun.COMBO_DEFAULTS:
		if identity.tricks.get(key) == TrickRun.COMBO_DEFAULTS[key]:
			identity.tricks.erase(key)
	return SimSnapshot.digest(identity)


func gameplay_hash() -> String:
	return snapshot_hash(gameplay_snapshot())


func restore_snapshot(snapshot: Dictionary) -> bool:
	if model == null or snapshot.get("version") != SimSnapshot.VERSION \
			or snapshot.get("model_hash") != model.model_hash:
		return false
	var expected := gameplay_snapshot()
	# Maneuver can be null or a full plan, independent of the current pose.
	var checked := snapshot.duplicate(true)
	if checked.get("tuning") is Dictionary:
		checked.tuning = _upgrade_tuning(checked.tuning)
	if not checked.get("state") is Dictionary:
		return false
	for field in SimState.WALL_FIELDS:
		checked.state.get_or_add(field, 0.0)
	var speed: Variant = checked.state.get_or_add("quarter_speed", 0.0)
	if not speed is float or speed < 0.0 or not is_finite(speed):
		return false
	if speed > 0.0 and (model.plaza == null or checked.state.get("mode") != SimState.Mode.AIRBORNE \
			or not checked.state.get("position") is Vector3 or not model.plaza.on_quarter(checked.state.position, PlazaBowl.POP_BAND) \
			or not model.plaza.contains(Vector2(checked.state.position.x, checked.state.position.y))):
		return false
	checked.state.get_or_add("wall_exit_id", "")
	checked.state.get_or_add("ollie_in_flight", false)
	checked.state.get_or_add("spin_settle_speed", 0.0)
	if checked.state.get_or_add("grind_kind", SimState.Grind.FIFTY_FIFTY) not in SimState.Grind.values():
		return false
	if checked.get("sim") is Dictionary:
		var elapsed: Variant = checked.sim.get_or_add("daily_elapsed", -1)
		if not elapsed is int or elapsed < -1 or elapsed > DailyRun.DURATION \
				or (elapsed >= 0 and checked.has("trick_match")):
			return false
		checked.sim.get_or_add("manual_stopped", false)
		var taps: Variant = checked.sim.get_or_add("rail_tap_ticks", 0)
		if not taps is int or taps < 0 or taps > SimTolerances.RAIL_TAP_TICKS:
			return false
	var plan: Variant = checked.state.get("maneuver")
	if plan != null and (not plan is Dictionary \
			or not SimSnapshot.same_shape(plan, ManeuverPlan.new().to_dict()) \
			or not SimSnapshot.all_numbers_finite(plan)):
		return false
	checked.state["maneuver"] = null
	expected.state["maneuver"] = null
	if school != null and checked.get("school") is Dictionary:
		checked.school.get_or_add("changed_grind", false)
		checked.school.get_or_add("grabs", 0)
	if rail_line != null and checked.get("rail_line") is Dictionary:
		checked.rail_line = RailLine.upgrade_snapshot(checked.rail_line)
	if checked.get("input") is Dictionary and not checked.input.has("flip_direction"):
		expected.input.erase("flip_direction")
	if checked.get("input") is Dictionary:
		checked.input.get_or_add("carving", false)
		checked.input.get_or_add("stick_held", false)
		if not checked.input.get_or_add("grind_tweak", Vector2.ZERO) is Vector2:
			return false
		checked.input.get_or_add("manual_axis", checked.input.grind_tweak.x)
		if checked.input.get_or_add("turn_just", 0) not in [-1, 0, 1]:
			return false
		checked.input.get_or_add("grab_held", TrickRun.NONE)
		if checked.input.grab_held != TrickRun.NONE and checked.input.grab_held not in TrickRun.Grab.values():
			return false
		checked.input.get_or_add("swipe_kind", TrickRun.NONE)
		if checked.input.swipe_kind != TrickRun.NONE and checked.input.swipe_kind not in TrickRun.SWIPES:
			return false
	if checked.get("tricks") is Dictionary:
		checked.tricks.get_or_add("chain", [])
		checked.tricks.get_or_add("queued", TrickRun.NONE)
		for key in TrickRun.COMBO_DEFAULTS:
			checked.tricks.get_or_add(key, TrickRun.COMBO_DEFAULTS[key])
	var restored_goals: ParkGoals
	if goals != null:
		restored_goals = ParkGoals.new(model)
		checked.get_or_add("goals", SimSnapshot.fields(restored_goals, ParkGoals.FIELDS))
		if not checked.goals is Dictionary or not restored_goals.restore(checked.goals):
			return false
	var restored_match: TrickMatch
	expected.erase("trick_match")
	if checked.has("trick_match"):
		restored_match = TrickMatch.new(model, 0)
		expected["trick_match"] = SimSnapshot.fields(restored_match, TrickMatch.FIELDS)
	if not SimSnapshot.same_shape(checked, expected):
		return false
	# The only nonfinite gameplay value is the documented "no air peak" sentinel.
	# Validate the detached copy before restoring any state, input or global tuning.
	if checked.state.air_peak_height == -INF:
		checked.state.air_peak_height = 0.0
	if not SimSnapshot.all_numbers_finite(checked) or not _valid_jump_tuning(checked.tuning.player):
		return false
	for checkpoint in snapshot.sim.checkpoint_history:
		if not SimSnapshot.same_shape(checkpoint, {
			"surface_id": "", "position": Vector3.ZERO, "facing": "r",
		}):
			return false
	var restored_tricks := TrickRun.new()
	if not restored_tricks.restore(checked.tricks):
		return false
	if restored_match != null and not restored_match.restore(checked.trick_match, restored_tricks.parts.size()):
		return false
	if rail_line != null and not rail_line.restore(checked.rail_line):
		return false
	wrap_shift_x = 0.0
	if school != null:
		SimSnapshot.restore_fields(school, checked.school, SchoolMissions.FIELDS)
	tricks = restored_tricks
	trick_match = restored_match
	goals = restored_goals
	state = SimState.from_dict(snapshot.state)
	restore_input(snapshot.input)
	SimSnapshot.restore_fields(self, checked.sim, SNAPSHOT_FIELDS)
	apply_tuning(checked.tuning)
	_inside_tick = false
	_last_penetration_log_tick = -999999
	if debug != null:
		debug.capture(state, model, query)
	return true


func start_recording(path: String = "") -> bool:
	return trace != null and trace.start_recording(self, path)


func stop_recording() -> Dictionary:
	return trace.stop_recording() if trace != null else {}
