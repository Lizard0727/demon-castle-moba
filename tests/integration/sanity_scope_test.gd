extends SceneTree
## Sanity scope test (v0.12.1): only heroes whose kit uses sanity (a skill costs sanity, or the passive scales with the
## hero's own sanity; MetaData.hero_uses_sanity) can lose sanity, go mad (发狂) or frenzy. Heroes without sanity keep a
## full gauge whatever drains them, and the HUD hides their sanity gauge / overhead strip. Headless, exit 1 on FAIL.
##  1. classification of every hero matches the pinned list (docs: 魔王城维护/v0.12.1/理智英雄清单.md)
##  2. every hero, driven by hand: enemy sanity fx (150), direct change_sanity, 60 s of jungle dark + Dark Tide drain.
##     non-sanity heroes: never mad, never frenzied, sanity stays at the cap; sanity heroes: go mad as before
##  3. real match time (Engine.time_scale 3): a mixed line-up parked in the dark under Dark Tide with an enemy 妮可丝
##     aura on them and a sanity wipe every 2 s; non-sanity heroes never mad and never die, sanity heroes go mad
##  4. HUD: sanity gauge hidden for a non-sanity player, shown for a sanity one; overhead strip flag; net snapshot
## Run: timeout 200 $G --headless --path . --script res://tests/integration/sanity_scope_test.gd

const SANITY_HEROES = ["selena", "lila", "mara", "thorne", "jasper", "ezra", "gregor", "isabeau", "mirel", "lucan", "maelis",
	"brannoch", "hollis", "sevrin", "morwen", "tamsin", "sikong_yao", "moyuan"]
const LINEUP = [["gideon", 0], ["bram", 0], ["tindalos", 0], ["selena", 0], ["lila", 0],
	["nyx", 1], ["hastur", 1], ["jin", 1], ["dagon", 1], ["mara", 1]]

var arena = null
var fails := 0
var checks := 0
var started := false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		print("  FAIL ", msg)


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _config() -> Dictionary:
	var players = []
	for i in LINEUP.size():
		var team = int(LINEUP[i][1])
		players.append({"slot": i, "team": team, "name": "测试%d" % i, "hero": LINEUP[i][0], "is_player": i == 0,
			"ai_level": "", "spells": []})
	return {"mode": "practice", "player_slot": 0, "players": players, "seed": 1}


## A point where Arena.in_dark is true (jungle, away from every lane and light).
func _dark_point(probe) -> Vector3:
	var best = Vector3.ZERO
	for x in range(-60, 61, 4):
		for z in range(-60, 61, 4):
			var pt = arena.clamp_point(Vector3(x, 0, z))
			probe.global_position = pt
			if arena.in_dark(probe) and not arena.near_boss(probe) and (best == Vector3.ZERO or pt.length() < best.length()):
				best = pt   # the dark spot nearest the map centre
	return best


func _run() -> void:
	var wall0 = Time.get_ticks_msec()
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(_config())
	await process_frame
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	arena._dark_tide_next = 1.0e9
	for h in arena.heroes:
		if h != arena.player:
			h.remote_human = true   # simulated, no AI decisions
	var dark = _dark_point(arena.player)
	_check(dark != Vector3.ZERO, "found a dark jungle point %s" % str(dark))

	# ---- 1. classification
	var listed = []
	for hd in arena.heroes_data:
		var id = str(hd["id"])
		var want = id in SANITY_HEROES
		var md = load("res://src/meta/meta_data.gd")
		var got = md.call("hero_uses_sanity", hd) if md.has_method("hero_uses_sanity") else null   # null before v0.12.1
		if want:
			listed.append(id)
		_check(got == want, "%s uses sanity = %s" % [id, str(got)])
	_check(listed.size() == SANITY_HEROES.size(), "every pinned sanity hero exists (%d)" % listed.size())

	# ---- 2. every hero by hand
	var caster = null
	for h in arena.heroes:
		if h.team == 1:
			caster = h
			break
	for hd in arena.heroes_data:
		var id = str(hd["id"])
		var u = Unit.new()
		u.setup_hero(hd, 0, false, arena)
		arena.add_child(u)
		u.set_process(false)   # ticks driven below
		u.global_position = dark
		var uses = id in SANITY_HEROES
		var cap = u.sanity_cap()
		var ever_mad = false
		var ever_frenzy = false
		Skills.apply_enemy_fx(caster, {"sanity_enemy": 150.0}, u, 1.0)
		ever_mad = ever_mad or u.madness_left > 0.0
		if uses:
			_check(u.madness_left > 0.0, "%s: an enemy sanity hit of 150 still drives a sanity hero mad" % id)
		u.madness_left = 0.0
		u.sanity = cap
		u.change_sanity(-cap - 50.0)
		ever_mad = ever_mad or u.madness_left > 0.0
		arena.dark_tide_left = 120.0
		var min_san = u.sanity
		for i in 600:   # 60 s in the dark under the Dark Tide
			u._tick_sanity(0.1)
			ever_mad = ever_mad or u.madness_left > 0.0
			ever_frenzy = ever_frenzy or u.frenzy_left > 0.0
			min_san = minf(min_san, u.sanity)
		arena.dark_tide_left = 0.0
		u.dead = true
		u.revive(dark)
		var after_revive = u.sanity
		if uses:
			_check(ever_mad and ever_frenzy, "%s: madness + frenzy still happen (min sanity %.1f)" % [id, min_san])
			_check(is_equal_approx(after_revive, 60.0), "%s: revives with 60 sanity as before" % id)
		else:
			_check(not ever_mad and not ever_frenzy and is_equal_approx(min_san, cap) and is_equal_approx(after_revive, cap),
				"%s: no sanity loss / madness / frenzy (min %.1f of %.1f, revive %.1f)" % [id, min_san, cap, after_revive])
		arena.remove_child(u)
		u.queue_free()

	# ---- 3. real match time, sped up
	Engine.time_scale = 3.0
	var nyx = null
	var group = []
	for h in arena.heroes:
		if h.hero_data["id"] == "nyx":
			nyx = h
	var k = 0
	for h in arena.heroes:
		if h == nyx:
			continue
		var off = Vector3(cos(k * 0.7) * 2.0, 0, sin(k * 0.7) * 2.0)
		h.global_position = dark + off if h.team == 0 else dark + Vector3(30, 0, 0) + off
		if h.team == 1 and not arena.in_dark(h):
			h.global_position = dark + off   # keep them in the dark too; nobody attacks (idle, no AI)
		group.append(h)
		k += 1
	nyx.global_position = dark + Vector3(0, 0, 3.0)   # aura 6.5 m covers team 0
	var mad_seen = {}
	var died = {}
	for h in group:
		mad_seen[h] = false
		died[h] = false
	arena.dark_tide_left = 999.0
	var t0 = arena.elapsed
	var next_wipe = t0
	var guard = 0
	while arena.elapsed - t0 < 24.0 and guard < 20000:
		if arena.elapsed >= next_wipe:
			next_wipe += 2.0
			for h in group:
				if not h.dead:
					h.change_sanity(-200.0)   # e.g. 莉拉/妮可丝 ultimates landing again and again
		await process_frame
		guard += 1
		for h in group:
			if h.madness_left > 0.0:
				mad_seen[h] = true
			if h.dead:
				died[h] = true
	Engine.time_scale = 1.0
	var sim_secs = arena.elapsed - t0
	_check(sim_secs >= 23.0, "simulated %.1f s of match time" % sim_secs)
	for h in group:
		var id = str(h.hero_data["id"])
		if id in SANITY_HEROES:
			_check(mad_seen[h], "%s (sanity hero) went mad in the match" % id)
		else:
			_check(not mad_seen[h] and not died[h] and int(h.stats.get("deaths", 0)) == 0 and h.sanity >= h.sanity_cap() - 0.01,
				"%s (no sanity) never mad, never died, sanity %.0f/%.0f" % [id, h.sanity, h.sanity_cap()])
	_check(not nyx.dead, "nyx alive")

	# ---- 4. HUD / overhead bar / net snapshot
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	arena.player.global_position = dark
	for i in 4:
		await process_frame
	var p = arena.player   # gideon: no sanity
	_check(p.get("uses_sanity") == false and not hud._san_orb.visible, "HUD hides the sanity gauge for 吉迪恩")
	var d = NetSnapshot.hero_detail(p)
	_check(is_equal_approx(float(d["san"]), p.sanity_cap()) and float(d["mad"]) == 0.0, "net snapshot: full sanity, no madness")
	var flag = p._bar_mat.get_shader_parameter("show_sanity")
	_check(flag != null and float(flag) == 0.0, "overhead bar hides the sanity strip (show_sanity=%s)" % str(flag))
	p.set("uses_sanity", true)
	for i in 3:
		await process_frame
	_check(hud._san_orb.visible, "HUD shows the sanity gauge when the hero uses sanity")
	p.set("uses_sanity", false)

	print("sanity_scope_test: wall %.1f s" % ((Time.get_ticks_msec() - wall0) / 1000.0))
	print("%d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)
