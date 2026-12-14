extends SceneTree
## Batch-D hero probe (docs/heroes_ext_d.md, docs/spec-heroes-d.md): 廷达罗斯 (tindalos) and 哈斯塔 (hastur).
## Part 1 (1v1 proofs, frozen world, other heroes idle puppets): every mechanic of the spec is cast and asserted —
##   forms / split bolts, wall phase through a 7 m wall, prism bounce count and +20 % per bounce, prey mark -> edge leap
##   (safe distance, Q reset, folly 100), barrage 4 missiles/s + reversed movement then 40 % slow, disguise -> tower
##   ignores -> buff theft shield -> Q refresh, puppet swap, double sweep stun only when both hit, curse detonation at
##   35 % of the recorded damage (natural and early), illusion event, R stealth + 3 decoys + first hit full execute + puppet.
## Part 2 (5v5 AI match, both heroes on team 0 played by bots, default 240 s): counts casts per skill and disguise uses;
##   each bot must use at least 3 different skills (tindalos E needs a dashing enemy, so it is often the unused one).
## Run:  timeout 900 $G --headless --path . --script res://tests/integration/hero_probe_d_test.gd [-- --case=hastur.E] [--match=240]
## Then: grep -c "SCRIPT ERROR" on the output must be 0. Exit 1 on any FAIL.
## Shots: xvfb-run -a $G --path . --resolution 1600x900 --script ... -- --match=1 --shots=<dir>  (evidence pictures only:
##   rendered frames are slow, so a few timing-sensitive assertions may FAIL in this mode; the headless run is the gate.)

var arena = null
var started = false
var fails = 0
var passes = 0
var only = ""
var cur_hero = ""
var match_secs = 240.0   # a jungler meets heroes (E) late and ults need a fight: 90 s only showed camp clearing
var events = []
var shots = ""   # --shots=<dir>: viewport PNGs at the key moment of each mechanic (run under xvfb-run, not --headless)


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
		Engine.time_scale = 0.35   # software GL under xvfb renders slowly: small game-time steps keep the shots mid-effect


func _process(_delta):
	if not started:
		started = true
		_run()
	return false


func _ok(label, cond, note = ""):
	if cond:
		passes += 1
		print("  PASS %-16s %s" % [label, note])
	else:
		fails += 1
		print("  FAIL %-16s %s" % [label, note])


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
	while arena.elapsed - t0 < secs and guard < 4000:
		await process_frame
		guard += 1


# ------------------------------------------------------------------ setup (same harness as hero_audit_test)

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
	arena.game_event.connect(func(t, d): events.append([t, d]))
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
	u.position = pos
	u.global_position = pos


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
	p.passive_state = {}
	p.atk_timer = 0.0
	p.last_hit_time = -100.0
	for s in p.skills:
		s["cd_left"] = 0.0
		s["recast_left"] = 0.0
	var i = 0
	for h in arena.heroes:
		if h != p:
			_fresh(h, Vector3(60 + i * 4, 0, 36 if h.team == 1 else -36))
			i += 1
	SkillExt.debug = true
	SkillExt.log.clear()
	events.clear()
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
	return SkillExt.log.filter(func(e): return e["k"] == kind)


func _want(case_id):
	return only == "" or only == case_id or only == case_id.split(".")[0]


# ------------------------------------------------------------------ run

func _run():
	print("== hero probe D ==")
	var cases = [["tindalos", "P"], ["tindalos", "Q"], ["tindalos", "W"], ["tindalos", "E"], ["tindalos", "R"], ["tindalos", "N"],
		["hastur", "P"], ["hastur", "N"], ["hastur", "Q"], ["hastur", "W"], ["hastur", "E"], ["hastur", "E2"], ["hastur", "R"]]
	for c in cases:
		var cid = c[0] + "." + c[1]
		if not _want(cid):
			continue
		await _arena(c[0])
		await call("_case_" + c[0] + "_" + c[1])
	if only == "" or only == "match":
		await _match()
	print("")
	print("HERO PROBE D: passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


# ================================================================== net (snapshot wire round trip)

func _wire_detail(h) -> Dictionary:
	var dec = NetSnapshot.decode(NetSnapshot.encode(arena, 1))
	var i = arena.heroes.find(h)
	return dec["g"]["h"][i] if not dec.is_empty() else {}


func _case_tindalos_N():
	var p = arena.player
	SkillExt.set_meter(p, 60.0)
	var r_host = p.atk_range
	var d = _wire_detail(p)
	SkillExt.set_meter(p, 0.0)   # pretend this is the client replica (clear form)
	SkillExt.apply_net(p, d.get("pz", {}))
	_ok("tindalos.N meter", absf(SkillExt.meter(p) - 60.0) < 0.6 and absf(p.atk_range - r_host) < 0.01,
		"pz=%s -> meter %.1f range %.2f (host %.2f)" % [str(d.get("pz", {})), SkillExt.meter(p), p.atk_range, r_host])


func _case_hastur_N():
	var p = arena.player
	_place(_foe(0), Vector3(60, 0, 36))
	await process_frame
	p.cast_passive()
	var as_id = int(p.status.get("disguise", {}).get("as", -1))
	var d = _wire_detail(p)
	p.status["disguise"]["as"] = -1
	SkillExt.apply_net(p, d.get("pz", {}))
	var own_view = SkillExt.look_hero(p)
	var saved_team = arena.player_team
	arena.player_team = 1 - p.team   # view from the enemy team's client
	var look = SkillExt.look_hero(p)
	arena.player_team = saved_team
	_ok("hastur.N disguise", as_id >= 0 and int(p.status["disguise"]["as"]) == as_id and own_view == null and look != null and look.team != p.team,
		"pz=%s enemy sees %s, allies see the real hero" % [str(d.get("pz", {})), look.hero_data.get("id", "?") if look != null else "null"])
	# own-side marker ("◈ 拟态：<name>") for the owner / allies only; the fooled team gets the fake look and no marker
	SkillExt.visual_tick(p)
	var mk = p.get_meta("x_dg_marker") if p.has_meta("x_dg_marker") else null
	var tag_ok = mk != null and mk.visible and (mk.get_node("Tag") as Label3D).text.contains(str(look.hero_data["name"]) if look != null else "?")
	arena.player_team = 1 - p.team
	SkillExt.visual_tick(p)
	var enemy_hidden = mk != null and not mk.visible
	arena.player_team = p.team
	SkillExt.visual_tick(p)
	_ok("hastur.N marker", tag_ok and enemy_hidden, "own side: %s; enemy side marker hidden=%s" % [(mk.get_node("Tag") as Label3D).text if mk != null else "none", enemy_hidden])
	# leaving: end counter + reason replicate (owner toast "拟态被识破" on a client)
	SkillExt.break_disguise(p, "absorb")
	var d2 = _wire_detail(p)
	p.passive_state.erase("x_dg_n")
	p.passive_state.erase("x_dg_why")
	SkillExt.apply_net(p, d2.get("pz", {}))
	var memo = {"on": true, "n": int(p.passive_state.get("x_dg_n", 0)) - 1}
	var toast = DisguiseView.toast_for(p, memo)
	_ok("hastur.N reveal", int(p.passive_state.get("x_dg_n", 0)) >= 1 and toast.contains("识破"), "pz dn=%s dw=%s -> toast '%s'" % [str(d2.get("pz", {}).get("dn", "-")), str(d2.get("pz", {}).get("dw", "-")), toast])
	# the illusion event only changes the view of the client whose player is the victim
	SkillExt.on_event(arena, "illusion", {"victim": _foe(0).slot, "caster": p.slot, "secs": 3.0})
	_ok("hastur.N illusion filter", not arena.has_meta("x_illusion"), "event for another slot ignored")


# ================================================================== 廷达罗斯

func _case_tindalos_P():
	var p = arena.player
	var base_r = float(p.base_stats["range"])
	SkillExt.set_meter(p, 10.0)
	var r0 = p.atk_range
	var i0 = p.attack_interval()
	var pen0 = SkillExt.attack_pen(p, false, "phys")
	SkillExt.set_meter(p, 60.0)
	var r1 = p.atk_range
	var i1 = p.attack_interval()
	_ok("tindalos.P form", absf(r0 - base_r) < 0.01 and absf(r1 - base_r * 1.25) < 0.01 and i1 < i0 * 0.8 and pen0 > 0.1 and SkillExt.sight_mult(p) < 0.6,
		"range %.2f->%.2f interval %.2f->%.2f clear pen %.2f sight x%.2f" % [r0, r1, i0, i1, pen0, SkillExt.sight_mult(p)])
	var e = _foe(0)
	var e2 = _foe(1)
	_place(e, Vector3(5, 0, 0))
	_place(e2, Vector3(4, 0, 3))
	await process_frame
	var n0 = get_nodes_in_group("skill_proj").size()
	var hp2 = e2.hp
	p.atk_timer = 0.0
	p.try_attack(e)
	var bolts = get_nodes_in_group("skill_proj").size() - n0
	await _wait(0.12)
	await _shot("tindalos_P_split")
	await _wait(0.68)
	_ok("tindalos.P split", bolts == 2 and e2.hp < hp2, "bolts=%d other foe -%d" % [bolts, int(hp2 - e2.hp)])
	# folly decays after 3 s without gains
	SkillExt.set_meter(p, 60.0)
	await _wait(4.5)
	_ok("tindalos.P decay", SkillExt.meter(p) < 55.0, "meter 60 -> %.1f after 4.5 s idle" % SkillExt.meter(p))


func _case_tindalos_Q():
	var p = arena.player
	# ruin o4: box 1.8 x 7.0 at (-14.5, -15.5): a 7 m thick wall along z
	var start = Vector3(-14.5, 0, -20.6)
	_place(p, start)
	await process_frame
	var mid_blocked = arena.terrain.is_blocked(Vector3(-14.5, 0, -15.5))
	var m0 = SkillExt.meter(p)
	_cast("Q", start + Vector3(0, 0, 6))
	await _wait(0.2)
	await _shot("tindalos_Q_phase")
	await _wait(0.7)
	var z = p.global_position.z
	_ok("tindalos.Q phase", mid_blocked and z > -12.0 and not arena.terrain.is_blocked(p.global_position) and p.has_status("haste"),
		"wall at z-19..-12 blocked=%s end z=%.2f (from %.2f) haste=%s" % [mid_blocked, z, start.z, p.has_status("haste")])
	_ok("tindalos.Q folly", SkillExt.meter(p) >= m0 + 24.0, "folly %d -> %d" % [int(m0), int(SkillExt.meter(p))])
	# open ground: a plain 4.5 m dash, no extension
	await _reset()
	_place(p, Vector3(0, 0, -2))
	await process_frame
	_cast("Q", Vector3(6, 0, -2))
	await _wait(0.6)
	_ok("tindalos.Q open", absf(p.global_position.x - 4.5) < 0.4, "end x=%.2f" % p.global_position.x)


func _case_tindalos_W():
	var p = arena.player
	SkillExt.set_meter(p, 70.0)
	var c = Vector3(5.5, 0, 0)
	var a = _foe(0)
	var b = _foe(1)
	var d = _foe(2)
	_place(a, c + Vector3(1.2, 0, 0))
	_place(b, c + Vector3(0.5, 0, 2.2))
	_place(d, c + Vector3(0.5, 0, -2.2))
	await process_frame
	var hb = a.hp
	_cast("W", c)
	await _wait(0.15)
	_ok("tindalos.W hit", a.hp < hb and a.has_status("slow"), "landing hit -%d, slow=%s" % [int(hb - a.hp), a.has_status("slow")])
	SkillExt.log.clear()
	var base = Skills.power_of(p)
	p.atk_timer = 0.0
	p.try_attack(a)
	await _wait(0.25)
	await _shot("tindalos_W_prism")
	await _wait(0.95)
	var bl = _logs("bounce")
	var maxn = 0
	var ratio_ok = true
	for e in bl:
		maxn = maxi(maxn, int(e["n"]))
		if absf(float(e["power"]) - base * pow(1.2, int(e["n"]))) > 0.02 * base:
			ratio_ok = false
	_ok("tindalos.W bounce", maxn >= 3 and ratio_ok, "bounces=%d max n=%d powers=%s (base %.3f, x1.2 each)" % [bl.size(), maxn, bl.map(func(e): return snappedf(e["power"] / base, 0.01)), base])


func _case_tindalos_E():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(6, 0, 0))
	await process_frame
	# a foe dashes within 12 m -> prey (uses the foe's own dash / blink skill when it has one)
	var dashed = false
	for i in e.skills.size():
		var sk = e.skills[i]["data"]
		if sk.get("action", "") == "dash" and sk.get("at", "dir") == "dir":
			e.skills[i]["level"] = 1
			e.skills[i]["cd_left"] = 0.0
			dashed = Skills.cast(e, i, Vector3(6, 0, 4))
			break
	if not dashed:
		for si in e.spells.size():
			if str(e.spells[si].get("id", "")) == "flash":
				e.spells[si]["cd_left"] = 0.0
				dashed = e.cast_spell(si, Vector3(6, 0, 3))
				break
	if not dashed:
		SkillExt.on_mobility(e)
	await _wait(0.5)
	_ok("tindalos.E prey", e.has_status("prey") and e.status["prey"].get("by") == p, "real dash=%s prey=%s" % [dashed, e.has_status("prey")])
	p.skills[0]["cd_left"] = 6.0
	SkillExt.set_meter(p, 0.0)
	_place(p, Vector3(-6, 0, 0))
	await process_frame
	var ok = _cast("E", e.global_position)
	await process_frame
	await _shot("tindalos_E_leap")
	var dist = p.distance_to(e)
	var want = float(p.base_stats["range"]) * 1.25 - 0.4
	_ok("tindalos.E leap", ok and absf(dist - want) < 0.6 and SkillExt.meter(p) >= 99.0 and p.skills[0]["cd_left"] <= 0.0,
		"dist %.2f (edge %.2f, safe) folly=%d Qcd=%.1f" % [dist, want, int(SkillExt.meter(p)), p.skills[0]["cd_left"]])
	await _reset()
	_ok("tindalos.E no prey", not _cast("E", Vector3(6, 0, 0)), "cast refused without prey")


func _case_tindalos_R():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(4, 0, 0))
	await process_frame
	_cast("R", Vector3(4, 0, 0))
	await process_frame
	var conf = e.has_status("confuse")
	# a confused unit walking toward +x actually moves to -x
	var x0 = e.global_position.x
	for k in 10:
		e.move_toward_point(Vector3(20, 0, 0), 0.02)
	var reversed = e.global_position.x < x0 - 0.1
	SkillExt.log.clear()
	await _wait(2.0)
	var n = _logs("missile").size()
	await _shot("tindalos_R_barrage")
	_ok("tindalos.R confuse", conf and reversed, "confuse=%s moved %.2f (asked +x)" % [conf, e.global_position.x - x0])
	_ok("tindalos.R slow", e.has_status("slow") and absf(float(e.status["slow"].get("pct", 0.0)) - 0.4) < 0.01 and not e.has_status("confuse"),
		"slow pct=%.2f after the confusion" % float(e.status.get("slow", {}).get("pct", 0.0)))
	_ok("tindalos.R barrage", n >= 7 and n <= 9 and p.has_status("barrage"), "missiles in 2.0 s = %d (4/s)" % n)


# ================================================================== 哈斯塔

func _case_hastur_P():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(60, 0, 36))
	await process_frame
	var ok = p.cast_passive()
	var as_slot = int(p.status.get("disguise", {}).get("as", -1))
	if shots != "":
		await _shot("hastur_P_self_view")
		arena.player_team = 1 - p.team   # what the enemy team's screen shows (as a client on that team would draw it)
		SkillExt.visual_tick(p)
		await _shot("hastur_P_enemy_view")
		arena.player_team = p.team
		SkillExt.visual_tick(p)
		await process_frame
	_ok("hastur.P disguise", ok and p.has_status("disguise") and arena.hero_by_slot[as_slot].team != p.team, "as slot %d (%s)" % [as_slot, arena.hero_by_slot.get(as_slot, p).hero_data.get("id", "?")])
	var tower = null
	for u in arena.units:
		if u.kind == "tower" and u.team != p.team:
			tower = u
			break
	_ok("hastur.P tower", tower != null and not p.visible_to(tower) and p.visible_to(null), "enemy tower ignores the disguised hero")
	# an enemy targets "an ally" and heals it: the heal is stolen as a shield, the disguise drops, Q is refreshed
	var healer = _foe(1)
	_place(healer, Vector3(3, 0, 0))
	await process_frame
	var picked = Skills.find_hero(healer, p.global_position, 8.0)
	p.skills[0]["cd_left"] = 7.0
	var m0 = SkillExt.meter(p)
	var ctx = {"caster": healer, "arena": arena, "origin": healer.global_position, "dir": Vector3.LEFT, "power": 1.0,
		"sk": {"fx": {}, "ally_fx": {"heal": 120.0}, "vfx_color": "#80ff80"}}
	Skills._hit_set(ctx, [p], healer.global_position)
	_ok("hastur.P theft", picked == p and p.shield >= 179.0 and not p.has_status("disguise") and p.skills[0]["cd_left"] <= 0.0 and SkillExt.meter(p) >= m0 + 39.0,
		"ally pick=%s shield=%d disguised=%s Qcd=%.1f frenzy %d->%d" % [picked == p, int(p.shield), p.has_status("disguise"), p.skills[0]["cd_left"], int(m0), int(SkillExt.meter(p))])
	_ok("hastur.P cooldown", not SkillExt.passive_ready(p), "8 s before the next disguise")
	# combat blocks the key
	await _reset()
	p.last_hit_time = arena.elapsed
	_ok("hastur.P ooc", not p.cast_passive(), "not ready right after combat")


func _case_hastur_Q():
	var p = arena.player
	_cast("Q", Vector3(6, 0, 0))
	await _wait(0.5)
	var pp = SkillExt.newest_puppet(p)
	var pos_dash = p.global_position
	_ok("hastur.Q puppet", pp != null and pp.global_position.length() < 0.6 and pos_dash.x > 4.0, "puppet at %.1f, hero at %.1f" % [pp.global_position.x if pp else -1.0, pos_dash.x])
	var e = _foe(0)
	_place(e, Vector3(-1.5, 0, 0))
	var hp0 = e.hp
	await _wait(1.6)
	_ok("hastur.Q auto", e.hp < hp0, "puppet hit the foe for %d" % int(hp0 - e.hp))
	_place(e, Vector3(60, 0, 36))
	_cast("Q", Vector3(6, 0, 0))
	await process_frame
	_ok("hastur.Q swap", pp != null and p.global_position.length() < 0.8 and pp.global_position.x > 4.0 and p.has_status("haste"),
		"hero -> %.1f, puppet -> %.1f, haste=%s" % [p.global_position.x, pp.global_position.x if pp else -1.0, p.has_status("haste")])


func _case_hastur_W():
	var p = arena.player
	_cast("Q", Vector3(6, 0, 0))   # puppet at 0, hero at 5
	await _wait(0.5)
	var both = _foe(0)
	var one = _foe(1)
	_place(both, Vector3(2.5, 0, 0))
	_place(one, Vector3(7.6, 0, 0))
	await process_frame
	p.skills[1]["cd_left"] = 0.0
	_cast("W", p.global_position + Vector3(1, 0, 0))
	await process_frame
	if shots != "":
		await _wait(0.05)
	await _shot("hastur_W_twin")
	_ok("hastur.W both", both.stun_left > 0.5 and both.has_status("shred"), "foe hit by hero + puppet: stun %.2f shred=%s" % [both.stun_left, both.has_status("shred")])
	_ok("hastur.W single", one.stun_left <= 0.0 and one.has_status("slow"), "foe hit only by the hero: stun %.2f" % one.stun_left)
	await _reset()
	var solo = _foe(0)
	_place(solo, Vector3(2, 0, 0))
	await process_frame
	_cast("W", Vector3(2, 0, 0))
	await process_frame
	_ok("hastur.W nopuppet", solo.stun_left <= 0.0, "no puppet -> no stun")


func _case_hastur_E():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(5, 0, 0))
	await process_frame
	_cast("E", e.global_position)
	await process_frame
	var behind = p.global_position.x > e.global_position.x
	_ok("hastur.E behind", behind and e.has_status("curse"), "hero x=%.2f foe x=%.2f curse=%s" % [p.global_position.x, e.global_position.x, e.has_status("curse")])
	var ev = events.filter(func(x): return x[0] == "illusion" and int(x[1]["victim"]) == e.slot and float(x[1]["secs"]) > 0.0)
	_ok("hastur.E illusion", not ev.is_empty() and not arena.has_meta("x_illusion"), "event to the victim's client; not shown on the caster's screen")
	for k in 4:
		p.atk_timer = 0.0
		p.try_attack(e)
		await _wait(0.5)
	var rec = float(e.status.get("curse", {}).get("rec", 0.0))
	await _wait(2.3)
	var det = _logs("detonate")
	var raw = float(det[0]["raw"]) if not det.is_empty() else -1.0
	_ok("hastur.E detonate", not det.is_empty() and rec > 50.0 and absf(raw - float(det[0]["rec"]) * 0.35) < 0.5 and float(det[0]["rec"]) >= rec and not e.has_status("curse"),
		"recorded %d -> %d x0.35 = %d" % [int(rec), int(det[0]["rec"]) if not det.is_empty() else -1, int(raw)])
	# illusion on the cursed player's own screen (as a client receives it): bars mirrored
	SkillExt.on_event(arena, "illusion", {"victim": p.slot, "caster": e.slot, "secs": 2.0})
	p.hp = p.max_hp * 0.2
	var shown = SkillExt.shown_hp(p) / p.max_hp
	await _shot("hastur_E_illusion_bars")
	_ok("hastur.E mirror", absf(shown - 0.8) < 0.01, "real 20%% hp shown as %d%%" % int(shown * 100.0))
	SkillExt.on_event(arena, "illusion", {"victim": p.slot, "caster": e.slot, "secs": 0.0})


func _case_hastur_E2():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(4, 0, 0))
	await process_frame
	_cast("E", e.global_position)
	await _wait(0.4)
	for k in 2:
		p.atk_timer = 0.0
		p.try_attack(e)
		await _wait(0.4)
	var hp0 = e.hp
	_cast("E", e.global_position)   # recast: early detonation
	await process_frame
	var det = _logs("detonate")
	_ok("hastur.E early", not det.is_empty() and not e.has_status("curse") and e.hp < hp0, "early detonation dealt %d (raw %d)" % [int(hp0 - e.hp), int(det[0]["raw"]) if not det.is_empty() else -1])


func _case_hastur_R():
	var p = arena.player
	var e = _foe(0)
	_place(e, Vector3(5, 0, 0))
	e.hp = e.max_hp * 0.5
	await process_frame
	_cast("R", Vector3(5, 0, 0))
	await process_frame
	var dc = p.passive_state.get("x_decoys", [])
	_ok("hastur.R stealth", p.has_status("stealth") and float(p.status["stealth"]["left"]) <= 1.5 and dc.size() == 3, "stealth %.2f s, decoys %d" % [float(p.status.get("stealth", {}).get("left", 0.0)), dc.size()])
	var p0 = []
	for d in dc:
		p0.append(d["u"].global_position)
	for k in 20:
		p.move_toward_point(Vector3(4, 0, 4), 0.02)
		await process_frame
		if k == 4:
			await _shot("hastur_R_decoys")
	var dirs = []
	for i in dc.size():
		if Unit.valid(dc[i]["u"]):
			dirs.append((dc[i]["u"].global_position - p0[i]).normalized())
	var distinct = dirs.size() == 3 and dirs[0].dot(dirs[1]) < 0.5 and dirs[1].dot(dirs[2]) < 0.5
	_ok("hastur.R decoys", distinct, "decoys run in 3 different directions mimicking the hero")
	# a decoy dies to any hit
	var d0 = dc[0]["u"]
	if Unit.valid(d0):
		d0.take_damage(5.0, e)
	_ok("hastur.R decoy hit", not Unit.valid(d0) or d0.dead, "decoy vanished on hit")
	_place(e, p.global_position + Vector3(1.2, 0, 0))
	await process_frame
	var hp0 = e.hp
	var n0 = SkillExt.puppets(p).size()
	p.atk_timer = 0.0
	p.try_attack(e)
	var full = _logs("full")
	_ok("hastur.R ambush", not full.is_empty() and float(full[0]["missing"]) > 100.0 and SkillExt.puppets(p).size() == n0 + 1 and not p.has_status("ambush"),
		"first hit: full frenzy execute %d (missing hp %d) + puppet" % [int(hp0 - e.hp), int(full[0]["missing"]) if not full.is_empty() else -1])


# ================================================================== 5v5 AI match

func _match():
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	cur_hero = ""
	var t0 = ["bram", "hastur", "isabeau", "tindalos", "viola"]
	var t1 = ["aldric", "orrin", "lila", "harold", "thorne"]
	var players = []
	for team in [0, 1]:
		var list = t0 if team == 0 else t1
		for i in 5:
			players.append({"slot": team * 5 + i, "team": team, "name": "旅人%d" % (team * 5 + i), "hero": list[i],
				"is_player": team == 1 and i == 0, "ai_level": "" if (team == 1 and i == 0) else "good", "spells": []})
	arena = Arena.new()
	root.add_child(arena)
	arena.start({"mode": "practice", "player_slot": 5, "players": players, "seed": 3})
	await process_frame
	SkillExt.debug = true
	SkillExt.log.clear()
	var watch = {}
	for h in arena.heroes:
		if h.hero_data["id"] in ["tindalos", "hastur"]:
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
		print("  MATCH %s lvl=%d K/D/A=%d/%d/%d casts QWER=%s levels=%s" % [id, w["h"].level, w["h"].stats["kills"], w["h"].stats["deaths"], w["h"].stats["assists"], w["casts"], w["h"].skills.map(func(s): return int(s.get("level", 0)))])
		_ok("match." + id, used >= 3, "bot used %d different skills in %d s" % [used, int(arena.elapsed)])
	print("  MATCH disguises=%d absorbs=%d bounces=%d missiles=%d detonations=%d" % [_logs("disguise").size(), _logs("absorb").size(), _logs("bounce").size(), _logs("missile").size(), _logs("detonate").size()])
	SkillExt.debug = false
