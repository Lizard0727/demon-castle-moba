extends SceneTree
## Desktop HUD layout + anti-misclick test (docs/hud-layout.md): bar height budget, hit-rect separation / minimum size at every HUD
## scale, nothing clickable above the skill keys or hugging the minimap, and clicks on any HUD panel never issue a world order.
## Also: camera zoom (wheel), drag sensitivity setting, minimap peek (click stays, hold snaps back), no edge scrolling.
## Run: timeout 120 $G --headless --path . --script res://tests/integration/hud_layout_test.gd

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


func _rect(c: Control) -> Rect2:
	return c.get_global_transform() * Rect2(Vector2.ZERO, c.size)


func _mouse(btn: int, p: Vector2, pressed: bool) -> void:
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


func _reset(p) -> void:
	arena.order_stop()
	p.move_target = null
	p.attack_target = null
	if hud._shop_panel.is_open():
		hud._shop_panel.close()
	p.cancel_recall()


func _run() -> void:
	Settings.set_value("auto_learn", false)
	Settings.set_value("minimap_corner", 3)
	Settings.set_value("hud_scale", 1.0)
	Settings.set_value("control_scheme", "lol")
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	var p = arena.player
	p.level = 6
	for h in arena.heroes:
		if h != p:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(10)

	# --- budget: bar <= 12% of the screen height, centred, minimap bottom right by default
	var bar = hud._bottom
	var br = _rect(bar)
	_check(br.size.y <= 720.0 * 0.121, "bar height %.1f within 12%% of 720" % br.size.y)
	_check(absf(br.get_center().x - 640.0) < 1.0 and absf(br.end.y - 720.0) < 1.0, "bar centred at the bottom")
	var mm = _rect(hud._minimap)
	_check(mm.end.x > 1200.0 and mm.end.y > 650.0, "minimap defaults to the bottom right")
	_check(mm.position.x > br.end.x, "minimap clear of the bar")
	_check(not (hud._recommend is Control), "no recommended-items strip on the battle HUD (LoL / Wild Rift style)")
	_check(arena.cam_zoom >= 1.25, "default camera is zoomed out >= 25%")

	# --- separation and hit sizes at every HUD scale
	for sc in [0.8, 1.0, 1.2]:
		Settings.set_value("hud_scale", sc)
		await _frames(3)
		var ctrls = []
		for c in hud.interactive_controls():
			if c.is_visible_in_tree():
				ctrls.append(c)
		_check(ctrls.size() >= 14, "scale %.1f: interactive controls found (%d)" % [sc, ctrls.size()])
		_check(_rect(bar).size.y <= 720.0 * 0.121 * (sc / 1.0) + 0.5 or sc <= 1.0, "scale %.1f: bar stays small" % sc)
		var plus = hud._extras._plus
		for i in ctrls.size():
			var a = ctrls[i]
			var ra = _rect(a)
			_check(ra.size.x >= 18.0 * sc - 0.5 and ra.size.y >= 18.0 * sc - 0.5, "scale %.1f: %s min hit size (%s)" % [sc, a.get_class(), str(ra.size)])
			for j in range(i + 1, ctrls.size()):
				var b = ctrls[j]
				var rb = _rect(b)
				if (a in plus and b in hud._slots) or (b in plus and a in hud._slots):
					continue   # a "+" button sits on its own skill slot by design
				var gap = maxf(maxf(rb.position.x - ra.end.x, ra.position.x - rb.end.x), maxf(rb.position.y - ra.end.y, ra.position.y - rb.end.y))
				_check(gap >= 6.0 * sc - 0.01, "scale %.1f: %s / %s gap %.1f >= 6" % [sc, a.get_class(), b.get_class(), gap])
		# nothing clickable in the strip right above the skill keys, nor hugging the minimap
		var sk0 = _rect(hud._slots[0])
		var sk3 = _rect(hud._slots[3])
		var above = Rect2(sk0.position.x, sk0.position.y - 30.0 * sc - 6.0, sk3.end.x - sk0.position.x, 30.0 * sc)
		var mmr = _rect(hud._minimap)
		for c in ctrls:
			if c == hud._minimap or c in hud._slots or c in plus:
				continue
			var rc = _rect(c)
			_check(not rc.intersects(above), "scale %.1f: %s not in the strip above the skill bar" % [sc, c.get_class()])
			_check(not rc.intersects(mmr.grow(8.0)), "scale %.1f: %s not within 8px of the minimap" % [sc, c.get_class()])
		_check(_rect(hud._btn_shop).position.distance_to(sk3.end) > 40.0, "scale %.1f: shop button away from the skills" % sc)
	Settings.set_value("hud_scale", 1.0)
	await _frames(3)

	# --- top info strip (检讨会 P31): clear of the score strip, kill feed, notice line and the minimap in every corner / scale
	var strip = hud._obj_label
	_check(strip != null and strip.is_visible_in_tree(), "top info strip shown")
	for corner in [0, 1, 2, 3]:
		Settings.set_value("minimap_corner", corner)
		for sc in [0.8, 1.0, 1.2]:
			Settings.set_value("hud_scale", sc)
			await _frames(3)
			var sr = _rect(strip)
			var vp = Rect2(Vector2.ZERO, Vector2(1280, 720))
			_check(vp.encloses(sr), "corner %d scale %.1f: top strip inside the frame" % [corner, sc])
			for o in [[hud._score, "score strip"], [hud._minimap, "minimap"], [hud._notice_label, "notice line"], [hud._events._feed_box, "kill feed"]]:
				_check(not sr.intersects(_rect(o[0])), "corner %d scale %.1f: top strip clear of the %s (%s vs %s)" % [corner, sc, o[1], sr, _rect(o[0])])
	Settings.set_value("minimap_corner", 3)
	Settings.set_value("hud_scale", 1.0)
	arena.team_kills[arena.player_team] = 7
	arena.team_towers[1 - arena.player_team] = 2
	await create_timer(0.3).timeout
	_check(strip.kills[0] == 7 and strip.towers[1] == 2, "top strip shows team kills / towers from the ally side")
	_check(strip.second_row().contains("深渊巨兽") and strip.second_row().contains("魔王"), "top strip second row: objective timers")
	arena.team_kills = [0, 0]
	arena.team_towers = [0, 0]

	# --- clicks on any HUD panel never issue a world order
	var targets = []
	for c in hud.interactive_controls():
		if c != hud._minimap and c != hud._quick and c.is_visible_in_tree():
			targets.append(c)   # the quick-buy card buys on a click and then hides: quick_buy_test covers its clicks
	targets.append(hud._plate)
	targets.append(hud._score)
	var bad = 0
	var tried = 0
	for c in targets:
		var r = _rect(c)
		for pt in [r.get_center(), r.position + Vector2(1.5, 1.5), r.end - Vector2(1.5, 1.5)]:
			for btn in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				_reset(p)
				await _click(btn, pt)
				tried += 1
				if p.move_target != null or p.attack_target != null:
					bad += 1
					print("  world order from click on ", c.get_class(), " at ", pt)
	_check(bad == 0, "no world order from %d clicks on HUD panels (%d bad)" % [tried, bad])
	# gaps between the bar's panels belong to the plate
	_reset(p)
	var gap_pt = _rect(bar).position + Vector2(HudBar.STAT_W + 3.0, 40.0)
	_check(hud.blocks_point(gap_pt), "bar gaps swallow clicks")
	await _click(MOUSE_BUTTON_LEFT, gap_pt)
	_check(p.move_target == null, "click in a bar gap does not walk")
	_reset(p)
	# a world click away from every panel still orders (sanity)
	await _click(MOUSE_BUTTON_LEFT, Vector2(640, 300))
	_check(p.move_target != null, "world click outside the HUD still walks")
	_reset(p)

	# --- press / release rules: a press on the quick-buy card that slides off buys nothing; release inside buys
	p.global_position = arena.fountain_point(p.team)
	p.gold = 5000.0
	await create_timer(0.9).timeout
	var qc = hud._quick
	_check(qc.is_shown(), "quick-buy card up once the next item is affordable")
	var n0 = p.gold
	var cr = _rect(qc)
	_mouse(MOUSE_BUTTON_LEFT, cr.get_center(), true)
	await _frames(1)
	_mouse(MOUSE_BUTTON_LEFT, Vector2(640, 300), false)
	await _frames(2)
	_check(p.gold > n0 - 50.0, "quick-buy card: press then release outside buys nothing")
	await _click(MOUSE_BUTTON_LEFT, cr.get_center())
	_check(p.gold < n0 - 50.0, "quick-buy card: click (release inside) buys")
	p.global_position = Vector3.ZERO
	_reset(p)

	# --- camera: wheel zoom, sensitivity, no edge scrolling, minimap peek
	var z0 = arena.cam_zoom
	_mouse(MOUSE_BUTTON_WHEEL_UP, Vector2(640, 300), true)
	await _frames(2)
	_check(arena.cam_zoom < z0, "wheel up zooms in")
	for i in 40:
		arena.cam_zoom_step(-1.0)
	_check(is_equal_approx(arena.cam_zoom, Arena.CAM_ZOOM_MAX), "zoom clamps at the max")
	for i in 80:
		arena.cam_zoom_step(1.0)
	_check(is_equal_approx(arena.cam_zoom, Arena.CAM_ZOOM_MIN), "zoom clamps at the min")
	arena.cam_zoom = 1.3
	_check(not Settings.DEFAULTS.has("camera_edge_pan") and not arena.has_method("_tick_edge_pan"), "edge scrolling removed")
	_check(float(Settings.DEFAULTS["cam_sensitivity"]) >= 1.5, "default drag sensitivity is raised")
	arena.cam_recenter()
	await _frames(3)
	Settings.set_value("cam_sensitivity", 1.0)
	arena.cam_pan_screen(Vector2(640, 360), Vector2(540, 360), arena.cam_gain())
	var d1 = arena.cam_free_pos.x - p.global_position.x
	arena.cam_recenter()
	Settings.set_value("cam_sensitivity", 2.0)
	arena.cam_pan_screen(Vector2(640, 360), Vector2(540, 360), arena.cam_gain())
	var d2 = arena.cam_free_pos.x - p.global_position.x
	_check(absf(d2) > absf(d1) * 1.8, "sensitivity 2x pans about twice as far (%.2f vs %.2f)" % [d2, d1])
	Settings.set_value("cam_sensitivity", Settings.DEFAULTS["cam_sensitivity"])
	arena.cam_recenter()
	var mr = _rect(hud._minimap)
	var inner = hud._minimap._rect()
	var spot = mr.position + inner.position + inner.size * Vector2(0.8, 0.5)
	# click (short): jump and stay
	_reset(p)
	var mt0 = p.move_target
	await _click(MOUSE_BUTTON_LEFT, spot)
	_check(arena.cam_detached(), "minimap click: camera jumps and stays")
	_check(p.move_target == mt0, "minimap left click does not move the hero")
	arena.cam_recenter()
	# hold: peek, snap back on release
	_mouse(MOUSE_BUTTON_LEFT, spot, true)
	await create_timer(0.5).timeout
	_check(arena.cam_detached(), "minimap hold: camera peeks")
	_mouse(MOUSE_BUTTON_LEFT, spot, false)
	await _frames(3)
	_check(not arena.cam_detached(), "minimap release after a hold: camera snaps back")
	# right click on the map keeps the old move-by-minimap order
	_reset(p)
	await _click(MOUSE_BUTTON_RIGHT, spot)
	_check(p.move_target != null, "minimap right click still moves (existing behaviour)")
	_reset(p)
	# middle press over the minimap must not start a camera drag
	_mouse(MOUSE_BUTTON_MIDDLE, spot, true)
	await _frames(1)
	_check(not arena._cam_drag, "middle press on the minimap is not stolen by the camera")
	_mouse(MOUSE_BUTTON_MIDDLE, spot, false)

	print("hud_layout_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


