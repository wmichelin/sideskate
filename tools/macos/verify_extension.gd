extends SceneTree


func _initialize() -> void:
	if ClassDB.can_instantiate(&"SkateTrackpad"):
		var pad: RefCounted = ClassDB.instantiate(&"SkateTrackpad")
		if pad != null and pad.has_method("start") and pad.has_method("stop"):
			pad.stop()
			print("TRACKPAD_READY")
			quit(0)
			return
	push_error("Missing SkateTrackpad extension")
	quit(1)
