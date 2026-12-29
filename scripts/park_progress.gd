class_name ParkProgress
extends RefCounted
## One local profile. Keep deterministic replays independent of record history.

const BRIDGE_TARGET := 5000
const RELAY_TARGET := 20000

var _records: ConfigFile
var save_failed := false
var _path: String
var completed := 0
var spots := 0
var thumbs_seen := false
var grabs := 0
var pinned := 0
var _legacy_access := false


func learn_thumbs() -> void:
	if thumbs_seen:
		return
	thumbs_seen = true
	_records.set_value(SchoolMissions.PARK, "thumbs_v1", 1)
	_save()


func learn_spot(id: int) -> bool:
	if id < 0 or id >= SkateLesson.NAMES.size() or spots & (1 << id):
		return false
	spots |= 1 << id
	_records.set_value(SchoolMissions.PARK, "spots_v1", spots)
	_save()
	return true


func knows_basics() -> bool:
	var intro := (1 << (SkateLesson.FLIP + 1)) - 1
	return spots & intro == intro


func next_spot() -> int:
	for i in SkateLesson.NAMES.size():
		if not spots & (1 << i):
			return i
	return 0


func tutorial_complete() -> bool:
	return (completed & SchoolMissions.TUTORIAL) == SchoolMissions.TUTORIAL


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
	_records = ProfileFile.read(path)
	if _records == null:
		push_warning("Could not load park records. Leaving the existing file untouched.")
		save_failed = true
		_records = ConfigFile.new()
	thumbs_seen = _number(SchoolMissions.PARK, "thumbs_v1") == 1
	spots = _number(SchoolMissions.PARK, "spots_v1") & ((1 << SkateLesson.NAMES.size()) - 1)
	var saved := _number(SchoolMissions.PARK, "missions_v1")
	var legacy: Variant = _records.get_value(SchoolMissions.PARK, "legacy_access", false)
	_legacy_access = (saved & SchoolMissions.LEGACY_BASICS) == SchoolMissions.LEGACY_BASICS \
			or (legacy is bool and legacy)
	for id in SchoolMissions.NAMES:
		completed |= saved & id
	grabs = _number(SchoolMissions.PARK, "grabs") & SchoolMissions.ALL_GRABS


func _number(section: String, key: String) -> int:
	var value: Variant = _records.get_value(section, key, 0)
	return value if value is int and value >= 0 else 0


func record(park: String) -> Dictionary:
	return {
		"medals": _number(park, "medals") & 7,
		"score": _number(park, "score"),
		"combo": _number(park, "combo"),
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
	return _number(park, "trick_match")


func finish_match(park: String, count: int) -> bool:
	if count <= match_best(park):
		return false
	_records.set_value(park, "trick_match", count)
	_save()
	return true


func bridge_record(course := BridgeTrial.COURSE) -> Dictionary:
	return {
		"best": _number(course, "best"),
		"marks": _number(course, "marks") & BridgeTrial.ALL,
	}


func split_best(street: bool) -> int:
	return _number(BridgeTrial.SPLIT, "street" if street else "rails")


## Use the saved records directly so existing runs earn the same gear on upgrade.
func mastered(course: String) -> bool:
	var record := bridge_record(course)
	if record.marks == BridgeTrial.ALL:
		return true
	match course:
		BridgeTrial.COURSE:
			return record.best >= BRIDGE_TARGET
		BridgeTrial.SPLIT:
			return split_best(true) > 0 and split_best(false) > 0
		BridgeTrial.RELAY:
			return record.best >= RELAY_TARGET
	return false


## True on the first earned board only, even when replaying an earlier goal.
func finish_bridge(bank: int, marks: int, course := BridgeTrial.COURSE, route := 0) -> bool:
	var record := bridge_record(course)
	var best := maxi(record.best, bank)
	var earned: int = record.marks | (marks & BridgeTrial.ALL)
	var street := bool(route & BridgeTrial.STREET)
	var split := course == BridgeTrial.SPLIT and (route & (BridgeTrial.STREET | BridgeTrial.BOTH)) != 0
	var improved := split and bank > split_best(street)
	if best == record.best and earned == record.marks and not improved:
		return false
	var earned_before := mastered(course)
	if improved:
		_records.set_value(course, "street" if street else "rails", bank)
	_records.set_value(course, "best", best)
	_records.set_value(course, "marks", earned)
	_save()
	return not earned_before and mastered(course)


func _save() -> void:
	var was_failed := save_failed
	save_failed = ProfileFile.save(_path, _records) != OK
	if save_failed and not was_failed:
		push_warning("Could not save park records on this device.")
