class_name TouchHelper
extends Node
## Touch-mode housekeeping that belongs to the whole app (added by MetaFlow when TouchMode.enabled()):
##  - lifts the CanvasLayer holding a focused text field above the on-screen keyboard,
##  - clears the "hover" left behind by the emulated mouse a moment after a finger lifts (no stuck highlights),
##  - makes the built-in tooltips (tooltip_text) appear after a long press (0.45 s).
## Runs while the tree is paused too (menus over a paused match).

var _lifted := {}      ## CanvasLayer -> original offset
var _release_t := -1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ProjectSettings.set_setting("gui/timers/tooltip_delay_sec", 0.45)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_release_t = 1.8 if not event.pressed else -1.0


func _process(delta: float) -> void:
	if _release_t > 0.0:
		_release_t -= delta
		if _release_t <= 0.0:
			var ev = InputEventMouseMotion.new()
			ev.position = Vector2(-9000, -9000)
			ev.global_position = ev.position
			get_viewport().push_input(ev, true)
	_lift_for_keyboard()


func _lift_for_keyboard() -> void:
	var kb = TouchMode.keyboard_height(get_viewport())
	var fo = get_viewport().gui_get_focus_owner()
	if kb <= 0.0 or not (fo is LineEdit or fo is TextEdit):
		for layer in _lifted.keys():
			if is_instance_valid(layer):
				layer.offset = _lifted[layer]
		_lifted.clear()
		return
	var layer = _layer_of(fo)
	if layer == null:
		return
	if not _lifted.has(layer):
		_lifted[layer] = layer.offset
	var base: Vector2 = _lifted[layer]
	var bottom = (fo as Control).get_global_rect().end.y - (layer.offset.y - base.y)
	var free_h = get_viewport().get_visible_rect().size.y - kb
	layer.offset = base + Vector2(0, -maxf(0.0, bottom + 14.0 - free_h))


func _layer_of(n: Node) -> CanvasLayer:
	var p = n.get_parent()
	while p != null:
		if p is CanvasLayer:
			return p
		p = p.get_parent()
	return null
