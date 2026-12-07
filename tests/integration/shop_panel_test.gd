extends SceneTree
## ShopPanel + item catalog test. Asserts catalog integrity (cats, costs, icons, recipes, stat keys), then drives a real
## ShopPanel (signals, recipe discount, sell, centering) and optionally saves screenshots.
## Run:  timeout 120 $G --headless --path . --script res://tests/integration/shop_panel_test.gd
## Shots: xvfb-run -a -s "-screen 0 1280x720x24" timeout 90 $G --rendering-driver opengl3 --path . \
##          --script res://tests/integration/shop_panel_test.gd -- --shots=production/qa/evidence/items
## (pass --size=1920x1080 together with a matching xvfb screen for the second resolution). Exit code 1 on FAIL.

const ALLOWED_STATS = ["hp", "atk", "armor", "mr", "skill_dmg", "atk_speed", "cdr", "lifesteal", "spell_vamp", "hp_regen", "sanity_regen",
	"sanity_max", "speed", "armor_pen", "magic_pen", "heal_power", "tenacity", "thorns", "jungle_dmg", "camp_gold"]
const META_KEYS = ["id", "name", "cat", "cost", "tier", "desc", "build_from", "unique"]

var fails := 0
var checks := 0
var started := false
var shots_dir := ""
var want_size := Vector2i.ZERO
var bought: Array = []
var sold: Array = []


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
	_check(ln.size() == 1 and ln[0] == "攻击速度 +20%", "stat_lines percent format: %s" % str(ln))
	_check(ShopPanel.stat_lines(by_id["fog_boots"])[0] == "移动速度 +0.6", "stat_lines flat decimal")
	_check("生命回复 +3/秒" in ShopPanel.stat_lines(by_id["plague_mask"]), "stat_lines per second")
	_check(ShopPanel.item_summary(by_id["bone_ring"]).contains("生命 +100"), "item_summary")
	var tip := ShopPanel.item_tooltip(by_id["bone_dagger"], items)
	_check(tip.contains("配方：锈蚀短刃 + 黑手套") and tip.contains("骨匕首"), "tooltip recipe line: %s" % tip)
	var dp := ShopPanel.discounted_price(by_id["bone_dagger"], by_id, ["rusted_blade", "x"])
	_check(dp["price"] == by_id["bone_dagger"]["cost"] - by_id["rusted_blade"]["cost"] and dp["missing"] == ["black_gloves"], "discounted_price partial")
	dp = ShopPanel.discounted_price(by_id["bone_dagger"], by_id, ["rusted_blade", "black_gloves"])
	_check(dp["price"] == by_id["bone_dagger"]["cost"] - 750, "discounted_price full")

	# ---- live panel
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var panel := ShopPanel.new()
	host.add_child(panel)
	panel.buy_requested.connect(func(id): bought.append(id))
	panel.sell_requested.connect(func(i): sold.append(i))
	var hero: Dictionary = roster[0]
	var owned: Array = [by_id["rusted_blade"], by_id["black_gloves"]]
	var gold := 3000
	panel.refresh(hero, items, gold, owned)
	await _frames()
	_check(not panel.is_open(), "starts closed")
	panel.toggle()
	await _frames()
	_check(panel.is_open(), "toggle opens")
	_check(panel._cells.size() == items.size(), "all tab lists every item (%d/%d)" % [panel._cells.size(), items.size()])
	_check(absf(panel.get_sell_ratio() - 0.7) < 0.001, "sell ratio 0.7 from balance")
	# centering
	var vp := root.get_visible_rect().size
	var c: Vector2 = panel._panel.get_global_rect().get_center()
	_check(absf(c.x - vp.x * 0.5) < 2.0 and absf(c.y - vp.y * 0.5) < 2.0, "panel centered: %s vs %s" % [str(c), str(vp * 0.5)])
	_check(panel._panel.get_global_rect().size.x <= vp.x and panel._panel.get_global_rect().size.y <= vp.y, "panel fits viewport")
	# tabs: all categories with items get a tab, each has >=5 items
	for cat in ShopPanel.category_order():
		var n := 0
		for it in items:
			if it["cat"] == cat:
				n += 1
		if n > 0:
			_check(panel._tab_buttons.has(cat), "tab for %s" % cat)
	_check(panel._tab_buttons.has("all") and panel._tab_buttons.has("recommend"), "all + recommend tabs")
	if shots_dir != "":
		await _shot("all")
	# category tab
	panel._tab_buttons["spell"].button_pressed = true
	panel._tab_buttons["spell"].pressed.emit()
	await _frames()
	var spell_n := 0
	for it in items:
		if it["cat"] == "spell":
			spell_n += 1
	_check(panel._cells.size() == spell_n, "spell tab filters (%d vs %d)" % [panel._cells.size(), spell_n])
	if shots_dir != "":
		await _shot("category_spell")
	# recommended (mage hero)
	var mage: Dictionary = {}
	for h in roster:
		if h.get("ai_build", {}).get("skill_dmg", 0.0) >= 1.0:
			mage = h
			break
	panel.refresh(mage, items, gold, owned)
	panel._tab_buttons["recommend"].button_pressed = true
	panel._tab_buttons["recommend"].pressed.emit()
	await _frames()
	_check(panel._cells.size() > 0, "recommend tab has items for %s" % str(mage.get("id")))
	for cell in panel._cells:
		_check(cell["item"]["cat"] != "attack" or cell["item"].has("skill_dmg"), "mage recommendation excludes plain attack gear (%s)" % cell["item"]["id"])
	panel.refresh(hero, items, gold, owned)
	# search
	panel._tab_buttons["all"].button_pressed = true
	panel._tab_buttons["all"].pressed.emit()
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
	# slots full blocks non-recipe purchase
	var full: Array = []
	for i in range(6):
		full.append(by_id["iron_charm"])
	panel.refresh(hero, items, 9999, full)
	_check(panel.buy_blocker(by_id["rusted_blade"]) == "装备栏已满", "slots full blocker")
	_check(panel.buy_blocker(by_id["coral_helm"]) == "", "recipe with 2 components fits a full bar? %s" % panel.buy_blocker(by_id["coral_helm"]))
	# sell
	panel.refresh(hero, items, gold, owned)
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

	print("shop_panel_test: %d checks, %d FAIL  (viewport %s)" % [checks, fails, str(vp)])
	quit(1 if fails > 0 else 0)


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
