extends SceneTree
## ShopPanel + item catalog test. Asserts catalog integrity (cats, costs, icons, recipes, stat keys), then drives a real
## ShopPanel (signals, recipe discount, sell, centering) and optionally saves screenshots.
## Run:  timeout 120 $G --headless --path . --script res://tests/integration/shop_panel_test.gd
## Shots: xvfb-run -a -s "-screen 0 1280x720x24" timeout 90 $G --rendering-driver opengl3 --path . \
##          --script res://tests/integration/shop_panel_test.gd -- --shots=production/qa/evidence/items
## (pass --size=1920x1080 together with a matching xvfb screen for the second resolution). Exit code 1 on FAIL.

const ALLOWED_STATS = ["hp", "atk", "armor", "mr", "skill_dmg", "atk_speed", "cdr", "lifesteal", "spell_vamp", "hp_regen", "sanity_regen",
	"sanity_max", "speed", "armor_pen", "magic_pen", "heal_power", "tenacity", "thorns", "jungle_dmg", "camp_gold"]
const META_KEYS = ["id", "name", "cat", "cost", "tier", "desc", "build_from", "unique", "passive", "classes"]
const PASSIVE_TYPES = ["on_hit", "on_spell", "low_hp", "on_cc", "on_takedown", "aura", "shield_break", "giant_slayer", "cc_ward"]
## v0.7 items (docs/balance-v0.7.md): every one must exist with a passive and an icon.
const NEW_V07 = ["thorn_hook", "grief_harpoon", "rot_page", "blight_codex", "tomb_saw", "giant_killer", "abyssal_orb", "ward_piercer",
	"unweaving_staff", "chainbreak_charm", "quicksilver_relic", "shadow_fang", "undertow_dirk", "tide_repeater", "bloodtide_axe",
	"anchor_flail", "unsinking_anchor", "lamp_chime", "keepers_oath", "rimetide_scepter", "soulbind_chain"]
const CLASS_WORDS = ["坦克", "战士", "刺客", "法师", "射手", "控制", "守灯"]

var fails := 0
var checks := 0
var started := false
var shots_dir := ""
var want_size := Vector2i.ZERO
var bought: Array = []
var sold: Array = []
var replaced: Array = []
var builds: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.split("=")[1]
		if a.begins_with("--size="):
			var p = a.split("=")[1].split("x")
			want_size = Vector2i(int(p[0]), int(p[1]))


func _process(_delta) -> bool:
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


func _run() -> void:
	if want_size != Vector2i.ZERO and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_size(want_size)
		root.size = want_size
		await _frames(5)
	var items: Array = GameData.items()
	var roster: Array = GameData.heroes()
	_validate_catalog(items)
	var by_id := {}
	for it in items:
		by_id[it["id"]] = it

	# ---- static helpers
	var ln := ShopPanel.stat_lines(by_id["black_gloves"])
	_check(ln.size() == 1 and ln[0] == "攻击速度 +%d%%" % int(round(float(by_id["black_gloves"]["atk_speed"]) * 100.0)), "stat_lines percent format: %s" % str(ln))
	_check(ShopPanel.format_stat("speed", 0.6) == "移动速度 +0.6", "stat_lines flat decimal")
	_check(ShopPanel.format_stat("hp_regen", 3) == "生命回复 +3/秒", "stat_lines per second")
	_check(ShopPanel.item_summary(by_id["bone_ring"]).contains("生命 +%d" % int(by_id["bone_ring"]["hp"])), "item_summary")
	var tip := ShopPanel.item_tooltip(by_id["bone_dagger"], items)
	_check(tip.contains("配方：锈蚀短刃 + 黑手套") and tip.contains("骨匕首"), "tooltip recipe line: %s" % tip)
	var dp := ShopPanel.discounted_price(by_id["bone_dagger"], by_id, ["rusted_blade", "x"])
	_check(dp["price"] == by_id["bone_dagger"]["cost"] - by_id["rusted_blade"]["cost"] and dp["missing"] == ["black_gloves"], "discounted_price partial")
	dp = ShopPanel.discounted_price(by_id["bone_dagger"], by_id, ["rusted_blade", "black_gloves"])
	_check(dp["price"] == by_id["bone_dagger"]["cost"] - by_id["rusted_blade"]["cost"] - by_id["black_gloves"]["cost"], "discounted_price full")

	# ---- build planner for EVERY hero
	_check_recommended_builds(roster, items, by_id)

	# ---- live panel
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var panel := ShopPanel.new()
	host.add_child(panel)
	panel.buy_requested.connect(func(id): bought.append(id))
	panel.sell_requested.connect(func(i): sold.append(i))
	panel.replace_requested.connect(func(i, id): replaced.append([i, id]))
	panel.build_changed.connect(func(h, ids): builds.append([h, ids.duplicate()]))
	var hero: Dictionary = roster[0]
	var owned: Array = [by_id["rusted_blade"], by_id["black_gloves"]]
	var gold := 3000
	panel.refresh(hero, items, gold, owned)
	await _frames()
	_check(not panel.is_open(), "starts closed")
	panel.toggle()
	await _frames()
	_check(panel.is_open(), "toggle opens")
	_check(absf(panel.get_sell_ratio() - 0.7) < 0.001, "sell ratio 0.7 from balance")
	# centering
	var vp := root.get_visible_rect().size
	var c: Vector2 = panel._panel.get_global_rect().get_center()
	_check(absf(c.x - vp.x * 0.5) < 2.0 and absf(c.y - vp.y * 0.5) < 2.0, "panel centered: %s vs %s" % [str(c), str(vp * 0.5)])
	_check(panel._panel.get_global_rect().size.x <= vp.x and panel._panel.get_global_rect().size.y <= vp.y, "panel fits viewport")
	# tab names (from role_names.json) and order
	var want_tabs := ["我的出装", "推荐", "全部", "物伤", "法伤", "护甲", "魔抗", "守灯", "拾荒", "行装"]
	var got_tabs: Array = []
	for b in panel._tabs_box.get_children():
		got_tabs.append(b.text)
	_check(got_tabs == want_tabs, "tab names %s" % str(got_tabs))
	for cat in ShopPanel.category_order():
		var n := 0
		for it in items:
			if it["cat"] == cat:
				n += 1
		if n > 0:
			_check(panel._tab_buttons.has(cat), "tab for %s" % cat)

	# ---- 我的出装 (default tab): default = system recommendation, next-to-buy, edit + persist signals
	_check(panel._tab == "build", "default tab is 我的出装")
	var default_build: Array = panel.get_build()
	_check(default_build == ShopPanel.recommended_build(hero, items), "default build is the system recommendation")
	_check(panel._list_box.visible and not panel._grid.visible, "build tab shows the list")
	_check(panel.next_purchase() == default_build[0] or panel.build_states(default_build)[0] != "next", "next purchase is first unowned build item")
	panel.set_build(hero["id"], ["fog_boots", "rusted_blade", "reaper_scythe", "iron_charm"])
	await _frames()
	_check(panel.get_build() == ["fog_boots", "rusted_blade", "reaper_scythe", "iron_charm"], "set_build loads a saved loadout")
	_check(builds.is_empty(), "set_build does not emit build_changed")
	_check(panel.build_states(panel.get_build()) == ["next", "owned", "todo", "todo"], "build states: %s" % str(panel.build_states(panel.get_build())))
	_check(panel.next_purchase() == "fog_boots", "next purchase = fog_boots (%s)" % panel.next_purchase())
	if shots_dir != "":
		await _shot("my_build")
	var next_btn := _find_button(panel._list_box, "购买下一件")
	_check(next_btn != null and not next_btn.disabled, "购买下一件 button enabled")
	if next_btn != null:
		next_btn.pressed.emit()
	_check(bought == ["fog_boots"], "next-buy emits buy_requested: %s" % str(bought))
	bought.clear()
	# merging: owning bone_dagger counts reaper_scythe's component as merged; owned item satisfies its entry
	panel.refresh(hero, items, gold, [by_id["bone_dagger"], by_id["fog_boots"]])
	panel.set_build(hero["id"], ["bone_dagger", "reaper_scythe", "fog_boots"])
	_check(panel.build_states(panel.get_build()) == ["owned", "next", "owned"], "owned marked: %s" % str(panel.build_states(panel.get_build())))
	panel.refresh(hero, items, gold, [by_id["reaper_scythe"]])
	_check(panel.build_states(["bone_dagger", "reaper_scythe"]) == ["merged", "owned"], "component merged into owned T3")
	# too poor for the next item: buys the most expensive affordable component instead
	panel.refresh(hero, items, 950, [by_id["fog_boots"]])
	panel.set_build(hero["id"], ["reaper_scythe"])
	var np: String = panel.next_purchase()
	_check(np == "bone_dagger" or np == "serrated_edge", "poor: next purchase is an affordable component (%s)" % np)
	panel.refresh(hero, items, gold, owned)
	# editing
	panel.set_build(hero["id"], ["fog_boots", "rusted_blade"])
	panel._on_build_add("serrated_edge")
	_check(panel.get_build() == ["fog_boots", "rusted_blade", "serrated_edge"], "add to build")
	_check(builds.size() == 1 and builds[0][0] == hero["id"] and builds[0][1] == ["fog_boots", "rusted_blade", "serrated_edge"], "build_changed on add: %s" % str(builds))
	panel._on_build_move(2, -1)
	_check(panel.get_build() == ["fog_boots", "serrated_edge", "rusted_blade"], "move up")
	panel._on_build_move(0, -1)
	_check(panel.get_build() == ["fog_boots", "serrated_edge", "rusted_blade"], "move first up is a no-op")
	panel._on_build_remove("fog_boots")
	_check(panel.get_build() == ["serrated_edge", "rusted_blade"], "remove from build")
	for id in ["iron_charm", "bone_ring", "chain_scrap", "needle_shard", "black_gloves"]:
		panel._on_build_add(id)
	_check(panel.get_build().size() == 6, "build capped at 6 (%d)" % panel.get_build().size())
	var n_before := builds.size()
	panel._on_build_add("leech_gland")
	_check(panel.get_build().size() == 6 and builds.size() == n_before, "7th item rejected")
	panel._on_build_clear()
	_check(panel.get_build().is_empty() and builds.back()[1] == [], "clear emits empty build")
	panel._on_build_restore()
	_check(panel.get_build() == ShopPanel.recommended_build(hero, items) and builds.back()[1] == panel.get_build(), "restore system recommendation emits")
	# detail buttons 加入出装 / 移出出装
	panel._on_build_clear()
	panel.select_item("ink_vial")
	await _frames()
	_check(_find_button(panel._detail_box, "加入出装") != null, "detail has 加入出装")
	_find_button(panel._detail_box, "加入出装").pressed.emit()
	await _frames()
	_check(panel.get_build() == ["ink_vial"] and _find_button(panel._detail_box, "移出出装") != null, "detail toggles to 移出出装")
	_find_button(panel._detail_box, "移出出装").pressed.emit()
	_check(panel.get_build().is_empty(), "detail 移出出装 removes")
	panel._on_build_restore()

	# ---- 推荐 tab: list with one reason per item
	_tab(panel, "recommend")
	await _frames()
	var plan := ShopPanel.recommended_build_plan(hero, items)
	_check(panel._list_box.visible and panel._list_box.get_child_count() >= plan.size(), "recommend tab lists the plan")
	_check(_all_text(panel._list_box).contains(str(plan[0]["reason"]).substr(0, 4)), "recommend rows show reasons")
	if shots_dir != "":
		await _shot("recommend")
	var toast := ShopPanel.recommendation_text(hero, items)
	_check(toast.begins_with("系统推荐：") and toast.count("→") == plan.size() - 1, "recommendation_text: %s" % toast)

	# ---- 全部 tab
	_tab(panel, "all")
	await _frames()
	_check(panel._cells.size() == items.size(), "all tab lists every item (%d/%d)" % [panel._cells.size(), items.size()])
	if shots_dir != "":
		await _shot("all")
	# category tab
	_tab(panel, "spell")
	await _frames()
	var spell_n := 0
	for it in items:
		if it["cat"] == "spell":
			spell_n += 1
	_check(panel._cells.size() == spell_n, "spell tab filters (%d vs %d)" % [panel._cells.size(), spell_n])
	if shots_dir != "":
		await _shot("category_spell")
	# search
	_tab(panel, "all")
	panel._search.text = "冷却"
	panel._search.text_changed.emit("冷却")
	await _frames()
	_check(panel._cells.size() > 0 and panel._cells.size() < items.size(), "search filters (%d)" % panel._cells.size())
	panel._search.text = ""
	panel._search.text_changed.emit("")
	await _frames()
	# detail + buy
	panel.select_item("reaper_scythe")
	panel.refresh(hero, items, gold, [by_id["bone_dagger"], by_id["rusted_blade"]])
	await _frames()
	var buy_btn := _find_button(panel._detail_box, "购买")
	_check(buy_btn != null, "buy button in detail")
	if buy_btn != null:
		_check(buy_btn.text.contains(str(int(by_id["reaper_scythe"]["cost"] - by_id["bone_dagger"]["cost"]))), "buy button shows discounted price: %s" % buy_btn.text)
		_check(not buy_btn.disabled, "buy enabled with enough gold")
		buy_btn.pressed.emit()
	_check(bought == ["reaper_scythe"], "buy_requested fired: %s" % str(bought))
	if shots_dir != "":
		await _shot("detail_recipe")
	# unaffordable
	panel.refresh(hero, items, 100, owned)
	await _frames()
	buy_btn = _find_button(panel._detail_box, "购买")
	_check(buy_btn != null and buy_btn.disabled, "buy disabled when poor")

	# ---- full inventory: replace flow
	var full: Array = []
	for i in range(6):
		full.append(by_id["iron_charm"])
	full[2] = by_id["black_gloves"]
	panel.refresh(hero, items, 9999, full)
	_check(panel.buy_blocker(by_id["rusted_blade"]) == "装备栏已满", "slots full blocker")
	_check(panel.buy_blocker(by_id["coral_helm"]) == "", "recipe whose components are owned still buys with full slots (%s)" % panel.buy_blocker(by_id["coral_helm"]))
	panel.select_item("rusted_blade")
	await _frames()
	var rep_btn := _find_button(panel._detail_box, "替换已选装备")
	_check(rep_btn != null and rep_btn.disabled, "full bar: replace button disabled until a slot is selected")
	_check(_all_text(panel._detail_box).contains("先点击下方装备栏"), "hint to select a slot")
	_check(_find_button(panel._detail_box, "购买") == null, "no plain buy button when full")
	panel._slot_buttons[2].pressed.emit()
	await _frames()
	rep_btn = _find_button(panel._detail_box, "替换已选装备")
	_check(rep_btn != null and not rep_btn.disabled, "replace enabled after selecting slot")
	if shots_dir != "":
		await _shot("replace_full")
	if rep_btn != null:
		rep_btn.pressed.emit()
	_check(replaced == [[2, "rusted_blade"]], "replace_requested(slot, id): %s" % str(replaced))
	_check(bought == ["reaper_scythe"], "replace did not emit buy_requested")
	panel.select_item("void_gaze")
	panel.refresh(hero, items, 10, full)
	await _frames()
	rep_btn = _find_button(panel._detail_box, "替换已选装备")
	_check(rep_btn != null and rep_btn.disabled and _all_text(panel._detail_box).contains("金币不足"), "replace disabled when sale + gold insufficient")
	# next-buy on full bar needs a selected slot
	panel.refresh(hero, items, 9999, full)
	panel.set_build(hero["id"], ["serrated_edge"])
	panel._on_slot_pressed(2)  # deselect
	panel._tab = "build"
	panel._rebuild_grid()
	await _frames()
	var nb := _find_button(panel._list_box, "替换并购买")
	_check(nb != null, "full bar next-buy uses replace wording")

	# ---- sell
	panel.refresh(hero, items, gold, owned)
	panel._sel_slot = -1
	await _frames()
	panel._slot_buttons[1].pressed.emit()
	await _frames()
	var sell_btn := _find_button(panel._detail_box, "出售")
	_check(sell_btn != null, "sell button after selecting slot")
	if sell_btn != null:
		_check(sell_btn.text.contains(str(int(floor(by_id["black_gloves"]["cost"] * 0.7)))), "sell price text: %s" % sell_btn.text)
		sell_btn.pressed.emit()
	_check(sold == [1], "sell_requested fired: %s" % str(sold))
	# close
	panel.close()
	_check(not panel.is_open(), "close")
	panel.refresh(hero, items, gold, owned)  # must not crash while closed

	if shots_dir != "":
		panel.open()
		_tab(panel, "build")
		panel.set_build(hero["id"], ["fog_boots", "bone_ring", "serrated_edge", "reaper_scythe", "stone_heart", "witchbane"])
		panel.refresh(hero, items, 1200, [by_id["fog_boots"], by_id["bone_ring"], by_id["rusted_blade"]])
		await _shot("my_build_progress")
	print("shop_panel_test: %d checks, %d FAIL  (viewport %s)" % [checks, fails, str(vp)])
	quit(1 if fails > 0 else 0)


func _tab(panel: ShopPanel, name: String) -> void:
	panel._tab_buttons[name].button_pressed = true
	panel._tab_buttons[name].pressed.emit()


func _all_text(node: Node) -> String:
	var t := ""
	if node is Label or node is Button:
		t += str(node.text) + "\n"
	for c in node.get_children():
		t += _all_text(c)
	return t


## recommended_build must be valid and role-appropriate for every hero.
func _check_recommended_builds(roster: Array, items: Array, by_id: Dictionary) -> void:
	_check(roster.size() >= 20, "roster has %d heroes" % roster.size())
	var types := {}
	var lanes := {}
	for h in roster:
		var hid: String = h["id"]
		var ids: Array = ShopPanel.recommended_build(h, items)
		var plan: Array = ShopPanel.recommended_build_plan(h, items)
		types[ShopPanel.hero_dmg_type(h)] = true
		lanes[h.get("lane", "")] = true
		_check(ids.size() >= 5 and ids.size() <= 6, "%s build size %d" % [hid, ids.size()])
		_check(plan.size() == ids.size(), "%s plan matches ids" % hid)
		var seen := {}
		var boots := 0
		var off_phys := 0
		var off_magic := 0
		var scav := 0
		var lamp := 0
		var armorish := 0
		for e in plan:
			_check(str(e["reason"]) != "", "%s %s has a reason" % [hid, e["id"]])
		for id in ids:
			_check(by_id.has(id), "%s build id %s exists" % [hid, id])
			_check(not seen.has(id), "%s build has no duplicate %s" % [hid, id])
			seen[id] = true
			if not by_id.has(id):
				continue
			var it: Dictionary = by_id[id]
			boots += 1 if it["cat"] == "move" else 0
			scav += 1 if it["cat"] == "scavenger" else 0
			lamp += 1 if it["cat"] == "lamp" else 0
			armorish += 1 if it["cat"] == "armor" or it["cat"] == "resist" else 0
			if it.has("atk") or it.has("atk_speed") or it.has("armor_pen") or it.has("lifesteal"):
				off_phys += 1
			if it.has("skill_dmg") or it.has("magic_pen") or it.has("spell_vamp"):
				off_magic += 1
			_check(it["cat"] != "consumable", "%s no consumables" % hid)
		_check(boots == 1, "%s has exactly one boots item (%d)" % [hid, boots])
		var classes := ShopPanel.hero_classes(h)
		var has_sig := false
		for id in ids:
			for c in by_id.get(id, {}).get("classes", []):
				if c in classes:
					has_sig = true
		_check(has_sig, "%s build has a signature item of its class %s: %s" % [hid, str(classes), str(ids)])
		var prefs: Dictionary = h.get("ai_build", {})
		var dmg: String = ShopPanel.hero_dmg_type(h)
		if dmg == "phys":
			if float(prefs.get("atk", 0.0)) >= 0.3:
				_check(off_phys >= 1, "%s (phys) gets atk-type items" % hid)
			else:
				_check(armorish >= 2, "%s (phys tank) gets defensive gear" % hid)
			_check(off_magic <= 1, "%s (phys) is not a spell build (%d)" % [hid, off_magic])
		else:
			_check(off_magic >= (2 if float(prefs.get("skill_dmg", 0.0)) >= 0.5 else 1), "%s (magic) gets skill_dmg items (%d)" % [hid, off_magic])
		if h.get("lane", "") == "jungle":
			_check(scav >= 1, "%s (jungle) gets scavenger gear" % hid)
		else:
			_check(scav == 0, "%s (non-jungle) has no scavenger gear" % hid)
		if h.get("lane", "") == "support":
			_check(lamp >= 1, "%s (support) gets lamp gear" % hid)
	_check(types.has("phys") and types.has("magic"), "both damage types covered")
	for l in ["top", "mid", "bot", "jungle", "support"]:
		_check(lanes.has(l), "lane %s covered" % l)


func _find_button(node: Node, prefix: String) -> Button:
	for c in node.get_children():
		if c is Button and c.text.begins_with(prefix):
			return c
		var r := _find_button(c, prefix)
		if r != null:
			return r
	return null


func _shot(name: String) -> void:
	await _frames(4)
	var img := root.get_texture().get_image()
	var path := "%s/shop_%dx%d_%s.png" % [shots_dir, img.get_width(), img.get_height(), name]
	img.save_png(path)
	print("saved ", path)


func _validate_catalog(items: Array) -> void:
	var ids := {}
	var cats: Dictionary = {}
	var role = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/role_names.json"))
	var valid_cats: Array = role["item_categories"].keys()
	for it in items:
		ids[it["id"]] = it
	for it in items:
		var id: String = it["id"]
		_check(it["cat"] in valid_cats, "%s valid cat %s" % [id, it["cat"]])
		cats[it["cat"]] = int(cats.get(it["cat"], 0)) + 1
		_check(float(it["cost"]) >= 300.0 and float(it["cost"]) <= 3000.0, "%s cost range" % id)
		_check(int(it["tier"]) >= 1 and int(it["tier"]) <= 3, "%s tier" % id)
		_check(str(it.get("name", "")) != "" and str(it.get("desc", "")) != "", "%s name/desc" % id)
		_check(FileAccess.file_exists("res://assets/art/item_%s.png" % id), "%s icon file" % id)
		_check(ResourceLoader.exists("res://assets/art/item_%s.png" % id), "%s icon imported" % id)
		var has_stat := false
		for k in it.keys():
			if k in META_KEYS:
				continue
			_check(k in ALLOWED_STATS, "%s stat key %s allowed" % [id, k])
			has_stat = true
		_check(has_stat, "%s has at least one stat" % id)
		var sum := 0.0
		for c in it.get("build_from", []):
			_check(ids.has(c), "%s recipe component %s exists" % [id, c])
			if ids.has(c):
				_check(int(ids[c]["tier"]) < int(it["tier"]), "%s component %s lower tier" % [id, c])
				sum += float(ids[c]["cost"])
		if it.has("build_from"):
			_check(sum < float(it["cost"]), "%s costs more than its components" % id)
		if int(it["tier"]) == 1:
			_check(not it.has("build_from"), "%s tier 1 has no recipe" % id)
		else:
			_check(it.has("build_from"), "%s tier>1 has recipe" % id)
		_check(not _has_cycle(it["id"], ids, []), "%s recipe cycle" % id)
	_check(ids.size() == items.size(), "item ids unique")
	# v0.7: unique Chinese names, passives well formed, new items present, class / counter coverage
	var names := {}
	for it in items:
		names[str(it["name"])] = int(names.get(str(it["name"]), 0)) + 1
		var nm: String = str(it["name"])
		_check(nm.unicode_at(0) >= 0x4E00 and nm.unicode_at(0) <= 0x9FFF, "%s name is Chinese (%s)" % [it["id"], nm])
	for nm in names.keys():
		_check(int(names[nm]) == 1, "item name %s unique" % nm)
	_check(items.size() >= 80, "catalog has >= 80 items (%d)" % items.size())
	for nid in NEW_V07:
		_check(ids.has(nid) and ids[nid].has("passive"), "new item %s exists with a passive" % nid)
	var sig := {}
	var counters := {"anti_tank": 0, "anti_heal": 0, "anti_shield": 0, "anti_cc": 0}
	for it in items:
		var p = it.get("passive", null)
		if p != null:
			_check(p is Dictionary and str(p.get("type", "")) in PASSIVE_TYPES and str(p.get("id", "")) != "" and float(p.get("value", 0.0)) > 0.0,
				"%s passive has id / known type / value" % it["id"])
			_check(str(it.get("unique", "")) != "", "%s passive has tooltip text (unique)" % it["id"])
			if p.has("pct_hp") or str(p.get("type", "")) == "giant_slayer":
				counters["anti_tank"] += 1
			if str(JSON.stringify(p.get("fx", {}))).contains("wound"):
				counters["anti_heal"] += 1
			if str(p.get("type", "")) == "shield_break":
				counters["anti_shield"] += 1
			if str(p.get("type", "")) in ["cc_ward", "on_cc"]:
				counters["anti_cc"] += 1
		if int(it["tier"]) == 3:
			for c in it.get("classes", []):
				sig[c] = int(sig.get(c, 0)) + 1
	for c in CLASS_WORDS:
		_check(int(sig.get(c, 0)) >= 2, "class %s has >= 2 signature T3 items (%d)" % [c, int(sig.get(c, 0))])
	for k in counters.keys():
		_check(int(counters[k]) >= 2, "%s items >= 2 (%d)" % [k, int(counters[k])])
	for cat in valid_cats:
		if cat == "consumable":
			continue
		_check(int(cats.get(cat, 0)) >= 5, "category %s has >=5 items (%d)" % [cat, int(cats.get(cat, 0))])
	print("catalog: %d items, per category %s" % [items.size(), str(cats)])


func _has_cycle(id: String, ids: Dictionary, path: Array) -> bool:
	if id in path:
		return true
	if not ids.has(id):
		return false
	var p := path.duplicate()
	p.append(id)
	for c in ids[id].get("build_from", []):
		if _has_cycle(c, ids, p):
			return true
	return false
