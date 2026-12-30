extends SceneTree


func _initialize() -> void:
	if ClassDB.class_exists(&"SkateTrackpad") and ClassDB.can_instantiate(&"SkateTrackpad"):
		var pad: RefCounted = ClassDB.instantiate(&"SkateTrackpad")
		if pad != null and pad.has_method("start") and pad.has_method("stop"):
			if pad.start(func(_phase: StringName, _point: Vector2): pass):
				push_error("Unexpected trackpad view in a headless process")
				quit(1)
				return
			pad.stop()
			print("TRACKPAD_READY")
			quit(0)
			return
	push_error("Missing SkateTrackpad extension")
	quit(1)
