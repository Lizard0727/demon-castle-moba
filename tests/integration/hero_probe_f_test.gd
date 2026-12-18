extends SceneTree
## Batch-F hero probe (docs/heroes_ext_f.md): 达贡 (dagon) and 奈亚 (nyar).
## Part 1 (1v1, frozen world, other heroes idle puppets): every mechanic of the design is cast and asserted -
##   dagon: abyss mark + tide meter + full-tide tentacle slam (hits foes, heals both), choke (no healing, a dash pops it into a stun),
##   bond beam (35 % of the mark's damage moves to Dagon, frenzy: attack speed + unstoppable + bigger), vortex pull then ejection
##   toward the nearest allied carry, R'lyeh (hp floor 1, cooldown reset + damage up, debt settled at the end or cancelled by a takedown);
##   nyar: slime drop per 10 % hp lost + puddle absorb heal, Q recast pulls a slowed target, husk decoy (pop -> slimes + Q reset),
##   devour (true damage, below 25 % -> permanent max hp + full stability), giant form (shield, cleave, spray, closing blast).
## Part 2 (5v5 AI match, both heroes on team 0 played by bots, default 240 s): each must use at least 3 different skills.
## Run:  timeout 900 $G --headless --path . --script res://tests/integration/hero_probe_f_test.gd [-- --case=dagon.Q] [--match=240]
## Then: grep -c "SCRIPT ERROR" on the output must be 0. Exit 1 on any FAIL.

var arena = null
var started = false
var fails = 0
var passes = 0
var only = ""
var cur_hero = ""
var match_secs = 240.0
var shots = ""


func _initialize():
	Engine.time_scale = 2.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--case="):
			only = a.split("=")[1]
		if a.begins_with("--shots="):
			shots = a.split("=")[1]
		if a.begins_with("--match="):
			match_secs = float(a.split("=")[1])
	if shots != "":
		Engine.time_scale = 0.35


func _process(_delta):
	if not started:
		started = true
		_run()
	return false


func _ok(label, cond, note = ""):
	if cond:
		passes += 1
		print("  PASS %-20s %s" % [label, note])
	else:
		fails += 1
		print("  FAIL %-20s %s" % [label, note])


func _shot(name):
	if shots == "":
		return
	await process_frame
	await process_frame
	DirAccess.make_dir_recursive_absolute(shots)
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots, name])


func _wait(secs):
	var t0 = arena.elapsed
	var guard = 0
	while arena.elapsed - t0 < secs and guard < 6000:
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
			h.remote_human = true   # simulated, no AI decisions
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
	u.atk_timer = 0.0
	u.last_hit_time = -100.0
	u.passive_state = {}
	_place(u, pos)


func _reset():
	for c in arena.get_children():
		if c is SkillZone or c is SkillLink or c.is_in_group("skill_proj"):
			c.queue_free()
	for u in arena.units.duplicate():
		if u.kind == "summon":
			arena.remove_summon(u)
	var p = arena.player
	_fresh(p, Vector3.ZERO)
	p.rotation.y = PI * 0.5
	p.sanity = 80.0
	for s in p.skills:
		s["cd_left"] = 0.0
		s["recast_left"] = 0.0
	var i = 0
	for h in arena.heroes:
		if h != p:
			_fresh(h, Vector3(60 + i * 4, 0, 36 if h.team == 1 else -36))
			i += 1
	SkillExtF.debug = true
	SkillExtF.log.clear()
	for h in arena.heroes:
		for k in ["f_mark", "f_rlyeh", "f_hp_bonus", "f_devour", "f_init"]:
			if h.has_meta(k):
				h.remove_meta(k)
	await process_frame
	await process_frame
	p.recalc_stats()
	p.atk_range = float(p.base_stats.get("range", p.atk_range))


func _foe(n = 0):
	var out = []
	for h in arena.heroes:
		if h.team != arena.player.team:
			out.append(h)
	return out[n]


func _place(u, pos):
	u.position = pos
	u.global_position = pos


func _cast(key, aim):
	return arena.player.cast_skill("QWER".find(key), aim)


func _logs(kind):
	return SkillExtF.log.filter(func(e): return e["k"] == kind)


func _want(case_id):
	return only == "" or only == case_id or only == case_id.split(".")[0]




func _mate(n = 0):
	var out = []
	for h in arena.heroes:
		if h.team == arena.player.team and h != arena.player:
			out.append(h)
	return out[n]


func _run():
	print("== hero probe F ==")
	var cases = [["dagon", "P"], ["dagon", "Q"], ["dagon", "W"], ["dagon", "E"], ["dagon", "R"], ["dagon", "R2"],
		["nyar", "P"], ["nyar", "Q"], ["nyar", "W"], ["nyar", "E"], ["nyar", "R"]]
	for c in cases:
		var cid = c[0] + "." + c[1]
		if not _want(cid):
			continue
		await _arena(c[0])
		await call("_case_" + c[0] + "_" + c[1])
	if only == "" or only == "match":
		await _match()
	print("")
	print("HERO PROBE F: passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


## Dagon with one ally (marked) 2 m to his side and one foe 3 m ahead.
func _dagon_setup():
	var p = arena.player
	var m = _mate()
	_place(m, Vector3(0, 0, 2.0))
	var f = _foe()
	_place(f, Vector3(3.0, 0, 0))
	SkillExtF._set_mark(p, m)
	await _wait(0.3)
	return [p, m, f]


# ================================================================== 达贡

func _case_dagon_P():
	var r = await _dagon_setup()
	var p = r[0]; var m = r[1]; var f = r[2]
	_ok("dagon.P.mark", SkillExtF.mark_of(p) == m and m.status.has("abyss_mark"), "marked %s" % [m.hero_data["id"]])
	var t0 = SkillExt.meter(p)
	for i in 5:
		f.take_damage(60.0, m)
	_ok("dagon.P.tide", SkillExt.meter(p) > t0 + 20.0, "tide %d -> %d after the mark hit a hero 5x" % [int(t0), int(SkillExt.meter(p))])
	SkillExt.set_meter(p, SkillExt.meter_max(p))
	p.hp = p.max_hp * 0.6
	m.hp = m.max_hp * 0.6
	var hp_p = p.hp; var hp_m = m.hp; var hp_f = f.hp
	p.atk_timer = 0.0
	_place(f, Vector3(1.6, 0, 0))
	p.try_attack(f)
	_ok("dagon.P.slam", _logs("slam").size() == 1 and SkillExt.meter(p) < 1.0, "slam logged, tide reset")
	_ok("dagon.P.heal", p.hp > hp_p + 30 and m.hp > hp_m + 30, "self +%d mark +%d foe -%d" % [int(p.hp - hp_p), int(m.hp - hp_m), int(hp_f - f.hp)])
	p.passive_state["x_dg_cd"] = 0.0
	p.passive_state.erase("x_combat_t")
	p.last_hit_time = -100.0
	var m2 = _mate(1)
	_place(m2, Vector3(-3.0, 0, 0))
	p.cast_passive(Vector3(-3.0, 0, 0))
	_ok("dagon.P.switch", SkillExtF.mark_of(p) == m2 and not m.status.has("abyss_mark"), "out of combat the mark moved to %s" % [m2.hero_data["id"]])


func _case_dagon_Q():
	var r = await _dagon_setup()
	var p = r[0]; var f = r[2]
	_place(f, Vector3(5.0, 0, 0))
	f.hp = f.max_hp * 0.5
	_cast("Q", Vector3(5.0, 0, 0))
	await _wait(0.6)
	_ok("dagon.Q.choke", f.status.has("choke") and f.status.has("slow"), "foe choked")
	var h0 = f.hp
	f.heal(200.0)
	_ok("dagon.Q.noheal", f.hp <= h0 + 0.1, "heal blocked (%d -> %d)" % [int(h0), int(f.hp)])
	SkillExt.on_mobility(f)
	_ok("dagon.Q.pop", f.stun_left > 0.8 and not f.status.has("choke") and _logs("pop").size() == 1, "dash popped the bubble: stun %.1f s" % f.stun_left)


func _case_dagon_W():
	var r = await _dagon_setup()
	var p = r[0]; var m = r[1]; var f = r[2]
	var ok = _cast("W", m.global_position)
	await _wait(0.3)
	_ok("dagon.W.cast", ok and m.status.has("guard") and m.status.has("atk_speed") and m.status.has("cc_immune"), "bond on %s" % [m.hero_data["id"]])
	_ok("dagon.W.grow", m.scale.x > 1.1, "frenzy scale %.2f" % m.scale.x)
	var hp_m = m.hp; var hp_p = p.hp
	m.take_damage(200.0, f, true)
	var lost_m = hp_m - m.hp; var lost_p = hp_p - p.hp
	_ok("dagon.W.share", lost_p > 40 and lost_m < 150, "200 true dmg: mark -%d, dagon -%d" % [int(lost_m), int(lost_p)])
	m.stun_left = 0.0
	m.add_status("stun", 1.0)
	_ok("dagon.W.unstoppable", m.stun_left <= 0.0 and not m.status.has("stun"), "stun ignored in frenzy")
	await _wait(4.6)
	_ok("dagon.W.shrink", m.scale.x < 1.05, "scale back to %.2f" % m.scale.x)


func _case_dagon_E():
	var r = await _dagon_setup()
	var p = r[0]; var f = r[2]
	var carry = null
	for h in arena.heroes:
		if h.team == p.team and h != p and SkillExtF._is_carry(h):
			carry = h
			break
	if carry == null:   # random lineup without a 射手/法师 ally: make one ally count as the carry for this case
		for h in arena.heroes:
			if h.team == p.team and h != p:
				carry = h
				break
		carry.hero_data["lane"] = "bot"
	_place(carry, Vector3(-4.0, 0, 0))
	_place(f, Vector3(6.0, 0, 1.0))
	var d0 = f.global_position.distance_to(carry.global_position)
	_cast("E", Vector3(6.0, 0, 0))
	await _wait(1.6)
	var pulled = f.global_position.distance_to(Vector3(6, 0, 0))
	_ok("dagon.E.pull", pulled < 0.9, "foe %.2f m from the vortex centre" % pulled)
	await _wait(1.8)
	var ej = _logs("eject")
	var d1 = f.global_position.distance_to(carry.global_position)
	_ok("dagon.E.eject", ej.size() == 1 and ej[0]["to"] == carry.hero_data["id"] and d1 < d0 - 2.5, "ejected toward %s: %.1f -> %.1f m" % [carry.hero_data["id"], d0, d1])


func _case_dagon_R():
	var r = await _dagon_setup()
	var p = r[0]; var m = r[1]; var f = r[2]
	m.hp = m.max_hp * 0.2
	for s in m.skills:
		s["cd_left"] = 8.0
	_cast("R", m.global_position)
	await _wait(0.2)
	_ok("dagon.R.cast", m.has_meta("f_rlyeh"), "R'lyeh on %s" % [m.hero_data["id"]])
	m.take_damage(m.max_hp * 2.0, f, true)
	_ok("dagon.R.floor", not m.dead and m.hp >= 1.0 and _logs("deny").size() == 1, "lethal hit -> hp %.0f" % m.hp)
	_ok("dagon.R.reset", float(m.skills[0]["cd_left"]) <= 0.0 and m.dmg_buff_mult > 1.2, "cooldowns reset, dmg x%.2f" % m.dmg_buff_mult)
	await _wait(4.2)
	var e = _logs("rlyeh_end")
	_ok("dagon.R.debt", e.size() == 1 and e[0]["paid"] and m.dead, "debt %d paid, mark dead=%s" % [int(e[0]["debt"]) if e.size() > 0 else -1, m.dead])


func _case_dagon_R2():
	var r = await _dagon_setup()
	var p = r[0]; var m = r[1]; var f = r[2]
	m.hp = m.max_hp * 0.2
	_cast("R", m.global_position)
	await _wait(0.2)
	m.take_damage(m.max_hp * 2.0, f, true)
	f.hp = 5.0
	f.take_damage(500.0, m, true)
	await _wait(4.2)
	var e = _logs("rlyeh_end")
	_ok("dagon.R2.takedown", f.dead and e.size() == 1 and not e[0]["paid"] and not m.dead and m.hp > m.max_hp * 0.35, "kill cancelled the debt, mark hp %d%%" % int(m.hp / m.max_hp * 100))


# ================================================================== 奈亚

func _case_nyar_P():
	var p = arena.player
	var f = _foe()
	_place(f, Vector3(4.0, 0, 0))
	await _wait(0.3)
	_ok("nyar.P.start", SkillExt.meter(p) >= 99.0, "stability %d" % int(SkillExt.meter(p)))
	var hp0 = f.hp
	p.take_damage(p.max_hp * 0.25, f, true)
	await _wait(2.5)
	var sl = _logs("slime")
	_ok("nyar.P.slime", sl.size() >= 2, "%d slimes after losing 25%% hp" % sl.size())
	_ok("nyar.P.hit", f.hp < hp0 - 20, "foe -%d from slimes" % int(hp0 - f.hp))
	var hp1 = p.hp
	var pz = null
	for c in arena.get_children():
		if c is SkillZone and c._xf and c.z.has("puddle"):
			pz = c
			break
	var found = pz != null
	if found:
		_place(p, pz.global_position)
		await _wait(1.2)
	_ok("nyar.P.absorb", found and _logs("absorb").size() >= 1 and p.hp > hp1 + 15, "puddle absorbed: +%d hp" % int(p.hp - hp1))


func _case_nyar_Q():
	var p = arena.player
	var f = _foe()
	_place(f, Vector3(2.5, 0, 0))
	await _wait(0.2)
	SkillExt.set_meter(p, 100.0)
	_cast("Q", Vector3(2.5, 0, 0))
	await _wait(0.3)
	_ok("nyar.Q.sweep", f.status.has("slow") and SkillExt.meter(p) < 90.0, "sweep slowed, stability %d" % int(SkillExt.meter(p)))
	_place(f, Vector3(7.0, 0, 0))
	_cast("Q", Vector3(7.0, 0, 0))
	await _wait(0.4)
	_ok("nyar.Q.pull", _logs("pull").size() == 1 and f.global_position.x < 6.0, "slowed foe pulled to x=%.1f" % f.global_position.x)


func _case_nyar_W():
	var p = arena.player
	var f = _foe()
	_place(f, Vector3(5.5, 0, 0))   # outside the husk's taunt, so nobody hits it before the probe does
	await _wait(0.2)
	SkillExt.set_meter(p, 100.0)
	p.skills[0]["cd_left"] = 6.0
	var hp0 = p.hp
	_cast("W", Vector3(3.0, 0, 0))
	await _wait(0.3)
	var husk = null
	for u in arena.units:
		if u.kind == "summon" and u.has_meta("f_husk"):
			husk = u
	_ok("nyar.W.husk", husk != null and p.hp < hp0 - 0.15 * p.max_hp and p.status.has("stealth"), "husk up, nyar paid %d hp, stealthed" % int(hp0 - p.hp))
	if husk != null:
		husk.take_damage(10.0, f)
		await _wait(1.5)
	_ok("nyar.W.pop", _logs("husk_pop").size() == 1 and float(p.skills[0]["cd_left"]) <= 0.0, "husk popped, Q ready")
	_ok("nyar.W.slimes", _logs("slime").size() >= 3, "%d slimes" % _logs("slime").size())


func _case_nyar_E():
	var p = arena.player
	var f = _foe()
	_place(f, Vector3(2.0, 0, 0))
	await _wait(0.2)
	var mh0 = p.max_hp
	SkillExt.set_meter(p, 40.0)
	f.hp = f.max_hp * 0.2
	_cast("E", Vector3(2.0, 0, 0))
	await _wait(0.3)
	p.recalc_stats()
	_ok("nyar.E.devour", _logs("devour").size() == 1 and p.max_hp > mh0 + 10 and SkillExt.meter(p) >= 99.0, "max hp %d -> %d, stability %d" % [int(mh0), int(p.max_hp), int(SkillExt.meter(p))])


func _case_nyar_R():
	var p = arena.player
	var f = _foe()
	_place(f, Vector3(2.0, 0, 0))
	await _wait(0.2)
	_cast("R", Vector3(2.0, 0, 0))
	await _wait(0.3)
	_ok("nyar.R.form", p.status.has("shoggoth") and p.shield > 150 and p.scale.x > 1.3, "giant: shield %d scale %.2f" % [int(p.shield), p.scale.x])
	var hp0 = f.hp
	for i in 4:
		p.take_damage(80.0, f)
		await _wait(0.35)
	p.atk_timer = 0.0
	p.try_attack(f)
	await _wait(1.0)
	_ok("nyar.R.spray", _logs("slime").size() >= 3 and f.hp < hp0, "%d spray slimes, foe -%d" % [_logs("slime").size(), int(hp0 - f.hp)])
	f.hp = f.max_hp
	await _wait(6.0)
	var b = _logs("blast")
	_ok("nyar.R.blast", b.size() == 1 and b[0]["hit"] >= 1 and not p.status.has("shoggoth") and p.scale.x < 1.1, "blast %d dmg after taking %d" % [int(b[0]["dmg"]) if b.size() else -1, int(b[0]["taken"]) if b.size() else -1])


# ================================================================== match

func _match():
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	cur_hero = ""
	var t0 = ["nyar", "jin", "moyuan", "mara", "dagon"]
	var t1 = ["aldric", "orrin", "lila", "harold", "thorne"]
	var players = []
	for team in [0, 1]:
		var list = t0 if team == 0 else t1
		for i in 5:
			players.append({"slot": team * 5 + i, "team": team, "name": "旅人%d" % (team * 5 + i), "hero": list[i],
				"is_player": team == 1 and i == 4, "ai_level": "" if (team == 1 and i == 4) else "good", "spells": []})
	arena = Arena.new()
	root.add_child(arena)
	arena.start({"mode": "practice", "player_slot": 9, "players": players, "seed": 3})
	await process_frame
	SkillExtF.debug = true
	SkillExtF.log.clear()
	var watch = {}
	for h in arena.heroes:
		if h.hero_data["id"] in ["dagon", "nyar"]:
			watch[h.hero_data["id"]] = {"h": h, "casts": [0, 0, 0, 0], "prev": [0.0, 0.0, 0.0, 0.0]}
	Engine.time_scale = 6.0
	var guard = 0
	while arena.elapsed < match_secs and arena.running and guard < 200000:
		await process_frame
		guard += 1
		for id in watch:
			var w = watch[id]
			for i in 4:
				var cd = float(w["h"].skills[i]["cd_left"])
				if cd > w["prev"][i] + 0.25 and int(w["h"].skills[i].get("level", 0)) > 0:
					w["casts"][i] += 1
				w["prev"][i] = cd
	Engine.time_scale = 2.0
	for id in watch:
		var w = watch[id]
		var used = 0
		for c in w["casts"]:
			used += 1 if c > 0 else 0
		print("  MATCH %s lvl=%d K/D/A=%d/%d/%d casts QWER=%s" % [id, w["h"].level, w["h"].stats["kills"], w["h"].stats["deaths"], w["h"].stats["assists"], w["casts"]])
		_ok("match." + id, used >= 3, "bot used %d different skills in %d s" % [used, int(arena.elapsed)])
	var kinds = {}
	var sums = {}
	for e in SkillExtF.log:
		kinds[e["k"]] = int(kinds.get(e["k"], 0)) + 1
		for f in ["heal", "dmg"]:
			if e.has(f):
				sums[e["k"] + "." + f] = int(sums.get(e["k"] + "." + f, 0)) + int(e[f])
	print("  MATCH events %s sums %s" % [kinds, sums])
	for h in arena.heroes:
		if h.hero_data["id"] in watch:
			print("  MATCH %s dmg=%d taken=%d maxhp=%d" % [h.hero_data["id"], h.stats.get("dmg", 0), h.stats.get("taken", 0), h.max_hp])
	SkillExtF.debug = false
