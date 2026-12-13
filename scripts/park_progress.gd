class_name ParkProgress
extends RefCounted
## One local profile. Keep deterministic replays independent of record history.

var _records := ConfigFile.new()
var _path: String


func _init(path: String) -> void:
	_path = path
	if not path.is_empty() and FileAccess.file_exists(path) and _records.load(path) != OK:
		push_warning("Could not load park records. Leaving the existing file untouched.")
		_path = ""


func record(park: String) -> Dictionary:
	return {
		"medals": int(_records.get_value(park, "medals", 0)) & 7,
		"score": int(_records.get_value(park, "score", 0)),
		"combo": int(_records.get_value(park, "combo", 0)),
	}


func update(park: String, goals: ParkGoals, run: TrickRun) -> int:
	var old := record(park)
	var earned: int = goals.medals & ~old.medals
	if earned == 0 and run.score <= old.score and run.best_combo <= old.combo:
		return 0
	_records.set_value(park, "medals", old.medals | goals.medals)
	_records.set_value(park, "score", maxi(old.score, run.score))
	_records.set_value(park, "combo", maxi(old.combo, run.best_combo))
	if not _path.is_empty() and _records.save(_path) != OK:
		push_warning("Could not save park records on this device.")
	return earned
