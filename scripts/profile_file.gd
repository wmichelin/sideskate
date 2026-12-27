class_name ProfileFile
extends RefCounted
## A profile update never opens the live file for writing. The previous
## readable version remains available if the latest one goes missing.

const HEADER := "; slashFM v1 "
const MAX_BYTES := 1024 * 1024


## Empty means a new profile. Null means unreadable data that must be preserved.
static func read(path: String) -> ConfigFile:
	if path.is_empty() or not (FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")):
		return ConfigFile.new()
	var current := _read(path)
	return current if current != null else _read(path + ".bak")


static func _read(path: String) -> ConfigFile:
	var source := FileAccess.open(path, FileAccess.READ)
	if source == null or source.get_length() == 0 or source.get_length() > MAX_BYTES:
		return null
	var text := source.get_as_text()
	source.close()
	# A truncated config can still parse successfully. A leading comment keeps
	# the file readable by older builds and detects even whole missing sections.
	if text.begins_with(HEADER):
		var newline := text.find("\n")
		if newline < 0:
			return null
		var payload := text.substr(newline + 1)
		if text.left(newline) != HEADER + payload.sha256_text():
			return null
		text = payload
	var data := ConfigFile.new()
	if not text.begins_with("[") or data.parse(text) != OK or data.get_sections().is_empty():
		return null
	return data


static func save(path: String, data: ConfigFile) -> Error:
	if path.is_empty():
		return OK
	if data.get_sections().is_empty():
		return ERR_INVALID_DATA
	var text := data.encode_to_text()
	text = HEADER + text.sha256_text() + "\n" + text
	if text.to_utf8_buffer().size() > MAX_BYTES:
		return ERR_FILE_CANT_WRITE
	if _read(path) != null:
		var copied := DirAccess.copy_absolute(path, path + ".bak")
		if copied != OK:
			return copied
	elif (FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")) and _read(path + ".bak") == null:
		# Never replace the only copy with defaults after a failed load.
		return ERR_FILE_CORRUPT
	return replace_text(path, text)


## Only the verified temporary file is promoted. An interrupted write can
## leave a .tmp behind, which readers deliberately ignore.
static func replace_text(path: String, text: String) -> Error:
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var bytes := text.to_utf8_buffer()
	var written := file.store_buffer(bytes)
	file.flush()
	written = written and file.get_error() == OK and file.get_length() == bytes.size()
	file.close()
	var result := ERR_FILE_CANT_WRITE
	if written and FileAccess.get_file_as_bytes(temp) == bytes:
		result = DirAccess.rename_absolute(temp, path)
	if result != OK:
		DirAccess.remove_absolute(temp)
	return result
