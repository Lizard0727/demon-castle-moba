class_name ItemPassives
extends RefCounted
## Item passive effects (docs/items.md "道具特效", docs/balance-v0.7.md). Data-driven: an item may carry
## `"passive": {"id", "type", ...}`; the engine collects the passives of a hero's items in Unit.rebuild_item_bonus
## (one per `id`: two items with the same passive id do not stack) and calls the hooks below from Unit / Skills.
## Effects reuse the skill fx primitives (Skills.apply_enemy_fx / apply_self_fx: slow, wound, shred, vulnerable, bleed,
## mark, shield, reduce, haste, lifesteal, atk_speed, cleanse, cd_refund ...). Item damage is dealt with
## from_skill = false, so it never re-triggers `on_spell`.
##
## Types:
##   on_hit     basic attack hits: {fx?, self_fx?, damage?, atk_ratio?, pct_hp?, dmg_type?, n? (every nth hit), cd?, heroes_only?}
##   on_spell   a skill damages an enemy hero: same fields as on_hit (cd recommended)
##   low_hp     hp drops under `below`: {below, cd, self_fx, text?}
##   on_cc      hard crowd control lands (stun/root/fear/taunt/silence): {cd, self_fx (cleanse...), text?}
##   on_takedown kill or assist on an enemy hero: {self_fx}
##   aura       every 0.5 s: {radius, ally_status?: {name: data}, enemy_status?: {name: data}} (statuses last 0.7 s)
##   shield_break  {pct}: damage that hits a shield is worth (1 + pct) against it
##   giant_slayer  {max}: + up to `max` damage vs targets with more max hp (full bonus at +`span` hp, default 1500)
##   cc_ward    {cd}: blocks the next skill that would crowd-control the holder, then recharges

const HARD_CC := ["stun", "root", "silence", "fear", "taunt", "knock", "pull", "banish"]
const STRUCTURES := ["tower", "seal", "throne"]


## Passives of `items`, one per passive id (first item wins).
static func collect(items: Array) -> Array:
	var out: Array = []
	var seen := {}
	for it in items:
		var p = it.get("passive", null)
		if not (p is Dictionary):
			continue
		var pid := str(p.get("id", it.get("id", "")))
		if seen.has(pid):
			continue
		seen[pid] = true
		var q: Dictionary = p.duplicate(true)
		q["id"] = pid
		q["item"] = str(it.get("id", ""))
		out.append(q)
	return out


## First passive of `type` the unit has ({} when none).
static func find(u, type: String) -> Dictionary:
	for p in u.item_passives:
		if str(p.get("type", "")) == type:
			return p
	return {}


static func _ready(u, p: Dictionary) -> bool:
	return float(u.item_state.get("cd:" + str(p["id"]), 0.0)) <= 0.0


static func _start_cd(u, p: Dictionary) -> void:
	if p.has("cd"):
		u.item_state["cd:" + str(p["id"])] = float(p["cd"])


## Seconds of cooldown left on passive `pid` (0 when ready) - for UI / tests.
static func cooldown_left(u, pid: String) -> float:
	return float(u.item_state.get("cd:" + pid, 0.0))


## Damage + status part shared by on_hit / on_spell.
static func _proc(u, p: Dictionary, t) -> void:
	if not Unit.valid(t) or t.team == u.team:
		return
	if p.get("heroes_only", false) and t.kind != "hero":
		return
	var dmg: float = float(p.get("damage", 0.0)) + float(p.get("atk_ratio", 0.0)) * u.atk
	if p.has("pct_hp") and not (t.kind in STRUCTURES):
		var extra: float = float(p["pct_hp"]) * t.max_hp
		if t.kind != "hero":
			extra = minf(extra, float(p.get("monster_cap", 60.0)))
		dmg += extra
	if dmg > 0.0:
		u.deal_damage(t, dmg, false, str(p.get("dmg_type", "phys")), false)
	if p.has("fx") and Unit.valid(t):
		Skills.apply_enemy_fx(u, p["fx"], t, 1.0, {"origin": u.global_position})
	if p.has("self_fx"):
		Skills.apply_self_fx(u, p["self_fx"], 1.0)


## Hook: a basic attack of `u` hit `t` (Unit.try_attack).
static func on_attack(u, t) -> void:
	for p in u.item_passives:
		if str(p.get("type", "")) != "on_hit" or not _ready(u, p):
			continue
		if p.get("heroes_only", false) and (t == null or t.kind != "hero"):
			continue
		if p.has("n"):
			var key := "n:" + str(p["id"])
			var n := int(u.item_state.get(key, 0)) + 1
			if n < int(p["n"]):
				u.item_state[key] = n
				continue
			u.item_state[key] = 0
		_start_cd(u, p)
		_proc(u, p, t)


## Hook: a skill of `u` dealt damage to `t` (Unit.deal_damage with from_skill).
static func on_spell(u, t) -> void:
	if t == null or t.kind != "hero" or t.team == u.team:
		return
	for p in u.item_passives:
		if str(p.get("type", "")) != "on_spell" or not _ready(u, p):
			continue
		_start_cd(u, p)
		_proc(u, p, t)


## Hook: `u` scored a kill or assist on `victim`.
static func on_takedown(u, victim) -> void:
	if victim == null or victim.kind != "hero":
		return
	for p in u.item_passives:
		if str(p.get("type", "")) == "on_takedown" and _ready(u, p):
			_start_cd(u, p)
			Skills.apply_self_fx(u, p.get("self_fx", {}), 1.0)


## Outgoing damage multiplier from item passives (giant_slayer).
static func damage_mult(u, t) -> float:
	var p := find(u, "giant_slayer")
	if p.is_empty() or t == null or t.kind != "hero":
		return 1.0
	var diff: float = t.max_hp - u.max_hp
	if diff <= 0.0:
		return 1.0
	return 1.0 + float(p.get("max", 0.2)) * clampf(diff / float(p.get("span", 1500.0)), 0.0, 1.0)


## Shield-break factor of a damage source (1.0 when none). Summons use their owner's items.
static func shield_factor(source) -> float:
	if source == null or not is_instance_valid(source):
		return 1.0
	var s = source
	if s.kind == "summon" and Unit.valid(s.summon_owner):
		s = s.summon_owner
	if not ("item_passives" in s):
		return 1.0
	var p := find(s, "shield_break")
	return 1.0 + float(p.get("pct", 0.0)) if not p.is_empty() else 1.0


## Hook (Skills.apply_enemy_fx): true when a cc_ward of `t` blocks the crowd control in `fx` (the ward recharges).
static func ward_blocks(t, fx: Dictionary) -> bool:
	if t == null or not ("item_passives" in t) or t.item_passives.is_empty():
		return false
	var hard := false
	for k in HARD_CC:
		if fx.has(k):
			hard = true
			break
	if not hard:
		return false
	var p := find(t, "cc_ward")
	if p.is_empty() or not _ready(t, p):
		return false
	_start_cd(t, p)
	t.arena.spawn_popup(t.global_position + Vector3(0, 3.0, 0), str(p.get("text", "抵挡控制")), Color(0.7, 0.85, 1.0))
	return true


## Per-frame hook for heroes: cooldowns, low_hp / on_cc triggers, auras.
static func tick(u, delta: float) -> void:
	if u.item_passives.is_empty():
		return
	for k in u.item_state.keys():
		if str(k).begins_with("cd:") and float(u.item_state[k]) > 0.0:
			u.item_state[k] = maxf(0.0, float(u.item_state[k]) - delta)
	for p in u.item_passives:
		match str(p.get("type", "")):
			"low_hp":
				if _ready(u, p) and u.hp / maxf(u.max_hp, 1.0) < float(p.get("below", 0.3)):
					_start_cd(u, p)
					Skills.apply_self_fx(u, p.get("self_fx", {}), 1.0)
					u.arena.spawn_popup(u.global_position + Vector3(0, 3.0, 0), str(p.get("text", "触发")), Color(1, 0.9, 0.4))
			"on_cc":
				if _ready(u, p) and _hard_cc(u):
					_start_cd(u, p)
					Skills.apply_self_fx(u, p.get("self_fx", {}), 1.0)
					u.arena.spawn_popup(u.global_position + Vector3(0, 3.0, 0), str(p.get("text", "净化")), Color(0.8, 0.95, 1.0))
			"aura":
				var key := "aura:" + str(p["id"])
				var left := float(u.item_state.get(key, 0.0)) - delta
				if left <= 0.0:
					left = 0.5
					_aura(u, p)
				u.item_state[key] = left


static func _hard_cc(u) -> bool:
	if u.stun_left > 0.25:
		return true
	for s in ["root", "fear", "taunt", "silence"]:
		if u.status.has(s) and float(u.status[s].get("left", 0.0)) > 0.25:
			return true
	return false


static func _aura(u, p: Dictionary) -> void:
	var r := float(p.get("radius", 7.0))
	for h in u.arena.heroes:
		if h.dead or u.distance_to(h) > r:
			continue
		var block = p.get("ally_status", {}) if h.team == u.team else p.get("enemy_status", {})
		for sname in block.keys():
			h.add_status(str(sname), 0.7, block[sname])
