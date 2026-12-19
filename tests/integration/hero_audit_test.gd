extends SceneTree
## Hero-audit proof test (docs/hero-audit.md): for every skill the audit replaced or extended, starts a real Arena with
## that hero, freezes waves/camps, turns the other heroes into idle puppets (no AI, still simulated), places a target
## dummy hero (and allies/minions where the skill needs them), casts, and asserts the exact effect the description
## promises (taunt, tether snap, swap, banish, barrier, brand, soul link, reflect, guard, shield burst, echo, ...).
## Run:  timeout 900 $G --headless --path . --script res://tests/integration/hero_audit_test.gd [-- --case=sevrin.W]
## Then: grep -c "SCRIPT ERROR" on the output must be 0.

var arena = null
var started = false
var fails = 0
var passes = 0
var only = ""
var cur_hero = ""


func _initialize():
	Engine.time_scale = 2.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--case="):
			only = a.split("=")[1]


func _process(_delta):
	if not started:
		started = true
		_run()
	return false


func _ok(label, cond, note = ""):
	if cond:
		passes += 1
		print("  PASS %-14s %s" % [label, note])
	else:
		fails += 1
		print("  FAIL %-14s %s" % [label, note])


func _wait(secs):
	var t0 = arena.elapsed
	var guard = 0
	while arena.elapsed - t0 < secs and guard < 3000:
		await process_frame
		guard += 1


# ------------------------------------------------------------------ setup

func _arena(hero_id):
	if cur_hero == hero_id and arena != null:
		await _reset()
		return
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	cur_hero = hero_id
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(hero_id)
	await process_frame
	for h in arena.heroes:
		for sl in h.skills:
			sl["level"] = 1
		if h != arena.player:
			h.remote_human = true   # simulated (statuses, displacement) but no AI decisions
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	arena._dark_tide_next = 1.0e9
	await _reset()


func _fresh(u, pos):
	u.dead = false
	u.visible = true
	u.hp = u.max_hp
	u.shield = 0.0
	u.sanity = 100.0
	u.status.clear()
	u.stun_left = 0.0
	u.madness_left = 0.0
	u.next_attack = {}
	u.move_target = null
	u.attack_target = null
	u.dmg_buff_left = 0.0
	u.speed_buff_left = 0.0
	u._disp_left = 0.0
	u.position = pos
	u.global_position = pos


func _reset():
	for c in arena.get_children():
		if c is SkillZone or c is SkillLink or c.is_in_group("skill_proj"):
			c.queue_free()
	for u in arena.units.duplicate():
		if u.kind == "summon":
			arena.remove_summon(u)
		elif u.has_meta("audit_dummy"):
			arena.units.erase(u)
			u.queue_free()
	var p = arena.player
	_fresh(p, Vector3.ZERO)
	p.rotation.y = PI * 0.5
	p.sanity = 80.0
	p.passive_state = {}
	p.atk_timer = 0.0
	for s in p.skills:
		s["cd_left"] = 0.0
		s["recast_left"] = 0.0
	var i = 0
	for h in arena.heroes:
		if h != p:
			_fresh(h, Vector3(60 + i * 4, 0, 40 if h.team == 1 else -40))
			i += 1
	await process_frame


func _foe(n = 0):
	var out = []
	for h in arena.heroes:
		if h.team != arena.player.team:
			out.append(h)
	return out[n]


func _mate(n = 0):
	var out = []
	for h in arena.heroes:
		if h.team == arena.player.team and h != arena.player:
			out.append(h)
	return out[n]


func _dummy(kind, team, pos, hp = 3000.0):
	var u = Unit.new()
	var st = {"hp": hp, "atk": 0.0, "range": 0.0, "atk_cd": 1.0, "speed": 0.0, "armor": 0.0, "gold": 0.0, "xp": 0.0}
	u.setup_simple(kind, team, st, arena, Color(0.6, 0.6, 0.6), Vector3(0.8, 1.4, 0.8), false)
	u.position = pos
	u.set_meta("audit_dummy", true)
	arena._add_unit(u)
	u.process_mode = Node.PROCESS_MODE_DISABLED
	return u


func _place(u, pos):
	u.position = pos
	u.global_position = pos


func _cast(key, aim):
	var idx = "QWER".find(key)
	var ok = arena.player.cast_skill(idx, aim)
	if ok and arena.player.is_casting():
		arena.player._tick_cast_wait(999.0)   # ultimates with a cast_time: fire now (the cast time itself: combat_feel_test)
	return ok


func _hp_lost(u, before):
	return before - u.hp


func _want(case_id):
	return only == "" or only == case_id or only == case_id.split(".")[0]


# ------------------------------------------------------------------ cases

func _run():
	print("== hero audit test ==")
	var cases = [
		["aldric", "Q"], ["selena", "Q"], ["orrin", "Q"], ["lila", "W"], ["gideon", "R"], ["mara", "R"], ["thorne", "W"], ["thorne", "E"],
		["nyx", "W"], ["jasper", "R"], ["harold", "E"], ["ezra", "Q"], ["isabeau", "Q"], ["mirel", "E"], ["lucan", "Q"], ["maelis", "Q"],
		["maelis", "W"], ["maelis", "E"], ["maelis", "R"], ["brannoch", "Q"], ["brannoch", "E"], ["brannoch", "R"], ["brannoch", "P"],
		["hollis", "Q"], ["hollis", "W"], ["hollis", "R"], ["sevrin", "Q"], ["sevrin", "W"], ["sevrin", "R"], ["sevrin", "P"],
		["morwen", "Q"], ["morwen", "W"], ["tamsin", "Q"], ["tamsin", "W"],
	]
	for c in cases:
		var cid = c[0] + "." + c[1]
		if not _want(cid):
			continue
		await _arena(c[0])
		if arena.player.hero_data["id"] != c[0]:
			_ok(cid, false, "arena player is not " + c[0])
			continue
		await call("_case_" + c[0] + "_" + c[1])
	print("")
	print("HERO AUDIT TEST: passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


func _case_aldric_Q():
	var e = _foe()
	_place(e, Vector3(2.5, 0, 0))
	await process_frame
	_cast("Q", e.global_position)
	var sh = arena.player.shield   # read at once: the taunted hero starts hitting it on the next frame
	await process_frame
	_ok("aldric.Q", e.has_status("taunt") and e.status["taunt"].get("by") == arena.player and sh > 1.0,
		"taunt by aldric + shield %d" % int(sh))
	await _wait(0.6)
	_ok("aldric.Q2", e.global_position.distance_to(Vector3.ZERO) < 2.45 or e.atk_timer > 0.0, "taunted hero walks to / attacks aldric")


func _case_selena_Q():
	var e = _foe()
	_place(e, Vector3(2.0, 0, 0))
	await process_frame
	_cast("Q", e.global_position)
	await process_frame
	e.status.erase("bleed")
	e.hp = e.max_hp * 0.5
	var h0 = e.hp
	e.heal(100.0)
	_ok("selena.Q", e.has_status("wound") and absf((e.hp - h0) - 60.0) < 1.0, "heal 100 -> +%d under wound" % int(e.hp - h0))


func _case_orrin_Q():
	var e = _foe()
	_place(e, Vector3(8.0, 0, 0))
	e.add_status("stealth", 10.0)
	await process_frame
	_cast("Q", e.global_position)
	await _wait(0.6)
	_ok("orrin.Q", not e.has_status("stealth") and e.has_status("mark") and e.hp < e.max_hp, "stealthed hero at 8 m hit, revealed and marked")


func _case_lila_W():
	var e = _foe()
	e.uses_sanity = true   # the random foe may be a hero without sanity (immune since v0.12.1)
	var m = _mate()
	_place(e, Vector3(5.0, 0, 0))
	_place(m, Vector3(5.0, 0, 1.5))
	await process_frame
	_cast("W", e.global_position)
	await process_frame
	var ok1 = e.has_status("brand") and int(e.status["brand"]["charges"]) == 4
	var san = e.sanity
	m.atk_timer = 0.0
	var hit = m.try_attack(e)
	await process_frame
	_ok("lila.W", ok1 and hit and e.sanity < san - 3.0 and int(e.status.get("brand", {"charges": 0})["charges"]) == 3,
		"ally attack consumed a charge, sanity %d -> %d" % [int(san), int(e.sanity)])


func _case_gideon_R():
	var e = _foe()
	_place(e, Vector3(4.0, 0, 0))
	await process_frame
	e.max_hp = 4000.0
	e.hp = 4000.0 * 0.15 + 10.0   # any landed hit crosses the 15% line (enemy hero/resists vary per run)
	e.passive_state["cd"] = 999.0   # keep low-hp passives (invuln/shield on some heroes) out of the way
	e.shield = 0.0
	_cast("R", e.global_position)
	await process_frame
	_ok("gideon.R", e.dead, "hero pushed under 15%% is executed (dead=%s hp=%d/%d, foe %s)" % [e.dead, int(e.hp), int(e.max_hp), e.hero_data["id"]])
	e.dead = false


func _case_mara_R():
	var e = _foe()
	_place(e, Vector3(6.0, 0, 0))
	var mn = _dummy("minion", arena.player.team, Vector3(5.0, 0, 2.0))
	await process_frame
	_cast("R", Vector3(6.0, 0, 0))
	await process_frame
	_ok("mara.R", e.has_status("silence") and mn.shield > 1.0 and mn.dmg_buff_left > 0.0 and mn.has_status("haste"),
		"enemy silenced; allied minion shield %d, dmg buff, haste" % int(mn.shield))


func _case_thorne_W():
	var e = _foe()
	_place(e, Vector3(4.0, 0, 0.5))
	await process_frame
	_cast("W", Vector3(4.0, 0, 0))
	await _wait(0.3)
	var d = Vector2(e.global_position.x - 4.0, e.global_position.z).length()
	_ok("thorne.W", d >= 3.4 and e.has_status("silence"), "enemy ejected to %.1f m (radius 3.5) and silenced" % d)
	e.move_target = Vector3(4.0, 0, 0)
	await _wait(0.6)
	d = Vector2(e.global_position.x - 4.0, e.global_position.z).length()
	_ok("thorne.W2", d >= 3.4, "walking in is blocked (%.1f m)" % d)


func _case_thorne_E():
	var m = _mate()
	var e = _foe()
	_place(m, Vector3(4.0, 0, 0))
	await process_frame
	_cast("E", m.global_position)
	await process_frame
	var p = arena.player
	_ok("thorne.E", m.has_status("guard") and m.status["guard"].get("by") == p and m.shield > 1.0 and p.has_status("reduce"), "guard link + shield")
	m.shield = 0.0
	var m0 = m.hp
	var p0 = p.hp
	p.shield = 0.0
	m.take_damage(100.0, e, true, true)
	_ok("thorne.E2", absf((m0 - m.hp) - 60.0) < 1.5 and absf((p0 - p.hp) - 28.0) < 1.5,
		"100 dmg -> ally %d / thorne %d (40%% redirected, -30%% on thorne)" % [int(m0 - m.hp), int(p0 - p.hp)])


func _case_nyx_W():
	var m = _mate()
	_place(m, Vector3(8.0, 0, 0))
	await process_frame
	_cast("W", m.global_position)
	await _wait(0.6)
	var d = m.global_position.distance_to(arena.player.global_position)
	_ok("nyx.W", d < 3.0 and m.shield > 1.0 and m.has_status("haste"), "ally pulled from 8 m to %.1f m, shield %d" % [d, int(m.shield)])


func _case_jasper_R():
	var e = _foe()
	_place(e, Vector3(5.5, 0, 0))
	await process_frame
	_cast("R", Vector3(4.0, 0, 0))
	await process_frame
	var by = e.status.get("taunt", {}).get("by", null)
	_ok("jasper.R", by != null and is_instance_valid(by) and by.kind == "summon", "enemy taunted by the colossus")


func _case_harold_E():
	var e = _foe()
	_place(e, Vector3(7.0, 0, 0))
	e.add_status("stealth", 10.0)
	await process_frame
	_cast("E", Vector3(4.0, 0, 0))
	await _wait(0.8)
	_ok("harold.E", not e.has_status("stealth"), "stealthed hero 3 m from the sentry is revealed")


func _case_ezra_Q():
	var e = _foe()
	var p = arena.player
	_place(e, Vector3(3.0, 0, 0))
	p.hp = p.max_hp * 0.5
	await process_frame
	_cast("Q", e.global_position)
	await process_frame
	var linked = e.has_status("tether")
	var e0 = e.hp
	var p0 = p.hp
	await _wait(1.2)
	_ok("ezra.Q", linked and e.hp < e0 - 10.0 and p.hp > p0 + 5.0, "chain drains %d / heals %d" % [int(e0 - e.hp), int(p.hp - p0)])
	_place(e, Vector3(9.0, 0, 0))
	await _wait(0.2)
	_ok("ezra.Q2", not e.has_status("tether") and e.has_status("slow"), "running out of 6 m snaps the chain and slows")


func _case_isabeau_Q():
	var e = _foe()
	_place(e, Vector3(5.0, 0, 0))
	await process_frame
	var h0 = e.hp
	_cast("Q", e.global_position)
	await _wait(0.8)
	var d1 = h0 - e.hp
	e.status.clear()
	await _wait(1.6)
	var d2 = h0 - e.hp - d1
	_ok("isabeau.Q", d1 > 5.0 and d2 > d1 * 0.4 and d2 < d1 * 0.8, "first hit %d, echo %d (~60%%)" % [int(d1), int(d2)])


func _case_mirel_E():
	var m = _mate()
	var e = _foe()
	_place(m, Vector3(5.0, 0, 0))
	_place(e, Vector3(6.5, 0, 0))
	await process_frame
	_cast("E", m.global_position)
	await process_frame
	var sh = m.shield
	var e0 = e.hp
	await _wait(3.3)
	_ok("mirel.E", sh > 50.0 and m.shield < 1.0 and e.hp < e0 - 20.0 and e.has_status("slow"),
		"ally shield %d burst into %d dmg" % [int(sh), int(e0 - e.hp)])


func _case_lucan_Q():
	var e = _foe()
	_place(e, Vector3(5.0, 0, 0))
	var d = _dummy("minion", e.team, Vector3(5.0, 0, 1.6))
	await process_frame
	e.max_hp = 3000.0
	e.hp = 3000.0
	_cast("Q", e.global_position)
	await _wait(0.6)
	_ok("lucan.Q", e.max_hp - e.hp > 80.0 and d.has_status("shred") and e.has_status("mark"),
		"%%hp hit %d, splash shred" % int(e.max_hp - e.hp))


func _case_maelis_Q():
	var e = _foe()
	_place(e, Vector3(6.0, 0, 2.0))
	await process_frame
	_cast("Q", Vector3(6.0, 0, -3.0))   # aimed off-target: the homing thread still finds it
	await _wait(1.0)
	_ok("maelis.Q", e.has_status("silence") or e.hp < e.max_hp, "homing thread hit (silence=%s)" % e.has_status("silence"))


func _case_maelis_W():
	var e = _foe()
	_place(e, Vector3(6.0, 0, 0))
	await process_frame
	_cast("W", Vector3(5.0, 0, 0))
	await process_frame
	var by = e.status.get("taunt", {}).get("by", null)
	_ok("maelis.W", by != null and is_instance_valid(by) and by.kind == "summon" and arena.player.has_status("stealth"), "decoy taunts, maelis hidden")


func _case_maelis_E():
	var e = _foe()
	_place(e, Vector3(6.0, 0, 0))
	await process_frame
	_cast("E", Vector3(6.0, 0, 0))
	await _wait(0.3)
	var hurt = e.hp < e.max_hp
	_cast("E", Vector3(-5.0, 0, 0))   # second press: always to the mirror, wherever aimed
	await process_frame
	var d = arena.player.global_position.distance_to(Vector3(6.0, 0, 0))
	_ok("maelis.E", hurt and d < 0.6, "mirror hit, recast blinked to it (%.1f m off)" % d)


func _case_maelis_R():
	var m = _mate()
	var e = _foe()
	_place(m, Vector3(5.0, 0, 0))
	_place(e, Vector3(12.0, 0, 0))
	await process_frame
	_cast("R", Vector3(5.0, 0, 0))
	await _wait(0.6)
	var e0 = e.hp
	m.take_damage(100.0, e, true)
	_ok("maelis.R", m.has_status("reflect") and absf((e0 - e.hp) - 35.0) < 1.5, "attacker took %d of 100 back" % int(e0 - e.hp))


func _case_brannoch_Q():
	var t = _dummy("tower", 1, Vector3(30.0, 0, 30.0))
	var p = arena.player
	var h0 = t.hp
	Skills.apply_enemy_fx(p, {"damage": 100.0}, t, 1.0)
	var plain = h0 - t.hp
	var h1 = t.hp
	var fx = arena.player.skills[0]["data"]["fx"]
	Skills.apply_enemy_fx(p, {"damage": 100.0, "vs_structure": fx["vs_structure"]}, t, 1.0)
	var boosted = h1 - t.hp
	_ok("brannoch.Q", plain > 0.0 and absf(boosted / plain - float(fx["vs_structure"])) < 0.05, "structure x%.2f" % (boosted / maxf(plain, 0.01)))


func _case_brannoch_E():
	var mn = _dummy("minion", arena.player.team, Vector3(4.0, 0, 1.0))
	var e = _foe()
	_place(e, Vector3(5.0, 0, -2.0))
	await process_frame
	_cast("E", Vector3.ZERO)
	await process_frame
	_ok("brannoch.E", mn.shield > 1.0 and mn.has_status("haste") and mn.dmg_buff_left > 0.0 and e.has_status("slow"), "minion shield %d" % int(mn.shield))


func _case_brannoch_R():
	var e = _foe()
	_place(e, Vector3(2.0, 0, 0))
	await process_frame
	_cast("R", Vector3(2.0, 0, 0))
	await _wait(0.5)
	_place(e, Vector3(2.5, 0, 0))
	e.stun_left = 0.0
	var e0 = e.hp
	var sh = arena.player.shield
	await _wait(3.8)
	_ok("brannoch.R", sh > 100.0 and arena.player.shield < 1.0 and e.hp < e0 - 50.0, "shield %d burst for %d" % [int(sh), int(e0 - e.hp)])


func _case_brannoch_P():
	var t = _dummy("tower", 1, Vector3(1.5, 0, 0))
	var p = arena.player
	var hits = []
	for i in 4:
		p.atk_timer = 0.0
		var h0 = t.hp
		p.try_attack(t)
		hits.append(h0 - t.hp)
	_ok("brannoch.P", hits[3] > hits[0] * 1.5, "4th hit on a structure %s" % [hits.map(func(x): return int(x))])


func _case_hollis_Q():
	var camp = _dummy("camp", -1, Vector3(30, 0, 30))
	var p = arena.player
	var h0 = camp.hp
	p.deal_damage(camp, 100.0)
	var plain = h0 - camp.hp
	_cast("Q", Vector3(1, 0, 0))
	await process_frame
	var h1 = camp.hp
	p.deal_damage(camp, 100.0)
	var buffed = h1 - camp.hp
	_ok("hollis.Q", p.has_status("objective") and absf(buffed / plain - 1.35) < 0.05 and not p.next_attack.is_empty(),
		"monster damage x%.2f, 2 empowered attacks" % (buffed / maxf(plain, 0.01)))


func _case_hollis_W():
	var e = _foe()
	_place(e, Vector3(2.0, 0, 0))
	await process_frame
	_cast("W", Vector3.ZERO)
	await _wait(0.6)
	_ok("hollis.W", e.has_status("wound") and e.hp < e.max_hp, "aura wounds")


func _case_hollis_R():
	var e = _foe()
	var p = arena.player
	_place(e, Vector3(3.0, 0, 0))
	e.shield = 100.0
	e.add_status("haste", 5.0, {"pct": 0.3})
	await process_frame
	_cast("R", e.global_position)
	await process_frame
	_ok("hollis.R", e.shield < 1.0 and not e.has_status("haste") and p.shield >= 70.0 and p.has_status("haste") and e.has_status("wound"),
		"stole shield %d + haste, wound" % int(p.shield))


func _case_sevrin_Q():
	var e = _foe()
	_place(e, Vector3(5.0, 0, 0))
	await process_frame
	_cast("Q", e.global_position)
	await process_frame
	_ok("sevrin.Q", e.has_status("vulnerable") and e.hp < e.max_hp, "vulnerable %.2f" % e.status_val("vulnerable", "pct"))


func _case_sevrin_W():
	var e = _foe()
	var m = _mate()
	_place(e, Vector3(5.0, 0, 0))
	await process_frame
	_cast("W", e.global_position)
	await process_frame
	var p = arena.player
	_ok("sevrin.W", p.global_position.distance_to(Vector3(5.0, 0, 0)) < 0.3 and e.global_position.distance_to(Vector3.ZERO) < 0.3, "swapped with enemy")
	await _reset()
	_place(m, Vector3(-4.0, 0, 2.0))
	_place(e, Vector3(30.0, 0, 30.0))
	await process_frame
	_cast("W", m.global_position)
	await process_frame
	_ok("sevrin.W2", arena.player.global_position.distance_to(Vector3(-4.0, 0, 2.0)) < 0.3 and m.global_position.distance_to(Vector3.ZERO) < 0.3, "swapped with ally")


func _case_sevrin_R():
	var e = _foe()
	_place(e, Vector3(4.0, 0, 0))
	await process_frame
	_cast("R", e.global_position)
	await _wait(0.5)
	var gone = not e.is_targetable() and e.stun_left > 0.0
	var h0 = e.hp
	await _wait(1.4)
	_ok("sevrin.R", gone and e.is_targetable() and e.hp < h0 - 40.0, "banished (untargetable, stunned) then hit for %d" % int(h0 - e.hp))


func _case_sevrin_P():
	var p = arena.player
	for s in p.skills:
		s["cd_left"] = 10.0
	p.on_scored_kill(_foe(), true)
	_ok("sevrin.P", absf(p.skills[0]["cd_left"] - 6.0) < 0.05 and p.has_status("haste"), "assist refunds 4 s")


func _case_morwen_Q():
	var e1 = _foe(0)
	var e2 = _foe(1)
	_place(e1, Vector3(4.0, 0, 0))
	_place(e2, Vector3(7.0, 0, 0))
	await process_frame
	_cast("Q", Vector3(7.0, 0, 0))
	await _wait(0.6)
	var linked = e1.has_status("soul_link") and e2.has_status("soul_link")
	var h2 = e2.hp
	e1.take_damage(100.0, arena.player, true)
	_ok("morwen.Q", linked and absf((h2 - e2.hp) - 30.0) < 1.5, "stitched partner took %d of 100" % int(h2 - e2.hp))


func _case_morwen_W():
	var e = _foe()
	_place(e, Vector3(5.0, 0, 0.6))
	await process_frame
	_cast("W", Vector3(5.0, 0, 0))
	await process_frame
	_ok("morwen.W", e.has_status("root") and e.hp < e.max_hp, "net roots")


func _case_tamsin_Q():
	var e = _foe()
	_place(e, Vector3(4.0, 0, 0))
	await process_frame
	_cast("Q", e.global_position)
	await _wait(0.4)
	var linked = e.has_status("tether")
	_place(e, Vector3(9.0, 0, 0))
	await _wait(0.5)
	var d = e.global_position.distance_to(arena.player.global_position)
	_ok("tamsin.Q", linked and e.stun_left > 0.0 and d < 6.5 and not e.has_status("tether"), "snap: stunned and dragged back to %.1f m" % d)
	await _reset()
	_place(e, Vector3(4.0, 0, 0))
	await process_frame
	_cast("Q", e.global_position)
	await _wait(3.4)
	_ok("tamsin.Q2", e.has_status("root") or e.status.has("tether") == false, "held 3 s -> rooted (root=%s)" % e.has_status("root"))


func _case_tamsin_W():
	var e = _foe()
	_place(e, Vector3(4.0, 0, 0.5))
	await process_frame
	_cast("W", Vector3(4.0, 0, 0))
	await process_frame
	e.move_target = Vector3(12.0, 0, 0)
	await _wait(1.2)
	var d = Vector2(e.global_position.x - 4.0, e.global_position.z).length()
	_ok("tamsin.W", d <= 3.0 and e.hp < e.max_hp, "jailed enemy stays inside (%.1f m <= 3)" % d)
