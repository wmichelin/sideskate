class_name TrickRun
extends RefCounted
## One park session. Selection can change in flight, but the current trick is
## fixed on takeoff. Only a caught landing on a ride surface or rail scores.

enum Kind { KICKFLIP, TRE_FLIP, DOUBLE_KICKFLIP, OLLIE }
const NAMES := ["Kickflip", "Tre flip", "Double kickflip", "Ollie"]
const POINTS := [100, 250, 300, 50]
const NONE := -1
const MIN_SNAP_SPEED := 280.0
const MIN_COMPOUND_SPEED := 500.0
const CATCH := 0.70 # Rear shoe reaches the bolts at frame 42 of 60.
const FIELDS := ["selected", "active", "launch_speed", "progress", "score",
	"landed", "half_turns", "award"]

var selected := Kind.KICKFLIP
var active := NONE
var launch_speed := 0.0
var progress := 0.0
var score := 0
var landed := NONE
var half_turns := 0
var award := 0


func cycle() -> void:
	selected = (selected + 1) % NAMES.size()


func cancel() -> void:
	active = NONE
	launch_speed = 0.0
	progress = 0.0
	award = 0


func observe(state: SimState, popped: bool, contact_yaw: float) -> void:
	award = 0
	if state.falling or not state.alive or state.is_hanging() or state.has_maneuver():
		cancel()
		return
	if popped and state.is_airborne() and state.velocity.z >= MIN_SNAP_SPEED:
		launch_speed = state.velocity.z
		active = selected
		if launch_speed < MIN_COMPOUND_SPEED and active in [Kind.TRE_FLIP, Kind.DOUBLE_KICKFLIP]:
			active = Kind.KICKFLIP
	if active == NONE:
		return
	if state.is_airborne():
		progress = clampf(0.5 * (1.0 - state.velocity.z / launch_speed), 0.0, 1.0)
		return
	var caught := progress >= CATCH and state.surface_id != "__void_floor__"
	var trick := active
	cancel()
	if caught:
		landed = trick
		half_turns = roundi(absf(contact_yaw) / PI)
		award = POINTS[trick] + 100 * half_turns
		score += award


func restore(data: Dictionary) -> bool:
	if data.selected < 0 or data.selected >= NAMES.size() or data.score < 0 \
			or data.launch_speed < 0 or data.progress < 0 or data.progress > 1:
		return false
	for kind in [data.active, data.landed]:
		if kind < NONE or kind >= NAMES.size():
			return false
	if data.active != NONE and data.launch_speed < MIN_SNAP_SPEED:
		return false
	SimSnapshot.restore_fields(self, data, FIELDS)
	return true
