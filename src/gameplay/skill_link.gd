class_name SkillLink
extends Node3D
## A chain between two units (engine primitive v3, docs/skill-schema.md). Spawned by Skills for the enemy fx `tether`
## and, visual only, for the ally fx `guard`. Spec: {secs, range, tick?, tick_fx?, snap?, end?, visual_only?}
##   tick_fx  enemy fx applied to the far end every `tick` seconds while linked (e.g. a draining chain)
##   snap     enemy fx applied when the far end gets farther than `range` from the caster; the link then breaks
##            (pull in snap drags it back toward the caster)
##   end      enemy fx applied when the link lasts its full `secs`
## The chain is drawn with Arena.spawn_beam every 0.15 s, which online clients mirror; gameplay stays on the host.

var arena = null
var a = null          # caster (anchor end)
var b = null          # linked unit
var spec = {}
var power = 1.0
var color = Color.WHITE
var age = 0.0
var _tick_left = 0.0
var _draw_left = 0.0


static func spawn(p_arena, p_a, p_b, p_spec, p_power, p_color):
	# one chain per (caster, target): a re-applied tether refreshes the old one
	for c in p_arena.get_children():
		if c is SkillLink and c.a == p_a and c.b == p_b and not c.is_queued_for_deletion():
			c.age = 0.0
			c.spec = p_spec
			return c
	var l = SkillLink.new()
	l.arena = p_arena
	l.a = p_a
	l.b = p_b
	l.spec = p_spec
	l.power = p_power
	l.color = p_color
	l._tick_left = float(p_spec.get("tick", 0.5))
	p_arena.add_child(l)
	if not p_spec.get("visual_only", false):
		p_b.add_status("tether", float(p_spec.get("secs", 3.0)), {"by": p_a})
	return l


func _process(delta):
	if arena == null or not arena.running:
		return
	if not Unit.valid(a) or not Unit.valid(b):
		queue_free()
		return
	age += delta
	_draw_left -= delta
	if _draw_left <= 0.0:
		_draw_left = 0.15
		arena.spawn_beam(a.global_position, b.global_position, color)
	if spec.get("visual_only", false):
		if age >= float(spec.get("secs", 3.0)) or not b.has_status("guard"):
			queue_free()
		return
	if a.distance_to(b) > float(spec.get("range", 6.0)):
		_apply(spec.get("snap", {}))
		_end()
		return
	if spec.has("tick_fx"):
		_tick_left -= delta
		if _tick_left <= 0.0:
			_tick_left = float(spec.get("tick", 0.5))
			_apply(spec["tick_fx"])
	if age >= float(spec.get("secs", 3.0)):
		_apply(spec.get("end", {}))
		_end()


func _apply(fx):
	if fx.is_empty() or not Unit.valid(b) or not Unit.valid(a):
		return
	var o = Vector3(a.global_position.x, 0, a.global_position.z)
	SkillVfx.hit_spark(arena, color, b.global_position)
	Skills.apply_enemy_fx(a, fx, b, power, {"origin": o})


func _end():
	if Unit.valid(b):
		b.status.erase("tether")
	queue_free()
