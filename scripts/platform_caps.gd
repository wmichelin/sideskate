class_name PlatformCaps
extends RefCounted
## Platform feature gates for multi-target shipping.


# Limit only 3D fill and multisampling. Keep the native canvas for text,
# safe areas, touch coordinates and the board picker.
const IOS_PIXELS := 3_000_000
const ANDROID_PIXELS := 1_600_000
const SMALL_ANDROID_PIXELS := 1088 * 612

## When set to a bool, overrides touch-control visibility (tests only).
static var mobile_os_override: Variant = null
## When set to a bool, overrides the web phone/tablet probe (tests only).
static var web_mobile_probe_override: Variant = null
## Set after a real screen-touch on Web (phones that failed UA still unlock).
static var _web_touch_seen: bool = false
## Desktop Web: gameplay keys dismiss the pad if it was shown.
static var _web_prefer_keyboard: bool = false
static var _web_probe_cache: Variant = null

## Phone/tablet Web only — not desktop browsers (fine pointer, no mobile UA).
const _WEB_MOBILE_JS := "(function(){var ua=navigator.userAgent||'';if(/Android|webOS|iPhone|iPod|iPad|Mobile|Tablet|BlackBerry|IEMobile|Opera Mini/i.test(ua))return true;if(navigator.maxTouchPoints>1&&/Macintosh/i.test(ua))return true;if(typeof window.matchMedia==='function'&&window.matchMedia('(pointer: coarse)').matches)return true;return false;})()"


static func configure_mobile_3d(window: Window) -> void:
	if OS.has_feature("web") or OS.has_feature("ios_simulator"):
		return
	var android := OS.has_feature("android")
	if not android and not OS.has_feature("ios"):
		return
	var pixels := ANDROID_PIXELS if android else IOS_PIXELS
	var small := android and small_android(int(OS.get_memory_info().get("physical", -1)), OS.get_processor_count())
	window.msaa_3d = Viewport.MSAA_DISABLED if small else Viewport.MSAA_2X
	if small:
		pixels = SMALL_ANDROID_PIXELS
		RenderingServer.directional_shadow_atlas_set_size(1024, true)
	var resize := _size_3d.bind(window, pixels)
	window.size_changed.connect(resize)
	resize.call()


# Some Android releases report unknown memory. A small CPU still gives us
# a signal to avoid a full-resolution multisample buffer on those devices.
static func small_android(ram: int, cores: int) -> bool:
	return (ram > 0 and ram <= 3 * 1024 * 1024 * 1024) or (cores > 0 and cores <= 4)


static func _size_3d(window: Window, pixels: int) -> void:
	window.scaling_3d_scale = render_scale(window.size, pixels)


static func render_scale(size: Vector2i, pixels: int) -> float:
	var area := size.x * size.y
	return sqrt(float(pixels) / area) if area > pixels else 1.0


static func is_mobile_os() -> bool:
	## Native phone/tablet export feature tag only.
	if mobile_os_override is bool:
		return mobile_os_override as bool
	return OS.has_feature("mobile")


## A native Mac build can receive indirect touches without a screen overlay.
static func has_trackpad_input() -> bool:
	return OS.has_feature("macos") and DisplayServer.get_name() != "headless" \
			and ClassDB.class_exists(&"SkateTrackpad") and ClassDB.can_instantiate(&"SkateTrackpad")


static func should_show_touch_controls() -> bool:
	## Native mobile, or HTML5 phone/tablet — not desktop Web by default.
	if mobile_os_override is bool:
		return mobile_os_override as bool
	if OS.has_feature("mobile"):
		return true
	if not OS.has_feature("web"):
		return false
	if _web_prefer_keyboard:
		return false
	if _web_touch_seen:
		return true
	return _web_is_phone_or_tablet()


static func note_screen_touch() -> void:
	_web_touch_seen = true
	_web_prefer_keyboard = false


static func note_keyboard_gameplay() -> void:
	if OS.has_feature("web"):
		_web_prefer_keyboard = true


static func clear_overrides() -> void:
	mobile_os_override = null
	web_mobile_probe_override = null
	_web_touch_seen = false
	_web_prefer_keyboard = false
	_web_probe_cache = null


static func _web_is_phone_or_tablet() -> bool:
	if web_mobile_probe_override is bool:
		return web_mobile_probe_override as bool
	if not OS.has_feature("web"):
		return false
	if _web_probe_cache is bool:
		return _web_probe_cache as bool
	var result: Variant = _eval_web_js(_WEB_MOBILE_JS)
	var ok := false
	if typeof(result) == TYPE_BOOL:
		ok = result as bool
	elif typeof(result) == TYPE_FLOAT or typeof(result) == TYPE_INT:
		ok = int(result) != 0
	elif typeof(result) == TYPE_STRING:
		var s := str(result).to_lower()
		ok = s == "true" or s == "1"
	_web_probe_cache = ok
	return ok


static func _eval_web_js(code: String) -> Variant:
	if not OS.has_feature("web"):
		return null
	return JavaScriptBridge.eval(code, true)
