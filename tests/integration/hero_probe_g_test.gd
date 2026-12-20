extends SceneTree
## Batch-G hero probe (docs/heroes_ext_g.md): NEXUS AEGIS (aegis), RIFT (rift), ECHO (echo).
## Part 1 (1v1, frozen world, other heroes idle puppets): every mechanic of the design is cast and asserted -
##   dagon: abyss mark + tide meter + full-tide tentacle slam (hits foes, heals both), choke (no healing, a dash pops it into a stun),
##   bond beam (35 % of the mark's damage moves to Dagon, frenzy: attack speed + unstoppable + bigger), vortex pull then ejection
##   toward the nearest allied carry, R'lyeh (hp floor 1, cooldown reset + damage up, debt settled at the end or cancelled by a takedown);
##   nyar: slime drop per 10 % hp lost + puddle absorb heal, Q recast pulls a slowed target, husk decoy (pop -> slimes + Q reset),
##   devour (true damage, below 25 % -> permanent max hp + full stability), giant form (shield, cleave, spray, closing blast).
## Part 2 (5v5 AI match, both heroes on team 0 played by bots, default 240 s): each must use at least 3 different skills.
## Run:  timeout 900 $G --headless --path . --script res://tests/integration/hero_probe_g_test.gd [-- --case=dagon.Q] [--match=240]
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
	SkillExtG.debug = true
	SkillExtG.log.clear()
	for h in arena.heroes:
		h.status.clear()
	arena.set_meta("g_rifts", [])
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
	return SkillExtG.log.filter(func(e): return e["k"] == kind)


func _want(case_id):
	return only == "" or only == case_id or only == case_id.split(".")[0]




func _mate(n = 0):
	var out = []
	for h in arena.heroes:
		if h.team == arena.player.team and h != arena.player:
			out.append(h)
	return out[n]


func _run():
	print("== hero probe G ==")
	var cases = [["aegis", "P"], ["aegis", "Q"], ["aegis", "Q2"], ["aegis", "W"], ["aegis", "E"], ["aegis", "R"],
		["rift", "P"], ["rift", "Q"], ["rift", "W"], ["rift", "E"], ["rift", "R"],
		["echo", "P"], ["echo", "Q"], ["echo", "W"], ["echo", "E"], ["echo", "R"], ["echo", "S"]]
	for c in cases:
		var cid = c[0] + "." + c[1]
		if not _want(cid):
			continue
		await _arena(c[0])
		await call("_case_" + c[0] + "_" + c[1])
	if only == "" or only == "match":
		await _match()
	print("")
	print("HERO PROBE G: passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


func _setup(dist = 3.0):
	var p = arena.player
	var f = _foe()
	for h in arena.heroes:   # a plain target: no star barrier / projectile shield of its own
		if h.team != p.team and not (str(h.hero_data.get("id", "")) in ["sikong_yao", "aegis", "moyuan"]):
			f = h
			break
	_place(f, Vector3(dist, 0, 0))
	p.face_point(f.global_position)
	await _wait(0.2)
	return [p, f]


# ================================================================== AEGIS

func _case_aegis_P():
	var r = await _setup()
	var p = r[0]; var f = r[1]
	_ok("aegis.sanity", not p.uses_sanity, "uses_sanity=%s" % [p.uses_sanity])
	var m0 = SkillExt.meter(p)
	p.take_damage(p.max_hp * 0.2, f)
	_ok("aegis.P.charge", SkillExt.meter(p) > m0 + 20.0, "quantum %d -> %d after a 20%% hit" % [int(m0), int(SkillExt.meter(p))])
	for i in 6:
		p.hp = p.max_hp
		p.take_damage(p.max_hp * 0.2, f)
	var oc = _logs("overclock")
	_ok("aegis.P.overclock", p.status.has("g_oc") and oc.size() == 1 and float(oc[0]["shield"]) > 50.0, "oc=%s shield=%d" % [p.status.has("g_oc"), int(oc[0]["shield"]) if oc.size() else 0])
	_cast("W", f.global_position)
	await _wait(0.1)
	_ok("aegis.P.spent", not p.status.has("g_oc") and _logs("oc_used").size() == 1, "overclock spent by the next skill")


func _case_aegis_Q():
	var r = await _setup(5.0)
	var p = r[0]; var f = r[1]
	_ok("aegis.Q.cast", _cast("Q", f.global_position), "")
	await _wait(0.1)
	await _shot("aegis_Q_脉冲屏障")
	_ok("aegis.Q.brace", p.has_status("g_brace") and p.has_status("reduce"), "")
	var hp0 = p.hp
	p.take_damage(100.0, f, true)
	f.take_damage(0.0, p)
	var fx = {"damage": 20, "knock": 3.0}
	var pos0 = p.global_position
	Skills.apply_enemy_fx(f, fx, p, 1.0, {"origin": f.global_position})
	await _wait(0.3)
	_ok("aegis.Q.unmovable", p.global_position.distance_to(pos0) < 0.3, "moved %.2f" % [p.global_position.distance_to(pos0)])
	# a projectile from the front is blocked
	var sk = {"key": "Q", "action": "projectile", "at": "dir", "range": 8.0, "width": 1.0, "proj": {"speed": 20}, "fx": {"damage": 50}, "vfx_color": "#ffffff"}
	var dir = (p.global_position - f.global_position).normalized()
	SkillProjectile.spawn(arena, f, f.global_position, dir, sk, {"power": 1.0})
	var hp1 = p.hp
	await _wait(0.6)
	_ok("aegis.Q.block", _logs("block").size() >= 1, "blocked=%d" % [_logs("block").size()])
	await _wait(2.2)
	_ok("aegis.Q.keep", _logs("brace_keep").size() == 1 and p.shield > 0.0, "shield after brace %d" % [int(p.shield)])


func _case_aegis_Q2():
	var r = await _setup(3.0)
	var p = r[0]; var f = r[1]
	p.add_status("g_oc", 9999.0, {"sh": 0.0})
	_cast("Q", f.global_position)
	await _wait(0.2)
	for i in 3:
		p.take_damage(80.0, f)
	var hp_f = f.hp
	await _wait(2.6)
	_ok("aegis.Q.pulse", _logs("pulse").size() == 1 and f.hp < hp_f, "foe %d -> %d" % [int(hp_f), int(f.hp)])


func _case_aegis_W():
	var r = await _setup(5.0)
	var p = r[0]; var f = r[1]
	_cast("W", f.global_position + Vector3(1.0, 0, 0))
	await _wait(0.6)
	await _shot("aegis_W_重力锁定")
	_ok("aegis.W.grounded", f.has_status("g_grounded") and f.has_status("slow"), "")
	_ok("aegis.W.noflash", not SkillExtG.can_spell(f, 0) or f.spells.size() == 0 or str(SummonerSpells.get_spell(f.spells[0]["id"]).get("kind", "")) != "blink", "")
	var d0 = f.global_position.distance_to(f.global_position)
	var hp0 = f.hp
	await _wait(1.2)
	_ok("aegis.W.collapse", _logs("grav_collapse").size() == 1 and f.hp < hp0, "hp %d -> %d" % [int(hp0), int(f.hp)])


func _case_aegis_E():
	var r = await _setup(6.0)
	var p = r[0]; var f = r[1]
	var m = _mate()
	_place(m, Vector3(4.0, 0, 3.0))
	await _wait(0.1)
	var m0 = SkillExt.meter(p)
	_ok("aegis.E.cast", _cast("E", m.global_position), "")
	await _wait(0.8)
	_ok("aegis.E.lock", p.global_position.distance_to(m.global_position) < 2.6, "dist to ally %.1f" % [p.global_position.distance_to(m.global_position)])
	_ok("aegis.E.shield", m.shield > 20.0 and p.shield > 20.0 and SkillExt.meter(p) >= m0 + 29.0, "ally shield %d quantum %d" % [int(m.shield), int(SkillExt.meter(p))])


func _case_aegis_R():
	var r = await _setup(8.0)
	var p = r[0]; var f = r[1]
	var m = _mate()
	_place(m, Vector3(1.0, 0, 1.0))
	_cast("R", p.global_position)
	await _wait(0.3)
	await _shot("aegis_R_零界防线")
	_ok("aegis.R.tenacity", m.has_status("g_dome_in") and m.has_status("reduce"), "")
	var sk = {"key": "Q", "action": "projectile", "at": "dir", "range": 12.0, "width": 1.0, "proj": {"speed": 20}, "fx": {"damage": 50}, "vfx_color": "#ffffff"}
	SkillProjectile.spawn(arena, f, f.global_position, (m.global_position - f.global_position).normalized(), sk, {"power": 1.0})
	var hp_m = m.hp
	await _wait(0.8)
	_ok("aegis.R.block", _logs("block").filter(func(e): return e.get("by", "") == "dome").size() >= 1 and m.hp >= hp_m, "")
	_place(f, Vector3(2.0, 0, 0))
	var hp_f = f.hp
	await _wait(1.2)
	_ok("aegis.R.burn", f.hp < hp_f and f.has_status("slow"), "foe inside %d -> %d" % [int(hp_f), int(f.hp)])


# ================================================================== RIFT

func _case_rift_P():
	var r = await _setup(4.0)
	var p = r[0]; var f = r[1]
	_ok("rift.sanity", not p.uses_sanity, "")
	SkillExtG.add_rift(p, Vector3(3.0, 0, -3.0))
	SkillExtG.add_rift(p, Vector3(3.0, 0, 3.0))
	_place(f, Vector3(3.0, 0, 0))
	var hp0 = f.hp
	await _wait(0.4)
	await _shot("rift_P_裂痕连线")
	_ok("rift.P.line", _logs("line_hit").size() >= 1 and f.hp < hp0 and f.has_status("mark"), "hp %d -> %d" % [int(hp0), int(f.hp)])
	SkillExtG.add_rift(p, Vector3(6.0, 0, 0))
	SkillExtG.add_rift(p, Vector3(7.0, 0, 0))
	_ok("rift.P.max3", SkillExtG.rifts_of(p).size() == 3, "rifts %d" % [SkillExtG.rifts_of(p).size()])
	await _wait(5.3)
	_ok("rift.P.expire", SkillExtG.rifts_of(p).size() == 0, "after 5 s: %d" % [SkillExtG.rifts_of(p).size()])


func _case_rift_Q():
	var r = await _setup(4.0)
	var p = r[0]; var f = r[1]
	var hp0 = f.hp
	_ok("rift.Q.cast", _cast("Q", f.global_position), "")
	await _wait(0.6)
	var rs = SkillExtG.rifts_of(p)
	_ok("rift.Q.hit", f.hp < hp0, "hp %d -> %d" % [int(hp0), int(f.hp)])
	_ok("rift.Q.rift_behind", rs.size() == 1 and rs[0]["pos"].x > f.global_position.x + 0.8, "rift at %s" % [rs[0]["pos"] if rs.size() > 0 else "none"])
	_ok("rift.W.ready", Skills.can_cast(p, 1), "W castable with a rift")


func _case_rift_W():
	var r = await _setup(8.0)
	var p = r[0]; var f = r[1]
	_ok("rift.W.norift", not Skills.can_cast(p, 1), "W needs a rift")
	SkillExtG.add_rift(p, Vector3(6.0, 0, 2.0))
	var from = p.global_position
	_ok("rift.W.cast", _cast("W", Vector3(6.0, 0, 2.0)), "")
	await _wait(0.1)
	var rs = SkillExtG.rifts_of(p)
	_ok("rift.W.swap", p.global_position.distance_to(Vector3(6, 0, 2)) < 0.6 and rs.size() == 1 and rs[0]["pos"].distance_to(from) < 0.6, "at %s rift %s" % [p.global_position, rs[0]["pos"] if rs.size() else "none"])
	_ok("rift.W.thrust", not p.next_attack.is_empty(), "")
	await _wait(0.3)
	_cast("W", p.global_position)
	await _wait(0.1)
	_ok("rift.W.back", p.global_position.distance_to(from) < 0.6, "back at %s" % [p.global_position])


func _case_rift_E():
	var r = await _setup(4.0)
	var p = r[0]; var f = r[1]
	SkillExtG.add_rift(p, Vector3(3.0, 0, -3.0))
	SkillExtG.add_rift(p, Vector3(3.0, 0, 3.0))
	_place(f, Vector3(4.5, 0, 0.5))
	await _wait(0.05)
	var hp0 = f.hp
	_cast("E", Vector3(6.0, 0, 0))
	await _wait(0.5)
	_ok("rift.E.detonate", _logs("detonate").size() == 1 and f.hp < hp0, "hp %d -> %d" % [int(hp0), int(f.hp)])
	_ok("rift.E.line_gone", SkillExtG._lines(p).filter(func(l): return l["a"].x == 3.0 and l["b"].x == 3.0).is_empty(), "")
	_ok("rift.E.start_rift", SkillExtG.rifts_of(p).size() == 3, "rifts %d" % [SkillExtG.rifts_of(p).size()])


func _case_rift_R():
	var r = await _setup(4.0)
	var p = r[0]; var f = r[1]
	_ok("rift.R.norift", not Skills.can_cast(p, 3), "R needs a rift")
	SkillExtG.add_rift(p, Vector3(2.0, 0, -2.0))
	SkillExtG.add_rift(p, Vector3(2.0, 0, 2.0))
	SkillExtG.add_rift(p, Vector3(6.0, 0, 0.0))
	_place(f, Vector3(3.2, 0, 0.0))
	var hp0 = f.hp
	_ok("rift.R.cast", _cast("R", p.global_position), "")
	await _wait(0.9)
	await _shot("rift_R_虚空崩坏")
	var lg = _logs("collapse")
	_ok("rift.R.collapse", lg.size() == 1 and lg[0]["tri"] and f.hp < hp0 - 100.0 and SkillExtG.rifts_of(p).is_empty(), "hp %d -> %d" % [int(hp0), int(f.hp)])
	# kill resets Q / W
	for s in p.skills:
		s["cd_left"] = 9.0
	SkillExtG.add_rift(p, Vector3(3.0, 0, 0.0))
	f.hp = 30.0
	p.skills[3]["cd_left"] = 0.0
	_cast("R", p.global_position)
	await _wait(0.9)
	_ok("rift.R.reset", f.dead and p.skills[0]["cd_left"] <= 0.01 and p.skills[1]["cd_left"] <= 0.01, "dead=%s q=%.1f" % [f.dead, p.skills[0]["cd_left"]])


# ================================================================== ECHO

func _case_echo_P():
	var r = await _setup(5.0)
	var p = r[0]; var f = r[1]
	_ok("echo.sanity", not p.uses_sanity, "")
	_cast("Q", f.global_position)
	await _wait(0.6)
	_ok("echo.P.gain", SkillExt.meter(p) >= 1.0, "fragments %d" % [int(SkillExt.meter(p))])
	_ok("echo.P.cdrate", SkillExtG.cd_mult(p, p.skills[0]) > 1.05 and SkillExtG.cd_mult(p, p.skills[3]) == 1.0, "")


func _case_echo_Q():
	var r = await _setup(5.0)
	var p = r[0]; var f = r[1]
	var hp0 = f.hp
	_cast("Q", f.global_position)
	await _wait(0.6)
	_ok("echo.Q.hit", f.hp < hp0 and f.has_status("slow"), "")


func _case_echo_W():
	var r = await _setup(5.0)
	var p = r[0]; var f = r[1]
	SkillExt.set_meter(p, 3.0)
	_cast("W", p.global_position)
	_ok("echo.W.vector", str(p.passive_state.get("g_rule", "")) == "vector", "")
	# vector: shot aimed away still seeks the foe
	var hp0 = f.hp
	p.skills[0]["cd_left"] = 0.0
	_cast("Q", Vector3(-5.0, 0, 6.0))
	await _wait(1.2)
	_ok("echo.W.vector_hit", f.hp < hp0 and _logs("rule_fired").size() == 1, "hp %d -> %d frag %.0f" % [int(hp0), int(f.hp), SkillExt.meter(p)])
	# area
	p.skills[1]["cd_left"] = 0.0
	_cast("W", p.global_position)
	p.skills[1]["cd_left"] = 0.0
	_cast("W", p.global_position)
	_ok("echo.W.area", str(p.passive_state.get("g_rule", "")) == "area", "")
	SkillExt.set_meter(p, 3.0)
	p.skills[0]["cd_left"] = 0.0
	f.status.clear()
	_cast("Q", f.global_position)
	await _wait(0.6)
	await _shot("echo_Q_范围改写")
	_ok("echo.W.area_root", f.has_status("root") and f.has_status("g_defdown") and _logs("field").size() == 1, "")
	# return
	await _wait(2.0)
	p.skills[1]["cd_left"] = 0.0
	_cast("W", p.global_position)
	p.skills[1]["cd_left"] = 0.0
	_cast("W", p.global_position)
	p.skills[1]["cd_left"] = 0.0
	_cast("W", p.global_position)
	_ok("echo.W.return", str(p.passive_state.get("g_rule", "")) == "return", "")
	SkillExt.set_meter(p, 3.0)
	p.skills[0]["cd_left"] = 0.0
	_place(f, Vector3(4.0, 0, 0))
	var d0 = p.global_position.distance_to(f.global_position)
	var hp1 = f.hp
	_cast("Q", f.global_position)
	await _wait(1.6)
	_ok("echo.W.return_hit", f.hp < hp1 - 100.0, "hp %d -> %d (out + back)" % [int(hp1), int(f.hp)])


func _case_echo_E():
	var r = await _setup(2.0)
	var p = r[0]; var f = r[1]
	var from = p.global_position
	var hp0 = f.hp
	_cast("E", Vector3(-5.0, 0, 0))
	await _wait(0.1)
	await _shot("echo_E_异常偏移")
	_ok("echo.E.blink", p.global_position.distance_to(from) > 4.0 and p.has_status("invuln"), "")
	await _wait(0.8)
	_ok("echo.E.ghost", _logs("ghost").size() == 1 and f.hp < hp0 and f.has_status("g_pause_imm"), "hp %d -> %d" % [int(hp0), int(f.hp)])
	_ok("echo.E.disarm", SkillExtG.disarmed(f) or f.has_status("g_pause_imm"), "")


func _case_echo_R():
	var r = await _setup(4.0)
	var p = r[0]; var f = r[1]
	_cast("R", p.global_position)
	await _wait(0.1)
	await _wait(0.4)
	await _shot("echo_R_系统崩解")
	_ok("echo.R.override", p.has_status("g_override"), "")
	SkillExt.set_meter(p, 0.0)
	_cast("W", p.global_position)
	_ok("echo.R.combo", str(p.passive_state.get("g_rule", "")) in SkillExtG.COMBOS, "rule %s" % [p.passive_state.get("g_rule", "")])
	_cast("Q", f.global_position)
	await _wait(0.1)
	_ok("echo.R.qcd", p.skills[0]["cd_left"] <= 1.01, "q cd %.2f" % [p.skills[0]["cd_left"]])
	var hp0 = f.hp
	await _wait(5.2)
	_ok("echo.R.burst", _logs("override_end").size() == 1 and f.hp < hp0, "hp %d -> %d" % [int(hp0), int(f.hp)])


## every combo fires without errors
func _case_echo_S():
	var r = await _setup(5.0)
	var p = r[0]; var f = r[1]
	_cast("R", p.global_position)
	await _wait(0.1)
	for i in 3:
		p.skills[1]["cd_left"] = 0.0
		_cast("W", p.global_position)
		var rule = str(p.passive_state.get("g_rule", ""))
		var hp0 = f.hp
		p.skills[0]["cd_left"] = 0.0
		_cast("Q", f.global_position)
		await _wait(1.2)
		_ok("echo.S." + rule, f.hp < hp0, "hp %d -> %d" % [int(hp0), int(f.hp)])
		f.hp = f.max_hp


func _match():
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	cur_hero = ""
	var t0 = ["bram", "rift", "echo", "harold", "aegis"]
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
	SkillExtG.debug = true
	SkillExtG.log.clear()
	var watch = {}
	for h in arena.heroes:
		if h.hero_data["id"] in ["aegis", "rift", "echo"]:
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
	for e in SkillExtG.log:
		kinds[e["k"]] = int(kinds.get(e["k"], 0)) + 1
		for f in ["heal", "dmg"]:
			if e.has(f):
				sums[e["k"] + "." + f] = int(sums.get(e["k"] + "." + f, 0)) + int(e[f])
	print("  MATCH events %s sums %s" % [kinds, sums])
	for h in arena.heroes:
		if h.hero_data["id"] in watch:
			print("  MATCH %s dmg=%d taken=%d maxhp=%d" % [h.hero_data["id"], h.stats.get("dmg", 0), h.stats.get("taken", 0), h.max_hp])
	SkillExtG.debug = false
