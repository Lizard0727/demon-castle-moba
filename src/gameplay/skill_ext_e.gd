class_name SkillExtE
extends RefCounted
## Skill engine "E primitives" (docs/skill-schema.md "E primitives"), added with the crossover heroes 司空曜 / 墨渊
## (docs/heroes_ext_e.md, docs/spec-heroes-e.md) but generic and data-driven like Skills / SkillExt. Gameplay runs on the host;
## the *net* / hud / lit helpers are also used by online clients (ClientArena) and the HUD.
##
## Hooks (one line each): Skills.can_cast / cast (variant, cost, after-cast) / _burst (center anchor) / _summon / apply_enemy_fx
## (barrier break, knock -> wall_stun, mix damage, stasis/airborne) / apply_self_fx (dive, free_cast), SkillZone (_process tick,
## bare zones), SkillProjectile (barrier block, shove, ghost), Unit (_process tick + stasis, try_attack pre-hit, can_act,
## on_scored_kill, clear_status), MinionAI.update_summon (ai "none"), HeroAI._skills (combos), NetSnapshot / ClientArena ("pe"),
## HUD (skill slot lock / glow / evolved icon, PassiveInfo kind "ext"), SkillVfx.play (VfxExtE styles).
##
## Primitives:
##   passive type "starsight" {barrier: {ooc, blocks, stall}, cost_mult}   星轨屏障: after `ooc` s out of combat the hero gains a
##        barrier that stops every enemy skill projectile and ranged basic attack (stalls `stall` s in front, then fades; at most
##        `blocks` of them); a melee basic attack or any area / non-projectile skill hit breaks it.  cost_mult scales sanity costs.
##   passive type "ink" {pool: {radius, secs, haste, on_hit: fx}, souls: {max}}   each cast leaves an ink pool under the hero; inside
##        his own pool: stealth (refreshed), haste, basic attacks add on_hit fx.  Souls (墨魂): +1 per wall stun he causes and per
##        hero takedown (cap max); skills with `evolve` change at full souls.
##   skill "unlock": {after: [keys], within, lit}   fusion skill: castable only for `lit` s after every `after` key was cast within
##        `within` s of each other (HUD lights it).          skill "evolve": {souls, skill}  souls-gated variant with its own cooldown.
##   burst "center": "anchor"   (recast bursts centred on the first cast's aim point, e.g. a stele that shatters)
##   zone keys: gravity {pull}  (drag to the exact centre, stronger at the rim)   collapse {fx}  (fx at expiry)
##              domain {lock, cd_mult}  (enemy heroes inside are put in stasis once; the caster's casts cost cd x cd_mult while it lasts)
##              ink_sea {cd_mult, keys}  (the caster's `keys` cost cd x cd_mult while he stands inside; its rim counts as a wall)
##              bare: true  (no ground layer: the look is a mirrored VfxExtE style instead)
##   proj keys: shove (enemies hit are carried in front of the projectile; hitting a wall/tower/stele/rim ends it), ghost (no mesh)
##   summon keys: wall {radius} (solid obstacle while it lives; ai "none"), cc_immune, share (owner's damage taken redirected),
##                cleave {every, radius, fx} (big swing around the summon every `every` s), threat (hunts the enemy carry)
##   enemy fx: wall_stun {stun, fx} (with knock or shove: hitting terrain / a tower / a stele / an ink-sea rim stuns + fx),
##             mix {pen, true_ratio} (ignores pen of magic resist, true_ratio of the hit is true damage), stasis secs (hard lock:
##             no move / attack / skills; summoner cleanse still works), airborne secs (knock-up: stun with a lift)
##   self fx: dive {secs, haste, step: {secs, range, fx}} (untargetable dive; next basic attack within step.secs from up to
##            step.range blinks behind the target and lands fx), free_cast secs (no sanity costs)

const WALL_STEP := 0.25

## Debug log for tests (blocks, wall stuns, cleaves...). Only filled while `debug` is true.
static var debug := false
static var log: Array = []


static func _log(kind: String, d: Dictionary) -> void:
	if debug:
		d["k"] = kind
		log.append(d)


static func _ps(u) -> Dictionary:
	if u == null or u.kind != "hero":
		return {}
	var ps = u.hero_data.get("passive", null)
	return ps if ps is Dictionary else {}


static func ptype(u) -> String:
	return str(_ps(u).get("type", ""))


# =============================================================================================== casting

## Skills.can_cast hook (after the stun / silence checks): -1 = no opinion, 0 = blocked, 1 = castable now.
static func can_cast(caster, idx: int) -> int:
	if caster.status.has("stasis"):
		return 0
	if idx < 0 or idx >= caster.skills.size():
		return -1
	var slot = caster.skills[idx]
	var d = slot["data"]
	if d.has("unlock"):
		if int(slot.get("level", 1)) <= 0 or float(slot["cd_left"]) > 0.0:
			return 0
		return 1 if lit_left(caster, idx) > 0.0 else 0
	if d.has("evolve") and evolved(caster, slot):
		if int(slot.get("level", 1)) <= 0:
			return 0
		return 1 if float(slot.get("x_cd2", 0.0)) <= 0.0 else 0
	return -1


## True when the slot's `evolve` variant is active (souls full).
static func evolved(u, slot) -> bool:
	var ev = slot["data"].get("evolve", null)
	return ev is Dictionary and souls(u) >= int(ev.get("souls", 3))


## Skills.cast hook: the dictionary actually cast (evolved variant at full souls).
static func variant(caster, slot, sk: Dictionary) -> Dictionary:
	if sk.has("evolve") and evolved(caster, slot):
		slot["x_pre_cd"] = float(slot["cd_left"])
		var v = sk["evolve"]["skill"]
		if not v.has("key"):
			v["key"] = sk.get("key", "R")
		return Skills.normalize(v)
	return sk


## Sanity cost of a cast (passive cost_mult, free_cast status).
static func cost(caster, sk: Dictionary) -> float:
	var c = float(sk.get("sanity_cost", 0.0))
	if c <= 0.0:
		return 0.0
	if caster.status.has("free_cast"):
		return 0.0
	return c * float(_ps(caster).get("cost_mult", 1.0))


## Skills.cast hook after the cooldown was set: fusion bookkeeping, cooldown cuts (domain / ink sea), evolved cooldown, ink pool.
static func after_cast(caster, slot, sk: Dictionary, ctx: Dictionary) -> void:
	var arena = caster.arena
	var el = arena.elapsed
	var key = str(slot["data"].get("key", sk.get("key", "")))
	caster.passive_state["x_e_ct"] = el
	caster.passive_state["x_cast_" + key] = el
	# evolved variant: the normal cooldown is untouched, the variant has its own
	if slot.has("x_pre_cd"):
		slot["cd_left"] = float(slot["x_pre_cd"])
		slot.erase("x_pre_cd")
		var ev = slot["data"]["evolve"]
		slot["x_cd2"] = float(ev["skill"].get("cd", 80.0)) * (1.0 - 0.1 * float(maxi(int(slot.get("level", 1)) - 1, 0)))
		caster.passive_state["x_souls"] = 0
		_log("evolve", {"key": key})
	elif slot["data"].has("unlock"):
		slot["x_lit"] = 0.0
	# cooldown cuts
	var mult = 1.0
	if caster.status.has("domain") and key != "R":
		mult *= float(caster.status["domain"].get("cd_mult", 0.5))
	if caster.status.has("ink_sea") and key in caster.status["ink_sea"].get("keys", []):
		mult *= float(caster.status["ink_sea"].get("cd_mult", 0.5))
	if mult < 1.0 and float(slot["cd_left"]) > 0.3:
		slot["cd_left"] = float(slot["cd_left"]) * mult
		_log("cd_cut", {"key": key, "mult": mult})
	# fusion: a skill whose `after` keys were all cast within `within` s lights up for `lit` s
	for s in caster.skills:
		var un = s["data"].get("unlock", null)
		if not (un is Dictionary) or not (key in un.get("after", [])):
			continue
		var lo = el
		var all = true
		for k in un["after"]:
			if not caster.passive_state.has("x_cast_" + str(k)):
				all = false
				break
			lo = minf(lo, float(caster.passive_state["x_cast_" + str(k)]))
		if all and el - lo <= float(un.get("within", 3.0)) + 0.001:
			s["x_lit"] = el + float(un.get("lit", 3.0))
			SkillVfx.play(arena, "fusion_ready", Color.html(str(s["data"].get("vfx_color", "#c080ff"))), {"center": caster.global_position, "radius": 1.6, "origin": caster.global_position, "dir": ctx.get("dir", Vector3.FORWARD)})
			_log("fusion", {"key": str(s["data"].get("key", "")), "until": s["x_lit"]})
	if ptype(caster) == "ink":
		_ink_pool(caster)


## Seconds the unlock (fusion) skill at idx stays lit (0 = locked). Works on online clients from the replicated value.
static func lit_left(u, idx: int) -> float:
	if idx < 0 or idx >= u.skills.size():
		return 0.0
	var s = u.skills[idx]
	if s.has("x_lit_net"):
		return maxf(0.0, float(s["x_lit_net"]) - (u.arena.elapsed - float(s.get("x_lit_t", 0.0))))
	return maxf(0.0, float(s.get("x_lit", 0.0)) - u.arena.elapsed)


# =============================================================================================== passives

## Unit._process hook (heroes, host): barrier regeneration, ink pools, shadow step range, evolved cooldown, giants.
static func tick(u, delta: float) -> void:
	var ps = _ps(u)
	var t = str(ps.get("type", ""))
	if t == "starsight":
		var b = ps.get("barrier", {})
		if not u.status.has("star_barrier"):
			var last = maxf(maxf(float(u.last_hit_time), float(u.passive_state.get("x_combat_t", -100.0))), float(u.passive_state.get("x_e_ct", -100.0)))
			if u.arena.elapsed - last >= float(b.get("ooc", 4.0)):
				u.add_status("star_barrier", 1.0e6, {"blocks": int(b.get("blocks", 4))})
				SkillVfx.play(u.arena, "star_shell", Color(0.45, 0.85, 1.0), {"center": u.global_position, "radius": 1.3, "origin": u.global_position, "dir": Vector3.FORWARD})
	elif t == "ink":
		_ink_tick(u, ps)
	for s in u.skills:
		if float(s.get("x_cd2", 0.0)) > 0.0:
			s["x_cd2"] = maxf(0.0, float(s["x_cd2"]) - delta)
	if u.status.has("shadow_step"):
		u.atk_range = maxf(float(u.base_stats.get("range", 2.0)), float(u.status["shadow_step"].get("range", 6.0)))
	elif u.passive_state.get("x_step_on", false):
		u.passive_state.erase("x_step_on")
		u.atk_range = float(u.base_stats.get("range", u.atk_range))
	var gl = u.passive_state.get("x_giants", [])
	if not gl.is_empty():
		_giant_tick(u, gl, delta)
	# ink sea / domain membership of the caster (status refreshed while inside)
	for sea in u.arena.get_meta("x_seas", []):
		if is_instance_valid(sea) and sea.caster == u and _inside(sea, u.global_position, 0.0):
			u.add_status("ink_sea", 0.3, {"cd_mult": float(sea.z["ink_sea"].get("cd_mult", 0.5)), "keys": sea.z["ink_sea"].get("keys", ["Q", "W"])})


static func souls(u) -> int:
	return int(u.passive_state.get("x_souls", 0))


static func add_soul(u, why: String) -> void:
	var sp = _ps(u).get("souls", null)
	if not (sp is Dictionary):
		return
	var mx = int(sp.get("max", 3))
	var before = souls(u)
	u.passive_state["x_souls"] = mini(mx, before + 1)
	if souls(u) > before:
		u.arena.spawn_popup(u.global_position + Vector3(0, 3.2, 0), "墨魂 %d/%d" % [souls(u), mx], Color(0.85, 0.85, 0.9))
		SkillVfx.play(u.arena, "ink_soul", Color(0.12, 0.12, 0.14), {"center": u.global_position, "radius": 1.0, "origin": u.global_position, "dir": Vector3.FORWARD})
		_log("soul", {"n": souls(u), "why": why})


## Unit.on_scored_kill hook: hero takedowns feed souls.
static func on_takedown(u, victim, _assist: bool) -> void:
	if ptype(u) == "ink" and victim != null and victim.kind == "hero":
		add_soul(u, "takedown")


static func _ink_pool(u) -> void:
	var pc = _ps(u).get("pool", {})
	var c = Vector3(u.global_position.x, 0, u.global_position.z)
	var z = {"radius": float(pc.get("radius", 2.2)), "duration": float(pc.get("secs", 5.0)), "tick": 1.0, "fx": {}, "ally_fx": {}, "bare": true,
		"color": "#26262e"}
	var zn = SkillZone.spawn(u.arena, u, c, z, {"vfx_color": "#26262e"}, 1.0)
	var pools = u.passive_state.get("x_pools", [])
	pools = pools.filter(func(p): return is_instance_valid(p) and not p.is_queued_for_deletion())
	pools.append(zn)
	u.passive_state["x_pools"] = pools
	SkillVfx.play(u.arena, "ink_pool", Color(0.1, 0.1, 0.12), {"center": c, "radius": z["radius"], "origin": c, "dir": Vector3.FORWARD, "dur": z["duration"]})


static func in_pool(u) -> bool:
	for p in u.passive_state.get("x_pools", []):
		if is_instance_valid(p) and not p.is_queued_for_deletion() and _inside(p, u.global_position, 0.2):
			return true
	return false


static func _ink_tick(u, ps: Dictionary) -> void:
	if not in_pool(u):
		return
	var pc = ps.get("pool", {})
	if not u.status.has("stealth") and not u.status.has("inked"):
		SkillVfx.play(u.arena, "ink_veil", Color(0.1, 0.1, 0.12), {"center": u.global_position, "radius": 0.9, "origin": u.global_position, "dir": Vector3.FORWARD})
	var hurt = u.arena.elapsed - float(u.enemy_hit_time) < float(pc.get("hurt_lock", 1.5))   # damaged by an enemy: no stealth for a moment
	if not hurt and (float(u.atk_timer) <= 0.05 or u.attack_target == null):
		if not u.status.has("stealth"):
			_stealth_cue(u, pc)
		u.add_status("stealth", 0.35)
	u.add_status("inked", 0.35)
	u.add_status("haste", 0.35, {"pct": float(pc.get("haste", 0.25))})


## Counterplay cue when 墨渊 slips into stealth: a short ink sound (heard only close by, audio_cues "ink_stealth" max_dist)
## and an ink puff on the spot. Throttled so attack-to-attack re-stealth does not spam it.
static func _stealth_cue(u, pc: Dictionary) -> void:
	var now = u.arena.elapsed
	if now - float(u.passive_state.get("x_ink_cue_t", -100.0)) < float(pc.get("cue_gap", 2.0)):
		return
	u.passive_state["x_ink_cue_t"] = now
	u.arena.sfx("ink_stealth", u.global_position)
	if u.status.has("inked"):   # first step into the pool already drew its veil above
		SkillVfx.play(u.arena, "ink_veil", Color(0.1, 0.1, 0.12), {"center": u.global_position, "radius": 1.1, "origin": u.global_position, "dir": Vector3.FORWARD})
	_log("stealth_cue", {})


static func _inside(zone, p: Vector3, pad: float) -> bool:
	var c = zone.global_position
	return Vector2(p.x - c.x, p.z - c.z).length() <= zone.radius + pad


# =============================================================================================== basic attacks / barrier

## Unit.try_attack hook, before the hit lands. Returns true when the attack is stopped (star barrier) - the swing is spent.
## Also: melee hits break the barrier, shadow step blinks behind the target, ink-pool attacks add their on-hit fx.
static func pre_attack(a, target) -> bool:
	if not Unit.valid(target):
		return false
	if a.kind == "hero":
		a.passive_state["x_combat_t"] = a.arena.elapsed
	if target.status.has("star_barrier") and a.team != target.team:
		if a.atk_range > 3.0:
			_block(target, a.global_position, "attack")
			return true
		break_barrier(target, "melee")
	if a.status.has("shadow_step"):
		_step(a, target)
	if a.status.has("inked"):
		var oh = _ps(a).get("pool", {}).get("on_hit", {})
		if not oh.is_empty():
			Skills.apply_enemy_fx(a, oh, target, Skills.power_of(a), {"origin": a.global_position})
			SkillVfx.hit_spark(a.arena, Color(0.2, 0.2, 0.25), target.global_position)
	return false


## SkillProjectile hook: a skill projectile reaching a barrier holder stalls in front of it and fades. True = stopped.
static func proj_blocked(p, u) -> bool:
	if not u.status.has("star_barrier") or p.caster == null or not is_instance_valid(p.caster) or p.caster.team == u.team:
		return false
	_block(u, p.global_position, "proj")
	p._done = true
	var tw = p.create_tween()
	tw.tween_property(p, "scale", Vector3.ONE * 0.55, float(_ps(u).get("barrier", {}).get("stall", 0.5)))
	tw.tween_callback(p.queue_free)
	return true


static func _block(u, from: Vector3, why: String) -> void:
	var st = u.status["star_barrier"]
	st["blocks"] = int(st.get("blocks", 4)) - 1
	var d = from - u.global_position
	d.y = 0.0
	var dir = d.normalized() if d.length() > 0.05 else Vector3.FORWARD
	SkillVfx.play(u.arena, "star_ripple", Color(0.45, 0.85, 1.0), {"center": u.global_position + dir * 0.9, "radius": 0.9, "origin": u.global_position, "dir": dir})
	_log("block", {"why": why, "left": st["blocks"]})
	if st["blocks"] <= 0:
		break_barrier(u, "spent")


static func break_barrier(u, why: String) -> void:
	if not u.status.has("star_barrier"):
		return
	u.status.erase("star_barrier")
	u.passive_state["x_e_ct"] = u.arena.elapsed
	SkillVfx.play(u.arena, "star_shatter", Color(0.45, 0.85, 1.0), {"center": u.global_position, "radius": 1.4, "origin": u.global_position, "dir": Vector3.FORWARD})
	u.arena.spawn_popup(u.global_position + Vector3(0, 3.0, 0), "屏障破碎", Color(0.6, 0.85, 1.0))
	_log("barrier_break", {"why": why})


static func _step(a, target) -> void:
	var st = a.status["shadow_step"]
	a.status.erase("shadow_step")
	var arena = a.arena
	var from = a.global_position
	var d = target.global_position - from
	d.y = 0.0
	var dir = d.normalized() if d.length() > 0.05 else Vector3.FORWARD
	var to = arena.clamp_point(Vector3(target.global_position.x, 0, target.global_position.z) + dir * (target.radius + 0.9))
	PixelFx.play(arena, "poof", from, {"scale": 0.7})
	a.global_position = to
	a.face_point(target.global_position)
	a.atk_range = float(a.base_stats.get("range", a.atk_range))
	SkillVfx.play(arena, "ink_blink", Color(0.1, 0.1, 0.12), {"center": to, "radius": 1.2, "origin": from, "dir": dir, "from": from, "to": to})
	if not st.get("fx", {}).is_empty():
		Skills.apply_enemy_fx(a, st["fx"], target, float(st.get("power", 1.0)), {"origin": to})
	_log("step", {"d": to.distance_to(target.global_position)})


# =============================================================================================== enemy fx

## Skills.apply_enemy_fx hook before damage: any skill fx that reaches a barrier holder (areas, beams, explosions) breaks it.
static func on_fx(_caster, t, _fx: Dictionary) -> void:
	if t.status.has("star_barrier"):
		break_barrier(t, "skill")


## Damage with `mix` {pen, true_ratio}: part true damage, the rest ignores `pen` of the magic resist. Returns damage dealt.
static func mix_damage(caster, t, dmg: float, fx: Dictionary) -> float:
	var m = fx["mix"]
	var tr = clampf(float(m.get("true_ratio", 0.3)), 0.0, 1.0)
	var pen = float(m.get("pen", 0.35))
	var dealt = caster.deal_damage(t, dmg * tr, true, "true", true)
	if Unit.valid(t):
		caster.item_bonus["magic_pen"] = float(caster.item_bonus.get("magic_pen", 0.0)) + pen
		dealt += caster.deal_damage(t, dmg * (1.0 - tr), false, "magic", true)
		caster.item_bonus["magic_pen"] = float(caster.item_bonus["magic_pen"]) - pen
	_log("mix", {"dmg": dmg})
	return dealt


## Hard-lock / knock-up fx (stasis, airborne). cc_ok / cc_scale as in Skills.apply_enemy_fx.
static func apply_enemy(caster, fx: Dictionary, t, _power: float, cc_ok: bool, cc_scale: float) -> void:
	if not cc_ok:
		return
	if fx.has("stasis") and t.kind == "hero":
		var secs = float(fx["stasis"]) * cc_scale
		t.add_status("stasis", secs)
		t.move_target = null
		t.attack_target = null
		t._disp_left = 0.0
		if t.is_channeling():
			t.cancel_cast()
		SkillVfx.play(t.arena, "stasis", Color(0.75, 0.6, 1.0), {"center": t.global_position, "radius": 1.0, "origin": t.global_position, "dir": Vector3.FORWARD, "dur": secs})
		_log("stasis", {"secs": secs})
	if fx.has("airborne") and not (t.kind in ["boss", "beast"]):
		var s2 = float(fx["airborne"]) * cc_scale
		t.stun_left = maxf(t.stun_left, s2)
		t.add_status("airborne", s2)
		SkillVfx.play(t.arena, "knockup", Color(0.9, 0.9, 0.92), {"center": t.global_position, "radius": 1.0, "origin": t.global_position, "dir": Vector3.FORWARD, "dur": s2})


## Knockback with wall collision (fx knock + wall_stun): the target slides `dist` away from `origin`; if terrain, a tower, a stele
## or an ink-sea rim is in the way it stops there, is stunned and takes wall_stun.fx. Returns true on a wall hit.
static func wall_knock(caster, t, fx: Dictionary, origin: Vector3, power: float, cc_scale: float) -> bool:
	var away = t.global_position - origin
	away.y = 0.0
	if away.length() < 0.05:
		away = Vector3(sin(caster.rotation.y), 0, cos(caster.rotation.y))
	var dir = away.normalized()
	var from = Vector3(t.global_position.x, 0, t.global_position.z)
	var dist = float(fx.get("knock", 3.0))
	var res = slide(t.arena, t, from, dir, dist, caster)
	var travel = from.distance_to(res["to"])
	var secs = maxf(0.25 * travel / maxf(dist, 0.1), 0.06)
	if travel > 0.05:
		t.displace(res["to"] - from, secs)
	if res["hit"]:
		var ws = fx["wall_stun"]
		Skills.after(t, secs, func():
			if Unit.valid(t) and Unit.valid(caster):
				wall_hit(caster, t, ws, power, cc_scale, res["what"]))
	return res["hit"]


## Walks a body from `from` along `dir` up to `dist`: {to, hit, what}. `what`: terrain | tower | stele | rim.
static func slide(arena, t, from: Vector3, dir: Vector3, dist: float, src) -> Dictionary:
	var last = from
	var n = int(ceil(dist / WALL_STEP))
	for k in range(1, n + 1):
		var p = from + dir * minf(dist, k * WALL_STEP)
		var w = wall_at(arena, p, from, t, src)
		if w != "":
			return {"to": last, "hit": true, "what": w}
		last = p
	return {"to": arena.clamp_point(last), "hit": false, "what": ""}


## Kind of wall at p for a body coming from `start` ("" = free): map terrain or a skill wall, a tower / seal / throne, a stele,
## or the rim of an ink sea of the source's team that the body started inside.
static func wall_at(arena, p: Vector3, start: Vector3, body, src) -> String:
	var rr = body.radius * 0.5 if body != null else 0.3
	if arena.terrain != null and arena.terrain.is_blocked(p):
		for s in arena.get_meta("x_steles", []):
			if Unit.valid(s) and Vector2(p.x - s.global_position.x, p.z - s.global_position.z).length() < float(s.get_meta("x_wall_r", 1.0)) + arena.terrain.margin + 0.05:
				return "stele"
		return "terrain"
	for u in arena.units:
		if u.dead or not (u.kind in Skills.STRUCTURE_KINDS) or u == body:
			continue
		if Vector2(p.x - u.global_position.x, p.z - u.global_position.z).length() < u.radius + rr:
			return "tower"
	var team = src.team if src != null and is_instance_valid(src) else -9
	for sea in arena.get_meta("x_seas", []):
		if not is_instance_valid(sea) or sea.is_queued_for_deletion() or not is_instance_valid(sea.caster) or sea.caster.team != team:
			continue
		if _inside(sea, start, -0.2) and not _inside(sea, p, -0.35):
			return "rim"
	return ""


## Wall collision outcome: stun + wall_stun.fx + soul for an ink caster.
static func wall_hit(caster, t, ws: Dictionary, power: float, cc_scale: float, what: String) -> void:
	if t.dead:
		return
	if not t.has_status("cc_immune"):
		t.stun_left = maxf(t.stun_left, float(ws.get("stun", 1.0)) * cc_scale)
	var efx = ws.get("fx", {})
	if not efx.is_empty():
		Skills.apply_enemy_fx(caster, efx, t, power, {"origin": t.global_position})
	SkillVfx.play(t.arena, "wall_impact", Color.html(str(ws.get("color", "#e0e0e8"))), {"center": t.global_position, "radius": 1.3, "origin": t.global_position, "dir": Vector3.FORWARD})
	t.arena.spawn_popup(t.global_position + Vector3(0, 3.0, 0), "撞壁!", Color(1.0, 0.85, 0.45))
	if t.kind == "hero" or t.kind in Skills.MINION_KINDS or t.kind == "camp":
		if ptype(caster) == "ink" and t.kind == "hero":
			add_soul(caster, "wall")
	_log("wall", {"what": what, "t": t.unit_name})


# =============================================================================================== shove projectile

## SkillProjectile._hit_enemy hook (proj.shove): the enemy is carried in front of the projectile.
static func shove_catch(p, u) -> void:
	if u.kind in ["boss", "beast"] + Skills.STRUCTURE_KINDS or u.has_status("cc_immune") or u.dead:
		return
	var list = p.get_meta("x_carry", [])
	list.append(u)
	p.set_meta("x_carry", list)
	u.move_target = null
	u._disp_left = 0.0


## SkillProjectile._process hook after moving `step` along dir: carried enemies move with it; a wall stops them (stun).
static func shove_tick(p, step: float) -> void:
	var list = p.get_meta("x_carry", [])
	if list.is_empty():
		return
	var keep = []
	for u in list:
		if not Unit.valid(u):
			continue
		var from = Vector3(u.global_position.x, 0, u.global_position.z)
		var to = from + p.dir * step
		var w = wall_at(p.arena, to, p.origin, u, p.caster)
		if w != "":
			var ws = p.sk.get("fx", {}).get("wall_stun", {})
			if not ws.is_empty() and Unit.valid(p.caster):
				wall_hit(p.caster, u, ws, p.power, 1.0 - clampf(u.item_bonus.get("tenacity", 0.0), 0.0, 0.6), w)
			continue
		u.global_position = p.arena.clamp_point(to)
		keep.append(u)
	p.set_meta("x_carry", keep)


# =============================================================================================== zones

## SkillZone._process hook (zones with gravity / collapse / domain / ink_sea), runs before the expiry check.
static func zone_tick(zn, delta: float) -> void:
	var z = zn.z
	var arena = zn.arena
	if not Unit.valid(zn.caster):
		return
	var c = Vector3(zn.global_position.x, 0, zn.global_position.z)
	if zn.age <= delta + 0.0001:
		_zone_start(zn)
	if z.has("gravity"):
		var pull = float(z["gravity"].get("pull", 6.0))
		for u in Skills.units_in_circle(arena, c, zn.radius):
			if u.team == zn.caster.team or not (u.kind in ["hero", "summon", "camp"] + Skills.MINION_KINDS) or u.has_status("cc_immune"):
				continue
			var to_c = c - u.global_position
			to_c.y = 0.0
			var d = to_c.length()
			if d > 0.35:
				var sp = pull * (0.45 + 0.55 * clampf(d / maxf(zn.radius, 0.1), 0.0, 1.0))
				u.global_position = arena.clamp_point(u.global_position + to_c / d * minf(sp * delta, d - 0.3))
	if z.has("domain"):
		var dm = z["domain"]
		var locked = zn.get_meta("x_locked", {})
		for h in arena.heroes:
			if h.dead or h.team == zn.caster.team or locked.has(h.get_instance_id()) or not _inside(zn, h.global_position, 0.0):
				continue
			locked[h.get_instance_id()] = true
			Skills.apply_enemy_fx(zn.caster, {"stasis": float(dm.get("lock", 1.5))}, h, zn.power, {"origin": c})
		zn.set_meta("x_locked", locked)
		zn.caster.add_status("domain", 0.25, {"cd_mult": float(dm.get("cd_mult", 0.5))})
	if z.has("collapse") and not zn.has_meta("x_collapsed") and zn.age + delta >= zn.duration:
		zn.set_meta("x_collapsed", true)
		var cfx = z["collapse"].get("fx", {})
		SkillVfx.play(arena, "star_collapse", zn._color, {"center": c, "radius": zn.radius, "origin": c, "dir": Vector3.FORWARD})
		for u in Skills.units_in_circle(arena, c, zn.radius):
			if u.team != zn.caster.team:
				Skills.apply_enemy_fx(zn.caster, cfx, u, zn.power, {"origin": c})
		_log("collapse", {})


static func _zone_start(zn) -> void:
	var z = zn.z
	var c = Vector3(zn.global_position.x, 0, zn.global_position.z)
	if z.has("domain"):
		for s in zn.caster.skills:
			if str(s["data"].get("key", "")) != "R" and float(s["cd_left"]) > 0.0:
				s["cd_left"] = float(s["cd_left"]) * float(z["domain"].get("cd_mult", 0.5))
		SkillVfx.play(zn.arena, "star_domain", zn._color, {"center": c, "radius": zn.radius, "origin": c, "dir": Vector3.FORWARD, "dur": zn.duration})
	if z.has("ink_sea"):
		var seas = zn.arena.get_meta("x_seas", []).filter(func(s): return is_instance_valid(s) and not s.is_queued_for_deletion())
		seas.append(zn)
		zn.arena.set_meta("x_seas", seas)
		SkillVfx.play(zn.arena, "ink_sea", zn._color, {"center": c, "radius": zn.radius, "origin": c, "dir": Vector3.FORWARD, "dur": zn.duration})
	if z.has("gravity"):
		SkillVfx.play(zn.arena, "star_core", zn._color, {"center": c, "radius": zn.radius, "origin": c, "dir": Vector3.FORWARD, "dur": zn.duration})


# =============================================================================================== summons

## Skills._summon hook for each summon: walls, cc immunity, damage share, cleave, threat hunting.
static func on_summon(caster, u, sm: Dictionary, power: float) -> void:
	var arena = caster.arena
	var secs = float(sm.get("secs", 8.0))
	if sm.has("wall"):
		var r = float(sm["wall"].get("radius", 1.0))
		u.add_status("invuln", secs + 1.0)
		u.set_meta("x_wall_r", r)
		if arena.terrain != null:
			var id = arena.terrain.add_dynamic(u.global_position, r)
			u.set_meta("x_wall_id", id)
			u.tree_exiting.connect(func(): arena.terrain.remove_dynamic(id))
		var st = arena.get_meta("x_steles", []).filter(func(s): return Unit.valid(s))
		st.append(u)
		arena.set_meta("x_steles", st)
		# units standing where the stele rises are shoved out of it
		for e in Skills.units_in_circle(arena, u.global_position, r + 0.2):
			if e != u and not (e.kind in Skills.STRUCTURE_KINDS):
				e.global_position = arena.clamp_point(e.global_position)
	if sm.get("cc_immune", false):
		u.add_status("cc_immune", secs + 1.0)
	if str(sm.get("style", "")) == "stele":
		SkillVfx.play(arena, "stele_rise", Color(0.15, 0.15, 0.18), {"center": u.global_position, "radius": float(sm.get("wall", {}).get("radius", 1.0)), "origin": u.global_position, "dir": Vector3.FORWARD})

	if float(sm.get("share", 0.0)) > 0.0:
		caster.add_status("guard", secs, {"pct": float(sm["share"]), "by": u})
		SkillLink.spawn(arena, u, caster, {"secs": secs, "range": 99.0, "visual_only": true}, power, Color(0.2, 0.2, 0.24))
	if sm.has("cleave") or sm.get("threat", false):
		var gl = caster.passive_state.get("x_giants", []).filter(func(g): return Unit.valid(g))
		gl.append(u)
		caster.passive_state["x_giants"] = gl
		u.set_meta("x_giant", {"cleave": sm.get("cleave", {}), "next": arena.elapsed + float(sm.get("cleave", {}).get("first", 1.0)), "power": power})
	_log("summon", {"style": str(sm.get("style", ""))})


## The enemy hero a hunting summon goes for: highest threat (damage dealt per max hp) within 14 m of the summon.
static func threat_target(g):
	var best = null
	var best_v = -1.0
	for h in g.arena.heroes:
		if h.dead or h.team == g.team or not h.is_targetable() or g.distance_to(h) > 14.0:
			continue
		var v = (float(h.stats.get("damage_dealt", 0.0)) + h.atk * 20.0) / maxf(h.max_hp, 1.0)
		if v > best_v:
			best_v = v
			best = h
	return best


static func _giant_tick(owner, gl: Array, _delta: float) -> void:
	var arena = owner.arena
	var keep = []
	for g in gl:
		if not Unit.valid(g):
			continue
		keep.append(g)
		var m = g.get_meta("x_giant")
		var tgt = threat_target(g)
		if tgt != null:
			g.brain["target"] = tgt
			g.brain["scan"] = 0.6
		var cl = m.get("cleave", {})
		if not cl.is_empty() and arena.elapsed >= float(m["next"]):
			m["next"] = arena.elapsed + float(cl.get("every", 2.0))
			var c = Vector3(g.global_position.x, 0, g.global_position.z)
			if tgt != null and g.distance_to(tgt) < float(cl.get("radius", 3.6)) + 2.0:
				c = c.lerp(Vector3(tgt.global_position.x, 0, tgt.global_position.z), 0.5)
				g.face_point(tgt.global_position)
			var r = float(cl.get("radius", 3.6))
			SkillVfx.play(arena, "axe_cleave", Color(0.12, 0.12, 0.14), {"center": c, "radius": r, "origin": g.global_position, "dir": Vector3(sin(g.rotation.y), 0, cos(g.rotation.y))})
			var n = 0
			for e in Skills.units_in_circle(arena, c, r):
				if e.team != owner.team:
					Skills.apply_enemy_fx(owner, cl.get("fx", {}), e, float(m.get("power", 1.0)), {"origin": c})
					n += 1
			if arena.net_tap.is_valid():
				arena.net_tap.call("anim", g, "swing", c)
			_log("cleave", {"t": arena.elapsed, "hits": n})
	owner.passive_state["x_giants"] = keep


# =============================================================================================== self fx

## apply_self_fx hook: dive, free_cast.
static func apply_self(t, fx: Dictionary, power: float) -> void:
	if fx.has("dive"):
		var d = fx["dive"]
		var secs = float(d.get("secs", 1.0))
		t.add_status("invuln", secs)
		t.add_status("diving", secs)
		t.add_status("haste", secs + 0.5, {"pct": float(d.get("haste", 0.5))})
		t.attack_target = null
		var stp = d.get("step", {})
		if not stp.is_empty():
			t.add_status("shadow_step", float(stp.get("secs", 4.0)), {"range": float(stp.get("range", 6.0)), "fx": stp.get("fx", {}), "power": power})
			t.passive_state["x_step_on"] = true
		SkillVfx.play(t.arena, "ink_dive", Color(0.1, 0.1, 0.12), {"center": t.global_position, "radius": 1.3, "origin": t.global_position, "dir": Vector3.FORWARD, "dur": secs})
	if fx.has("free_cast"):
		t.add_status("free_cast", float(fx["free_cast"]))
	if fx.get("shatter", false):   # the caster's steles crumble (W recast: the crows burst out of them)
		for s in t.arena.get_meta("x_steles", []):
			if Unit.valid(s) and s.summon_owner == t:
				t.arena.remove_summon(s)


# =============================================================================================== net / HUD

## Net state of a hero ("pe" in NetSnapshot.hero_detail): fusion lit seconds per slot, souls, evolved cooldown, barrier blocks.
static func net_state(h) -> Dictionary:
	var d = {}
	var lit = []
	var c2 = []
	var any = false
	for i in h.skills.size():
		var l = lit_left(h, i)
		lit.append(snappedf(l, 0.05))
		c2.append(snappedf(float(h.skills[i].get("x_cd2", 0.0)), 0.1))
		if l > 0.0 or float(h.skills[i].get("x_cd2", 0.0)) > 0.0:
			any = true
	if any:
		d["fl"] = lit
		d["c2"] = c2
	if souls(h) > 0:
		d["so"] = souls(h)
	if h.status.has("star_barrier"):
		d["bb"] = int(h.status["star_barrier"].get("blocks", 0))
	return d


## Client side of net_state (ClientArena, after the statuses were copied).
static func apply_net(h, d) -> void:
	if not (d is Dictionary):
		return
	var fl = d.get("fl", [])
	var c2 = d.get("c2", [])
	for i in h.skills.size():
		h.skills[i]["x_lit_net"] = float(fl[i]) if i < fl.size() else 0.0
		h.skills[i]["x_lit_t"] = h.arena.elapsed
		h.skills[i]["x_cd2"] = float(c2[i]) if i < c2.size() else 0.0
	h.passive_state["x_souls"] = int(d.get("so", 0))
	if h.status.has("star_barrier"):
		h.status["star_barrier"]["blocks"] = int(d.get("bb", 0))


## HUD skill slot state: {locked, glow (0..1 of the lit window left), icon_suffix ("2" for an evolved skill), cd_left, cd_total}.
static func slot_view(u, idx: int) -> Dictionary:
	var out = {}
	if idx < 0 or idx >= u.skills.size():
		return out
	var s = u.skills[idx]
	var d = s["data"]
	if d.has("unlock"):
		var l = lit_left(u, idx)
		out["locked"] = l <= 0.0
		out["glow"] = clampf(l / maxf(float(d["unlock"].get("lit", 3.0)), 0.1), 0.0, 1.0)
	if d.has("evolve") and evolved(u, s):
		out["icon_suffix"] = "2"
		out["cd_left"] = float(s.get("x_cd2", 0.0))
		out["cd_total"] = float(d["evolve"]["skill"].get("cd", 80.0))
	return out


## PassiveInfo kind "ext": fills the read-out for starsight / ink passives.
static func hud_read(u, sp: Dictionary, out: Dictionary) -> void:
	match ptype(u):
		"starsight":
			var on = u.status.has("star_barrier")
			out["active"] = on
			out["ratio"] = 1.0 if on else 0.0
			if on:
				out["value"] = float(u.status["star_barrier"].get("blocks", 0))
				out["max"] = float(_ps(u).get("barrier", {}).get("blocks", 4))
				out["ratio"] = clampf(out["value"] / maxf(out["max"], 1.0), 0.0, 1.0)
				out["text"] = "%s 生效 · 可挡%d" % [out["label"], int(out["value"])]
			else:
				out["text"] = "%s 蓄能中" % out["label"]
		"ink":
			var n = souls(u)
			var mx = int(_ps(u).get("souls", {}).get("max", 3))
			out["value"] = float(n)
			out["max"] = float(mx)
			out["ratio"] = clampf(float(n) / float(maxi(mx, 1)), 0.0, 1.0)
			out["active"] = n >= mx
			out["pips"] = true
			out["form"] = "墨池中" if u.status.has("inked") else ""
			out["text"] = "%s %d/%d" % [out["label"], n, mx] + (" · 墨池" if u.status.has("inked") else "") + (" · 刑天可唤" if n >= mx else "")
		_:
			out["text"] = "被动"
			out["ratio"] = 1.0


## Touch skill button overlay (TouchControls._draw_skill): lock seal, lit-window glow, evolved ring. `ci` is the CanvasItem.
static func draw_slot(ci, u, idx: int, c: Vector2, r: float, t: float) -> void:
	var v = slot_view(u, idx)
	if v.get("locked", false):
		ci.draw_circle(c, r, Color(0.02, 0.0, 0.06, 0.6))
		for k in [-1.0, 1.0]:
			ci.draw_line(c + Vector2(-r * 0.45, -r * 0.45 * k), c + Vector2(r * 0.45, r * 0.45 * k), Color(0.6, 0.5, 0.75, 0.7), 2.0, true)
	var g = float(v.get("glow", 0.0))
	if g > 0.0:
		var gp = 0.5 + 0.5 * sin(t * 12.0)
		var gc = Color(0.75, 0.45, 1.0).lerp(Color(1.0, 0.85, 0.45), gp)
		ci.draw_circle(c, r, Color(gc.r, gc.g, gc.b, 0.18 + 0.12 * gp))
		ci.draw_arc(c, r + 2.0, -PI * 0.5, -PI * 0.5 + TAU * g, 40, Color(1.0, 0.9, 0.55), 4.0, true)
	if v.get("icon_suffix", "") != "":
		ci.draw_arc(c, r + 3.0, 0.0, TAU, 40, Color(0.92, 0.92, 0.98, 0.6 + 0.3 * sin(t * 5.0)), 2.5, true)


# ================================================================== bot play (HeroAI._skills hook)
## Bot timing for E-primitive kits. Returns 1 when it cast slot i itself, -1 to skip the slot this think, 0 for the default logic.
## Fusion combo: an `unlock.after` key fires right after its partner (Q -> W -> E inside the window); a lit fusion skill fires
## on the focus. Stele + shove: the wall is planted behind the focus first, the shove waits for it, the recast waits for the shove.
## Dive engages from step range; domain / evolved summon wait until the focus is inside the lock radius.
static func ai(u, i: int, sk: Dictionary, focus) -> int:
	if focus == null or not Unit.valid(focus) or u.brain.get("mode", "") != "fight" or focus.kind != "hero":
		return 0
	var slot = u.skills[i]
	var data = slot["data"]
	var key = str(data.get("key", ""))
	var d = u.distance_to(focus)
	var el = u.arena.elapsed
	var reach = Skills.reach(sk)
	if data.has("unlock"):   # lit fusion: never let the window run out
		if d <= reach + focus.radius:
			u.cast_skill(i, focus.global_position)
			return 1
		return -1
	if data.has("evolve") and evolved(u, slot):
		if d <= 4.0:
			u.cast_skill(i, focus.global_position)
			return 1
		return -1
	for j in range(u.skills.size()):   # combo partner of a fusion skill
		var ul = u.skills[j]["data"].get("unlock", {})
		if ul.is_empty() or not (key in ul["after"]) or int(u.skills[j].get("level", 0)) <= 0:
			continue
		for k in ul["after"]:
			if str(k) != key and el - float(u.passive_state.get("x_cast_" + str(k), -99.0)) < float(ul["within"]) - 0.6:
				if d <= reach + focus.radius + 0.5:
					u.cast_skill(i, focus.global_position)
					return 1
	if sk.has("zone") and sk["zone"].has("domain"):
		if d > float(sk["zone"].get("radius", 6.0)) - 1.2:
			return -1
	var wall = _ai_wall_slot(u)
	if wall >= 0 and wall != i:   # a shove waits for its wall while the wall is ready
		var sh = sk.get("fx", {}).has("wall_stun") or sk.has("shove")
		if sh and Skills.can_cast(u, wall) and float(u.skills[wall].get("recast_left", 0.0)) <= 0.0 and d <= Skills.reach(u.skills[wall]["data"]) + 1.0:
			return -1
	if i == wall:
		if float(slot.get("recast_left", 0.0)) > 0.0:   # recast burst only after the shove went out
			var sh_cd = 0.0
			for j in range(u.skills.size()):
				var o = Skills.normalize(u.skills[j]["data"])
				if j != i and (o.get("fx", {}).has("wall_stun") or o.has("shove")):
					sh_cd = float(u.skills[j].get("cd_left", 0.0))
			return 0 if sh_cd > 0.0 or float(slot["recast_left"]) < 0.6 else -1
		if d <= reach + 0.5:
			var dir = (focus.global_position - u.global_position)
			dir.y = 0.0
			u.cast_skill(i, focus.global_position + dir.normalized() * 1.8)
			return 1
		return -1
	if sk.get("self_fx", {}).has("dive"):
		var st = sk["self_fx"]["dive"].get("step", {})
		if d <= float(st.get("range", 6.0)) and d > u.atk_range + 0.5:
			u.cast_skill(i, focus.global_position)
			return 1
		return -1
	return 0


static func _ai_wall_slot(u) -> int:
	for j in range(u.skills.size()):
		var s = u.skills[j]["data"]
		if s.get("action", "") == "summon" and s.get("summon", {}).has("wall"):
			return j
	return -1


# ================================================================== aim preview (SkillPreview.describe hook)
## Swaps in the evolved variant (souls full) and adds E-primitive shapes: wall summons show their wall disc, a cleaving summon its
## swing radius, a dive its blink-step range ring. Returns the skill to describe (possibly the variant).
static func preview_skill(hero, sk0: Dictionary) -> Dictionary:
	if sk0.has("evolve") and hero != null and "skills" in hero:
		for slot in hero.skills:
			if slot["data"].has("evolve") and str(slot["data"].get("key", "")) == str(sk0.get("key", "")) and evolved(hero, slot):
				var ev = sk0["evolve"]["skill"].duplicate()
				ev["key"] = sk0.get("key", "")
				return ev
	return sk0


static func preview_shape(sk: Dictionary, spec: Dictionary) -> void:
	var sm = sk.get("summon", {})
	if sm.has("wall"):
		spec["radius"] = float(sm["wall"].get("radius", 1.0)) + 0.2
	elif sm.has("cleave"):
		spec["radius"] = float(sm["cleave"].get("radius", 3.0))
	var dv = sk.get("self_fx", {}).get("dive", {})
	if dv.has("step"):
		spec["range"] = float(dv["step"].get("range", 6.0))
