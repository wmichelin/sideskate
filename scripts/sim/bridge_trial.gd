class_name BridgeTrial
extends RefCounted
## Bridge Run uses the same movement and landing rules for both goals.
## Ground steering and rail catch are assisted. All movement goes through PlayerSim.

const COURSE := "res://levels/bridge/bridge_run.ssk"
const LINK := 1
const FLIP_IN := 2
const FLIP_OUT := 4
const ALL := LINK | FLIP_IN | FLIP_OUT
# Full charge on this curb clears the gap when released in the last 2.5 m.
const WINDOW := 250.0

var start: float
var edge: float
var end: float
var curb_id := ""
var rail_id := ""
var takeoff := -1.0
var rail_start: float
var started := false
var caught := false
var finished := false
var bank := 0
var marks := 0
var names: Array = []
var early := false


func _init(model: ParkModel) -> void:
	start = model.spawn_x
	for rail: RailSurface in model.rails.values():
		if rail.curb:
			curb_id = rail.id
			edge = rail.x_max
		else:
			rail_id = rail.id
			rail_start = rail.x_min
			end = rail.x_max


func step(sim: PlayerSim, held: bool, release: bool, trick := TrickRun.NONE, spin := 0) -> void:
	if finished or (not started and not held):
		return
	started = true
	var state := sim.state
	var pop := release and state.has_support()
	if pop and not caught:
		takeoff = state.position.x
		early = takeoff < edge - WINDOW
	var beyond := state.position.x >= edge and not state.is_grinding()
	sim.set_input(Vector2.RIGHT, false, false, held and state.has_support(), pop,
			spin < 0, spin > 0, true, false, 0.0, trick if pop else TrickRun.NONE)
	sim.tick()
	if state.is_grinding():
		if state.grind_rail_id == rail_id:
			caught = true
		elif state.grind_rail_id == curb_id:
			# An early jump may land back on the curb. Offer the gap again.
			takeoff = -1.0
			early = false
	if sim.tricks.award > 0:
		bank = sim.tricks.award
		names = sim.tricks.parts.duplicate()
		if sim.tricks.rails.has(curb_id) and sim.tricks.rails.has(rail_id):
			marks = _measure(names)
		finished = true
	elif state.falling or not state.alive or state.tick >= 345 or (beyond and state.is_grounded() and not caught):
		finished = true


static func _measure(parts: Array) -> int:
	var result := LINK
	var flip := false
	var passed_rail := false
	for part in parts:
		if part == "Slappy":
			flip = false
		elif TrickRun.GRIND_NAMES.has(part):
			if not passed_rail and flip:
				result |= FLIP_IN
			passed_rail = true
			flip = false
		elif TrickRun.NAMES.find(part) > TrickRun.Kind.OLLIE:
			flip = true
	# A regrind is still part of the rail. Only the last exit counts.
	if flip and passed_rail:
		result |= FLIP_OUT
	return result
