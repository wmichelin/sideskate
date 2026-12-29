class_name PlayStatsStore
extends RefCounted
## Web tabs share a synchronous setting. The virtual user:// filesystem is
## mounted separately in each tab and an old tab could restore revoked consent.

const CONSENT := ""
const CLOCK := ".clock"
const PROMPT := ".prompt"
const WEB_KEY := "com.wmichelin.sideskate.play_stats"
var _path: String
var _browser: JavaScriptObject


func _init(path: String) -> void:
	_path = path
	if OS.has_feature("web"):
		_browser = JavaScriptBridge.get_interface("slashFMPlayStats")


func read(suffix: String) -> Dictionary:
	var raw: Variant
	if OS.has_feature("web"):
		if _browser == null:
			return {}
		raw = _browser.read(WEB_KEY + suffix)
	else:
		var path := _path + suffix
		if not FileAccess.file_exists(path):
			return {}
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > 1024:
			return {}
		raw = file.get_as_text()
		file.close()
	var json := JSON.new()
	if raw is String and raw.length() <= 1024 and json.parse(raw) == OK and json.data is Dictionary:
		return json.data
	return {}


func write(suffix: String, data: Dictionary) -> bool:
	var text := JSON.stringify(data)
	if OS.has_feature("web"):
		return _browser != null and _browser.write(WEB_KEY + suffix, text)
	return ProfileFile.replace_text(_path + suffix, text) == OK


func remove(suffix: String) -> bool:
	if OS.has_feature("web"):
		return _browser != null and _browser.remove(WEB_KEY + suffix)
	var ok := true
	for extra in ["", ".tmp"]:
		var path: String = _path + suffix + extra
		if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
			if ProfileFile.replace_text(path, "{}") != OK:
				ok = false
	return ok
