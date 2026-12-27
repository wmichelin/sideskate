extends RefCounted


func expected_errors() -> Dictionary:
	return {
		"Could not load park records. Leaving the existing file untouched.": 1,
		"Could not save park records on this device.": 1,
	}


func run() -> bool:
	var path := "user://test-profile-failure-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
	if ProfileFile.replace_text(path, "unreadable") != OK:
		return false
	var p := ParkProgress.new(path)
	var ok := p.save_failed and p.finish_match("A", 2) and p.save_failed and p.match_best("A") == 2 \
			and FileAccess.get_file_as_string(path) == "unreadable"
	DirAccess.remove_absolute(path)
	# Block the staging path. The new best is still available in memory.
	p = ParkProgress.new(path)
	p.finish_match("A", 4)
	ok = ok and not p.save_failed and DirAccess.make_dir_absolute(path + ".tmp") == OK
	p.finish_match("A", 6)
	ok = ok and p.save_failed and p.match_best("A") == 6 and ParkProgress.new(path).match_best("A") == 4
	DirAccess.remove_absolute(path + ".tmp")
	p.finish_match("B", 1)
	var restored := ParkProgress.new(path)
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(path + suffix)
	return ok and not p.save_failed and restored.match_best("A") == 6 and restored.match_best("B") == 1
