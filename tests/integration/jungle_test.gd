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
	print("jungle_test: %d checks, %d fails" % [checks, fails])
	quit(1 if fails > 0 else 0)
