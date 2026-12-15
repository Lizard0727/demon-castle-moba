extends SceneTree
## Hero screen (docs/hero-screen.md): scrollable detail, skill sets (form / enhanced / unlock tabs), 出装顺序 editor, presets and
## the in-match strip following the saved order.
##   godot --headless --path . --script res://tests/integration/hero_detail_test.gd
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tests/integration/hero_detail_test.gd -- [--touch] --shots=DIR

var fails := 0
var checks := 0
var shots := ""
var _started := false
const P := "user://hero_detail_test_profile.json"


func ok(name: String, cond: bool, info := "") -> void:
	checks += 1
	if not cond:
		fails += 1
	if not cond or OS.get_cmdline_user_args().has("--verbose"):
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
	if img.get_width() > 1400:
		img.resize(1400, int(img.get_height() * 1400.0 / img.get_width()), Image.INTERPOLATE_LANCZOS)
	img.save_jpg(shots.path_join("%s%s.jpg" % [name, "_touch" if TouchMode.enabled() else ""]), 0.8)


func _fresh() -> ProfileStore:
	for s in ["", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(P + s))
	return ProfileStore.new(P, false)


func _scroll_bottom_ok(screen: MetaHeroScreen, label: String) -> void:
	var sc = screen.detail_scroll()
	sc.scroll_vertical = 100000
	await _frames(2)
	var nodes = screen.entry_nodes()
	if nodes.is_empty():
		ok(label + ": has entries", false)
		return
	var last: Control = nodes[nodes.size() - 1]
	var vis = sc.get_global_rect()
	var r = last.get_global_rect()
	var fits = r.end.y <= vis.end.y + 1.5 and r.position.y >= vis.position.y - 1.5 and r.end.x <= vis.end.x + 1.5
	var content_h = (sc.get_child(0) as Control).size.y
	ok(label + ": last entry reachable at the bottom", fits, "last=%s view=%s content_h=%d" % [r, vis, content_h])
	if content_h > sc.size.y + 1.0:
		ok(label + ": scrolled", sc.scroll_vertical > 0)
	sc.scroll_vertical = 0
	await _frames(1)
	var first: Control = nodes[0]
	ok(label + ": first entry visible at the top", first.get_global_rect().position.y >= vis.position.y - 1.5)


func _run() -> void:
	var prof = _fresh()
	ok("fresh profile", prof != null)
	var screen = MetaHeroScreen.new()
	screen.profile = prof
	root.add_child(screen)
	await _frames(4)
	# ---- every hero, every set: all entries reachable by scrolling
	var counts = {}
	for id in MetaData.hero_ids():
		screen.select_hero(id)
		await _frames(2)
		var sets = HeroSkillSets.sets(MetaData.hero(id))
		ok("%s: has skill sets" % id, not sets.is_empty() and screen.skill_set_ids().size() == sets.size())
		for i in range(sets.size()):
			screen.select_set(i)
			await _frames(2)
			ok("%s/%s: every entry rendered" % [id, sets[i]["id"]], screen.entry_nodes().size() == HeroSkillSets.entry_count(sets[i]))
			counts[id] = maxi(int(counts.get(id, 0)), HeroSkillSets.entry_count(sets[i]))
			await _scroll_bottom_ok(screen, "%s/%s" % [id, sets[i]["id"]])
	var big = 0
	for k in counts.keys():
		big = maxi(big, int(counts[k]))
	ok("some hero shows 5+ entries in a set", big >= 5, str(big))
	# ---- jin: 2 form tabs x 3 skills
	var jin = HeroSkillSets.sets(MetaData.hero("jin"))
	ok("jin has 2 form tabs", jin.size() == 2 and str(jin[0]["id"]).begins_with("form_") and str(jin[1]["id"]).begins_with("form_"), str(jin.map(func(s): return s["label"])))
	ok("jin forms show 3 skills each", jin.size() == 2 and (jin[0]["skills"] as Array).size() == 3 and (jin[1]["skills"] as Array).size() == 3)
	ok("jin forms differ (asura kit)", jin.size() == 2 and jin[0]["skills"][0]["name"] != jin[1]["skills"][0]["name"] and jin[1]["skills"][0]["icon_key"] == "AQ")
	ok("jin shows the switch key entry", jin.size() == 2 and str(jin[0]["switch"].get("key", "")) == "E")
	screen.select_hero("jin")
	await _frames(3)
	ok("jin screen has 2 set tabs", screen.skill_set_ids().size() == 2)
	await _shot("hero_jin_form1")
	screen.select_set(1)
	await _frames(3)
	await _shot("hero_jin_form2")
	# ---- moyuan: enhanced R, sikong_yao: fusion E
	var moy = HeroSkillSets.sets(MetaData.hero("moyuan"))
	var ids = moy.map(func(s): return s["id"])
	ok("moyuan has regular + enhanced", ids.has("regular") and ids.has("enhanced"), str(ids))
	var enh = moy[ids.find("enhanced")]["skills"]
	ok("moyuan enhanced is R 刑天降世", enh.size() == 1 and enh[0]["key"] == "R" and str(enh[0]["name"]).find("刑天") != -1 and enh[0]["accent"])
	ok("moyuan enhanced states its condition", str(enh[0]["tags"]).find("3") != -1)
	screen.select_hero("moyuan")
	await _frames(3)
	screen.select_set(ids.find("enhanced"))
	await _frames(3)
	await _shot("hero_moyuan_enhanced_R")
	screen.select_set(0)
	await _frames(2)
	ok("moyuan W shows the recast tag", str(screen.entry_nodes().size()) != "" and str(moy[0]["skills"][1]["tags"]).find("二段") != -1)
	var sk = HeroSkillSets.sets(MetaData.hero("sikong_yao"))
	var sids = sk.map(func(s): return s["id"])
	ok("sikong_yao has an unlock page", sids.has("unlock"), str(sids))
	var fu = sk[sids.find("unlock")]["skills"]
	ok("sikong_yao fusion is E and sealed", fu.size() == 1 and fu[0]["key"] == "E" and fu[0]["sealed"] and str(fu[0]["tags"]).find("Q") != -1)
	ok("sikong_yao regular kit has 3 skills (E sealed)", sk[0]["skills"].size() == 3)
	for h in ["tindalos", "hastur"]:
		var s2 = HeroSkillSets.sets(MetaData.hero(h))
		ok(h + " has a passive entry", not s2[0]["passive"].is_empty())
	var tp = HeroSkillSets.passive_entry(MetaData.hero("tindalos"))
	ok("tindalos passive lists its phases", str(tp["tags"]).find("清醒") != -1 and str(tp["tags"]).find("盲目痴愚") != -1)
	# ---- hero detail scrolled to the bottom (screenshot) + wheel / keys
	screen.select_hero("hastur")
	await _frames(3)
	var sc = screen.detail_scroll()
	var ev = InputEventKey.new()
	ev.keycode = KEY_END
	ev.pressed = true
	screen._unhandled_key_input(ev)
	await _frames(2)
	ok("End key scrolls to the bottom", sc.scroll_vertical > 0 and sc.scroll_vertical + sc.size.y >= (sc.get_child(0) as Control).size.y - 2.0)
	var scroll_before = sc.scroll_vertical
	ev = InputEventKey.new()
	ev.keycode = KEY_HOME
	ev.pressed = true
	screen._unhandled_key_input(ev)
	ok("Home key scrolls back to the top", sc.scroll_vertical == 0 and scroll_before > 0)
	ev = InputEventKey.new()
	ev.keycode = KEY_END
	ev.pressed = true
	screen._unhandled_key_input(ev)
	await _frames(2)
	await _shot("hero_detail_scrolled_bottom")
	# ---- build editor
	await _test_build(screen, prof)
	screen.queue_free()
	for s in ["", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(P + s))
	print("hero_detail_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _test_build(screen: MetaHeroScreen, prof: ProfileStore) -> void:
	var hid = "moyuan"
	var h = MetaData.hero(hid)
	screen.select_hero(hid)
	await _frames(2)
	var ed: MetaBuildEditor = screen.open_build_editor(hid)
	await _frames(3)
	var rec = ShopPanel.recommended_build(h, MetaData.items())
	ok("editor starts at the system recommendation", ed.current_ids() == rec and not ed.is_custom())
	ok("editor list shows one row per item", ed._list_box.get_child_count() == rec.size())
	await _shot("build_editor_default")
	# add / reorder / remove
	var first = rec[0]
	ed.move(0, 1)
	var moved = ed.current_ids()
	ok("move down swaps the first two", moved[1] == first and moved[0] == rec[1] and ed.is_custom())
	ok("order saved in the profile", prof.get_build(hid) == moved)
	ed.move_to(1, 0)
	ok("move_to puts it back", ed.current_ids() == rec)
	ok("invalid id is ignored", not ed.add_item("no_such_item") and ed.current_ids() == rec)
	ok("duplicate id is ignored", not ed.add_item(rec[0]))
	var extra: Array = []
	for it in MetaData.items():
		if not rec.has(str(it["id"])):
			extra.append(str(it["id"]))
	while ed.current_ids().size() < 7:
		ed.add_item(extra.pop_front())
	ok("7 items warn about the 6 slots", str(ed.warnings()).find("超过") != -1)
	while ed.current_ids().size() < ProfileStore.BUILD_MAX:
		ed.add_item(extra.pop_front())
	ok("capped at %d" % ProfileStore.BUILD_MAX, not ed.add_item(extra.pop_front()) and ed.current_ids().size() == ProfileStore.BUILD_MAX)
	ok("total cost sums the items", ed.total_cost() > 0)
	await _shot("build_editor_full")
	ed.remove_at(7)
	ed.remove_at(6)
	ok("no warning after trimming to 6", str(ed.warnings()).find("超过") == -1 and ed.current_ids().size() == 6)
	# no boots warning
	var noboot: Array = []
	for id in ed.current_ids():
		if str(MetaData.item(str(id)).get("cat", "")) != "move":
			noboot.append(id)
	ed._commit(noboot)
	ok("no-boots warning", not ed.has_boots() and str(ed.warnings()).find("鞋") != -1)
	# strip follows the order, partial components included
	var strip = HudRecommend.new()
	var order = ["bone_dagger", "reaper_scythe", "fog_boots"]
	ed._commit(order)
	var n1 = strip.compute_next(prof.get_build(hid), MetaData.items(), [])
	var n1_ids = n1.map(func(e): return str(e["item"]["id"]))
	var comps = MetaData.item("bone_dagger").get("build_from", [])
	ok("strip starts with the first item's components", n1.size() == 3 and comps.has(n1_ids[0]) and n1[0]["tag"] == "部件", str(n1_ids))
	ed._commit(["fog_boots", "bone_dagger"])
	n1 = strip.compute_next(prof.get_build(hid), MetaData.items(), [])
	ok("reordered: boots come first", str(n1[0]["item"]["id"]) == "fog_boots", str(n1.map(func(e): return e["item"]["id"])))
	var owned = [MetaData.item("fog_boots")]
	for c in comps:
		owned.append(MetaData.item(str(c)))
	n1 = strip.compute_next(prof.get_build(hid), MetaData.items(), owned)
	ok("all components held -> the item itself as 合成", n1.size() == 1 and str(n1[0]["item"]["id"]) == "bone_dagger" and n1[0]["tag"] == "合成")
	strip.free()
	# presets
	ed.select_preset(2)
	ok("preset 2 starts empty -> recommendation", prof.build_preset(hid) == 2 and ed.current_ids() == rec and not ed.is_custom())
	ed._commit(["serrated_edge"])
	ok("preset 2 saves separately", prof.get_build(hid) == ["serrated_edge"] and prof.preset_builds(hid)[0] == ["fog_boots", "bone_dagger"])
	ed.select_preset(1)
	ok("back to preset 1", ed.current_ids() == ["fog_boots", "bone_dagger"])
	# persistence
	var q = ProfileStore.new(P)
	ok("order persists across reload", q.get_build(hid) == ["fog_boots", "bone_dagger"] and q.build_preset(hid) == 1)
	ok("presets persist", q.preset_builds(hid)[1] == ["serrated_edge"])
	# reset
	ed.reset_recommended()
	ok("恢复推荐 restores the recommendation", ed.current_ids() == rec and prof.get_build(hid).is_empty() and not ed.is_custom())
	# picker
	ed.set_category("move")
	var mv = ed.filtered_items()
	ok("category filter", not mv.is_empty() and mv.all(func(it): return it["cat"] == "move"))
	ed.set_category("all")
	ed.set_search("骨匕首")
	ok("search finds an item", ed.filtered_items().any(func(it): return it["id"] == "bone_dagger"))
	ed.set_search("")
	await _shot("build_editor_picker")
	ed.close_editor()
	await _frames(2)
	ok("editor closes", not is_instance_valid(ed) or ed.is_queued_for_deletion())
	# bad ids in a saved file are ignored
	prof.data["builds"][hid] = ["no_such", "fog_boots", "fog_boots"]
	prof.data["build_presets"].erase(hid)
	ok("legacy save with bad ids is cleaned into preset 1", ProfileStore.clean_build(prof.get_build(hid)) == ["fog_boots"] and prof.preset_builds(hid)[0] == ["fog_boots"])
