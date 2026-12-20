extends SceneTree
## 《零界协议》 (PROJECT: NEXUS) event test (docs/events.md): build gating, 14-day relative window, day-7 联动英雄三选一
## (pick / fallback 旧印 / after the end / not from the manifest), 限时任务 (counting rules, claim, atomic save, red dot),
## the add_rewards hook, and the hub UI (quest strip, 选择联动英雄 picker).
##   godot --headless --path . --script res://tests/integration/event_nexus_test.gd
##   xvfb-run -a ... godot --rendering-driver opengl3 --path . --script res://tests/integration/event_nexus_test.gd -- --shots=DIR

var fails := 0
var checks := 0
var shots := ""
var _started := false
const P := "user://event_nexus_test_profile.json"
const E := "zero_protocol"
const B := 15     ## a build that has the event (min_build)
var T0 := 0
var D := 86400
var H: Array = []  ## three roster heroes standing in for AEGIS / RIFT / ECHO until their data lands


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
	root.get_viewport().get_texture().get_image().save_jpg(shots.path_join("nexus_%s.jpg" % name), 0.88)


func _rm() -> void:
	for s in ["", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(P + s))


func _fresh() -> ProfileStore:
	_rm()
	var p = ProfileStore.new(P)
	return p


## events.json, with the featured ids pointed at H (unless the real NEXUS heroes are in the roster) and min_build B.
func _cfg(real_heroes := false) -> Dictionary:
	var c = (GameData.load_json(LiveEvents.CONFIG_PATH) as Dictionary).duplicate(true)
	for e in c["events"]:
		if str(e["id"]) == E and not real_heroes:
			for i in 3:
				e["featured"][i]["ids"] = [H[i]]
	return c


func _ev(p: ProfileStore) -> Dictionary:
	return LiveEvents.find(p, E)


## Fake MatchResult + reward summary for EventQuests.on_match.
func _match(p: ProfileStore, hero: String, mode := "5v5", win := false, party := false, at := -1) -> Array:
	var res = {"mode": mode}
	if party:
		res["party"] = true
	return EventQuests.on_match(p, res, {"hero": hero, "mode": mode, "win": win}, at if at >= 0 else T0 + 3600, B)


func _run() -> void:
	T0 = int(Time.get_unix_time_from_datetime_string("2026-12-22T10:00:00"))
	var probe = ProfileStore.new("user://event_nexus_probe.json")
	for hid in MetaData.hero_ids():
		if not probe.owns(hid) and H.size() < 3:
			H.append(hid)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://event_nexus_probe.json"))
	ok("three unowned roster heroes to stand in", H.size() == 3, str(H))
	# ---- data
	LiveEvents.config_override = {}
	var raw = LiveEvents.find(null, E)
	ok("events.json: zero_protocol, 7 days, 3 quests, 3 featured, relative 14 days", not raw.is_empty() and LiveEvents.days_of(raw) == 7
		and EventQuests.quests_of(raw).size() == 3 and (raw["featured"] as Array).size() == 3 and int(raw["relative_days"]) == 14)
	for r in raw["rewards"]:
		ok("icon exists day %d" % int(r["day"]), ResourceLoader.exists(LiveEvents.icon_path(r)) and LiveEvents.icon_path(r).contains("nx_day"))
	ok("banner exists", ResourceLoader.exists(str(raw["banner"])))
	ok("trailer video exists (Theora)", ResourceLoader.exists(str(raw["trailer"]["path"])) and load(str(raw["trailer"]["path"])) is VideoStream)
	ok("day 7 label shows 三选一", LiveEvents.reward_text(LiveEvents.reward_of(raw, 7)).contains("联动英雄三选一"))
	LiveEvents.config_override = _cfg()
	# ---- build gating
	var p = _fresh()
	ok("hidden on builds before min_build", LiveEvents.visible(p, T0, B - 1).filter(func(e): return str(e["id"]) == E).is_empty())
	ok("no opening mail before min_build", not LiveEvents.on_launch(p, T0, B - 1).has("event-%s-open" % E))
	ok("no quest progress before min_build", EventQuests.on_match(p, {"mode": "5v5"}, {"hero": H[0], "mode": "5v5", "win": true}, T0, B - 1).is_empty())
	var mails = LiveEvents.on_launch(p, T0, B)
	ok("first launch on the new build: opening mail", mails.has("event-%s-open" % E) and str(Mailbox.find(p, "event-%s-open" % E)["title"]) == "《零界协议》联动开启")
	var vis = LiveEvents.visible(p, T0, B)
	ok("visible, opens first (priority) before 《太古异闻录》", vis.size() >= 1 and str(vis[0]["id"]) == E, str(vis.map(func(e): return e["id"])))
	var w = LiveEvents.window(p, _ev(p), T0)
	ok("window = 14 days from the first launch", int(w["start"]) == T0 and int(w["end"]) == T0 + 14 * D)
	# ---- calendar to day 7 + 三选一
	var t = T0
	var g0 = p.gold()
	for d in range(1, 8):
		var r = LiveEvents.claim(p, E, t)
		ok("claim day %d" % d, r["ok"] and int(r["day"]) == d)
		if d == 7:
			ok("day 7 grants hero_choice + gold, no coupon", bool(r["granted"]["hero_choice"]) and int(r["granted"]["gold"]) == 1500 and int(r["granted"]["coupon"]) == 0)
		t += D
	ok("calendar gold total 2300", p.gold() == g0 + 2300, str(p.gold() - g0))
	ok("choice pending + red dot", LiveEvents.choice_pending(p, E) and LiveEvents.has_claimable(p, t))
	ok("summary mail mentions 三选一", str(Mailbox.find(p, "event-%s-done" % E).get("body", "")).contains("联动英雄三选一"))
	var opts = LiveEvents.choice_options(p, _ev(p))
	ok("three options", opts.size() == 3)
	ok("pick a hero not in the options refused", not LiveEvents.choose_hero(p, E, "no_such_hero")["ok"] and LiveEvents.choice_pending(p, E))
	ok("empty pick refused while options exist", LiveEvents.choose_hero(p, E, "")["error"] == "bad_hero")
	var gb = p.gold()
	var c = LiveEvents.choose_hero(p, E, H[1])
	ok("pick H[1]: owned, no gold spent, choice resolved", c["ok"] and p.owns(H[1]) and p.gold() == gb and not LiveEvents.choice_pending(p, E))
	ok("second pick refused", LiveEvents.choose_hero(p, E, H[2])["error"] == "no_choice" and not p.owns(H[2]))
	ok("choice persists", str(LiveEvents.choice_state(ProfileStore.new(P), E).get("hero", "")) == H[1])
	ok("other featured heroes still sold for 旧印 at full price", p.hero_price(H[2]) == MetaData.hero_price(H[2]))
	# fallback when all owned
	var p2 = _fresh()
	LiveEvents.on_launch(p2, T0, B)
	for i in 3:
		(p2.data["heroes"] as Array).append(H[i])
	var t2 = T0
	for d in range(1, 8):
		LiveEvents.claim(p2, E, t2)
		t2 += D
	ok("all owned: no options", LiveEvents.choice_options(p2, _ev(p2)).is_empty() and LiveEvents.choice_pending(p2, E))
	var g2 = p2.gold()
	var fb = LiveEvents.choose_hero(p2, E, "")
	ok("all owned: fallback 3000 旧印", fb["ok"] and int(fb["gold"]) == 3000 and p2.gold() == g2 + 3000)
	# choice after the event ended
	var p3 = _fresh()
	LiveEvents.on_launch(p3, T0, B)
	var t3 = T0
	for d in range(1, 8):
		LiveEvents.claim(p3, E, t3)
		t3 += D
	ok("pending choice still works after the end", LiveEvents.choose_hero(p3, E, H[0])["ok"] and p3.owns(H[0]))
	# atomic
	var p4 = _fresh()
	LiveEvents.on_launch(p4, T0, B)
	var t4 = T0
	for d in range(1, 8):
		LiveEvents.claim(p4, E, t4)
		t4 += D
	p4.path = "user://nonexistent_dir_zz/profile.json"
	var fr = LiveEvents.choose_hero(p4, E, H[0])
	ok("failed save rolls back the pick", not fr["ok"] and fr["error"] == "save_failed" and not p4.owns(H[0]) and LiveEvents.choice_pending(p4, E))
	# manifest can never grant a hero
	ok("remote: hero_choice rejected", not LiveEvents.sanitize_remote({"id": "x", "title": "x", "start": "2026-12-01", "end": "2027-01-01",
		"rewards": [{"items": [{"type": "hero_choice"}]}]})["ok"])
	_test_quests()
	await _test_ui()
	LiveEvents.config_override = {}
	_rm()
	print("event_nexus_test: %d checks, %d failures" % [checks, fails])
	quit(0 if fails == 0 else 1)


func _test_quests() -> void:
	var p = _fresh()
	LiveEvents.on_launch(p, T0, B)
	var ev = _ev(p)
	var other = ""
	for hid in MetaData.hero_ids():
		if not H.has(hid):
			other = hid
			break
	ok("practice does not count", _match(p, H[0], "practice").is_empty())
	ok("non-featured hero: no hero quest", _match(p, other).is_empty())
	var m1 = _match(p, H[0])
	ok("featured hero 5v5 loss: play3 1/3", m1.size() == 1 and str(m1[0]["quest"]) == "play3" and int(m1[0]["n"]) == 1)
	ok("ranked loss with featured: play3 only", _match(p, H[1], "ranked", false).map(func(x): return x["quest"]) == ["play3"])
	var m3 = _match(p, H[2], "ranked", true)
	ok("ranked win with featured: play3 done + ranked_win done", m3.size() == 2 and m3.all(func(x): return x["done"]), str(m3))
	ok("play3 caps at 3", _match(p, H[0]).is_empty())
	ok("party with any hero: party1", _match(p, other, "5v5", false, true).map(func(x): return x["quest"]) == ["party1"])
	ok("three claimable + red dot", EventQuests.claimable_count(p, ev, T0 + 3600) == 3 and LiveEvents.has_claimable(p, T0 + 3600))
	var g = p.gold()
	var r = EventQuests.claim(p, E, "play3", T0 + 3600)
	ok("claim play3: 600 旧印", r["ok"] and p.gold() == g + 600)
	ok("claim twice refused", EventQuests.claim(p, E, "play3", T0 + 3600)["error"] == "claimed" and p.gold() == g + 600)
	var e0 = p.essence()
	ok("claim ranked_win: 40 精粹", EventQuests.claim(p, E, "ranked_win", T0 + 3600)["ok"] and p.essence() == e0 + 40)
	ok("progress persists", EventQuests.progress(ProfileStore.new(P), ev, T0 + 3600).map(func(x): return x["claimed"]) == [true, true, false])
	ok("unknown quest / event", EventQuests.claim(p, E, "nope")["error"] == "unknown_quest" and EventQuests.claim(p, "nope", "play3")["error"] == "unknown_event")
	# not done
	var p2 = _fresh()
	LiveEvents.on_launch(p2, T0, B)
	_match(p2, H[0])
	ok("not done refused", EventQuests.claim(p2, E, "play3", T0 + 3600)["error"] == "not_done")
	# after the end: no counting, no claiming
	var endt = T0 + 14 * D
	ok("matches after the end don't count", _match(p2, H[0], "5v5", false, false, endt + 10).is_empty())
	_match(p2, H[0]); _match(p2, H[0])
	ok("done but event ended: claim refused", EventQuests.claim(p2, E, "play3", endt + 10)["error"] == "ended")
	# atomic
	p2.path = "user://nonexistent_dir_zz/profile.json"
	var g2 = p2.gold()
	ok("failed save rolls back a quest claim", EventQuests.claim(p2, E, "play3", T0 + 3600)["error"] == "save_failed" and p2.gold() == g2
		and not EventQuests.progress(p2, _ev(p2), T0 + 3600)[0]["claimed"])
	# remote copy drops quests
	var s = LiveEvents.sanitize_remote({"id": E, "title": "x", "start": "2026-12-01", "end": "2027-01-01", "rewards": [{"items": [{"type": "gold", "amount": 10}]}],
		"quests": [{"id": "q", "count": 1, "items": [{"type": "gold", "amount": 99999}]}]})
	ok("remote event carries no quests", s["ok"] and EventQuests.quests_of(s["event"]).is_empty())
	# match_builder flag
	var nr = MatchBuilder.normalize_result({"winner": 0}, {"players": [], "party": true, "mode": "5v5"})
	ok("normalize_result keeps party flag", bool(nr.get("party", false)))
	ok("normalize_result: no party flag solo", not MatchBuilder.normalize_result({"winner": 0}, {"players": []}).has("party"))


func _test_trailer(s: MetaEventScreen) -> void:
	var tb = s.find_child("TrailerButton", true, false) as MetaButton
	ok("hub: 观看宣传片 button on the banner, >= 44 px", tb != null and tb.visible and tb.size.y >= 44 and tb.text.contains("宣传片"))
	var bus = AudioServer.get_bus_index("Music")
	var was = AudioServer.is_bus_mute(bus) if bus != -1 else false
	tb.pressed.emit()
	await _frames(3)
	var tp = s.find_child("TrailerPlayer", true, false) as TrailerPlayer
	ok("trailer opens full screen and plays", tp != null and tp.player.stream != null and tp.player.is_playing())
	ok("menu music muted while playing", bus == -1 or AudioServer.is_bus_mute(bus))
	await create_timer(1.5).timeout
	ok("video advances", tp != null and tp.player.stream_position > 0.3, str(tp.player.stream_position if tp != null else -1))
	await _shot("trailer")
	tp.toggle_pause()
	ok("pause", tp.player.paused)
	tp.toggle_pause()
	var ev = InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	root.push_input(ev)
	await _frames(4)
	ok("Esc closes the trailer, hub stays, music restored", s.find_child("TrailerPlayer", true, false) == null and is_instance_valid(s) and s.is_inside_tree()
		and (bus == -1 or AudioServer.is_bus_mute(bus) == was))
	var tp2 = s.open_trailer("res://assets/video/missing.ogv", "x")
	await _frames(2)
	ok("missing video: message + 关闭 instead of a crash", tp2.find_child("TrailerMissing", true, false) != null)
	tp2.close_player()
	await _frames(2)


func _test_ui() -> void:
	var p = _fresh()
	LiveEvents.on_launch(p, T0, B)
	_match(p, H[0]); _match(p, H[0]); _match(p, H[1], "ranked", true)
	# The hub reads the local build: make it visible regardless of version.json.
	var c = _cfg()
	for e in c["events"]:
		e.erase("min_build")
	LiveEvents.config_override = c
	var s = MetaEventScreen.new()
	s.profile = p
	s.at_override = T0 + 3600
	root.add_child(s)
	await _frames(6)
	ok("hub opens on 《零界协议》", s.event_id == E)
	ok("hub: quest strip with 3 cards", s.find_child("Quests", true, false) != null and s.find_child("Quest_play3", true, false) != null
		and s.find_child("Quest_party1", true, false) != null)
	var qb = s.find_child("QuestClaim_play3", true, false) as MetaButton
	ok("hub: done quest button enabled, >= 44 px; open quest disabled", qb != null and not qb.disabled and qb.size.y >= 44
		and (s.find_child("QuestClaim_party1", true, false) as MetaButton).disabled)
	await _shot("hub")
	await _test_trailer(s)
	var g = p.gold()
	qb.pressed.emit()
	await _frames(4)
	ok("hub: quest claimed from the button", p.gold() == g + 600 and (s.find_child("QuestClaim_play3", true, false) as MetaButton).disabled)
	s.queue_free()
	await _frames(2)
	# day 7 -> picker
	var t = T0
	for d in range(1, 7):
		LiveEvents.claim(p, E, t)
		t += D
	var s2 = MetaEventScreen.new()
	s2.profile = p
	s2.at_override = t
	root.add_child(s2)
	await _frames(6)
	s2.claim_btn.pressed.emit()
	await create_timer(1.0).timeout
	await _frames(4)
	var pk = s2.find_child("MailHeroPicker", true, false)
	ok("day 7 claim opens the 三选一 picker with 3 heroes", pk != null and pk.find_child("PickGrid", true, false).get_child_count() == 3)
	await _shot("pick")
	if pk != null:
		(pk as MailHeroPicker).close_picker()
	await _frames(3)
	ok("closing the picker keeps the choice; 选择联动英雄 button shown", LiveEvents.choice_pending(p, E) and s2.choice_btn != null and s2.choice_btn.visible)
	await _shot("pending")
	ok("pick from the hub logic", LiveEvents.choose_hero(p, E, H[2])["ok"] and p.owns(H[2]))
	s2.refresh()
	await _frames(4)
	ok("after the pick the button is gone", s2.choice_btn == null)
	await _shot("picked")
	s2.queue_free()
	await _frames(2)
