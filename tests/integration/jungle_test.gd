extends SceneTree
## Jungle rule test (docs/jungle.md): heroes without 猎杀 deal x0.7 to camps and x0.6 to the two abyss bosses (魔王 / 深渊巨兽),
## heroes with it deal normal damage, the bosses deal x1.4, other targets are untouched. Headless. Exit code 1 on FAIL.
## Run: timeout 120 $G --headless --path . --script res://tests/integration/jungle_test.gd

var fails := 0
var checks := 0
var started := false
var arena = null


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


func _neutral(kind, key = null):
	var u = Unit.new()
	var st = arena.balance[key if key != null else kind].duplicate()
	u.setup_simple(kind, -1, st, arena, Color.WHITE, Vector3(1.2, 1.2, 1.2), false)
	u.armor = 0.0
	u.max_hp = 1.0e6
	u.hp = u.max_hp
	arena._add_unit(u)
	return u


func _lost(target, source, amount, true_dmg = true):
	var before = target.hp
	target.take_damage(amount, source, true_dmg, true)
	var l = before - target.hp
	target.hp = before
	return l


func _run():
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start("selena")
	await process_frame
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	var j = arena.balance["jungle"]
	_check(is_equal_approx(float(j["camp_dmg_mult_no_smite"]), 0.7), "camp mult 0.7")
	_check(is_equal_approx(float(j["boss_dmg_taken_mult_no_smite"]), 0.6), "boss taken mult 0.6")
	_check(is_equal_approx(float(j["boss_dmg_dealt_mult"]), 1.4), "boss dealt mult 1.4")

	var hero = arena.player
	hero.spells = [{"id": "flash", "cd_left": 0.0}, {"id": "heal", "cd_left": 0.0}]
	_check(not Arena.has_smite(hero), "hero without smite detected")
	var camp = _neutral("camp")
	var buff = _neutral("camp", "camp_buff")
	var beast = _neutral("beast")
	var boss = _neutral("boss")

	hero.global_position = Vector3(1, 0, 0)   # inside boss reach for the damage-multiplier checks
	# --- no smite
	_check(is_equal_approx(_lost(camp, hero, 100.0), 70.0), "no smite: camp x0.7")
	_check(is_equal_approx(_lost(buff, hero, 100.0), 70.0), "no smite: buff camp x0.7")
	_check(is_equal_approx(_lost(beast, hero, 100.0), 60.0), "no smite: beast x0.6")
	_check(is_equal_approx(_lost(boss, hero, 100.0), 60.0), "no smite: boss x0.6")
	var dd = hero.deal_damage(camp, 100.0, true)
	_check(is_equal_approx(dd, 70.0 * hero.get_damage_mult()), "no smite: deal_damage path x0.7 (%.1f)" % dd)
	camp.hp = camp.max_hp
	_check(is_equal_approx(_lost(camp, hero, 100.0, false), 70.0), "no smite: physical damage (armor 0) x0.7")
	# summons count as their owner
	var summon = arena.spawn_summon(hero, {"hp": 300, "atk": 10, "range": 2.0, "secs": 30.0}, camp.global_position + Vector3(0, 0, 8), 1.0)
	if summon == null:
		for u in arena.units:
			if u.kind == "summon":
				summon = u
	_check(summon != null, "summon spawned")
	if summon != null:
		_check(is_equal_approx(_lost(camp, summon, 100.0), 70.0), "no smite: summon of the hero x0.7")
		_check(is_equal_approx(_lost(boss, summon, 100.0), 60.0), "no smite: summon vs boss x0.6")

	# --- with smite
	hero.spells = [{"id": "flash", "cd_left": 0.0}, {"id": "smite", "cd_left": 0.0}]
	_check(Arena.has_smite(hero), "hero with smite detected")
	for t in [camp, buff, beast, boss]:
		_check(is_equal_approx(_lost(t, hero, 100.0), 100.0), "smite: %s x1" % t.kind)
	if summon != null:
		_check(is_equal_approx(_lost(camp, summon, 100.0), 100.0), "smite: summon x1")

	# --- other sources / targets untouched
	hero.spells = [{"id": "flash", "cd_left": 0.0}, {"id": "heal", "cd_left": 0.0}]
	var other = null
	for u in arena.units:
		if u.kind == "hero" and u != hero and u.team != hero.team:
			other = u
	_check(other != null, "enemy hero exists")
	if other != null:
		other.armor = 0.0
		_check(is_equal_approx(_lost(other, hero, 100.0), 100.0), "no smite: hero vs hero untouched")
	var mn = Unit.new()
	mn.setup_simple("minion", 1, arena.balance["minion"].duplicate(), arena, Color.WHITE, Vector3(0.8, 1.0, 0.8), false)
	arena._add_unit(mn)
	mn.max_hp = 1.0e6
	mn.hp = mn.max_hp
	_check(is_equal_approx(_lost(mn, hero, 100.0), 100.0), "no smite: hero vs minion untouched")
	_check(is_equal_approx(_lost(camp, mn, 100.0), 100.0), "minion vs camp untouched")
	_check(is_equal_approx(_lost(camp, null, 100.0), 100.0), "sourceless damage vs camp untouched")

	# --- bosses deal x1.4
	var victim = other if other != null else mn
	victim.armor = 0.0
	victim.max_hp = 1.0e6
	victim.hp = victim.max_hp
	for b in [boss, beast]:
		var base = Unit.new()
		base.setup_simple("camp", -1, arena.balance["camp"].duplicate(), arena, Color.WHITE, Vector3(1, 1, 1), false)
		arena._add_unit(base)
		var m0 = base.get_damage_mult()
		var ref = base.deal_damage(victim, 100.0, true)
		victim.hp = victim.max_hp
		var got = b.deal_damage(victim, 100.0, true)
		victim.hp = victim.max_hp
		_check(is_equal_approx(got / b.get_damage_mult(), 140.0), "%s deals x1.4 (%.1f, ref %.1f)" % [b.kind, got, ref])
		_check(is_equal_approx(ref / m0, 100.0), "camp deals x1 (%.1f)" % ref)
	# --- boss reach gate: hero must be within atk_range + radius + boss_reach_margin
	hero.spells = [{"id": "flash", "cd_left": 0.0}, {"id": "smite", "cd_left": 0.0}]   # smite: isolate the reach rule
	var margin = float(j["boss_reach_margin"])
	_check(is_equal_approx(margin, 1.5), "reach margin 1.5")
	boss.global_position = Vector3(0, 0, 0)
	beast.global_position = Vector3(40, 0, 40)
	var edge = boss.atk_range + boss.radius + margin
	hero.global_position = Vector3(edge - 0.2, 0, 0)
	_check(is_equal_approx(_lost(boss, hero, 100.0), 100.0), "inside reach (edge - 0.2) = normal damage")
	hero.global_position = Vector3(edge + 0.3, 0, 0)
	_check(_lost(boss, hero, 100.0) == 0.0, "outside reach (edge + 0.3) = 0 damage")
	_check(boss.last_attacker == hero, "blocked hit still aggroes the boss")
	_check(hero.get_meta("reach_hint_t", -100.0) >= 0.0, "blocked hit raised the hint")
	var gd = hero.deal_damage(boss, 100.0, false, "magic", true)
	_check(gd == 0.0, "skill/basic path from outside = 0")
	# projectile / zone / dot style sources resolve to the owner's position; summon owned by hero far away
	if summon != null:
		summon.global_position = boss.global_position + Vector3(1.0, 0, 0)   # summon is close, owner is far: still blocked
		_check(_lost(boss, summon, 100.0) == 0.0, "summon next to the boss but owner outside = 0")
	hero.global_position = Vector3(2.0, 0, 0)
	if summon != null:
		summon.global_position = Vector3(30, 0, 0)
		_check(is_equal_approx(_lost(boss, summon, 100.0), 100.0), "owner inside reach: summon hit counts")
	# smite is exempt (6 m range)
	hero.global_position = Vector3(5.5, 0, 0)
	arena.reach_exempt = true
	_check(is_equal_approx(_lost(boss, hero, 100.0), 100.0), "reach_exempt (smite) bypasses the gate")
	arena.reach_exempt = false
	# beast uses the same rule; other targets and non-hero sources unaffected
	hero.global_position = beast.global_position + Vector3(beast.atk_range + beast.radius + margin + 0.4, 0, 0)
	_check(_lost(beast, hero, 100.0) == 0.0, "beast: outside reach = 0")
	_check(is_equal_approx(_lost(beast, null, 100.0), 100.0), "sourceless damage to the boss unaffected")
	_check(is_equal_approx(_lost(camp, hero, 100.0), 100.0), "camp has no reach gate")
	hero.global_position = Vector3(80, 0, 0)
	if other != null:
		_check(is_equal_approx(_lost(other, hero, 100.0), 100.0), "heroes have no reach gate")
	# the boss itself still hits back x1.4 (no effect from the gate)
	# --- kill heal: killer alone heals 25 % (camp) / 10 % (buff camp, beast) / 0 (boss) of MAX hp
	_check(is_equal_approx(float(j["kill_heal_pct_camp"]), 0.25) and is_equal_approx(float(j["kill_heal_pct_buff"]), 0.10), "kill heal pcts")
	hero.dead = false
	hero.hp = hero.max_hp * 0.2
	var h0 = hero.hp
	var bc = _neutral("camp", "camp_buff")
	bc.buff_kind = "fury"
	arena._jungle_kill_heal(camp, hero)
	_check(is_equal_approx(hero.hp - h0, hero.max_hp * 0.25), "camp kill heals 25%% max (%.0f)" % (hero.hp - h0))
	hero.hp = h0
	arena._jungle_kill_heal(bc, hero)
	_check(is_equal_approx(hero.hp - h0, hero.max_hp * 0.10), "buff camp kill heals 10%%")
	hero.hp = h0
	arena._jungle_kill_heal(beast, hero)
	_check(is_equal_approx(hero.hp - h0, hero.max_hp * 0.10), "beast kill heals 10%%")
	hero.hp = h0
	arena._jungle_kill_heal(boss, hero)
	_check(is_equal_approx(hero.hp, h0), "boss kill heals nothing")
	arena._jungle_kill_heal(mn, hero)
	_check(is_equal_approx(hero.hp, h0), "minion kill heals nothing")
	hero.hp = hero.max_hp * 0.95
	arena._jungle_kill_heal(camp, hero)
	_check(is_equal_approx(hero.hp, hero.max_hp), "no heal over max hp")
	hero.hp = h0
	hero.dead = true
	arena._jungle_kill_heal(camp, hero)
	_check(is_equal_approx(hero.hp, h0), "dead killer no heal")
	hero.dead = false
	arena._jungle_kill_heal(camp, null)
	# real kill path: lethal hit by the hero's summon credits the owner; teammates do not heal
	var kcamp = _neutral("camp")
	kcamp.hp = 5.0
	hero.hp = h0
	var ally = null
	for u in arena.units:
		if u.kind == "hero" and u != hero and u.team == hero.team:
			ally = u
	var a_hp = 0.0
	if ally != null:
		ally.hp = ally.max_hp * 0.3
		a_hp = ally.hp
	var src = summon if summon != null else hero
	kcamp.take_damage(500.0, src, true, true)
	_check(kcamp.dead, "camp died")
	_check(is_equal_approx(hero.hp - h0, hero.max_hp * 0.25), "summon kill credits the owner heal (%.0f)" % (hero.hp - h0))
	if ally != null:
		_check(is_equal_approx(ally.hp, a_hp), "teammate (assist) does not heal")
	_assist_tests(hero, ally)
	print("jungle_test: %d checks, %d fails" % [checks, fails])
	quit(1 if fails > 0 else 0)


## Early-game jungle assist (docs/jungle.md `jungle.assist`): helper kills transfer rewards to the jungler.
func _set_role(h, role):
	h.set_meta("ai_role", role)
	h.brain["role"] = role


func _assist_kill(jg, helper, killer, jg_hit, jg_dist, buff = false):
	var camp = _neutral("camp", "camp_buff" if buff else "camp")
	if buff:
		camp.buff_kind = "fury"
	camp.global_position = Vector3(40, 0, 40)
	camp.max_hp = 700.0
	camp.hp = 700.0
	jg.global_position = camp.global_position + Vector3(jg_dist, 0, 0)
	helper.global_position = camp.global_position + Vector3(3, 0, 0)
	if jg_hit:
		camp.take_damage(1.0, jg, true, true)
	camp.take_damage(1.0, helper, true, true)
	camp.hp = 5.0
	for h in [jg, helper]:
		h.xp = 0.0   # no level-ups between kills (they would change max hp)
	jg.hp = jg.max_hp * 0.2
	helper.hp = helper.max_hp * 0.2
	var r = {"jg_gold": jg.gold, "h_gold": helper.gold, "jg_xp": jg.xp, "h_xp": helper.xp, "jg_hp": jg.hp, "h_hp": helper.hp,
		"jg_mon": jg.stats["monsters"], "gold_r": camp.reward_gold, "xp_r": camp.reward_xp}
	jg.clear_status(["fury"])
	helper.clear_status(["fury"])
	camp.take_damage(500.0, killer, true, true)
	r["jg_gold"] = jg.gold - r["jg_gold"]
	r["h_gold"] = helper.gold - r["h_gold"]
	r["jg_xp"] = jg.xp - r["jg_xp"]
	r["h_xp"] = helper.xp - r["h_xp"]
	r["jg_heal"] = jg.hp - r["jg_hp"]
	r["h_heal"] = helper.hp - r["h_hp"]
	r["jg_buff"] = jg.has_status("fury")
	r["h_buff"] = helper.has_status("fury")
	r["jg_mon_d"] = jg.stats["monsters"] - r["jg_mon"]
	return r


func _assist_tests(hero, ally):
	var a = arena.balance["jungle"]["assist"]
	_check(is_equal_approx(float(a["early_secs"]), 120.0) and float(a["range"]) >= 10.0, "assist config present")
	if ally == null:
		_check(false, "need an ally hero for assist tests")
		return
	for h in arena.heroes:
		h.level = 1
		h.dead = false
		h.max_hp = 1000.0
	_set_role(hero, "jungle")
	_set_role(ally, "support")
	var smite = [{"id": "flash", "cd_left": 0.0}, {"id": "smite", "cd_left": 0.0}]
	var plain = [{"id": "flash", "cd_left": 0.0}, {"id": "heal", "cd_left": 0.0}]
	hero.spells = smite
	for helper_smite in [false, true]:
		ally.spells = smite if helper_smite else plain
		var tag = "helper %s smite" % ("with" if helper_smite else "without")
		arena.elapsed = 60.0
		_check(Arena.is_jungler(hero) and not Arena.is_jungler(ally), "jungler detection (%s)" % tag)
		# helper last-hit before 2:00: everything goes to the jungler
		var r = _assist_kill(hero, ally, ally, true, 6.0)
		_check(is_equal_approx(r["jg_gold"], r["gold_r"]), "early helper last-hit: jungler gets full gold (%s, %.1f/%.1f)" % [tag, r["jg_gold"], r["gold_r"]])
		_check(is_equal_approx(r["jg_xp"], r["xp_r"]), "early helper last-hit: jungler gets full xp (%s)" % tag)
		_check(is_equal_approx(r["jg_heal"], hero.max_hp * 0.25), "early helper last-hit: kill-heal to jungler (%s)" % tag)
		_check(r["jg_mon_d"] == 1, "early helper last-hit: monster count to jungler")
		_check(is_equal_approx(r["h_gold"], r["gold_r"] * float(a["helper_gold_pct"])), "helper gold bonus 15%% (%s, %.1f)" % [tag, r["h_gold"]])
		_check(is_equal_approx(r["h_xp"], r["xp_r"] * float(a["helper_xp_pct"])), "helper xp bonus 15%% (%s)" % tag)
		_check(is_equal_approx(r["h_heal"], 0.0), "helper gets no kill-heal (%s)" % tag)
		# buff camp: buff to the jungler only
		var rb = _assist_kill(hero, ally, ally, true, 6.0, true)
		_check(rb["jg_buff"] and not rb["h_buff"], "buff camp: buff goes to the jungler, not the helper (%s)" % tag)
		_check(is_equal_approx(rb["jg_heal"], hero.max_hp * 0.10), "buff camp: 10%% heal to the jungler (%s %.1f vs %.1f)" % [tag, rb["jg_heal"], hero.max_hp * 0.10])
		# jungler last-hit with a helper present: jungler keeps everything, helper only the small bonus
		var rj = _assist_kill(hero, ally, hero, true, 6.0)
		_check(is_equal_approx(rj["jg_xp"], rj["xp_r"]) and is_equal_approx(rj["h_xp"], rj["xp_r"] * 0.15), "jungler last-hit: no xp split (%s)" % tag)
		# jungler out of range (> 12 m) or did not hit the camp: normal rules (helper keeps all)
		var rf = _assist_kill(hero, ally, ally, true, 20.0)
		_check(is_equal_approx(rf["h_gold"], rf["gold_r"]) and rf["jg_gold"] == 0.0 and rf["jg_heal"] == 0.0, "jungler far away: normal rules (%s)" % tag)
		var rn = _assist_kill(hero, ally, ally, false, 6.0)
		_check(is_equal_approx(rn["h_gold"], rn["gold_r"]) and rn["jg_gold"] == 0.0 and not rn["jg_buff"], "jungler never hit the camp: normal rules (%s)" % tag)
		_check(is_equal_approx(rn["h_heal"], ally.max_hp * 0.25), "normal rules: helper heals (%s)" % tag)
		# after 2:00: normal
		arena.elapsed = 125.0
		var rl = _assist_kill(hero, ally, ally, true, 6.0, true)
		_check(is_equal_approx(rl["h_gold"], rl["gold_r"]) and rl["h_buff"] and not rl["jg_buff"] and rl["jg_gold"] == 0.0, "after 2:00 the last hitter gets everything (%s)" % tag)
	# a jungler without smite is not a jungler: normal rules
	arena.elapsed = 60.0
	hero.spells = plain
	ally.spells = plain
	var rs = _assist_kill(hero, ally, ally, true, 6.0)
	_check(not Arena.is_jungler(hero) and is_equal_approx(rs["h_gold"], rs["gold_r"]) and rs["jg_gold"] == 0.0, "jungle-lane hero without smite is no jungler: normal rules")
	# camp kill log
	_check(arena.camp_log.size() >= 1, "camp kill log filled")
	# hint throttle (human helper)
	hero.spells = smite
	ally.is_player = true
	ally.set_meta("assist_hint_t", -100.0)
	var camp = _neutral("camp")
	camp.global_position = Vector3(40, 0, 40)
	hero.global_position = camp.global_position + Vector3(5, 0, 0)
	ally.global_position = camp.global_position + Vector3(3, 0, 0)
	camp.take_damage(1.0, hero, true, true)
	var before = float(ally.get_meta("assist_hint_t"))
	camp.take_damage(1.0, ally, true, true)
	var t1 = float(ally.get_meta("assist_hint_t"))
	_check(t1 > before, "human helper gets the assist hint")
	arena.elapsed += 1.0
	camp.take_damage(1.0, ally, true, true)
	_check(is_equal_approx(float(ally.get_meta("assist_hint_t")), t1), "assist hint throttled")
	ally.is_player = false
