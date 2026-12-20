class_name VfxExtE
extends RefCounted
## Skill VFX of the crossover heroes 司空曜 (starlight: cyan 垂星引 / crimson 斥星潮 cores, violet-gold 交食星炮 beam, 星图 field) and
## 墨渊 (ink wash: black / grey alpha-blended ink, white crows, 墨山碑 stele, 夔牛 and 刑天 ink silhouettes). Reached through
## SkillVfx.play's default branch, so every style is mirrored to online clients by the existing "svfx" net tap. Purely cosmetic.
## Built on SkillVfx's ground / shell / particle helpers (same caps: VfxStyle max_live_ground / max_live_particles) plus a few
## alpha-blended Sprite3D ink textures (assets/vfx/fx_ink_*.png). Long-lived looks take `dur` from the caller (zones are bare).

const TEX := {
	"kui": "res://assets/vfx/fx_ink_kui.png",
	"crow": "res://assets/vfx/fx_ink_crow.png",
	"blot": "res://assets/vfx/fx_ink_blot.png",
	"axe": "res://assets/vfx/fx_ink_axe.png",
	"star": "res://assets/vfx/fx_star_glint.png",
	"rock": "res://assets/vfx/fx_ink_rock.png",
}
const CYAN := Color(0.35, 0.85, 1.0)
const CRIMSON := Color(1.0, 0.22, 0.25)
const VIOLET := Color(0.7, 0.35, 1.0)
const GOLD := Color(1.0, 0.82, 0.4)
const INK := Color(0.07, 0.07, 0.09)
const PAPER := Color(0.92, 0.9, 0.85)

static var _tex_cache := {}


## Dispatch from SkillVfx.play. Returns false for unknown styles (SkillVfx then falls back to its nova).
static func play(arena, style: String, color: Color, acc: Color, p: Dictionary) -> bool:
	var c = p.get("center", p.get("origin", Vector3.ZERO))
	var r = float(p.get("radius", 1.5))
	var dur = float(p.get("dur", 1.0))
	var dir = p.get("dir", Vector3.FORWARD)
	match style:
		"star_core":
			_star_core(arena, c, r, dur)
		"star_collapse":
			_star_collapse(arena, c, r)
		"star_repulse":
			_repulse(arena, p.get("from", c), p.get("to", c + dir * 7.0), float(p.get("width", 2.4)))
		"hollow_purple":
			_hollow(arena, p.get("from", c), p.get("to", c + dir * 11.0), float(p.get("width", 2.0)))
		"star_domain":
			_domain(arena, c, r, dur)
		"star_shell":
			_shell_on(arena, c, r)
		"star_ripple":
			_ripple(arena, c, dir)
		"star_shatter":
			_shatter(arena, c, r)
		"fusion_ready":
			_fusion(arena, c, r)
		"stasis":
			_stasis(arena, c, dur)
		"ink_pool":
			_ink_disc(arena, c, r, dur, 0.55)
		"ink_veil":
			_ink_splash(arena, c, 0.9, 6)
		"ink_soul":
			_soul(arena, c)
		"ink_blink":
			_ink_blink(arena, p.get("from", c), p.get("to", c))
		"ink_dive":
			_ink_dive(arena, c, dur)
		"kui_charge":
			_kui(arena, p.get("from", c), p.get("to", c + dir * 7.0), float(p.get("width", 2.2)), float(p.get("secs", 0.5)))
		"stele_rise":
			_stele_rise(arena, c, r)
		"crows":
			_crows(arena, c, r)
		"ink_sea":
			_ink_sea(arena, c, r, dur)
		"wall_impact":
			_wall_impact(arena, c, color)
		"knockup":
			_knockup(arena, c)
		"axe_cleave":
			_axe(arena, c, r, dir)
		"xingtian_rise":
			_xingtian_rise(arena, c, r)
		_:
			return false
	return true


# ------------------------------------------------------------------ helpers

static func _tex(key: String) -> Texture2D:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var path = TEX.get(key, "")
	var t = load(path) if path != "" and ResourceLoader.exists(path) else null
	_tex_cache[key] = t
	return t


## Alpha-blended billboard (or ground-flat when `flat`) sprite that fades in/out over `life`.
static func _sprite(arena, key: String, pos: Vector3, size: float, life: float, tint: Color, flat := false, yaw := 0.0) -> Sprite3D:
	var t = _tex(key)
	if t == null:
		return null
	var s = Sprite3D.new()
	s.texture = t
	s.pixel_size = size / maxf(float(t.get_width()), 1.0)
	s.shaded = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	s.transparent = true
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.modulate = Color(tint.r, tint.g, tint.b, 0.0)
	if flat:
		s.axis = Vector3.AXIS_Y
		s.rotation.y = yaw
	else:
		s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	s.position = pos
	s.render_priority = 1
	arena.add_child(s)
	var tw = arena.create_tween()
	tw.tween_property(s, "modulate:a", tint.a, minf(0.12, life * 0.25))
	tw.tween_interval(maxf(life - 0.4, 0.05))
	tw.tween_property(s, "modulate:a", 0.0, minf(0.35, life * 0.4))
	tw.tween_callback(s.queue_free)
	return s


## Ink (dark, alpha-blended) ground disc via the shared ground shader with glow 0.
static func _ink_disc(arena, c: Vector3, r: float, life: float, alpha: float, mode := 0, runes := 0) -> void:
	var m = SkillVfx._ground(arena, c, r, INK, Color(0.3, 0.3, 0.34), {"mode": mode, "life": life, "alpha": alpha, "runes": runes, "soft": 0.45, "rim": 0.03, "spin": 0.08, "y": 0.08, "fade": minf(0.6, life * 0.3), "prio": -4, "fill_time": 0.3 if r > 5.0 else 0.0})   # big seas: full-body ink spreading out
	if m != null:
		m.material_override.set_shader_parameter("glow", 0.0)


static func _ink_splash(arena, c: Vector3, r: float, n: int) -> void:
	for i in n:
		var a = TAU * float(i) / n + randf() * 0.6
		var p = c + Vector3(cos(a), 0, sin(a)) * r * randf_range(0.3, 1.0)
		_sprite(arena, "blot", Vector3(p.x, 0.12, p.z), r * randf_range(0.5, 0.9), 0.7, Color(1, 1, 1, 0.75), true, randf() * TAU)


# ------------------------------------------------------------------ 司空曜

static func _star_core(arena, c: Vector3, r: float, dur: float) -> void:
	SkillVfx._res()
	SkillVfx._ground(arena, c, r, CYAN.darkened(0.3), Color(0.75, 0.95, 1.0), {"mode": 0, "life": dur, "alpha": 0.3, "runes": 8, "spin": -0.9, "soft": 0.3, "pulse": 6.0, "y": 0.1})
	SkillVfx._ground(arena, c, r * 0.45, Color(0.1, 0.25, 0.5), CYAN.darkened(0.3), {"mode": 0, "life": dur, "alpha": 0.45, "runes": 4, "spin": 1.6, "soft": 0.5, "y": 0.12, "deco": true})
	var core = SkillVfx._shell(arena, SkillVfx._hemi, Vector3(c.x, 0.9, c.z), Vector3.ONE * 0.2, Color(0.06, 0.16, 0.36), CYAN.darkened(0.2), {"mode": 0, "life": dur, "alpha": 0.6, "fade": 0.3})
	if core != null:
		var tw = arena.create_tween()
		tw.tween_property(core, "scale", Vector3.ONE * 0.75, 0.25).set_ease(Tween.EASE_OUT)
		tw.tween_property(core, "scale", Vector3.ONE * 0.45, dur - 0.25).set_ease(Tween.EASE_IN)
	SkillVfx._particles(arena, Vector3(c.x, 0.7, c.z), CYAN.darkened(0.4), 22, minf(dur, 1.6), {"emit_radius": r, "speed": 0.4, "radial": -r * 1.6, "orbit": 1.8, "size": 0.13, "explosiveness": 0.1, "glow": 0.3})
	_sprite(arena, "star", Vector3(c.x, 1.0, c.z), 1.0, dur, Color(0.5, 0.75, 1.0, 0.5))
	SkillVfx._flash_light(arena, CYAN, c, 1.2, dur)


static func _star_collapse(arena, c: Vector3, r: float) -> void:
	SkillVfx._ground(arena, c, r * 1.1, CYAN, Color(1, 1, 1), {"mode": 1, "life": 0.45, "alpha": 0.5, "r0": 0.05, "y": 0.15})
	SkillVfx._flare(arena, Vector3(c.x, 1.0, c.z), Color(0.35, 0.65, 0.95), 2.2, 0.3)
	SkillVfx._particles(arena, Vector3(c.x, 1.0, c.z), Color(0.7, 0.95, 1.0), 36, 0.5, {"speed": 7.0, "size": 0.18, "gravity": Vector3(0, -3, 0)})
	SkillVfx._flash_light(arena, CYAN, c, 1.8, 0.4)


static func _repulse(arena, a: Vector3, b: Vector3, w: float) -> void:
	SkillVfx._res()
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var len = maxf(d.length(), 0.5)
	var yaw = atan2(d.x, d.z)
	var mid = (a + b) * 0.5
	# crimson cone wave: a widening ribbon plus three pressure rings travelling down the path
	SkillVfx._shell(arena, SkillVfx._plane, Vector3(mid.x, 0.5, mid.z), Vector3(w * 0.6, 1.0, len * 0.5), CRIMSON, GOLD, {"mode": 2, "life": 0.45, "alpha": 1.0, "yaw": yaw, "head": 1.0, "fade": 0.35})
	for i in 3:
		var p = a.lerp(b, 0.35 + 0.3 * i)
		var tw = arena.create_tween()
		tw.tween_interval(0.06 * i)
		tw.tween_callback(func(): SkillVfx._ground(arena, p, w * (0.6 + 0.25 * i), CRIMSON, GOLD, {"mode": 1, "life": 0.35, "alpha": 0.85, "r0": 0.3, "y": 0.15}))
	SkillVfx._flare(arena, Vector3(a.x, 1.0, a.z) + d.normalized() * 0.9, CRIMSON, 2.2, 0.3)
	SkillVfx._particles(arena, Vector3(mid.x, 0.8, mid.z), CRIMSON.lerp(GOLD, 0.3), int(len * 4.0), 0.5, {"box": Vector3(w * 0.3, 0.4, len * 0.45), "dir": d.normalized(), "spread": 25.0, "speed": 7.0, "size": 0.16, "explosiveness": 0.8})
	SkillVfx._flash_light(arena, CRIMSON, b, 2.2, 0.4)


static func _hollow(arena, a: Vector3, b: Vector3, w: float) -> void:
	SkillVfx._res()
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var nd = d.normalized() if d.length() > 0.05 else Vector3.FORWARD
	var side = nd.cross(Vector3.UP)
	var meet = a + nd * 1.4
	# the Q and W cores swing in from both sides and collide, then the violet-gold 交食星炮 beam fires
	for k in [[CYAN, 1.0], [CRIMSON, -1.0]]:
		var s0 = meet + side * 1.4 * float(k[1])
		var core = SkillVfx._shell(arena, SkillVfx._hemi, Vector3(s0.x, 1.1, s0.z), Vector3.ONE * 0.35, k[0], Color.WHITE, {"mode": 0, "life": 0.3, "alpha": 1.0, "fade": 0.1})
		if core != null:
			arena.create_tween().tween_property(core, "position", Vector3(meet.x, 1.1, meet.z), 0.22).set_ease(Tween.EASE_IN)
	var tw = arena.create_tween()
	tw.tween_interval(0.22)
	tw.tween_callback(func():
		SkillVfx._flare(arena, Vector3(meet.x, 1.1, meet.z), Color(0.95, 0.85, 1.0), 4.0, 0.4)
		SkillVfx._beam(arena, VIOLET, GOLD, meet, b, w * 1.6)
		SkillVfx._beam(arena, Color(1.0, 0.9, 0.6), Color.WHITE, meet, b, w * 0.6)
		var mid = (meet + b) * 0.5
		var len = meet.distance_to(b)
		SkillVfx._ground(arena, mid, 1.0, VIOLET, GOLD, {"mode": 3, "life": 0.6, "alpha": 0.8, "sx": w * 0.7, "sz": len * 0.5, "yaw": atan2(nd.x, nd.z), "y": 0.12})
		SkillVfx._particles(arena, Vector3(mid.x, 1.1, mid.z), VIOLET.lerp(GOLD, 0.5), int(len * 3.0), 0.6, {"box": Vector3(w * 0.3, 0.3, len * 0.45), "spread": 180.0, "speed": 2.5, "size": 0.2, "explosiveness": 0.9})
		SkillVfx._flash_light(arena, VIOLET, b, 3.0, 0.5))


static func _domain(arena, c: Vector3, r: float, dur: float) -> void:
	SkillVfx._res()
	# night-sky disc (dark indigo, alpha blended) + bright star rim + slow rune wheel + twinkling stars rising
	var sky = SkillVfx._ground(arena, c, r, Color(0.05, 0.04, 0.16), Color(0.6, 0.5, 1.0), {"mode": 0, "life": dur, "alpha": 0.85, "runes": 12, "spin": 0.12, "soft": 0.12, "rim": 0.05, "y": 0.07, "fade": 0.4, "prio": -4})
	if sky != null:
		sky.material_override.set_shader_parameter("glow", 0.15)
		sky.material_override.set_shader_parameter("body", 1.0)
	SkillVfx._ground(arena, c, r, VIOLET, GOLD, {"mode": 1, "life": 0.7, "alpha": 1.0, "r0": 0.05, "y": 0.15})
	var dome = SkillVfx._shell(arena, SkillVfx._hemi, Vector3(c.x, 0.0, c.z), Vector3.ONE * r * 0.2, Color(0.25, 0.2, 0.6), GOLD, {"mode": 0, "life": dur, "alpha": 0.22, "fade": 0.5})
	if dome != null:
		arena.create_tween().tween_property(dome, "scale", Vector3(r, r * 0.55, r), 0.45).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	var n = 10 if Settings.vfx_quality() >= 1 else 4
	for i in n:
		var a = randf() * TAU
		var p = c + Vector3(cos(a), 0, sin(a)) * r * sqrt(randf()) * 0.9
		var tw = arena.create_tween()
		tw.tween_interval(randf() * 0.6)
		tw.tween_callback(func(): _sprite(arena, "star", Vector3(p.x, randf_range(1.2, 3.5), p.z), randf_range(0.5, 1.1), dur - 0.6, Color(0.85, 0.85, 1.0, 0.9)))
	SkillVfx._particles(arena, Vector3(c.x, 0.3, c.z), Color(0.8, 0.75, 1.0), 48, minf(dur, 2.0), {"emit_radius": r * 0.9, "dir": Vector3(0, 1, 0), "spread": 10.0, "speed": 1.2, "size": 0.12, "explosiveness": 0.1})
	SkillVfx._flash_light(arena, VIOLET, c, 3.0, 0.8)


static func _shell_on(arena, c: Vector3, r: float) -> void:
	var s = SkillVfx._shell(arena, SkillVfx._hemi, Vector3(c.x, 0.0, c.z), Vector3.ONE * r * 0.5, CYAN, Color.WHITE, {"mode": 0, "life": 0.7, "alpha": 0.5, "fade": 0.4})
	if s != null:
		arena.create_tween().tween_property(s, "scale", Vector3(r, r * 1.3, r), 0.3).set_ease(Tween.EASE_OUT)
	SkillVfx._particles(arena, Vector3(c.x, 1.0, c.z), CYAN, 16, 0.6, {"emit_radius": r, "speed": 0.5, "orbit": 1.2, "size": 0.12})


static func _ripple(arena, c: Vector3, dir: Vector3) -> void:
	# the stalled bullet: a frozen glint with a hexagon-ish ripple facing the shooter, fading over the 0.5 s stall
	SkillVfx._res()
	var yaw = atan2(dir.x, dir.z)
	var s = SkillVfx._shell(arena, SkillVfx._plane, Vector3(c.x, 1.1, c.z), Vector3(0.9, 1.0, 0.9), CYAN, Color.WHITE, {"mode": 0, "life": 0.55, "alpha": 0.8, "yaw": yaw, "fade": 0.3})
	if s != null:
		s.rotation.x = PI * 0.5
	_sprite(arena, "star", Vector3(c.x, 1.1, c.z), 0.7, 0.55, Color(0.8, 0.97, 1.0, 1.0))
	SkillVfx._particles(arena, Vector3(c.x, 1.1, c.z), CYAN, 8, 0.5, {"speed": 0.6, "size": 0.1})


static func _shatter(arena, c: Vector3, r: float) -> void:
	SkillVfx._particles(arena, Vector3(c.x, 1.1, c.z), CYAN.lerp(Color.WHITE, 0.4), 30, 0.6, {"speed": 5.0, "size": 0.14, "gravity": Vector3(0, -6, 0)})
	SkillVfx._ground(arena, c, r, CYAN, Color.WHITE, {"mode": 1, "life": 0.4, "alpha": 0.8, "r0": 0.4, "y": 0.14})


static func _fusion(arena, c: Vector3, r: float) -> void:
	SkillVfx._ground(arena, c, r, VIOLET, GOLD, {"mode": 0, "life": 0.9, "alpha": 0.5, "runes": 6, "spin": 1.2, "y": 0.11, "deco": true})
	SkillVfx._ground(arena, c, r * 1.2, GOLD, VIOLET, {"mode": 1, "life": 0.5, "alpha": 0.9, "r0": 0.3, "y": 0.15})
	SkillVfx._particles(arena, Vector3(c.x, 0.4, c.z), VIOLET.lerp(GOLD, 0.5), 22, 0.8, {"emit_radius": r * 0.8, "dir": Vector3(0, 1, 0), "spread": 12.0, "speed": 3.0, "size": 0.16, "explosiveness": 0.4})


static func _stasis(arena, c: Vector3, dur: float) -> void:
	SkillVfx._res()
	for i in 3:
		var ring = SkillVfx._ground(arena, Vector3(c.x, 0, c.z), 0.8 + 0.15 * i, VIOLET, GOLD, {"mode": 0, "life": dur, "alpha": 0.7, "runes": 6, "spin": 0.6 * (1 - 2 * (i % 2)), "soft": 0.1, "rim": 0.12, "y": 0.6 + 0.6 * i, "deco": false})
		if ring != null:
			ring.material_override.set_shader_parameter("body", 0.0)
	_sprite(arena, "star", Vector3(c.x, 2.4, c.z), 0.6, dur, Color(0.85, 0.75, 1.0, 0.9))


# ------------------------------------------------------------------ 墨渊

static func _soul(arena, c: Vector3) -> void:
	_sprite(arena, "blot", Vector3(c.x, 2.6, c.z), 0.9, 0.9, Color(1, 1, 1, 0.85))
	SkillVfx._particles(arena, Vector3(c.x, 0.4, c.z), Color(0.75, 0.75, 0.8), 14, 0.9, {"emit_radius": 0.6, "dir": Vector3(0, 1, 0), "spread": 10.0, "speed": 2.4, "size": 0.14, "explosiveness": 0.3})


static func _ink_blink(arena, a: Vector3, b: Vector3) -> void:
	_ink_splash(arena, a, 1.0, 4)
	_ink_splash(arena, b, 1.2, 5)
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	if d.length() > 0.3:
		var m = SkillVfx._shell(arena, SkillVfx._plane, Vector3((a.x + b.x) * 0.5, 0.6, (a.z + b.z) * 0.5), Vector3(0.6, 1.0, d.length() * 0.5), INK, Color(0.35, 0.35, 0.4), {"mode": 2, "life": 0.4, "alpha": 0.9, "yaw": atan2(d.x, d.z), "head": 1.0, "fade": 0.3})
		if m != null:
			m.material_override.set_shader_parameter("glow", 0.0)


static func _ink_dive(arena, c: Vector3, dur: float) -> void:
	_ink_disc(arena, c, 1.4, dur + 0.3, 0.85)
	_ink_splash(arena, c, 1.2, 6)
	SkillVfx._particles(arena, Vector3(c.x, 1.0, c.z), Color(0.5, 0.5, 0.55), 18, 0.5, {"emit_radius": 0.6, "dir": Vector3(0, -1, 0), "spread": 20.0, "speed": 3.0, "size": 0.18})


static func _kui(arena, a: Vector3, b: Vector3, w: float, secs: float) -> void:
	var d = Vector3(b.x - a.x, 0, b.z - a.z)
	var nd = d.normalized() if d.length() > 0.05 else Vector3.FORWARD
	var start = a + nd * 0.8
	var s = _sprite(arena, "kui", Vector3(start.x, 1.3, start.z), 3.2, secs + 0.35, Color(1, 1, 1, 0.95))
	if s != null:
		s.flip_h = nd.x < 0.0
		var tw = arena.create_tween()
		tw.tween_property(s, "position", Vector3(b.x, 1.3, b.z), secs)
	# brush-stroke wake on the ground, stamped along the path behind the beast
	var n = int(clampf(d.length() / 1.4, 2, 7))
	for i in n:
		var p = start.lerp(b, float(i) / n)
		var tw2 = arena.create_tween()
		tw2.tween_interval(secs * float(i) / n)
		tw2.tween_callback(func():
			_sprite(arena, "blot", Vector3(p.x, 0.1, p.z), w * 0.9, 1.0, Color(1, 1, 1, 0.6), true, atan2(nd.x, nd.z) + randf_range(-0.4, 0.4))
			SkillVfx._particles(arena, Vector3(p.x, 0.3, p.z), Color(0.55, 0.55, 0.6), 6, 0.6, {"speed": 1.5, "size": 0.25, "gravity": Vector3(0, 1, 0)}))


static func _stele_rise(arena, c: Vector3, r: float) -> void:
	_ink_disc(arena, c, r * 1.6, 0.9, 0.8, 1)
	_ink_splash(arena, c, r * 1.3, 6)
	SkillVfx._particles(arena, Vector3(c.x, 0.2, c.z), Color(0.6, 0.6, 0.65), 18, 0.7, {"emit_radius": r, "dir": Vector3(0, 1, 0), "spread": 25.0, "speed": 4.0, "size": 0.22, "gravity": Vector3(0, -6, 0)})


static func _crows(arena, c: Vector3, r: float) -> void:
	_ink_splash(arena, c, r * 0.6, 5)
	var n = 9 if Settings.vfx_quality() >= 1 else 5
	for i in n:
		var a = TAU * float(i) / n + randf() * 0.4
		var s = _sprite(arena, "crow", Vector3(c.x, 1.4, c.z), randf_range(0.9, 1.3), 0.75, Color(1, 1, 1, 0.95))
		if s != null:
			s.flip_h = cos(a) < 0.0
			var to = c + Vector3(cos(a), 0, sin(a)) * r * 1.15
			var tw = arena.create_tween()
			tw.tween_property(s, "position", Vector3(to.x, randf_range(1.8, 3.0), to.z), 0.6).set_ease(Tween.EASE_OUT)
	SkillVfx._ground(arena, c, r, Color(0.85, 0.85, 0.9), Color.WHITE, {"mode": 1, "life": 0.45, "alpha": 0.6, "r0": 0.2, "y": 0.15})
	SkillVfx._particles(arena, Vector3(c.x, 1.2, c.z), PAPER, 20, 0.6, {"speed": 5.0, "size": 0.12, "gravity": Vector3(0, -3, 0)})


static func _ink_sea(arena, c: Vector3, r: float, dur: float) -> void:
	_ink_disc(arena, c, r, dur, 0.75, 0, 8)
	SkillVfx._ground(arena, c, r, Color(0.5, 0.5, 0.55), PAPER, {"mode": 1, "life": 0.8, "alpha": 0.7, "r0": 0.1, "y": 0.15})
	# ink rock walls rising around the rim (the rim also stops knocked / shoved enemies)
	var n = 14 if Settings.vfx_quality() >= 1 else 8
	for i in n:
		var a = TAU * float(i) / n
		var p = c + Vector3(cos(a), 0, sin(a)) * r
		var tw = arena.create_tween()
		tw.tween_interval(0.03 * i)
		tw.tween_callback(func():
			var s = _sprite(arena, "rock", Vector3(p.x, 0.1, p.z), randf_range(2.2, 2.8), dur - 0.1, Color(0.78, 0.78, 0.82, 0.95))
			if s != null:
				s.position.y = -0.6
				arena.create_tween().tween_property(s, "position:y", 1.0, 0.35).set_ease(Tween.EASE_OUT))
	# slow boiling bubbles
	SkillVfx._particles(arena, Vector3(c.x, 0.1, c.z), Color(0.35, 0.35, 0.4), 40, minf(dur, 2.5), {"emit_radius": r * 0.85, "dir": Vector3(0, 1, 0), "spread": 8.0, "speed": 0.8, "size": 0.3, "explosiveness": 0.05})


static func _wall_impact(arena, c: Vector3, color: Color) -> void:
	SkillVfx._flare(arena, Vector3(c.x, 1.0, c.z), color.lerp(Color.WHITE, 0.4), 2.0, 0.25)
	SkillVfx._particles(arena, Vector3(c.x, 1.0, c.z), Color(0.75, 0.72, 0.68), 20, 0.5, {"speed": 4.0, "size": 0.18, "gravity": Vector3(0, -8, 0)})
	SkillVfx._ground(arena, c, 1.3, color, Color.WHITE, {"mode": 1, "life": 0.3, "alpha": 0.8, "r0": 0.3, "y": 0.15})
	SkillVfx.play(arena, "cc", Color.WHITE, {"center": c, "kind": "stun"})


static func _knockup(arena, c: Vector3) -> void:
	SkillVfx._particles(arena, Vector3(c.x, 0.2, c.z), Color(0.6, 0.6, 0.65), 16, 0.6, {"emit_radius": 0.5, "dir": Vector3(0, 1, 0), "spread": 15.0, "speed": 6.0, "size": 0.2, "gravity": Vector3(0, -9, 0)})
	SkillVfx._ground(arena, c, 1.2, Color(0.9, 0.9, 0.95), Color.WHITE, {"mode": 1, "life": 0.35, "alpha": 0.7, "r0": 0.2, "y": 0.15})


static func _axe(arena, c: Vector3, r: float, dir: Vector3) -> void:
	SkillVfx._res()
	var yaw = atan2(dir.x, dir.z)
	var s = _sprite(arena, "axe", Vector3(c.x, 0.15, c.z), r * 2.1, 0.6, Color(1, 1, 1, 0.95), true, yaw)
	if s != null:
		arena.create_tween().tween_property(s, "rotation:y", yaw - 1.2, 0.35).set_ease(Tween.EASE_OUT)
	_ink_disc(arena, c, r, 0.8, 0.6, 1)
	SkillVfx._ground(arena, c, r, Color(0.9, 0.9, 0.95), Color(1, 0.95, 0.8), {"mode": 1, "life": 0.4, "alpha": 0.8, "r0": 0.2, "y": 0.16})
	SkillVfx._particles(arena, Vector3(c.x, 0.5, c.z), Color(0.3, 0.3, 0.34), 24, 0.6, {"emit_radius": r * 0.6, "dir": Vector3(0, 1, 0), "spread": 35.0, "speed": 5.0, "size": 0.26, "gravity": Vector3(0, -7, 0)})
	SkillVfx._flash_light(arena, Color(1.0, 0.9, 0.7), c, 2.0, 0.3)
	if arena.has_method("shake"):
		pass


static func _xingtian_rise(arena, c: Vector3, r: float) -> void:
	_ink_disc(arena, c, r * 2.2, 1.6, 0.9, 0, 6)
	SkillVfx._ground(arena, c, r * 2.6, Color(0.85, 0.85, 0.9), PAPER, {"mode": 1, "life": 0.8, "alpha": 0.9, "r0": 0.1, "y": 0.16})
	SkillVfx._particles(arena, Vector3(c.x, 0.2, c.z), Color(0.2, 0.2, 0.24), 40, 1.2, {"emit_radius": r, "dir": Vector3(0, 1, 0), "spread": 20.0, "speed": 6.0, "size": 0.35, "gravity": Vector3(0, -4, 0)})
	_ink_splash(arena, c, r * 1.8, 8)
	SkillVfx._flash_light(arena, Color(0.9, 0.85, 0.8), c, 3.0, 1.0)
