class_name TrickRun
extends RefCounted
## Flip timing and scoring never change the trajectory or contact solver.

enum Stance { RIDE, REVERT, MANUAL }
enum Turn { NONE, PIVOT, FLAT_REVERT }
# Preserve the IDs used by earlier saves and recordings.
enum Grab { MELON, NOSEGRAB, INDY, SHIFTY_MUTE, ONE_FOOT_TAIL, TAILGRAB, CROSSBONE, METHOD, BENIHANA }
const GRAB_NAMES := ["Melon", "Nosegrab", "Indy", "Shifty mute", "One-foot tailgrab",
	"Tailgrab", "Crossbone", "Method", "Benihana"]
enum Kind { OLLIE, KICKFLIP, TRE_FLIP, DOUBLE_KICKFLIP, HEELFLIP, DOUBLE_HEELFLIP,
	LASER_FLIP, HARD_FLIP_360, INWARD_HEEL_360, FS_SHOVE, IMPOSSIBLE, BS_SHOVE, INWARD_HEEL, POP_SHUV, HARDFLIP }
const NAMES := ["Ollie", "Kickflip", "360 flip", "Double kickflip", "Heelflip",
	"Double heelflip", "Laser flip", "360 hardflip", "360 inward heel",
	"Frontside shove-it", "Impossible", "Backside shove-it", "Inward heel", "Pop shuv-it", "Hardflip"]
const POINTS := [50, 100, 250, 300, 100, 300, 250, 250, 250, 150, 300, 150, 200, 150, 200]
# All recorded swipe kinds, including keyboard flips.
const SWIPES := [Kind.KICKFLIP, Kind.TRE_FLIP, Kind.DOUBLE_KICKFLIP, Kind.HARD_FLIP_360,
	Kind.HEELFLIP, Kind.INWARD_HEEL_360, Kind.DOUBLE_HEELFLIP, Kind.LASER_FLIP,
	Kind.FS_SHOVE, Kind.IMPOSSIBLE, Kind.BS_SHOVE, Kind.INWARD_HEEL, Kind.POP_SHUV, Kind.HARDFLIP]
# Clockwise from the nose in board space. Keyboard numbers keep their original slots.
const TOUCH_FLIPS := [Kind.IMPOSSIBLE, Kind.INWARD_HEEL, Kind.HEELFLIP, Kind.LASER_FLIP,
	Kind.POP_SHUV, Kind.TRE_FLIP, Kind.KICKFLIP, Kind.HARDFLIP]
const AIR_GRABS := [Grab.NOSEGRAB, Grab.SHIFTY_MUTE, Grab.INDY, Grab.ONE_FOOT_TAIL,
	Grab.TAILGRAB, Grab.CROSSBONE, Grab.METHOD, Grab.BENIHANA]
const DIRECTIONS := ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
const SHORT_GRAB_TICKS := 12
const SWIPE_DURATION := 0.40
const MIN_SWIPE_AIR := 0.10
const NONE := -1
const MIN_SNAP_SPEED := 280.0
const MIN_FLIP_TIME := 0.29
const MIN_COMPOUND_TIME := 0.42
const CATCH := 0.70 # Rear shoe reaches the bolts at frame 42 of 60.
const GRIND_NAMES := ["Grind", "Nosegrind", "5-0", "Crook", "Overcrook", "Smith", "Feeble", "Boardslide"]
const GRIND_PER_METRE := 100
const SPINE_POINTS := 250
const ACID_POINTS := 200
const COMBO_DEFAULTS := {
	"parts": [], "base": 0, "rails": [], "grind_distance": 0.0,
	"transfer_x": [], "best_combo": 0, "stance": Stance.RIDE, "nose_manual": false, "turn": Turn.NONE,
	"grab": NONE, "last_grab": NONE, "grab_ticks": 0, "pending_grab": NONE, "grab_remaining": 0,
}
const FIELDS := ["active", "launch_speed", "flip_speed", "progress", "score",
	"landed", "half_turns", "award", "too_late", "chain", "queued"] + ["parts", "base", "rails", "grind_distance", "transfer_x", "best_combo", "stance", "nose_manual", "turn",
	"grab", "last_grab", "grab_ticks", "pending_grab", "grab_remaining"]

var stance := Stance.RIDE
var nose_manual := false
var turn := Turn.NONE
var active := NONE
var launch_speed := 0.0
var flip_speed := 0.0
var progress := 0.0
var score := 0
var landed := NONE
var half_turns := 0
var award := 0
var too_late := false
var chain: Array = []
var queued := NONE
var grab := NONE
var last_grab := NONE
var grab_ticks := 0
var pending_grab := NONE
var grab_remaining := 0


# Completed elements stay provisional until solid ground. During the award
# tick the HUD and park goals can still read the entire landed line.
var parts: Array = []
var base := 0
var rails: Array = []
var grind_distance := 0.0
var transfer_x: Array = []
var best_combo := 0


func _clear_combo() -> void:
	parts.clear()
	base = 0
	rails.clear()
	grind_distance = 0.0
	transfer_x.clear()


func is_reverting() -> bool:
	return stance == Stance.REVERT or turn == Turn.FLAT_REVERT


func manual_name() -> String:
	return "Nose Manual" if nose_manual else "Manual"


func cancel() -> void:
	nose_manual = false
	turn = Turn.NONE
	stance = Stance.RIDE
	_clear_combo()
	_reset_air()


static func sector(axis: Vector2) -> int:
	if axis.length_squared() < 0.55 * 0.55:
		return NONE
	return posmod(roundi(Vector2.UP.angle_to(axis) / (TAU / 8.0)), 8)


## The nose points up in rear view throughout a carve, including across X = 0.
static func _nose(left: bool, rear: bool) -> int:
	return 0 if rear else (6 if left else 2)


static func board_sector(screen: int, mirrored := false, left := false, rear := false) -> int:
	if screen == NONE:
		return NONE
	var local := screen - _nose(left, rear)
	return posmod(-local if mirrored else local, 8)


static func screen_sector(local: int, mirrored := false, left := false, rear := false) -> int:
	return posmod(_nose(left, rear) + (-local if mirrored else local), 8)


static func direction(local: int, mirrored := false, left := false, rear := false) -> String:
	return DIRECTIONS[screen_sector(local, mirrored, left, rear)]


func hold_grab(kind: int) -> void:
	# Store a short flick even when it arrives before the board is caught.
	# This pose timer never holds Ollie or forces a manual on touchdown.
	if kind != NONE:
		pending_grab = kind
	if active > Kind.OLLIE and progress < CATCH:
		grab = NONE
		return
	if pending_grab != NONE:
		if grab != pending_grab:
			grab_remaining = SHORT_GRAB_TICKS
		grab = pending_grab
		pending_grab = NONE
	elif grab_remaining <= 0:
		grab = NONE
	if grab != NONE:
		grab_remaining = maxi(0, grab_remaining - 1)
		last_grab = grab
		grab_ticks += 1


func _reset_air() -> void:
	pending_grab = NONE
	grab_remaining = 0
	grab = NONE
	last_grab = NONE
	grab_ticks = 0
	chain.clear()
	queued = NONE
	active = NONE
	launch_speed = 0.0
	flip_speed = 0.0
	progress = 0.0
	award = 0
	too_late = false


func observe(state: SimState, popped: bool, contact_yaw: float, flip: bool, flip_direction: float,
		plan: ManeuverPlan = null, swipe := NONE, query: SurfaceQuery = null,
		rail_id := "", distance := 0.0, landing_stance := Stance.RIDE,
		land_on_nose := false, start_turn := Turn.NONE, flip_duration := SWIPE_DURATION) -> void:
	if award > 0:
		_clear_combo()
	award = 0
	too_late = false
	if state.falling or not state.alive or state.surface_id == "__void_floor__":
		cancel()
		return
	if distance > 0.0:
		if grind_distance == 0.0:
			parts.append("Grind")
			rails.append(rail_id)
		# One rail contributes one move even when changing trucks.
		if state.is_grinding():
			var rail: RailSurface = query.model.rails.get(rail_id) if query != null else null
			parts[-1] = "Slappy" if rail != null and rail.curb and state.grind_kind == SimState.Grind.FIFTY_FIFTY else GRIND_NAMES[state.grind_kind]
		# Round cumulative travel, never individual physics steps.
		var before := floori(grind_distance * GRIND_PER_METRE / 100.0)
		grind_distance += distance
		base += floori(grind_distance * GRIND_PER_METRE / 100.0) - before
	if not state.is_grinding():
		grind_distance = 0.0
	if plan != null and plan.kind == ManeuverPlan.Kind.TRANSFER and plan.progress >= 1.0:
		var acid := plan.start_velocity.z < 0.0
		parts.append("Acid" if acid else "Spine")
		base += ACID_POINTS if acid else SPINE_POINTS
		transfer_x.append(plan.land_x)
	var previous := stance
	stance = landing_stance
	if stance == Stance.RIDE:
		nose_manual = false
	elif previous == Stance.RIDE:
		nose_manual = land_on_nose
	if start_turn != Turn.NONE:
		turn = start_turn
	if turn != Turn.NONE:
		if not state.is_grounded() or (turn == Turn.PIVOT and stance != Stance.MANUAL):
			turn = Turn.NONE
		elif state.spin_settling or state.spin_pending_rebase:
			return
		else:
			# Credit one completed half-turn. The axle stays planted through
			# the rebase, so the new balance is relative to the other end.
			if turn == Turn.PIVOT:
				nose_manual = not nose_manual
				parts.append("Pivot to " + manual_name())
			else:
				parts.append("Revert")
				base += 100
				# The grounded half-turn is already counted by Revert.
				contact_yaw = 0.0
			turn = Turn.NONE
	if stance != Stance.RIDE:
		if previous == Stance.RIDE:
			_land(state, contact_yaw)
			parts.append("Revert" if stance == Stance.REVERT else manual_name())
		elif stance == Stance.REVERT and not state.spin_settling:
			stance = Stance.MANUAL
			parts.append(manual_name())
		return
	if state.is_wallriding() and state.wall_time == 0.0:
		_land(state, contact_yaw)
		parts.append("Wallride")
		base += 150
		return
	if not state.is_airborne():
		if launch_speed > 0.0 or last_grab != NONE or (state.is_grounded() and not parts.is_empty()):
			# A cancelled hold on the ground banks the existing line once.
			_land(state, contact_yaw if previous == Stance.RIDE else 0.0)
		return
	var speed := state.velocity.z
	if popped and (speed >= MIN_SNAP_SPEED or (swipe != NONE and speed > 0.0)):
		launch_speed = speed
		active = Kind.OLLIE
	elif state.is_hanging() or state.quarter_speed > 0.0 or (plan != null and plan.kind == ManeuverPlan.Kind.FLY_OUT):
		# A natural pipe launch opens the flip window without awarding an ollie.
		# Keep the same arc when an air-out continues into a fly-out.
		launch_speed = maxf(launch_speed, speed)
	if swipe != NONE:
		# A ramp peak or ride-off has no ollie or pipe launch stamp.
		if launch_speed == 0.0:
			var impact := _impact_speed(state, query)
			if _has_time(speed, impact):
				launch_speed = impact
		if queued == NONE:
			queued = swipe
	elif flip and launch_speed > 0.0 and active in [NONE, Kind.OLLIE]:
		_try_flip(speed, flip_direction)
	# Keep a fast second swipe until the shoes catch the current rotation.
	if queued != NONE and (active <= Kind.OLLIE or progress >= CATCH):
		if launch_speed > 0.0 and (popped or _has_time(speed, launch_speed)):
			if chain.is_empty() and active > Kind.OLLIE:
				chain.append(active)
			active = queued
			chain.append(active)
			flip_speed = speed
			progress = 0.0
		else:
			too_late = true
		queued = NONE
	if active == NONE:
		return
	var arc := clampf(0.5 * (1.0 - speed / launch_speed), 0.0, 1.0)
	if active == Kind.OLLIE:
		progress = arc
	else:
		# Join the flick after the nose has risen. Retain the rear-foot catch
		# even when the player requests the flip close to the apex.
		var start := minf(0.18, 0.5 * (1.0 - flip_speed / launch_speed))
		if chain.size() > 1:
			# Start from a level catch so the nose rises into the next flick.
			start = 0.0
		var remaining := clampf((speed + launch_speed) / (flip_speed + launch_speed), 0.0, 1.0)
		# A swipe gets its own flick and catch within the jump. Keep the
		# authored full-arc timing for existing keyboard and stick recordings.
		if not chain.is_empty() and SimTolerances.GRAVITY != 0.0:
			var span := minf(flip_speed + launch_speed, flip_duration * absf(SimTolerances.GRAVITY))
			remaining = clampf(1.0 - (flip_speed - speed) / span, 0.0, 1.0)
		# Releasing a stored ollie charge after the flick can add height.
		# Keep the board moving through a single rotation.
		progress = maxf(progress, lerpf(1.0, start, remaining))


func can_swipe(state: SimState, query: SurfaceQuery) -> bool:
	if not state.is_airborne() or state.falling or not state.alive:
		return false
	var impact := launch_speed if launch_speed > 0.0 else _impact_speed(state, query)
	return _has_time(state.velocity.z, impact)


static func _has_time(speed: float, impact: float) -> bool:
	return impact > 0.0 and speed + impact > absf(SimTolerances.GRAVITY) * MIN_SWIPE_AIR


static func _impact_speed(state: SimState, query: SurfaceQuery) -> float:
	# Estimate only. The contact solver still decides where the rider lands.
	var p := state.position
	var support := query.top_support(p.x, p.y, p.z) if query != null else {}
	var drop := maxf(0.0, p.z - float(support.get("height", p.z)))
	return sqrt(state.velocity.z ** 2 + 2.0 * absf(SimTolerances.GRAVITY) * drop)


func can_flip(speed: float, compound := false) -> bool:
	# Estimate time back to takeoff height. Higher terrain can interrupt
	# the trick early, in which case the catch gate still applies.
	var required := MIN_COMPOUND_TIME if compound else MIN_FLIP_TIME
	return (active in [NONE, Kind.OLLIE] and launch_speed >= MIN_SNAP_SPEED
			and speed + launch_speed > absf(SimTolerances.GRAVITY) * required)


func _try_flip(speed: float, flip_direction: float) -> void:
	var compound := absf(flip_direction) > 0.5
	if not can_flip(speed, compound):
		too_late = true
		return
	flip_speed = speed
	progress = 0.0
	active = Kind.KICKFLIP
	if compound:
		active = Kind.TRE_FLIP if flip_direction > 0 else Kind.DOUBLE_KICKFLIP


func combo(yaw := 0.0) -> Dictionary:
	var names := parts.duplicate()
	var points := base
	if chain.is_empty() and active != NONE:
		names.append(NAMES[active])
		points += POINTS[active]
	for kind in chain:
		names.append(NAMES[kind])
		points += POINTS[kind]
	if last_grab != NONE:
		names.append(GRAB_NAMES[last_grab])
		points += 100 + grab_ticks * 3
	var turns := roundi(absf(yaw) / PI)
	if turns > 0 and not names.is_empty():
		names.append("%d°" % (turns * 180))
		points += 100 * turns
	# A plain pop keeps its original value but never pads the multiplier.
	var multiplier := maxi(1, names.size() - names.count(NAMES[Kind.OLLIE]))
	return {"names": names, "points": points, "multiplier": multiplier, "total": points * multiplier}


func _land(state: SimState, contact_yaw: float) -> void:
	if state.is_grinding() and grab != NONE:
		# A held approach angle belongs to the rail at contact.
		last_grab = NONE
	if active != NONE and progress < CATCH and (active != Kind.OLLIE or last_grab == NONE):
		_reset_air()
		contact_yaw = 0.0
	if state.grind_kind == SimState.Grind.BOARDSLIDE:
		# The last quarter-turn positions the board and earns no extra 180.
		contact_yaw = floorf(absf(contact_yaw) / PI) * PI
	var line := combo(contact_yaw)
	parts = line.names
	base = line.points
	if state.is_grounded():
		landed = active
		half_turns = roundi(absf(contact_yaw) / PI)
	_reset_air()
	if state.is_grounded() and stance == Stance.RIDE:
		award = line.total
		if award == 0:
			_clear_combo()
		score += award
		best_combo = maxi(best_combo, award)


func restore(data: Dictionary) -> bool:
	if data.pending_grab != NONE and data.pending_grab not in Grab.values():
		return false
	if data.grab_remaining < 0 or data.grab_remaining >= SHORT_GRAB_TICKS:
		return false
	if data.grab_ticks < 0 or data.grab not in [NONE, data.last_grab] or (data.last_grab != NONE and data.last_grab not in Grab.values()):
		return false
	if data.stance not in Stance.values() or data.turn not in Turn.values():
		return false
	for item in data.parts + data.rails:
		if not item is String:
			return false
	for x in data.transfer_x:
		if not x is float:
			return false
	if data.base < 0 or data.grind_distance < 0 or data.best_combo < 0 or data.best_combo > data.score:
		return false
	if data.score < 0 or data.launch_speed < 0 or data.progress < 0 or data.progress > 1:
		return false
	for kind in [data.active, data.landed]:
		if kind < NONE or kind >= NAMES.size():
			return false
	for kind in data.chain:
		if not kind is int or kind not in SWIPES:
			return false
	if data.queued != NONE and data.queued not in SWIPES:
		return false
	if not data.chain.is_empty() and data.chain.back() != data.active:
		return false
	if data.active != NONE and (data.launch_speed <= 0.0 or data.flip_speed <= -data.launch_speed):
		return false
	SimSnapshot.restore_fields(self, data, FIELDS)
	return true
