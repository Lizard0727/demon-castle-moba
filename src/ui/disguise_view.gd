class_name DisguiseView
extends RefCounted
## What the disguised hero's own side sees (哈斯塔 千面剧场 / any passive `active.kind = "disguise"`), docs/heroes_ext_d.md.
## The enemy team sees the fake look (SkillExt.visual_tick / _apply_look); the owner and allies must never mistake the
## hero for an enemy, so for viewers on the hero's own team this adds:
##   * a world marker on the hero: faint violet-gold double ring at the feet + "◈ 拟态：<敌方英雄名>" tag in the team colour;
##   * (owner only, via HudPassive) the passive slot's "拟态中" state and toasts on enter / leave / forced reveal.
## Cosmetic only. Works on host and online clients from replicated state (status "disguise" + its `as` slot from
## SkillExt.net_state "dg", end counter / reason "dn"/"dw"). Never drawn for a viewer on the fooled team.

const RING_GOLD := Color(0.95, 0.8, 0.3, 0.7)
const RING_VIOLET := Color(0.62, 0.42, 1.0, 0.45)
const TAG_OWN := Color(0.45, 0.78, 1.0)   # team colour of the local side (matches the blue team disc)

## Toast text per end reason (SkillExt._disguise_end `why`). Forced reveals say "识破".
const END_TEXT := {"absorb": "拟态被识破！（敌方的增益被骗成护盾）", "manual": "拟态解除", "attack": "拟态解除：出手现形",
	"cast": "拟态解除：施法现形", "expire": "拟态结束"}


## {as_id, as_name, as_slot, left} of a disguised hero (the impersonated enemy hero), or {} when not disguised.
static func info(u) -> Dictionary:
	if u == null or not is_instance_valid(u) or u.kind != "hero" or not u.status.has("disguise") or u.arena == null:
		return {}
	var st = u.status["disguise"]
	var slot = int(st.get("as", -1))
	var h = u.arena.hero_by_slot.get(slot, null)
	if h == null or not is_instance_valid(h):
		return {"as_id": "", "as_name": "敌方英雄", "as_slot": slot, "left": float(st.get("left", 0.0))}
	return {"as_id": str(h.hero_data.get("id", "")), "as_name": str(h.hero_data.get("name", h.unit_name)), "as_slot": slot,
		"left": float(st.get("left", 0.0))}


## True when the local viewer should see the own-side marker of `u` (u is on the viewer's team and disguised).
static func marker_visible(u) -> bool:
	return u.arena != null and u.team == u.arena.player_team and not u.dead and u.status.has("disguise")


## SkillExt.visual_tick hook: creates / updates / hides the world marker. Cheap when nothing is disguised.
static func sync_marker(u) -> void:
	var on = marker_visible(u)
	var m = u.get_meta("x_dg_marker") if u.has_meta("x_dg_marker") else null
	if not on:
		if m != null and is_instance_valid(m):
			m.visible = false
		return
	if m == null or not is_instance_valid(m):
		m = _build(u)
		u.set_meta("x_dg_marker", m)
	m.visible = true
	var d = info(u)
	var tag: Label3D = m.get_node("Tag")
	tag.text = "◈ 拟态：%s" % d.get("as_name", "")
	# above the bar and name tag (and the player's passive meter), on the camera's up axis like the sprite
	tag.global_position = OverheadLayout.head_point(u, 2.2 if u.is_player else 1.45)
	var pulse = 0.5 + 0.5 * sin(float(u.arena.elapsed) * 4.0)
	(m.get_node("Gold").material_override as StandardMaterial3D).albedo_color = Color(RING_GOLD, RING_GOLD.a * (0.6 + 0.4 * pulse))
	(m.get_node("Violet").material_override as StandardMaterial3D).albedo_color = Color(RING_VIOLET, RING_VIOLET.a * (1.0 - 0.4 * pulse))
	m.get_node("Violet").rotation.y = float(u.arena.elapsed) * 0.8


static func _build(u) -> Node3D:
	var m = Node3D.new()
	m.name = "DisguiseMarker"
	m.add_child(_ring("Gold", 0.9, 1.08, RING_GOLD, 0.05))
	m.add_child(_ring("Violet", 0.66, 0.74, RING_VIOLET, 0.06))
	var tag = Label3D.new()
	tag.name = "Tag"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.pixel_size = 0.008
	tag.font_size = 34
	tag.outline_size = 10
	tag.outline_modulate = Color(0.08, 0.05, 0.12, 0.9)
	tag.modulate = TAG_OWN
	tag.no_depth_test = true
	tag.render_priority = 7
	if ResourceLoader.exists(GameData.FONT_PATH):
		tag.font = load(GameData.FONT_PATH)
	m.add_child(tag)
	u.add_child(m)
	return m


static func _ring(nm: String, r0: float, r1: float, col: Color, y: float) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.name = nm
	var t = TorusMesh.new()
	t.inner_radius = r0
	t.outer_radius = r1
	t.rings = 24
	t.ring_segments = 6
	mi.mesh = t
	mi.scale = Vector3(1.0, 0.08, 1.0)
	mi.position = Vector3(0, y, 0)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = -1
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Owner toast for a state change, or "" when nothing changed. `memo` keeps {on, n} between calls (HudPassive).
static func toast_for(u, memo: Dictionary) -> String:
	var on = u.status.has("disguise")
	var n = int(u.passive_state.get("x_dg_n", 0))
	var out = ""
	if memo.has("on"):
		if on and not bool(memo["on"]):
			out = "进入拟态：敌方看到的是「%s」（%s 解除）" % [info(u).get("as_name", ""), Settings.key_name("passive_skill")]
		elif n > int(memo.get("n", 0)):
			out = str(END_TEXT.get(str(u.passive_state.get("x_dg_why", "")), "拟态解除"))
	memo["on"] = on
	memo["n"] = n
	return out
