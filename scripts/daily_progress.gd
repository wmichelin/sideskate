class_name DailyProgress
extends RefCounted
## Records stay outside simulation. Only today's first bank can extend a streak.
## Each date has its own replay file so improving a line never rewrites the archive.

const DECK_DAY := 1
const TEE_DAY := 3
const HAT_DAY := 7

var longest := 0
var last_day := -1
var _consecutive := 0
var _prefix: String
var _records := {}
var save_failed := false


func _init(prefix: String) -> void:
	_prefix = prefix
	if prefix.is_empty():
		return
	var file := ConfigFile.new()
	if file.load(prefix + "streak.cfg") != OK:
		return
	last_day = int(file.get_value("daily", "last", -1))
	_consecutive = maxi(0, int(file.get_value("daily", "current", 0)))
	longest = maxi(_consecutive, int(file.get_value("daily", "longest", 0)))


func streak(today: int) -> int:
	return _consecutive if last_day == today or last_day == today - 1 else 0


func record(day: int) -> Dictionary:
	if not _records.has(day):
		var file := ConfigFile.new()
		if not _prefix.is_empty():
			file.load(_prefix + str(day) + ".cfg")
		var score: Variant = file.get_value("line", "score", 0)
		var replay: Variant = file.get_value("line", "replay", "")
		_records[day] = {
			"score": score if score is int and score >= 0 else 0,
			"replay": replay if replay is String else "",
		}
	return _records[day]


func bank(day: int, today: int, score: int, replay: String) -> bool:
	if day > today or day < 0 or score <= record(day).score:
		return false
	_records[day] = {"score": score, "replay": replay}
	if day == today and day > last_day:
		_consecutive = _consecutive + 1 if last_day == day - 1 else 1
		last_day = day
		longest = maxi(longest, _consecutive)
	if not _prefix.is_empty():
		var line := ConfigFile.new()
		line.set_value("line", "score", score)
		line.set_value("line", "replay", replay)
		var stats := ConfigFile.new()
		stats.set_value("daily", "last", last_day)
		stats.set_value("daily", "current", _consecutive)
		stats.set_value("daily", "longest", longest)
		var line_saved := line.save(_prefix + str(day) + ".cfg") == OK
		save_failed = stats.save(_prefix + "streak.cfg") != OK or not line_saved
	return true
