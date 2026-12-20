extends SceneTree
## Tower mechanics test: shots-to-kill bands for squishy / tank heroes (all rosters), the "no friendly minion in range"
## backdoor rule (hero-owned damage to towers x tower.no_minion_hero_dmg_mult) on/off, and that minion-side damage and
## tower-vs-minion damage are untouched. Headless. Exit code 1 on FAIL.
## Run:    timeout 180 $G --headless --path . --script res://tests/integration/tower_test.gd
## Table:  timeout 180 $G --headless --path . --script res://tests/integration/tower_test.gd -- --table   (markdown for docs/towers.md)

## Level -> typical match minute (what the shots table assumes; measured on AI 5v5 matches, see docs/towers.md).
const LEVEL_MIN = {1: 1.0, 6: 3.5, 11: 9.0, 15: 14.0}
const ARMOR_ITEMS = ["silver_buckler", "chain_scrap"]   # "base armor items": +27 armor, +80 hp

var fails := 0
var checks := 0
var started := false
var arena = null
var want_table := false


func _initialize():
	for a in OS.get_cmdline_user_args():
		if a == "--table":
			want_table = true


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL: ", msg)


func _item(id):
	for it in arena.items_data:
		if it["id"] == id:
			return it
	return null


func _outer_tower(team, lane = 0):
	for t in arena.towers[team]:
		if t.tier == 1 and t.get_meta("lane", -1) == lane:
			return t
	return null


## Fresh hero unit (not in the arena unit list) at `level` with optional armor items.
func _hero(data, level, items):
	var h = Unit.new()
	h.setup_hero(data, 0, false, arena)
	arena.add_child(h)
	h.level = level
	h.items.clear()
	if items:
		for id in ARMOR_ITEMS:
			h.items.append(_item(id))
	h.rebuild_item_bonus()
	h.hp = h.max_hp
	return h


## Number of tower shots (the real damage path: tower_shot_damage -> take_damage with armor) until `h` is dead.
func shots_to_kill(tower, h, minute):
	arena.elapsed = minute * 60.0
	h.hp = h.max_hp
	h.dead = false
	var n = 0
	while not h.dead and n < 60:
		n += 1
		h.take_damage(arena.tower_shot_damage(tower, h) * tower.get_damage_mult(), tower, false, true)
	return n


## Fractional shots (total hp / damage of one shot), used for the table.
func shots_exact(tower, h, minute):
	arena.elapsed = minute * 60.0
	h.hp = h.max_hp
	var before = h.hp
	h.take_damage(arena.tower_shot_damage(tower, h), tower, false, true)
	return h.max_hp / maxf(before - h.hp, 0.001)


func _run():
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start("selena")
	await process_frame
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	arena._dark_tide_next = 1.0e9
	for u in arena.units.duplicate():
		if u.kind in ["minion", "ranged_minion", "cannon", "super_minion"]:
			arena.units.erase(u)
			u.queue_free()
	var tower = _outer_tower(1)
	var tower0 = _outer_tower(0)
	_check(tower != null and tower0 != null, "outer towers exist")
	var inner = null
	var nexus = null
	for t in arena.towers[1]:
		if t.tier == 2 and t.get_meta("lane", -1) == 0:
			inner = t
		if t.tier == 3:
			nexus = t
	var roster = {}
	for h in arena.heroes_data:
		roster[h["id"]] = h

	# ------------------------------------------------------------------ (1) shots to kill
	var rows = []
	var squishy_ids = []
	var tank_ids = []
	for id in roster:
		var d = roster[id]
		if d["hp"] <= 700:
			squishy_ids.append(id)
		elif d["hp"] >= 950:
			tank_ids.append(id)
	_check(squishy_ids.size() >= 8 and tank_ids.size() >= 4, "roster has squishies (%d) and tanks (%d)" % [squishy_ids.size(), tank_ids.size()])
	for id in roster:
		var row = [id, roster[id]["role"]]
		for lv in LEVEL_MIN:
			for it in [false, true]:
				var h = _hero(roster[id], lv, it)
				var ex = shots_exact(tower, h, LEVEL_MIN[lv])
				row.append(ex)
				if not want_table:
					var n = shots_to_kill(tower, h, LEVEL_MIN[lv])
					_check(n == ceili(ex - 0.0001), "%s L%d%s: real shot loop %d == ceil(%.2f)" % [id, lv, "+" if it else "", n, ex])
					if id in squishy_ids and not it:
						_check(ex >= 3.5 and ex <= 6.0, "squishy %s L%d needs ~4 shots (%.2f)" % [id, lv, ex])
					if id in tank_ids and not it:
						_check(ex >= 6.3 and ex <= 10.0, "tank %s L%d needs ~8 shots (%.2f)" % [id, lv, ex])
					if id in tank_ids and it:
						_check(ex <= 12.5, "tank %s L%d with armor items still dies in <= 11 shots (%.2f)" % [id, lv, ex])
				h.queue_free()
		rows.append(row)
	if want_table:
		_print_table(rows)
		quit(0)
		return
	# tier / nexus scaling and damage growth over the match
	var hz = _hero(roster["aldric"], 6, false)
	arena.elapsed = 360.0
	var d_outer = arena.tower_shot_damage(tower, hz)
	var d_inner = arena.tower_shot_damage(inner, hz)
	var d_nexus = arena.tower_shot_damage(nexus, hz)
	_check(d_inner > d_outer and d_nexus > d_inner, "inner / nexus towers hit harder (%.0f < %.0f < %.0f)" % [d_outer, d_inner, d_nexus])
	arena.elapsed = 60.0
	var early = arena.tower_shot_damage(tower, hz)
	arena.elapsed = 1200.0
	var late = arena.tower_shot_damage(tower, hz)
	_check(late > early * 2.0, "tower damage grows with game time (%.0f -> %.0f)" % [early, late])
	hz.queue_free()

	# ------------------------------------------------------------------ (2) tower damage to minions unchanged
	var mn = Unit.new()
	var mst = arena.balance["minion"].duplicate()
	mn.setup_simple("minion", 0, mst, arena, Color.WHITE, Vector3(0.8, 1.0, 0.8), false)
	arena.add_child(mn)
	_check(is_equal_approx(arena.tower_shot_damage(tower, mn), float(arena.balance["tower"]["atk"])), "tower shot vs minion = tower.atk")
	var shots_m = 0
	while not mn.dead and shots_m < 20:
		shots_m += 1
		mn.take_damage(arena.tower_shot_damage(tower, mn), tower, false, true)
	_check(shots_m >= 3 and shots_m <= 5, "a minion dies in 3-5 tower shots (%d)" % shots_m)
	mn.queue_free()

	# ------------------------------------------------------------------ (3) no-minion rule
	var player = arena.player
	var base_mult = float(arena.balance["tower"]["no_minion_hero_dmg_mult"])
	_check(is_equal_approx(base_mult, 0.3), "default no_minion_hero_dmg_mult is 0.3")
	tower.armor = 0.0   # pure ratios below
	var hp0 = tower.hp
	_check(not arena.tower_has_friendly_minion(tower, 0), "no friendly minion yet")
	var lost = _hit(tower, player, 100.0)
	_check(is_equal_approx(lost, 30.0), "hero true damage with no minion x0.3 (lost %.1f)" % lost)
	# basic-attack / skill path (deal_damage) and DoT path (silent true damage)
	tower.hp = hp0
	var lost_dd = player.deal_damage(tower, 100.0, true)
	_check(is_equal_approx(lost_dd, 30.0 * player.get_damage_mult()), "deal_damage path x0.3 (%.1f)" % lost_dd)
	tower.hp = hp0
	tower.take_damage(10.0, player, true, true)
	_check(is_equal_approx(hp0 - tower.hp, 3.0), "silent DoT tick x0.3 (%.2f)" % (hp0 - tower.hp))
	tower.hp = hp0
	# a hero-owned summon counts as hero-side
	var summon = arena.spawn_summon(player, {"hp": 300, "atk": 10, "range": 2.0, "secs": 30.0}, tower.global_position + Vector3(0, 0, 12), 1.0)
	if summon == null:
		for u in arena.units:
			if u.kind == "summon":
				summon = u
	_check(summon != null, "summon spawned")
	if summon != null:
		lost = _hit(tower, summon, 100.0)
		_check(is_equal_approx(lost, 30.0), "hero summon damage x0.3 (%.1f)" % lost)
		_check(not arena.tower_has_friendly_minion(tower, 0), "a summon is not a minion for the rule")
	# enemy minion in range does not help, friendly minion out of range does not help
	var enemy_m = _minion(1, tower.global_position + Vector3(0, 0, 3))
	var far_m = _minion(0, tower.global_position + Vector3(0, 0, tower.atk_range + tower.radius + 3.0))
	_check(not arena.tower_has_friendly_minion(tower, 0), "enemy minion / far friendly minion do not count")
	_check(is_equal_approx(_hit(tower, player, 100.0), 30.0), "still x0.3 with only enemy / far minions")
	# friendly minion in range turns the rule off
	var near_m = _minion(0, tower.global_position + Vector3(0, 0, 4))
	_check(arena.tower_has_friendly_minion(tower, 0), "friendly minion in range detected")
	_check(is_equal_approx(_hit(tower, player, 100.0), 100.0), "hero damage x1 with a friendly minion in range")
	if summon != null:
		_check(is_equal_approx(_hit(tower, summon, 100.0), 100.0), "summon damage x1 with a friendly minion in range")
	# super minion also counts
	near_m.dead = true
	_check(not arena.tower_has_friendly_minion(tower, 0), "dead minion does not count")
	var sup = _minion(0, tower.global_position + Vector3(0, 0, 5), "super_minion")
	_check(arena.tower_has_friendly_minion(tower, 0), "super minion counts")
	_check(is_equal_approx(_hit(tower, player, 100.0), 100.0), "x1 with a super minion in range")
	sup.dead = true
	# minion-side attackers are never reduced (minions kill towers at normal speed)
	var m_att = _minion(0, tower.global_position + Vector3(0, 0, 40))
	m_att.dead = false
	_check(is_equal_approx(_hit(tower, m_att, 100.0), 100.0), "minion damage to a tower is not reduced even with no minion near")
	var m_dmg = m_att.atk * 100.0 / (100.0 + 25.0)
	tower.armor = 25.0
	tower.hp = hp0
	m_att.deal_damage(tower, m_att.atk)
	_check(absf((hp0 - tower.hp) - m_dmg) < 0.5, "minion basic attack vs tower armor 25 = %.1f (got %.1f)" % [m_dmg, hp0 - tower.hp])
	tower.hp = hp0
	# an AI hero of team 1 hitting a team-0 tower is judged by team 1 minions
	tower0.armor = 0.0
	var foe = arena.heroes[arena.heroes.size() - 1]
	_check(foe.team == 1, "last hero is on team 1")
	var l0 = _hit(tower0, foe, 100.0)
	_check(is_equal_approx(l0, 30.0), "team 1 hero vs team 0 tower with no team 1 minion x0.3 (%.1f)" % l0)
	var foe_m = _minion(1, tower0.global_position + Vector3(0, 0, 4))
	var l1 = _hit(tower0, foe, 100.0)
	_check(is_equal_approx(l1, 100.0), "team 1 hero: team 1 minion at the team 0 tower -> x1 (%.1f)" % l1)
	# config off
	for m in [enemy_m, foe_m, far_m, near_m, sup, m_att]:
		m.dead = true
	arena.balance["tower"]["no_minion_hero_dmg_mult"] = 1.0
	_check(is_equal_approx(_hit(tower, player, 100.0), 100.0), "config no_minion_hero_dmg_mult=1 disables the rule")
	arena.balance["tower"]["no_minion_hero_dmg_mult"] = 0.5
	_check(is_equal_approx(_hit(tower, player, 100.0), 50.0), "config value 0.5 respected")
	arena.balance["tower"]["no_minion_hero_dmg_mult"] = base_mult
	# 水晶卫塔: protected while both stand; once one falls the other takes full hero damage (v0.12.3)
	var nx = []
	for t in arena.towers[1]:
		if Arena.is_nexus_tower(t):
			nx.append(t)
	_check(nx.size() == 2, "team 1 has two 水晶卫塔 (%d)" % nx.size())
	_check(not Arena.is_nexus_tower(tower), "a lane tower is not a 水晶卫塔")
	if nx.size() == 2:
		# (the 水晶卫塔 are still untargetable behind their altars here, so the multiplier is read directly)
		_check(arena.tower_backdoor_on(nx[1]) and is_equal_approx(arena.tower_hero_dmg_mult(nx[1], player), 0.3), "both 水晶卫塔 up: still x0.3 without minions")
		arena.towers[1].erase(nx[0])   # what Arena does when a tower dies
		nx[0].dead = true
		_check(not arena.tower_backdoor_on(nx[1]) and is_equal_approx(arena.tower_hero_dmg_mult(nx[1], player), 1.0), "partner down: second 水晶卫塔 takes x1 without minions")
		_check(preload("res://src/ai/push_ai.gd").minions_at(arena, nx[1], 0), "AI treats the second 水晶卫塔 as open")
		_check(is_equal_approx(_hit(tower, player, 100.0), 30.0), "lane towers keep the rule")
		arena.balance["nexus_tower"]["partner_down_no_backdoor"] = false
		_check(is_equal_approx(arena.tower_hero_dmg_mult(nx[1], player), 0.3), "config partner_down_no_backdoor=false keeps the old rule")
		arena.balance["nexus_tower"]["partner_down_no_backdoor"] = true
		nx[0].dead = false
		arena.towers[1].append(nx[0])
	# non-tower targets are never reduced
	var dummy = _minion(1, tower.global_position + Vector3(30, 0, 30))
	dummy.armor = 0.0
	var before = dummy.hp
	dummy.take_damage(50.0, player, true, true)
	_check(is_equal_approx(before - dummy.hp, 50.0), "heroes deal full damage to non-tower units")

	# ------------------------------------------------------------------ (4) viewer hint / ward flag (TowerRings)
	arena.tower_rings._ward_t = 0.0
	var vp = arena.camera_target()
	vp.global_position = tower.global_position + Vector3(0, 0, 8)
	player.attack_target = tower
	for i in 3:
		await process_frame
	_check(tower.ward, "enemy tower is flagged 'ward' for the viewer when no friendly minion is near")
	_check(_has_hint(), "attacking a ward tower pops a hint label")
	var m2 = _minion(0, tower.global_position + Vector3(0, 0, 3))
	arena.tower_rings._ward_t = 0.0
	for i in 3:
		await process_frame
	_check(not tower.ward, "ward flag clears once a friendly minion arrives")
	m2.dead = true

	print("tower_test: ", checks, " checks, ", fails, " failed")
	quit(1 if fails > 0 else 0)


func _has_hint() -> bool:
	for c in arena.get_children():
		if c is Label3D and str(c.text).begins_with("护盾"):
			return true
	return false


## True damage `amount` from `src` to `t`; returns the hp it lost (t.hp is restored afterwards).
func _hit(t, src, amount):
	var before = t.hp
	t.take_damage(amount, src, true, true)
	var lost = before - t.hp
	t.hp = before
	return lost


func _minion(team, pos, kind = "minion"):
	var u = Unit.new()
	var st = arena.balance[kind].duplicate()
	u.setup_simple(kind, team, st, arena, Color.WHITE, Vector3(0.8, 1.0, 0.8), false)
	u.position = pos
	arena._add_unit(u)
	return u


func _print_table(rows):
	var lv_list = LEVEL_MIN.keys()
	var head = "| hero | role |"
	var sep = "|---|---|"
	for lv in lv_list:
		head += " L%d | L%d+armor |" % [lv, lv]
		sep += "---:|---:|"
	print(head)
	print(sep)
	for r in rows:
		var line = "| %s | %s |" % [r[0], r[1]]
		for i in range(2, r.size()):
			line += " %.1f |" % r[i]
		print(line)
