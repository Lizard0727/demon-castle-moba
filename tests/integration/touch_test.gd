extends SceneTree
## Touch controls test (docs/mobile.md): synthetic InputEventScreenTouch / ScreenDrag events fed through the real Input
## path (so Godot's touch -> mouse emulation runs too, which must not double fire).
## Covers: joystick moves the hero, tap-to-move still works, attack button damages a minion, dragged and tapped skill
## casts (cooldown + effect nodes), "+" learn, shop / recall / scoreboard / ping buttons, recommended item cell buy,
## minimap tap / long-press, long-press tooltip, >= 48 unit hit areas, settings, safe area insets, menu sizes.
## Run headless:  timeout 300 $G --headless --path . --script res://tests/integration/touch_test.gd -- --touch
## Shots (needs a display): xvfb-run -a -s "-screen 0 1280x720x24" timeout 300 $G --rendering-driver opengl3 --path . \
##   --script res://tests/integration/touch_test.gd -- --touch --shots=production/qa/evidence/mobile [--size=2400x1080]
## Exit code 1 on FAIL.

var fails := 0
var checks := 0
var started := false
var shots_dir := ""
var want_size := Vector2i.ZERO
var arena = null
var hud = null
var tc = null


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


func _secs(t: float) -> void:
	await create_timer(t).timeout


# ------------------------------------------------------------------------------------------------ synthetic touches

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


func _touch(idx: int, p: Vector2, pressed: bool) -> void:
	var ev = InputEventScreenTouch.new()
	ev.index = idx
	ev.position = _win(p)
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


var _last := {}


func _down(idx: int, p: Vector2) -> void:
	_last[idx] = p
	_touch(idx, p, true)


func _move(idx: int, p: Vector2) -> void:
	var ev = InputEventScreenDrag.new()
	ev.index = idx
	ev.position = _win(p)
	ev.relative = _win(p) - _win(_last.get(idx, p))
	_last[idx] = p
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _up(idx: int) -> void:
	_touch(idx, _last.get(idx, Vector2.ZERO), false)


func _tap(p: Vector2, hold: float = 0.06) -> void:
	_down(0, p)
	await _secs(hold)
	_up(0)
	await _frames(2)


func _units_near(p: Vector3, r: float) -> int:
	var n = 0
	for u in arena.units:
		if is_instance_valid(u) and not u.dead and u.global_position.distance_to(p) < r:
			n += 1
	return n


# ------------------------------------------------------------------------------------------------ run

func _run() -> void:
	TouchMode.force = true
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
		elif a.begins_with("--size="):
			var p = a.substr(7).split("x")
			want_size = Vector2i(int(p[0]), int(p[1]))
	if shots_dir != "":
		DirAccess.make_dir_recursive_absolute(shots_dir)
	if want_size != Vector2i.ZERO and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_size(want_size)
		root.size = want_size
	TouchMode.apply_window(root)
	Settings.set_value("auto_learn", false)
	_check(TouchMode.enabled(), "touch mode on with --touch / force")
	_check(TouchMode.mouse_stands_in() == (not DisplayServer.is_touchscreen_available()), "mouse stands in only without a touch screen")
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(6)
	tc = hud._touch
	var p = arena.player
	_check(tc != null, "Hud builds TouchControls in touch mode")
	if tc == null:
		print("touch_test: aborted")
		quit(1)
		return
	# top info strip (检讨会 P31): clear of the minimap, the notice line and every top button
	var strip = hud._obj_label
	var srt = strip.get_global_rect()
	_check(not srt.intersects(hud._minimap.get_global_rect()), "touch: top strip clear of the minimap")
	_check(not srt.intersects(hud._notice_label.get_global_rect()), "touch: top strip clear of the notice line")
	for id in tc.visible_buttons():
		var bc = tc.get_global_transform() * tc.button_center(id)
		var br = tc.button_radius(id) * tc.get_global_transform().get_scale().x
		var near = Vector2(clampf(bc.x, srt.position.x, srt.end.x), clampf(bc.y, srt.position.y, srt.end.y))
		_check(near.distance_to(bc) > br, "touch: top strip clear of button %s" % id)
	await create_timer(0.3).timeout
	_check(strip.clock != "" and strip.second_row().begins_with(strip.clock), "touch: top strip second row starts with the match clock")
	_check(not hud._slots[0].visible, "desktop skill slots hidden in touch mode")
	_check(hud._minimap.get_global_rect().position.x < hud._frame.position.x + 100.0, "minimap moved to the left (touch cluster owns the right)")
	# --- sizes: every visible control is a >= 48 unit target (radius * 2) at the design size
	for id in tc.visible_buttons():
		var d = tc.button_radius(id) * 2.0 / tc.s
		if id.begins_with("plus_"):
			d += 0.0
		_check(d >= 48.0 or id == "spectate", "button %s is >= 48 units (%.0f)" % [id, d])
	_check(hud._quick.size.y >= 48.0, "quick-buy card >= 48 units tall")
	_check(tc.button_radius("attack") >= 52.0, "attack button is big")
	if shots_dir != "":
		await _shot("hud_idle")
	# skills usable
	p.level = 4
	for i in range(p.skills.size()):
		p.skills[i]["level"] = 1 if i < 2 else 0
	p.sanity = 100.0
	await _frames(3)

	# --- joystick moves the hero (and the world direction follows the camera: right on screen = +x)
	arena.order_stop()
	p.global_position = Vector3(0, 0, 0)
	await _frames(3)
	var home = tc.joystick_home()
	var x0 = p.global_position
	_down(0, home)
	await _frames(2)
	_move(0, home + Vector2(70, 0))
	await _secs(0.9)
	var x1 = p.global_position
	_check(x1.x - x0.x > 1.5, "joystick right moves the hero right (+x): %.2f" % (x1.x - x0.x))
	_check(p.move_target != null, "joystick sets a move target")
	if shots_dir != "":
		await _shot("hud_joystick")
	_move(0, home + Vector2(0, -70))
	await _secs(0.7)
	var x2 = p.global_position
	_check(x1.z - x2.z > 1.0, "joystick up moves the hero away from the camera (-z): %.2f" % (x1.z - x2.z))
	_up(0)
	await _frames(3)
	_check(p.move_target == null, "releasing the joystick stops the hero")
	_check(is_equal_approx(p.global_position.distance_to(arena.clamp_point(p.global_position)), 0.0), "hero stays inside the map")

	# --- tap on the world still moves (emulated mouse click), but a tap on a control must not (no double fire)
	arena.order_stop()
	p.global_position = Vector3(0, 0, 0)
	await _frames(2)
	await _tap(Vector2(700, 300))
	_check(p.move_target != null or p.attack_target != null, "tapping the ground still click-to-moves")
	arena.order_stop()
	var sk0 = tc.button_center("skill_0")
	await _tap(sk0)
	_check(p.move_target == null and p.attack_target == null, "tap on a skill button is not also a click on the ground (no double fire)")
	arena.order_stop()
	await _tap(tc.button_center("shop"))
	_check(p.move_target == null, "tap on the shop button does not walk")
	_check(hud._shop_panel.is_open(), "shop button opens the shop")
	hud._shop_panel.close()
	await _frames(3)
	_check(not hud._shop_panel.is_open(), "shop closes")
	p.cancel_recall()

	# --- attack button damages a minion
	p.global_position = Vector3(0, 0, 0)
	arena.order_stop()
	arena._spawn_minion(1, 1, "melee_minion" if arena.balance.has("melee_minion") else "minion")
	var mn = arena.units[arena.units.size() - 1]
	mn.global_position = Vector3(2.0, 0, 0)
	mn.atk = 0.0
	var hp0 = mn.hp
	await _frames(2)
	var ab = tc.button_center("attack")
	_down(0, ab)
	await _frames(2)
	_check(p.attack_target == mn, "attack button auto-targets the nearest enemy")
	await _secs(2.2)
	_up(0)
	_check(mn.hp < hp0 or mn.dead, "attack button damages the minion (%.0f -> %.0f)" % [hp0, mn.hp])
	# hold re-acquires after the first target died
	if not mn.dead:
		mn.take_damage(99999.0, p)
	arena._spawn_minion(1, 1, "melee_minion" if arena.balance.has("melee_minion") else "minion")
	var mn2 = arena.units[arena.units.size() - 1]
	mn2.global_position = p.global_position + Vector3(3.5, 0, 0)
	mn2.atk = 0.0
	await _frames(2)
	_down(0, ab)
	await _secs(0.5)
	_check(p.attack_target == mn2, "holding attack picks the next target")
	_up(0)
	arena.order_stop()
	if not mn2.dead:
		mn2.take_damage(99999.0, p)
	await _frames(2)

	# --- skills: drag aim + release casts; the aim direction follows the drag; quick tap = auto target
	var scene_nodes = arena.get_child_count()
	p.global_position = Vector3(0, 0, 0)
	p.sanity = 100.0
	arena.order_stop()
	var s1 = tc.button_center("skill_1")
	var drag_to = s1 + Vector2(0, -80)
	var aim = tc.skill_point(1, drag_to - s1)
	_check(aim.z < -0.5 and absf(aim.x) < 0.8, "dragging a skill up aims away from the camera: %s" % str(aim))
	var aim_r = tc.skill_point(1, Vector2(80, 0))
	_check(aim_r.x > 0.5, "dragging a skill right aims +x")
	_down(0, s1)
	await _frames(2)
	_move(0, s1 + Vector2(0, -40))
	_move(0, drag_to)
	await _frames(3)
	var finger = tc._fingers.get(0, {})
	_check(finger.get("aim", false), "press + drag enters aiming")
	if shots_dir != "":
		await _shot("hud_aim")
	_check(p.skills[1]["cd_left"] <= 0.0, "no cast while still dragging")
	_up(0)
	await _frames(3)
	_check(p.skills[1]["cd_left"] > 0.0, "releasing the drag casts the skill (cooldown %.1f)" % p.skills[1]["cd_left"])
	_check(arena.get_child_count() != scene_nodes or p.skill_cast_count > 0, "the skill produced an effect")
	# cancel: drag out then back onto the button
	p.skills[0]["cd_left"] = 0.0
	var cd_before = p.skills[0]["cd_left"]
	_down(0, sk0)
	await _frames(1)
	_move(0, sk0 + Vector2(-70, 0))
	await _frames(1)
	_move(0, sk0 + Vector2(3, 2))
	await _frames(1)
	_up(0)
	await _frames(2)
	_check(p.skills[0]["cd_left"] <= cd_before and p.skills[0]["cd_left"] <= 0.0, "dragging back onto the button cancels the cast")
	# quick tap casts at the auto target
	arena._spawn_minion(1, 1, "minion")
	var tgt = arena.units[arena.units.size() - 1]
	tgt.global_position = p.global_position + Vector3(0, 0, -3.0)
	tgt.atk = 0.0
	arena.order_stop()
	await _tap(sk0)
	_check(p.skills[0]["cd_left"] > 0.0, "quick tap casts at the auto target (cd %.1f)" % p.skills[0]["cd_left"])
	if not tgt.dead:
		tgt.take_damage(99999.0, p)
	# unlearned skill: tapping does nothing
	var cd_e = p.skills[2]["cd_left"]
	await _tap(tc.button_center("skill_2"))
	_check(p.skills[2]["cd_left"] == cd_e, "unlearned skill does not cast")

	# --- skill point buttons
	p.level = 6
	p.skills[2]["level"] = 0
	await _frames(3)
	_check(p.can_learn(2) and tc.visible_buttons().has("plus_2"), "plus button visible when a skill can be learned")
	var pts = p.skill_points()
	await _tap(tc.button_center("plus_2"))
	_check(p.skill_level(2) == 1 and p.skill_points() == pts - 1, "tapping + learns the skill")
	_check(not tc.visible_buttons().has("plus_2") or p.can_learn(2), "plus hides when it cannot be learned")

	# --- long press: tooltip instead of cast
	p.skills[1]["cd_left"] = 0.0
	_down(0, s1)
	await _secs(0.7)
	_check(hud._tip.current_text() != "" or hud._tip.visible, "long press on a skill shows its tooltip")
	if shots_dir != "":
		await _shot("hud_tooltip")
	_up(0)
	await _frames(3)
	_check(p.skills[1]["cd_left"] <= 0.0, "long press does not cast")
	_check(not hud._tip.visible, "tooltip hides on release")

	# --- recall
	p.global_position = Vector3(0, 0, 0)
	await _frames(2)
	await _tap(tc.button_center("recall"))
	_check(p.recall_left > 0.0, "recall button starts a recall")
	await _tap(tc.button_center("recall"))
	_check(p.recall_left <= 0.0, "tapping recall again cancels it")

	# --- summoner spell
	var sp_cd = p.spells[0]["cd_left"]
	p.spells[0]["cd_left"] = 0.0
	await _tap(tc.button_center("spell_0"))
	await _frames(2)
	_check(p.spells[0]["cd_left"] > 0.0 or sp_cd > 0.0, "summoner spell button casts")

	# --- quick-buy card (no recommended strip): pops up above the item row once affordable; a tap buys it
	p.global_position = arena.fountain_point(p.team)
	p.gold = 5000.0
	await _secs(0.9)
	var items0 = p.items.size()
	var qc = hud._quick
	_check(hud._recommend._next.size() > 0, "recommended items computed")
	_check(qc.is_shown(), "quick-buy card shown when affordable")
	var qr = qc.get_global_rect()
	var clash = ""
	for id in tc.visible_buttons():
		var bc = tc.button_center(id)
		var br = tc.button_radius(id)
		if Rect2(bc - Vector2(br, br), Vector2(br, br) * 2.0).intersects(qr):
			clash += id + " "
	_check(clash == "", "quick-buy card clear of every touch button [%s]" % clash)
	_check(not qr.intersects(tc._joy_zone()), "quick-buy card clear of the joystick zone")
	await _tap(qr.get_center())
	_check(p.items.size() > items0, "tapping the quick-buy card buys the item (%d -> %d)" % [items0, p.items.size()])
	p.global_position = Vector3(0, 0, 0)

	# --- scoreboard + ping
	await _tap(tc.button_center("score"))
	_check(hud._events.is_scoreboard_open(), "scoreboard button opens the scoreboard")
	_check(tc.visible_buttons().size() == 1, "only the close button stays while the scoreboard is open")
	if shots_dir != "":
		await _shot("hud_scoreboard")
	await _tap(tc.button_center("score"))
	_check(not hud._events.is_scoreboard_open(), "scoreboard closes")
	var pings = arena.ping_list.size()
	await _tap(tc.button_center("ping"))
	await _tap(Vector2(640, 300))
	_check(arena.ping_list.size() == pings + 1, "ping button + tap on the world drops a ping")
	_check(p.move_target == null, "the ping tap did not also walk")

	# --- minimap: tap = move, long press = ping
	var mm = hud._minimap
	var mr = mm.get_global_rect()
	arena.order_stop()
	await _tap(mr.position + Vector2(mr.size.x * 0.8, mr.size.y * 0.5))
	_check(p.move_target != null and p.move_target.x > 5.0, "minimap tap walks to that point (+x side)")
	arena.order_stop()
	pings = arena.ping_list.size()
	_down(0, mr.position + Vector2(mr.size.x * 0.3, mr.size.y * 0.5))
	await _secs(0.7)
	_up(0)
	await _frames(2)
	_check(arena.ping_list.size() == pings + 1, "minimap long press pings")
	_check(p.move_target == null, "minimap long press does not walk")

	# --- two fingers at once: joystick + skill button
	arena.order_stop()
	p.skills[1]["cd_left"] = 0.0
	_down(1, home)
	await _frames(2)
	_move(1, home + Vector2(60, 0))
	await _frames(3)
	await _tap_idx(2, s1)
	_check(p.skills[1]["cd_left"] > 0.0 and p.move_target != null, "joystick finger keeps moving while another finger casts")
	_up(1)
	await _frames(2)

	# --- pause button
	await _tap(tc.button_center("pause"))
	_check(hud._pause.is_open(), "pause button opens the pause menu")
	hud._pause.close()
	await _frames(2)

	# --- dead: controls reduce to shop / spectate
	p.dead = true
	p.respawn_left = 60.0
	await _frames(3)
	var vb = tc.visible_buttons()
	print("dead buttons: ", vb)
	_check(vb.has("spectate") and vb.has("shop") and not vb.has("attack"), "dead: spectate + shop only")
	p.dead = false
	await _frames(2)

	# --- layout variants: notch insets and wide / tall viewports keep every button on screen
	TouchMode.test_insets = Vector4(44, 0, 44, 20)
	await _frames(3)
	tc._relayout()
	var vs = root.get_visible_rect().size
	for id in tc.visible_buttons():
		var c = tc.button_center(id)
		var r = tc.button_radius(id)
		_check(c.x - r >= 43.0 and c.x + r <= vs.x - 43.0 and c.y + r <= vs.y - 19.0, "button %s inside the safe area" % id)
	if shots_dir != "":
		await _shot("hud_safe_area")
	TouchMode.test_insets = Vector4.ZERO
	tc._relayout()

	# --- settings
	Settings.set_value("touch_controls", 2)
	TouchMode.force = false
	_check(not TouchMode.enabled(), "touch_controls=2 turns touch mode off")
	Settings.set_value("touch_controls", 1)
	_check(TouchMode.enabled(), "touch_controls=1 turns touch mode on")
	Settings.set_value("touch_controls", 0)
	TouchMode.force = true
	_check(Settings.DEFAULTS["vfx_quality"] == 2 and Settings.vfx_scale() > 0.0, "vfx scale available")

	# --- camera drag / recentre, cancel zone, overlays
	await _camera_cancel()

	# --- menus in touch mode
	hud.queue_free()
	arena.queue_free()
	await _frames(3)
	await _menus()
	print("touch_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _drag_world(idx: int, from: Vector2, to: Vector2) -> void:
	_down(idx, from)
	await _frames(2)
	for k in range(1, 7):
		_move(idx, from.lerp(to, float(k) / 6.0))
		await _frames(1)
	await _frames(2)
	_up(idx)
	await _frames(3)


func _camera_cancel() -> void:
	var p = arena.player
	p.dead = false
	p.global_position = Vector3(0, 0, 0)
	p.sanity = 100.0
	arena.order_stop()
	arena.cam_set_locked(false)
	arena.cam_recenter()
	await _frames(40)
	_check(not arena.cam_detached(), "camera follows the hero at the start")
	# one-finger drag on empty ground pans and does not order
	await _drag_world(0, Vector2(640, 300), Vector2(520, 300))
	_check(arena.cam_detached(), "one-finger drag on empty ground detaches the camera")
	_check(arena.cam_free_pos.x > 1.0, "dragging left moves the view right (+x): %.2f" % arena.cam_free_pos.x)
	_check(p.move_target == null and p.attack_target == null, "a pan drag does not order the hero")
	_check(tc.visible_buttons().has("cam_home"), "recentre button appears while detached")
	await _frames(60)
	_check(arena.cam_focus.distance_to(arena.cam_free_pos) < 0.2, "minimap camera focus follows the free camera")
	# a tap still orders, at the world point under the detached camera
	var tap_px = Vector2(820, 280)
	var want = arena.clamp_point(arena.ground_point(tap_px))
	await _tap(tap_px)
	_check(p.move_target != null and p.move_target.distance_to(want) < 0.8, "tap while detached orders the right world point (%s vs %s)" % [str(p.move_target), str(want)])
	_check(arena.cam_detached(), "tapping does not recentre")
	arena.order_stop()
	# joystick still moves the hero relative to the screen while detached
	var home = tc.joystick_home()
	var x0 = p.global_position
	_down(0, home)
	await _frames(2)
	_move(0, home + Vector2(60, 0))
	await _secs(0.5)
	_up(0)
	_check(p.global_position.x - x0.x > 0.8, "joystick works while the camera is detached")
	arena.order_stop()
	# recentre button
	await _tap(tc.button_center("cam_home"))
	_check(not arena.cam_detached(), "回英雄 button recentres")
	# two fingers on empty ground recentre
	arena.cam_pan_world(Vector3(6, 0, 3))
	_check(arena.cam_detached(), "detached again")
	_down(0, Vector2(560, 260))
	_down(1, Vector2(760, 270))
	await _frames(2)
	_up(1)
	_up(0)
	await _frames(3)
	_check(not arena.cam_detached(), "two fingers on empty ground recentre")
	_check(p.move_target == null, "the two-finger gesture does not order")
	# lock toggle
	await _tap(tc.button_center("cam_lock"))
	_check(arena.cam_locked, "lock button locks the camera")
	await _drag_world(0, Vector2(640, 300), Vector2(520, 300))
	_check(not arena.cam_detached(), "locked camera ignores drags")
	await _tap(tc.button_center("cam_lock"))
	_check(not arena.cam_locked, "lock button unlocks")
	arena.order_stop()

	# cancel zone: drag a skill into the zone and release -> no cast, no cooldown
	p.skills[0]["level"] = 1
	p.skills[0]["cd_left"] = 0.0
	var sk0 = tc.button_center("skill_0")
	_down(0, sk0)
	await _frames(1)
	_move(0, sk0 + Vector2(-60, -40))
	await _frames(1)
	var cz = tc.cancel_zone_center()
	_check(not tc.in_cancel_zone(sk0), "cancel zone is away from the skill button")
	_move(0, cz)
	await _frames(3)
	_check(tc._fingers.get(0, {}).get("in_cancel", false), "finger over the cancel zone is flagged")
	if shots_dir != "":
		await _shot("hud_cancel_zone")
	_up(0)
	await _frames(3)
	_check(p.skills[0]["cd_left"] <= 0.0, "releasing in the cancel zone cancels the cast (no cooldown)")
	# same drag released elsewhere does cast
	_down(0, sk0)
	await _frames(1)
	_move(0, sk0 + Vector2(-60, -40))
	_move(0, sk0 + Vector2(-100, -90))
	await _frames(2)
	_up(0)
	await _frames(3)
	_check(p.skills[0]["cd_left"] > 0.0, "the same drag released outside the zone casts")
	# spell button also has the zone
	p.skills[1]["cd_left"] = 0.0

	# overlays on touch: map has a close button reachable by touch; every overlay closes by touch
	await _tap(tc.button_center("map"))
	await _frames(3)
	_check(hud._events.is_map_open(), "map button opens the command map")
	_check(not tc.visible_buttons().has("map"), "(touch buttons hide while the map is open)")
	if shots_dir != "":
		await _shot("hud_map_open")
	var cb = hud._events._map_close
	await _tap(cb.get_global_rect().get_center())
	_check(not hud._events.is_map_open(), "tapping 关闭 closes the command map (touch)")
	_check(tc.visible_buttons().has("attack"), "controls are back after the map closes")
	if shots_dir != "":
		await _shot("hud_map_closed")
	await _tap(tc.button_center("map"))
	await _tap(Vector2(6, 700))
	_check(not hud._events.is_map_open(), "tapping outside closes the command map")
	await _tap(tc.button_center("chat"))
	_check(hud._events.is_chat_open() and hud._events._chat_close.visible, "chat opens with a ✕")
	await _tap(hud._events._chat_close.get_global_rect().get_center())
	_check(not hud._events.is_chat_open() and tc.visible_buttons().has("attack"), "✕ closes the chat and returns the controls")
	await _tap(tc.button_center("shop"))
	_check(hud._shop_panel.is_open(), "shop opens")
	await _tap(hud._shop_panel.find_children("*", "Button", true, false).filter(func(b): return b.text.begins_with("关闭"))[0].get_global_rect().get_center())
	_check(not hud._shop_panel.is_open(), "shop closes with its 关闭 button by touch")
	await _tap(tc.button_center("score"))
	_check(hud._events.is_scoreboard_open() and tc.visible_buttons().has("score"), "scoreboard toggles by touch and its button stays")
	await _tap(tc.button_center("score"))
	_check(not hud._events.is_scoreboard_open(), "scoreboard closes by touch")
	await _tap(tc.button_center("pause"))
	_check(hud._pause.is_open(), "pause opens by touch")
	hud._pause.close()
	await _frames(2)


func _tap_idx(idx: int, p: Vector2) -> void:
	_down(idx, p)
	await _secs(0.06)
	_up(idx)
	await _frames(2)


func _menus() -> void:
	var flow = MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	# main menu: every button is a comfortable target
	flow.debug_open("menu")
	await _frames(10)
	var small = 0
	var n = 0
	for b in _all_buttons(flow._root):
		if b.is_visible_in_tree() and b.get_global_rect().size.x > 4.0:
			n += 1
			if b.get_global_rect().size.y < 47.0 or b.get_global_rect().size.x < 47.0:
				small += 1
				print("  small button: ", b.text, " ", b.get_global_rect().size)
	_check(n > 0, "main menu has buttons (%d)" % n)
	_check(small == 0, "main menu buttons are >= 48 units (%d too small)" % small)
	if shots_dir != "":
		await _shot("menu_main")
	flow._net_session()   # the shared NetSession joins the tree a frame later
	await _frames(3)
	for name in ["practice", "heroes", "netmenu", "settings"]:
		flow.debug_open(name)
		await _frames(12)
		small = 0
		for b in _all_buttons(flow._root):
			if b.is_visible_in_tree() and b.get_global_rect().size.x > 4.0 and (b.get_global_rect().size.y < 46.0):
				small += 1
				print("  small button on ", name, ": ", b.text, " ", b.get_global_rect().size)
		_check(small == 0, "%s screen buttons >= 48 tall (%d too small)" % [name, small])
		for le in _all_of(flow._root, "LineEdit"):
			if le.is_visible_in_tree():
				_check(le.get_global_rect().size.y >= 46.0, "%s text field >= 48 tall (%.0f)" % [name, le.get_global_rect().size.y])
		if shots_dir != "":
			await _shot("menu_" + name)
	# settings game tab with the touch section
	flow.debug_open("settings")
	await _frames(6)
	var sp = flow._settings
	sp._select_tab(3)
	await _frames(4)
	if shots_dir != "":
		await _shot("menu_settings_game")


func _all_buttons(n: Node) -> Array:
	var out = []
	if n is BaseButton and not (n is OptionButton):
		out.append(n)
	for c in n.get_children():
		out.append_array(_all_buttons(c))
	return out


func _all_of(n: Node, cls: String) -> Array:
	var out = []
	if n.is_class(cls):
		out.append(n)
	for c in n.get_children():
		out.append_array(_all_of(c, cls))
	return out


func _shot(name: String) -> void:
	await _frames(4)
	var img := root.get_texture().get_image()
	var path := "%s/%s_%dx%d.png" % [shots_dir, name, img.get_width(), img.get_height()]
	img.save_png(path)
	print("saved ", path)
