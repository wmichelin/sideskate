extends CharacterBody3D
## Thin CharacterBody3D shell: PlayerSim is the sole gameplay authority.
## PseudoDepthBody + pose snapshots feed 3D presenters only.

## Presentation observes the same successful pop that the animation consumes.
signal medals_earned(flags: int)
signal completed_tick(state: SimState, popped: bool)

const _WorldSpace := preload("res://scripts/world_space.gd")
const _CollisionLayers := preload("res://scripts/physics/collision_layers.gd")
const _LogicalPose := preload("res://scripts/logical_pose.gd")

const BODY_RADIUS_M := 0.09
const BODY_CYLINDER_H_M := 0.22

@export var level_path: NodePath = NodePath("../RampLevel")
@export var accel: float = SimTolerances.DEFAULT_ACCEL
@export var max_speed_x: float = SimTolerances.DEFAULT_MAX_SPEED
@export var max_speed_z: float = SimTolerances.DEFAULT_MAX_SPEED_Z
@export var ollie_accel: float = SimTolerances.DEFAULT_OLLIE_ACCEL
@export_range(0.0, 5000.0, 1.0) var ollie_charge_ms: float = 250.0
@export_range(0.0, 200.0, 0.1) var ollie_height_flat: float = 150.0
@export_range(0.0, 400.0, 0.1) var ollie_height_pipe: float = 200.0
## Upper pipe/ramp fraction from the lip that X-locks ollie into hang air (0.50 = top 50%).
@export_range(0.0, 1.0, 0.01) var ollie_lip_frac: float = 0.50
@export var brake: float = 1250.0
@export var friction: float = 0.0
@export var ramp_friction: float = 0.0
@export var gravity_ms2: float = -19.0
@export var fly_out_above_coping: float = 40.0
@export var apex_facing_delay: float = 0.05
## Hold transfer this long (s) after a candidate exists before auto spine/acid.
@export_range(0.0, 0.5, 0.01) var transfer_hold_delay: float = 0.08
@export_range(0.0, 45.0, 0.5) var depth_turn_degrees: float = 18.0
@export var facing_coping_cells: int = 3
@export var acid_coping_cells: int = SimTolerances.DEFAULT_ACID_COPING_CELLS
## Air spin yaw rate while Q/E held (rad/s).
@export_range(0.1, 12.0, 0.05) var spin_rate: float = 7.95
## Seconds for the largest (90°) landing pivot.
@export_range(0.0, 1.0, 0.01) var spin_land_settle: float = 0.32
## Vertical thickness of grind rails (logical units).
@export_range(1.0, 24.0, 0.5) var rail_thickness: float = 4.0
@export_range(0.0, 5.0, 0.01) var fall_anim_duration: float = 0.15
@export_range(0.0, 5.0, 0.01) var fall_stop_duration: float = 1.0
@export_range(0.0, 10.0, 0.01) var fall_duration: float = 2.0
## Presentation: seconds to ease carried lean → upright when `free_air_upright` (0 = snap).
@export_range(0.0, 2.0, 0.01) var free_air_upright_duration: float = 0.1

var slope_accel := 0.0
var min_flip_charge := PlayerSim.DEFAULT_MIN_FLIP_CHARGE
var flip_duration := TrickRun.SWIPE_DURATION
var depth: PseudoDepthBody
var facing_h: String = "r"
var visual_facing_h: String = "r"
var facing_yaw: float = 0.0
var _airborne: bool = false
var air_abs_height: float = 0.0
var last_surface: Dictionary = {}
var _level: RampLevel
var _sim: PlayerSim
var lesson: SkateLesson
var last_tip := ""
var _retry_lesson := false
var daily: DailyRun
var _retry_daily := false
var bridge: BridgeHud
var _wait_for_ollie_release := false
var keyboard_flips := KeyboardFlips.new()
var _steering := SteeringInput.new()
var travel_direction := Vector2.RIGHT
@onready var _touch := get_node_or_null("../TouchControls") as TouchControls
var _pose_prev
var _pose_curr
var _pose_snap_ready: bool = false
var _model_hash: String = ""
var _last_medals := 0
var _animation_pop_pending: bool = false
var _death_busy: bool = false
var _death_ticks_remaining: int = 0
var _death_overlay: Node
var _last_wish: Vector2 = Vector2.ZERO
## Last grounded pipe/wall lean — kept while airborne so ollie doesn't snap upright.
var _carry_tilt: float = 0.0
## Transfer lean lerp (presentation): start locked on accept, end from plan.tilt_end.
var _transfer_tilt_active: bool = false
var _transfer_tilt_start: float = 0.0
var _transfer_tilt_end: float = 0.0
## Free-air upright lerp (fly-out / ramp lip leave): carry → 0 over duration.
var _upright_tilt_active: bool = false
var _upright_tilt_start: float = 0.0
var _upright_tilt_elapsed: float = 0.0
var _manual_lift := 0.0
var _board_yaw := BoardYawTracker.new()
var _was_falling_board: bool = false
var _board_force_snap: bool = false
var _riding_switch := false
var _stick_sector := TrickRun.NONE
var _stick_launched := false
var _stick_age := 0
var switch_look := 0.0


func _ready() -> void:
	if GameSession.daily_day < 0 and GameSession.feel_index >= 0 and GameSession.pending_level_path not in BridgeTrial.COURSES:
		SkateFeel.configure(self, GameSession.feel_index)
	_configure_body()
	depth = get_node_or_null("PseudoDepthBody") as PseudoDepthBody
	_level = get_node_or_null(level_path) as RampLevel
	if _level != null and not _level.rebuilt.is_connected(_on_level_rebuilt):
		_level.rebuilt.connect(_on_level_rebuilt)
	call_deferred("_boot_sim")


func _configure_body() -> void:
	collision_layer = _CollisionLayers.bit(_CollisionLayers.PLAYER)
	## Analytical authority — Godot colliders never rewrite gameplay state.
	collision_mask = 0
	motion_mode = MOTION_MODE_FLOATING
	up_direction = Vector3.UP
	safe_margin = 0.002
	scale = Vector3.ONE
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs and (cs.shape == null or not (cs.shape is CapsuleShape3D)):
		var cap := CapsuleShape3D.new()
		cap.radius = BODY_RADIUS_M
		cap.height = BODY_CYLINDER_H_M
		cs.shape = cap


func _boot_sim() -> void:
	_level = get_node_or_null(level_path) as RampLevel
	if _level == null or _level.spec == null:
		return
	if depth != null:
		depth.z_min = _level.z_min
		depth.z_max = _level.z_max
	_animation_pop_pending = false
	keyboard_flips.selected = TrickRun.NONE
	_steering.reset()
	travel_direction = Vector2.LEFT if _level.model.spawn_facing == "l" else Vector2.RIGHT
	_sim = PlayerSim.new()
	_sync_tuning_to_sim()
	if not _sim.setup_from_model(_level.model):
		push_error("PlayerSim failed to use the compiled level")
		_sim = null
		return
	if GameSession.practising:
		lesson = SkateLesson.new(GameSession.lesson_id, _sim.model)
		_wait_for_ollie_release = Input.is_action_pressed("ollie")
	elif GameSession.daily_day >= 0:
		_sim.daily_elapsed = 0
		daily = DailyRun.new(GameSession.daily_day, GameSession.daily_replay)
		# The same button may have opened this scene from a focused menu.
		_wait_for_ollie_release = Input.is_action_pressed("ollie")
	elif GameSession.timed_run:
		_sim.trick_match = TrickMatch.new(_sim.model, randi())
	_model_hash = _sim.model.model_hash
	_assert_presentation_hash()
	_sync_from_sim()
	_capture_pose_snapshots()


func retry_lesson() -> void:
	if lesson != null:
		_retry_lesson = true


func _restart_run() -> void:
	_last_wish = Vector2.ZERO
	_pose_snap_ready = false
	_board_force_snap = true
	_pose_curr = null
	_boot_sim()
	$"../SkateAudio/Impact".stop()
	$"../SkateAudio/Contact".stop()
	_publish_tick()


func retry_daily() -> void:
	if daily != null:
		cancel_controls()
		_retry_daily = true


func _on_level_rebuilt() -> void:
	_boot_sim()


func _assert_presentation_hash() -> void:
	## Consumers retain the model they actually built; the player never stamps a
	## success label onto independently generated presentation geometry.
	var root := get_tree().current_scene if get_tree() else null
	if root == null:
		root = get_parent()
	if root == null:
		return
	var col := root.get_node_or_null("World3D/LevelCollision3D")
	var vis := root.get_node_or_null("World3D/LevelVisual3D")
	for consumer in [col, vis]:
		if consumer != null and consumer.source_model != _sim.model:
			push_error("Presentation did not consume PlayerSim's compiled model: %s" % consumer.name)


func mirrored_tricks() -> bool:
	# A rear flick keeps its slot through a 180. The presenter changes
	# which foot flicks the deck. Side view keeps its original mapping.
	return GameSession.skater_look.goofy != (_riding_switch and not GameSession.rear_view)


func tricks_left() -> bool:
	if _sim == null or _sim.state == null:
		return false
	var state := _sim.state
	return (state.spin_takeoff_facing if state.is_airborne() else state.facing) == "l"


func trick_sector(screen: int) -> int:
	return TrickRun.board_sector(screen, mirrored_tricks(), tricks_left(), GameSession.rear_view)


func trick_axis(local: int) -> Vector2:
	return Vector2.UP.rotated(TrickRun.screen_sector(local, mirrored_tricks(), tricks_left(), GameSession.rear_view) * PI / 4)


## Reset gesture latches only. The next physics sample cancels stale charge
## through normal input. A replay still takes all its inputs from its tape.
func cancel_controls() -> void:
	if _touch != null:
		_touch.cancel_controls()
	keyboard_flips = KeyboardFlips.new()
	_steering.reset()
	_stick_sector = TrickRun.NONE
	_stick_launched = false
	_stick_age = 0


func _physics_process(_delta: float) -> void:
	if _sim == null or _sim.state == null:
		return
	# Interpolate each movement only once. If this tick holds a result,
	# both endpoints stay on the last pose instead of replaying the landing.
	_pose_prev = _pose_curr
	# Draw the actual park beneath the loading cover without consuming
	# input, advancing a run or moving the skater before the first frame.
	if GameSession._loading.visible:
		return
	if bridge != null:
		if bridge.reset_pending():
			_pose_snap_ready = false
			_board_force_snap = true
			_pose_curr = null
			_boot_sim()
			bridge.reset_trial(_sim)
			_publish_tick()
		if bridge.play_tick(_sim):
			_last_wish = _sim.last_wish
			_publish_tick()
			if bridge.trial.finished:
				$"../SkateAudio/Contact".stop()
		return
	if lesson != null:
		if _retry_lesson or lesson.retry_due():
			_retry_lesson = false
			last_tip = lesson.reason
			cancel_controls()
			_restart_run()
			return
		if lesson.result != SkateLesson.Result.RIDING:
			return
	if daily != null:
		if _retry_daily and GameSession.daily_day >= 0:
			_retry_daily = false
			GameSession.daily_replay = ""
			_restart_run()
			return
		if daily.finished(_sim):
			return
		if daily.watching:
			daily.step(_sim)
			_last_wish = _sim.last_wish
			_publish_tick()
			return
	if _wait_for_ollie_release:
		_wait_for_ollie_release = Input.is_action_pressed("ollie")
		if _wait_for_ollie_release:
			return
	if _sim.trick_match != null and _sim.trick_match.ticks_left == 0:
		return
	var swipe := _touch.consume_swipe() if _touch != null else TrickRun.NONE
	if _death_busy:
		if _sim.trick_match != null:
			_sim.tick()
		_death_ticks_remaining -= 1
		if _death_ticks_remaining <= 0:
			_finish_death()
		return
	var movement := Vector2(
		clampf(Input.get_axis("move_left", "move_right") + Input.get_axis("stick_left", "stick_right"), -1.0, 1.0),
		Input.get_axis("move_down", "move_up")
	)
	var airborne := _sim.state.is_airborne()
	var grab_input := airborne and not _sim.quarter_release()
	var ollie_down := Input.is_action_pressed("ollie")
	_steering.sample(_sim, movement, Input.is_action_pressed("transfer"),
			travel_direction if GameSession.rear_view else Vector2.ZERO, ollie_down)
	_last_wish = _steering.wish
	var action_edge := not airborne and Input.is_action_just_pressed("transfer")
	var ollie_released := Input.is_action_just_released("ollie")
	if _touch != null:
		ollie_released = _touch.consume_ollie_release(ollie_released)
	if _sim.state.falling or swipe != TrickRun.NONE or GameSession.using_gamepad:
		keyboard_flips.selected = TrickRun.NONE
	else:
		swipe = keyboard_flips.sample(grab_input, ollie_down, ollie_released)
	var rot_l := Input.is_action_pressed("rotate_left") or _steering.spin < 0
	var rot_r := Input.is_action_pressed("rotate_right") or _steering.spin > 0
	var axis := Input.get_vector("flip_left", "flip_right", "flip_up", "flip_down", 0.0)
	var raw_sector := TrickRun.sector(axis)
	var sector := trick_sector(raw_sector)
	var balancing := _sim.tricks.stance != TrickRun.Stance.RIDE
	var key_grab := keyboard_flips.air_grab(grab_input, balancing)
	var grab := _touch.consume_grab() if _touch != null else TrickRun.NONE
	var tweak := axis if (airborne and (ollie_down or not _stick_launched)) or (ollie_down and is_grinding()) else Vector2.ZERO
	if _touch != null and _touch.grind_tweak != Vector2.ZERO and ollie_down:
		tweak = _touch.grind_tweak
	# Rail poses use board space. Nose manuals still use the physical direction of travel.
	var manual_axis := -tweak.y if GameSession.rear_view else tweak.x
	var truck := trick_sector(TrickRun.sector(tweak))
	tweak = Vector2.UP.rotated(truck * PI / 4) if truck >= 0 else Vector2.ZERO
	if (is_grinding() and ollie_down) or airborne:
		for i in KeyboardFlips.TRUCKS.size():
			if Input.is_action_pressed(KeyboardFlips.TRUCKS[i]):
				tweak = Vector2.UP.rotated(KeyboardFlips.TRUCK_SECTORS[i] * PI / 4)
				manual_axis = -tweak.y if GameSession.rear_view else float(i % 3 - 1)
				break
	# Resolve the gesture on support. A stick used for launch must return
	# to neutral before it can also request a grab on the same jump.
	var fresh := sector != TrickRun.NONE and raw_sector != _stick_sector
	if sector == TrickRun.NONE:
		_stick_launched = false
	_stick_age = 0 if fresh else _stick_age + 1
	if grab_input:
		swipe = TrickRun.NONE
		if sector != TrickRun.NONE and not _stick_launched:
			grab = TrickRun.AIR_GRABS[sector]
		if grab == TrickRun.NONE:
			grab = key_grab
	else:
		# While coasting, a held grab remains input even after its pose ends.
		grab = key_grab if balancing else TrickRun.NONE
		if balancing and sector != TrickRun.NONE and not fresh and not _stick_launched:
			grab = TrickRun.AIR_GRABS[sector]
		if Input.is_action_just_pressed("flip"):
			swipe = TrickRun.Kind.KICKFLIP
		elif sector != TrickRun.NONE and ((fresh and not ollie_down) or
				(ollie_released and (not (is_grinding() or _sim.state.is_wallriding()) or _stick_age < 10))):
			swipe = TrickRun.TOUCH_FLIPS[sector]
			_stick_launched = true
		if swipe != TrickRun.NONE:
			ollie_released = true
	_stick_sector = raw_sector
	_sync_tuning_to_sim()
	if daily == null and DebugTools.available and Input.is_action_just_pressed("fall"):
		_sim.begin_fall()
	_sim.set_input(
		_steering.wish, _steering.transfer, action_edge, ollie_down, ollie_released, rot_l, rot_r, false,
		false, 0.0, swipe, tweak, grab, _steering.turn, manual_axis, _steering.stick_held, GameSession.rear_view,
	)
	# Always fixed-step — never inherit a render-tied physics delta.
	if daily != null:
		daily.step(_sim)
		var score := _sim.tricks.award
		if score > 0 and score == _sim.tricks.best_combo and score > GameSession.daily_best():
			GameSession.daily_bank(score, daily.bank_replay(_sim))
	elif lesson != null:
		lesson.step(_sim)
		if lesson.result == SkateLesson.Result.LANDED and GameSession.progress.learn_spot(lesson.move):
			GameSession.stats.play.cleared_spot(lesson.move, GameSession.progress.knows_basics())
	else:
		_sim.tick(SimTolerances.FIXED_DT)
	if _sim.wrap_shift_x != 0.0 and _pose_curr != null:
		# This sample becomes the previous endpoint of the interpolation.
		_pose_curr.logical_x += _sim.wrap_shift_x
	if daily == null and _sim.trick_match == null and _sim.tricks.award > 0:
		GameSession.stats.play.landed()
	if daily == null and _sim.school != null:
		if _sim.school.events:
			var events := _sim.school.events & _sim.school.lesson
			var learned := GameSession.training.complete(events, _sim.school.grabs)
			GameSession.stats.play.tutorial(learned, GameSession.training.tutorial_complete())
			GameSession.progress.complete(events, _sim.school.grabs)
		if _sim.tricks.award > 0:
			GameSession.progress.update(_sim.model.name, null, _sim.tricks)
	if daily == null and _sim.goals != null and (_sim.tricks.award > 0 or _sim.goals.medals != _last_medals):
		_last_medals = _sim.goals.medals
		var earned := GameSession.progress.update(_sim.model.name, _sim.goals, _sim.tricks)
		if earned:
			medals_earned.emit(earned)
	_publish_tick()
	if lesson != null and lesson.result != SkateLesson.Result.RIDING:
		cancel_controls()
		$"../SkateAudio/Contact".stop()


func _publish_tick() -> void:
	if GameSession.can_change_view or lesson != null:
		travel_direction = SteeringInput.travel_direction(_sim, travel_direction)
	_animation_pop_pending = _sim.ollie_just_popped
	_sim.ollie_just_popped = false
	_sync_from_sim()
	_capture_pose_snapshots()
	completed_tick.emit(_sim.state, _animation_pop_pending)
	if not _sim.state.alive and lesson == null:
		_begin_death()


func _sync_tuning_to_sim() -> void:
	if _sim == null:
		return
	_sim.accel = accel
	_sim.slope_accel = slope_accel
	_sim.min_flip_charge = min_flip_charge
	_sim.flip_duration = flip_duration
	_sim.max_speed = max_speed_x
	_sim.max_speed_z = max_speed_z
	_sim.ollie_accel = ollie_accel
	_sim.ollie_charge_ms = ollie_charge_ms
	_sim.ollie_height_flat = ollie_height_flat
	_sim.ollie_height_pipe = ollie_height_pipe
	_sim.ollie_lip_frac = ollie_lip_frac
	_sim.brake = brake
	_sim.friction = friction
	_sim.ramp_friction = ramp_friction
	_sim.fall_anim_duration = fall_anim_duration
	_sim.fall_stop_duration = fall_stop_duration
	_sim.fall_duration = fall_duration
	_sim.transfer_hold_delay = transfer_hold_delay
	SimTolerances.GRAVITY = gravity_ms2 * SimTolerances.LOGIC_PER_METER
	SimTolerances.FLY_OUT_ABOVE = fly_out_above_coping
	SimTolerances.APEX_FACING_DELAY = apex_facing_delay
	SimTolerances.FACING_COPING_CELLS = facing_coping_cells
	SimTolerances.ACID_COPING_CELLS = acid_coping_cells
	SimTolerances.SPIN_RATE = spin_rate
	SimTolerances.SPIN_LAND_SETTLE = spin_land_settle
	SimTolerances.RAIL_THICKNESS = rail_thickness


func _sync_from_sim() -> void:
	var st: SimState = _sim.state
	var p := st.position
	facing_h = st.facing
	visual_facing_h = st.visual_facing
	# Body display yaw = hang apex lerp + air spin.
	facing_yaw = st.facing_yaw + st.spin_yaw
	_airborne = st.is_airborne()
	air_abs_height = p.z
	last_surface = {
		"zone": _zone_from_state(st),
		"surface_id": st.surface_id,
	}
	var tilt := 0.0
	if st.is_hanging():
		_upright_tilt_active = false
		# Prefer live anchor; off-span hang still leans from the launch pipe.
		var hang_pipe: PipeSurface = null
		var edge: TopologyEdge = _sim.model.edges.get(st.hang_edge_id)
		var anchor := _sim.query.edge_anchor_sample(edge, p.y) if edge != null else {}
		if not anchor.is_empty():
			hang_pipe = _sim.model.pipes.get(str(anchor.get("source_pipe_id", ""))) as PipeSurface
		if hang_pipe == null:
			var launch_id := st.hang_launch_edge_id if not st.hang_launch_edge_id.is_empty() \
					else st.hang_edge_id
			var launch: TopologyEdge = _sim.model.edges.get(launch_id)
			if launch != null:
				if _sim.model.pipes.has(launch.from_surface_id):
					hang_pipe = _sim.model.pipes[launch.from_surface_id] as PipeSurface
				elif _sim.model.walls.has(launch.from_surface_id):
					var hang_wall: WallSurface = _sim.model.walls[launch.from_surface_id]
					hang_pipe = _sim.model.pipes.get(hang_wall.source_pipe_id) as PipeSurface
		if hang_pipe != null:
			tilt = -hang_pipe.outward_sign() * (PI * 0.5)
			_carry_tilt = tilt
	elif st.is_grounded() and _sim.model.walls.has(st.surface_id):
		_upright_tilt_active = false
		var wall: WallSurface = _sim.model.walls[st.surface_id]
		var wall_pipe: PipeSurface = _sim.model.pipes[wall.source_pipe_id]
		tilt = -wall_pipe.outward_sign() * (PI * 0.5)
		_carry_tilt = tilt
	elif st.is_grounded() and (_sim.model.pipes.has(st.surface_id) or _sim.model.ramps.has(st.surface_id)):
		_upright_tilt_active = false
		# The compiled ride normal includes the local run and rise, including
		# elliptical pipes. In world space logical X is mirrored and height is Y.
		var contact := _sim.query.project_to_surface(st.surface_id, p.x, p.y, p.z)
		var normal: Vector3 = contact.get("normal", Vector3(0, 0, 1))
		tilt = atan2(normal.x, normal.z)
		_carry_tilt = tilt
	elif st.is_airborne():
		# Transfer: lerp carry lean toward the destination lip/peak.
		if st.has_maneuver() and st.maneuver is ManeuverPlan \
				and (st.maneuver as ManeuverPlan).kind == ManeuverPlan.Kind.TRANSFER:
			var tplan: ManeuverPlan = st.maneuver
			_upright_tilt_active = false
			if not _transfer_tilt_active:
				_transfer_tilt_start = _carry_tilt
				_transfer_tilt_end = tplan.tilt_end
				_transfer_tilt_active = true
			# Start lean → upright at apex_frac → dest. Always from progress 0.
			var tt := tplan.progress
			var apex := clampf(tplan.apex_frac, 0.001, 0.999)
			if tt < apex:
				tilt = lerp_angle(_transfer_tilt_start, 0.0, tt / apex)
			else:
				tilt = lerp_angle(0.0, _transfer_tilt_end, (tt - apex) / (1.0 - apex))
			_carry_tilt = tilt
		elif st.free_air_upright:
			# Fly-out / ramp lip-band leave: ease carried lean to upright.
			_transfer_tilt_active = false
			tilt = _step_upright_tilt()
		else:
			_transfer_tilt_active = false
			_upright_tilt_active = false
			tilt = _carry_tilt
	else:
		_transfer_tilt_active = false
		_upright_tilt_active = false
		_carry_tilt = 0.0
	# Contact-plane lean (ramp/pipe). Fall visual is a physics box (presenter).
	var support_tilt := tilt
	if st.falling:
		_transfer_tilt_active = false
		_upright_tilt_active = false
	var support_h := p.z
	if st.is_hanging():
		var support_edge: TopologyEdge = _sim.model.edges.get(st.hang_edge_id)
		var support_anchor := _sim.query.edge_anchor_sample(support_edge, p.y) \
				if support_edge != null else {}
		if support_anchor.is_empty() and not st.hang_launch_edge_id.is_empty():
			var launch_edge: TopologyEdge = _sim.model.edges.get(st.hang_launch_edge_id)
			if launch_edge != null:
				var z_ref := clampf(p.y, launch_edge.z_min, launch_edge.z_max - 0.001)
				support_anchor = _sim.query.edge_anchor_sample(launch_edge, z_ref)
		if not support_anchor.is_empty():
			support_h = float(support_anchor.height)
	elif st.is_wallriding():
		support_h = _sim.model.plaza.wall_base() if _sim.model.plaza != null else _sim.model.patches[st.surface_id].base_height
	elif st.is_airborne() and _sim.model.plaza != null:
		support_h = _sim.model.plaza.height_at(p.x, p.y)
	elif st.is_airborne():
		# Pin shadow / underfoot reference to the launch floor/deck (not feet in air).
		var launch_id := st.air_launch_surface_id
		if _sim.model.patches.has(launch_id):
			support_h = float((_sim.model.patches[launch_id] as SupportPatch).height)
	if depth:
		depth.logical_x = p.x
		depth.logical_z = p.y
		depth.surface_height = p.z
		depth.airborne = _airborne
		depth.support_height = support_h
		depth.surface_tilt = tilt
		depth.support_tilt = support_tilt
		depth.fall_pitch = 0.0
		depth.fall_twist = 0.0
		depth.apply()
	global_position = _WorldSpace.logical_to_world(p.x, p.y, p.z)
	collision_mask = 0


## Ease `_carry_tilt` → 0 while airborne with `free_air_upright` (physics-fixed dt).
func _step_upright_tilt() -> float:
	var dur := maxf(free_air_upright_duration, 0.0)
	if dur <= 0.0:
		_upright_tilt_active = false
		_carry_tilt = 0.0
		return 0.0
	if not _upright_tilt_active:
		_upright_tilt_active = true
		_upright_tilt_start = _carry_tilt
		_upright_tilt_elapsed = 0.0
	_upright_tilt_elapsed += SimTolerances.FIXED_DT
	var t := clampf(_upright_tilt_elapsed / dur, 0.0, 1.0)
	var tilt := lerp_angle(_upright_tilt_start, 0.0, t)
	_carry_tilt = tilt
	if t >= 1.0:
		_upright_tilt_active = false
		_carry_tilt = 0.0
		return 0.0
	return tilt


func _zone_from_state(st: SimState) -> String:
	if not st.alive:
		return "dead"
	if st.is_wallriding():
		return "wallride"
	if st.is_airborne():
		return "air"
	if _sim.model.pipes.has(st.surface_id):
		var pipe: PipeSurface = _sim.model.pipes[st.surface_id]
		return "left_pipe" if pipe.side == SimKinds.PipeSide.LEFT else "right_pipe"
	if _sim.model.walls.has(st.surface_id):
		var wall: WallSurface = _sim.model.walls[st.surface_id]
		var source: PipeSurface = _sim.model.pipes[wall.source_pipe_id]
		return "left_pipe" if source.side == SimKinds.PipeSide.LEFT else "right_pipe"
	if _sim.model.patches.has(st.surface_id):
		var patch: SupportPatch = _sim.model.patches[st.surface_id]
		if patch.lethal:
			return "lava"
		if patch.kind == SimKinds.SurfaceKind.DECK:
			return "deck"
		return "flat"
	return "unknown"


func _capture_pose_snapshots() -> void:
	if depth == null:
		return
	var facing := 1.0 if visual_facing_h == "r" else -1.0
	var falling := _sim != null and _sim.state != null and _sim.state.falling
	var force_snap := _board_force_snap or (_was_falling_board and not falling)
	var spin_yaw := 0.0
	var spin_handoff := false
	var rear_mount := false
	var yaw_rebase := false
	if _sim != null and _sim.state != null:
		spin_yaw = _sim.state.spin_yaw
		if _sim.state.spin_handoff:
			spin_handoff = true
			yaw_rebase = true
			_sim.state.spin_handoff = false
		if _sim.state.board_align_to_facing:
			rear_mount = GameSession.rear_view and (_sim.state.is_wallriding() or is_grinding())
			force_snap = true
			yaw_rebase = true
			_sim.state.board_align_to_facing = false
	# Gameplay facing follows momentum. Keep the rider on the same side of
	# the board across the pivot, even when a 180 lands riding switch.
	if not _pose_snap_ready or (force_snap and not rear_mount):
		_riding_switch = false
	elif _pose_curr.rear and (rear_mount or spin_handoff):
		# A boardslide already accounts for the sideways landing in the rail pose.
		if not (is_grinding() and _sim.state.grind_kind == SimState.Grind.BOARDSLIDE):
			var nose: float = _pose_curr.board_yaw + _pose_curr.depth_turn_yaw
			_riding_switch = cos(nose - travel_direction.angle()) > 0.0
	elif spin_handoff:
		_riding_switch = _pose_curr.facing_h * cos(_pose_curr.facing_yaw) * facing < 0.0
	if _riding_switch:
		facing = -facing
	if _pose_snap_ready and not force_snap and _sim != null and _sim.state != null \
			and (_sim.state.spin_settling or _sim.state.spin_pending_rebase):
		facing = _pose_curr.facing_h
		# The automatic apex half-turn rebases on contact. Carry that
		# orientation into the revert just as the board tracker does.
		if _board_yaw.apex_handoff(facing_yaw - spin_yaw):
			facing = -facing
	_was_falling_board = falling
	var next = _LogicalPose.new()
	next.copy_from_depth(depth, facing, 0)
	next.facing_yaw = facing_yaw
	# The leading truck follows travel even when a 180 leaves the rider switch.
	if not GameSession.rear_view and not falling and (_sim == null or (
			not _sim.manual_stopped and not is_grinding() and not _sim.state.is_wallriding())):
		var roll_sign := 1.0 if facing_h == "r" else -1.0
		next.depth_turn_yaw = deg_to_rad(depth_turn_degrees) * _last_wish.y * roll_sign
		if _sim != null and _sim.state.is_grounded() and max_speed_z > 0.0:
			var steer := clampf(_sim.state.tangent_velocity.y / max_speed_z, -1.0, 1.0)
			var bank := deg_to_rad(8.5)
			var previous: float = _pose_curr.depth_roll if _pose_snap_ready and not force_snap else 0.0
			next.depth_roll = move_toward(previous, steer * bank, bank * SimTolerances.FIXED_DT / 0.10)
	next.board_yaw = _board_yaw.tick(
		facing, facing_yaw - spin_yaw, force_snap or not _pose_snap_ready, spin_handoff, spin_yaw
	)
	next.board_yaw += _board_yaw.pivot_offset
	next.facing_yaw += _board_yaw.pivot_offset
	# Look over the new leading shoulder as the pivot completes. In the air
	# keep the takeoff shoulder instead of swapping on every half-turn.
	var look_switch := _riding_switch
	if _sim != null and (_sim.state.spin_settling or _sim.state.spin_pending_rebase):
		var exit_side := facing * cos(_sim.state.spin_settle_to)
		look_switch = exit_side * (1.0 if facing_h == "r" else -1.0) < 0.0
	if force_snap or falling:
		switch_look = 0.0
	else:
		switch_look = move_toward(switch_look, 1.0 if look_switch else 0.0, SimTolerances.FIXED_DT / 0.30)
	if force_snap or falling:
		_manual_lift = 0.0
	elif _sim != null:
		_update_manual_lift()
	if _sim != null and _sim.tricks.turn == TrickRun.Turn.PIVOT:
		next.manual_turn = spin_yaw
	# The chase view foreshortens the raised end of the deck.
	var pitch := deg_to_rad(18.0 if GameSession.rear_view else 14.0)
	next.manual_pitch = signf(_manual_lift) * pitch * smoothstep(0.0, 1.0, absf(_manual_lift))
	next.yaw_rebase = yaw_rebase
	if _sim != null and _sim.model != null and _sim.model.plaza != null and not falling:
		var s := _sim.state
		if s.is_wallriding():
			# Rotate about the changing tangent, including across the X axis.
			var radial := Vector2(s.position.x, s.position.y) - _sim.model.plaza.center
			var normal := radial.normalized()
			var t := s.wall_time / WallrideSolver.DURATION
			var weight := smoothstep(0.0, 0.20, t) * (1.0 - smoothstep(0.72, 1.0, t))
			var lean := deg_to_rad(lerpf(33.0, 74.0, weight))
			next.bank_up = Vector3(normal.x * sin(lean), cos(lean), -normal.y * sin(lean))
		elif s.quarter_speed > 0.0:
			# Come upright over the coping, then set the wheels to the
			# local incline before re-entry, including off-axis launches.
			var bowl := _sim.model.plaza
			var radial := Vector2(s.position.x, s.position.y) - bowl.center
			var normal := radial.normalized()
			var theta := bowl.quarter_angle(radial.length())
			var rise := maxf(0.0, s.position.z - bowl.height_at(s.position.x, s.position.y))
			var tilt := theta * (1.0 - smoothstep(0.0, 82.0, rise))
			next.bank_up = Vector3(normal.x * sin(tilt), cos(tilt), -normal.y * sin(tilt))
		elif s.is_grounded():
			var bank := _sim.model.plaza.sample(Vector2(s.position.x, s.position.y))
			# World X is mirrored and world Y is height.
			next.bank_up = Vector3(bank.x, 1.0, -bank.y).normalized()
		elif s.is_airborne() and _pose_snap_ready and not force_snap:
			next.bank_up = _pose_curr.bank_up.lerp(Vector3.UP, 0.22).normalized()
	if GameSession.rear_view and _sim != null:
		var prior = _pose_curr if _pose_snap_ready and not force_snap else null
		RearPose.apply(next, prior, _sim.state, travel_direction, _riding_switch, _board_yaw.pivot_offset)
	_board_force_snap = false
	if _pose_curr == null:
		_pose_prev = next
		_pose_curr = next
	else:
		_pose_prev = _pose_curr
		_pose_curr = next
	_pose_snap_ready = true


func _update_manual_lift() -> void:
	var st := _sim.state
	var roll := -1.0 if GameSession.rear_view or facing_h == "r" else 1.0
	var manual := _sim.tricks.stance == TrickRun.Stance.MANUAL
	if manual and _sim.tricks.nose_manual:
		roll = -roll
	# Respect even a last-tick hold or release. Reverts lift after the ground pivot.
	if st.is_grounded() and _pose_curr != null and _pose_curr.airborne:
		_manual_lift = roll if manual else 0.0
		return
	if manual:
		if _pose_curr != null and absf(_pose_curr.manual_turn) > PI * 0.95 and not st.spin_pending_rebase and not st.spin_settling:
			_manual_lift = roll
			return
		_manual_lift = move_toward(_manual_lift, roll, SimTolerances.FIXED_DT / 0.15)
		return
	_manual_lift = move_toward(_manual_lift, 0.0, SimTolerances.FIXED_DT / 0.08)
	# Raise the leading wheels over the final tenth of a second, after the catch.
	if _sim.tricks.active > TrickRun.Kind.OLLIE and _sim.tricks.progress < TrickRun.CATCH:
		return
	var drop := _sim.manual_landing_distance()
	if is_finite(drop):
		var reach := -st.velocity.z * 0.10
		var direction := roll
		if not GameSession.rear_view and absf(st.velocity.x) > SimTolerances.FACING_SPEED_EPS:
			direction = -signf(st.velocity.x)
		if _sim.nose_manual_input():
			direction = -direction
		_manual_lift = direction * maxf(0.0, 1.0 - drop / reach) * absf(cos(st.spin_yaw))


func _begin_death() -> void:
	if _death_busy:
		return
	_death_busy = true
	_death_overlay = get_tree().get_first_node_in_group("death_overlay")
	if _death_overlay != null and _death_overlay.has_method("play"):
		# Recovery belongs to pausable physics, never an overlay/idle callback.
		_death_ticks_remaining = maxi(1, ceili(_death_overlay.hold_seconds / SimTolerances.FIXED_DT))
		_death_overlay.play()
	else:
		_finish_death()


func _finish_death() -> void:
	if _sim != null:
		_sim.respawn()
	_death_busy = false
	_carry_tilt = 0.0
	_transfer_tilt_active = false
	_transfer_tilt_end = 0.0
	_sync_from_sim()
	_board_force_snap = true
	_capture_pose_snapshots()
	if is_instance_valid(_death_overlay):
		_death_overlay.finish()
	_death_overlay = null


func cell_sample_xz() -> Vector2:
	if depth:
		return Vector2(depth.logical_x, depth.logical_z)
	return Vector2.ZERO


func cell_under_feet() -> Vector2i:
	if _level == null or _level.spec == null or depth == null:
		return Vector2i.ZERO
	return _level.spec.cell_at(depth.logical_x, depth.logical_z)


func zone_debug_label() -> String:
	if _sim == null or _sim.state == null:
		return "sim?"
	var st: SimState = _sim.state
	if not st.alive:
		return "dead"
	if st.is_airborne():
		if st.has_maneuver() and st.maneuver is ManeuverPlan:
			return "air %s" % (st.maneuver as ManeuverPlan).kind_name()
		return "air"
	var side := _surface_side_label(st.surface_id)
	if side.is_empty():
		return "gnd %s" % st.surface_id
	return "gnd %s %s" % [side, st.surface_id]


## Pipe/ramp open side: "left" / "right". Walls use their source surface.
func _surface_side_label(surface_id: String) -> String:
	if _sim == null or _sim.model == null or surface_id.is_empty():
		return ""
	var model: ParkModel = _sim.model
	if model.pipes.has(surface_id):
		var pipe: PipeSurface = model.pipes[surface_id]
		return "left" if pipe.side == SimKinds.PipeSide.LEFT else "right"
	if model.ramps.has(surface_id):
		var ramp: RampSurface = model.ramps[surface_id]
		return "left" if ramp.side == SimKinds.PipeSide.LEFT else "right"
	if model.walls.has(surface_id):
		var wall: WallSurface = model.walls[surface_id]
		return _surface_side_label(wall.source_pipe_id)
	return ""


func ollie_charge_frac() -> float:
	if _sim == null:
		return 0.0
	if not _sim.ollie_available:
		return 0.0
	return clampf(_sim.ollie_charge, 0.0, 1.0)


## Presentation: true once after a successful ollie pop; clears on read.
func consume_ollie_pop() -> bool:
	var popped := _animation_pop_pending
	_animation_pop_pending = false
	return popped


## Logical vertical velocity while airborne (0 on ground). Presentation sync.
func air_vertical_velocity() -> float:
	if _sim == null or _sim.state == null or not _sim.state.is_airborne():
		return 0.0
	return _sim.state.velocity.z


func is_airborne() -> bool:
	return _airborne


func is_grinding() -> bool:
	return _sim != null and _sim.state != null and _sim.state.is_grinding()


func fall_cooldown_frac() -> float:
	if _sim == null:
		return 0.0
	return _sim.fall_cooldown_frac()


func is_falling() -> bool:
	return _sim != null and _sim.state != null and _sim.state.falling


func fall_lean_sign() -> float:
	if _sim == null or _sim.state == null:
		return 1.0
	return _sim.state.fall_lean_sign


func fall_anim_frac() -> float:
	if _sim == null:
		return 0.0
	return _sim.fall_anim_frac()


func next_facing_coping_debug() -> String:
	if _sim == null or _sim.state == null or _sim.query == null:
		return "—"
	var cands: Array = _sim.query.transfer_candidates(_sim.state, _sim.max_speed)
	if cands.is_empty():
		return "no coping"
	var c: Dictionary = cands[0]
	return "%s %s d=%.0f" % [
		str(c.get("side", "?")),
		str(c.get("coping_id", c.get("id", "?"))),
		float(c.get("distance", c.get("dist", 0.0))),
	]


func fall_support_plane_world() -> Dictionary:
	if _sim == null or _sim.state == null:
		return {"point": Vector3.ZERO, "normal": Vector3.UP}
	var s := _sim.state
	return {
		"point": _WorldSpace.logical_to_world(
			s.fall_support_point.x, s.fall_support_point.y, s.fall_support_point.z
		),
		"normal": _WorldSpace.logical_velocity_to_world(
			s.fall_support_normal.x, s.fall_support_normal.y, s.fall_support_normal.z
		).normalized(),
	}


func fall_impact_plane_world() -> Dictionary:
	if _sim == null or _sim.state == null or not _sim.state.fall_has_impact_plane:
		return {}
	var s := _sim.state
	return {
		"point": _WorldSpace.logical_to_world(
			s.fall_impact_point.x, s.fall_impact_point.y, s.fall_impact_point.z
		),
		"normal": _WorldSpace.logical_velocity_to_world(
			s.fall_impact_normal.x, s.fall_impact_normal.y, s.fall_impact_normal.z
		).normalized(),
	}


func motion_world(kind: int) -> Vector3:
	if _sim == null or _sim.state == null:
		return Vector3.ZERO
	var v: Vector3
	if kind == MotionVectors.Kind.INPUT:
		v = Vector3(_last_wish.x * max_speed_x, _last_wish.y * max_speed_z, 0.0)
	else:
		v = _logical_motion_velocity()
	return _WorldSpace.logical_velocity_to_world(v.x, v.y, v.z)


## Analytical rates in logical X/depth/height, matching the existing solver law.
## Read-only: presentation never changes the integrated surface/air velocity.
func _logical_motion_velocity() -> Vector3:
	var st := _sim.state
	if st.is_airborne():
		return st.velocity
	if st.is_grinding():
		var roll := _sim.grind.momentum(st)
		return Vector3(roll.x, roll.y, 0.0)
	var along := st.tangent_velocity.x
	var depth_speed := st.tangent_velocity.y
	if _sim.model.pipes.has(st.surface_id):
		var pipe: PipeSurface = _sim.model.pipes[st.surface_id]
		var sample := pipe.sample_at_z(st.position.y)
		var radius := float(sample.radius)
		if radius <= 0.001:
			return Vector3.ZERO
		var theta := st.u * PI * 0.5
		# GroundSolver advances theta by along / radius, even for ellipses.
		# Normalizing the geometric tangent would change the displayed speed.
		var derivative := Vector3(pipe.outward_sign() * cos(theta), 0.0,
			float(sample.get("rise", radius)) / radius * sin(theta))
		return derivative * along + _surface_depth_tangent(pipe, st) * depth_speed
	if _sim.model.ramps.has(st.surface_id):
		var ramp: RampSurface = _sim.model.ramps[st.surface_id]
		var projected := ramp.project(st.position.x, st.position.y, st.position.z)
		var tangent: Vector3 = projected.get("tangent_along", Vector3.ZERO)
		return tangent * along + _surface_depth_tangent(ramp, st) * depth_speed
	if _sim.model.walls.has(st.surface_id):
		var wall: WallSurface = _sim.model.walls[st.surface_id]
		return Vector3(0.0, 0.0, along) + _surface_depth_tangent(wall, st) * depth_speed
	return Vector3(along, depth_speed, 0.0)


## Lofted profiles vary linearly between authored depth samples. Sample existing
## surface position functions at those endpoints to include that lateral drift.
func _surface_depth_tangent(surface: RefCounted, st: SimState) -> Vector3:
	var samples: Array = surface.samples
	for i in range(samples.size() - 1):
		var za := float(samples[i].z)
		var zb := float(samples[i + 1].z)
		if st.position.y < za or st.position.y > zb or zb <= za:
			continue
		if surface is WallSurface:
			# Wall motion advances absolute height, independently of its profile.
			return Vector3((surface.position_at(zb, st.u).x - surface.position_at(za, st.u).x)
				/ (zb - za), 1.0, 0.0)
		var theta := st.u * PI * 0.5
		return Vector3(
			(surface.x_at_theta(zb, theta) - surface.x_at_theta(za, theta)) / (zb - za),
			1.0,
			(surface.height_at_theta(zb, theta) - surface.height_at_theta(za, theta)) / (zb - za))
	return Vector3(0.0, 1.0, 0.0)


func motion_speed(kind: int) -> float:
	return motion_world(kind).length() * _WorldSpace.LOGIC_PER_METER


func sim_model_hash() -> String:
	return _model_hash


func get_sim() -> PlayerSim:
	return _sim
