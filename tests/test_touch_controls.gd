extends RefCounted
## PlatformCaps override, floating steering and main scene integration.


func run() -> bool:
	if not PlatformCaps.small_android(-1, 2) or not PlatformCaps.small_android(3 * 1024 * 1024 * 1024, 8) \
			or PlatformCaps.small_android(-1, 8) or PlatformCaps.small_android(6 * 1024 * 1024 * 1024, 8):
		push_error("Mobile graphics must account for missing memory data")
		return false
	for pixels in [PlatformCaps.SMALL_ANDROID_PIXELS, PlatformCaps.ANDROID_PIXELS, PlatformCaps.IOS_PIXELS]:
		if PlatformCaps.render_scale(Vector2i.ZERO, pixels) != 1.0 or PlatformCaps.render_scale(Vector2i(960, 540), pixels) != 1.0:
			push_error("Small and initializing screens should stay at native resolution")
			return false
		var scale := PlatformCaps.render_scale(Vector2i(2560, 1600), pixels)
		if scale != PlatformCaps.render_scale(Vector2i(1600, 2560), pixels) or not is_equal_approx(2560 * 1600 * scale * scale, pixels):
			push_error("Mobile 3D budget must survive a change of orientation")
			return false
	PlatformCaps.clear_overrides()
	PlatformCaps.mobile_os_override = true
	if not PlatformCaps.should_show_touch_controls():
		push_error("override true failed")
		return false
	PlatformCaps.mobile_os_override = false
	if PlatformCaps.should_show_touch_controls():
		push_error("override false failed")
		return false
	PlatformCaps.clear_overrides()

	# Web phone/tablet probe (itch HTML5) — no native mobile feature required.
	PlatformCaps.web_mobile_probe_override = true
	if not PlatformCaps._web_is_phone_or_tablet():
		push_error("web_mobile_probe_override true failed")
		return false
	PlatformCaps.web_mobile_probe_override = false
	if PlatformCaps._web_is_phone_or_tablet():
		push_error("web_mobile_probe_override false should not force true off-web")
		return false
	PlatformCaps.clear_overrides()
	if PlatformCaps.should_show_touch_controls():
		push_error("desktop headless must not show touch controls")
		return false

	if TouchControls.steering_input(12, 18) != Vector2.ZERO:
		push_error("Small movements in the center must coast")
		return false
	if TouchControls.steering_input(-95, 0) != Vector2.LEFT or TouchControls.steering_input(95, 0) != Vector2.RIGHT:
		push_error("Either horizontal drag must steer at full speed")
		return false
	if TouchControls.steering_input(0, -90) != Vector2.UP or TouchControls.steering_input(0, 90) != Vector2.DOWN:
		push_error("Vertical drags through the center must only change depth")
		return false
	if TouchControls.steering_input(38, -46) != Vector2(0.5, -0.5):
		push_error("Steering and depth must scale independently")
		return false
	var tree := Engine.get_main_loop() as SceneTree
	var packed_main: PackedScene = load("res://scenes/main.tscn")
	if packed_main == null:
		push_error("main.tscn missing")
		return false
	GameSession.pending_level_path = GameSession.YARD_LEVEL
	var main: Node = packed_main.instantiate()
	tree.root.add_child(main)
	var touch := main.get_node_or_null("TouchControls")
	if touch == null:
		push_error("TouchControls missing from main.tscn")
		main.queue_free()
		GameSession.pending_level_path = ""
		PlatformCaps.clear_overrides()
		return false
	main.queue_free()
	GameSession.pending_level_path = ""
	PlatformCaps.clear_overrides()
	return true
