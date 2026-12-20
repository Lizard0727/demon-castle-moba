extends SceneTree
## Batch-E crossover hero probe (docs/heroes_ext_e.md, docs/spec-heroes-e.md): 司空曜 (sikong_yao) and 墨渊 (moyuan).
## Part 1 (1v1 proofs, frozen world, other heroes idle puppets): every mechanic of the spec is cast and asserted -
##   star barrier (blocks a skill projectile + ranged attack, broken by melee / area hit, regrows out of combat), gravity pull +
##   collapse, repulse wall stun (tower) vs open ground, fusion E locked / lit exactly 3 s / mixed true damage, domain 1.5 s stasis +
##   cooldown halving; ink pool stealth / haste / on-hit, 夔牛 shove into tower / stele / ink-sea rim (stun + soul), stele wall
##   blocks movement + crow recast, shadow dive untargetable + blink behind, ink sea slow + Q/W cd cut, 刑天 (8 s, 15 % hp, 15 %
##   share, cc immune, cleave every 2 s with knock-up + true damage, free spells, own cooldown), souls from takedowns.
##   Net: snapshot round trip of the "pe" state (fusion lit, souls, evolved cd, barrier blocks) and replicated statuses.
## Part 2 (5v5 AI match, both heroes on team 0 played by bots, default 240 s): each must use at least 3 different skills.
## Run:  timeout 900 $G --headless --path . --script res://tests/integration/hero_probe_e_test.gd [-- --case=moyuan.Q] [--match=240]
## Then: grep -c "SCRIPT ERROR" on the output must be 0. Exit 1 on any FAIL.
## Shots: xvfb-run -a $G --path . --resolution 1600x900 --script ... -- --shots=<dir>  (evidence pictures; timing asserts may fail there)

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
	u.enemy_hit_time = -100.0
	u.passive_state = {}
	_place(u, pos)


func _reset():
	for c in arena.get_children():
		if c is SkillZone or c is SkillLink or c.is_in_group("skill_proj"):
			c.queue_free()
	for u in arena.units.duplicate():
		if u.kind == "summon":
			arena.remove_summon(u)
	arena.set_meta("x_seas", [])
	arena.set_meta("x_steles", [])
	var p = arena.player
	_fresh(p, Vector3.ZERO)
	p.rotation.y = PI * 0.5
	p.sanity = 80.0
	for s in p.skills:
		s["cd_left"] = 0.0
		s["recast_left"] = 0.0
		s.erase("x_lit")
		s.erase("x_cd2")
	var i = 0
	for h in arena.heroes:
		if h != p:
			_fresh(h, Vector3(60 + i * 4, 0, 36 if h.team == 1 else -36))
			i += 1
	SkillExtE.debug = true
	SkillExtE.log.clear()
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
	return SkillExtE.log.filter(func(e): return e["k"] == kind)


func _want(case_id):
	return only == "" or only == case_id or only == case_id.split(".")[0]


## A spot in the open (no terrain within 9 m) on the player's side, and an enemy tower with free ground in front of it.
func _open_spot() -> Vector3:
	for x in range(-30, 31, 3):
		for z in range(-24, 25, 3):
			var p = Vector3(x, 0, z)
			var ok = true
			for dx in [-9, -4.5, 0, 4.5, 9]:
				for dz in [-9, -4.5, 0, 4.5, 9]:
					if arena.terrain.is_blocked(p + Vector3(dx, 0, dz), 0.5):
						ok = false
			if ok and _tower_near(p, 14.0) == null:
				return p
	return Vector3(0, 0, 0)


func _tower_near(p, r):
	for u in arena.units:
		if u.kind in ["tower", "seal", "throne"] and not u.dead and u.global_position.distance_to(p) < r:
			return u
	return null


## Lines up [caster spot, foe spot, tower] with the foe 1.2 m in front of an enemy tower (no terrain on the way).
func _tower_line(back = 4.5) -> Dictionary:
	for t in arena.towers[1 - arena.player.team]:
		if t.dead:
			continue
		var tp = Vector3(t.global_position.x, 0, t.global_position.z)
		for k in 16:
			var a = TAU * k / 16.0
			var d = Vector3(cos(a), 0, sin(a))
			var foe = tp + d * (t.radius + 1.4)
			var me = foe + d * back
			if arena.terrain.segment_clear(me, foe, 0.0, 0.3) and not arena.terrain.is_blocked(me, 0.3) and not arena.terrain.is_blocked(foe, 0.3):
				return {"tower": t, "foe": foe, "me": me}
	return {}


# ------------------------------------------------------------------ run

func _run():
	print("== hero probe E ==")
	var cases = [["sikong_yao", "P"], ["sikong_yao", "Q"], ["sikong_yao", "W"], ["sikong_yao", "E"], ["sikong_yao", "R"], ["sikong_yao", "N"],
		["moyuan", "P"], ["moyuan", "Q"], ["moyuan", "W"], ["moyuan", "E"], ["moyuan", "R"], ["moyuan", "R2"], ["moyuan", "S"], ["moyuan", "N"]]
	for c in cases:
		var cid = c[0] + "." + c[1]
		if not _want(cid):
			continue
		await _arena(c[0])
		await call("_case_" + c[0] + "_" + c[1])
	if only == "" or only == "match":
		await _match()
	print("")
	print("HERO PROBE E: passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


func _wire_detail(h) -> Dictionary:
	var dec = NetSnapshot.decode(NetSnapshot.encode(arena, 1))
	var i = arena.heroes.find(h)
	return dec["g"]["h"][i] if not dec.is_empty() else {}


# ================================================================== 司空曜

func _case_sikong_yao_P():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	await _wait(4.4)
	_ok("sikong.P regrow", p.status.has("star_barrier"), "barrier after 4 s out of combat: %s" % str(p.status.get("star_barrier", {})))
	# a skill projectile stalls in front of him and fades
	_place(e, c + Vector3(7, 0, 0))
	var sk = {"key": "Q", "proj": {"speed": 20.0}, "range": 10.0, "width": 1.0, "fx": {"damage": 300}, "vfx_color": "#ffffff"}
	var hp0 = p.hp
	var pr = SkillProjectile.spawn(arena, e, e.global_position, Vector3(-1, 0, 0), sk, {"power": 1.0})
	await _wait(0.42)
	var stalled = is_instance_valid(pr) and pr._done
	await _wait(0.6)
	_ok("sikong.P proj block", absf(p.hp - hp0) < 0.5 and stalled and not is_instance_valid(pr) and _logs("block").size() == 1,
		"hp %.0f->%.0f stalled=%s freed=%s" % [hp0, p.hp, str(stalled), str(not is_instance_valid(pr))])
	# a ranged basic attack is stopped too
	e.atk_range = 7.0
	e.atk_timer = 0.0
	_place(e, c + Vector3(5, 0, 0))
	var fired = e.try_attack(p)
	_ok("sikong.P ranged block", fired and absf(p.hp - hp0) < 0.5 and int(p.status.get("star_barrier", {}).get("blocks", 0)) == 2, "blocks left %s" % str(p.status.get("star_barrier", {}).get("blocks", -1)))
	# melee breaks it and lands
	e.atk_range = 2.0
	e.atk_timer = 0.0
	_place(e, c + Vector3(1.6, 0, 0))
	e.try_attack(p)
	_ok("sikong.P melee break", not p.status.has("star_barrier") and p.hp < hp0 - 1.0 and _logs("barrier_break").size() == 1, "hp %.0f -> %.0f" % [hp0, p.hp])
	# area skill hit breaks a fresh barrier
	p.add_status("star_barrier", 100.0, {"blocks": 4})
	Skills.apply_enemy_fx(e, {"damage": 20}, p, 1.0, {"origin": e.global_position})
	_ok("sikong.P aoe break", not p.status.has("star_barrier"), "")
	await _shot("sikong_P")


func _case_sikong_yao_Q():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	var center = c + Vector3(6, 0, 0)
	_place(e, center + Vector3(0, 0, 2.9))
	var hp0 = e.hp
	_cast("Q", center)
	await _wait(0.8)
	var d = Vector2(e.global_position.x - center.x, e.global_position.z - center.z).length()
	_ok("sikong.Q pull", d < 1.6, "distance to core 2.9 -> %.2f after 0.8 s" % d)
	await _shot("sikong_Q")
	await _wait(1.5)
	_ok("sikong.Q collapse", _logs("collapse").size() == 1 and hp0 - e.hp > 100.0 and e.status.has("slow"), "dmg %.0f" % (hp0 - e.hp))


func _case_sikong_yao_W():
	var p = arena.player
	var tl = _tower_line(4.0)
	_ok("sikong.W setup", not tl.is_empty(), "")
	if tl.is_empty():
		return
	var e = _foe()
	_place(p, tl["me"])
	_place(e, tl["foe"])
	var hp0 = e.hp
	_cast("W", tl["foe"])
	await _wait(0.5)
	var w = _logs("wall")
	_ok("sikong.W wall stun", w.size() == 1 and str(w[0]["what"]) == "tower" and e.stun_left > 0.5, "stun %.2f logs=%s dmg %.0f" % [e.stun_left, str(w), hp0 - e.hp])
	await _shot("sikong_W")
	# open ground: knocked back 3.5 m, no stun
	await _reset()
	var c = _open_spot()
	_place(p, c)
	_place(e, c + Vector3(2, 0, 0))
	_cast("W", c + Vector3(4, 0, 0))
	await _wait(0.5)
	_ok("sikong.W open", _logs("wall").is_empty() and e.stun_left <= 0.0 and e.global_position.distance_to(c) > 4.8, "pushed to %.2f m" % e.global_position.distance_to(c))


func _case_sikong_yao_E():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	_place(e, c + Vector3(7, 0, 0))
	_ok("sikong.E locked", not Skills.can_cast(p, 2), "")
	_cast("Q", c + Vector3(6, 0, 4))
	await _wait(3.3)
	_cast("W", c + Vector3(-3, 0, 0))
	_ok("sikong.E too slow", not Skills.can_cast(p, 2), "Q then W 3.3 s later: still locked")
	await _reset()
	_place(p, c)
	_place(e, c + Vector3(7, 0, 0))
	_cast("Q", c + Vector3(6, 0, 4))
	await _wait(1.0)
	_cast("W", c + Vector3(-3, 0, 0))
	var lit0 = SkillExtE.lit_left(p, 2)
	_ok("sikong.E unlock", Skills.can_cast(p, 2) and absf(lit0 - 3.0) < 0.05 and SkillExtE.slot_view(p, 2).get("glow", 0.0) > 0.95, "lit %.2f" % lit0)
	await _wait(2.85)
	var still = Skills.can_cast(p, 2)
	await _wait(0.25)
	_ok("sikong.E lit 3 s", still and not Skills.can_cast(p, 2) and SkillExtE.slot_view(p, 2).get("locked", false), "lit at 2.85 s, dark at 3.1 s")
	# combo inside the window: mixed damage that ignores 35 % magic resist
	await _reset()
	_place(p, c)
	_place(e, c + Vector3(7, 0, 0))
	e.mr = 100.0
	_cast("Q", c + Vector3(-6, 0, 4))
	_cast("W", c + Vector3(-3, 0, 0))
	var hp0 = e.hp
	var ok = _cast("E", e.global_position)
	await _wait(0.3)
	var dmg = hp0 - e.hp
	var power = Skills.power_of(p, p.skills[2]["data"], p.skills[2])
	var raw = float(p.skills[2]["data"]["fx"]["damage"]) * power
	var expect = raw * 0.3 + raw * 0.7 * 100.0 / (100.0 + 100.0 * 0.65 * (1.0 - clampf(p.item_bonus.get("magic_pen", 0.0), 0.0, 0.8)))
	_ok("sikong.E mixed dmg", ok and absf(dmg - expect) < expect * 0.06 and _logs("mix").size() == 1, "dmg %.0f expect %.0f (pure magic would be %.0f)" % [dmg, expect, raw * 0.5])
	_ok("sikong.E consumed", not Skills.can_cast(p, 2) and SkillExtE.lit_left(p, 2) <= 0.0, "")
	await _shot("sikong_E")
	e.mr = float(e.base_stats.get("mr", 10.0))
	e.recalc_stats()


func _case_sikong_yao_R():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	_place(e, c + Vector3(5.5, 0, 0))
	p.skills[0]["cd_left"] = 6.0
	_cast("R", c)
	await _wait(0.15)
	_ok("sikong.R stasis", e.status.has("stasis") and absf(float(e.status["stasis"]["left"]) - 1.5) < 0.2, "stasis %s" % str(e.status.get("stasis", {})))
	_ok("sikong.R cd halved", absf(float(p.skills[0]["cd_left"]) - 2.85) < 0.25, "Q cd 6 -> %.2f" % float(p.skills[0]["cd_left"]))
	var pos0 = e.global_position
	e.move_target = e.global_position + Vector3(5, 0, 0)
	e.atk_timer = 0.0
	_place(e, pos0)
	var attacked = e.try_attack(p)
	var cast_ok = Skills.can_cast(e, 0)
	await _wait(0.6)
	_ok("sikong.R hard lock", not attacked and not cast_ok and e.global_position.distance_to(pos0) < 0.2, "moved %.2f attacked=%s cast=%s" % [e.global_position.distance_to(pos0), str(attacked), str(cast_ok)])
	await _shot("sikong_R")
	p.skills[1]["cd_left"] = 0.0
	_cast("W", c + Vector3(-4, 0, 0))
	var full = Skills.cooldown_of(p, p.skills[1])
	_ok("sikong.R cast cd half", absf(float(p.skills[1]["cd_left"]) - full * 0.5) < 0.15, "W cd %.2f (full %.1f)" % [float(p.skills[1]["cd_left"]), full])
	await _wait(1.2)
	_ok("sikong.R lock ends", not e.status.has("stasis"), "")
	# cleanse (净化) breaks it: data of the summoner spell
	e.add_status("stasis", 1.5)
	e.spells = [{"id": "cleanse", "cd_left": 0.0}]
	var cl = SummonerSpells.cast(e, 0, e.global_position)
	_ok("sikong.R cleanse", cl and not e.status.has("stasis"), "")


func _case_sikong_yao_N():
	var p = arena.player
	_cast("Q", Vector3(5, 0, 0))
	_cast("W", Vector3(5, 0, 0))
	p.add_status("star_barrier", 1.0e6, {"blocks": 3})
	var d = _wire_detail(p)
	var pe = d.get("pe", {})
	p.skills[2].erase("x_lit")
	p.status["star_barrier"] = {"left": 5.0}
	SkillExtE.apply_net(p, pe)
	_ok("sikong.N fusion", SkillExtE.lit_left(p, 2) > 2.8 and d["st"].has("star_barrier") and int(p.status["star_barrier"].get("blocks", 0)) == 3,
		"pe=%s lit %.2f" % [str(pe), SkillExtE.lit_left(p, 2)])
	var info = PassiveInfo.read(p)
	_ok("sikong.N hud", info["active"] and info["text"].contains("屏障"), info["text"])


# ================================================================== 墨渊

func _case_moyuan_P():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	_place(e, c + Vector3(1.8, 0, 0))
	_cast("E", c)
	await _wait(0.3)
	_ok("moyuan.P pool", p.status.has("stealth") and p.status.has("inked") and p.status.has("haste") and not p.visible_to(_foe(1)), "statuses %s" % str(p.status.keys()))
	await _shot("moyuan_P")
	# v0.12.3 rules: towers see through stealth; enemy damage blocks re-stealth for 1.5 s
	var tw = arena.towers[1 - p.team][0] if not arena.towers[1 - p.team].is_empty() else null
	_ok("moyuan.P tower sees", tw != null and p.status.has("stealth") and p.visible_to(tw), "tower %s" % (str(tw.kind) if tw != null else "none"))
	await _wait(0.8)   # E's 1 s dive (untargetable) ends first
	p.take_damage(5.0, _foe(1), true)
	await _wait(0.6)
	var locked = not p.status.has("stealth") and p.status.has("inked")
	await _wait(1.2)
	_ok("moyuan.P hurt lock", locked and p.status.has("stealth"), "no stealth 0.6 s after a hit: %s, back after 1.8 s: %s" % [str(locked), str(p.status.has("stealth"))])
	_ok("moyuan.P stealth cue", float(p.passive_state.get("x_ink_cue_t", -100.0)) > -50.0, "cue at %.1f" % float(p.passive_state.get("x_ink_cue_t", -100.0)))
	p.status.erase("shadow_step")
	p.atk_range = 2.2
	await _wait(1.2)
	p.atk_timer = 0.0
	var hp0 = e.hp
	p.try_attack(e)
	var d_in = hp0 - e.hp
	_place(p, c + Vector3(-6, 0, 0))
	_place(e, c + Vector3(-4.2, 0, 0))
	await _wait(0.5)
	p.atk_timer = 0.0
	hp0 = e.hp
	p.try_attack(e)
	var d_out = hp0 - e.hp
	_ok("moyuan.P on-hit", d_in > d_out + 15.0 and not p.status.has("inked"), "in pool %.0f vs outside %.0f" % [d_in, d_out])


func _case_moyuan_Q():
	var p = arena.player
	var tl = _tower_line(5.0)
	if tl.is_empty():
		_ok("moyuan.Q setup", false, "")
		return
	var e = _foe()
	_place(p, tl["me"])
	_place(e, tl["foe"] + (tl["me"] - tl["foe"]).normalized() * 2.5)
	var hp0 = e.hp
	_cast("Q", tl["foe"])
	await _wait(0.5)
	var w = _logs("wall")
	_ok("moyuan.Q tower stun", w.size() == 1 and str(w[0]["what"]) == "tower" and e.stun_left > 0.7 and SkillExtE.souls(p) == 1,
		"stun %.2f souls %d dmg %.0f logs %s" % [e.stun_left, SkillExtE.souls(p), hp0 - e.hp, str(w)])
	await _shot("moyuan_Q")
	await _reset()
	var c = _open_spot()
	_place(p, c)
	_place(e, c + Vector3(2, 0, 0))
	_cast("Q", c + Vector3(5, 0, 0))
	await _wait(0.7)
	_ok("moyuan.Q shove", _logs("wall").is_empty() and e.global_position.x - c.x > 6.0 and e.stun_left <= 0.0, "carried to +%.2f m" % (e.global_position.x - c.x))
	# stele behind the enemy: W then Q
	await _reset()
	_place(p, c)
	_place(e, c + Vector3(3, 0, 0))
	_cast("W", c + Vector3(5.6, 0, 0))
	await _wait(0.2)
	_cast("Q", c + Vector3(5, 0, 0))
	await _wait(0.5)
	w = _logs("wall")
	_ok("moyuan.Q stele stun", w.size() == 1 and str(w[0]["what"]) == "stele" and e.stun_left > 0.7, "logs %s" % str(w))
	await _shot("moyuan_Q_stele")


func _case_moyuan_W():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	var spot = c + Vector3(5, 0, 0)
	_cast("W", spot)
	await _wait(0.2)
	var st = null
	for u in arena.units:
		if u.kind == "summon" and u.summon_owner == p:
			st = u
	_ok("moyuan.W stele", st != null and arena.terrain.is_blocked(spot) and not st.is_targetable(), "")
	# walking into it: stopped at the wall
	_place(e, spot + Vector3(3, 0, 0))
	e.remote_human = false
	e.process_mode = Node.PROCESS_MODE_DISABLED
	for i in 40:
		e.global_position = arena.clamp_point(e.global_position + Vector3(-0.15, 0, 0))
	var gap = Vector2(e.global_position.x - spot.x, e.global_position.z - spot.z).length()
	e.process_mode = Node.PROCESS_MODE_INHERIT
	e.remote_human = true
	_ok("moyuan.W blocks", gap >= 1.2, "stopped %.2f m from the stele centre" % gap)
	await _shot("moyuan_W")
	_place(e, spot + Vector3(1.8, 0, 1.0))
	var hp0 = e.hp
	_ok("moyuan.W recast", _cast("W", c), "")
	await _wait(0.3)
	var gone = true
	for u in arena.units:
		if u.kind == "summon" and u.summon_owner == p and not u.dead:
			gone = false
	_ok("moyuan.W crows", gone and hp0 - e.hp > 30.0 and e.status.has("slow") and not arena.terrain.is_blocked(spot), "dmg %.0f" % (hp0 - e.hp))
	await _shot("moyuan_W2")


func _case_moyuan_E():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	_place(e, c + Vector3(5.2, 0, 0))
	_cast("E", c)
	await _wait(0.1)
	_ok("moyuan.E dive", not p.is_targetable() and p.status.has("shadow_step"), "")
	await _wait(1.1)
	_ok("moyuan.E surfaces", p.is_targetable(), "")
	p.atk_timer = 0.0
	var hp0 = e.hp
	var hit = p.try_attack(e)
	var to_e = e.global_position - p.global_position
	var behind = (p.global_position.x - e.global_position.x) > 0.3
	_ok("moyuan.E blink behind", hit and behind and to_e.length() < 2.4 and hp0 - e.hp > p.atk * 0.8 + 30.0 and _logs("step").size() == 1,
		"pos x %.2f vs target %.2f dmg %.0f" % [p.global_position.x, e.global_position.x, hp0 - e.hp])
	await _shot("moyuan_E")


func _case_moyuan_R():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	_place(e, c + Vector3(5.6, 0, 0))
	_cast("R", c)
	await _wait(0.6)
	_ok("moyuan.R sea", e.status.has("slow") and p.status.has("ink_sea"), "")
	_cast("Q", c + Vector3(-5, 0, 0))
	var full = Skills.cooldown_of(p, p.skills[0])
	_ok("moyuan.R cd cut", absf(float(p.skills[0]["cd_left"]) - full * 0.5) < 0.1, "Q cd %.2f full %.1f" % [float(p.skills[0]["cd_left"]), full])
	if shots != "":
		await _wait(0.8)   # let the rim rocks rise
	await _shot("moyuan_R")
	# rim: enemy inside near the edge, shoved outward hits the ink rock wall
	p.skills[0]["cd_left"] = 0.0
	SkillExtE.log.clear()
	_place(e, c + Vector3(5.0, 0, 0))
	e.status.erase("slow")
	_cast("Q", c + Vector3(6, 0, 0))
	await _wait(0.6)
	var w = _logs("wall")
	_ok("moyuan.R rim stun", w.size() == 1 and str(w[0]["what"]) == "rim" and e.stun_left > 0.5, "logs %s at %.2f m" % [str(w), e.global_position.distance_to(c)])


func _case_moyuan_R2():
	var p = arena.player
	var c = _open_spot()
	_place(p, c)
	var e = _foe()
	_place(e, c + Vector3(3.2, 0, 0))
	p.passive_state["x_souls"] = 3
	p.skills[3]["cd_left"] = 20.0   # the normal ink sea is on cooldown: the evolved skill has its own
	_ok("moyuan.R2 ready", Skills.can_cast(p, 3) and SkillExtE.slot_view(p, 3).get("icon_suffix", "") == "2", "")
	var pv = SkillPreview.describe(p, Skills.normalize(p.skills[3]["data"]), c + Vector3(2, 0, 0))
	var pw = SkillPreview.describe(p, Skills.normalize(p.skills[1]["data"]), c + Vector3(2, 0, 0))
	var pe = SkillPreview.describe(p, Skills.normalize(p.skills[2]["data"]), c + Vector3(2, 0, 0))
	_ok("moyuan.R2 preview", str(pv["kind"]) == "circle" and absf(float(pv["radius"]) - 3.6) < 0.01 and absf(float(pw["radius"]) - 1.2) < 0.01 and float(pe["range"]) == 6.0,
		"R2 %s r %.1f / stele r %.1f / dive range %.1f" % [pv["kind"], pv["radius"], pw["radius"], pe["range"]])
	var hp0 = p.hp
	_cast("R", c + Vector3(2, 0, 0))
	await _wait(0.1)
	var g = null
	for u in arena.units:
		if u.kind == "summon" and u.summon_owner == p and u.model_key == "summon_xingtian":
			g = u
	_ok("moyuan.R2 summon", g != null and absf((hp0 - p.hp) - hp0 * 0.15) < 2.0 and SkillExtE.souls(p) == 0, "hp %.0f -> %.0f" % [hp0, p.hp])
	_ok("moyuan.R2 own cd", absf(float(p.skills[3]["cd_left"]) - 19.9) < 0.3 and float(p.skills[3].get("x_cd2", 0.0)) > 55.0, "cd %.1f cd2 %.1f" % [float(p.skills[3]["cd_left"]), float(p.skills[3].get("x_cd2", 0.0))])
	if g == null:
		return
	# free spells
	var san0 = p.sanity
	_cast("Q", c + Vector3(5, 0, 0))
	_ok("moyuan.R2 free", absf(p.sanity - san0) < 0.01 and p.status.has("free_cast"), "sanity %.1f -> %.1f" % [san0, p.sanity])
	# cc immunity
	Skills.apply_enemy_fx(e, {"stun": 1.0, "slow": {"pct": 0.5, "secs": 2.0}}, g, 1.0, {})
	_ok("moyuan.R2 cc immune", g.stun_left <= 0.0 and not g.status.has("slow"), "")
	# 15 % damage share
	var php = p.hp
	var ghp = g.hp
	p.take_damage(100.0, e, true)
	_ok("moyuan.R2 share", absf((php - p.hp) - 85.0) < 1.0 and absf((ghp - g.hp) - 15.0) < 1.0, "hero took %.1f, 刑天 took %.1f" % [php - p.hp, ghp - g.hp])
	await _shot("moyuan_R2")
	# cleave every 2 s: knock-up + true damage
	_place(e, g.global_position + Vector3(1.5, 0, 0))
	e.armor = 500.0
	var ehp = e.hp
	await _wait(4.3)
	var cl = _logs("cleave")
	var gaps = []
	for i in range(1, cl.size()):
		gaps.append(snappedf(float(cl[i]["t"]) - float(cl[i - 1]["t"]), 0.05))
	_ok("moyuan.R2 cleave", cl.size() >= 2 and gaps.size() >= 1 and absf(gaps[0] - 2.0) < 0.15 and ehp - e.hp > 120.0, "swings %d gaps %s dmg %.0f (armor 500)" % [cl.size(), str(gaps), ehp - e.hp])
	e.recalc_stats()
	await _wait(4.0)
	_ok("moyuan.R2 8 s", not Unit.valid(g) or g.dead or not (g in arena.units), "")


func _case_moyuan_S():
	var p = arena.player
	var e = _foe()
	_place(e, Vector3(3, 0, 0))
	p.on_scored_kill(e, true)
	_ok("moyuan.S takedown soul", SkillExtE.souls(p) == 1, "")
	p.passive_state["x_souls"] = 3
	SkillExtE.add_soul(p, "x")
	_ok("moyuan.S cap", SkillExtE.souls(p) == 3, "")


func _case_moyuan_N():
	var p = arena.player
	p.passive_state["x_souls"] = 2
	p.skills[3]["x_cd2"] = 33.0
	_cast("E", Vector3(1, 0, 0))
	var d = _wire_detail(p)
	p.passive_state["x_souls"] = 0
	p.skills[3]["x_cd2"] = 0.0
	SkillExtE.apply_net(p, d.get("pe", {}))
	_ok("moyuan.N souls", SkillExtE.souls(p) == 2 and absf(float(p.skills[3]["x_cd2"]) - 33.0) < 0.2 and d["st"].has("diving") and d["st"].has("shadow_step"),
		"pe=%s st=%s" % [str(d.get("pe", {})), str(d["st"].keys())])
	var info = PassiveInfo.read(p)
	_ok("moyuan.N hud", info["text"].contains("墨魂 2/3"), info["text"])


# ================================================================== 5v5 bot match

func _match():
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	cur_hero = ""
	var t0 = ["bram", "moyuan", "sikong_yao", "tindalos", "viola"]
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
	SkillExtE.debug = true
	SkillExtE.log.clear()
	var watch = {}
	for h in arena.heroes:
		if h.hero_data["id"] in ["sikong_yao", "moyuan"]:
			watch[h.hero_data["id"]] = {"h": h, "casts": [0, 0, 0, 0], "prev": [0.0, 0.0, 0.0, 0.0]}
	Engine.time_scale = 6.0
	var guard = 0
	while arena.elapsed < match_secs and arena.running and guard < 200000:
		await process_frame
		guard += 1
		for id in watch:
			var w = watch[id]
			for i in 4:
				var cd = float(w["h"].skills[i]["cd_left"]) + float(w["h"].skills[i].get("x_cd2", 0.0))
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
	print("  MATCH fusions=%d walls=%d stasis=%d blocks=%d souls=%d evolves=%d cleaves=%d steps=%d" % [_logs("fusion").size(), _logs("wall").size(), _logs("stasis").size(),
		_logs("block").size(), _logs("soul").size(), _logs("evolve").size(), _logs("cleave").size(), _logs("step").size()])
	SkillExtE.debug = false
