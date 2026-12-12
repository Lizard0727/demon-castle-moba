extends SceneTree
## VFX contact sheets: for each hero cast Q/W/E/R at a dummy and tile frames of the effect into one PNG per hero.
## Needs a renderer (no --headless):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tools/vfx/vfx_sheet.gd -- \
##       heroes=harold,selena out=production/qa/evidence/vfx/after quality=2
## Args: heroes (comma list, default harold), out (dir, default user://vfx_sheets), quality (0..2), skills (default 0123),
##       frames (comma game-seconds offsets), scale (game time scale, default 0.25)

const CROP := Vector2i(560, 340)
var heroes: Array = ["harold"]
var out_dir := "user://vfx_sheets"
var skill_idx: Array = [0, 1, 2, 3]
var offsets: Array = [0.06, 0.2, 0.4, 0.7]
var tscale := 0.25
var arena = null
var state := "init"
var hero_i := 0
var skill_i := 0
var frame_i := 0
var t := 0.0
var cast_t := 0.0
var rows: Array = []
var sheet_rows: Array = []   # Array of Array[Image]
var dummy = null
var wait := 0


func _args() -> Dictionary:
	var d = {}
	for a in OS.get_cmdline_user_args():
		var kv = str(a).split("=", true, 1)
		if kv.size() == 2:
			d[kv[0]] = kv[1]
	return d


func _process(delta) -> bool:
	t += delta
	match state:
		"init":
			var a = _args()
			if a.has("heroes"):
				heroes = str(a["heroes"]).split(",")
			if a.has("out"):
				out_dir = str(a["out"])
			if a.has("skills"):
				skill_idx = []
				for ch in str(a["skills"]):
					skill_idx.append(int(ch))
			if a.has("frames"):
				offsets = []
				for s in str(a["frames"]).split(","):
					offsets.append(float(s))
			if a.has("scale"):
				tscale = float(a["scale"])
			Settings.set_value("vfx_quality", int(a.get("quality", 2)))
			Settings.set_value("auto_learn", false)
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir) if out_dir.begins_with("user://") else out_dir)
			state = "hero"
		"hero":
			if hero_i >= heroes.size():
				quit()
				return false
			_start_hero(str(heroes[hero_i]))
			state = "settle"
			wait = 20
		"settle":
			wait -= 1
			if wait <= 0:
				state = "cast"
		"cast":
			_prep_cast()
			state = "run"
			frame_i = 0
			sheet_rows.append([])
			cast_t = 0.0
		"run":
			cast_t += delta
			if frame_i < offsets.size() and cast_t >= float(offsets[frame_i]):
				state = "grab"
				wait = 1
		"grab":
			wait -= 1
			if wait <= 0:
				sheet_rows[sheet_rows.size() - 1].append(_grab())
				frame_i += 1
				state = "run"
				if frame_i >= offsets.size():
					skill_i += 1
					state = "settle2"
					wait = 12
		"settle2":
			wait -= 1
			if wait <= 0:
				if skill_i >= skill_idx.size():
					_save_sheet(str(heroes[hero_i]))
					arena.queue_free()
					hero_i += 1
					skill_i = 0
					sheet_rows = []
					state = "teardown"
					wait = 5
				else:
					state = "cast"
		"teardown":
			wait -= 1
			if wait <= 0:
				state = "hero"
	return false


func _start_hero(hid: String) -> void:
	Engine.time_scale = 1.0
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start(hid)
	arena.wave_timer = 99999.0
	arena.cam_set_locked(true)
	for h in arena.heroes:
		if h != arena.player:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	for u in arena.units:
		if u != arena.player and u.kind in ["minion", "ranged_minion", "super_minion"]:
			u.process_mode = Node.PROCESS_MODE_DISABLED
	var p = arena.player
	p.global_position = Vector3(0, 0, 4)
	p.max_all_skills()
	for h in arena.heroes:
		if h.team != p.team:
			dummy = h
			break
	dummy.global_position = Vector3(5.5, 0, 4)
	dummy.max_hp = 1000000.0
	dummy.hp = 1000000.0
	# a second enemy and an ally for splash / heal / chain readability
	var extra = 0
	for h in arena.heroes:
		if h != dummy and h != p:
			if h.team != p.team and extra < 2:
				h.global_position = Vector3(7.0 + extra * 1.5, 0, 2.2 + extra * 3.2)
				h.max_hp = 1000000.0
				h.hp = 1000000.0
				extra += 1
			elif h.team == p.team and h.global_position.x < 100:
				h.global_position = Vector3(-2.5, 0, 6.5)
	Engine.time_scale = tscale


func _prep_cast() -> void:
	var p = arena.player
	p.global_position = Vector3(0, 0, 4)
	p.sanity = 100.0
	p.dead = false
	p.hp = p.max_hp
	for s in p.skills:
		s["cd_left"] = 0.0
		s.erase("recast_left")
	var idx: int = int(skill_idx[skill_i])
	p.move_target = null
	p.attack_target = null
	var pt = Vector3(5.5, 0, 4)
	if not p.cast_skill(idx, pt):
		print("cast failed ", p.hero_data["id"], " ", idx)
	arena.camera.global_position = Vector3(1.5, 17, 14.5)
	arena.camera.look_at(Vector3(2.8, 0, 3.5))


func _grab() -> Image:
	var img = root.get_texture().get_image()
	var c = arena.camera.unproject_position(Vector3(2.8, 0.5, 4.0))
	var r = Rect2i(Vector2i(int(c.x) - CROP.x / 2, int(c.y) - CROP.y / 2 - 20), CROP)
	r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	return img.get_region(r)


func _save_sheet(hid: String) -> void:
	var cols = offsets.size()
	var n = sheet_rows.size()
	var sheet = Image.create(CROP.x * cols, CROP.y * n, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.1, 0.1, 0.1))
	for r in n:
		for c in sheet_rows[r].size():
			var im: Image = sheet_rows[r][c]
			im.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(c * CROP.x, r * CROP.y))
	var path = "%s/%s.png" % [out_dir, hid]
	sheet.save_png(path)
	print("saved ", path)
