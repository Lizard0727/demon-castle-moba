class_name AttackBolt
extends Node3D
## Homing basic-attack projectile of a ranged hero (docs/hit-feel.md "Wind-up and attack bolts").
## Host: `AttackBolt.launch` flies to the target at `speed` and calls `attacker.land_attack(target, dmg, extra)` on
## arrival, so every on-hit effect (damage, brand, next_attack fx, SkillExt / SkillForm / SkillExtF on_attack, the hero
## passive, item passives) happens then. It fizzles when the target dies, becomes untargetable or turns invisible
## (stealth) to the attacker. Online clients get a "bolt" net event and draw the same bolt (`AttackBolt.show_only`).
## Speeds / hit distance: match_balance.json hero.attack_bolt; per hero `bolt_speed` in the roster entry.

var arena = null
var attacker = null
var target = null
var dmg = 0.0
var extra = null
var speed = 22.0
var hit_dist = 0.45
var visual_only = false
var _life = 4.0


## Host: spawns a gameplay bolt (and mirrors its look to online clients). Returns the node.
static func launch(p_arena, p_attacker, p_target, p_dmg, p_extra, p_speed: float) -> AttackBolt:
	var b = AttackBolt.new()
	b.arena = p_arena
	b.attacker = p_attacker
	b.target = p_target
	b.dmg = p_dmg
	b.extra = p_extra
	b.speed = maxf(p_speed, 1.0)
	b.hit_dist = float(p_arena.balance["hero"].get("attack_bolt", {}).get("hit_dist", 0.45))
	var col: Color = p_attacker._color
	var from = p_attacker.global_position
	if p_arena.net_tap.is_valid() and p_target.net_id >= 0:
		p_arena.net_tap.call("bolt", from, p_target.net_id, [col, b.speed])
	b._start(from, col)
	return b


## Online client (or any cosmetic use): the same bolt with no gameplay effect.
static func show_only(p_arena, from: Vector3, p_target, col: Color, p_speed: float) -> void:
	if p_target == null or not is_instance_valid(p_target):
		return
	var b = AttackBolt.new()
	b.arena = p_arena
	b.target = p_target
	b.speed = maxf(p_speed, 1.0)
	b.visual_only = true
	b._start(from, col)


func _start(from: Vector3, col: Color) -> void:
	arena.add_child(self)
	add_to_group("attack_bolt")
	global_position = Vector3(from.x, 1.3, from.z)
	var hidden = arena.has_method("fx_hidden") and arena.fx_hidden(from) and target != null and arena.fx_hidden(target.global_position)
	if not hidden:
		_build(col)


func _build(col: Color) -> void:
	var core = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	sm.radial_segments = 10
	sm.rings = 5
	core.mesh = sm
	var cm = StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.albedo_color = col.lerp(Color.WHITE, 0.6)
	core.material_override = cm
	add_child(core)
	var glow = MeshInstance3D.new()
	var gm = SphereMesh.new()
	gm.radius = 0.24
	gm.height = 0.36
	gm.radial_segments = 10
	gm.rings = 5
	glow.mesh = gm
	glow.scale = Vector3(1.0, 1.0, 2.4)   # stretched along the flight direction (look_at below)
	glow.position = Vector3(0, 0, 0.18)
	var mm = StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mm.albedo_color = Color(col.r, col.g, col.b, 0.55)
	glow.material_override = mm
	add_child(glow)


func _aim_point() -> Vector3:
	var p = target.global_position
	return Vector3(p.x, 1.1, p.z)


func _process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0 or target == null or not is_instance_valid(target) or target.dead:
		queue_free()
		return
	if not visual_only:
		if not target.is_targetable() or (target.status.has("stealth") and is_instance_valid(attacker) and not target.visible_to(attacker)):
			queue_free()   # fizzle: untargetable / invisible
			return
	if SkillExtG.bolt_blocked(self):   # G: ranged shots from outside an AEGIS dome stop at its rim
		queue_free()
		return
	var goal = _aim_point()
	var d = goal - global_position
	var dist = d.length()
	var step = speed * delta
	if dist <= maxf(step, hit_dist):
		if not visual_only and is_instance_valid(attacker):
			attacker.land_attack(target, dmg, extra)
		queue_free()
		return
	var dn = d / dist
	global_position += dn * step
	if dn.length() > 0.01 and absf(dn.dot(Vector3.UP)) < 0.99:
		look_at(global_position + dn, Vector3.UP)   # -z faces the target, the stretched glow (+z) trails behind
