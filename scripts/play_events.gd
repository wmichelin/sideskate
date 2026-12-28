class_name PlayEvents
extends RefCounted
## Reduce game outcomes to a small vocabulary. No identifiers, scores, input
## samples, park names or replay data enter the event queue.

signal event(label: String, seconds: int)

const QUICK := {
	BridgeTrial.COURSE: "BridgeRun",
	BridgeTrial.SPLIT: "NeonSplit",
	BridgeTrial.RELAY: "PierRelay",
}
const TUTORIAL := {
	SchoolMissions.ROLL: "RollBrake",
	SchoolMissions.OLLIE: "Ollie",
	SchoolMissions.FLIP: "Flip",
}
const DAILY := ["DailySpot", "DailyRival", "DailyPractice"]

var _enabled := false
var _mode := ""
var _suspended := ""
var _result := ""
var _finished_at := 0
var _first_run := -1
var _landed := false


func set_session(active: bool) -> void:
	_enabled = active
	_mode = _suspended if active else ""
	_suspended = ""
	_result = ""
	_first_run = -1 if _mode.is_empty() else Time.get_ticks_msec()
	_landed = false


# A backgrounded park resumes in place. Keep the unfinished mode only, so
# its later milestones can count without a duplicate start or a stale retry.
func suspend() -> void:
	var unfinished := _mode if _result.is_empty() else ""
	set_session(false)
	_suspended = unfinished


func start(mode: String, now: int = Time.get_ticks_msec()) -> void:
	if not _enabled:
		return
	# Count a retry when the next attempt actually starts. The Daily Spot
	# target can change between attempts. Attribute it to the prior result.
	if not _result.is_empty() and mode != "Duel" and (_mode == mode or (_mode in DAILY and mode in DAILY)):
		var delay := "Within10s" if now - _finished_at <= 10000 else "Later"
		event.emit("Run:Retry:%s:%s:%s" % [_mode, _result, delay], -1)
	if _first_run < 0:
		_first_run = now
	_mode = mode
	_result = ""
	event.emit("Run:Start:" + mode, -1)


func start_quick(course: String, line: bool, duel: bool) -> void:
	if _enabled and QUICK.has(course):
		start("Duel" if duel else QUICK[course] + ("Line" if line else ""))


func start_daily(practice: bool, against_rival: bool) -> void:
	start("DailyRival" if against_rival else ("DailyPractice" if practice else "DailySpot"))


func landed(now: int = Time.get_ticks_msec()) -> void:
	if _landed or _mode.is_empty() or not _result.is_empty():
		return
	_landed = true
	event.emit("FirstTrick:" + _mode, maxi(0, int((now - _first_run) / 1000.0)))


func finish(score: int, previous: int, rival := 0, now: int = Time.get_ticks_msec()) -> void:
	if _mode.is_empty() or not _result.is_empty():
		return
	if score <= 0:
		_result = "Miss"
	elif _mode == "Duel":
		_result = "Scored"
	elif _mode.ends_with("Line") or _mode == "Tutorial":
		_result = "Clear"
	elif _mode == "DailyRival" and rival > 0 and score > rival:
		_result = "Beat"
	elif previous <= 0:
		_result = "First"
	elif score == previous:
		_result = "Tie"
	else:
		_result = "Best" if score > previous else "Scored"
	_finished_at = now
	event.emit("Run:Finish:%s:%s" % [_mode, _result], -1)


func start_spots(basics_complete: bool) -> void:
	if _mode.is_empty():
		start("Lessons" if basics_complete else "Tutorial")


func cleared_spot(id: int, basics_complete: bool) -> void:
	match id:
		SkateLesson.BRAKE: tutorial(SchoolMissions.ROLL, basics_complete)
		SkateLesson.OLLIE: tutorial(SchoolMissions.OLLIE, basics_complete)
		SkateLesson.FLIP: tutorial(SchoolMissions.FLIP, basics_complete)
		SkateLesson.CARVE: tutorial(0, basics_complete)


func tutorial(earned: int, complete: bool) -> void:
	if _mode != "Tutorial" or not _result.is_empty() or (not complete and not (earned & SchoolMissions.TUTORIAL)):
		return
	for bit in TUTORIAL:
		if earned & bit:
			event.emit("Tutorial:" + TUTORIAL[bit], -1)
	if complete:
		event.emit("Tutorial:Complete", -1)
		finish(1, 0)


func board(previous: int, saved: int) -> void:
	if _enabled and previous != saved and saved >= 0 and saved < BoardGraphics.NAMES.size():
		event.emit("Board:" + BoardGraphics.NAMES[saved].replace(" ", ""), -1)


# Preserve a finished result during a same-course reset. A return to the
# menu, a different course or a session boundary breaks the retry chain.
func reset() -> void:
	_suspended = ""
	if not _mode.is_empty() and _result.is_empty():
		event.emit("Run:Reset:" + _mode, -1)
		_mode = ""


func leave() -> void:
	_suspended = ""
	if not _mode.is_empty() and _result.is_empty():
		event.emit("Run:Leave:" + _mode, -1)
	_mode = ""
	_result = ""
