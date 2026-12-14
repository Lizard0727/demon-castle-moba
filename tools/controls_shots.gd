extends SceneTree
## Evidence shots for passive HUD / red target / skill previews:
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tools/controls_shots.gd -- --shot=NAME --out=DIR
## NAME: passive_tindalos passive_hastur passive_harold passive_touch target circle line cone settings

var shot := ""
var out := "build/shots"
var map_id := "classic"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.get_slice("=", 1)
		elif a.begins_with("--map="):
			map_id = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			out = a.get_slice("=", 1)
	seed(7)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _run() -> void:
	var hero := "harold"
	if shot.begins_with("passive_") and shot != "passive_touch":
		hero = shot.get_slice("_", 1)
	if shot == "range":
		hero = "tindalos"
	if shot == "passive_touch":
		hero = "tindalos"
		TouchMode.force = true
		TouchMode.apply_window(root)
	if shot in ["circle", "line", "cone", "self", "fight", "ring"]:
		hero = {"circle": "nyx", "line": "harold", "cone": "gideon", "self": "harold", "fight": "nyx", "ring": "harold"}[shot]
	Settings.set_value("auto_learn", false)
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var cfg: Dictionary = arena._default_config(hero)
	cfg["seed"] = 7
	cfg["map"] = map_id
	arena.start(cfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	var p = arena.player
	for h in arena.heroes:
		if h != p:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	p.level = 7
	p.global_position = Vector3(0, 0, 0)
	arena.cam_recenter()
	await _frames(60)
	var enemy = null
	for h in arena.heroes:
		if h.team != p.team and enemy == null:
			enemy = h
	enemy.global_position = Vector3(5, 0, 2)
	match shot:
		"passive_tindalos":
			SkillExt.set_meter(p, 72.0)
		"passive_hastur":
			SkillExt.set_meter(p, 64.0)
			p.passive_state["x_combat_t"] = -100.0
		"passive_harold":
			p.passive_state["stacks"] = 3
			p.passive_state["stack_left"] = 9.0
		"passive_touch":
			SkillExt.set_meter(p, 72.0)
		"range":
			SkillExt.set_meter(p, 80.0)
			arena.click_order(arena.ground_point(arena.camera.unproject_position(enemy.global_position)), MOUSE_BUTTON_RIGHT)
		"target":
			arena.click_order(arena.ground_point(arena.camera.unproject_position(enemy.global_position)), MOUSE_BUTTON_RIGHT)
	if shot == "fight":   # ground effects of every hero all over the floor before the preview is drawn
		for h in arena.heroes:
			h.process_mode = Node.PROCESS_MODE_INHERIT
			h.level = 7
		var k := 0
		p.max_hp = 1e7
		p.hp = 1e7
		for h in arena.heroes:
			h.global_position = p.global_position + Vector3(sin(float(k)) * 5.0, 0, cos(float(k)) * 4.0)
			k += 1
		await _frames(2)
		for h in arena.heroes:
			for i in range(3):
				h.cast_skill(i, p.global_position + Vector3(2.0 + i, 0, 1.0))
		await _frames(10)
	await _frames(20)
	if shot == "self":
		arena._ensure_preview()
		arena._aim_node.show_skill(p, {"key": "E", "action": "burst", "at": "self", "radius": 4.5, "fx": {"damage": 40, "dmg_type": "magic"}}, Vector3(3, 0, 3))
	if shot == "ring":
		arena._ensure_preview()
		arena._aim_node.show_attack_range(p)
	if shot in ["circle", "line", "cone", "fight"]:
		arena._ensure_preview()
		arena._aim_node.show_skill(p, _spec_skill("circle" if shot == "fight" else shot, p, arena), Vector3(6, 0, 3) if shot in ["circle", "fight"] else Vector3(4.5, 0, 3.5))
	await _frames(3)
	Engine.time_scale = 0.0
	await _frames(4)
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out)
	img.save_png("%s/%s.png" % [out, shot])  # converted to JPEG for the evidence folder
	print("shot %s saved" % shot)
	quit(0)


func _spec_skill(which: String, p, arena) -> Dictionary:
	if which == "cone":
		return {"key": "Q", "action": "burst", "at": "self", "radius": 6.0, "cone": 80, "fx": {"damage": 50, "dmg_type": "phys"}}
	for i in p.skills.size():
		var s = Skills.normalize(p.skills[i]["data"])
		if which == "circle" and str(s.get("action")) in ["burst", "zone"] and str(s.get("at")) == "point":
			return s
		if which == "line" and str(s.get("action")) in ["projectile", "line"]:
			return s
	return arena._skill_for_preview(0)
