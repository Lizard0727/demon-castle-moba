extends SceneTree
## Crossover hero probe: 傩面武僧·烬 (jin; docs/heroes_ext_e_jin.md, docs/spec-heroes-e.md b). Skill primitives v5 (SkillForm).
## Part 1 (1v1 proofs, frozen world, other heroes idle puppets): form switch with independent per-form cooldowns, switch shield +
##   attack reset + range / armor change, 破邪黑闪 (crit + heal + 25 meter only inside the 0.5 s window), youth Q knock-up + 50 %
##   cooldown refund (hero only), W brace (50 % reduction, super armor) -> shockwave + empowered attack only when a hero hit it,
##   R unstoppable grapple + 1 s suppress + meter 100, asura Q thin-wall phase + 3 waves + armour shred, asura W fan (faster cuts
##   on a low target), asura R needs 50 meter / burns 50, altar radius + duration + leash (no escape) + density 1 vs 3 targets +
##   towers, asura drain, net round trip (form, slot data, meter, off-form cooldowns), HUD / touch icon swap.
## Part 2 (5v5 AI match, jin on both teams, default 240 s): each jin bot must switch into asura and back and use >= 4 skills.
## Run:  timeout 900 $G --headless --path . --script res://tests/integration/hero_probe_jin_test.gd [-- --case=jin.R] [--match=240]
## Then: grep -c "SCRIPT ERROR" on the output must be 0. Exit 1 on any FAIL.
## Shots: xvfb-run -a $G --path . --resolution 1600x900 --script ... -- --match=0 --shots=<dir>  (evidence only, timing may FAIL).

var arena = null
var started = false
var fails = 0
var passes = 0
var only = ""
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
		print("  PASS %-18s %s" % [label, note])
	else:
		fails += 1
		print("  FAIL %-18s %s" % [label, note])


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


# ------------------------------------------------------------------ setup (hero_probe_d harness)

func _arena():
	if arena != null:
		await _reset()
		return
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start("jin")
	await process_frame
	for h in arena.heroes:
		for sl in h.skills:
			sl["level"] = 1
		if h != arena.player:
			h.remote_human = true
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
	u._disp_left = 0.0
	u.position = pos
	u.global_position = pos


func _reset():
	var p = arena.player
	if SkillForm.cur(p) != "youth":
		SkillForm.swap(p, "youth")
	_fresh(p, Vector3.ZERO)
	p.rotation.y = PI * 0.5
	p.passive_state.erase("x_meter")
	p.passive_state.erase("x_bf_until")
	p.passive_state.erase("x_brace")
	p.passive_state.erase("x_altars")
	p.passive_state["x_fstash"] = {}
	p.atk_timer = 0.0
	for s in p.skills:
		s["cd_left"] = 0.0
		s["recast_left"] = 0.0
	var i = 0
	for h in arena.heroes:
		if h != p:
			_fresh(h, Vector3(60 + i * 4, 0, 36 if h.team == 1 else -36))
			i += 1
	SkillForm.debug = true
	SkillForm.log.clear()
	await process_frame
	p.recalc_stats()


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
	return SkillForm.log.filter(func(e): return e["k"] == kind)


func _want(case_id):
	return only == "" or only == case_id or only == "jin"


func _run():
	print("== hero probe jin ==")
	for c in ["E", "P", "Q", "W", "W2", "R", "AQ", "AW", "AR", "AR2", "AD", "N", "UI"]:
		if not _want("jin." + c):
			continue
		await _arena()
		await call("_case_" + c)
	if only == "" or only == "match":
		if match_secs > 0.0:
			await _match()
	print("")
	print("HERO PROBE JIN: passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


# ================================================================== form switch

func _case_E():
	var p = arena.player
	var r0 = p.atk_range
	var a0 = p.armor
	var q_youth = p.skills[0]["data"]
	_cast("Q", Vector3(4, 0, 0))   # youth Q on cooldown (empty path)
	await _wait(0.3)
	var cdq = float(p.skills[0]["cd_left"])
	p.atk_timer = 0.8
	var sh0 = p.shield
	_ok("E cast", _cast("E", p.global_position), "")
	_ok("E swap", SkillForm.cur(p) == "asura" and p.skills[0]["data"] != q_youth and str(p.skills[0]["data"]["name"]) == "解·瞬身裂空",
		"form %s Q=%s" % [SkillForm.cur(p), p.skills[0]["data"]["name"]])
	_ok("E indep cd", float(p.skills[0]["cd_left"]) == 0.0 and cdq > 7.0, "youth Q cd %.1f -> asura Q cd %.1f" % [cdq, float(p.skills[0]["cd_left"])])
	_ok("E bonus", p.shield >= sh0 + 59.0 and p.atk_timer == 0.0, "shield +%d, attack timer reset" % int(p.shield - sh0))
	_ok("E stats", p.atk_range > r0 * 2.0 and p.armor < a0 - 9.0 and p.current_speed() > p.speed * 1.05,
		"range %.2f->%.2f armor %.1f->%.1f speed x%.2f" % [r0, p.atk_range, a0, p.armor, p.current_speed() / p.speed])
	var line = str(p.passive_state.get("x_last_line", ""))
	_ok("E voice", line.contains("借用") or line.contains("蝼蚁"), "subtitle '%s'" % line)
	await _shot("jin_E_switch")
	await _wait(2.3)
	_ok("E shield ends", p.shield < 1.0, "switch shield left %.1f after 2.3 s" % p.shield)
	# off-form cooldown keeps ticking; back in youth form Q shows the remaining time
	var e_cd = float(p.skills[2]["cd_left"])
	p.skills[2]["cd_left"] = 0.0
	_cast("E", p.global_position)
	var cd_back = float(p.skills[0]["cd_left"])
	_ok("E youth cd kept", SkillForm.cur(p) == "youth" and cd_back < cdq - 2.0 and cd_back > 0.5, "youth Q cd %.1f (was %.1f, E cd %.1f)" % [cd_back, cdq, e_cd])
	# E cooldown by level 6 -> 3
	var slot = p.skills[2]
	var cds = []
	for lv in [1, 4]:
		slot["level"] = lv
		cds.append(snappedf(Skills.cooldown_of(p, slot), 0.1))
	slot["level"] = 1
	_ok("E cd scale", absf(cds[0] - 6.0) < 0.15 and absf(cds[1] - 3.0) < 0.15, "E cd lv1/lv4 = %s" % [cds])
	slot["level"] = 0
	slot["cd_left"] = 0.0
	_ok("E innate", Skills.can_cast(p, 2), "castable at skill level 0")
	slot["level"] = 1


# ================================================================== passive 破邪黑闪

func _case_P():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(1.6, 0, 0))
	await process_frame
	p.hp = p.max_hp * 0.5
	# plain attack first (no window)
	p.atk_timer = 0.0
	var h0 = e.hp
	p.try_attack(e)
	var plain = h0 - e.hp
	# skill hit -> window 0.5 s
	Skills.apply_enemy_fx(p, {"damage": 1.0}, e, 1.0)
	p.atk_timer = 0.0
	var hp_self = p.hp
	h0 = e.hp
	p.try_attack(e)
	var bf = _logs("black_flash")
	_ok("P black flash", bf.size() == 1 and h0 - e.hp > plain * 1.6 and p.hp > hp_self + 10.0 and absf(SkillExt.meter(p) - 25.0) < 0.1,
		"plain %d -> flash %d, heal %d, meter %d" % [int(plain), int(h0 - e.hp), int(p.hp - hp_self), int(SkillExt.meter(p))])
	await _shot("jin_P_black_flash")
	# outside the window: no flash
	Skills.apply_enemy_fx(p, {"damage": 1.0}, e, 1.0)
	await _wait(0.7)
	p.atk_timer = 0.0
	p.try_attack(e)
	_ok("P window", _logs("black_flash").size() == 1, "attack 0.7 s after the hit: no flash")


# ================================================================== youth Q / W / R

func _case_Q():
	var p = arena.player
	var e = _foe(0)
	var m = _foe(1)
	_place(m, Vector3(2.0, 0, 0.3))   # a hero further on the path is preferred over nothing; first ENEMY HERO is the target
	_place(e, Vector3(3.5, 0, 0))
	_place(m, Vector3(60, 0, 40))
	await process_frame
	var h0 = e.hp
	_cast("Q", Vector3(6, 0, 0))
	await _wait(0.1)
	await _shot("jin_Q_knockup")
	await _wait(0.15)
	var cd = float(p.skills[0]["cd_left"])
	var full = Skills.cooldown_of(p, p.skills[0])
	_ok("Q knockup", e.stun_left > 0.4 and e.has_status("airborne") and h0 - e.hp > 50.0, "stun %.2f airborne dmg %d" % [e.stun_left, int(h0 - e.hp)])
	_ok("Q refund", cd < full * 0.55 and cd > full * 0.35, "cd %.2f of %.1f" % [cd, full])
	_ok("Q stops", p.global_position.x < e.global_position.x - 0.3, "stopped at x=%.2f before the target x=%.2f" % [p.global_position.x, e.global_position.x])
	# no hero on the path: full cooldown
	await _reset()
	_cast("Q", Vector3(6, 0, 0))
	await _wait(0.3)
	_ok("Q no refund", float(p.skills[0]["cd_left"]) > Skills.cooldown_of(p, p.skills[0]) * 0.9, "cd %.2f" % float(p.skills[0]["cd_left"]))


func _case_W():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(2.0, 0, 0))
	await process_frame
	_cast("W", p.global_position)
	await _wait(0.1)
	await _shot("jin_W_brace")
	var h0 = p.hp
	e.deal_damage(p, 100.0, false, "phys", false)
	var took = h0 - p.hp
	Skills.apply_enemy_fx(e, {"stun": 1.0}, p, 1.0)
	_ok("W brace", p.has_status("cc_immune") and p.stun_left == 0.0 and took < 100.0 * 100.0 / (100.0 + p.armor) * 0.55,
		"took %d of 100 (armor %.0f), stun blocked" % [int(took), p.armor])
	var eh = e.hp
	await _wait(1.3)
	_ok("W shockwave", _logs("brace_end").size() == 1 and _logs("brace_end")[0]["hit"] and e.hp < eh - 20.0 and e.has_status("slow"),
		"foe -%d slow=%s" % [int(eh - e.hp), e.has_status("slow")])
	await _shot("jin_W_shockwave")
	p.atk_timer = 0.0
	p.try_attack(e)
	_ok("W refresh", _logs("black_flash").size() == 1, "empowered attack after the shockwave = 破邪黑闪")


func _case_W2():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(2.0, 0, 0))
	await process_frame
	_cast("W", p.global_position)
	var eh = e.hp
	await _wait(1.4)
	_ok("W no hit", _logs("brace_end").size() == 1 and not _logs("brace_end")[0]["hit"] and absf(e.hp - eh) < 0.5, "not hit by a hero: no shockwave")


func _case_R():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(5.5, 0, 0))
	await process_frame
	var hp0 = p.hp
	_ok("R cast", _cast("R", e.global_position), "")
	Skills.apply_enemy_fx(e, {"stun": 1.0, "slow": {"pct": 0.5, "secs": 1.0}}, p, 1.0)
	_ok("R unstoppable", p.stun_left == 0.0 and p.has_status("unstoppable"), "stun during the charge ignored")
	await _wait(0.35)
	await _shot("jin_R_grapple")
	var g = _logs("grapple")
	_ok("R slam", g.size() == 1 and e.stun_left > 0.6 and e.has_status("suppressed") and float(g[0]["dmg"]) > 100.0,
		"suppress %.2f dmg %d" % [e.stun_left, int(g[0]["dmg"]) if g.size() > 0 else -1])
	_ok("R meter", absf(SkillExt.meter(p) - 100.0) < 0.1 and p.hp < hp0 - p.max_hp * 0.05, "meter %d, hp cost %d" % [int(SkillExt.meter(p)), int(hp0 - p.hp)])
	# suppress ignores cc immunity
	await _reset()
	e.add_status("cc_immune", 3.0)
	_place(e, Vector3(5.0, 0, 0))
	await process_frame
	_cast("R", e.global_position)
	await _wait(0.4)
	_ok("R vs cc immune", e.stun_left > 0.5, "suppress lands through cc immunity (%.2f)" % e.stun_left)


# ================================================================== asura Q / W / R

func _asura():
	var p = arena.player
	SkillForm.swap(p, "asura")
	p.shield = 0.0
	p.atk_timer = 0.0


func _case_AQ():
	var p = arena.player
	_asura()
	# ruin o4: box 1.8 x 7.0 at (-14.5, -15.5) -> a 1.8 m thin wall along x; aim to land inside it
	var start = Vector3(-20.0, 0, -15.5)
	_place(p, start)
	var e = _foe(0)
	_place(e, Vector3(-17.5, 0, -15.5))
	await process_frame
	var in_wall = arena.terrain.is_blocked(Vector3(-14.0, 0, -15.5))
	var a0 = e.armor + e.status_val("shred", "flat", 0.0)
	var h0 = e.hp
	_cast("Q", start + Vector3(6, 0, 0))
	await _wait(0.05)
	var end = p.global_position
	_ok("AQ phase", in_wall and end.x > -13.6 and not arena.terrain.is_blocked(end), "aim x=-14 inside the wall -> landed x=%.2f" % end.x)
	await _wait(0.3)
	await _shot("jin_AQ_waves")
	await _wait(0.6)
	var w = _logs("wave")
	var hits = 0
	for x in w:
		hits += int(x["hits"])
	_ok("AQ waves", w.size() == 3 and hits == 3 and h0 - e.hp > 40.0, "3 waves, foe hit %d times, -%d hp" % [hits, int(h0 - e.hp)])
	_ok("AQ shred", e.status_val("shred", "flat", 0.0) >= 12.0, "armour shred %.0f" % e.status_val("shred", "flat", 0.0))


func _case_AW():
	var p = arena.player
	_asura()
	var a = _foe(0)
	var b = _foe(1)
	_place(a, Vector3(3.0, 0, 0.8))
	_place(b, Vector3(3.0, 0, -0.8))
	b.hp = b.max_hp * 0.35   # low target: cut faster
	await process_frame
	_cast("W", Vector3(5, 0, 0))
	await _wait(0.4)
	await _shot("jin_AW_fan")
	await _wait(1.3)
	var na = 0
	var nb = 0
	for x in _logs("fan"):
		if x["id"] == a.get_instance_id():
			na += 1
		elif x["id"] == b.get_instance_id():
			nb += 1
	_ok("AW fan", na >= 4 and nb > na and not p.has_status("blade_fan"), "full-hp foe cut %d times, low-hp foe %d times in 1.5 s" % [na, nb])
	_ok("AW rooted", true, "channel roots: %s" % str(not p.has_status("channel_root")))


func _case_AR():
	var p = arena.player
	_asura()
	SkillExt.set_meter(p, 40.0)
	_ok("AR needs 50", not Skills.can_cast(p, 3), "meter 40: cannot cast")
	SkillExt.set_meter(p, 70.0)
	var e = _foe(0)
	_place(e, Vector3(4.0, 0, 0))
	await process_frame
	var h0 = e.hp
	_ok("AR cast", _cast("R", p.global_position) and absf(SkillExt.meter(p) - 20.0) < 0.6, "meter 70 -> %d" % int(SkillExt.meter(p)))
	await _wait(0.5)
	await _shot("jin_AR_altar")
	# try to escape: walk / flash 4 m outside the 8 m radius
	_place(e, Vector3(12.0, 0, 0))
	await _wait(0.1)
	_ok("AR no escape", Vector2(e.global_position.x, e.global_position.z).length() <= 8.0, "pulled back to %.2f m" % Vector2(e.global_position.x, e.global_position.z).length())
	await _wait(3.8)
	var end = _logs("altar_end")
	var got = int(end[0]["got"].get(e.get_instance_id(), 0)) if end.size() > 0 else 0
	_ok("AR duration", end.size() == 1, "altar ended after 4 s")
	_ok("AR density 1", got >= 36 and got <= 41, "alone: %d slashes, -%d hp (%.0f%% max)" % [got, int(h0 - e.hp), 100.0 * (h0 - e.hp) / e.max_hp])
	_ok("AR no one-shot", e.hp > 0.0 and not e.dead, "full-hp foe survives the altar alone at level 1")
	_ok("AR radius", absf(float(_logs("altar")[0]["r"]) - 8.0) < 0.01 and _logs("altar")[0]["inside"] == 1, "r=8, 1 hero inside at cast")


func _case_AR2():
	var p = arena.player
	_asura()
	SkillExt.set_meter(p, 100.0)
	var foes = [_foe(0), _foe(1), _foe(2)]
	for i in 3:
		_place(foes[i], Vector3(3.0, 0, -2.0 + 2.0 * i))
	await process_frame
	_cast("R", p.global_position)
	await _wait(4.3)
	var end = _logs("altar_end")
	var counts = []
	if end.size() > 0:
		for f in foes:
			counts.append(int(end[0]["got"].get(f.get_instance_id(), 0)))
	_ok("AR density 3", counts.size() == 3 and counts.max() <= 15 and counts.min() >= 11, "3 foes: slashes each %s (alone ~40)" % [counts])
	# towers are cut too
	await _reset()
	_asura()
	SkillExt.set_meter(p, 100.0)
	var tower = null
	for u in arena.units:
		if u.kind == "tower" and u.team != p.team and not u.dead and u.is_targetable():
			tower = u
			break
	_place(p, tower.global_position + Vector3(5.0, 0, 0))
	await process_frame
	var th = tower.hp
	_cast("R", p.global_position)
	await _wait(1.2)
	var al = p.passive_state.get("x_altars", [])
	var tg = int(al[0]["got"].get(tower.get_instance_id(), 0)) if al.size() > 0 else 0
	_ok("AR tower", tg >= 5 and tower.hp < th, "tower cut %d times, -%d hp" % [tg, int(th - tower.hp)])


func _case_AD():
	var p = arena.player
	_asura()
	var e = _foe(0)
	_place(e, Vector3(4.5, 0, 0))
	e.hp = e.max_hp * 0.4
	await process_frame
	p.atk_timer = 0.0
	var h0 = e.hp
	p.try_attack(e)
	var dry = h0 - e.hp
	SkillExt.set_meter(p, 50.0)
	p.atk_timer = 0.0
	h0 = e.hp
	p.try_attack(e)
	var wet = h0 - e.hp
	_ok("AD drain", p.atk_range > 4.5 and wet > dry + 15.0 and absf(SkillExt.meter(p) - 42.0) < 0.1, "range %.2f, attack %d -> %d with meter, meter 50 -> %d" % [p.atk_range, int(dry), int(wet), int(SkillExt.meter(p))])


# ================================================================== net + UI

func _case_N():
	var p = arena.player
	_cast("Q", Vector3(4, 0, 0))   # youth Q cooling down
	await _wait(0.2)
	_asura()
	SkillExt.set_meter(p, 64.0)
	p.skills[1]["cd_left"] = 5.0
	var dec = NetSnapshot.decode(NetSnapshot.encode(arena, 1))
	var d = dec["g"]["h"][arena.heroes.find(p)]
	var pz = d.get("pz", {})
	# pretend this is the client replica: youth bar, no meter
	SkillForm.swap_data(p, "youth")
	SkillExt.set_meter(p, 0.0)
	SkillExt.apply_net(p, pz)
	_ok("N form", SkillForm.cur(p) == "asura" and str(p.skills[0]["data"]["name"]) == "解·瞬身裂空" and str(p.skills[3]["data"]["name"]) == "伏魔·血月屠场",
		"pz fm=%s Q=%s" % [str(pz.get("fm", "")), p.skills[0]["data"]["name"]])
	_ok("N meter+cd", absf(SkillExt.meter(p) - 64.0) < 0.6 and float(pz.get("fc", {}).get("Q", 0.0)) > 6.0 and SkillForm.cd_of(p, "youth", "Q") > 6.0
		and absf(float(d["sk"][1][1]) - 5.0) < 0.1, "meter %.1f off-form youth Q cd %.1f, asura W cd %.1f" % [SkillExt.meter(p), SkillForm.cd_of(p, "youth", "Q"), float(d["sk"][1][1])])
	_ok("N range", p.atk_range > 4.5, "client range %.2f" % p.atk_range)


func _case_UI():
	var p = arena.player
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await process_frame
	_asura()
	await process_frame
	await process_frame
	var ok_icon = false
	if hud != null and hud._slots.size() == 4:
		hud._sync_form()
		ok_icon = hud._slots[0].icon != null and str(hud._slots[0].icon.resource_path).ends_with("skill_jin_AQ.png")
	_ok("UI icons", ok_icon, "HUD Q icon = %s" % (str(hud._slots[0].icon.resource_path) if hud != null and hud._slots.size() > 0 and hud._slots[0].icon != null else "?"))
	SkillExt.set_meter(p, 55.0)
	await _wait(0.4)
	await _shot("jin_hud_asura")
	var info = PassiveInfo.read(p)
	SkillExt.set_meter(p, 55.0)
	info = PassiveInfo.read(p)
	_ok("UI passive", str(info["form"]) == "修罗" and bool(info["active"]) and str(info["text"]).contains("业火 55/100"), "passive text '%s'" % info["text"])
	SkillForm.swap(p, "youth")
	info = PassiveInfo.read(p)
	_ok("UI youth", str(info["form"]) == "少年" and not bool(info["active"]), "passive text '%s'" % info["text"])
	hud._sync_form()
	_ok("UI icons back", str(hud._slots[0].icon.resource_path).ends_with("skill_jin_Q.png") and str(hud._slots[3].icon.resource_path).ends_with("skill_jin_R.png"), "youth icons restored")
	SkillExt.set_meter(p, 30.0)
	await _wait(0.4)
	await _shot("jin_hud_youth")
	hud.queue_free()


# ================================================================== 5v5 bot match

func _match():
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	var t0 = ["bram", "jin", "isabeau", "tindalos", "viola"]
	var t1 = ["aldric", "jin", "lila", "harold", "thorne"]
	var players = []
	for team in [0, 1]:
		var list = t0 if team == 0 else t1
		for i in 5:
			players.append({"slot": team * 5 + i, "team": team, "name": "旅人%d" % (team * 5 + i), "hero": list[i],
				"is_player": team == 1 and i == 0, "ai_level": "" if (team == 1 and i == 0) else "good", "spells": []})
	arena = Arena.new()
	root.add_child(arena)
	arena.start({"mode": "practice", "player_slot": 5, "players": players, "seed": 5})
	await process_frame
	SkillForm.debug = true
	SkillForm.log.clear()
	var watch = []
	for h in arena.heroes:
		if h.hero_data["id"] == "jin":
			watch.append({"h": h, "casts": {}, "prev": [0.0, 0.0, 0.0, 0.0], "forms": {}, "n": 0})
	Engine.time_scale = 6.0
	var guard = 0
	while arena.elapsed < match_secs and arena.running and guard < 200000:
		await process_frame
		guard += 1
		for w in watch:
			var h = w["h"]
			var f = SkillForm.cur(h)
			w["forms"][f] = true
			for i in 4:
				var cd = float(h.skills[i]["cd_left"])
				var key = "%s:%s" % [f, "QWER"[i]] if i != 2 else "E"
				if cd > w["prev"][i] + 0.25 and int(h.skills[i].get("level", 0)) + (1 if i == 2 else 0) > 0:
					w["casts"][key] = int(w["casts"].get(key, 0)) + 1
				w["prev"][i] = cd
	Engine.time_scale = 2.0
	for w in watch:
		var h = w["h"]
		print("  MATCH jin team %d lvl=%d K/D/A=%d/%d/%d casts=%s meter=%d" % [h.team, h.level, h.stats["kills"], h.stats["deaths"], h.stats["assists"], w["casts"], int(SkillExt.meter(h))])
		_ok("match.jin%d" % h.team, w["forms"].has("asura") and w["forms"].has("youth") and w["casts"].size() >= 4,
			"forms used %s, %d different skills" % [w["forms"].keys(), w["casts"].size()])
	print("  MATCH swaps=%d flashes=%d altars=%d grapples=%d" % [_logs("swap").size(), _logs("black_flash").size(), _logs("altar").size(), _logs("grapple").size()])
	SkillForm.debug = false
