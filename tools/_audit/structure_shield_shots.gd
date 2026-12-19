extends SceneTree
## Evidence shots: a shielded lane altar (祭坛) and the shielded crystal (水晶) firing at a hero.
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . --resolution 1920x1080 --script res://tools/_audit/structure_shield_shots.gd -- --out=DIR
var out_dir := "build/shots"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
	seed(7)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _save(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	img.save_png(path)
	print("shot saved ", path, " ", img.get_size())


## Breaks a lane's towers outer first (an inner tower is untargetable while the outer stands).
func _kill_lane(arena, lane, by) -> void:
	for tier in [1, 2]:
		for t in arena.towers[1].duplicate():
			if int(t.get_meta("lane", -1)) == lane and int(t.tier) == tier:
				_kill(t, by)


func _kill(u, by) -> void:
	if is_instance_valid(u) and not u.dead:
		u.take_damage(1.0e7, by, true, true)


func _run() -> void:
	Settings.set_value("auto_learn", false)
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var cfg: Dictionary = arena._default_config("harold")
	cfg["seed"] = 7
	for pl in cfg["players"]:
		if not pl.get("is_player", false):
			pl["ai_level"] = "afk"   # everybody else stays at the fountain
	arena.start(cfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	var p = arena.player
	p.level = 12
	p.add_status("invuln", 120.0)   # the crystal guard towers next to the altar would kill the player otherwise
	# (1) mid altar of the enemy team: break the two towers in front of it -> 120 % shield, +20 % hp
	var lane = 1
	_kill_lane(arena, lane, p)
	var altar = arena.seals[1][lane]
	await _frames(90)
	print("altar shield ", altar.shield, " max hp ", altar.max_hp)
	p.global_position = altar.global_position + Vector3(-4.5, 0, 2.0)
	p.move_target = null
	p.attack_target = altar
	arena.cam_recenter()
	await _frames(70)
	p.attack_target = null
	altar.take_damage(1200.0, p, true, true)
	await _frames(20)
	_save(out_dir + "/祭坛护盾.png")
	# (2) the enemy crystal: break every altar and both crystal guard towers -> crystal shield and it shoots
	for l in arena.seals[1].keys():
		_kill_lane(arena, l, p)
		_kill(arena.seals[1][l], p)
	for t in arena.towers[1].duplicate():
		_kill(t, p)
	var th = arena.thrones[1]
	await _frames(90)
	p.global_position = th.global_position + Vector3(-7.0, 0, -3.0)
	p.move_target = null
	p.status.erase("invuln")
	p.max_hp *= 3.0   # a late-game hp pool, so it survives the crystal's first shots
	p.hp = p.max_hp
	arena.cam_recenter()
	await _frames(75)
	_save(out_dir + "/水晶护盾与攻击.png")
	print("crystal shield ", th.shield)
	quit(0)
