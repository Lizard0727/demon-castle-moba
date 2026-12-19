class_name UnitAnim
extends RefCounted
## Animation state machine + parameter resolver for the painted-sprite units.
##
## One UnitAnim lives on every Unit that renders a sprite (see Unit._build_visual). Each visible frame
## `update(delta)` polls the unit (velocity, _swing / _cast / _hit edges, stun, recall, status) and turns it into
## eased pose channels that the puppet rig in assets/shaders/fx_sprite_anim.gdshader deforms the sprite with.
## Per-character feel (archetype + overrides) lives in assets/data/unit_anim.json, see docs/animation.md.
##
## States: idle, walk/run (speed-scaled), attack (anticipation -> strike -> recover), cast (per skill key / action),
## hit, stun, recall, spawn / respawn (rise from the ground) and death (UnitAnim.Corpse: a detached ghost of the
## sprite that plays stagger/fall/melt + ember dissolve after the Unit itself is hidden or freed by the arena).

const CFG_PATH = "res://assets/data/unit_anim.json"
const GAITS = {"biped": 0.0, "quad": 1.0, "float": 2.0, "rigid": 3.0, "slither": 4.0, "hop": 5.0}
const DEATH_STYLES = {"fall_back": 0, "fall_forward": 1, "melt": 2, "collapse": 3, "fade": 4}

static var _cfg: Dictionary = {}
static var _profiles: Dictionary = {}
static var _shadow_mesh = null
static var _shadow_mat = null
static var _ring_mesh = null
static var _ring_mat = null

# ---- uniform names (StringName literals: no per-frame allocations)
const U_A = &"u_a"
const U_B = &"u_b"
const U_C = &"u_c"
const U_D = &"u_d"
const U_E = &"u_e"
const U_F = &"u_f"
const U_G = &"u_g"
const U_SHEET = &"sheet"

var u = null                   # Unit
var mat: ShaderMaterial = null
var p: Dictionary = {}         # resolved profile
var arch = ""
var sw = 1.0                   # sprite world width / height
var sh = 2.0
var shadow: MeshInstance3D = null
var ring: MeshInstance3D = null

var t = 0.0
var t_off = 0.0
var _last = Vector3.ZERO
var _first = true
var ph = 0.0                   # walk phase (radians)
var m_s = 0.0                  # smoothed movement 0..1.3
var fdx = 0.0                  # smoothed lateral velocity -1..1
var face_dir = 1.0
var flip = 1.0
var _native = 0.0
var _step_idx = 0
var _last_dust = -10.0
var victory = 0.0              # drive from outside for a victory pose (0..1)

# Blender frame sheet (AnimSheet), empty = puppet rig only
var sheet: Dictionary = {}
var sheet_tex = null
var _sheet_cell = Vector2.ZERO
var _sheet_cols = 1.0
var _sheet_idle_fps = 10.0

# attack
var _swing_prev = 0.0
var _atk_on = false
var _atk_t = 0.0
var _atk_dur = 0.34
var _atk_pre0 = 0.0
var _pre = 0.0
var _last_atk_time = -100.0
var _flash = 0.0
var _charge = 0.0

# cast
var _cast_prev = 0.0
var _cd_prev = PackedFloat32Array()
var _skill_styles = []
var _cast_on = false
var _cast_t = 0.0
var _cast_dur = 0.45
var _cast_style = {}
var _cast_amp = 1.0
var _cast_wt = 0.0             # smoothed cast presence (eases the end)

# hit / stun / recall
var _hit_prev = 0.0
var _hit_t = 99.0
var _hit_amp = 0.0
var _hit_dir = 1.0
var _stun_w = 0.0
var _recall_w = 0.0

# spawn
var spawn_t0 = 0.0
var spawn_dur = 0.55
var was_dead = false
var _vec_cache = {}
# cached profile scalars (hot path)
var _stride = 1.2
var _a_style = "melee"
var _a_peak = 0.065
var _a_wind = 0.16
var _a_wind_body = 0.6
var _a_arm_strike = 0.4
var _a_time = 0.34
var _hit_time = 0.28
var _idle_float = 0.0
var _flip_rate = 9.0
var _spawn_respawn = 1.1
var _dust = 0.0
var _shadow_x = 0.0


# ====================================================================== config / profile resolution

static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var d = GameData.load_json(CFG_PATH)
		_cfg = d if d is Dictionary else {}
	return _cfg


static func _merge(base: Dictionary, over: Dictionary) -> Dictionary:
	var out = base.duplicate(true)
	for k in over.keys():
		if over[k] is Dictionary and out.get(k, null) is Dictionary:
			out[k] = _merge(out[k], over[k])
		else:
			out[k] = over[k]
	return out


static func _archetype_data(name: String, depth: int = 0) -> Dictionary:
	var arcs = cfg().get("archetypes", {})
	if not arcs.has(name) or depth > 6:
		return {}
	var a = arcs[name]
	if a.has("extends"):
		return _merge(_archetype_data(a["extends"], depth + 1), a)
	return a


## Archetype name for a unit: model `anim.archetype` > unit_anim.json `units` > hero role > kind map.
static func archetype_for(key: String, kind: String, hero_data: Dictionary, spec: Dictionary) -> String:
	var c = cfg()
	var arcs = c.get("archetypes", {})
	var anim = spec.get("anim", {}) if spec is Dictionary else {}
	if anim is Dictionary and anim.get("archetype", "") != "" and arcs.has(anim["archetype"]):
		return anim["archetype"]
	var units = c.get("units", {})
	if units.has(key) and units[key].get("archetype", "") != "" and arcs.has(units[key]["archetype"]):
		return units[key]["archetype"]
	if kind == "hero":
		var role = str(hero_data.get("role", ""))
		for pair in c.get("role_map", []):
			if role.find(pair[0]) >= 0:
				return pair[1]
		if float(hero_data.get("range", 2.0)) > 5.0:
			return c.get("hero_ranged_default", "marksman")
		return c.get("hero_default", "humanoid_light")
	return c.get("kind_map", {}).get(kind, "humanoid_light")


## Fully merged profile (defaults <- archetype <- units[key] <- model anim block). Cached per key.
static func profile_for(key: String, kind: String, hero_data: Dictionary, spec: Dictionary) -> Dictionary:
	var arch_name = archetype_for(key, kind, hero_data, spec)
	var ck = key + "|" + kind + "|" + arch_name + "|" + str(hero_data.get("role", ""))
	if _profiles.has(ck):
		return _profiles[ck]
	var c = cfg()
	var prof = _merge(c.get("defaults", {}), _archetype_data(arch_name))
	var units = c.get("units", {})
	if units.has(key):
		var uo = units[key]
		if arch_name == "sheet_rig":
			# rendered frames already carry the pose: keep only facing / death / glow from the puppet tuning
			var keep = {}
			for k in ["flip", "death", "shadow_w", "pulse"]:
				if uo.has(k):
					keep[k] = uo[k]
			uo = keep
		prof = _merge(prof, uo)
	var anim = spec.get("anim", {}) if spec is Dictionary else {}
	if anim is Dictionary:
		for k in anim.keys():
			if k == "archetype":
				continue
			if anim[k] is Dictionary:
				prof = _merge(prof, {k: anim[k]})
			elif k == "pulse" or k == "shadow_w":
				prof[k] = anim[k]
			elif k == "float_amp":
				prof["idle"]["float"] = anim[k]
	prof["archetype"] = arch_name
	_profiles[ck] = prof
	return prof


static func eo(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0)


static func eio(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


# ====================================================================== setup

func setup(unit, material: ShaderMaterial, profile: Dictionary, w: float, h: float, p_arch: String = ""):
	u = unit
	mat = material
	p = profile
	arch = p_arch if p_arch != "" else str(profile.get("archetype", ""))
	sw = w
	sh = h
	t_off = float(unit.get_instance_id() % 997) * 0.173
	_native = float(p["flip"].get("native", 0.0)) if bool(p["flip"].get("enabled", true)) else 0.0
	face_dir = 1.0 if unit.team == 0 else -1.0
	flip = _native * face_dir if _native != 0.0 else 1.0
	spawn_dur = float(p["spawn"].get("time", 0.5))
	spawn_t0 = unit.arena.elapsed if unit.arena != null else 0.0
	_cd_prev.resize(max(unit.skills.size(), 1))
	_build_skill_styles()
	_stride = float(p["walk"]["stride"])
	_a_style = str(p["attack"].get("style", "melee"))
	_a_peak = float(p["attack"]["peak"])
	_a_wind = float(p["attack"]["wind"])
	_a_wind_body = float(p["attack"].get("wind_body", 0.6))
	_a_arm_strike = float(p["attack"].get("arm_strike", 0.4))
	_a_time = float(p["attack"]["time"])
	_hit_time = float(p["hit"]["time"])
	_idle_float = float(p["idle"]["float"])
	_flip_rate = float(p["flip"].get("rate", 9.0))
	_spawn_respawn = float(p["spawn"].get("respawn_time", 1.1))
	_dust = float(p["walk"].get("dust", 0.0))
	_shadow_x = float(p["shadow"].get("x", 0.0))
	_push_profile()
	_make_shadow()


func set_sheet(sh_data: Dictionary, tex) -> void:
	sheet = sh_data
	sheet_tex = tex
	_sheet_cell = Vector2(float(sh_data["cell_uv"][0]), float(sh_data["cell_uv"][1]))
	_sheet_cols = float(sh_data["cols"])
	_sheet_idle_fps = float(sh_data["anims"]["idle"].get("fps", 10.0))
	_put(U_SHEET, Vector4(_sheet_cell.x, _sheet_cell.y, _sheet_cols, 0.0))


## Which cell of the sheet to show this frame (same state edges as the puppet rig).
func _sheet_frame(tt: float) -> int:
	var A = sheet["anims"]
	if _cast_on and A.has("cast"):
		var ci = float(A["cast"].get("impact", 0.5))
		var skip = maxf(ci - 0.32, 0.0)   # the skill fires on the first frame: start just before the big moment
		return AnimSheet.frame(sheet, "cast", lerpf(skip, 1.0, _cast_t / maxf(_cast_dur, 0.05)))
	if A.has("attack"):
		var ai = float(A["attack"].get("impact", 0.4))
		if _atk_on:
			return AnimSheet.frame(sheet, "attack", lerpf(ai, 1.0, _atk_t / maxf(_atk_dur, 0.05)))
		if _pre > 0.03:
			return AnimSheet.frame(sheet, "attack", ai * _pre)
	if m_s > 0.12 and A.has("walk"):
		return AnimSheet.frame(sheet, "walk", ph / TAU)
	var n = float(A["idle"]["count"])
	var spd = 0.55 if _stun_w > 0.5 else 1.0
	return AnimSheet.frame(sheet, "idle", tt * _sheet_idle_fps * spd / n)


func _build_skill_styles():
	_skill_styles.clear()
	var c = cfg()
	var amap = c.get("action_styles", {})
	var keys = ["Q", "W", "E", "R"]
	var ukeys = p["cast"].get("keys", {})
	for i in range(u.skills.size()):
		var k = keys[i] if i < 4 else "R"
		var style = ""
		if ukeys.has(k):
			style = ukeys[k]
		else:
			var data = u.skills[i].get("data", {})
			style = amap.get(str(data.get("action", "burst")), "raise")
		_skill_styles.append(style)


func _push_profile():
	var P = p
	var idle = P["idle"]
	var wk = P["walk"]
	var at = P["attack"]
	var ca = P["cast"]
	var ht = P["hit"]
	var st = P["stun"]
	var de = P["death"]
	var gait = float(GAITS.get(str(wk.get("gait", "biped")), 0.0))
	var s = mat.set_shader_parameter
	s.call(&"p_idle", Vector4(idle["breath"], idle["sway"], idle["sway_speed"], idle["float"]))
	s.call(&"p_wave", Vector4(idle["wave"], idle["wave_speed"], idle.get("slither", 0.0), float(P.get("pulse", 0.0))))
	s.call(&"p_walk1", Vector4(wk["lift"], wk["swing"], wk["bob"], wk["lean"]))
	s.call(&"p_walk2", Vector4(wk["hip"], wk["head_lag"], wk["stomp"], gait))
	s.call(&"p_walk3", Vector4(wk["roll"], wk.get("pitch", 0.0), wk.get("hop", 0.0), wk.get("hop_stretch", 0.0)))
	s.call(&"p_atk1", Vector4(at["lunge"], at["lean"], at["dip"], at["reach"]))
	s.call(&"p_atk2", Vector4(at["rot"], at["twist"], at.get("recoil", 0.0), at.get("kick", 0.0)))
	s.call(&"p_cast", Vector4(ca["rise"], ca["arm"], ca["crouch"], ca["glow"]))
	s.call(&"p_hit", Vector4(ht["recoil"], ht["squash"], ht["head"], 0.0))
	s.call(&"p_stun", Vector4(st["wobble"], st["slump"], 0.0, 0.0))
	var z = P["zones"]
	s.call(&"p_zone", Vector4(z[0], z[1], 0.0, 0.0))
	s.call(&"p_death", Vector4(float(DEATH_STYLES.get(str(de.get("style", "fall_back")), 0)), 1.4, 0.0, float(de.get("bias", -0.45))))
	s.call(&"p_fx", Color.html(str(de.get("color", "#7fe8c8"))))
	s.call(&"p_rig", Vector4(float(P.get("rigid", 0.0)), float(P.get("arm_side", 0.0)), 0.0, 0.0))
	s.call(&"u_a", Vector4(0, 0, 0, 0))
	s.call(&"u_e", Vector4(0, flip, 0, 0.0))


func _make_shadow():
	var sd = p["shadow"]
	if float(sd.get("a", 0.5)) <= 0.0:
		return
	if _shadow_mesh == null:
		_shadow_mesh = QuadMesh.new()
		_shadow_mesh.orientation = PlaneMesh.FACE_Y
		_shadow_mesh.size = Vector2(1.0, 1.0)
		var sh_ = Shader.new()
		sh_.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled, depth_draw_never, blend_mix;\nuniform float strength = 0.5;\nvoid fragment() {\n\tvec2 c = UV * 2.0 - 1.0;\n\tfloat d = length(c);\n\tfloat a = smoothstep(1.0, 0.15, d);\n\tALBEDO = vec3(0.0);\n\tALPHA = a * a * strength;\n}\n"
		_shadow_mat = ShaderMaterial.new()
		_shadow_mat.shader = sh_
		_shadow_mat.render_priority = -4
	shadow = MeshInstance3D.new()
	shadow.mesh = _shadow_mesh
	shadow.material_override = _shadow_mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.position = Vector3(0, 0.03, 0.0)
	u.add_child(shadow)
	_shadow_scale(1.0)


var _shadow_base = Vector2.ONE


func _shadow_scale(k: float):
	if shadow == null:
		return
	var sd = p["shadow"]
	var d = sw * float(sd.get("w", 0.6))
	_shadow_base = Vector2(d, d * float(sd.get("aspect", 0.5)))
	shadow.scale = Vector3(_shadow_base.x * k, 1.0, _shadow_base.y * k)
	shadow.position.x = float(sd.get("x", 0.0))
	shadow.position.z = float(sd.get("z", 0.0))


func resync():
	_first = true


## End of a hit-stop hold (Unit.vis_hold): the unit kept moving while the pose was held, so the next frame must not
## read that distance as one frame of motion.
func hold_end():
	if u != null:
		_last = u.global_position


# ====================================================================== per-frame update

func _put(name: StringName, v: Vector4):
	if _vec_cache.get(name, null) != v:
		_vec_cache[name] = v
		mat.set_shader_parameter(name, v)


func update(delta: float):
	if delta <= 0.0 or u == null:
		return
	var arena = u.arena
	var now = arena.elapsed
	t += delta
	var pos = u.global_position
	if _first:
		_first = false
		_last = pos
		_swing_prev = u._swing
		_cast_prev = u._cast
		_hit_prev = u._hit
		for i in range(u.skills.size()):
			_cd_prev[i] = u.skills[i]["cd_left"]
	# ---- respawn after the arena revived a dead hero
	if was_dead and not u.dead:
		was_dead = false
		if u._sprite != null:
			u._sprite.visible = true
		if shadow != null:
			shadow.visible = true
		if u._bar_root != null:
			u._bar_root.visible = true
		spawn_t0 = now
		spawn_dur = _spawn_respawn
		_atk_on = false
		_cast_on = false
		_hit_amp = 0.0
		_stun_w = 0.0
		_recall_w = 0.0
		m_s = 0.0
		_last = pos
	# ---- movement
	var dx = pos.x - _last.x
	var dz = pos.z - _last.z
	_last = pos
	var dist = sqrt(dx * dx + dz * dz)
	var ref = maxf(u.speed, 1.0)
	var vmag = dist / delta
	var vx = dx / delta
	var walking = u._disp_left <= 0.0 and vmag <= ref * 2.0 and u.stun_left <= 0.0 and u.speed > 0.0
	var m_t = clampf(vmag / ref, 0.0, 1.3) if walking else 0.0
	m_s = lerpf(m_s, m_t, 1.0 - exp(-delta * (14.0 if m_t > m_s else 9.0)))
	if walking:
		ph += dist / (sh * _stride) * TAU
	var fdx_t = clampf(vx / ref, -1.0, 1.0) if walking else 0.0
	fdx = lerpf(fdx, fdx_t, 1.0 - exp(-delta * 10.0))
	var step_i = int(floor(ph / PI))
	if step_i != _step_idx:
		_step_idx = step_i
		_on_footfall(pos, now)

	# ---- events from the unit's timers
	if u._swing > _swing_prev + 0.05:
		_start_attack(now)
	if u._cast > _cast_prev + 0.05:
		_start_cast()
	if u._hit > _hit_prev + 0.5:
		_start_hit()
	for i in range(u.skills.size()):
		_cd_prev[i] = u.skills[i]["cd_left"]
	u._swing = maxf(0.0, u._swing - delta)
	u._cast = maxf(0.0, u._cast - delta)
	u._hit = maxf(0.0, u._hit - delta * 6.0)
	_swing_prev = u._swing
	_cast_prev = u._cast
	_hit_prev = u._hit

	# ---- attack channels
	var a_body = 0.0
	var a_arm = 0.0
	var c_raise = 0.0
	var c_thrust = 0.0
	var c_crouch = 0.0
	var c_shake = 0.0
	var style = _a_style
	var fl_t = 0.0
	if _atk_on:
		_atk_t += delta
		var pk = _a_peak
		var v = 0.0
		if _atk_t < pk:
			v = eo(_atk_t / pk)
			var start = -_atk_pre0
			var body_v = lerpf(start * _a_wind_body, 1.0, v)
			var arm_v = lerpf(start, _a_arm_strike, v)
			a_body = body_v
			a_arm = arm_v
		else:
			var r = eio((_atk_t - pk) / maxf(_atk_dur - pk, 0.05))
			v = 1.0 - r
			a_body = v
			a_arm = v * _a_arm_strike
			if _atk_t >= _atk_dur:
				_atk_on = false
		fl_t = maxf(0.0, 1.0 - _atk_t / 0.16)
		_pre = 0.0
		match style:
			"shoot":
				a_arm = 0.0
			"cast":
				var nrm = 1.0 / maxf(_a_arm_strike, 0.1)
				c_thrust = a_arm * nrm
				c_raise = 0.6 * maxf(a_arm * nrm, 0.0)
				a_arm = 0.0
			"lunge", "pulse":
				a_arm = 0.0
	else:
		var wind = _a_wind
		var pre_t = 0.0
		if u.atk_timer > 0.0 and u.atk_timer < wind and u.stun_left <= 0.0 and now - _last_atk_time < u.attack_interval() * 1.6 + 0.3:
			pre_t = 1.0 - u.atk_timer / wind
		if not u.wind.is_empty():   # basic-attack wind-up (Unit.try_attack): anticipation until the strike at release
			pre_t = clampf(1.0 - float(u.wind["left"]) / maxf(float(u.wind["total"]), 0.01), 0.0, 1.0)
		_pre = lerpf(_pre, pre_t, 1.0 - exp(-delta * (22.0 if pre_t > _pre else 9.0)))
		a_body = -_pre * _a_wind_body
		a_arm = -_pre
		match style:
			"shoot":
				a_arm = 0.0
				a_body = -_pre * 0.25
			"cast":
				c_raise = _pre * 0.3
				a_arm = 0.0
			"lunge", "pulse":
				a_arm = 0.0
	_flash = lerpf(_flash, fl_t, 1.0 - exp(-delta * 30.0)) if fl_t > _flash else maxf(0.0, _flash - delta * 6.0)

	# ---- cast channels
	if _cast_on:
		_cast_t += delta
		var uu = clampf(_cast_t / _cast_dur, 0.0, 1.0)
		var st = _cast_style
		var c12 = _cast_curve(str(st.get("curve", "pulse")), _cast_t, _cast_dur)
		var k = _cast_amp
		c_raise = maxf(c_raise, float(st.get("raise", 0.0)) * c12.x * k)
		c_thrust = maxf(c_thrust, float(st.get("thrust", 0.0)) * c12.x * k)
		c_crouch = float(st.get("crouch", 0.0)) * c12.y * k
		c_shake = float(st.get("shake", 0.0)) * c12.x * k
		a_body += float(st.get("body", 0.0)) * c12.y * k
		a_arm += float(st.get("arm", 0.0)) * c12.x * k
		if _cast_t >= _cast_dur or u.stun_left > 0.0:
			_cast_on = false

	# ---- hit
	_hit_t += delta
	var hv = 0.0
	if _hit_amp > 0.0:
		var tau = _hit_time * 0.45
		hv = _hit_amp * (1.0 - exp(-_hit_t / 0.025)) * exp(-_hit_t / tau)
		if _hit_t > _hit_time * 3.0:
			_hit_amp = 0.0
			hv = 0.0

	# ---- stun / recall
	_stun_w = lerpf(_stun_w, 1.0 if u.stun_left > 0.0 else 0.0, 1.0 - exp(-delta * 10.0))
	_recall_w = lerpf(_recall_w, 1.0 if u.recall_left > 0.0 else 0.0, 1.0 - exp(-delta * 4.0))
	var rw = _recall_w if _recall_w > 0.003 else 0.0
	_update_ring(rw)

	# ---- towers: charge glow while they have a target
	if u.kind == "tower" or u.kind == "seal" or u.kind == "throne":
		var tg = 1.0 if (u.tower_target != null and Unit.valid(u.tower_target)) else 0.0
		_charge = lerpf(_charge, tg, 1.0 - exp(-delta * 3.0))

	# ---- facing / turn
	var want = 0.0
	if _atk_on or _cast_on:
		want = u._atk_dir
	elif walking and absf(vx) > 0.22 * ref:
		want = signf(vx)
	if want != 0.0:
		face_dir = want
	if _native != 0.0:
		var ft = _native * face_dir
		flip = move_toward(flip, ft, _flip_rate * delta)

	# ---- spawn
	var sp = 1.0
	if spawn_dur > 0.0:
		sp = clampf((now - spawn_t0) / spawn_dur, 0.0, 1.0)
		sp = eo(sp) if sp < 1.0 else 1.0

	# ---- push to the shader
	var tt = t + t_off
	_put(U_A, Vector4(tt, m_s, ph, fdx))
	_put(U_B, Vector4(clampf(a_body, -1.5, 1.5), u._atk_dir, hv, _hit_dir))
	_put(U_C, Vector4(clampf(a_arm, -1.5, 1.5), c_raise, c_thrust, c_crouch))
	_put(U_D, Vector4(c_shake, _stun_w, rw, victory))
	_put(U_E, Vector4(0.0, flip, clampf(u._flash / 0.1, 0.0, 1.0) * 0.55, sp))
	_put(U_G, Vector4(0.0, 0.0, _flash * 0.9 + _charge * 0.22, 0.0))
	if not sheet.is_empty():
		# a disguise / form swap replaces the texture: fall back to sampling it whole
		if mat.get_shader_parameter(&"tex") == sheet_tex:
			_put(U_SHEET, Vector4(_sheet_cell.x, _sheet_cell.y, _sheet_cols, float(_sheet_frame(tt))))
		else:
			_put(U_SHEET, Vector4.ZERO)

	# ---- ground shadow: squashes with the steps, shrinks while lifted, follows the spawn
	if shadow != null:
		var lift = rw * 0.2 * sh + _idle_float * (1.0 + sin(tt * 1.7))
		lift = lift / sh
		var sq = 1.0 + 0.1 * absf(sin(ph)) * m_s
		var k = sq / (1.0 + lift * 0.9) * (0.4 + 0.6 * sp)
		shadow.scale = Vector3(_shadow_base.x * k, 1.0, _shadow_base.y * k)
		shadow.position.x = _shadow_x


func _on_footfall(pos: Vector3, now: float):
	var dust = _dust
	if dust <= 0.0 or m_s < 0.6 or now - _last_dust < 0.22 or not u.visible:
		return
	_last_dust = now
	PixelFx.play(u.arena, "poof", pos, {"scale": dust, "minor": true})


func _start_attack(now: float):
	_atk_on = true
	_atk_t = 0.0
	_atk_pre0 = _pre
	_last_atk_time = now
	_atk_dur = clampf(_a_time, 0.16, maxf(0.2, u.attack_interval() * 0.9))
	face_dir = u._atk_dir


func _start_cast():
	var idx = -1
	var best = 0.03
	for i in range(u.skills.size()):
		var d = u.skills[i]["cd_left"] - _cd_prev[i]
		if d > best:
			best = d
			idx = i
	var cs = cfg().get("cast_styles", {})
	var sname = "raise"
	if idx >= 0 and idx < _skill_styles.size():
		sname = _skill_styles[idx]
	_cast_style = cs.get(sname, cs.get("raise", {}))
	var ca = p["cast"]
	_cast_dur = float(ca["time"]) * float(_cast_style.get("time", 1.0))
	_cast_amp = float(ca.get("amp", 1.0))
	if idx == 3:
		_cast_amp *= 1.25
		_cast_dur *= 1.3
	if str(_cast_style.get("curve", "")) == "hold" and u.status.has("channel_root"):
		_cast_dur = maxf(_cast_dur, float(u.status["channel_root"].get("left", _cast_dur)))
	_cast_on = true
	_cast_t = 0.0
	_atk_on = false
	face_dir = u._atk_dir


func _cast_curve(curve: String, tm: float, dur: float) -> Vector2:
	var x = clampf(tm / dur, 0.0, 1.0)
	match curve:
		"snap":
			var c = eo(x / 0.2) if x < 0.2 else 1.0 - eio((x - 0.2) / 0.8)
			return Vector2(c, c)
		"slam":
			var r = eo(x / 0.45) if x < 0.45 else 1.0 - eo((x - 0.45) / 0.15)
			var k = 0.0 if x < 0.45 else (eo((x - 0.45) / 0.12) if x < 0.6 else 1.0 - eio((x - 0.6) / 0.4))
			return Vector2(r, k)
		"surge":
			var k2 = eo(x / 0.4) if x < 0.4 else 1.0 - eo((x - 0.4) / 0.12)
			var r2 = 0.0 if x < 0.35 else (eo((x - 0.35) / 0.2) if x < 0.55 else 1.0 - eio((x - 0.55) / 0.45))
			return Vector2(r2, k2)
		"hold":
			var up = eio(tm / 0.25)
			var dn = eio((dur - tm) / 0.25)
			var c3 = minf(up, dn)
			return Vector2(c3, c3)
		_:
			var c4 = eo(x / 0.3) if x < 0.3 else 1.0 - eio((x - 0.3) / 0.7)
			return Vector2(c4, c4)


func _start_hit():
	var sc = float(p["hit"].get("scale", 1.0))
	if sc <= 0.0:
		return
	var gap = _hit_t
	_hit_t = 0.0
	_hit_amp = sc * (0.4 if gap < 0.15 else 1.0)
	var at = u.last_attacker
	if at != null and is_instance_valid(at):
		var d = at.global_position.x - u.global_position.x
		_hit_dir = 1.0 if d >= 0.0 else -1.0
	else:
		_hit_dir = face_dir


func _update_ring(rw: float):
	if rw <= 0.0:
		if ring != null and ring.visible:
			ring.visible = false
		return
	if ring == null:
		if _ring_mesh == null:
			_ring_mesh = QuadMesh.new()
			_ring_mesh.orientation = PlaneMesh.FACE_Y
			_ring_mesh.size = Vector2(2.4, 2.4)
			var sh_ = Shader.new()
			sh_.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled, depth_draw_never, blend_add;\nuniform vec4 col : source_color = vec4(0.45, 0.8, 1.0, 1.0);\nvoid fragment() {\n\tvec2 c = UV * 2.0 - 1.0;\n\tfloat r = length(c);\n\tfloat a = atan(c.y, c.x) + TIME * 1.6;\n\tfloat ring1 = smoothstep(0.03, 0.0, abs(r - 0.92)) + smoothstep(0.02, 0.0, abs(r - 0.7)) * 0.7;\n\tfloat ticks = step(0.5, fract(a * 12.0 / 6.2831)) * smoothstep(0.05, 0.0, abs(r - 0.82)) * 0.9;\n\tfloat tri = smoothstep(0.03, 0.0, abs(r * cos(fract(a * 3.0 / 6.2831) * 6.2831 / 3.0 - 3.14159 / 3.0) - 0.55));\n\tfloat glow = smoothstep(1.0, 0.0, r) * 0.18;\n\tfloat m = (ring1 + ticks + tri * 0.8 + glow) * step(r, 1.0);\n\tALBEDO = col.rgb * (0.6 + 0.4 * sin(TIME * 5.0));\n\tALPHA = clamp(m, 0.0, 1.0) * col.a;\n}\n"
			_ring_mat = ShaderMaterial.new()
			_ring_mat.shader = sh_
			_ring_mat.render_priority = -2
		ring = MeshInstance3D.new()
		ring.mesh = _ring_mesh
		ring.material_override = _ring_mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = Vector3(0, 0.07, 0)
		u.add_child(ring)
	ring.visible = true
	var k = rw * (1.0 + 0.04 * sin(t * 6.0))
	ring.scale = Vector3(k, 1.0, k)


# ====================================================================== death (detached ghost)

## Called from Unit when it dies (before the arena hides / frees it): spawns the death ghost and hides the live sprite.
func on_died(killer):
	was_dead = true
	if u._sprite == null:
		return
	var kind = u.kind
	if kind == "tower" or kind == "seal" or kind == "throne":
		return
	var parent = u.get_parent()
	if parent == null or not u.is_inside_tree():
		return
	var show = u.visible and not u._visual_skipped
	u._sprite.visible = false
	if shadow != null:
		shadow.visible = false
	if ring != null:
		ring.visible = false
	if u._bar_root != null and kind != "hero":
		u._bar_root.visible = false
	if not show:
		return
	var hd = face_dir
	if killer != null and is_instance_valid(killer):
		hd = 1.0 if killer.global_position.x >= u.global_position.x else -1.0
	var c = Corpse.new()
	c.start(self, hd)
	parent.add_child(c)
	c.global_position = u.global_position


class Corpse extends Node3D:
	var mi: MeshInstance3D
	var m: ShaderMaterial
	var prof: Dictionary
	var T = 1.2
	var tm = 0.0
	var style = 0
	var fdir = 1.0
	var hdir = 1.0
	var ph0 = 0.0
	var m0 = 0.0
	var t0 = 0.0
	var fdx0 = 0.0
	var flipv = 1.0
	var shadow_n: MeshInstance3D
	var shadow_base = Vector3.ONE
	var embers: CPUParticles3D = null
	var ember_t = 0.0
	var _hit_dir_ = 1.0

	func start(anim, hd):
		var uu = anim.u
		prof = anim.p
		var de = prof["death"]
		T = float(de.get("time", 1.2))
		style = int(UnitAnim.DEATH_STYLES.get(str(de.get("style", "fall_back")), 0))
		hdir = hd
		fdir = -hd if style != 1 else hd
		m0 = anim.m_s
		ph0 = anim.ph
		t0 = anim.t + anim.t_off
		fdx0 = anim.fdx
		flipv = anim.flip
		m = uu._sprite_mat.duplicate()
		mi = MeshInstance3D.new()
		mi.mesh = uu._sprite.mesh
		mi.material_override = m
		mi.extra_cull_margin = 3.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		if anim.shadow != null:
			shadow_n = MeshInstance3D.new()
			shadow_n.mesh = anim.shadow.mesh
			shadow_n.material_override = anim.shadow.material_override
			shadow_n.position = anim.shadow.position
			shadow_base = anim.shadow.scale
			shadow_n.scale = shadow_base
			shadow_n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(shadow_n)
		var n_emb = int(de.get("embers", 0))
		if n_emb > 0 and Settings.vfx_quality() > 0:
			embers = CPUParticles3D.new()
			embers.amount = n_emb
			embers.lifetime = maxf(0.6, T * 0.55)
			embers.one_shot = true
			embers.explosiveness = 0.35
			embers.emitting = false
			embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			embers.emission_box_extents = Vector3(anim.sw * 0.28, anim.sh * 0.32, 0.05)
			embers.position = Vector3(0, anim.sh * 0.45, 0.0)
			embers.direction = Vector3(0, 1, 0)
			embers.spread = 35.0
			embers.initial_velocity_min = 0.4
			embers.initial_velocity_max = 1.5
			embers.gravity = Vector3(0, 0.6, 0)
			embers.scale_amount_min = 0.5
			embers.scale_amount_max = 1.2
			var q = QuadMesh.new()
			q.size = Vector2(0.07, 0.07)
			var sm = StandardMaterial3D.new()
			sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			sm.vertex_color_use_as_albedo = true
			q.material = sm
			embers.mesh = q
			var col = Color.html(str(de.get("color", "#7fe8c8")))
			var g = Gradient.new()
			g.set_color(0, Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 1.0))
			g.set_color(1, Color(col.r, col.g, col.b, 0.0))
			embers.color_ramp = g
			add_child(embers)
		_apply(0.0)

	func _process(delta):
		tm += delta
		if tm >= T:
			queue_free()
			return
		_apply(tm / T)
		if embers != null and not embers.emitting and ember_t == 0.0 and tm > T * 0.35:
			ember_t = 1.0
			embers.emitting = true

	func _apply(x: float):
		var de = prof["death"]
		var stag = 0.0
		var fall = 0.0
		var melt = 0.0
		var dis = 0.0
		var stg = float(de.get("stagger", 0.18))
		var sx = clampf(x / maxf(stg, 0.02), 0.0, 1.0)
		match style:
			0, 1:
				stag = sin(sx * PI * 1.5) * (1.0 - sx * 0.3) * 1.0
				var fx = clampf((x - stg * 0.6) / 0.4, 0.0, 1.0)
				fall = fx * fx if fx < 0.78 else 1.0 - 0.06 * sin((fx - 0.78) / 0.22 * PI) * (1.0 - fx * 0.0)
				if fx < 0.78:
					fall = (fx / 0.78) * (fx / 0.78) * 0.94
				else:
					fall = 0.94 + 0.06 * UnitAnim.eo((fx - 0.78) / 0.22) - 0.05 * sin((fx - 0.78) / 0.22 * PI)
				dis = clampf((x - 0.55) / 0.45, 0.0, 1.0)
			2:
				stag = sin(sx * PI * 1.5) * 0.6
				melt = UnitAnim.eo(x / 0.55)
				dis = clampf((x - 0.45) / 0.55, 0.0, 1.0)
			3:
				stag = sin(sx * PI * 2.0) * 0.8
				melt = UnitAnim.eio(x / 0.6) * 0.8
				fall = UnitAnim.eio(x / 0.5) * 0.35
				dis = clampf((x - 0.5) / 0.5, 0.0, 1.0)
			_:
				dis = clampf(x / 0.95, 0.0, 1.0)
				stag = sin(clampf(x / 0.2, 0.0, 1.0) * PI * 2.0) * 0.4
		var mv = m0 * exp(-tm * 9.0)
		var flash = maxf(0.0, 1.0 - tm / 0.12) * 0.5
		m.set_shader_parameter(&"u_a", Vector4(t0 + tm, mv, ph0, fdx0 * exp(-tm * 9.0)))
		m.set_shader_parameter(&"u_b", Vector4(0.0, hdir, maxf(0.0, 1.0 - tm / 0.18), hdir))
		m.set_shader_parameter(&"u_c", Vector4(0, 0, 0, 0))
		m.set_shader_parameter(&"u_d", Vector4(0, 0, 0, 0))
		m.set_shader_parameter(&"u_e", Vector4(stag, flipv, flash, 1.0))
		m.set_shader_parameter(&"u_f", Vector4(fall, melt, dis, fdir))
		m.set_shader_parameter(&"u_g", Vector4(0, 0, 0, 0))
		if shadow_n != null:
			var k = 1.0 - 0.85 * dis
			shadow_n.scale = Vector3(shadow_base.x * k, 1.0, shadow_base.z * k)
