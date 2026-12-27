extends RefCounted


func cases() -> Array:
	return ["upgrade", "recovery", "invalid_fields"]


func run() -> bool:
	return upgrade() and recovery() and invalid_fields()


func _path() -> String:
	return "user://test-profile-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]


func _cleanup(path: String) -> void:
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)


func upgrade() -> bool:
	var path := _path()
	var old := ConfigFile.new()
	old.set_value(SchoolMissions.PARK, "missions_v1", SchoolMissions.LEGACY_BASICS)
	old.set_value("Street", "trick_match", 7)
	old.set_value("Street", "score", 9876)
	old.set_value("Street", "other", "kept")
	if old.save(path) != OK:
		return false
	# A crash before replacement must not expose an uncommitted record.
	old.set_value("Street", "score", 9999)
	var ok := old.save(path + ".tmp") == OK
	var p := ParkProgress.new(path)
	ok = ok and p.basics_complete() and p.match_best("Street") == 7 and p.record("Street").score == 9876
	p.finish_match("Street", 9)
	var reader := ConfigFile.new()
	ok = ok and not p.save_failed and not FileAccess.file_exists(path + ".tmp") and reader.load(path) == OK
	_cleanup(path)
	return ok and reader.get_value("Street", "score", 0) == 9876 and reader.get_value("Street", "other", "") == "kept" \
			and reader.get_value("Street", "trick_match", 0) == 9


func recovery() -> bool:
	var path := _path()
	var p := ParkProgress.new(path)
	p.finish_match("Street", 3)
	p.finish_match("Park", 7)
	p.finish_match("Street", 4)
	# Truncate exactly on a section boundary. A plain ConfigFile still parses.
	var text := FileAccess.get_file_as_string(path)
	var split := text.find("[Park]")
	var ok := split > 0 and ProfileFile.replace_text(path, text.left(split)) == OK
	p = ParkProgress.new(path)
	ok = ok and not p.save_failed and p.match_best("Street") == 3 and p.match_best("Park") == 7
	p.finish_match("Mall", 5)
	var restored := ParkProgress.new(path)
	ok = ok and not p.save_failed and restored.match_best("Street") == 3 and restored.match_best("Mall") == 5
	# Resaving after recovery must never rotate the damaged file into the backup.
	DirAccess.remove_absolute(path)
	restored = ParkProgress.new(path)
	_cleanup(path)
	return ok and not restored.save_failed and restored.match_best("Street") == 3


func invalid_fields() -> bool:
	var path := _path()
	var data := ConfigFile.new()
	data.set_value(SchoolMissions.PARK, "missions_v1", {})
	data.set_value(SchoolMissions.PARK, "legacy_access", "true")
	data.set_value(SchoolMissions.PARK, "grabs", -1)
	data.set_value("Street", "medals", -1)
	data.set_value("Street", "score", 500)
	data.set_value("Street", "combo", [])
	data.set_value("Street", "trick_match", -2)
	data.set_value(BridgeTrial.COURSE, "best", "99")
	data.set_value(BridgeTrial.COURSE, "marks", -1)
	if data.save(path) != OK:
		return false
	var p := ParkProgress.new(path)
	_cleanup(path)
	return not p.basics_complete() and p.grabs == 0 and p.completed == 0 and p.match_best("Street") == 0 \
			and p.record("Street") == {"medals": 0, "score": 500, "combo": 0} \
			and p.bridge_record() == {"best": 0, "marks": 0}
