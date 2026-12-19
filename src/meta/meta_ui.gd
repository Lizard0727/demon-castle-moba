class_name MetaUI
extends RefCounted
## Shared look-and-feel helpers for the meta screens: palette, Theme, style boxes, textures with
## placeholders, labels, toasts and small tween helpers. Matches the in-match HUD (dark purple + gold).

const BG := Color(0.03, 0.025, 0.05)
const PANEL := Color(0.06, 0.045, 0.09, 0.94)
const PANEL_HI := Color(0.12, 0.09, 0.17)
const GOLD := Color(0.78, 0.6, 0.3)
const GOLD_DIM := Color(0.5, 0.4, 0.25)
const GOLD_HI := Color(0.95, 0.78, 0.4)
const CREAM := Color(1.0, 0.92, 0.75)
const DIM := Color(0.62, 0.56, 0.5)
const RED := Color(0.88, 0.28, 0.32)
const GREEN := Color(0.45, 0.82, 0.52)
const BLUE := Color(0.42, 0.64, 0.95)
const ESSENCE := Color(0.5, 0.85, 0.95)
const TEAM_COLORS := [Color(0.4, 0.62, 0.95), Color(0.9, 0.32, 0.34)]

const ART := "res://assets/art/"

## AudioFx used for UI cues; assigned by MetaFlow (null in tests / headless screenshots).
static var audio = null
static var _theme = null
static var _tex_cache: Dictionary = {}
static var _circle_cache: Dictionary = {}


## Plays a UI cue through the shared AudioFx (no-op when none).
static func sfx(cue: String) -> void:
	if audio != null and is_instance_valid(audio):
		audio.play(cue)


static func font() -> Font:
	return load(GameData.FONT_PATH)


# ----------------------------------------------------------------------------- style boxes

static func box(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, radius: int = 4, margin: int = -1) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	if margin >= 0:
		s.set_content_margin_all(margin)
	return s


## PanelContainer with the standard dark purple / gold look.
static func panel(bg: Color = PANEL, border: Color = GOLD_DIM, border_w: int = 2, radius: int = 5, margin: int = 10) -> PanelContainer:
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(bg, border, border_w, radius, margin))
	return p


# ----------------------------------------------------------------------------- theme

## Shared Theme (font, buttons, panels, line edit, sliders, scrollbars, progress bars).
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t = Theme.new()
	t.default_font = font()
	t.default_font_size = 16
	t.set_color("font_color", "Label", CREAM)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, GOLD, 2, 5, 8))
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var b = box(Color(0.12, 0.09, 0.17), GOLD_DIM, 2, 4, 6)
		if st == "hover":
			b = box(Color(0.22, 0.16, 0.3), GOLD_HI, 2, 4, 6)
		elif st == "pressed":
			b = box(Color(0.08, 0.06, 0.12), GOLD, 2, 4, 6)
		elif st == "disabled":
			b = box(Color(0.08, 0.07, 0.1), Color(0.3, 0.27, 0.25), 2, 4, 6)
		elif st == "focus":
			b = StyleBoxEmpty.new()
		t.set_stylebox(st, "Button", b)
	t.set_color("font_color", "Button", CREAM)
	t.set_color("font_hover_color", "Button", Color(1, 0.97, 0.85))
	t.set_color("font_disabled_color", "Button", Color(0.45, 0.42, 0.4))
	# line edit
	t.set_stylebox("normal", "LineEdit", box(Color(0.04, 0.03, 0.07), GOLD_DIM, 2, 4, 8))
	t.set_stylebox("focus", "LineEdit", box(Color(0.06, 0.04, 0.09), GOLD_HI, 2, 4, 8))
	t.set_color("font_color", "LineEdit", CREAM)
	t.set_color("font_placeholder_color", "LineEdit", Color(0.5, 0.45, 0.4))
	t.set_color("caret_color", "LineEdit", GOLD_HI)
	# sliders
	var track = box(Color(0.1, 0.08, 0.14), GOLD_DIM, 1, 4, 0)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var fill_a = box(GOLD, Color(0, 0, 0, 0), 0, 4, 0)
	fill_a.content_margin_top = 5
	fill_a.content_margin_bottom = 5
	var fill_b = box(GOLD_HI, Color(0, 0, 0, 0), 0, 4, 0)
	fill_b.content_margin_top = 5
	fill_b.content_margin_bottom = 5
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill_a)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_b)
	t.set_icon("grabber", "HSlider", circle_tex(22, GOLD_HI))
	t.set_icon("grabber_highlight", "HSlider", circle_tex(24, Color(1, 0.95, 0.7)))
	t.set_icon("grabber_disabled", "HSlider", circle_tex(22, Color(0.4, 0.36, 0.3)))
	t.set_constant("center_grabber", "HSlider", 0)
	t.set_constant("grabber_offset", "HSlider", 0)
	# scrollbars
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb, box(Color(0.05, 0.04, 0.08, 0.6), Color(0, 0, 0, 0), 0, 4, 0))
		t.set_stylebox("grabber", sb, box(GOLD_DIM, Color(0, 0, 0, 0), 0, 4, 0))
		t.set_stylebox("grabber_highlight", sb, box(GOLD, Color(0, 0, 0, 0), 0, 4, 0))
		t.set_stylebox("grabber_pressed", sb, box(GOLD_HI, Color(0, 0, 0, 0), 0, 4, 0))
	# progress bars
	t.set_stylebox("background", "ProgressBar", box(Color(0.04, 0.03, 0.07), GOLD_DIM, 1, 3, 0))
	t.set_stylebox("fill", "ProgressBar", box(GOLD, Color(0, 0, 0, 0), 0, 3, 0))
	t.set_color("font_color", "ProgressBar", CREAM)
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.07, 0.05, 0.11, 0.98), GOLD, 1, 4, 8))
	t.set_color("font_color", "TooltipLabel", CREAM)
	t.set_font_size("font_size", "TooltipLabel", 15)
	if TouchMode.enabled():
		_touchify(t)
	_theme = t
	return t


## Touch mode: bigger tap targets in the shared theme (>= 48 units at 1280x720): buttons, text fields, sliders, scroll bars.
static func _touchify(t: Theme) -> void:
	t.default_font_size = 18
	for st in ["normal", "hover", "pressed", "disabled"]:
		var b = t.get_stylebox(st, "Button")
		if b is StyleBoxFlat:
			b.content_margin_top = 12
			b.content_margin_bottom = 12
			b.content_margin_left = 14
			b.content_margin_right = 14
	for st in ["normal", "focus"]:
		var le = t.get_stylebox(st, "LineEdit")
		if le is StyleBoxFlat:
			le.content_margin_top = 12
			le.content_margin_bottom = 12
	t.set_font_size("font_size", "LineEdit", 22)
	t.set_font_size("font_size", "Button", 20)
	for nm in ["slider", "grabber_area", "grabber_area_highlight"]:
		var sb = t.get_stylebox(nm, "HSlider")
		if sb is StyleBoxFlat:
			sb.content_margin_top = 9
			sb.content_margin_bottom = 9
	t.set_icon("grabber", "HSlider", circle_tex(40, GOLD_HI))
	t.set_icon("grabber_highlight", "HSlider", circle_tex(44, Color(1, 0.95, 0.7)))
	t.set_icon("grabber_disabled", "HSlider", circle_tex(40, Color(0.4, 0.36, 0.3)))
	for sbn in ["VScrollBar", "HScrollBar"]:
		for nm in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
			var sb2 = t.get_stylebox(nm, sbn)
			if sb2 is StyleBoxFlat:
				sb2.content_margin_left = 14 if sbn == "VScrollBar" else 0
				sb2.content_margin_right = 14 if sbn == "VScrollBar" else 0
				sb2.content_margin_top = 14 if sbn == "HScrollBar" else 0
				sb2.content_margin_bottom = 14 if sbn == "HScrollBar" else 0


# ----------------------------------------------------------------------------- textures

## Loads a texture if the resource exists, else null. Cached.
static func tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t = null
	if ResourceLoader.exists(path):
		t = load(path)
	_tex_cache[path] = t
	return t


static func portrait(hero_id: String) -> Texture2D:
	return tex(ART + "portrait_%s.png" % hero_id)


static func concept(hero_id: String) -> Texture2D:
	return tex(ART + "concept_%s.png" % hero_id)


static func skill_icon(hero_id: String, key: String) -> Texture2D:
	return tex(ART + "skill_%s_%s.png" % [hero_id, key])


static func item_icon(item_id: String) -> Texture2D:
	return tex(ART + "item_%s.png" % item_id)


## Small antialiased filled circle used as slider grabber.
static func circle_tex(diameter: int, color: Color) -> Texture2D:
	var key = "%d_%s" % [diameter, color.to_html()]
	if _circle_cache.has(key):
		return _circle_cache[key]
	var img = Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var c = diameter * 0.5
	for y in range(diameter):
		for x in range(diameter):
			var d = Vector2(x + 0.5 - c, y + 0.5 - c).length()
			var a = clampf(c - d, 0.0, 1.0)
			var rim = clampf(d - (c - 3.0), 0.0, 1.0)
			var col = color.lerp(Color(0.2, 0.12, 0.05), rim * 0.7)
			col.a = a
			img.set_pixel(x, y, col)
	var t = ImageTexture.create_from_image(img)
	_circle_cache[key] = t
	return t


# ----------------------------------------------------------------------------- node helpers

static func label(text: String, size: int = 16, color: Color = CREAM, align: int = -1) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if align >= 0:
		l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func hbox(sep: int = 8) -> HBoxContainer:
	var b = HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func vbox(sep: int = 8) -> VBoxContainer:
	var b = VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func spacer(h_expand: bool = true) -> Control:
	var c = Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if h_expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func hsep(color: Color = GOLD_DIM) -> Control:
	var c = ColorRect.new()
	c.color = Color(color.r, color.g, color.b, 0.5)
	c.custom_minimum_size = Vector2(0, 1)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Styled ProgressBar (value 0..1 scale, no percentage text).
static func bar(color: Color = GOLD, height: int = 14) -> ProgressBar:
	var b = ProgressBar.new()
	b.min_value = 0.0
	b.max_value = 1.0
	b.step = 0.001
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, height)
	b.add_theme_stylebox_override("fill", box(color, Color(0, 0, 0, 0), 0, 3, 0))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


## Full-rect anchors for a control.
static func fill(c: Control) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = 0.0
	c.offset_top = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0


## Pops a short message near the bottom of `host` (a Control) and fades it out. A newer toast replaces an older one
## still on screen (they sit on the same spot, so two at once would overlap).
static func toast(host: Control, text: String, color: Color = CREAM) -> void:
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return
	for c in host.get_children():
		if c.has_meta("meta_toast"):
			c.remove_meta("meta_toast")
			c.queue_free()
	var p = panel(Color(0.08, 0.05, 0.12, 0.96), color, 2, 6, 10)
	p.set_meta("meta_toast", true)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l = label(text, 18, color, HORIZONTAL_ALIGNMENT_CENTER)
	p.add_child(l)
	host.add_child(p)
	p.reset_size()
	p.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	p.position = Vector2((host.size.x - p.size.x) * 0.5, host.size.y - 110.0)
	p.modulate.a = 0.0
	p.z_index = 200
	var tw = p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.15)
	tw.parallel().tween_property(p, "position:y", p.position.y - 14.0, 0.25).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.6)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)


## Quick horizontal shake of a control (error feedback).
static func shake(c: Control) -> void:
	if c == null or not c.is_inside_tree():
		return
	var x0 = c.position.x
	var tw = c.create_tween()
	for d in [8.0, -8.0, 6.0, -6.0, 3.0, 0.0]:
		tw.tween_property(c, "position:x", x0 + d, 0.045)


## Fade a control in.
static func fade_in(c: CanvasItem, t: float = 0.25) -> void:
	c.modulate.a = 0.0
	var tw = c.create_tween()
	tw.tween_property(c, "modulate:a", 1.0, t)
