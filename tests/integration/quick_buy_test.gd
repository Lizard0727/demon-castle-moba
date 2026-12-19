extends SceneTree
## Quick-buy card (HudQuickBuy, under the recommended-items strip; docs/controls.md 快速购买): pops up only once a
## recommended item is affordable (after a short delay, no flicker), buys on click, hides when gold runs short, the
## shop is open or the setting is off; stays at the right edge (clear of the screen centre, the strip cells, the kill
## feed, the minimap and the bar) at every HUD scale; every catalog item's text fits inside the card.
## Run: timeout 120 $G --headless --path . --script res://tests/integration/quick_buy_test.gd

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


func _secs(s: float) -> void:
	await create_timer(s).timeout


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


func _run() -> void:
	Settings.set_value("auto_learn", false)
	Settings.set_value("minimap_corner", 3)
	Settings.set_value("hud_scale", 1.0)
	Settings.set_value("show_recommend", true)
	Settings.set_value("quick_buy", true)
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	var p = arena.player
	for h in arena.heroes:
		if h != p:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	var q = hud._recommend.quick
	_check(q != null and q is HudQuickBuy, "quick-buy card exists under the recommend strip")
	p.items.clear()
	p.gold = 0.0
	hud._recommend._default_build = ["warden_plate"]   # coral_helm + hexbreaker -> 守狱铁衣
	await _secs(0.6)
	_check(not q.visible, "no gold: card hidden")

	# --- pops up only after the short delay once affordable
	p.gold = 5000.0
	await _frames(2)
	_check(not q._shown, "not shown on the very first affordable frame")
	await _secs(0.9)
	_check(q.visible and q._shown and q.entry != null, "affordable: card shown")
	_check(q.entry != null and str(q.entry["item"]["id"]) == "coral_helm", "offers the first recommended component")

	# --- layout: right edge only, clear of the centre, the cells, the feed, the minimap and the bar, at every scale
	for sc in [0.8, 1.0, 1.2]:
		Settings.set_value("hud_scale", sc)
		await _frames(3)
		var r = _rect(q)
		_check(r.position.x >= 1280.0 * 0.68, "scale %.1f: card at the right edge (x %.0f)" % [sc, r.position.x])
		_check(r.end.x <= 1280.0 and r.end.y <= 720.0, "scale %.1f: card on screen" % sc)
		_check(not r.intersects(Rect2(400, 120, 480, 480)), "scale %.1f: card clear of the screen centre (hero)" % sc)
		_check(not r.intersects(_rect(hud._minimap).grow(8.0)), "scale %.1f: card clear of the minimap" % sc)
		_check(not r.intersects(_rect(hud._bottom)), "scale %.1f: card clear of the bottom bar" % sc)
		for c in hud._recommend._cells:
			_check(not r.grow(6.0 * sc - 0.01).intersects(_rect(c)), "scale %.1f: card >= 6 px from a strip cell" % sc)
		var feed = hud._events._feed_box
		var feed_zone = Rect2(_rect(feed).position, Vector2(feed.size.x, hud._events.FEED_MAX_H))
		_check(not r.intersects(feed_zone), "scale %.1f: card clear of the kill feed column" % sc)
		_check(hud.blocks_point(r.get_center()), "scale %.1f: clicks on the card never reach the world" % sc)
	Settings.set_value("hud_scale", 1.0)
	await _frames(3)

	# --- no flicker while nothing changes
	var toggles = 0
	var was = q.visible
	for i in 60:
		await process_frame
		if q.visible != was:
			toggles += 1
			was = q.visible
	_check(toggles == 0, "card does not flicker (%d toggles)" % toggles)

	# --- click (release inside) buys; a right click does nothing
	var r0 = _rect(q)
	var g0 = p.gold
	_mouse(MOUSE_BUTTON_RIGHT, r0.get_center(), true)
	await _frames(1)
	_mouse(MOUSE_BUTTON_RIGHT, r0.get_center(), false)
	await _frames(2)
	_check(p.gold > g0 - 50.0 and p.move_target == null and p.items.is_empty(), "right click on the card buys nothing, walks nowhere (gold %.0f -> %.0f, move %s)" % [g0, p.gold, str(p.move_target)])
	_mouse(MOUSE_BUTTON_LEFT, r0.get_center(), true)
	await _frames(1)
	_mouse(MOUSE_BUTTON_LEFT, Vector2(640, 300), false)
	await _frames(2)
	_check(p.gold > g0 - 50.0 and p.items.is_empty(), "press on the card, release outside: buys nothing")
	_mouse(MOUSE_BUTTON_LEFT, r0.get_center(), true)
	await _frames(1)
	_mouse(MOUSE_BUTTON_LEFT, r0.get_center(), false)
	await _frames(2)
	var owned = p.items.map(func(it): return str(it["id"]))
	_check(p.gold < g0 - 50.0 and "coral_helm" in owned, "click on the card buys the shown item")
	_check(not q._shown, "card hides after the purchase")
	await _secs(0.8)
	_check(q._shown and q.entry != null and str(q.entry["item"]["id"]) == "hexbreaker", "the next affordable item pops up after the delay")

	# --- gold runs short: hides at once
	p.gold = 10.0
	await _secs(0.25)
	_check(not q.visible, "gold below the price: card hidden")

	# --- shop panel open / setting off: hidden
	p.gold = 5000.0
	hud._shop_panel.open()
	await _secs(0.8)
	_check(not q.visible, "shop open: card hidden")
	hud._shop_panel.close()
	await _secs(0.8)
	_check(q.visible, "shop closed: card back")
	Settings.set_value("quick_buy", false)
	await _secs(0.3)
	_check(not q.visible, "setting off: card hidden")
	Settings.set_value("quick_buy", true)

	# --- full inventory: only a 合成 (which frees its components) may show
	await _secs(0.8)
	p.items.clear()
	for it in arena.items_data:
		if p.items.size() < 6 and it.get("build_from", []).is_empty() and str(it["id"]) != "coral_helm" and str(it["id"]) != "hexbreaker":
			p.items.append(it)
	await _secs(0.8)
	_check(not q.visible, "inventory full and no recipe ready: card hidden")
	p.items.clear()

	# --- every catalog item: name / price / summary rows fit the card, at most 4 rows under the name
	var tw = HudQuickBuy.W - HudQuickBuy.PAD * 2.0 - HudQuickBuy.ICON - 8.0
	var font = load(GameData.FONT_PATH)
	var over = 0
	var rows_bad = 0
	for it in arena.items_data:
		var ls = q.body_lines(it, tw)
		if ls.size() > HudQuickBuy.TEXT_ROWS or ls.is_empty():
			rows_bad += 1
		for l in ls:
			if font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, l[1]).x > tw + 0.5:
				over += 1
		var price = "%d 金" % int(it["cost"])
		var pw = font.get_string_size(price, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var nm = q.fit(str(it["name"]), tw - pw - 8.0, 15)
		if font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 8.0 + pw > tw + 0.5:
			over += 1
	_check(over == 0, "every item's text fits the card width (%d overflow)" % over)
	_check(rows_bad == 0, "every item has 1-%d summary rows (%d bad)" % [HudQuickBuy.TEXT_ROWS, rows_bad])
	_check(q.fit("一二三四五六七八九十一二三四五六七八九十", 60.0, 12).ends_with("…"), "fit() cuts with an ellipsis")
	var wl = q.wrap_tokens(HudQuickBuy.tokenize("铁壁：生命低于 40% 时获得 320 护盾，并在 2 秒内受到的伤害降低 20%。"), 120.0, 11, 2)
	_check(wl.size() == 2 and wl[1].ends_with("…"), "wrap: two lines, the rest cut")
	var no_start_ok = true
	for ln in wl:
		if ln.length() > 0 and ln[0] in "，。、：；！？）":
			no_start_ok = false
	_check(no_start_ok, "wrap: no line starts with closing punctuation")

	print("quick_buy_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)
