extends SceneTree
## Reform shots (top info strip, scoreboard, main-menu shop tip), before / after comparison:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . --resolution 1280x720 \
##     --script res://tools/_audit/hud_reform_shots.gd -- --mode=match|scoreboard|menu --out=FILE.png [--touch=1]
var out := "build/shots/reform.png"
var mode := "match"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--mode="): mode = v
		elif a.begins_with("--touch="): TouchMode.force = v == "1"
	TouchMode.apply_window(root)
	seed(7)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _save() -> void:
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	if out.ends_with(".jpg"):
		img.save_jpg(out, 0.9)
	else:
		img.save_png(out)
	print("shot saved ", out, " ", img.get_size())
	quit(0)


func _run() -> void:
	if mode == "menu":
		await _menu()
	else:
		await _match()
	_save()


func _menu() -> void:
	await _frames(2)
	var flow := MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	flow.debug_open("menu")
	await _frames(20)
	var scr = flow._screen
	var tips = MetaData.config().get("tips", [])
	for i in range(tips.size()):
		if str(tips[i]).contains("商店"):
			scr._tip_idx = i
			scr._tip_label.text = scr.tip_text(i) if scr.has_method("tip_text") else str(tips[i])
	await _frames(60)


func _match() -> void:
	Settings.set_value("auto_learn", true)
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
	p.level = 11
	p.gold = 1243
	p.global_position = Vector3(-6, 0, 2)
	arena.cam_recenter()
	await _frames(30)
	arena.elapsed = 14 * 60 + 32
	arena.team_kills = [14, 9] if p.team == 0 else [9, 14]
	arena.team_towers = [4, 2] if p.team == 0 else [2, 4]
	arena.team_dragons = [2, 1] if p.team == 0 else [1, 2]
	arena.team_bosses = [1, 0] if p.team == 0 else [0, 1]
	if "team_altars" in arena:
		arena.team_altars = [1, 0] if p.team == 0 else [0, 1]
	var rng = RandomNumberGenerator.new()
	rng.seed = 3
	var n = 0
	var names = BotNames.generate_many(rng, arena.heroes.size())
	for i in range(arena.heroes.size()):
		var h = arena.heroes[i]
		if h != p:
			h.display_name = str(names[i])
		h.level = rng.randi_range(9, 12)
		h.stats["kills"] = rng.randi_range(0, 5)
		h.stats["deaths"] = rng.randi_range(0, 4)
		h.stats["assists"] = rng.randi_range(1, 8)
		h.stats["minions"] = rng.randi_range(40, 130)
		h.stats["gold_earned"] = float(rng.randi_range(5200, 7600)) + (900.0 if h.team == p.team else 0.0)
		h.gold = rng.randi_range(100, 1800)
	for it in arena.items_data:
		if n < 3 and int(it.get("cost", 0)) > 300:
			p.items.append(it)
			n += 1
	# a beast / boss timer that is counting down, so both states show
	for sl in arena.slots:
		if str(sl["kind"]) == "beast":
			sl["timer"] = 95.0
	if mode == "scoreboard":
		hud._events.force_scoreboard = true
	await _frames(40)
