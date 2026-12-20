class_name SummonerSpells
extends RefCounted
## Summoner spells (召唤师技能, keys D / F). Data: assets/data/summoner_spells.json. Each hero carries two entries in
## `unit.spells` = [{id, cd_left}]. `cast` returns true when the spell fired (cooldown starts), false if it had no valid
## target / is on cooldown.

const PATH = "res://assets/data/summoner_spells.json"
static var _cache = null


## All spell definitions (array of dictionaries).
static func all() -> Array:
	if _cache == null:
		var d = GameData.load_json(PATH)
		_cache = d["spells"] if d is Dictionary else []
	return _cache


## Definition of a spell id, or an empty Dictionary.
static func get_spell(id: String) -> Dictionary:
	for s in all():
		if str(s["id"]) == id:
			return s
	return {}


## True when the hero's class text (hero_roster `role`, e.g. "战士/刺客") contains one of `roles`.
static func has_role(hero_data: Dictionary, roles: Array) -> bool:
	var r = str(hero_data.get("role", ""))
	for x in roles:
		if r.find(str(x)) != -1:
			return true
	return false


## True when the hero (hero_roster dictionary) may use the spell. A spell with `only_lanes` / `only_roles` is open to
## heroes of those lanes OR of those roles (猎杀: jungle heroes and every 刺客); without either list everyone may take it.
static func allowed(spell: Dictionary, hero_data: Dictionary) -> bool:
	var lane = str(hero_data.get("lane", ""))
	var only = spell.get("only_lanes", [])
	var only_roles = spell.get("only_roles", [])
	if only.size() == 0 and only_roles.size() == 0:
		return true
	return (lane in only) or has_role(hero_data, only_roles)


## True when the spell is restricted to some lanes / roles (the draft screen greys it out for other heroes).
static func restricted(spell: Dictionary) -> bool:
	return (spell.get("only_lanes", []) as Array).size() > 0 or (spell.get("only_roles", []) as Array).size() > 0


## Two spell ids for a hero: keeps valid requested ids, jungle heroes always carry 猎杀, other heroes only when allowed.
## `bot` = true lets a spell's `prefer_roles` (斩杀 for 刺客) replace a random second spell, so AI assassins use it.
static func fix_choice(requested: Array, hero_data: Dictionary, rng: RandomNumberGenerator = null, bot: bool = false) -> Array:
	var out = []
	for id in requested:
		var sp = get_spell(str(id))
		if not sp.is_empty() and allowed(sp, hero_data) and not (str(id) in out):
			out.append(str(id))
	var jungle = str(hero_data.get("lane", "")) == "jungle"
	if jungle and not ("smite" in out):
		if out.size() >= 2:
			out.remove_at(1)
		out.append("smite")
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	if bot:
		for s in all():
			var pr = s.get("prefer_roles", [])
			if pr.size() > 0 and has_role(hero_data, pr) and allowed(s, hero_data) and not (str(s["id"]) in out) \
					and rng.randf() < float(s.get("prefer_chance", 0.7)):
				if out.size() >= 2:   # replace a spare spell, never 猎杀 (jungle) or 闪现
					var drop = -1
					for i in range(out.size()):
						if not (out[i] in ["flash", "smite"]):
							drop = i
					if drop < 0:
						continue
					out.remove_at(drop)
				out.append(str(s["id"]))
	var pool = []
	for s in all():
		if allowed(s, hero_data) and not (str(s["id"]) in out):
			pool.append(str(s["id"]))
	if not jungle and not ("flash" in out) and out.size() < 2 and pool.has("flash"):
		out.append("flash")
		pool.erase("flash")
	while out.size() < 2 and pool.size() > 0:
		var i = rng.randi_range(0, pool.size() - 1)
		out.append(pool[i])
		pool.remove_at(i)
	return out.slice(0, 2)


## 斩杀 damage against `target` (true damage): base + per-level, plus `missing_pct` of the target's missing health,
## multiplied by `mult` when the target is below `below` of its health.
static func execute_damage(sp: Dictionary, caster_level: int, target) -> float:
	var dmg = float(sp["damage"]) + float(sp.get("per_level", 0.0)) * (caster_level - 1)
	dmg += float(sp.get("missing_pct", 0.0)) * (target.max_hp - target.hp)
	if target.hp / target.max_hp < float(sp["below"]):
		dmg *= float(sp["mult"])
	return dmg


static func cooldown_of(caster, idx: int) -> float:
	var sp = get_spell(caster.spells[idx]["id"])
	var cd = float(sp.get("cd", 100.0))
	return cd * (1.0 - clampf(caster.item_bonus.get("cdr", 0.0) * 0.5, 0.0, 0.2))


static func can_cast(caster, idx: int) -> bool:
	if caster.dead or idx < 0 or idx >= caster.spells.size():
		return false
	if caster.stun_left > 0.0 or caster.madness_left > 0.0 or not SkillExtG.can_spell(caster, idx):   # G: grounded (no flash)
		return false
	return caster.spells[idx]["cd_left"] <= 0.0


## Casts spell `idx` (0 = D, 1 = F). `point` is the aim point on the ground.
static func cast(caster, idx: int, point: Vector3) -> bool:
	if not can_cast(caster, idx):
		return false
	var sp = get_spell(caster.spells[idx]["id"])
	if sp.is_empty():
		return false
	var arena = caster.arena
	var lv = caster.level - 1
	var ok = false
	match str(sp["kind"]):
		"blink":
			var from = caster.global_position
			from.y = 0.0
			var d = point - from
			d.y = 0.0
			var dir = d.normalized() if d.length() > 0.1 else Vector3(sin(caster.rotation.y), 0, cos(caster.rotation.y))
			var to = arena.clamp_point(from + dir * minf(maxf(d.length(), 2.0), float(sp["range"])))
			PixelFx.play(arena, "poof", from, {"scale": 0.8})
			caster.global_position = to
			caster.face_point(to + dir)
			PixelFx.play(arena, "blinkin_lila", to, {"scale": 0.6, "minor": true})
			SkillExt.on_mobility(caster)   # flashing near a prey-sense hero marks you as prey
			ok = true
		"smite":
			var best = null
			var best_d = float(sp["range"])
			for u in arena.units:
				if u.dead or not (u.kind in ["camp", "beast", "boss"]) or not u.is_targetable():
					continue
				var dd = caster.distance_to(u)
				if dd <= best_d:
					best = u
					best_d = dd
			if best != null:
				var dmg = float(sp["damage"]) + float(sp.get("per_level", 0.0)) * lv
				arena.reach_exempt = true   # 猎杀 reaches 6 m, beyond the boss reach gate
				best.take_damage(dmg, caster, true)
				arena.reach_exempt = false
				caster.heal(caster.max_hp * float(sp.get("heal_pct", 0.0)))
				PixelFx.play(arena, "hit_spark", best.global_position, {"scale": 1.2})
				arena.spawn_popup(best.global_position + Vector3(0, 3.0, 0), "猎杀 %d" % int(dmg), Color(1.0, 0.7, 0.3))
				ok = true
		"execute":
			var best2 = null
			for u in arena.units:
				if u.dead or u.kind != "hero" or u.team == caster.team or not u.is_targetable() or not u.visible_to(caster):
					continue
				if caster.distance_to(u) <= float(sp["range"]) and (best2 == null or u.hp < best2.hp):
					best2 = u
			if best2 != null:
				var dmg2 = execute_damage(sp, caster.level, best2)
				var dash = float(sp.get("dash", 0.0))
				if dash > 0.0:   # short lunge onto the target (stops at melee reach)
					var gap = caster.distance_to(best2)
					if gap > 1.6:
						var dv = best2.global_position - caster.global_position
						dv.y = 0.0
						var step = minf(dash, gap - 1.4)
						var to2 = arena.clamp_point(caster.global_position + dv.normalized() * step)
						PixelFx.play(arena, "poof", caster.global_position, {"scale": 0.6, "minor": true})
						caster.global_position = to2
						caster.face_point(best2.global_position)
				best2.take_damage(dmg2, caster, true)
				PixelFx.play(arena, "crit", best2.global_position, {"scale": 1.0})
				arena.spawn_popup(best2.global_position + Vector3(0, 3.0, 0), "斩杀 %d" % int(dmg2), Color(1.0, 0.35, 0.25))
				ok = true
				if best2.dead and sp.has("kill_reset"):
					# a kill refunds part of the cooldown (applied after the cooldown starts below) and speeds the caster up
					caster.set_meta("spell_reset", [idx, float(sp["kill_reset"])])
					if sp.has("kill_haste"):
						caster.add_status("haste", float(sp["kill_haste"]["secs"]), {"pct": float(sp["kill_haste"]["pct"])})
		"heal":
			var pct = float(sp["heal_pct"]) + float(sp.get("per_level_pct", 0.0)) * lv
			var targets = [caster]
			var worst = null
			for h in arena.heroes:
				if h != caster and not h.dead and h.team == caster.team and caster.distance_to(h) <= float(sp["radius"]):
					if worst == null or h.hp / h.max_hp < worst.hp / worst.max_hp:
						worst = h
			if worst != null:
				targets.append(worst)
			for t in targets:
				t.heal(t.max_hp * pct * (1.0 + caster.item_bonus.get("heal_power", 0.0)))
				if sp.has("haste"):
					t.add_status("haste", float(sp["haste"]["secs"]), {"pct": float(sp["haste"]["pct"])})
				PixelFx.play(arena, "heal", t.global_position, {"height": 0.2, "scale": 0.8, "minor": true})
			ok = true
		"cleanse":
			caster.stun_left = 0.0
			for s in ["slow", "root", "silence", "fear", "vulnerable", "shred", "weaken", "bleed", "stasis", "airborne"]:   # E: cleanse breaks 司空曜 R 定格 (stasis)
				caster.status.erase(s)
			caster.add_status("cc_immune", float(sp["tenacity_secs"]))
			PixelFx.play(arena, "bloom_viola", caster.global_position, {"scale": 0.6, "minor": true})
			ok = true
		"exhaust":
			var near = null
			for u in arena.units:
				if u.dead or u.kind != "hero" or u.team == caster.team or not u.is_targetable() or not u.visible_to(caster):
					continue
				if caster.distance_to(u) <= float(sp["range"]) and (near == null or caster.distance_to(u) < caster.distance_to(near)):
					near = u
			if near != null:
				near.add_status("slow", float(sp["secs"]), {"pct": float(sp["slow"])})
				near.add_status("weaken", float(sp["secs"]), {"pct": float(sp["weaken"])})
				PixelFx.play(arena, "slowed", near.global_position, {"scale": 0.9, "minor": true})
				ok = true
		"haste":
			caster.status.erase("slow")
			caster.add_status("haste", float(sp["secs"]), {"pct": float(sp["pct"])})
			ok = true
		"barrier":
			caster.shield += (float(sp["shield"]) + float(sp.get("per_level", 0.0)) * lv) * (1.0 + caster.item_bonus.get("heal_power", 0.0))
			caster.add_status("barrier_fx", float(sp["secs"]))
			PixelFx.play(arena, "shield_block", caster.global_position, {"scale": 0.9, "minor": true})
			ok = true
		"reveal":
			for u in arena.units:
				if not u.dead and u.team != caster.team and u.team >= 0 and caster.distance_to(u) <= float(sp["radius"]):
					u.add_status("revealed", float(sp["secs"]))
					u.status.erase("stealth")
			PixelFx.play(arena, "eclipse_lila", caster.global_position, {"scale": 1.0, "minor": true})
			ok = true
		"fury":
			caster.add_status("atk_speed", float(sp["secs"]), {"pct": float(sp["atk_speed"])})
			caster.add_status("lifesteal", float(sp["secs"]), {"pct": float(sp["lifesteal"])})
			PixelFx.play(arena, "rage_selena", caster.global_position, {"scale": 0.7, "minor": true})
			ok = true
	if ok:
		caster.spells[idx]["cd_left"] = cooldown_of(caster, idx)
		if caster.has_meta("spell_reset"):
			var rs = caster.get_meta("spell_reset")
			caster.remove_meta("spell_reset")
			if int(rs[0]) == idx:
				caster.spells[idx]["cd_left"] *= 1.0 - float(rs[1])
				arena.spawn_popup(caster.global_position + Vector3(0, 3.6, 0), "斩杀重置", Color(1.0, 0.8, 0.4))
		arena.audio.play("cast_dark", caster.global_position)
		if caster.is_player:
			arena.game_event.emit("spell_cast", {"id": sp["id"]})
	return ok
