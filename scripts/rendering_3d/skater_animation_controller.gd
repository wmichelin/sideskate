class_name SkaterAnimationController
extends RefCounted
## Presentation only. Physics observations select clips; animation never moves
## the gameplay root or board. All clip clocks advance on fixed physics ticks.

const RIDE := &"ride_idle"
const CHARGE := &"ollie_charge"
const CHARGE_HOLD := &"ollie_charge_hold"
const OLLIE := &"ollie_pop"
const KICKFLIP := &"kickflip"
const HEELFLIP := &"heelflip"
const SCOOP_FLIP := &"scoop_flip"
const SCOOP_HEEL := &"scoop_heel"
const FS_SHOVE := &"fs_shove"
const BS_SHOVE := &"bs_shove"
const IMPOSSIBLE := &"impossible"
const FLIPS := [KICKFLIP, HEELFLIP, SCOOP_FLIP, SCOOP_HEEL, FS_SHOVE, BS_SHOVE, IMPOSSIBLE]
const HEAVY_LAND := &"heavy_landing"
const HEAVY_SPEED := 825.0
const AIR := &"airborne"
const LAND := &"landing"
const GRABS := [&"melon", &"nosegrab", &"indy", &"shifty_mute", &"one_foot_tail",
	&"tailgrab", &"crossbone", &"method", &"benihana"]
const GRIND := &"grind"
const MANUAL := &"manual"
const NOSE_MANUAL := &"nose_manual"
const FALL := &"fall"
const REQUIRED := [RIDE, CHARGE, CHARGE_HOLD, OLLIE, AIR, LAND, HEAVY_LAND, GRIND, MANUAL, NOSE_MANUAL, FALL] + FLIPS + GRABS
# The steep snap needs clearance under the tail. One- and two-tick taps
# use the level-board air pose; stronger launches can play the whole snap.
const MIN_SNAP_SPEED := TrickRun.MIN_SNAP_SPEED

var _trick := TrickRun.NONE
var _flip_progress := 0.0
var _reversed := false
var _caught_shove := false
var _switch_flick := false

var pose_name: StringName = &""
var elapsed: float = 0.0
var _player: AnimationPlayer
var _was_airborne: bool = false
var _ollie_launch_speed := 0.0
var _previous_vertical_speed := 0.0


func configure(player: AnimationPlayer) -> bool:
	for clip in REQUIRED:
		if not player.has_animation(clip):
			push_error("Skater is missing gameplay animation: " + str(clip))
			return false
	_player = player
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip in REQUIRED:
		var animation := _player.get_animation(clip)
		# A held Benihana stays extended after the initial kick.
		var loops: bool = clip in [RIDE, CHARGE_HOLD, GRIND, MANUAL, NOSE_MANUAL, FALL] or (clip in GRABS and clip != &"benihana")
		animation.loop_mode = Animation.LOOP_LINEAR if loops else Animation.LOOP_NONE
	reset()
	return true


func reset() -> void:
	_reversed = false
	_caught_shove = false
	_flip_progress = 0.0
	pose_name = &""
	_was_airborne = false
	_previous_vertical_speed = 0.0
	_transition(RIDE, 0.0)
	if _player != null:
		_player.advance(0.0)


func tick(delta: float, airborne: bool, falling: bool, charge: float,
		popped: bool, grinding: bool, vertical_velocity: float,
		tricks: TrickRun = null, preparing_manual := false, rear := false, riding_switch := false) -> void:
	if _player == null:
		return
	# Swap the painted ends exactly once at the catch, even when a grab
	# immediately takes over the pose or the player chains another flip.
	var caught := tricks != null and tricks.active in [TrickRun.Kind.FS_SHOVE, TrickRun.Kind.BS_SHOVE,
			TrickRun.Kind.POP_SHUV, TrickRun.Kind.INWARD_HEEL, TrickRun.Kind.HARDFLIP] \
			and tricks.progress >= TrickRun.CATCH
	if caught and not _caught_shove:
		_reversed = not _reversed
	_caught_shove = caught
	if falling:
		_transition(FALL, 0.06)
	elif airborne:
		if popped:
			_ollie_launch_speed = maxf(vertical_velocity, 0.0)
		elif vertical_velocity > 0.0 and _previous_vertical_speed <= 0.0:
			_ollie_launch_speed = 0.0
		var snap := _ollie_launch_speed >= MIN_SNAP_SPEED
		if tricks != null and tricks.grab != TrickRun.NONE and not preparing_manual:
			_transition(GRABS[tricks.grab], 0.10)
		elif tricks != null and tricks.active > TrickRun.Kind.OLLIE and tricks.last_grab == TrickRun.NONE:
			_switch_flick = rear and riding_switch
			_transition(_flip_clip(tricks.active, _switch_flick), 0.055)
		elif vertical_velocity > 0.0 and snap and pose_name not in GRABS:
			_transition(OLLIE, 0.035)
		else:
			if pose_name == OLLIE:
				# Crossing the apex between ticks still finishes leveling the board.
				_sample_progress(1.0)
			_transition(AIR, 0.08)
	elif grinding:
		# Holding the rail also charges the next ollie. Keep the arms out.
		_transition(GRIND, 0.08)
	elif _was_airborne:
		_transition(HEAVY_LAND if _previous_vertical_speed < -HEAVY_SPEED else LAND, 0.04)
	elif tricks != null and tricks.stance != TrickRun.Stance.RIDE:
		# The clips load a physical foot. A pivot swaps the name of the
		# manual and the stance together, keeping that same foot planted.
		if pose_name not in [LAND, HEAVY_LAND] or elapsed >= 0.08:
			if tricks.stance == TrickRun.Stance.REVERT:
				_transition(GRIND, 0.12)
			else:
				var front := tricks.nose_manual != riding_switch
				_transition(NOSE_MANUAL if front else MANUAL, 0.15)
	elif charge >= 1.0:
		_transition(CHARGE_HOLD, 0.09)
	elif charge > 0.0:
		_transition(CHARGE, 0.07)
	elif pose_name not in [LAND, HEAVY_LAND] or elapsed >= _length(pose_name):
		_transition(RIDE, 0.12)
	_previous_vertical_speed = vertical_velocity
	_was_airborne = airborne and not falling
	elapsed += maxf(delta, 0.0)
	_player.advance(maxf(delta, 0.0))
	match pose_name:
		CHARGE:
			_sample_progress(charge)
		OLLIE:
			# The front-foot slide and leveling motion finish at the physical apex.
			_sample_progress(1.0 - vertical_velocity / _ollie_launch_speed)
		KICKFLIP, HEELFLIP, SCOOP_FLIP, SCOOP_HEEL, FS_SHOVE, BS_SHOVE, IMPOSSIBLE:
			# A follow-up flick seeks back into the clip, even for the same trick.
			_trick = tricks.active
			_flip_progress = tricks.progress
			if rear and _flip_progress < TrickRun.CATCH:
				# Pop promptly, then spend more of the arc on the rotation.
				# Feet and board share the clock. Meet the actual catch at
				# normal playback speed before a grab or the landing.
				var left := 1.0 - _flip_progress / TrickRun.CATCH
				_flip_progress += 0.75 * _flip_progress * left * left
			_sample_progress(_flip_progress)
		AIR:
			# A popped descent opens the tuck over its own arc. Ride-offs use fall speed.
			var descent_speed := _ollie_launch_speed if _ollie_launch_speed > 0.0 else 650.0
			var extension := clampf(-vertical_velocity / descent_speed, 0.0, 1.0)
			if _ollie_launch_speed > 0.0 and _ollie_launch_speed < MIN_SNAP_SPEED:
				# A tap only needs a shallow tuck on its way to the contact pose.
				extension = lerpf(0.7, 1.0, extension)
			_sample_progress(extension)


static func _flip_clip(kind: int, switch_flick := false) -> StringName:
	match kind:
		TrickRun.Kind.FS_SHOVE:
			return FS_SHOVE
		TrickRun.Kind.BS_SHOVE, TrickRun.Kind.POP_SHUV:
			return BS_SHOVE
		TrickRun.Kind.IMPOSSIBLE:
			return IMPOSSIBLE
		TrickRun.Kind.HEELFLIP, TrickRun.Kind.DOUBLE_HEELFLIP:
			return KICKFLIP if switch_flick else HEELFLIP
		TrickRun.Kind.LASER_FLIP, TrickRun.Kind.INWARD_HEEL_360, TrickRun.Kind.INWARD_HEEL:
			return SCOOP_FLIP if switch_flick else SCOOP_HEEL
		TrickRun.Kind.TRE_FLIP, TrickRun.Kind.HARD_FLIP_360, TrickRun.Kind.HARDFLIP:
			return SCOOP_HEEL if switch_flick else SCOOP_FLIP
	return HEELFLIP if switch_flick else KICKFLIP


func board_rotation(authored: Basis) -> Basis:
	var facing := Basis(Vector3.UP, PI) if _reversed else Basis.IDENTITY
	if pose_name not in FLIPS or (_caught_shove and pose_name in [FS_SHOVE, BS_SHOVE]):
		return authored * facing
	if pose_name in [FS_SHOVE, BS_SHOVE]:
		# Positive yaw sends the tail toward the toes in regular stance.
		var half_turn := PI * smoothstep(0.10, 0.65, _flip_progress)
		return Basis(Vector3.UP, half_turn if pose_name == FS_SHOVE else -half_turn) * authored * facing
	# The clip flicks at frame 12 and finishes its roll at frame 41 of 60.
	var turn := TAU * smoothstep(12.0 / 60.0, 41.0 / 60.0, _flip_progress)
	# The baked pose already rolls one kickflip. Add two turns to reverse
	# it for a heelflip, while retaining the authored nose pitch and catch.
	var roll := 0
	var yaw := 0.0
	match _trick:
		TrickRun.Kind.DOUBLE_KICKFLIP:
			roll = -1
		TrickRun.Kind.DOUBLE_HEELFLIP:
			roll = 3
		TrickRun.Kind.HEELFLIP, TrickRun.Kind.LASER_FLIP, TrickRun.Kind.INWARD_HEEL_360, TrickRun.Kind.INWARD_HEEL:
			roll = 2
	# The rider's local X axis reverses in switch. Reflect the net roll
	# (baked -1 plus the extra turns) without reversing the scoop or wrap.
	if _switch_flick and _trick != TrickRun.Kind.IMPOSSIBLE:
		roll = 2 - roll
	match _trick:
		TrickRun.Kind.HARDFLIP, TrickRun.Kind.INWARD_HEEL:
			if not _caught_shove:
				yaw = 0.5 if _trick == TrickRun.Kind.HARDFLIP else -0.5
		TrickRun.Kind.TRE_FLIP, TrickRun.Kind.INWARD_HEEL_360:
			yaw = -1
		TrickRun.Kind.LASER_FLIP, TrickRun.Kind.HARD_FLIP_360:
			yaw = 1
	return Basis(Vector3.UP, yaw * turn) * authored * Basis(Vector3.RIGHT, roll * turn) * facing


func _sample_progress(fraction: float) -> void:
	_player.seek(clampf(fraction, 0.0, 1.0) * _length(pose_name), true)
	_player.advance(0.0)


func _length(clip: StringName) -> float:
	return _player.get_animation(clip).length


func _transition(clip: StringName, blend: float) -> void:
	if _player == null or pose_name == clip:
		return
	if clip not in [OLLIE, AIR] and clip not in FLIPS:
		_ollie_launch_speed = 0.0
	pose_name = clip
	elapsed = 0.0
	_player.play(clip, blend)
