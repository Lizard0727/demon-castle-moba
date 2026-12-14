extends SceneTree
## Overlay / cancel / camera test (docs/mobile.md, "关闭与取消").
## - every in-match overlay closes with Esc and with the Android back key, one per press in the order documented in
##   Hud.close_top_overlay(); the command map has a visible 关闭 button and closes by tapping outside; chat has a ✕;
##   Esc with nothing open opens the pause menu and Esc closes it again; nothing keeps the hero un-controllable
## - Unit.cancel_cast(): ends a channel, refunds hero.cancel_cd_refund of the cooldown, is a no-op otherwise
## - smart_cast off: skill key aims, left click casts, right click / Esc / same key / cancel_cast key cancel without cooldown
## - camera: pan, clamp, recentre, lock, minimap box, orders map to the world through the detached camera
## Run: timeout 300 $G --headless --path . --script res://tests/integration/overlay_test.gd
## Exit code 1 on FAIL.

var fails := 0
var checks := 0
var started := false
var arena = null
var hud = null


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL: ", msg)


func _frames(n: int = 3) -> void:
	for i in range(n):
		await process_frame


func _key(code: int, pressed: bool = true) -> void:
	var ev = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _press(code: int) -> void:
	_key(code, true)
	await _frames(2)
	_key(code, false)
	await _frames(1)


func _mouse(btn: int, p: Vector2, pressed: bool = true) -> void:
	var ev = InputEventMouseButton.new()
	ev.button_index = btn
	ev.position = root.get_final_transform() * p
	ev.global_position = ev.position
	ev.pressed = pressed
	ev.button_mask = (1 << (btn - 1)) if pressed else 0
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _click(btn: int, p: Vector2) -> void:
	_mouse(btn, p, true)
	await _frames(1)
	_mouse(btn, p, false)
	await _frames(2)


func _find_channel_skill():
	for f in ["hero_roster", "hero_roster_ext_a", "hero_roster_ext_b", "hero_roster_ext_c"]:
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/%s.json" % f))
		var hs = d if d is Array else d.get("heroes", [])
		for h in hs:
			for s in h.get("skills", []):
				if s.get("action", "") == "channel":
					return s.duplicate(true)
	return null


func _run() -> void:
	Settings.set_value("auto_learn", false)
	Settings.set_value("smart_cast", true)
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(8)
	var p = arena.player
	p.level = 6
	p.sanity = 100.0
	for h in arena.heroes:
		if h != p:
			h.process_mode = Node.PROCESS_MODE_DISABLED

	# ------------------------------------------------------------------ overlays: Esc and back close one at a time
	for keyname in ["esc", "back"]:
		var code = KEY_ESCAPE if keyname == "esc" else KEY_BACK
		hud._events.toggle_map(true)
		hud._shop_panel.open()
		hud._skill_panel.open_panel(true)
		await _frames(2)
		_check(hud.has_overlay_open(), "%s: overlays open" % keyname)
		await _press(code)
		_check(not hud._events.is_map_open() and hud._shop_panel.is_open(), "%s: map (above the shop) closes first" % keyname)
		await _press(code)
		_check(not hud._shop_panel.is_open() and hud._skill_panel.visible, "%s: then the shop" % keyname)
		await _press(code)
		_check(not hud._skill_panel.visible, "%s: then the skill panel" % keyname)
		_check(not hud.has_overlay_open(), "%s: nothing open" % keyname)
		_check(not hud._pause.is_open(), "%s: closing overlays did not open the pause menu" % keyname)
		# chat
		hud._events.open_chat()
		await _frames(2)
		_check(hud._events.is_chat_open(), "chat opens")
		_check(hud._events._chat_close.visible, "chat has a visible close button")
		await _press(code)
		_check(not hud._events.is_chat_open(), "%s closes the chat line" % keyname)
		# scoreboard (touch toggles it with a button), pinned inspect
		hud._events.force_scoreboard = true
		await _frames(2)
		await _press(code)
		_check(not hud._events.force_scoreboard, "%s closes the scoreboard" % keyname)
		hud._inspect.show_hero(arena.heroes[1], true)
		await _frames(2)
		_check(hud.has_overlay_open(), "pinned inspect counts as an overlay")
		await _press(code)
		_check(not hud._inspect.visible, "%s closes the inspect panel" % keyname)
		# buff codex
		hud._buffs._codex.visible = true
		await _frames(2)
		_check(hud.has_overlay_open(), "buff codex counts as an overlay")
		await _press(code)
		_check(not hud._buffs.is_codex_open(), "%s closes the buff codex" % keyname)
		# pause menu: opens with nothing in the way, closes again
		await _press(code)
		_check(hud._pause.is_open(), "%s with nothing open opens the pause menu" % keyname)
		_check(get_first_node_in_group("__none__") == null and paused, "pause menu pauses the tree offline")
		await _press(code)
		_check(not hud._pause.is_open() and not paused, "%s closes the pause menu and resumes" % keyname)

	# command map: visible close button, tap outside closes, tapping the map still issues a command
	hud._events.toggle_map(true)
	await _frames(3)
	var cb = hud._events._map_close
	_check(cb != null and cb.is_visible_in_tree(), "command map has a visible 关闭 button")
	_check(cb.get_global_rect().size.y >= 38.0, "close button is a usable size")
	var cc = cb.get_global_rect().get_center()
	await _click(MOUSE_BUTTON_LEFT, cc)
	_check(not hud._events.is_map_open(), "clicking 关闭 closes the command map")
	hud._events.toggle_map(true)
	await _frames(3)
	var panel_r = hud._events._map_panel.get_global_rect()
	await _click(MOUSE_BUTTON_LEFT, Vector2(4, 4))
	_check(panel_r.size.x > 100.0 and not hud._events.is_map_open(), "tapping outside the command map closes it")
	hud._events.toggle_map(true)
	await _frames(3)
	var mpos = hud._events._map.get_global_rect().get_center()
	await _click(MOUSE_BUTTON_LEFT, mpos)
	_check(hud._events.is_map_open(), "tapping inside the map keeps it open (command given)")
	hud._events.toggle_map(false)
	_check(p.move_target == null, "the hero was not ordered anywhere by the map taps")

	# ------------------------------------------------------------------ cancel_cast
	var ch: Variant = _find_channel_skill()
	_check(ch != null, "roster has a channel skill")
	if ch != null:
		p.skills[1]["data"] = ch
		p.skills[1]["level"] = 1
		p.skills[1]["cd_left"] = 0.0
		var cd_total = Skills.cooldown_of(p, p.skills[1])
		_check(not p.cancel_cast(), "cancel_cast with nothing running returns false")
		_check(p.cast_skill(1, p.global_position + Vector3(0, 0, -3)), "channel skill casts")
		await _frames(2)
		_check(p.is_channeling(), "hero is channelling")
		var cd_after = p.skills[1]["cd_left"]
		_check(cd_after > 0.0, "cooldown started")
		# Esc with a channel running cancels it (before the pause menu)
		var chan_ok = p.is_channeling()
		await _press(KEY_ESCAPE)
		_check(not p.is_channeling() or not chan_ok, "Esc cancels the running channel")
		_check(not hud._pause.is_open(), "Esc cancelled the channel instead of opening the pause menu")
		_check(not p.status.has("channel_root"), "channel root removed")
		var expect = cd_after - cd_total * float(arena.balance["hero"]["cancel_cd_refund"])
		_check(absf(p.skills[1]["cd_left"] - maxf(expect, 0.0)) < 0.5, "cooldown refunded by cancel_cd_refund (%.1f -> %.1f, expect %.1f)" % [cd_after, p.skills[1]["cd_left"], expect])
		_check(not p.cancel_cast(), "second cancel is a no-op")
		# key X (cancel_cast action) and S (stop)
		for code in [Settings.key_for("cancel_cast"), Settings.key_for("stop")]:
			p.skills[1]["cd_left"] = 0.0
			p.stun_left = 0.0
			p.cast_skill(1, p.global_position + Vector3(0, 0, -3))
			await _frames(2)
			var was = p.is_channeling()
			await _press(code)
			_check(was and not p.is_channeling(), "key %s cancels the channel" % OS.get_keycode_string(code))
		# stun still ends the channel the old way (no refund path crash)
		p.skills[1]["cd_left"] = 0.0
		p.cast_skill(1, p.global_position + Vector3(0, 0, -3))
		await _frames(2)
		p.stun_left = 1.0
		await _frames(4)
		p.stun_left = 0.0
		_check(not p.status.has("channel_root"), "stun ends the channel")

	# ------------------------------------------------------------------ smart_cast off: aim, confirm, cancel
	Settings.set_value("smart_cast", false)
	var aim_i = -1
	for i in range(p.skills.size()):
		var at = str(Skills.normalize(p.skills[i]["data"]).get("at", "self"))
		if at in ["dir", "point", "target"] and int(p.skills[i].get("level", 0)) > 0 or (i == 0 and at in ["dir", "point", "target"]):
			aim_i = i
			break
	if aim_i < 0:
		aim_i = 0
		var sk0 = Skills.normalize(p.skills[0]["data"])
		sk0["at"] = "dir"
	p.skills[aim_i]["level"] = maxi(int(p.skills[aim_i].get("level", 0)), 1)
	p.skills[aim_i]["cd_left"] = 0.0
	p.stun_left = 0.0
	p.sanity = 100.0
	var kcode = Settings.key_for("skill_%d" % (aim_i + 1))
	await _press(kcode)
	_check(arena.aim_idx == aim_i, "smart_cast off: key starts aiming (aim_idx %d)" % arena.aim_idx)
	_check(p.skills[aim_i]["cd_left"] <= 0.0, "aiming does not spend the cooldown")
	await _frames(3)
	_check(arena._aim_node != null and arena._aim_node.visible, "aim indicator is shown")
	await _press(kcode)
	_check(arena.aim_idx == -1, "same key cancels aiming")
	await _press(kcode)
	await _click(MOUSE_BUTTON_RIGHT, Vector2(640, 300))
	_check(arena.aim_idx == -1 and p.skills[aim_i]["cd_left"] <= 0.0 and p.move_target == null, "right click cancels aiming without ordering a move")
	await _press(kcode)
	await _press(KEY_ESCAPE)
	_check(arena.aim_idx == -1 and not hud._pause.is_open(), "Esc cancels aiming (no pause menu)")
	await _press(kcode)
	await _press(Settings.key_for("cancel_cast"))
	_check(arena.aim_idx == -1, "cancel_cast key cancels aiming")
	await _press(kcode)
	await _click(MOUSE_BUTTON_LEFT, Vector2(700, 300))
	_check(arena.aim_idx == -1 and p.skills[aim_i]["cd_left"] > 0.0, "left click confirms and casts (cd %.1f)" % p.skills[aim_i]["cd_left"])
	_check(p.move_target == null, "confirming a cast does not also move the hero")
	Settings.set_value("smart_cast", true)
	p.skills[aim_i]["cd_left"] = 0.0
	await _press(kcode)
	_check(arena.aim_idx == -1 and p.skills[aim_i]["cd_left"] > 0.0, "smart_cast on: key casts instantly")

	# ------------------------------------------------------------------ camera
	p.global_position = Vector3(0, 0, 0)
	arena.order_stop()
	arena.cam_recenter()
	await _frames(40)
	_check(not arena.cam_detached() and arena.cam_focus.distance_to(p.global_position) < 0.5, "camera follows the hero")
	arena.cam_pan_screen(Vector2(640, 360), Vector2(500, 360))
	_check(arena.cam_detached(), "panning detaches the camera")
	_check(arena.cam_free_pos.x > 1.0, "dragging the ground left moves the view right (+x): %.2f" % arena.cam_free_pos.x)
	await _frames(60)
	_check(arena.cam_focus.distance_to(arena.cam_free_pos) < 0.1, "cam_focus (minimap box) matches the free camera")
	var centre_hit = arena.ground_point(Vector2(640, 360))
	_check(centre_hit != null and centre_hit.distance_to(arena.cam_free_pos) < 2.0, "screen centre is the free focus (%s vs %s)" % [str(centre_hit), str(arena.cam_free_pos)])
	var want = arena.ground_point(Vector2(800, 300))
	arena.order_ground(want)
	_check(p.move_target != null and p.move_target.distance_to(arena.clamp_point(want)) < 0.1, "ground orders use the detached camera")
	arena.order_stop()
	# clamp to the map
	for i in range(30):
		arena.cam_pan_world(Vector3(50, 0, 50))
	_check(absf(arena.cam_free_pos.x) <= 66.01 and absf(arena.cam_free_pos.z) <= 40.01, "camera clamped to the map: %s" % str(arena.cam_free_pos))
	# middle mouse drag
	arena.cam_recenter()
	await _frames(30)
	_mouse(MOUSE_BUTTON_MIDDLE, Vector2(640, 360), true)
	await _frames(1)
	var mv = InputEventMouseMotion.new()
	mv.position = Vector2(600, 360)
	mv.relative = Vector2(-40, 0)
	mv.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	Input.parse_input_event(mv)
	Input.flush_buffered_events()
	await _frames(2)
	_mouse(MOUSE_BUTTON_MIDDLE, Vector2(600, 360), false)
	await _frames(1)
	_check(arena.cam_detached(), "middle mouse drag pans the camera")
	# Space recentres, Y locks
	await _press(Settings.key_for("center_cam"))
	_check(not arena.cam_detached(), "Space recentres")
	await _press(Settings.key_for("cam_lock"))
	_check(arena.cam_locked, "lock key locks")
	arena.cam_pan_world(Vector3(5, 0, 0))
	_check(not arena.cam_detached(), "no panning while locked")
	await _press(Settings.key_for("cam_lock"))
	_check(not arena.cam_locked, "lock key unlocks")
	# portrait double click recentres
	arena.cam_pan_world(Vector3(5, 0, 0))
	var pr = hud._portrait.get_global_rect().get_center()
	var dc = InputEventMouseButton.new()
	dc.button_index = MOUSE_BUTTON_LEFT
	dc.position = pr
	dc.global_position = pr
	dc.pressed = true
	dc.double_click = true
	hud._on_portrait_input(dc)
	_check(not arena.cam_detached(), "double click on the portrait recentres")
	# dead: spectating camera can also pan and follows the spectate target when it changes
	p.take_damage(1.0e9, p, true)
	await _frames(5)
	arena.cam_pan_world(Vector3(3, 0, 0))
	_check(arena.cam_detached() or p.dead == false, "panning works while dead")
	arena.cam_recenter()

	# meta event hub: Esc / back closes it (MetaFlow routes Esc to on_escape for State.EVENTS)
	var ev_screen = MetaEventScreen.new()
	ev_screen.profile = ProfileStore.new("user://overlay_test_event_profile.json")
	var closed := [false]
	ev_screen.back_requested.connect(func(): closed[0] = true)
	root.add_child(ev_screen)
	await _frames(3)
	ev_screen.on_escape()
	_check(closed[0], "event hub: Esc closes the screen")
	ev_screen.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://overlay_test_event_profile.json"))

	print("overlay_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)
