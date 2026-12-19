extends RefCounted
## Structure rules (docs/towers.md "Altars and the crystal"): tower shot cadence and the hero-hit damage ramp, lane altar
## (祭坛 = kind "seal") shield when the tower in front of it falls, the base crystal (水晶 = kind "throne") shot stats and
## its shield cycle, guard-minion (保塔兵) condition. Host-side gameplay; all numbers in match_balance.json.
## Used through Arena (const StructureRules = preload(...)); no class_name so headless runs need no class-cache refresh.


static func _f(d: Dictionary, k: String, def: float) -> float:
	return float(d.get(k, def))


## Fills the derived crystal numbers once per match (before structures spawn): throne.atk / throne.hero_dmg_mult come from
## the nexus tower x throne.dmg_vs_tower unless they are set explicitly.
static func prepare_balance(balance: Dictionary) -> void:
	if not balance.has("throne"):
		return
	var th: Dictionary = balance["throne"]
	var nt: Dictionary = balance.get("nexus_tower", balance.get("tower", {}))
	var m = _f(th, "dmg_vs_tower", 1.3)
	if not th.has("atk"):
		th["atk"] = _f(nt, "atk", 110.0) * m
	if not th.has("hero_dmg_mult"):
		th["hero_dmg_mult"] = _f(nt, "hero_dmg_mult", 1.0) * m


## Per-structure config: the structure's own balance section (net_setup.st) over the `tower` section defaults.
static func _cfg(arena, s) -> Dictionary:
	var st: Dictionary = s.net_setup.get("st", {})
	var base: Dictionary = arena.balance.get("tower", {})
	return {
		"hero_atk_cd": _f(st, "hero_atk_cd", _f(base, "hero_atk_cd", s.atk_cd)),
		"ramp_pct": _f(st, "hero_ramp_pct", _f(base, "hero_ramp_pct", 0.0)),
		"ramp_gap": _f(st, "hero_ramp_reset", _f(base, "hero_ramp_reset", 1.5)),
		"ramp_max": int(_f(st, "hero_ramp_max", _f(base, "hero_ramp_max", 0.0))),
	}


## Seconds until the structure's next shot after shooting `target` (before attack-speed statuses).
static func shot_interval(arena, s, target) -> float:
	if target != null and is_instance_valid(target) and target.kind == "hero":
		return _cfg(arena, s)["hero_atk_cd"]
	return s.atk_cd


## Damage multiplier of this shot at `target` and the ramp bookkeeping: every consecutive shot at the same hero adds
## hero_ramp_pct of the base damage (shot 1 x1.00, shot 2 x1.03, ...). A different target, a non-hero target or a gap
## longer than the hero interval + hero_ramp_reset starts over. hero_ramp_max > 0 caps the number of stacks.
static func ramp_mult(arena, s, target) -> float:
	if target == null or not is_instance_valid(target) or target.kind != "hero":
		s.set_meta("ramp", {})
		return 1.0
	var c = _cfg(arena, s)
	var r: Dictionary = s.get_meta("ramp", {})
	var tid = target.get_instance_id()
	var n = 0
	if not r.is_empty() and int(r.get("id", 0)) == tid and arena.elapsed - float(r.get("t", -1e9)) <= float(c["hero_atk_cd"]) + float(c["ramp_gap"]):
		n = int(r.get("n", 0)) + 1
	if int(c["ramp_max"]) > 0:
		n = mini(n, int(c["ramp_max"]))
	s.set_meta("ramp", {"id": tid, "n": n, "t": arena.elapsed})
	return 1.0 + float(c["ramp_pct"]) * n


## Current ramp stacks of a structure (0 = fresh). For tests / HUD.
static func ramp_stacks(s) -> int:
	return int((s.get_meta("ramp", {}) as Dictionary).get("n", 0))


# ------------------------------------------------------------------ shields

## Gives a structure a timed shield: Unit.shield = max(current, amount) for `secs` seconds, then whatever is left goes.
static func grant_shield(arena, s, amount: float, secs: float) -> void:
	if s == null or not is_instance_valid(s) or s.dead or amount <= 0.0:
		return
	s.shield = maxf(s.shield, amount)
	s.set_meta("struct_shield_left", secs)
	s.set_meta("struct_shield_amount", amount)
	arena.spawn_popup(s.global_position + Vector3(0, 5.0, 0), "护盾 +%d" % int(round(amount)), Color(0.55, 0.8, 1.0))


## Lane altar: the tower in front of it (that lane's inner tower, tier 2) fell. Max hp +hp_bonus_pct (the added hp is
## healed too, permanent), then a shield of shield_pct x the altar's max hp before the bonus, for `secs`.
static func on_front_tower_down(arena, altar) -> void:
	if altar == null or not is_instance_valid(altar) or altar.dead or bool(altar.get_meta("front_shield_done", false)):
		return
	var c: Dictionary = arena.balance.get("seal", {}).get("front_down", {})
	if c.is_empty():
		return
	altar.set_meta("front_shield_done", true)
	var base_hp = altar.max_hp
	var add = base_hp * _f(c, "hp_bonus_pct", 0.2)
	altar.max_hp += add
	altar.hp += add
	grant_shield(arena, altar, base_hp * _f(c, "shield_pct", 1.2), _f(c, "secs", 120.0))
	var lane = int(altar.get_meta("lane", -1))
	var lname = arena.geo.lane_names[lane] if lane >= 0 and lane < arena.geo.lane_names.size() else ""
	arena.notice.emit("%s%s祭坛获得护盾（%d秒）" % ["我方" if altar.team == arena.player_team else "敌方", lname, int(_f(c, "secs", 120.0))])
	arena.game_event.emit("altar_shielded", {"team": altar.team, "lane": lane})


## True when the crystal can be hit: every structure it waits for (Unit.req_all, the base towers) is gone.
static func crystal_exposed(th) -> bool:
	if th == null or not is_instance_valid(th) or th.dead:
		return false
	for u in th.req_all:
		if is_instance_valid(u) and not u.dead:
			return false
	return true


## Host tick: timed shields run out; the crystal shield cycle (first shield the moment the crystal is exposed, then
## every `every` seconds counted from the previous grant; each lasts `lasts` seconds).
static func tick(arena, delta: float) -> void:
	for team in arena.thrones.keys():
		var th = arena.thrones[team]
		if not is_instance_valid(th) or th.dead:
			continue
		var c: Dictionary = arena.balance.get("throne", {}).get("shield", {})
		if not c.is_empty() and crystal_exposed(th):
			if not th.has_meta("cycle_next"):
				th.set_meta("cycle_next", arena.elapsed)
			if arena.elapsed >= float(th.get_meta("cycle_next")):
				th.set_meta("cycle_next", float(th.get_meta("cycle_next")) + _f(c, "every", 120.0))
				grant_shield(arena, th, th.max_hp * _f(c, "pct", 0.2), _f(c, "lasts", 60.0))
				arena.notice.emit("%s水晶获得护盾（%d秒）" % ["我方" if th.team == arena.player_team else "敌方", int(_f(c, "lasts", 60.0))])
				arena.game_event.emit("crystal_shielded", {"team": th.team})
	for s in arena.units:
		if not is_instance_valid(s) or not s.has_meta("struct_shield_left"):
			continue
		var left = float(s.get_meta("struct_shield_left")) - delta
		if left <= 0.0 or s.dead:
			s.remove_meta("struct_shield_left")
			s.shield = 0.0
		else:
			s.set_meta("struct_shield_left", left)


## Seconds of structure shield left (0 = none).
static func shield_left(s) -> float:
	return float(s.get_meta("struct_shield_left", 0.0)) if s != null and is_instance_valid(s) else 0.0


## Guard minions (保塔兵): a team whose lane altars are all destroyed, with its crystal still standing, adds them to
## every lane's wave.
static func guards_active(arena, team: int) -> bool:
	if not arena.balance.has("guard_minion"):
		return false
	var th = arena.thrones.get(team, null)
	if th == null or not is_instance_valid(th) or th.dead:
		return false
	for s in arena.seals[team].values():
		if is_instance_valid(s) and not s.dead:
			return false
	return true
