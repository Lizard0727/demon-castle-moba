class_name HudTip
extends PanelContainer
## Shared BBCode tooltip for HUD widgets. Widgets register a screen region (a Control) plus a callable returning
## BBCode text; the tooltip follows the mouse and shows the topmost matching region. `force()` pins a text (tests / shots).

var suppressed = false     ## true while a modal panel (shop) covers the HUD
var _label = null
var _regions = []          # {ctrl, fn}
var touch := false         ## touch mode: a tip only shows while a finger rests on the region (long press)
var block_fn: Callable = Callable()   ## touch: returns true while the touch controls own a finger (no tips then)
var _hold := 0.0
var _hold_pos := Vector2.ZERO
var _forced = ""
var _forced_pos = Vector2.ZERO


func _init():
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 60
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.035, 0.08, 0.97)
	sb.border_color = Color(0.78, 0.6, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	add_theme_stylebox_override("panel", sb)
	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(300, 0)
	_label.add_theme_font_size_override("normal_font_size", 15)
	_label.add_theme_font_size_override("bold_font_size", 15)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)


## Registers `ctrl` (any Control) with a callable returning BBCode ("" = no tip).
func add_region(ctrl, fn):
	_regions.append({"ctrl": ctrl, "fn": fn})


## Removes every region whose control is `node` or inside it.
func remove_regions_in(node):
	var keep = []
	for r in _regions:
		var c = r["ctrl"]
		if is_instance_valid(c) and c != node and not node.is_ancestor_of(c):
			keep.append(r)
	_regions = keep


func force(bb, pos):
	_forced = bb
	_forced_pos = pos


func unforce():
	_forced = ""


func current_text():
	return _label.text if visible else ""


func _process(delta):
	var mp = get_viewport().get_mouse_position()
	var text = ""
	var at = mp
	var held = true
	if touch:
		# emulated mouse: the "hover" lasts as long as the finger; only a long press shows the tip
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and mp.distance_to(_hold_pos) < 24.0 and not (block_fn.is_valid() and block_fn.call()):
			_hold += delta
		else:
			_hold = 0.0
			_hold_pos = mp
		held = _hold >= 0.45
	if _forced != "":
		text = _forced
		at = _forced_pos
	elif not suppressed and held:
		var i = _regions.size() - 1
		while i >= 0:
			var r = _regions[i]
			var c = r["ctrl"]
			if not is_instance_valid(c):
				_regions.remove_at(i)
			elif c.is_visible_in_tree() and (c.get_global_transform() * Rect2(Vector2.ZERO, c.size)).has_point(mp):
				text = r["fn"].call()
				if text != "":
					break
			i -= 1
	visible = text != ""
	if visible:
		if _label.text != text:
			_label.text = text
			reset_size()
		var vs = get_viewport().get_visible_rect().size
		position = Vector2(clampf(at.x - 20, 6, vs.x - size.x - 6), clampf(at.y - size.y - 16, 6, vs.y - size.y - 6))
		if at.y - size.y - 16 < 6:
			position.y = clampf(at.y + 22, 6, vs.y - size.y - 6)
