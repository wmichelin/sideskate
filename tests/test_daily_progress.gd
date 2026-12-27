extends RefCounted


func cases() -> Array:
	return ["personal_best", "streak_and_gear", "restore"]


func run() -> bool:
	return personal_best() and streak_and_gear() and restore()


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
		if look.option_count("Deck") != 2 or look.option_count("Hoodie") != (7 if i >= 2 else 6):
			return false
		if look.option_count("Headwear") != (7 if i >= 6 else 6):
			return false
	if p.streak(907) != 7 or p.streak(908) != 0:
		return false
	p.bank(907, 908, 2000, "practice")
	p.bank(908, 908, 50, "new streak")
	return p.streak(908) == 1 and p.longest == 7 and SkaterLook.new().option_count("Deck") == 1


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
