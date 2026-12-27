class_name DailyProgress
extends RefCounted
## Records stay outside simulation. Only today's first bank can extend a streak.
## Each date has its own replay file so improving a line never rewrites the archive.

const DECK_DAY := 1
const TEE_DAY := 3
const HAT_DAY := 7
const MAX_U32 := 0xffffffff # DS01 day and score fields.

var longest := 0
var last_day := -1
var _consecutive := 0
var _prefix: String
var _records := {}
var _failures := {}
var save_failed: bool:
	get: return not _failures.is_empty()


func _init(prefix: String) -> void:
	_prefix = prefix
	if prefix.is_empty():
		return
	_restore_streak(_read("streak.cfg"))
	# An interruption between the line and summary writes can leave the
	# summary one day behind. Read at most one dated file on startup.
	var dir := DirAccess.open(prefix.get_base_dir())
	if dir == null:
		return
	var latest := last_day
	var stem := prefix.get_file()
	for file in dir.get_files():
		if file.begins_with(stem) and file.ends_with(".cfg"):
			var day := file.trim_prefix(stem).trim_suffix(".cfg")
			if day.is_valid_int():
				latest = maxi(latest, day.to_int())
	if latest > last_day:
		_restore_streak(_read(str(latest) + ".cfg"))


func _restore_streak(file: ConfigFile) -> void:
	var last: Variant = file.get_value("daily", "last", -1)
	var current: Variant = file.get_value("daily", "current", 0)
	var best: Variant = file.get_value("daily", "longest", 0)
	if best is int and best >= 0 and best <= MAX_U32:
		longest = maxi(longest, best)
	if last is int and last > last_day and last <= MAX_U32 \
			and current is int and current > 0 and current <= last + 1:
		last_day = last
		_consecutive = current
		longest = maxi(longest, _consecutive)


func _read(name: String) -> ConfigFile:
	var data := ProfileFile.read(_prefix + name)
	if data != null:
		return data
	_failures[name] = true
	return ConfigFile.new()


func _write(name: String, file: ConfigFile) -> void:
	if ProfileFile.save(_prefix + name, file) == OK:
		_failures.erase(name)
	else:
		_failures[name] = true


func streak(today: int) -> int:
	return _consecutive if last_day == today or last_day == today - 1 else 0


func record(day: int) -> Dictionary:
	if not _records.has(day):
		var file := ConfigFile.new() if _prefix.is_empty() else _read(str(day) + ".cfg")
		var score: Variant = file.get_value("line", "score", 0)
		var replay: Variant = file.get_value("line", "replay", "")
		_records[day] = {
			"score": score if score is int and score >= 0 and score <= MAX_U32 else 0,
			"replay": replay if replay is String and replay.length() <= DailyRun.MAX_LENGTH else "",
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
		var file := ConfigFile.new()
		file.set_value("daily", "last", last_day)
		file.set_value("daily", "current", _consecutive)
		file.set_value("daily", "longest", longest)
		# Commit the bank and its streak together. Practice can copy a streak,
		# never extend it. Older builds still see the original two sections.
		file.set_value("line", "score", score)
		file.set_value("line", "replay", replay)
		_write(str(day) + ".cfg", file)
		file.erase_section("line")
		_write("streak.cfg", file)
	return true
