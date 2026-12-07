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


## True when the hero (hero_roster dictionary) may use the spell (lane restrictions).
static func allowed(spell: Dictionary, hero_data: Dictionary) -> bool:
	var lane = str(hero_data.get("lane", ""))
	var only = spell.get("only_lanes", [])
	if only.size() > 0 and not (lane in only):
		return false
	return true


## Two spell ids for a hero: keeps valid requested ids, jungle heroes always carry 猎杀, others never do.
static func fix_choice(requested: Array, hero_data: Dictionary, rng: RandomNumberGenerator = null) -> Array:
	var out = []
	for id in requested:
		var sp = get_spell(str(id))
		if not sp.is_empty() and allowed(sp, hero_data) and not (str(id) in out):
			out.append(str(id))
	var jungle = str(hero_data.get("lane", "")) == "jungle"
	if jungle and not ("smite" in out):
		if out.size() >= 2:
			out.remove_at(1)
		out.insert(0, "smite") if out.size() == 0 else out.append("smite")
	var pool = []
	for s in all():
		if allowed(s, hero_data) and not (str(s["id"]) in out):
			pool.append(str(s["id"]))
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	if not jungle and not ("flash" in out) and out.size() < 2 and pool.has("flash"):
		out.append("flash")
		pool.erase("flash")
	while out.size() < 2 and pool.size() > 0:
		var i = rng.randi_range(0, pool.size() - 1)
		out.append(pool[i])
		pool.remove_at(i)
	return out.slice(0, 2)


static func cooldown_of(caster, idx: int) -> float:
	var sp = get_spell(caster.spells[idx]["id"])
	var cd = float(sp.get("cd", 100.0))
	return cd * (1.0 - clampf(caster.item_bonus.get("cdr", 0.0) * 0.5, 0.0, 0.2))


static func can_cast(caster, idx: int) -> bool:
	if caster.dead or idx < 0 or idx >= caster.spells.size():
		return false
	if caster.stun_left > 0.0 or caster.madness_left > 0.0:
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
				best.take_damage(dmg, caster, true)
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
				var dmg2 = float(sp["damage"]) + float(sp.get("per_level", 0.0)) * lv
				if best2.hp / best2.max_hp < float(sp["below"]):
					dmg2 *= float(sp["mult"])
				best2.take_damage(dmg2, caster, true)
				PixelFx.play(arena, "crit", best2.global_position, {"scale": 1.0})
				arena.spawn_popup(best2.global_position + Vector3(0, 3.0, 0), "斩杀 %d" % int(dmg2), Color(1.0, 0.35, 0.25))
				ok = true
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
			for s in ["slow", "root", "silence", "fear", "vulnerable", "shred", "weaken", "bleed"]:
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
		arena.audio.play("cast_dark", caster.global_position)
		if caster.is_player:
			arena.game_event.emit("spell_cast", {"id": sp["id"]})
	return ok
