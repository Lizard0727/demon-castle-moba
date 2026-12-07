extends SceneTree
## Visual QA capture for the sprite animation rig (docs/animation.md). Forces unit states and saves cropped frames.
##   xvfb-run -a -s "-screen 0 1280x720x24" timeout 600 godot --rendering-driver opengl3 --path . \
##     --script res://production/qa/evidence/anim/capture_anim.gd -- --heroes=aldric,selena --out=/tmp/frames [--rows=walk,attack]
## then tile with production/qa/evidence/anim/make_sheets.py
var arena = null
var cam = null
var out = "/tmp/anim_frames"
var targets = []
var rows = ["walk_r", "walk_l", "attack", "cast_q", "cast_w", "cast_e", "cast_r", "hit", "stun", "recall", "death", "respawn"]
var u = null
var killer = null
const DT = 1.0 / 60.0
const CROP = Rect2i(390, 70, 500, 560)


func _initialize():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--heroes="):
			targets = a.split("=")[1].split(",")
		if a.begins_with("--out="):
			out = a.split("=")[1]
		if a.begins_with("--rows="):
			rows = a.split("=")[1].split(",")
	DirAccess.make_dir_recursive_absolute(out)
	arena = Arena.new()
	root.add_child(arena)
	arena.start("harold")
	for h in arena.heroes:
		h.process_mode = Node.PROCESS_MODE_DISABLED
		h.visible = false
	for x in arena.units:
		if is_instance_valid(x) and x.kind != "tower" and x.kind != "throne":
			x.process_mode = Node.PROCESS_MODE_DISABLED
	killer = arena.player
	_run()


func _process(_d) -> bool:
	return false


func _frame(n = 2):
	for i in range(n):
		await process_frame


func _spawn(id):
	if u != null and is_instance_valid(u):
		u.queue_free()
	var pos = Vector3(0, 0, 8)
	if GameData.heroes().any(func(h): return h["id"] == id):
		var hd = null
		for h in GameData.heroes():
			if h["id"] == id:
				hd = h
		u = Unit.new()
		u.process_mode = Node.PROCESS_MODE_DISABLED
		u.setup_hero(hd, 0, false, arena)
	else:
		u = Unit.new()
		u.process_mode = Node.PROCESS_MODE_DISABLED
		u.model_key = id
		var kind = "minion"
		if id == "boss":
			kind = "boss"
		elif id == "beast":
			kind = "beast"
		elif id == "ranged_minion":
			kind = "ranged_minion"
		elif id.begins_with("camp"):
			kind = "camp"
		elif id.begins_with("summon"):
			kind = "summon"
		elif id in ["tower", "throne", "seal"]:
			kind = id
		u.setup_simple(kind, 1, {"hp": 9999.0, "atk": 20.0, "range": 2.0, "atk_cd": 1.0, "speed": 4.5}, arena, Color(1, 0.4, 0.4), Vector3(1, 1.5, 1), false)
	arena.add_child(u)
	u.global_position = pos
	u._anim.spawn_t0 = -100.0   # already spawned
	arena.cam_focus = pos
	u._update_visual(DT)   # first update only syncs the edge detectors
	killer.global_position = pos + Vector3(3, 0, 0)
	killer.visible = false


func _cam_follow(h = 1.1):
	var p = u.global_position
	var k = u._sprite_h / 2.1
	cam.global_position = p + Vector3(0, 3.6 * k, 3.0 * k)
	cam.look_at(p + Vector3(0, u._sprite_h * 0.4, 0))


func _step(n):
	arena.cam_focus = u.global_position
	for i in range(n):
		u._update_visual(DT)
		for c in arena.get_children():
			if c is UnitAnim.Corpse:
				c.set_process(false)
				c.tm += DT
				if c.tm >= c.T:
					c.queue_free()
				else:
					c._apply(c.tm / c.T)


func _snap(id, row, i):
	_cam_follow()
	await _frame(2)
	var img = get_root().get_viewport().get_texture().get_image()
	if OS.get_environment("ANIM_DEBUG") != "":
		print(row, i, " u_a=", u._sprite_mat.get_shader_parameter(&"u_a"), " u_b=", u._sprite_mat.get_shader_parameter(&"u_b"), " u_c=", u._sprite_mat.get_shader_parameter(&"u_c"))
	img.get_region(CROP).save_png("%s/%s__%s__%02d.png" % [out, id, row, i])


func _row(id, row):
	var n = 8
	match row:
		"walk_r", "walk_l":
			var dirx = 1.0 if row == "walk_r" else -1.0
			for k in range(40):
				u.global_position += Vector3(u.speed * dirx * DT, 0, 0)
				_step(1)
			for i in range(n):
				for k in range(5):
					u.global_position += Vector3(u.speed * dirx * DT, 0, 0)
					_step(1)
				await _snap(id, row, i)
			_step(30)
		"attack":
			u._atk_dir = 1.0
			u.atk_cd = 1.0
			# chain: previous attack 0.8s ago, next due in 0.2s -> anticipation, strike at offset 0, recover
			u._swing = 0.3
			_step(1)
			u.atk_timer = 0.8
			for k in range(36):
				u.atk_timer = maxf(0.0, u.atk_timer - DT)
				_step(1)
			var offs = [-0.2, -0.1, -0.03, 0.03, 0.07, 0.14, 0.25, 0.38]
			var cur = -u.atk_timer
			for i in range(n):
				var frames = int(round((offs[i] - cur) / DT))
				for k in range(max(frames, 0)):
					u.atk_timer = maxf(0.0, u.atk_timer - DT)
					if u.atk_timer <= 0.0 and u._swing <= 0.0 and not u.has_meta("struck"):
						u._swing = 0.3
						u.set_meta("struck", true)
					_step(1)
				cur = offs[i]
				await _snap(id, row, i)
			u.remove_meta("struck")
			_step(60)
		"cast_q", "cast_w", "cast_e", "cast_r":
			var idx = ["cast_q", "cast_w", "cast_e", "cast_r"].find(row)
			if idx >= u.skills.size():
				u._cast = 0.45
			else:
				u.skills[idx]["cd_left"] = 6.0
				u._cast = 0.45
			u._atk_dir = 1.0
			if idx == 3:
				u.add_status("channel_root", 1.2)
			var dur = 0.45 * (1.3 if idx == 3 else 1.0)
			if idx == 3:
				dur = 1.4
			var every = max(1, int(round(dur / DT / n)))
			_step(1)
			for i in range(n):
				await _snap(id, row, i)
				_step(every)
			u.status.clear()
			_step(60)
		"sweep_atk", "sweep_arm", "sweep_hit", "sweep_raise", "sweep_thrust", "sweep_crouch", "sweep_stun", "sweep_fall", "sweep_melt", "sweep_dis":
			# static pose sweep of one shader channel (-1..1 or 0..1), no state machine: for rig debugging
			var mm = u._sprite_mat
			var ch = row.substr(6)
			for i in range(n):
				var v = float(i) / float(n - 1)
				var sv = v * 2.0 - 1.0
				var a = Vector4(10.0, 0, 0, 0)
				var b = Vector4(0, 1, 0, 1)
				var c = Vector4(0, 0, 0, 0)
				var d = Vector4(0, 0, 0, 0)
				var f = Vector4(0, 0, 0, 1)
				match ch:
					"atk": b.x = sv
					"arm": c.x = sv
					"hit": b.z = v
					"raise": c.y = v
					"thrust": c.z = v
					"crouch": c.w = v
					"stun": d.y = v
					"fall": f.x = v
					"melt": f.y = v
					"dis": f.z = v
				mm.set_shader_parameter(&"u_a", a)
				mm.set_shader_parameter(&"u_b", b)
				mm.set_shader_parameter(&"u_c", c)
				mm.set_shader_parameter(&"u_d", d)
				mm.set_shader_parameter(&"u_f", f)
				u._anim._vec_cache.clear()
				await _snap(id, row, i)
		"hit":
			u.last_attacker = killer
			u._hit = 1.0
			u._flash = 0.1
			_step(1)
			for i in range(n):
				await _snap(id, row, i)
				_step(3)
			_step(60)
		"stun":
			u.stun_left = 3.0
			for i in range(n):
				_step(8)
				await _snap(id, row, i)
			u.stun_left = 0.0
			_step(60)
		"recall":
			u.recall_left = 5.0
			for i in range(n):
				_step(12)
				await _snap(id, row, i)
			u.recall_left = -1.0
			_step(60)
		"death":
			u.hp = u.max_hp
			u.dead = false
			u.take_damage(99999.0, killer, true, true)
			var T = float(u._anim.p["death"]["time"])
			var every = max(1, int(round(T / DT / (n + 1))))
			for i in range(n):
				_step(every if i > 0 else 2)
				await _snap(id, row, i)
			_step(120)
		"respawn":
			u.revive(u.global_position)
			u._anim.spawn_t0 = arena.elapsed
			var rt = u._anim.spawn_dur
			arena.elapsed += 0.0
			for i in range(n):
				u._anim.spawn_t0 = arena.elapsed - rt * float(i) / float(n - 1) * 0.999 if i > 0 else arena.elapsed
				_step(1)
				await _snap(id, row, i)


func _run():
	await _frame(3)
	cam = Camera3D.new()
	cam.fov = 45.0
	arena.add_child(cam)
	cam.current = true
	for id in targets:
		_spawn(id)
		await _frame(2)
		for row in rows:
			if row == "death":
				_spawn(id)
				await _frame(2)
			await _row(id, row)
			if row == "death":
				_spawn(id)
				await _frame(2)
	print("capture done")
	quit()
