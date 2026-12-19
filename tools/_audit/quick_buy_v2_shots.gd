extends SceneTree
## Quick-buy card v2 evidence (no recommended strip; card above the bar's item area / touch item row).
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . --resolution 1280x720 \
##     --script res://tools/_audit/quick_buy_v2_shots.gd -- --out=FILE.jpg [--scale=1.2] [--poor] [--combine] [--touch]
var out := "build/shots/quick_buy.jpg"
var poor := false
var combine := false


func _initialize() -> void:
	Settings.set_value("hud_scale", 1.0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--scale="):
			Settings.set_value("hud_scale", float(a.get_slice("=", 1)))
		elif a == "--poor":
			poor = true
		elif a == "--combine":
			combine = true
	Settings.set_value("minimap_corner", 3)
	Settings.set_value("quick_buy", true)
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
	var cfg: Dictionary = arena._default_config("harold")
	cfg["seed"] = 7
	arena.start(cfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	var p = arena.player
	p.level = 7
	for i in range(p.skills.size()):
		p.skills[i]["level"] = 1
	p.global_position = Vector3(-6, 0, 2)
	arena.cam_recenter()
	hud._recommend._default_build = ["warden_plate", "fog_boots"]
	p.items.clear()
	if combine:
		for c in MetaData.item("warden_plate").get("build_from", []):
			p.items.append(MetaData.item(str(c)))
	p.gold = 30.0 if poor else 2600.0
	for h in arena.heroes:
		if h != p:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	for h in arena.heroes:
		if h.team != p.team:
			h.global_position = p.global_position + Vector3(5, 0, 2)
			break
	await _frames(90)
	print("quick card shown=", hud._quick._shown, " rect=", hud._quick.get_global_rect(), " entry=", hud._quick.entry["item"]["name"] if hud._quick.entry != null else "-")
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	img.save_jpg(out, 0.88)
	print("shot saved ", out, " ", img.get_size())
	quit(0)
