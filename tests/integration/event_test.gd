extends SceneTree
## Event system test (docs/events.md): LiveEvents calendar logic with an injected clock, mails, coupon, remote override
## validation, Updater.parse_events, and the UI (menu button + red dot, hub screen, claim, Esc).
##   godot --headless --path . --script res://tests/integration/event_test.gd
##   xvfb-run -a ... godot --rendering-driver opengl3 --path . --script res://tests/integration/event_test.gd -- [--touch] --shots=DIR

var fails := 0
var checks := 0
var shots := ""
var _started := false
const P := "user://event_test_profile.json"
const E := "ancient_chronicles"
var T0 := 0


func ok(name: String, cond: bool, info := "") -> void:
	checks += 1
	if not cond:
		fails += 1
	print(("  ok   " if cond else "  FAIL ") + name + " " + str(info))


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.get_slice("=", 1)


func _process(_d: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _frames(n: int = 3) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	await _frames(20)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shots)
	var img = root.get_viewport().get_texture().get_image()
	var suffix = "_touch" if TouchMode.enabled() else ""
	img.save_jpg(shots.path_join("event_%s%s.jpg" % [name, suffix]), 0.86)


func _rm() -> void:
	for s in ["", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(P + s))


func _fresh() -> ProfileStore:
	_rm()
	return ProfileStore.new(P)


## events.json with only 《太古异闻录》 (other shipped events, e.g. 《零界协议》, have their own test: event_nexus_test.gd).
func _evcfg() -> Dictionary:
	var c = (GameData.load_json(LiveEvents.CONFIG_PATH) as Dictionary).duplicate(true)
	c["events"] = (c["events"] as Array).filter(func(e): return str(e.get("id", "")) == E)
	return c


func _run() -> void:
	T0 = int(Time.get_unix_time_from_datetime_string("2026-12-10T10:00:00"))
	LiveEvents.config_override = _evcfg()
	var D = 86400
	ok("events.json loads, 7 rewards, caps", LiveEvents.all().size() == 1 and LiveEvents.days_of(LiveEvents.find(null, E)) == 7 and LiveEvents.caps().has("gold"))
	for r in LiveEvents.find(null, E)["rewards"]:
		ok("icon exists day %d" % int(r["day"]), ResourceLoader.exists(LiveEvents.icon_path(r)))
	ok("banner exists", ResourceLoader.exists(str(LiveEvents.find(null, E)["banner"])))
	# ---- calendar logic
	var p = _fresh()
	var ev = LiveEvents.find(p, E)
	var st = LiveEvents.status(p, ev, T0)
	ok("active, day 1 available", st["phase"] == "active" and st["can_claim"] and st["next_day"] == 1 and st["day_states"][0] == "available" and st["day_states"][1] == "locked")
	ok("red dot logic: claimable", LiveEvents.has_claimable(p, T0))
	var g0 = p.gold()
	var r = LiveEvents.claim(p, E, T0)
	ok("claim day 1 grants 300 gold", r["ok"] and r["day"] == 1 and p.gold() == g0 + 300)
	var r2 = LiveEvents.claim(p, E, T0 + 3600)
	ok("second claim same UTC day refused (idempotent)", not r2["ok"] and r2["error"] == "wait_next_day" and p.gold() == g0 + 300)
	ok("no red dot after claim", not LiveEvents.has_claimable(p, T0 + 3600))
	ok("waiting state on day 2", LiveEvents.status(p, ev, T0 + 100)["day_states"][1] == "waiting")
	# new UTC day (T0 is 10:00, +14h+ crosses midnight)
	var r3 = LiveEvents.claim(p, E, T0 + 15 * 3600)
	ok("next calendar day: day 2 (essence)", r3["ok"] and r3["day"] == 2 and r3["granted"]["essence"] == 20)
	# skip 3 days, claim one per day in order
	var t = T0 + 5 * D
	var r4 = LiveEvents.claim(p, E, t)
	ok("after skipped days only day 3 (no catch-up burst)", r4["ok"] and r4["day"] == 3 and LiveEvents.claimed_days(p, E) == [1, 2, 3])
	ok("still only one per day after a gap", not LiveEvents.claim(p, E, t + 60)["ok"])
	# clock rollback guard
	var back = LiveEvents.claim(p, E, T0)
	ok("clock rolled back: refused", not back["ok"] and LiveEvents.claimed_days(p, E).size() == 3)
	ok("effective now = max(local, last_seen)", LiveEvents.effective_now(p, T0) == t)
	var back2 = LiveEvents.claim(p, E, t - 2 * D)
	ok("rollback by 2 days: still refused", not back2["ok"])
	# persistence
	var q = ProfileStore.new(P)
	ok("claims + last_seen persist", LiveEvents.claimed_days(q, E) == [1, 2, 3] and LiveEvents.effective_now(q, T0) == t)
	ok("claim after reload same day refused", not LiveEvents.claim(q, E, t + 5)["ok"])
	for i in range(4, 8):
		t += D
		var rr = LiveEvents.claim(q, E, t)
		ok("claim day %d" % i, rr["ok"] and rr["day"] == i)
	ok("all claimed, day 8 refused", LiveEvents.claim(q, E, t + D)["error"] == "all_claimed")
	ok("day 7 grants coupon + summary mail", LiveEvents.coupons_left(q) == 1 and not Mailbox.find(q, "event-%s-done" % E).is_empty())
	ok("summary mail lists totals", str(Mailbox.find(q, "event-%s-done" % E)["body"]).contains("旧印 ×2300"), str(Mailbox.find(q, "event-%s-done" % E).get("body", "")))
	# ---- end date
	var p2 = _fresh()
	var endt = Mailbox.parse_time(ev["end"])
	ok("before start: upcoming", LiveEvents.status(p2, ev, Mailbox.parse_time(ev["start"]) - 10)["reason"] == "upcoming")
	var late = LiveEvents.claim(p2, E, endt + 10)
	ok("after end: claim locked", not late["ok"] and late["error"] == "ended" and p2.gold() == 2000)
	ok("ended but visible for 3 days, then hidden", LiveEvents.visible(p2, endt + 10).size() == 1 and LiveEvents.visible(p2, endt + 4 * D).is_empty())
	ok("last second before end still claims", LiveEvents.claim(p2, E, endt - 1)["ok"])
	ok("countdown text", LiveEvents.fmt_countdown(3 * D + 3725) == "3天 01:02:05")
	# relative events
	var cfg = _evcfg()
	cfg["events"][0]["relative_days"] = 10
	LiveEvents.config_override = cfg
	var p3 = _fresh()
	var e3 = LiveEvents.find(p3, E)
	LiveEvents.on_launch(p3, T0)
	var w = LiveEvents.window(p3, e3, T0 + 5 * D)
	ok("relative window anchors at first launch, 10 days", w["start"] == T0 and w["end"] == T0 + 10 * D)
	ok("relative: claim after window locked", not LiveEvents.claim(p3, E, T0 + 11 * D)["ok"] and LiveEvents.claim(p3, E, T0 + 9 * D)["ok"])
	LiveEvents.config_override = _evcfg()
	# ---- mails
	var p4 = _fresh()
	var d = LiveEvents.on_launch(p4, T0)
	ok("opening mail delivered once", d == ["event-%s-open" % E] and str(Mailbox.find(p4, d[0])["title"]) == "《太古异闻录》联动开启")
	ok("opening mail not repeated / not after delete", LiveEvents.on_launch(p4, T0 + 100).is_empty())
	Mailbox.mark_read(p4, d[0])
	Mailbox.delete(p4, d[0])
	ok("deleted opening mail not redelivered", LiveEvents.on_launch(p4, T0 + D).is_empty())
	# ---- coupon + featured
	var hero_id = ""
	for hid in MetaData.hero_ids():
		if not q.owns(hid):
			hero_id = hid
			break
	var fcfg = _evcfg()
	fcfg["events"][0]["featured"][0]["ids"] = [hero_id]
	LiveEvents.config_override = fcfg
	var base = MetaData.hero_price(hero_id)
	ok("coupon discounts featured hero 30%", q.hero_price(hero_id) == int(ceil(base * 0.7)) and LiveEvents.coupon_pct(q, hero_id) == 30, "%d vs %d" % [q.hero_price(hero_id), base])
	var other = ""
	for hid in MetaData.hero_ids():
		if hid != hero_id and not q.owns(hid):
			other = hid
			break
	ok("coupon does not touch other heroes", other == "" or q.hero_price(other) == MetaData.hero_price(other))
	q.data["gold"] = 99999
	var disc = q.hero_price(hero_id)
	ok("buy with coupon pays discounted price + consumes it", q.buy_hero(hero_id) and q.gold() == 99999 - disc and LiveEvents.coupons_left(q) == 0)
	var feats = LiveEvents.featured(q, LiveEvents.find(q, E))
	ok("featured: live + placeholders (未上线)", feats.size() == 3 and feats[0]["live"] and feats[0]["owned"] and feats[1]["live"] and feats[2]["live"])
	LiveEvents.config_override = _evcfg()
	# ---- atomic: failed save rolls back
	var p5 = _fresh()
	p5.path = "user://nonexistent_dir_zz/profile.json"
	var g5 = p5.gold()
	var fr = LiveEvents.claim(p5, E, T0)
	ok("failed save rolls back claim", not fr["ok"] and fr["error"] == "save_failed" and p5.gold() == g5 and LiveEvents.claimed_days(p5, E).is_empty())
	# ---- remote override
	_test_remote()
	await _test_ui()
	LiveEvents.config_override = {}
	_rm()
	print("event_test: %d checks, %d failures" % [checks, fails])
	quit(0 if fails == 0 else 1)


func _rev(over := {}) -> Dictionary:
	var e = {"id": "winter", "title": "冬至签到", "start": "2026-12-01", "end": "2027-01-30", "featured": [{"ids": ["x_hero"], "name": "某英雄"}],
		"rewards": [{"items": [{"type": "gold", "amount": 100}]}, {"items": [{"type": "essence", "amount": 10}]}, {"items": [{"type": "xp", "amount": 50}, {"type": "hero_coupon", "pct": 20}]}]}
	e.merge(over, true)
	return e


func _test_remote() -> void:
	var s = LiveEvents.sanitize_remote(_rev())
	ok("remote: valid event accepted", s["ok"] and s["event"]["rewards"].size() == 3 and s["event"]["rewards"][2]["day"] == 3)
	var big = _rev({"rewards": [{"items": [{"type": "gold", "amount": 999999}]}]})
	var sb = LiveEvents.sanitize_remote(big)
	ok("remote: amount clamped to cap", sb["ok"] and sb["event"]["rewards"][0]["items"][0]["amount"] == 3000)
	ok("remote: hero_pick_box / unknown type rejected", not LiveEvents.sanitize_remote(_rev({"rewards": [{"items": [{"type": "hero_pick_box", "count": 3}]}]}))["ok"])
	ok("remote: coupon pct clamped to 30", LiveEvents.sanitize_remote(_rev({"rewards": [{"items": [{"type": "hero_coupon", "pct": 90}]}]}))["event"]["rewards"][0]["items"][0]["pct"] == 30)
	ok("remote: two coupons rejected", not LiveEvents.sanitize_remote(_rev({"rewards": [{"items": [{"type": "hero_coupon", "pct": 10}]}, {"items": [{"type": "hero_coupon", "pct": 10}]}]}))["ok"])
	ok("remote: bad id / no dates / too many days rejected", not LiveEvents.sanitize_remote(_rev({"id": "a b"}))["ok"] and not LiveEvents.sanitize_remote(_rev({"start": "nope"}))["ok"]
		and not LiveEvents.sanitize_remote(_rev({"rewards": range(15).map(func(_i): return {"items": [{"type": "gold", "amount": 1}]})}))["ok"])
	var many = range(5).map(func(_i): return {"items": [{"type": "gold", "amount": 3000}]})
	ok("remote: total gold cap enforced", not LiveEvents.sanitize_remote(_rev({"rewards": many}))["ok"])
	ok("remote: garbage input never throws", not LiveEvents.sanitize_remote("x")["ok"] and not LiveEvents.sanitize_remote(null)["ok"])
	var p = _fresh()
	var res = LiveEvents.merge_remote(p, [_rev(), {"id": "bad", "title": "x", "rewards": [{"items": [{"type": "hero", "id": "a"}]}]}, 5], 6, T0)
	ok("merge: one added one rejected", res["added"] == ["winter"] and res["rejected"].size() == 2, str(res))
	ok("merged event listed + persisted", not LiveEvents.find(p, "winter").is_empty() and not LiveEvents.find(ProfileStore.new(P), "winter").is_empty())
	ok("merged event claimable", LiveEvents.claim(p, "winter", T0)["ok"])
	ok("merge: opening mail of the new event", not Mailbox.find(p, "event-winter-open").is_empty())
	var dis = LiveEvents.merge_remote(p, [{"id": E, "title": "x", "enabled": false}], 6, T0)
	ok("remote can disable a shipped event", dis["added"] == [E] and LiveEvents.find(p, E).is_empty())
	ok("min_build skips", LiveEvents.merge_remote(p, [_rev({"min_build": 99})], 6, T0)["skipped"] == ["winter"])
	ok("Updater.parse_events", Updater.parse_events('{"build":1,"events":[{"id":"a"}]}').size() == 1 and Updater.parse_events("garbage").is_empty() and Updater.parse_events('{"events":3}').is_empty())


func _test_ui() -> void:
	var p = _fresh()
	LiveEvents.on_launch(p, T0)
	var menu = MetaMainMenu.new()
	menu.profile = p
	root.add_child(menu)
	await _frames(4)
	var btn = menu.find_child("EventButton", true, false)
	var dot = menu.find_child("EventDot", true, false)
	ok("menu: 活动 button + red dot when claimable", btn != null and btn.visible and dot != null and dot.visible and btn.size.y >= 40)
	menu.queue_free()
	await _frames(2)
	var s = MetaEventScreen.new()
	s.profile = p
	s.at_override = T0
	root.add_child(s)
	await _frames(6)
	ok("screen: 7 day cards, day 1 available", s.find_child("Day7", true, false) != null and (s.find_child("Day1", true, false) as EventDayCard).state == "available")
	ok("screen: claim button enabled, >= 44 px", not s.claim_btn.disabled and s.claim_btn.size.y >= 44)
	ok("screen: featured strip has 3 cards", s.find_child("FeaturedStrip", true, false).get_child_count() == 3)
	await _shot("hub")
	s.claim_btn.pressed.emit()
	await create_timer(0.9).timeout
	await _frames(3)
	ok("screen: claim applied, button disabled", LiveEvents.claimed_days(p, E) == [1] and s.claim_btn.disabled and (s.find_child("Day1", true, false) as EventDayCard).state == "claimed")
	await _shot("claimed")
	var got_back := [false]
	s.back_requested.connect(func(): got_back[0] = true)
	s.on_escape()
	ok("Esc / back emits back_requested", got_back[0])
	s.queue_free()
	await _frames(2)
	# ended: locked
	var s2 = MetaEventScreen.new()
	s2.profile = p
	s2.at_override = Mailbox.parse_time("2027-03-01")
	root.add_child(s2)
	await _frames(6)
	ok("ended event: claim locked", s2.claim_btn != null and s2.claim_btn.disabled)
	s2.queue_free()
	await _frames(2)
