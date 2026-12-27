extends RefCounted


func cases() -> Array:
	return ["personal_best", "streak_and_gear", "restore", "recover_streak", "failed_bank", "damaged_fields"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func personal_best() -> bool:
	var p := DailyProgress.new("")
	if p.bank(10, 9, 5000, "future") or p.bank(10, 10, 0, ""):
		return false
	if not p.bank(9, 10, 1000, "practice") or p.streak(10) != 0:
		return false
	if not p.bank(10, 10, 500, "live") or p.bank(10, 10, 499, "lower"):
		return false
	return p.record(10).replay == "live" and p.record(9).score == 1000 and p.streak(10) == 1


func streak_and_gear() -> bool:
	var p := DailyProgress.new("")
	for i in 7:
		var day := 900 + i
		p.bank(day, day, 50, "first")
		p.bank(day, day, 900, "better")
		if p.streak(day) != i + 1:
			return false
		var look := SkaterLook.new(p.longest)
		if BoardGraphics.MINT not in look.available_decks() or look.option_count("Hoodie") != (7 if i >= 2 else 6):
			return false
		if look.option_count("Headwear") != (7 if i >= 6 else 6):
			return false
	if p.streak(907) != 7 or p.streak(908) != 0:
		return false
	p.bank(907, 908, 2000, "practice")
	p.bank(908, 908, 50, "new streak")
	return p.streak(908) == 1 and p.longest == 7 and BoardGraphics.MINT not in SkaterLook.new().available_decks()


func restore() -> bool:
	var prefix := "user://test-daily-%d-" % Time.get_ticks_usec()
	var p := DailyProgress.new(prefix)
	p.bank(51, 51, 900, "abc")
	var loaded := DailyProgress.new(prefix)
	var ok: bool = not p.save_failed and loaded.streak(52) == 1 and loaded.record(51).replay == "abc" \
			and loaded.record(51).score == 900 and loaded.record(50).score == 0
	for file in ["51.cfg", "streak.cfg"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prefix + file))
	return ok


func _prefix() -> String:
	return "user://test-daily-%d-%d-" % [OS.get_process_id(), Time.get_ticks_usec()]


func _cleanup(prefix: String) -> void:
	for file in DirAccess.get_files_at(prefix.get_base_dir()):
		if file.begins_with(prefix.get_file()):
			DirAccess.remove_absolute(prefix.get_base_dir().path_join(file))


func recover_streak() -> bool:
	# Upgrade a pre-checksum profile one day before the hat reward.
	var prefix := _prefix()
	var old := ConfigFile.new()
	old.set_value("daily", "last", 999)
	old.set_value("daily", "current", 6)
	old.set_value("daily", "longest", 6)
	if old.save(prefix + "streak.cfg") != OK:
		return false
	var p := DailyProgress.new(prefix)
	var temp := prefix + "streak.cfg.tmp"
	var ok := p.streak(1000) == 6 and DirAccess.make_dir_absolute(temp) == OK
	p.bank(1000, 1000, 3000, "new")
	ok = ok and p.save_failed and p.longest == 7
	DirAccess.remove_absolute(temp)
	var loaded := DailyProgress.new(prefix)
	ok = ok and loaded.longest == DailyProgress.HAT_DAY and loaded.streak(1001) == 7 \
			and loaded.record(1000) == {"score": 3000, "replay": "new"}
	loaded.bank(1000, 1001, 3100, "practice")
	loaded.bank(1001, 1002, 800, "practice only")
	loaded = DailyProgress.new(prefix)
	ok = ok and loaded.streak(1002) == 0 and loaded.longest == 7 and loaded.last_day == 1000
	loaded.bank(1002, 1002, 900, "live")
	var legacy := ConfigFile.new()
	ok = ok and legacy.load(prefix + "streak.cfg") == OK and legacy.get_value("daily", "longest", 0) == 7
	_cleanup(prefix)
	return ok and not loaded.save_failed and loaded.streak(1002) == 1


func failed_bank() -> bool:
	var prefix := _prefix()
	var p := DailyProgress.new(prefix)
	p.bank(101, 101, 400, "first")
	var temp := prefix + "101.cfg.tmp"
	var ok := DirAccess.make_dir_absolute(temp) == OK
	p.bank(101, 101, 700, "better")
	ok = ok and p.save_failed and p.record(101).score == 700 \
			and DailyProgress.new(prefix).record(101) == {"score": 400, "replay": "first"}
	p.bank(100, 101, 400, "practice")
	ok = ok and p.save_failed # A different date succeeding cannot mask a failed bank.
	DirAccess.remove_absolute(temp)
	p.bank(101, 101, 800, "best")
	var loaded := DailyProgress.new(prefix)
	ok = ok and loaded.record(101) == {"score": 800, "replay": "best"}
	_cleanup(prefix)
	return ok and not p.save_failed and not loaded.save_failed and loaded.streak(101) == 1


func damaged_fields() -> bool:
	var prefix := _prefix()
	var file := ConfigFile.new()
	file.set_value("daily", "last", "abc")
	file.set_value("daily", "current", [])
	file.set_value("daily", "longest", 7)
	file.set_value("line", "score", -20)
	file.set_value("line", "replay", {})
	var ok := file.save(prefix + "streak.cfg") == OK and file.save(prefix + "12.cfg") == OK
	var p := DailyProgress.new(prefix)
	ok = ok and p.longest == 7 and p.last_day == -1 and p.streak(12) == 0 \
			and p.record(12) == {"score": 0, "replay": ""}
	p.bank(12, 12, 800, "line")
	var loaded := DailyProgress.new(prefix)
	ok = ok and loaded.record(12).score == 800 and loaded.streak(12) == 1
	_cleanup(prefix)
	return ok and loaded.longest == 7
