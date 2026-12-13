extends SceneTree
## Item engine test (v0.7, docs/items.md "道具特效", src/gameplay/item_passives.gd). Headless, deterministic.
##  * item stats are flat: a level-10 hero gets exactly the item's hp / atk on top of its level-scaled base
##  * passives: collect() de-duplicates by passive id; on_hit wound / pct_hp (capped vs monsters, skipped vs towers),
##    nth-hit proc, on_spell slow (+cooldown), shield_break vs shields, giant_slayer scaling, cc_ward blocks one stun and
##    recharges, on_cc cleanse, low_hp shield with cooldown, on_takedown haste, aura statuses on allies / enemies
##  * every catalog passive runs its hooks once without a script error
## Run: timeout 120 $G --headless --path . --script res://tests/integration/item_passive_test.gd   (exit 1 on FAIL)

var arena = null
var fails := 0
var checks := 0
var started := false
var errors := 0


class ErrLogger extends Logger:
	var count := 0
	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify, error_type, _backtraces):
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			count += 1


var logger = null


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		print("  FAIL ", msg)


func _initialize() -> void:
	logger = ErrLogger.new()
	OS.add_logger(logger)


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _item(id: String) -> Dictionary:
	for it in arena.items_data:
		if it["id"] == id:
			return it
	return {}


func _hdata(id: String) -> Dictionary:
	for h in arena.heroes_data:
		if h["id"] == id:
			return h
	return {}


## Fresh hero (not in arena.units) at `pos` with `item_ids`.
func _hero(id: String, team: int, pos: Vector3, item_ids: Array = [], level: int = 1):
	var h = Unit.new()
	h.setup_hero(_hdata(id), team, false, arena)
	arena.add_child(h)
	h.global_position = pos
	h.level = level
	h.items.clear()
	for iid in item_ids:
		h.items.append(_item(iid))
	h.rebuild_item_bonus()
	h.hp = h.max_hp
	return h


func _run() -> void:
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start("selena")
	await process_frame
	arena.running = false   # no AI / waves: hooks are driven by hand
	var p0 := Vector3(-20, 0, 40)

	# ---- flat item stats
	var a = _hero("selena", 0, p0, [], 10)
	var base_hp: float = a.max_hp
	var base_atk: float = a.atk
	a.items.append(_item("stone_heart"))
	a.items.append(_item("reaper_scythe"))
	a.rebuild_item_bonus()
	_check(is_equal_approx(a.max_hp - base_hp, float(_item("stone_heart")["hp"])), "item hp is flat at level 10 (+%.0f)" % (a.max_hp - base_hp))
	_check(is_equal_approx(a.atk - base_atk, float(_item("reaper_scythe")["atk"])), "item atk is flat at level 10 (+%.0f)" % (a.atk - base_atk))

	# ---- collect de-duplicates by passive id
	var dup = ItemPassives.collect([_item("thorn_hook"), _item("grief_harpoon"), _item("tomb_saw")])
	_check(dup.size() == 2, "same passive id (grievous) counted once (%d)" % dup.size())

	# ---- on_hit wound + pct_hp
	var att = _hero("harold", 0, p0, ["grief_harpoon", "tomb_saw"], 6)
	var tgt = _hero("bram", 1, p0 + Vector3(3, 0, 0), [], 6)
	var hp0: float = tgt.hp
	ItemPassives.on_attack(att, tgt)
	_check(tgt.has_status("wound") and absf(float(tgt.status["wound"]["pct"]) - 0.5) < 0.001, "on_hit applies 50% wound")
	var lost: float = hp0 - tgt.hp
	_check(lost > 0.0, "tomb_saw pct-hp proc deals damage (%.1f)" % lost)
	var cmp = _hero("bram", 1, p0 + Vector3(0, 0, 3), [], 6)
	cmp.max_hp += 2000.0
	cmp.hp = cmp.max_hp
	var hp1: float = cmp.hp
	ItemPassives.on_attack(att, cmp)
	_check(hp1 - cmp.hp > lost * 1.5, "pct-hp proc grows with target max hp (%.1f vs %.1f)" % [hp1 - cmp.hp, lost])
	tgt.hp = tgt.max_hp * 0.5
	var healed_before: float = tgt.hp
	tgt.heal(100.0)
	_check(absf((tgt.hp - healed_before) - 50.0) < 0.5, "wounded target heals 50%% (%.1f)" % (tgt.hp - healed_before))

	# pct_hp capped vs monsters, never vs towers
	var camp = Unit.new()
	camp.setup_simple("camp", -1, {"hp": 5000, "armor": 0}, arena, Color.WHITE, Vector3.ONE, false)
	arena.add_child(camp)
	camp.global_position = p0 + Vector3(0, 0, -3)
	var plain = _hero("harold", 0, p0, ["grief_harpoon"], 6)
	var c0: float = camp.hp
	ItemPassives.on_attack(att, camp)
	var with_saw: float = c0 - camp.hp
	_check(with_saw <= 50.0 * att.get_damage_mult() + 0.5, "pct-hp proc vs monster capped at 50 (%.1f)" % with_saw)
	var tower = null
	for t in arena.towers[1]:
		if t.tier == 1:
			tower = t
			break
	var th0: float = tower.hp
	ItemPassives._proc(att, {"id": "x", "pct_hp": 0.035}, tower)
	_check(is_equal_approx(th0, tower.hp), "pct-hp proc ignores towers")
	plain.queue_free()

	# ---- nth-hit proc
	var rep = _hero("jasper", 0, p0, ["tide_repeater"], 6)
	var dummy = _hero("bram", 1, p0 + Vector3(2, 0, 2), [], 6)
	var seq: Array = []
	for i in 6:
		var b: float = dummy.hp
		ItemPassives.on_attack(rep, dummy)
		seq.append(b - dummy.hp > 0.0)
	_check(seq == [false, false, true, false, false, true], "tide_repeater procs on every 3rd hit: %s" % str(seq))

	# ---- on_spell slow + cooldown (rimetide has no cd, soulbind has cd 6)
	var mage = _hero("nyx", 0, p0, ["rimetide_scepter", "soulbind_chain"], 6)
	var vic = _hero("lila", 1, p0 + Vector3(4, 0, 0), [], 6)
	mage.deal_damage(vic, 50.0, false, "magic", true)
	_check(vic.has_status("slow") and vic.has_status("vulnerable"), "on_spell: slow + vulnerable on skill hit")
	_check(ItemPassives.cooldown_left(mage, "soulbind") > 5.0, "soulbind on cooldown after proc")
	vic.status.erase("vulnerable")
	mage.deal_damage(vic, 50.0, false, "magic", true)
	_check(not vic.has_status("vulnerable"), "soulbind does not proc during its cooldown")
	ItemPassives.tick(mage, 7.0)
	mage.deal_damage(vic, 50.0, false, "magic", true)
	_check(vic.has_status("vulnerable"), "soulbind procs again after its cooldown")
	mage.deal_damage(vic, 50.0, false, "magic", false)

	# ---- shield_break
	var sh = _hero("lila", 1, p0 + Vector3(0, 0, 6), [], 6)
	sh.shield = 300.0
	var brk = _hero("harold", 0, p0, ["ward_piercer"], 6)
	sh.take_damage(100.0, brk, true, true)
	_check(absf(sh.shield - 125.0) < 0.5 and is_equal_approx(sh.hp, sh.max_hp), "shield_break: 100 true damage removes 175 shield (%.1f left)" % sh.shield)
	sh.take_damage(300.0, brk, true, true)
	_check(sh.shield <= 0.001 and absf((sh.max_hp - sh.hp) - (300.0 - 125.0 / 1.75)) < 0.5, "shield_break: overflow hits hp at the normal rate (%.1f)" % (sh.max_hp - sh.hp))

	# ---- giant_slayer
	var gk = _hero("lucan", 0, p0, ["giant_killer"], 6)
	var small = _hero("harold", 1, p0, [], 6)   # 540 base hp < lucan 560
	var big = _hero("bram", 1, p0, ["stone_heart", "unsinking_anchor"], 6)
	_check(is_equal_approx(ItemPassives.damage_mult(gk, small), 1.0), "giant_slayer: no bonus vs smaller target")
	var gm: float = ItemPassives.damage_mult(gk, big)
	_check(gm > 1.2 and gm <= 1.25 + 0.0001, "giant_slayer: bonus vs a much bigger target (x%.3f)" % gm)

	# ---- cc_ward: blocks one stun, recharges
	var ward = _hero("bram", 0, p0, ["chainbreak_charm"], 6)
	var src = _hero("nyx", 1, p0 + Vector3(2, 0, 0), [], 6)
	Skills.apply_enemy_fx(src, {"stun": 1.0}, ward, 1.0)
	_check(ward.stun_left <= 0.0, "cc_ward blocks the first stun")
	Skills.apply_enemy_fx(src, {"stun": 1.0}, ward, 1.0)
	_check(ward.stun_left > 0.0, "second stun lands while the ward recharges")
	ward.stun_left = 0.0
	Skills.apply_enemy_fx(src, {"slow": {"pct": 0.3, "secs": 1.0}}, ward, 1.0)
	_check(ward.has_status("slow"), "cc_ward ignores plain slows")
	ItemPassives.tick(ward, 41.0)
	Skills.apply_enemy_fx(src, {"root": 1.0}, ward, 1.0)
	_check(not ward.has_status("root"), "cc_ward recharged after its cooldown")

	# ---- on_cc cleanse (quicksilver)
	var qs = _hero("harold", 0, p0, ["quicksilver_relic"], 6)
	qs.stun_left = 1.5
	ItemPassives.tick(qs, 0.1)
	_check(qs.stun_left <= 0.0 and qs.has_status("haste"), "quicksilver cleanses a stun and hastes")
	qs.stun_left = 1.5
	ItemPassives.tick(qs, 0.1)
	_check(qs.stun_left > 0.0, "quicksilver on cooldown")

	# ---- low_hp shield (unsinking anchor)
	var tank = _hero("bram", 0, p0, ["unsinking_anchor"], 6)
	tank.hp = tank.max_hp * 0.2
	ItemPassives.tick(tank, 0.1)
	_check(tank.shield >= 399.0 and tank.has_status("reduce"), "low_hp: unsinking anchor shields (%.0f)" % tank.shield)
	tank.shield = 0.0
	ItemPassives.tick(tank, 0.1)
	_check(tank.shield == 0.0, "low_hp: respects its cooldown")

	# ---- on_takedown
	var sf = _hero("sevrin", 0, p0, ["shadow_fang"], 6)
	sf.skills[0]["cd_left"] = 6.0
	sf.on_scored_kill(_hero("lila", 1, p0, [], 6))
	_check(sf.has_status("haste") and sf.has_status("stealth") and sf.skills[0]["cd_left"] <= 2.01, "on_takedown: shadow fang haste + stealth + cd refund")

	# ---- aura
	var sup = _hero("viola", 0, p0 + Vector3(30, 0, 0), ["lamp_chime"], 6)
	var ally = _hero("harold", 0, p0 + Vector3(33, 0, 0), [], 6)
	var far = _hero("harold", 0, p0 + Vector3(45, 0, 0), [], 6)
	arena.heroes.append(sup)
	arena.heroes.append(ally)
	arena.heroes.append(far)
	ItemPassives.tick(sup, 0.6)
	_check(ally.has_status("reduce") and sup.has_status("reduce") and not far.has_status("reduce"), "aura: allies in range get damage reduction")
	var bw = _hero("bram", 0, p0 + Vector3(30, 0, 3), ["bulwark_of_deep"], 6)
	var foe = _hero("lila", 1, p0 + Vector3(32, 0, 3), [], 6)
	arena.heroes.append(bw)
	arena.heroes.append(foe)
	ItemPassives.tick(bw, 0.6)
	_check(foe.has_status("weaken") and not ally.has_status("weaken"), "aura: enemies in range are weakened")
	for u in [sup, ally, far, bw, foe]:
		arena.heroes.erase(u)

	# ---- every catalog passive runs its hooks
	var pa = _hero("harold", 0, p0, [], 8)
	var pb = _hero("bram", 1, p0 + Vector3(2, 0, 0), [], 8)
	var n_pass := 0
	for it in arena.items_data:
		if not it.has("passive"):
			continue
		n_pass += 1
		pa.items = [it]
		pa.rebuild_item_bonus()
		pa.hp = pa.max_hp * 0.2
		pa.stun_left = 1.0
		pb.dead = false
		pb.hp = pb.max_hp
		pb.shield = 100.0
		ItemPassives.on_attack(pa, pb)
		pa.deal_damage(pb, 30.0, false, "magic", true)
		ItemPassives.on_takedown(pa, pb)
		ItemPassives.tick(pa, 0.6)
		pb.take_damage(20.0, pa, false, true)
		Skills.apply_enemy_fx(pb, {"stun": 0.5}, pa, 1.0)
		pa.stun_left = 0.0
	_check(n_pass >= 20, "catalog passives exercised (%d)" % n_pass)
	_check(logger.count == 0, "no script errors logged (%d)" % logger.count)

	print("item_passive_test: %d checks, %d FAIL" % [checks, fails])
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)
