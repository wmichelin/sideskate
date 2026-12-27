class_name DailyChase
extends RefCounted
## Read-only view of one attempt. The record may improve mid-run, so keep the
## original target until the player retries. Nothing here enters a replay.

var rival: Dictionary = {}
var before: int
var target: int
var live := 0
var can_land := false
var _medals: Array
var _lost := 0
var _miss := ""
var _parts: Array = []


func _init(best: int, medals: Array, opponent: Dictionary = {}) -> void:
	before = best
	_medals = medals
	target = best if best > 0 else medals[0]
	if best > 0 and opponent.get("score", 0) >= best:
		rival = opponent
		target = opponent.score


## The service exposes only the top ten. Offer an actual higher score and
## never infer a player's rank or promise a placement for beating it.
static func next_rival(rows: Array, record: int) -> Dictionary:
	if record <= 0:
		return {}
	var next := {}
	for row: Dictionary in rows:
		if row.score > record and (next.is_empty() or row.score < next.score):
			next = row
	return next


func medal(score: int) -> int:
	for i in [2, 1, 0]:
		if score >= _medals[i]:
			return i
	return -1


func gap(score: int) -> int:
	# A medal counts at its threshold. Tying a record doesn't beat it.
	return maxi(0, target + int(before > 0) - score)


func observe(sim: PlayerSim, expired: bool) -> void:
	var state := sim.state
	var run := sim.tricks
	can_land = false
	if state.falling or not state.alive:
		# The simulation has already cancelled the line on this tick.
		_missed("%d before the fall. Land a shorter line first.")
		live = 0
		return
	if run.award > 0:
		if run.award == run.best_combo:
			_parts = run.parts.duplicate()
		live = 0
		return
	if run.active == TrickRun.NONE and run.last_grab == TrickRun.NONE and run.parts.is_empty():
		live = 0
		return
	# An interrupted flip scores nothing. Wait for the catch before
	# promising a target, even if the trick preview already shows points.
	if run.active == TrickRun.NONE or run.progress >= TrickRun.CATCH:
		live = run.combo(state.spin_yaw if state.is_airborne() else 0.0).total
		can_land = live > run.best_combo and gap(live) == 0
	if expired:
		if run.stance == TrickRun.Stance.MANUAL:
			_missed("Time ran out with %d in a manual. Jump out sooner.")
		elif state.is_grinding():
			_missed("Time ran out mid-grind at %d. Jump off sooner.")
		else:
			_missed("Time ran out with %d in play. Land a little sooner.")


func _missed(reason: String) -> void:
	if live > _lost:
		_lost = live
		_miss = reason


func status(best: int) -> String:
	if can_land:
		if not rival.is_empty() and best <= target:
			return "LAND TO PASS"
		if before == 0 and medal(live) > medal(best):
			return "LAND FOR " + ParkGoals.MEDALS[medal(live)].to_upper()
		return "LAND FOR A RECORD"
	if best == 0:
		return "LAND ONE COMBO"
	if gap(best) > 0:
		return "%d SHORT" % gap(best)
	if not rival.is_empty():
		return "%d AHEAD" % (best - target)
	return "+%d VS BEST" % (best - before) if before else "TARGET HIT"


func result(best: int) -> String:
	var stats := PackedStringArray()
	if not rival.is_empty():
		if gap(best) == 0:
			stats.append("Beat %s by %d" % [rival.name, best - target])
		else:
			stats.append("%d to beat %s" % [gap(best), rival.name])
	elif before:
		if gap(best) == 0:
			stats.append("+%d over your best" % (best - before))
		elif best == before:
			stats.append("Tied your best")
		else:
			stats.append("%d to beat %d" % [gap(best), before])
	var next := medal(best) + 1
	if next < _medals.size():
		stats.append("%d more for %s" % [_medals[next] - best, ParkGoals.MEDALS[next]])
	return "     /     ".join(stats)


func tip(best: int, mobile: bool, pad: bool, route: String) -> String:
	if _lost > best:
		return _miss % _lost
	if best == 0:
		if mobile:
			return "Hold on the right, swipe up and lift to flip."
		return "Flick the right stick to flip and land." if pad else "Press F to kickflip and land."
	if not _parts.any(func(part: String): return part in TrickRun.GRAB_NAMES):
		if mobile:
			return "Swipe again in the air to add a grab. Lift before landing."
		return "Flick the right stick in the air to add a grab." if pad else "Tap 1 in the air to add a grab."
	if not _parts.any(func(part: String): return part.ends_with("°")):
		if mobile:
			return "Drag left or right with your left thumb in the air to spin."
		return "Hold a shoulder button in the air to spin." if pad else "Hold Q or E in the air to spin."
	return route
