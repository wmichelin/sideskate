class_name ParkGoals
extends RefCounted
## Session-only objectives. Saved records never feed back into the simulation.

const SUNSET := "Sunset Run"
const HARBOR := "Harbor Yard"
const LAVA := "Lava Loop"
const BOWLS := "Moonlit Bowls"
const HALFPIPE := "Dawn Halfpipe"
const MEDALS := ["Bronze", "Silver", "Gold"]
const TASKS := {
	HALFPIPE: ["Land a flip on a wall", "Land flips on both walls", "Land a flip with a 360° spin on a wall"],
	SUNSET: ["Land a kickflip", "Land a 360° spin", "Score 2,000 in one combo"],
	HARBOR: ["Grind a rail", "Grind all three rails", "Link two rails in one combo"],
	LAVA: ["Clear all three gaps", "Flip over each gap", "Clear all three in one clean pass"],
	BOWLS: ["Land a transfer", "Transfer across both spines", "After a transfer, land a flip with a 360°"],
}
const FIELDS := ["medals", "visited", "flipped", "clean_pass", "takeoff", "over_gap", "after_transfer"]

var medals := 0
var visited: Array = []
var flipped: Array = []
var clean_pass := 0
var takeoff := 0.0
var over_gap := ""
var after_transfer := false
var _gaps: Array[SupportPatch] = []


func _init(model: ParkModel) -> void:
	if model.name == LAVA:
		for patch: SupportPatch in model.patches.values():
			if patch.lethal:
				_gaps.append(patch)
		_gaps.sort_custom(func(a, b): return a.x_min < b.x_min)


func restore(data: Dictionary) -> bool:
	if not SimSnapshot.same_shape(data, SimSnapshot.fields(self, FIELDS)) or data.medals < 0 or data.medals > 7:
		return false
	for id in data.visited + data.flipped:
		if not id is String:
			return false
	SimSnapshot.restore_fields(self, data, FIELDS)
	return true


func observe(model: ParkModel, state: SimState, run: TrickRun, previous_x: float, launched: bool, held_landing := false) -> void:
	if state.falling or not state.alive:
		over_gap = ""
		clean_pass = 0
		after_transfer = false
		return
	if model.name == LAVA:
		_observe_gaps(state, run, previous_x, launched)
	elif run.award > 0 or held_landing:
		match model.name:
			HALFPIPE:
				if model.pipes.has(state.surface_id) and run.landed > TrickRun.Kind.OLLIE:
					if state.surface_id not in visited:
						visited.append(state.surface_id)
					_earn(0, true)
					_earn(1, visited.size() == 2)
					_earn(2, run.half_turns >= 2)
			SUNSET:
				_earn(0, TrickRun.NAMES[TrickRun.Kind.KICKFLIP] in run.parts)
				_earn(1, run.half_turns >= 2)
				_earn(2, run.award >= 2000)
			HARBOR:
				for id in run.rails:
					if id not in visited:
						visited.append(id)
					_earn(2, id != run.rails.front())
				_earn(0, not visited.is_empty())
				_earn(1, visited.size() == model.rails.size())
			BOWLS:
				for x in run.transfer_x:
					# Both destination lips of each spine share a half of the park.
					var side := "west" if x < model.width * 0.5 else "east"
					if side not in visited:
						visited.append(side)
				_earn(0, not visited.is_empty())
				_earn(1, visited.size() == 2)
				_earn(2, after_transfer and run.landed > TrickRun.Kind.OLLIE and run.half_turns >= 2)
				after_transfer = not run.transfer_x.is_empty()


func _observe_gaps(state: SimState, run: TrickRun, previous_x: float, launched: bool) -> void:
	var x := state.position.x
	if launched:
		takeoff = previous_x
		over_gap = ""
	if state.is_airborne():
		for gap in _gaps:
			if gap.contains_xz(x, state.position.y):
				over_gap = gap.id
		return
	if over_gap.is_empty():
		return
	for i in _gaps.size():
		var gap := _gaps[i]
		if gap.id != over_gap:
			continue
		var forward := takeoff <= gap.x_min and x >= gap.x_max
		if forward or (takeoff >= gap.x_max and x <= gap.x_min):
			if gap.id not in visited:
				visited.append(gap.id)
			if run.landed > TrickRun.Kind.OLLIE and (run.award > 0 or run.stance != TrickRun.Stance.RIDE) and gap.id not in flipped:
				flipped.append(gap.id)
			clean_pass = i + 1 if forward and (i == 0 or i == clean_pass) else 0
			_earn(0, visited.size() == _gaps.size())
			_earn(1, flipped.size() == _gaps.size())
			_earn(2, clean_pass == _gaps.size())
	over_gap = ""


func _earn(index: int, success: bool) -> void:
	if success:
		medals |= 1 << index
