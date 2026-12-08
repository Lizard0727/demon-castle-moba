class_name TouchMode
extends RefCounted
## Touch-screen mode switch for phones / tablets (docs/mobile.md).
##
## `TouchMode.enabled()` is true when
##   - the command line has `--touch` (desktop testing; mouse presses then act as finger 99), or
##   - Settings "touch_controls" = 1 (always on), or
##   - Settings "touch_controls" = 0 (auto) and the device is a phone / tablet: OS feature "mobile" (Android / iOS)
##     or a phone browser (web_android / web_ios) with DisplayServer.is_touchscreen_available(). Touch-screen laptops
##     stay on mouse + keyboard unless the setting is "on".
## Everything touch related (src/ui/touch_controls.gd, bigger menu buttons, long-press tooltips, safe areas) asks this class.

const BASE_SIZE := Vector2(1280, 720)   ## design size of the HUD / menus (project.godot display/window/size)

static var force := false               ## --touch or tests
static var _args_checked := false
static var test_insets := Vector4.ZERO  ## tests: pretend a notch (left, top, right, bottom in viewport units)


## True on Android / iOS builds (and phone browsers); drives the performance defaults.
static func is_mobile_os() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


static func enabled() -> bool:
	_check_args()
	if force:
		return true
	var mode = int(Settings.get_value("touch_controls"))
	if mode == 1:
		return true
	if mode == 2:
		return false
	return is_mobile_os() and DisplayServer.is_touchscreen_available()


## Desktop run with `--touch`: no real touch screen, the mouse stands in for a finger.
static func mouse_stands_in() -> bool:
	_check_args()
	return enabled() and not DisplayServer.is_touchscreen_available()


static func _check_args() -> void:
	if _args_checked:
		return
	_args_checked = true
	if "--touch" in OS.get_cmdline_args() or "--touch" in OS.get_cmdline_user_args():
		force = true


## Applies the window side of touch mode (call once at start and after settings change): letterbox-free aspect
## (the HUD frame is centred, the touch cluster hugs the real screen edges) and the 60 fps cap.
static func apply_window(window: Window) -> void:
	if window == null:
		return
	if enabled():
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	else:
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	Settings.apply_fps()


## Multiplier for on-screen button sizes: the user's "touch_scale" times a boost for physically small screens
## (a 6 inch phone shows the 720 unit tall HUD only ~2.9 inch high; tablets need no boost).
static func scale() -> float:
	var user = clampf(float(Settings.get_value("touch_scale")), 0.6, 1.3)
	var auto = 1.0
	if is_mobile_os():
		var dpi = float(DisplayServer.screen_get_dpi())
		var h_px = float(DisplayServer.screen_get_size().y)
		if dpi > 40.0 and h_px > 100.0:
			var inches = minf(h_px, float(DisplayServer.screen_get_size().x)) / dpi
			auto = clampf(3.4 / maxf(inches, 1.0), 1.0, 1.3)
	return user * auto


## Margins (left, top, right, bottom) in viewport units that must stay free of controls: display cutouts and
## system bars. Zero on desktop (DisplayServer.get_display_safe_area is the usable desktop area there).
static func safe_insets(vp: Viewport = null) -> Vector4:
	if test_insets != Vector4.ZERO:
		return test_insets
	if not is_mobile_os() or vp == null:
		return Vector4.ZERO
	var screen = DisplayServer.screen_get_size()
	var safe = DisplayServer.get_display_safe_area()
	if screen.x <= 0 or screen.y <= 0 or safe.size.x <= 0:
		return Vector4.ZERO
	var win = Vector2(DisplayServer.window_get_size())
	var vs = vp.get_visible_rect().size
	var k = vs.x / maxf(win.x, 1.0)
	return Vector4(maxf(0.0, safe.position.x) * k, maxf(0.0, safe.position.y) * k,
		maxf(0.0, screen.x - safe.end.x) * k, maxf(0.0, screen.y - safe.end.y) * k)


## Extra pixels (viewport units) the on-screen keyboard covers at the bottom (0 when hidden / on desktop).
static func keyboard_height(vp: Viewport = null) -> float:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return 0.0
	var h = float(DisplayServer.virtual_keyboard_get_height())
	if h <= 0.0 or vp == null:
		return 0.0
	var win = Vector2(DisplayServer.window_get_size())
	return h * vp.get_visible_rect().size.x / maxf(win.x, 1.0)


## Minimum edge (viewport units at the 1280x720 design size) of every touch target (48 dp rule).
const MIN_TARGET := 48.0


## Makes a control a comfortable touch target: at least MIN_TARGET each way (only when touch mode is on).
static func ensure_target(c: Control, min_w: float = MIN_TARGET, min_h: float = MIN_TARGET) -> void:
	if not enabled() or c == null:
		return
	c.custom_minimum_size = Vector2(maxf(c.custom_minimum_size.x, min_w), maxf(c.custom_minimum_size.y, min_h))


## True for a fresh Esc / Android back-button key press: the one "close / go back" key every overlay listens to.
static func is_cancel_key(event: InputEvent) -> bool:
	return event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.keycode == KEY_BACK)
