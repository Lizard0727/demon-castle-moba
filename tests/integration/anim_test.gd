extends SceneTree
## Headless animation test: every hero id (roster + ext) and every unit model key resolves an archetype from
## assets/data/unit_anim.json, builds a sprite unit, runs every animation state for a few frames, dies (death ghost)
## and respawns without a script error. Run:
##   godot --headless --path . --script res://tests/integration/anim_test.gd
## Exit code 0 = pass.

var arena = null
var units = []          # [{u, label}]
var frame = 0
var failures = []
var phase = 0
var ghost_seen = false
var wait = 0.0
const DT = 1.0 / 60.0


func _initialize():
	arena = Arena.new()
	root.add_child(arena)
	arena.start("aldric")


func _fail(msg):
	failures.append(msg)
	print("FAIL: ", msg)


func _make(label, hero_data, model_key, kind):
	var u = Unit.new()
	u.process_mode = Node.PROCESS_MODE_DISABLED
	if hero_data != null:
		u.setup_hero(hero_data, 0, false, arena)
	else:
		u.model_key = model_key
		var st = {"hp": 500.0, "atk": 20.0, "range": 8.0 if kind == "ranged_minion" else 2.0, "atk_cd": 1.0, "speed": 4.0}
		u.setup_simple(kind, 1, st, arena, Color(1, 0.4, 0.4), Vector3(1, 1.5, 1), false)
	arena.add_child(u)
	u.global_position = Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
	units.append({"u": u, "label": label})
	return u


func _process(_d) -> bool:
	if not arena.running:
		return false
	frame += 1
	if frame == 1:
		var cfg = UnitAnim.cfg()
		if cfg.get("archetypes", {}).is_empty():
			_fail("unit_anim.json has no archetypes")
		for h in GameData.heroes():
			_make("hero:" + h["id"], h, "", "hero")
		var models = GameData.models()
		for k in models.keys():
			if k in ["aldric", "selena", "orrin", "lila", "harold", "viola", "gideon", "mara", "thorne", "nyx", "jasper", "ezra", "gregor", "bram", "isabeau", "mirel", "lucan", "maelis", "brannoch", "hollis"]:
				continue
			if not models[k].has("sprite") and not models[k].has("alias"):
				continue
			var kind = "minion"
			match k:
				"ranged_minion": kind = "ranged_minion"
				"super_minion": kind = "super_minion"
				"cannon": kind = "cannon"
				"tower": kind = "tower"
				"throne": kind = "throne"
				"seal": kind = "seal"
				"boss": kind = "boss"
				"beast": kind = "beast"
				"summon": kind = "summon"
			if k.begins_with("camp"):
				kind = "camp"
			if k.begins_with("summon"):
				kind = "summon"
			_make("model:" + k, null, k, kind)
		print("anim_test units: ", units.size())
		for e in units:
			var u = e["u"]
			if u._anim == null:
				_fail(e["label"] + " has no UnitAnim")
			elif not UnitAnim.cfg()["archetypes"].has(u._anim.arch):
				_fail(e["label"] + " unresolved archetype " + u._anim.arch)
		return false
	if frame < 2:
		return false
	# phase 0: walk 40 frames; phase 1: attack/cast/hit/stun; phase 2: recall; phase 3: die; phase 4: respawn
	var f = frame - 2
	arena.cam_focus = Vector3.ZERO   # keep the test units inside the visual-update radius
	if f < 40:
		for e in units:
			var u = e["u"]
			u.global_position += Vector3(u.speed * DT * (1.0 if f < 30 else 0.0), 0, 0)
			u._update_visual(DT)
	elif f < 140:
		for e in units:
			var u = e["u"]
			if f == 40:
				u._swing = 0.3
				u._atk_dir = 1.0
			if f == 60:
				u._cast = 0.45
				for s in u.skills:
					s["cd_left"] = 5.0
			if f == 80:
				u._hit = 1.0
				u._flash = 0.1
				u.stun_left = 0.5
			if f == 100:
				u.recall_left = 1.0
				u.stun_left = 0.0
			u.stun_left = maxf(0.0, u.stun_left - DT)
			u._update_visual(DT)
	elif f == 140:
		for e in units:
			var u = e["u"]
			u.recall_left = -1.0
			u.take_damage(99999.0, null, true, true)
			if not u.dead:
				_fail(e["label"] + " did not die")
	elif f < 400:
		if frame % 10 == 0 and not ghost_seen:
			for c in arena.get_children():
				if c is UnitAnim.Corpse:
					ghost_seen = true
		if f > 380:
			phase = 5
	if phase == 5:
		if not ghost_seen:
			_fail("no death ghost spawned")
		# respawn
		for e in units:
			var u = e["u"]
			u.revive(Vector3(0, 0, 0))
			for i in range(30):
				u._update_visual(DT)
		# perf: cost of UnitAnim.update with ~70 live units (the on-screen budget), informational + loose bound
		var live = []
		for e in units:
			e["u"].dead = false
			e["u"].visible = true
			e["u"]._anim.was_dead = false
			live.append(e["u"])
		var t0 = Time.get_ticks_usec()
		var n = 0
		for fr in range(120):
			for i in range(70):
				var uu = live[i % live.size()]
				uu.global_position += Vector3(0.05, 0, 0.0)
				uu._anim.update(DT)
				n += 1
		var us = float(Time.get_ticks_usec() - t0) / float(n)
		print("UnitAnim.update avg ", snappedf(us, 0.1), " us / unit (", n, " updates)")
		if us > 250.0:
			_fail("UnitAnim.update too slow: %f us" % us)
		print("anim_test done, failures=", failures.size())
		quit(1 if failures.size() > 0 else 0)
		phase = 6
	return false
