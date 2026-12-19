extends SceneTree
## HUD evidence shot (desktop layout, a fight with skills on cooldown):
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . --resolution 1920x1080 --script res://tools/hud_shots.gd -- --out=FILE.jpg [--scale=1.0] [--corner=3]
var out := "build/shots/hud.jpg"
var hero_id := "harold"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--hero="):
			hero_id = a.get_slice("=", 1)
		elif a.begins_with("--scale="):
			Settings.set_value("hud_scale", float(a.get_slice("=", 1)))
		elif a.begins_with("--corner="):
			Settings.set_value("minimap_corner", int(a.get_slice("=", 1)))
	seed(7)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _run() -> void:
	Settings.set_value("auto_learn", false)
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var cfg: Dictionary = arena._default_config(hero_id)
	cfg["seed"] = 7
	arena.start(cfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	var p = arena.player
	p.level = 7
	for i in range(p.skills.size()):
		p.skills[i]["level"] = 1
	p.gold = 1943
	p.stats["kills"] = 3
	p.stats["assists"] = 2
	p.stats["minions"] = 41
	p.global_position = Vector3(-6, 0, 2)
	arena.cam_recenter()
	await _frames(60)
	var n = 0
	for it in arena.items_data:
		if n < 4 and int(it.get("cost", 0)) > 300:
			p.items.append(it)
			n += 1
	p.skills[0]["cd_left"] = 3.2
	p.skills[2]["cd_left"] = 7.5
	p.spells[0]["cd_left"] = 40.0
	p.hp = p.max_hp * 0.62
	p.sanity = 70.0
	for h in arena.heroes:
		if h.team != p.team:
			h.global_position = p.global_position + Vector3(5, 0, 1 + randf() * 3)
			break
	await _frames(20)
	p.skills[0]["cd_left"] = 3.2
	p.skills[2]["cd_left"] = 7.5
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	var w = mini(img.get_width(), 1400)
	if img.get_width() > w:
		img.resize(w, int(img.get_height() * float(w) / img.get_width()), Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	img.save_jpg(out, 0.85)
	print("shot saved ", out, " ", img.get_size())
	quit(0)
