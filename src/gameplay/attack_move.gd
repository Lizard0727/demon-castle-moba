extends RefCounted
## Attack-move (走 A, docs/controls.md): target rules shared by the local player (Arena input) and remote humans
## (NetHost "amove" command). Tuning in match_balance.json `controls`:
##   amove_cursor_radius  an enemy this close to the clicked point is attacked at once (nearest to the cursor wins)
##   amove_acquire_extra  while walking, the first enemy within atk_range + this is attacked (nearest to the hero)
## Units are referenced with `preload` (no class_name), like StructureRules.


static func _cfg(arena) -> Dictionary:
	return arena.balance.get("controls", {}) if arena != null else {}


static func _ok_target(u, e) -> bool:
	return e != null and is_instance_valid(e) and not e.dead and e != u and u.arena.is_enemy(u, e) and e.is_targetable() \
		and e.visible_to(u)


## Enemy nearest to the ground point `p` within amove_cursor_radius (minus the unit's own radius), or null.
static func pick_near_cursor(arena, u, p: Vector3):
	var r = float(_cfg(arena).get("amove_cursor_radius", 2.2))
	var best = null
	var best_d = r
	for e in arena.units:
		if not _ok_target(u, e):
			continue
		var d = Vector2(e.global_position.x - p.x, e.global_position.z - p.z).length() - float(e.radius)
		if d <= best_d:
			best = e
			best_d = d
	return best


## While attack-moving: the enemy nearest to the hero that is within its attack range (+ amove_acquire_extra), or null.
## Neutral monsters and structures count too (as in LoL); only targetable, visible enemies.
static func acquire(u):
	var arena = u.arena
	var reach = float(u.atk_range) + float(_cfg(arena).get("amove_acquire_extra", 0.5))
	var best = null
	var best_d = INF
	for e in arena.units:
		if not _ok_target(u, e):
			continue
		var d = u.distance_to(e) - float(e.radius)
		if d <= reach and d < best_d:
			best = e
			best_d = d
	return best


## Pending-order hint under the cursor while A waits for its click: a thin red ring (radius = amove_cursor_radius)
## with a small cross in the middle. One pooled node per arena; purely visual.
class Hint extends Node3D:
	var ring: MeshInstance3D
	var cross: MeshInstance3D

	func _init() -> void:
		var mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.32, 0.26, 0.75)
		# depth-tested like the player's own ground ring: a hero standing in the ring is drawn over it (the ring never
		# covers a sprite), the ground part of the ring still shows all round
		mat.no_depth_test = false
		mat.render_priority = -1
		ring = MeshInstance3D.new()
		var t = TorusMesh.new()
		t.inner_radius = 0.94
		t.outer_radius = 1.0
		t.rings = 48
		t.ring_segments = 4
		ring.mesh = t
		ring.material_override = mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		cross = MeshInstance3D.new()
		var b = BoxMesh.new()
		b.size = Vector3(0.5, 0.02, 0.06)
		cross.mesh = b
		cross.material_override = mat
		cross.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cross)
		var c2 = MeshInstance3D.new()
		var b2 = BoxMesh.new()
		b2.size = Vector3(0.06, 0.02, 0.5)
		c2.mesh = b2
		c2.material_override = mat
		c2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cross.add_child(c2)
		visible = false

	func show_at(p: Vector3, radius: float) -> void:
		visible = true
		global_position = Vector3(p.x, 0.06, p.z)
		ring.scale = Vector3(radius, 1.0, radius)
