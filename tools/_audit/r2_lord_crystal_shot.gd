extends SceneTree
## v0.12 round 2: 魔王之影 standing next to the enemy crystal (overhead bars must not overlap) and the
## recommended-items strip / quick-buy card vs a hero standing at the right side of the screen.
var out := "/tmp/r2/shots/lord"
var tag := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--tag="):
			tag = "_" + a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out)
	seed(7)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_jpg("%s/%s%s.jpg" % [out, name, tag], 0.9)
	print("shot ", name)


func _run() -> void:
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var cfg: Dictionary = arena._default_config("harold")
	cfg["seed"] = 7
	arena.start(cfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(30)
	var p = arena.player
	var th = arena.thrones[1 - p.team]
	var lord = arena._spawn_shadow_lord(p.team, th.global_position)
	for i in range(50):
		lord.global_position = th.global_position + Vector3(0.4, 0, 0.5)
		p.global_position = th.global_position + Vector3(-1.5, 0, 2.5)
		p.hp = p.max_hp
		th.hp = th.max_hp
		lord.hp = lord.max_hp
		arena.cam_recenter()
		await process_frame
	lord.set_physics_process(false)
	for i in range(40):
		lord.global_position = th.global_position + Vector3(0.4, 0, 0.5)
		p.hp = p.max_hp
		th.hp = th.max_hp
		lord.hp = lord.max_hp
		await process_frame
	var cam = arena.camera
	var up = cam.global_transform.basis.orthonormalized().y
	print("lord lift ", lord.bar_lift)
	await _snap("01_魔王之影_水晶旁")
	# quick-buy card: an enemy hero on the right side of the screen, player rich enough to show the card
	for h in arena.heroes:
		if h.team != p.team:
			h.global_position = p.global_position + Vector3(9, 0, -1)
			break
	p.global_position = Vector3(-6, 0, 2)
	p.gold = 3000
	for i in range(60):
		for h in arena.heroes:
			if h.team != p.team:
				h.set_physics_process(false)
				h.global_position = p.global_position + Vector3(11.5, 0, 0.5)
				break
		arena.cam_recenter()
		await process_frame
	await _snap("02_推荐出装_右侧英雄")
	quit(0)
