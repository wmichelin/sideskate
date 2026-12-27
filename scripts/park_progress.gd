class_name ParkProgress
extends RefCounted
## One local profile. Keep deterministic replays independent of record history.

var _records := ConfigFile.new()
var _path: String
var completed := 0
var grabs := 0
var pinned := 0
var _legacy_access := false


func basics_complete() -> bool:
	return _legacy_access or (completed & SchoolMissions.BASICS) == SchoolMissions.BASICS


func spines_open() -> bool:
	return (completed & SchoolMissions.STREET) == SchoolMissions.STREET


func rails_open() -> bool:
	return spines_open() and (completed & SchoolMissions.AIR) == SchoolMissions.AIR


func grab_count() -> int:
	var total := 0
	for i in TrickRun.GRAB_NAMES.size():
		if grabs & (1 << i):
			total += 1
	return total


func complete(events: int, landed_grabs := 0) -> int:
	var open := SchoolMissions.available(completed)
	var earned := events & open & ~SchoolMissions.TRIO
	var previous := grabs
	if events & SchoolMissions.GRAB and open & (SchoolMissions.GRAB | SchoolMissions.TRIO):
		grabs |= landed_grabs & SchoolMissions.ALL_GRABS
		if grab_count() >= 3 and open & SchoolMissions.TRIO:
			earned |= SchoolMissions.TRIO
	if earned or previous != grabs:
		completed |= earned
		_records.set_value(SchoolMissions.PARK, "grabs", grabs)
		if earned & pinned:
			pinned = 0
		_records.set_value(SchoolMissions.PARK, "missions_v1", completed)
		if _legacy_access:
			_records.set_value(SchoolMissions.PARK, "legacy_access", true)
		_save()
	return earned


func _init(path: String) -> void:
	_path = path
	if not path.is_empty() and FileAccess.file_exists(path) and _records.load(path) != OK:
		push_warning("Could not load park records. Leaving the existing file untouched.")
		_path = ""
	var saved := int(_records.get_value(SchoolMissions.PARK, "missions_v1", 0))
	_legacy_access = (saved & SchoolMissions.LEGACY_BASICS) == SchoolMissions.LEGACY_BASICS \
			or _records.get_value(SchoolMissions.PARK, "legacy_access", false)
	for id in SchoolMissions.NAMES:
		completed |= saved & id
	grabs = int(_records.get_value(SchoolMissions.PARK, "grabs", 0)) & SchoolMissions.ALL_GRABS


func record(park: String) -> Dictionary:
	return {
		"medals": int(_records.get_value(park, "medals", 0)) & 7,
		"score": int(_records.get_value(park, "score", 0)),
		"combo": int(_records.get_value(park, "combo", 0)),
	}


func update(park: String, goals: ParkGoals, run: TrickRun) -> int:
	var old := record(park)
	var earned: int = (goals.medals & ~old.medals) if goals != null else 0
	if earned == 0 and run.score <= old.score and run.best_combo <= old.combo:
		return 0
	_records.set_value(park, "medals", old.medals | earned)
	_records.set_value(park, "score", maxi(old.score, run.score))
	_records.set_value(park, "combo", maxi(old.combo, run.best_combo))
	_save()
	return earned


func match_best(park: String) -> int:
	return int(_records.get_value(park, "trick_match", 0))


func finish_match(park: String, count: int) -> bool:
	if count <= match_best(park):
		return false
	_records.set_value(park, "trick_match", count)
	_save()
	return true


func bridge_record() -> Dictionary:
	return {
		"best": maxi(0, int(_records.get_value(BridgeTrial.COURSE, "best", 0))),
		"marks": int(_records.get_value(BridgeTrial.COURSE, "marks", 0)) & BridgeTrial.ALL,
	}


func finish_bridge(bank: int, marks: int) -> void:
	var record := bridge_record()
	var best := maxi(record.best, bank)
	var earned: int = record.marks | (marks & BridgeTrial.ALL)
	if best == record.best and earned == record.marks:
		return
	_records.set_value(BridgeTrial.COURSE, "best", best)
	_records.set_value(BridgeTrial.COURSE, "marks", earned)
	_save()


func _save() -> void:
	if not _path.is_empty() and _records.save(_path) != OK:
		push_warning("Could not save park records on this device.")
