extends SceneTree
## Text-overlap audit shots (death panel, kill banners, announcement, popups, attack-move ring); prints the rects.
##   ... --script res://tools/_audit/text_overlap_shots.gd -- --what=death|kills|kills_notice|cast|amove --out=FILE [--scale=1.2] [--kbsize=1.25] [--touch=1]
var out := "/home/user/shots/r2.jpg"
var what := "death"
var player_id := "harold"
var wait_frames := 5


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--what="): what = v
		elif a.begins_with("--player="): player_id = v
		elif a.begins_with("--wait="): wait_frames = int(v)
		elif a.begins_with("--scale="): Settings.set_value("hud_scale", float(v))
		elif a.begins_with("--kbsize="): Settings.set_value("kill_banner_size", float(v))
		elif a.begins_with("--kbpos="): Settings.set_value("kill_banner_pos", float(v))
		elif a.begins_with("--touch="):
			TouchMode.force = v == "1"
	TouchMode.apply_window(root)
	seed(7)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _ev(v, k, vt, kt, extra := {}) -> Dictionary:
	var d = {"victim_slot": v, "victim_team": vt, "killer_slot": k, "killer_team": kt, "assists": [], "streak": 0, "multikill": 0,
		"first_blood": false, "shutdown": false, "ace": false, "killer_kind": "hero", "killer_name": "", "bounty": 0, "gold": 0}
	d.merge(extra, true)
	return d


func _run() -> void:
	Settings.set_value("auto_learn", false)
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var cfg: Dictionary = arena._default_config(player_id)
	cfg["seed"] = 7
	arena.start(cfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	var p = arena.player
	p.level = 12
	p.gold = 2500
	for h in arena.heroes:
		if h != p:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	arena.wave_timer = 1.0e9
	p.global_position = Vector3(-6, 0, 2)
	arena.cam_recenter()
	await _frames(30)
	var ally = null
	var foe = null
	var foe2 = null
	for h in arena.heroes:
		if h != p and h.team == p.team and ally == null:
			ally = h
		elif h.team != p.team:
			if foe == null: foe = h
			elif foe2 == null: foe2 = h
	var a2 = null
	for h in arena.heroes:
		if h != p and h != ally and h.team == p.team:
			a2 = h
			break
	# a spectate target near the player (the camera follows it while dead)
	ally.global_position = p.global_position + Vector3(1.5, 0, 0.5)
	ally.process_mode = Node.PROCESS_MODE_INHERIT
	match what:
		"death", "death_tip":
			if what == "death_tip":
				hud._show_notice("系统推荐：潮汐连弩 → 破甲战靴 → 屠巨长弓 → 深潜者之牙 → 守狱铁衣 → 水银圣徽\n右侧推荐栏：按 1/2/3 购买推荐装备；按 P 打开商店可自定义，N 切换小地图位置", 8.0)
			arena.game_event.emit("kill", _ev(p.slot, foe.slot, p.team, foe.team, {"assists": [foe2.slot], "shutdown": true}))
			p.dead = true
			p.respawn_left = 15.0
			await _frames(3)
			arena.game_event.emit("kill", _ev(foe2.slot, ally.slot, foe2.team, p.team, {"assists": [a2.slot]}))
		"stack", "stack_nokill":
			hud._show_notice("黑潮来袭：黑暗中的理智流失加剧！", 6.0)
			arena.announcer.banner.emit("摧毁防御塔", "我方摧毁了敌方的外塔", Color(1.0, 0.8, 0.4), 3)
			if what == "stack":
				arena.game_event.emit("kill", _ev(foe.slot, p.slot, foe.team, p.team, {"multikill": 2, "assists": [ally.slot]}))
				arena.game_event.emit("kill", _ev(foe2.slot, ally.slot, foe2.team, p.team, {"assists": [a2.slot]}))
		"amove":
			arena.start_attack_move()
			arena._amove_hint.show_at(p.global_position + Vector3(0.8, 0, 0.3), arena._ctl("amove_cursor_radius", 2.2))
			arena.amove_pending = false   # keep the ring where it was put (no mouse in the harness)
		"cast_tele":
			p.skills[3]["cd_left"] = 0.0
			p.skills[3]["level"] = 1
			p.sanity = 100.0
			var ct = p.cast_time_of(3)
			ct = maxf(ct, 2.0)
			print("cast begins ", p._begin_cast_wait(3, p.global_position + Vector3(3, 0, 0), ct))
		"cast_cancel", "cast_cancel_dmg":
			p.skills[3]["cd_left"] = 0.0
			p.skills[3]["level"] = 1
			p.sanity = 100.0
			print("cast begins ", p._begin_cast_wait(3, p.global_position + Vector3(3, 0, 0), 2.0))
			await _frames(2)
			if what == "cast_cancel_dmg":
				for k in range(3):
					arena.spawn_popup(p.global_position + Vector3(0, 2.6, 0), str(120 + k * 37), Color(1, 0.4, 0.3))
			p.cancel_cast_wait(true)
			arena.spawn_popup(p.global_position + Vector3(0, 3.2, 0), "升级 13", Color(1, 1, 0.4))
			arena.spawn_popup(p.global_position + Vector3(0, 3.0, 0), "回城中断", Color(0.8, 0.8, 0.8))
			p.skills[2]["cd_left"] = 0.0
		"kills", "kills_notice":
			if what == "kills_notice":
				hud._show_notice("黑潮来袭：黑暗中的理智流失加剧！", 6.0)
			arena.game_event.emit("kill", _ev(foe.slot, p.slot, foe.team, p.team, {"first_blood": true, "shutdown": true, "multikill": 3, "streak": 5, "assists": [ally.slot, a2.slot]}))
			arena.game_event.emit("kill", _ev(a2.slot, foe2.slot, p.team, foe2.team, {"assists": [foe.slot]}))
			arena.game_event.emit("kill", _ev(foe2.slot, ally.slot, foe2.team, p.team, {"assists": [a2.slot]}))
			arena.game_event.emit("kill", _ev(foe.slot, a2.slot, foe.team, p.team, {}))
			arena.game_event.emit("kill", _ev(ally.slot, -1, p.team, foe.team, {"killer_kind": "tower", "killer_name": "防御塔"}))
	await _frames(wait_frames)
	_report(arena, hud, p)
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	if out.ends_with(".jpg"):
		img.save_jpg(out, 0.9)
	else:
		img.save_png(out)
	print("shot saved ", out, " ", img.get_size())
	quit(0)


func _report(arena, hud, p) -> void:
	var vh = root.get_visible_rect().size.y
	var kb = hud._events.kill_banner
	var r = kb._box.get_global_rect()
	var bb = hud._events._banner_box
	print("announce banner visible=%s a=%.2f rect %s min %s k %.2f" % [bb.is_visible_in_tree(), bb.modulate.a, bb.get_global_rect(), bb.get_combined_minimum_size(), hud._events._banner_k])
	print("notice rect ", hud._notice_label.get_global_rect(), " text=", hud._notice_label.text.length())
	if hud._events._dead_box.is_visible_in_tree():
		print("death panel ", hud._events._dead_box.get_global_rect())
	print("viewport ", root.get_visible_rect().size, " kill box ", r, " bottom_frac %.3f shown %d queued %d" % [(r.end.y) / vh, kb.visible_count(), kb.queued_count()])
	print("hero_top (frame-local) %.1f  limit %.1f  frame y %.1f" % [kb.hero_top(), kb.limit_bottom(), kb.get_global_rect().position.y])
	for c in kb._box.get_children():
		print("  row ", c.get_global_rect(), " min ", c.get_combined_minimum_size())
	var tgt = arena.camera_target()
	if tgt != null:
		var cam = arena.camera
		var top = cam.unproject_position(OverheadLayout.head_point(tgt, 0.9))
		print("camera target head-top screen y %.1f (frac %.3f)" % [top.y, top.y / vh])
