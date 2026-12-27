class_name BridgeTrial
extends RefCounted
## Local experiment. The two presentations share this exact input and landing rule.
## Ground steering and rail catch are assisted. All movement goes through PlayerSim.

const COURSE := "res://levels/lab/bridge.ssk"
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
var exit_pop := false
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
			end = rail.x_max


func step(sim: PlayerSim, held: bool, release: bool, trick := TrickRun.NONE, spin := 0) -> void:
	if finished or (not started and not held):
		return
	started = true
	var state := sim.state
	var pop := release and state.has_support()
	var on_curb := state.is_grinding() and state.grind_rail_id == curb_id
	var from_rail := state.is_grinding() and state.grind_rail_id == rail_id
	if pop and not caught:
		takeoff = state.position.x
	var beyond := state.position.x >= edge and not state.is_grinding()
	sim.set_input(Vector2.RIGHT, false, false, held and state.has_support(), pop,
			spin < 0, spin > 0, true, false, 0.0, trick if pop else TrickRun.NONE)
	sim.tick()
	if pop and from_rail and state.is_airborne():
		exit_pop = true
	if state.is_grinding() and state.grind_rail_id == rail_id:
		caught = true
	if not caught and takeoff >= 0 and takeoff < edge - WINDOW and not on_curb:
		early = true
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
	var passed_rail := false
	var passed_curb := false
	for part in parts:
		if part == "Slappy":
			passed_curb = true
		elif TrickRun.GRIND_NAMES.has(part):
			passed_rail = true
		elif passed_curb and TrickRun.NAMES.find(part) > TrickRun.Kind.OLLIE:
			result |= FLIP_OUT if passed_rail else FLIP_IN
	return result
