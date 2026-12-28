class_name ParkGoals
extends RefCounted
## Session-only objectives. Saved records never feed back into the simulation.

const SUNSET := "Sunset Run"
const HARBOR := "Harbor Yard"
const LAVA := "Lava Loop"
const BOWLS := "Moonlit Bowls"
const HALFPIPE := "Dawn Halfpipe"
const ALLEY := "Endless Alley"
const YARD := "School Yard"
const MALL := "Shopping Mall"
const PARK := "Skate Park"
const MEXICO := "Mexico"
const NYC := "New York"
const TURNTABLE := "Turntable"
const MEDALS := ["Bronze", "Silver", "Gold"]
const TASKS := {
	TURNTABLE: ["Link a grind and a manual", "Grind a diagonal bar or curb", "Link grinds in different directions"],
	ALLEY: ["Grind the curb", "Land a wallride", "Link the curb and wall in one combo"],
	YARD: ["Land a heelflip", "Grind two different obstacles", "Flip out of a grind"],
	MALL: ["Grind a curb", "Land a boardslide", "Link two obstacles in a combo"],
	PARK: ["Land a grab", "Transfer a spine", "Link a grab and 360° spin"],
	MEXICO: ["Land a 180° spin", "Link a flip and grab", "Bank a 2,500 point combo"],
	NYC: ["Grind a raised rail", "Grind three different rails", "Link three rails in one combo"],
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
			TURNTABLE:
				_earn(0, not run.rails.is_empty() and ("Manual" in run.parts or "Nose Manual" in run.parts))
				var first := Vector2.ZERO
				for id in run.rails:
					var rail: RailSurface = model.rails[id]
					_earn(1, rail.axis.x != 0.0 and rail.axis.y != 0.0)
					if first == Vector2.ZERO:
						first = rail.axis
					_earn(2, absf(first.cross(rail.axis)) > 0.1)
			ALLEY:
				_earn(0, not run.rails.is_empty())
				_earn(1, "Wallride" in run.parts)
				_earn(2, not run.rails.is_empty() and "Wallride" in run.parts)
			YARD, MALL, NYC:
				var distinct := {}
				var curb := false
				for id in run.rails:
					if model.rails[id].curb:
						curb = true
						if model.name == NYC:
							continue
					distinct[id] = true
					if id not in visited:
						visited.append(id)
				if model.name == YARD:
					_earn(0, "Heelflip" in run.parts)
					_earn(1, visited.size() >= 2)
					_earn(2, not run.rails.is_empty() and run.landed > TrickRun.Kind.OLLIE)
				elif model.name == MALL:
					_earn(0, curb)
					_earn(1, "Boardslide" in run.parts)
					_earn(2, distinct.size() >= 2)
				else:
					_earn(0, not visited.is_empty())
					_earn(1, visited.size() >= 3)
					_earn(2, distinct.size() >= 3)
			PARK, MEXICO:
				var grabbed := run.parts.any(func(part): return part in TrickRun.GRAB_NAMES)
				if model.name == PARK:
					_earn(0, grabbed)
					_earn(1, "Spine" in run.parts)
					_earn(2, grabbed and run.half_turns >= 2)
				else:
					_earn(0, run.half_turns >= 1)
					_earn(1, grabbed and run.parts.any(func(part): return TrickRun.NAMES.find(part) in TrickRun.SWIPES))
					_earn(2, run.award >= 2500)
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
