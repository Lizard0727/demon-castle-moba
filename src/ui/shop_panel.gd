class_name ShopPanel
extends Control
## Shop UI: category tabs, searchable item grid, detail pane with recipe tree, equipment slots.
## The panel never owns game state. The HUD calls `refresh(player, items_data, gold, owned_items)`
## whenever it wants the view updated (cheap, call it every frame while open) and listens to
## `buy_requested(item_id)` / `sell_requested(slot_index)`.
##
## Recipe discount contract (the engine must mirror `discounted_price`): every owned copy of a DIRECT
## component of `build_from` is consumed once and its cost is deducted from the full price.

signal buy_requested(item_id: String)
signal sell_requested(slot_index: int)
signal opened
signal closed
## Emitted when the player edits their custom loadout (hero_id, ordered item ids). The HUD persists it.
signal build_changed(hero_id: String, ids: Array)
## Emitted instead of buy_requested when the equipment bar is full and a slot was chosen to be replaced.
signal replace_requested(slot_index: int, item_id: String)

const ART_DIR := "res://assets/art/"
const ROLE_NAMES_PATH := "res://assets/data/role_names.json"
const BALANCE_PATH := "res://assets/data/match_balance.json"
const CELL_SIZE := Vector2(112, 124)
const DETAIL_WIDTH := 350.0
const TAB_ALL := "all"
const TAB_RECOMMEND := "recommend"
const TAB_BUILD := "build"

## Display order and Chinese labels of every stat key. fmt: n = number, p = percent, s = per second.
const STAT_INFO := {
	"hp": ["生命", "n"], "atk": ["攻击力", "n"], "armor": ["护甲", "n"], "mr": ["魔抗", "n"],
	"skill_dmg": ["技能伤害", "p"], "atk_speed": ["攻击速度", "p"], "cdr": ["冷却缩减", "p"],
	"lifesteal": ["物理吸血", "p"], "spell_vamp": ["法术吸血", "p"],
	"armor_pen": ["物穿", "p"], "magic_pen": ["魔穿", "p"],
	"hp_regen": ["生命回复", "s"], "sanity_regen": ["理智回复", "s"], "sanity_max": ["理智上限", "n"],
	"speed": ["移动速度", "n"], "heal_power": ["治疗强度", "p"], "tenacity": ["韧性", "p"], "thorns": ["反伤", "p"],
	"jungle_dmg": ["对野怪伤害", "p"], "camp_gold": ["野怪金币", "p"],
}
const STAT_KEYS := ["hp", "atk", "armor", "mr", "skill_dmg", "atk_speed", "cdr", "lifesteal", "spell_vamp", "armor_pen",
	"magic_pen", "hp_regen", "sanity_regen", "sanity_max", "speed", "heal_power", "tenacity", "thorns", "jungle_dmg", "camp_gold"]
## Rough ranking weights (gold-ish value per stat unit, = tools/balance/item_efficiency.py VALUE, v0.7 flat item stats)
## used to rank items for the recommended build / "推荐" tab.
const REC_WEIGHT := {
	"hp": 1.0, "atk": 15.0, "armor": 15.0, "mr": 15.0, "skill_dmg": 2200.0, "atk_speed": 1700.0, "cdr": 4000.0,
	"lifesteal": 4500.0, "spell_vamp": 3600.0, "hp_regen": 45.0, "sanity_regen": 200.0, "sanity_max": 8.0, "speed": 600.0,
	"armor_pen": 3000.0, "magic_pen": 3000.0, "heal_power": 1100.0, "tenacity": 1000.0, "thorns": 800.0,
	"jungle_dmg": 600.0, "camp_gold": 800.0,
}
## Fit bonus for an item whose `classes` share a class word with the hero's `role` (signature items).
const CLASS_FIT_BONUS := 1.3
const CAT_COLORS := {
	"attack": Color(0.78, 0.31, 0.26), "spell": Color(0.62, 0.40, 0.88), "armor": Color(0.76, 0.60, 0.34),
	"resist": Color(0.30, 0.70, 0.74), "lamp": Color(0.90, 0.72, 0.30), "scavenger": Color(0.55, 0.68, 0.30),
	"move": Color(0.45, 0.60, 0.80), "consumable": Color(0.70, 0.70, 0.70),
}
const TIER_TEXT := ["", "Ⅰ", "Ⅱ", "Ⅲ"]
const COL_GOLD := Color(1.0, 0.85, 0.5)
const COL_BAD := Color(0.95, 0.42, 0.38)
const COL_GOOD := Color(0.55, 0.88, 0.5)
const COL_DIM := Color(0.62, 0.60, 0.66)

## Refund fraction when selling. < 0 reads hero.sell_ratio from match_balance.json (default 0.7).
var sell_ratio: float = -1.0
## Equipment slots. < 1 reads hero.max_items from match_balance.json (default 6).
var max_slots: int = 0

static var _icon_cache: Dictionary = {}
static var _cat_names: Dictionary = {}
static var _cat_order: Array = []

var _items: Array = []
var _by_id: Dictionary = {}
var _owned: Array = []
var _owned_ids: Array = []
var _gold: int = 0
var _hero: Dictionary = {}
var _tab: String = TAB_BUILD
var _builds: Dictionary = {}
var _hero_id: String = ""
var _default_cache: Dictionary = {}
var _list_sig: String = ""
var _query: String = ""
var _sel_id: String = ""
var _sel_slot: int = -1
var _notice: String = ""
var _cells: Array = []
var _tab_buttons: Dictionary = {}
var _tab_group: ButtonGroup = ButtonGroup.new()
var _detail_sig: String = ""
var _slots_sig: String = ""
var _items_sig: int = 0
var _is_built: bool = false
var _balance: Dictionary = {}

var _backdrop: ColorRect
var _panel: PanelContainer
var _search: LineEdit
var _gold_label: Label
var _slot_label: Label
var _tabs_box: HFlowContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _empty_label: Label
var _list_box: VBoxContainer
var _detail_box: VBoxContainer
var _slot_buttons: Array = []
var _notice_label: Label


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	get_viewport().size_changed.connect(_layout)
	resized.connect(_layout)
	_layout()


# ---------------------------------------------------------------- public API

func open() -> void:
	if visible:
		return
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_layout()
	_rebuild_grid()
	_update_all(true)
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _search != null:
		_search.release_focus()
	closed.emit()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func is_open() -> bool:
	return visible


## Feeds the latest game state (cheap; call every frame while open). `player` is the hero Unit
## (its `hero_data`, `gold` and `items` are read), or a Dictionary of hero data, or null.
## `gold` / `owned_items` default to player.gold / player.items; owned entries may be item dicts or ids.
func refresh(player, items_data: Array, gold = null, owned_items = null) -> void:
	if gold == null:
		gold = player.get("gold") if player is Object else 0
	if owned_items == null:
		owned_items = player.get("items") if player is Object else []
	var hero: Dictionary = {}
	if player is Dictionary:
		hero = player
	elif player is Object and player.get("hero_data") is Dictionary:
		hero = player.get("hero_data")
	var sig := items_data.size() * 7919 + (hash(str(items_data[0]["id"]) + str(items_data[-1]["id"])) if not items_data.is_empty() else 0)
	var catalog_changed: bool = sig != _items_sig or _items.is_empty()
	if catalog_changed:
		_items = items_data
		_items_sig = sig
		_by_id.clear()
		for it in _items:
			_by_id[str(it["id"])] = it
	if str(hero.get("id", "")) != _hero_id:
		_hero_id = str(hero.get("id", ""))
		_list_sig = ""
		_detail_sig = ""
	_hero = hero
	_gold = int(gold)
	_owned = []
	_owned_ids = []
	for o in owned_items:
		var oid: String = str(o["id"]) if o is Dictionary else str(o)
		_owned_ids.append(oid)
		_owned.append(_by_id.get(oid, {"id": oid, "name": oid, "cost": 0, "cat": ""}))
	if not _is_built:
		return
	if catalog_changed:
		_rebuild_tabs()
		_rebuild_grid()
	if visible:
		_update_all(catalog_changed)


## Shows a one-line message (for example "金币或装备栏不足") under the buy button.
func set_notice(text: String) -> void:
	_notice = text
	if _notice_label != null:
		_notice_label.text = text


func select_item(item_id: String) -> void:
	_sel_id = item_id
	_detail_sig = ""
	if _is_built:
		_update_all(false)


## Loads a saved custom loadout for `hero_id` (empty list = no saved build, the system recommendation is used).
func set_build(hero_id: String, ids: Array) -> void:
	var clean: Array = []
	for i in ids:
		var id := str(i)
		if id not in clean and (_by_id.is_empty() or _by_id.has(id)) and clean.size() < get_max_slots():
			clean.append(id)
	if clean.is_empty():
		_builds.erase(hero_id)
	else:
		_builds[hero_id] = clean
	_list_sig = ""
	_detail_sig = ""
	if _is_built and visible:
		_update_all(true)


## The current hero's loadout (saved, edited, or the system recommendation).
func get_build() -> Array:
	if _builds.has(_hero_id):
		return _builds[_hero_id]
	var key := "%s|%d" % [_hero_id, _items.size()]
	if not _default_cache.has(key):
		_default_cache[key] = recommended_build(_hero, _items)
	return _default_cache[key]


func get_sell_ratio() -> float:
	if sell_ratio >= 0.0:
		return sell_ratio
	return float(_balance_get("hero", "sell_ratio", 0.7))


func get_max_slots() -> int:
	if max_slots >= 1:
		return max_slots
	return int(_balance_get("hero", "max_items", 6))


func sell_price(item: Dictionary) -> int:
	return int(floor(float(item.get("cost", 0)) * get_sell_ratio()))


## Empty string when the item can be bought, otherwise the Chinese reason it cannot.
func buy_blocker(item: Dictionary) -> String:
	var info := discounted_price(item, _by_id, _owned_ids)
	if _owned_ids.size() - info["owned_components"].size() + 1 > get_max_slots():
		return "装备栏已满"
	if _gold < int(info["price"]):
		return "金币不足（还差 %d）" % (int(info["price"]) - _gold)
	return ""


## What the main action button does for `item`: {mode: "buy"|"replace", enabled, hint, price}.
func purchase_action(item: Dictionary) -> Dictionary:
	var info := discounted_price(item, _by_id, _owned_ids)
	var full: bool = _owned_ids.size() - info["owned_components"].size() + 1 > get_max_slots()
	if not full:
		var hint := ""
		if _gold < int(info["price"]):
			hint = "金币不足（还差 %d）" % (int(info["price"]) - _gold)
		return {"mode": "buy", "enabled": hint == "", "hint": hint, "price": int(info["price"])}
	if _sel_slot < 0 or _sel_slot >= _owned.size():
		return {"mode": "replace", "enabled": false, "hint": "装备栏已满：先点击下方装备栏选择要替换的装备", "price": int(info["price"])}
	var rest: Array = _owned_ids.duplicate()
	rest.remove_at(_sel_slot)
	var info2 := discounted_price(item, _by_id, rest)
	var refund := sell_price(_owned[_sel_slot])
	var hint2 := ""
	if _gold + refund < int(info2["price"]):
		hint2 = "金币不足（卖出后还差 %d）" % (int(info2["price"]) - _gold - refund)
	return {"mode": "replace", "enabled": hint2 == "", "hint": hint2, "price": int(info2["price"]), "refund": refund}


## Per-entry state of a loadout against what the hero owns: "owned" | "merged" | "next" | "todo".
func build_states(ids: Array) -> Array:
	var pool: Array = _owned_ids.duplicate()
	var out: Array = []
	var next_found := false
	for id in ids:
		var idx := pool.find(id)
		if idx >= 0:
			pool.remove_at(idx)
			out.append("owned")
			continue
		var merged := false
		for o in _owned_ids:
			if id in _lineage(str(o), _by_id):
				merged = true
				break
		if merged:
			out.append("merged")
		elif not next_found:
			out.append("next")
			next_found = true
		else:
			out.append("todo")
	return out


## The item id the "购买下一件" button buys: the next build item, or (when it is too expensive) its
## most expensive affordable missing component. Empty when the build is complete.
func next_purchase() -> String:
	var ids := get_build()
	var states := build_states(ids)
	for i in range(ids.size()):
		if states[i] != "next" or not _by_id.has(ids[i]):
			continue
		var it: Dictionary = _by_id[ids[i]]
		if purchase_action(it)["enabled"]:
			return str(ids[i])
		var info := discounted_price(it, _by_id, _owned_ids)
		var best := ""
		var best_cost := -1
		for c in info["missing"]:
			if _by_id.has(c) and purchase_action(_by_id[c])["enabled"] and int(_by_id[c]["cost"]) > best_cost:
				best = str(c)
				best_cost = int(_by_id[c]["cost"])
		return best if best != "" else str(ids[i])
	return ""


# ---------------------------------------------------------------- static helpers (reusable by the HUD)

static func format_stat(key: String, value) -> String:
	var info: Array = STAT_INFO.get(key, [key, "n"])
	var v: float = float(value)
	var text: String
	match info[1]:
		"p":
			var p := v * 100.0
			text = ("%d%%" % int(round(p))) if absf(p - round(p)) < 0.05 else ("%.1f%%" % p)
		_:
			text = ("%d" % int(round(v))) if absf(v - round(v)) < 0.005 else String.num(v, 1)
	if info[1] == "s":
		text += "/秒"
	return "%s +%s" % [info[0], text]


static func stat_lines(item: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k in STAT_KEYS:
		if item.has(k) and absf(float(item[k])) > 0.00001:
			out.append(format_stat(k, item[k]))
	return out


## Compact one-line stat summary ("攻击力 +12 攻击速度 +20%").
static func item_summary(item: Dictionary) -> String:
	return "  ".join(PackedStringArray(stat_lines(item)))


## Multi-line tooltip: name, price, stats, recipe (needs `items_data` to resolve component names), flavour text.
static func item_tooltip(item: Dictionary, items_data: Array = []) -> String:
	var lines: Array[String] = []
	lines.append("%s  [%s%s]  %d 金" % [item.get("name", item.get("id", "?")), category_name(str(item.get("cat", ""))),
		(" " + TIER_TEXT[clampi(int(item.get("tier", 1)), 1, 3)]), int(item.get("cost", 0))])
	lines.append_array(stat_lines(item))
	if item.has("unique"):
		lines.append("特效：%s" % item["unique"])
	if item.has("build_from") and not items_data.is_empty():
		var by_id := {}
		for it in items_data:
			by_id[str(it["id"])] = it
		var names: Array[String] = []
		for c in item["build_from"]:
			names.append(str(by_id[c]["name"]) if by_id.has(c) else str(c))
		lines.append("配方：%s" % " + ".join(PackedStringArray(names)))
	if item.has("desc"):
		lines.append(str(item["desc"]))
	return "\n".join(PackedStringArray(lines))


## Price after consuming owned direct components. Returns {price, discount, owned_components, missing}.
static func discounted_price(item: Dictionary, by_id: Dictionary, owned_ids: Array) -> Dictionary:
	var pool: Array = owned_ids.duplicate()
	var have: Array = []
	var missing: Array = []
	var discount := 0
	for c in item.get("build_from", []):
		var idx := pool.find(c)
		if idx >= 0 and by_id.has(c):
			pool.remove_at(idx)
			have.append(c)
			discount += int(by_id[c].get("cost", 0))
		else:
			missing.append(c)
	return {"price": maxi(0, int(item.get("cost", 0)) - discount), "discount": discount, "owned_components": have, "missing": missing}


static func category_name(cat: String) -> String:
	_load_role_names()
	if _cat_names.has(cat):
		return str(_cat_names[cat]["name"])
	return cat


static func category_order() -> Array:
	_load_role_names()
	return _cat_order


static func item_icon(item_id: String) -> Texture2D:
	if _icon_cache.has(item_id):
		return _icon_cache[item_id]
	var path := "%sitem_%s.png" % [ART_DIR, item_id]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	_icon_cache[item_id] = tex
	return tex


## Stats that make an item "physical" / "magical" offence for the build planner.
const OFF_PHYS := ["atk", "atk_speed", "armor_pen", "lifesteal"]
const OFF_MAGIC := ["skill_dmg", "magic_pen", "spell_vamp"]
## Implicit stat weights added when the hero's `ai_build` does not list the key (role niches).
const IMPLICIT_ALL := {"speed": 0.25}
const IMPLICIT_PHYS := {"armor_pen": 0.5}
const IMPLICIT_MAGIC := {"magic_pen": 0.5}
const IMPLICIT_TANK := {"tenacity": 0.4, "thorns": 0.3}
const IMPLICIT_SUPPORT := {"heal_power": 0.8}
const IMPLICIT_JUNGLE := {"jungle_dmg": 0.6, "camp_gold": 0.4}
const DEFENCE_WEIGHT := {"hp": 1.0, "armor": 1.0, "mr": 1.0, "tenacity": 0.3, "hp_regen": 0.3, "thorns": 0.2}


## "phys" or "magic": hero field `dmg_type`, otherwise inferred from the `ai_build` weights.
static func hero_dmg_type(hero: Dictionary) -> String:
	var t: String = str(hero.get("dmg_type", ""))
	if t == "phys" or t == "magic":
		return t
	var prefs: Dictionary = hero.get("ai_build", {})
	return "magic" if float(prefs.get("skill_dmg", 0.0)) > float(prefs.get("atk", 0.0)) else "phys"


## Role flags of a hero: {dmg, jungle, support, tank}.
static func hero_roles(hero: Dictionary) -> Dictionary:
	var prefs: Dictionary = hero.get("ai_build", {})
	var defence: float = float(prefs.get("hp", 0.0)) + float(prefs.get("armor", 0.0)) + float(prefs.get("mr", 0.0))
	var offence: float = maxf(float(prefs.get("atk", 0.0)), float(prefs.get("skill_dmg", 0.0)))
	return {"dmg": hero_dmg_type(hero), "jungle": str(hero.get("lane", "")) == "jungle", "support": str(hero.get("lane", "")) == "support",
		"tank": defence >= 1.5 and defence >= offence * 1.8}


static func _hero_weights(hero: Dictionary) -> Dictionary:
	var roles := hero_roles(hero)
	var w: Dictionary = {}
	for k in hero.get("ai_build", {}).keys():
		w[k] = float(hero["ai_build"][k])
	var layers: Array = [IMPLICIT_ALL, IMPLICIT_MAGIC if roles["dmg"] == "magic" else IMPLICIT_PHYS]
	if roles["tank"]:
		layers.append(IMPLICIT_TANK)
	if roles["support"]:
		layers.append(IMPLICIT_SUPPORT)
	if roles["jungle"]:
		layers.append(IMPLICIT_JUNGLE)
	for layer in layers:
		for k in layer.keys():
			if not w.has(k):
				w[k] = float(layer[k])
	return w


## Class words of a hero from its `role` text ("刺客/突袭" -> ["刺客", "突袭"]; 远程射手 counts as 射手).
static func hero_classes(hero: Dictionary) -> Array:
	var out: Array = []
	for part in str(hero.get("role", "")).split("/"):
		out.append("射手" if part == "远程射手" else part)
	return out


## Weighted stat value per gold of `item` under stat weights `w`. An item passive counts with its gold `value` scaled
## by the mean weight of the item's stats (so a passive on an off-role item stays unattractive). `classes` (the hero's
## class words) gives signature items a CLASS_FIT_BONUS.
static func _fit(item: Dictionary, w: Dictionary, classes: Array = []) -> float:
	var s := 0.0
	var wsum := 0.0
	var vsum := 0.0
	for k in REC_WEIGHT.keys():
		if item.has(k):
			var v := float(item[k]) * float(REC_WEIGHT[k])
			vsum += v
			if w.has(k):
				s += float(w[k]) * v
				wsum += float(w[k]) * v
	var p = item.get("passive", null)
	if p is Dictionary and vsum > 0.0:
		s += float(p.get("value", 0.0)) * wsum / vsum
	if not classes.is_empty():
		for c in item.get("classes", []):
			if c in classes:
				s *= CLASS_FIT_BONUS
				break
	return s / maxf(1.0, float(item.get("cost", 1)))


static func _top_stats(item: Dictionary, w: Dictionary, n: int = 2) -> String:
	var parts: Array = []
	for k in w.keys():
		if item.has(k):
			parts.append([float(w[k]) * float(item[k]) * float(REC_WEIGHT.get(k, 1.0)), str(STAT_INFO[k][0]) if STAT_INFO.has(k) else k])
	parts.sort_custom(func(a, b): return a[0] > b[0])
	var names: Array[String] = []
	for i in range(mini(n, parts.size())):
		names.append(parts[i][1])
	return "、".join(PackedStringArray(names))


## All component ids of `id`, recursively.
static func _lineage(id: String, by_id: Dictionary) -> Array:
	var out: Array = []
	if not by_id.has(id):
		return out
	for c in by_id[id].get("build_from", []):
		out.append(c)
		out.append_array(_lineage(c, by_id))
	return out


static func _pick(items_data: Array, w: Dictionary, accept: Callable, banned: Array, classes: Array = []) -> Dictionary:
	var best: Dictionary = {}
	var best_s := 0.0
	for it in items_data:
		if str(it["id"]) in banned or not accept.call(it):
			continue
		var sc := _fit(it, w, classes)
		if sc > best_s:
			best_s = sc
			best = it
	return best


## Ordered purchase plan [{id, reason}] (~6 items): early item, boots, three core items, one defensive item.
## Derived from dmg_type, lane/role (jungle -> 拾荒 gear, support -> 守灯 gear), `ai_build` weights and stat efficiency.
static func recommended_build_plan(hero: Dictionary, items_data: Array) -> Array:
	var plan: Array = []
	if hero.is_empty() or items_data.is_empty():
		return plan
	var roles := hero_roles(hero)
	var w := _hero_weights(hero)
	var by_id := {}
	for it in items_data:
		by_id[str(it["id"])] = it
	var jungle: bool = roles["jungle"]
	var support: bool = roles["support"]
	var magic: bool = roles["dmg"] == "magic"
	var prefs: Dictionary = hero.get("ai_build", {})
	var classes := hero_classes(hero)
	var picked: Array = []
	var banned: Array = []

	# boots first (kept as slot 2 of the plan)
	var boots: Dictionary = _pick(items_data, w, func(it): return it.get("cat", "") == "move" and int(it.get("tier", 1)) >= 2, [])
	# curated loadout (hero field `core_items`, v0.7): 5 finished items in purchase order, boots second
	var curated := _curated_plan(hero, by_id, boots, w)
	if not curated.is_empty():
		return curated
	# early item
	var start: Dictionary
	if jungle:
		start = _pick(items_data, w, func(it): return it.get("cat", "") == "scavenger" and int(it.get("tier", 1)) == 2, [])
	elif support:
		start = _pick(items_data, w, func(it): return it.get("cat", "") == "lamp" and int(it.get("tier", 1)) == 2, [])
	else:
		var offence_cats: Array = ["spell"] if magic else ["attack"]
		if roles["tank"]:
			offence_cats = ["armor"]
		start = _pick(items_data, w, func(it): return it.get("cat", "") in offence_cats and int(it.get("tier", 1)) == 1, [])
	if start.is_empty():
		start = _pick(items_data, w, func(it): return int(it.get("tier", 1)) == 1 and it.get("cat", "") != "move", [])

	# core items (tier 3)
	var cores: Array = []
	var forced: Array = []
	# a signature item of the hero's class first (items with `classes`, docs/balance-v0.7.md)
	forced.append(func(it): return _shares(it.get("classes", []), classes))
	if jungle:
		forced.append(func(it): return it.get("cat", "") == "scavenger")
	if support:
		forced.append(func(it): return it.get("cat", "") == "lamp")
	if magic and float(prefs.get("skill_dmg", 0.0)) > 0.0:
		forced.append(func(it): return it.has("skill_dmg"))
	if not magic and float(prefs.get("atk", 0.0)) >= 0.3:
		forced.append(func(it): return it.has("atk") and it.get("cat", "") == "attack")
	var start_id: String = str(start.get("id", ""))
	var need_cores := 3
	for f in forced:
		if cores.size() >= need_cores:
			break
		var c: Dictionary = _pick(items_data, w, func(it): return int(it.get("tier", 1)) == 3 and it.get("cat", "") != "move" and f.call(it), banned, classes)
		if c.is_empty() or _already(cores, c):
			continue
		cores.append(c)
		banned.append(str(c["id"]))
		banned.append_array(_lineage(str(c["id"]), by_id))
	while cores.size() < need_cores:
		var c2: Dictionary = {}
		var best := 0.0
		for it in items_data:
			if int(it.get("tier", 1)) != 3 or it.get("cat", "") == "move" or str(it["id"]) in banned:
				continue
			if it.get("cat", "") == "scavenger" and not jungle:
				continue
			var sc := _fit(it, w, classes)
			if start_id != "" and start_id in _lineage(str(it["id"]), by_id):
				sc *= 1.1
			if sc > best:
				best = sc
				c2 = it
		if c2.is_empty():
			break
		cores.append(c2)
		banned.append(str(c2["id"]))
		banned.append_array(_lineage(str(c2["id"]), by_id))

	# defensive item: the resistance the cores lack
	var armor_cores := 0
	for c in cores:
		if c.get("cat", "") == "armor" or float(c.get("armor", 0.0)) > 0.0:
			armor_cores += 1
	var want_cat: String = "resist" if (roles["tank"] or armor_cores > 0) else "armor"
	var def_item: Dictionary = _pick(items_data, DEFENCE_WEIGHT, func(it): return it.get("cat", "") == want_cat and int(it.get("tier", 1)) == 3, banned)
	if def_item.is_empty():
		def_item = _pick(items_data, DEFENCE_WEIGHT, func(it): return it.get("cat", "") in ["armor", "resist"] and int(it.get("tier", 1)) >= 2, banned)

	if not start.is_empty():
		plan.append({"id": str(start["id"]), "reason": "起手：价格低、贴合主属性（%s）" % _top_stats(start, w)})
	if not boots.is_empty():
		plan.append({"id": str(boots["id"]), "reason": "鞋子：%s" % _top_stats(boots, w, 3)})
	for i in range(cores.size()):
		plan.append({"id": str(cores[i]["id"]), "reason": "%s：%s" % ["核心装", _top_stats(cores[i], w, 3)]})
	if not def_item.is_empty():
		plan.append({"id": str(def_item["id"]), "reason": "保命：补%s（%s）" % ["魔抗" if want_cat == "resist" else "护甲", _top_stats(def_item, DEFENCE_WEIGHT, 2)]})
	return plan


## Plan from the hero's hand-picked `core_items` (tier-3, non-boots ids; unknown ids are skipped). Empty when the hero
## has fewer than 4 valid entries (then the automatic planner runs).
static func _curated_plan(hero: Dictionary, by_id: Dictionary, boots: Dictionary, w: Dictionary) -> Array:
	var cores: Array = []
	for id in hero.get("core_items", []):
		var it: Dictionary = by_id.get(str(id), {})
		if not it.is_empty() and int(it.get("tier", 1)) == 3 and it.get("cat", "") != "move" and not cores.has(it):
			cores.append(it)
	if cores.size() < 4:
		return []
	var plan: Array = []
	for i in range(mini(cores.size(), 5)):
		var c: Dictionary = cores[i]
		var defensive: bool = c.get("cat", "") in ["armor", "resist"] and not c.has("atk") and not c.has("skill_dmg")
		var label := "核心装" if i == 0 else ("保命" if defensive else "进阶")
		if i == 0:
			label = "首件核心"
		plan.append({"id": str(c["id"]), "reason": "%s：%s" % [label, _top_stats(c, w if not defensive else DEFENCE_WEIGHT, 3)]})
		if i == 0 and not boots.is_empty():
			plan.append({"id": str(boots["id"]), "reason": "鞋子：%s" % _top_stats(boots, w, 3)})
	return plan


static func _shares(a: Array, b: Array) -> bool:
	for x in a:
		if x in b:
			return true
	return false


static func _already(list: Array, item: Dictionary) -> bool:
	for c in list:
		if c["id"] == item["id"]:
			return true
	return false


## Ordered item ids of `recommended_build_plan`.
static func recommended_build(hero: Dictionary, items_data: Array) -> Array:
	var ids: Array = []
	for e in recommended_build_plan(hero, items_data):
		ids.append(e["id"])
	return ids


## One Chinese line for a match-start toast: "系统推荐：雾行靴 → 骨戒 → …".
static func recommendation_text(hero: Dictionary, items_data: Array) -> String:
	var by_id := {}
	for it in items_data:
		by_id[str(it["id"])] = it
	var names: Array[String] = []
	for id in recommended_build(hero, items_data):
		names.append(str(by_id[id]["name"]))
	if names.is_empty():
		return ""
	return "系统推荐：%s" % " → ".join(PackedStringArray(names))


static func _load_role_names() -> void:
	if not _cat_names.is_empty():
		return
	var d = _read_json(ROLE_NAMES_PATH)
	if d is Dictionary and d.has("item_categories"):
		_cat_names = d["item_categories"]
		_cat_order = _cat_names.keys()


static func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


func _balance_get(section: String, key: String, default):
	if _balance.is_empty():
		var d = _read_json(BALANCE_PATH)
		_balance = d if d is Dictionary else {"_": true}
	var sec = _balance.get(section, {})
	if sec is Dictionary:
		return sec.get(key, default)
	return default


# ---------------------------------------------------------------- construction

func _style(bg: Color, border: Color, bw: int = 1, radius: int = 4, margin: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	if margin > 0:
		sb.set_content_margin_all(margin)
	return sb


func _build() -> void:
	_load_role_names()
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0, 0, 0, 0.55)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _style(Color(0.075, 0.062, 0.085, 0.98), Color(0.62, 0.48, 0.25), 2, 6, 12))
	add_child(_panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	_panel.add_child(root)

	# header
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	root.add_child(head)
	var title := Label.new()
	title.text = "黑市商人"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", COL_GOLD)
	head.add_child(title)
	_search = LineEdit.new()
	_search.placeholder_text = "搜索道具 / 属性…"
	_search.clear_button_enabled = true
	_search.custom_minimum_size = Vector2(220, 0)
	_search.text_changed.connect(_on_search)
	head.add_child(_search)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_gold_label = Label.new()
	_gold_label.add_theme_color_override("font_color", COL_GOLD)
	_gold_label.add_theme_font_size_override("font_size", 18)
	head.add_child(_gold_label)
	var close_btn := Button.new()
	close_btn.text = "关闭 (Esc)"
	close_btn.pressed.connect(close)
	head.add_child(close_btn)

	# tabs
	_tabs_box = HFlowContainer.new()
	_tabs_box.add_theme_constant_override("h_separation", 6)
	_tabs_box.add_theme_constant_override("v_separation", 4)
	root.add_child(_tabs_box)

	# body
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)

	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_stylebox_override("panel", _style(Color(0.045, 0.04, 0.055), Color(0.25, 0.2, 0.28), 1, 4, 6))
	body.add_child(left)
	var left_stack := VBoxContainer.new()
	left.add_child(left_stack)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_stack.add_child(_scroll)
	var grid_wrap := VBoxContainer.new()
	grid_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(grid_wrap)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	grid_wrap.add_child(_grid)
	_empty_label = Label.new()
	_empty_label.text = "没有符合条件的道具"
	_empty_label.add_theme_color_override("font_color", COL_DIM)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.visible = false
	grid_wrap.add_child(_empty_label)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	grid_wrap.add_child(_list_box)

	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(DETAIL_WIDTH, 0)
	right.add_theme_stylebox_override("panel", _style(Color(0.055, 0.045, 0.065), Color(0.45, 0.35, 0.2), 1, 4, 8))
	body.add_child(right)
	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(dscroll)
	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 6)
	dscroll.add_child(_detail_box)

	# bottom bar: equipment slots
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	root.add_child(bottom)
	var eq := Label.new()
	eq.text = "装备栏"
	eq.add_theme_color_override("font_color", COL_DIM)
	bottom.add_child(eq)
	for i in range(get_max_slots()):
		var b := Button.new()
		b.custom_minimum_size = Vector2(60, 60)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", 48)
		b.pressed.connect(_on_slot_pressed.bind(i))
		bottom.add_child(b)
		_slot_buttons.append(b)
	_slot_label = Label.new()
	_slot_label.add_theme_color_override("font_color", COL_DIM)
	bottom.add_child(_slot_label)
	var spacer2 := Control.new()
	spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer2)
	_notice_label = Label.new()
	_notice_label.add_theme_color_override("font_color", COL_BAD)
	_notice_label.text = _notice
	bottom.add_child(_notice_label)

	_is_built = true
	_rebuild_tabs()
	_rebuild_grid()
	_update_all(true)


func _layout() -> void:
	if not _is_built:
		return
	var vp: Vector2 = size if size.x > 64.0 and size.y > 64.0 else get_viewport_rect().size
	var w: float = minf(1240.0, vp.x - 48.0)
	var h: float = minf(780.0, vp.y - 36.0)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -w * 0.5
	_panel.offset_right = w * 0.5
	_panel.offset_top = -h * 0.5
	_panel.offset_bottom = h * 0.5
	var avail: float = w - DETAIL_WIDTH - 24.0 - 12.0 - 22.0
	_grid.columns = maxi(3, int(floor((avail + 8.0) / (CELL_SIZE.x + 8.0))))


func _rebuild_tabs() -> void:
	for c in _tabs_box.get_children():
		c.queue_free()
	_tab_buttons.clear()
	var present := {}
	for it in _items:
		present[str(it.get("cat", ""))] = true
	var defs: Array = [[TAB_BUILD, "我的出装"], [TAB_RECOMMEND, "推荐"], [TAB_ALL, "全部"]]
	for cat in _cat_order:
		if present.has(cat):
			defs.append([cat, category_name(cat)])
	for d in defs:
		var b := Button.new()
		b.text = d[1]
		b.toggle_mode = true
		b.button_group = _tab_group
		b.custom_minimum_size = Vector2(72, 30)
		b.button_pressed = (d[0] == _tab)
		if CAT_COLORS.has(d[0]):
			b.add_theme_color_override("font_color", CAT_COLORS[d[0]].lerp(Color.WHITE, 0.35))
		b.pressed.connect(_on_tab.bind(d[0]))
		_tabs_box.add_child(b)
		_tab_buttons[d[0]] = b


func _is_list_tab() -> bool:
	return (_tab == TAB_BUILD or _tab == TAB_RECOMMEND) and _query.strip_edges() == ""


func _visible_items() -> Array:
	var out: Array = []
	var q := _query.strip_edges().to_lower()
	if q != "":
		for it in _items:
			if _matches(it, q):
				out.append(it)
	elif _tab == TAB_ALL:
		out = _items.duplicate()
	elif _tab != TAB_BUILD and _tab != TAB_RECOMMEND:
		for it in _items:
			if str(it.get("cat", "")) == _tab:
				out.append(it)
	var order := _cat_order
	out.sort_custom(func(a, b):
		var ca: int = order.find(str(a.get("cat", "")))
		var cb: int = order.find(str(b.get("cat", "")))
		if _tab == TAB_ALL or q != "":
			if ca != cb:
				return ca < cb
		if int(a.get("tier", 1)) != int(b.get("tier", 1)):
			return int(a.get("tier", 1)) < int(b.get("tier", 1))
		return int(a["cost"]) < int(b["cost"]))
	return out


func _matches(it: Dictionary, q: String) -> bool:
	if str(it.get("name", "")).to_lower().contains(q) or str(it["id"]).to_lower().contains(q):
		return true
	if str(it.get("desc", "")).to_lower().contains(q) or category_name(str(it.get("cat", ""))).contains(q):
		return true
	return item_summary(it).to_lower().contains(q)


func _rebuild_grid() -> void:
	if not _is_built:
		return
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_cells.clear()
	var list_mode := _is_list_tab()
	_grid.visible = not list_mode
	_list_box.visible = list_mode
	if list_mode:
		_empty_label.visible = false
		_list_sig = ""
		_scroll.scroll_vertical = 0
		_update_list(true)
		return
	var list := _visible_items()
	_empty_label.visible = list.is_empty()
	_empty_label.text = "没有符合条件的道具"
	for it in list:
		var cell := _make_cell(it)
		_grid.add_child(cell["btn"])
		_cells.append(cell)
	_scroll.scroll_vertical = 0
	_layout()
	_update_cells()


func _make_cell(it: Dictionary) -> Dictionary:
	var b := Button.new()
	b.custom_minimum_size = CELL_SIZE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.tooltip_text = item_tooltip(it, _items)
	var cat: String = str(it.get("cat", ""))
	var col: Color = CAT_COLORS.get(cat, Color(0.6, 0.6, 0.6))
	b.add_theme_stylebox_override("normal", _style(Color(0.1, 0.085, 0.115), col.darkened(0.55), 1, 4))
	b.add_theme_stylebox_override("hover", _style(Color(0.16, 0.13, 0.18), col, 2, 4))
	b.add_theme_stylebox_override("pressed", _style(Color(0.2, 0.16, 0.12), COL_GOLD, 2, 4))
	b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_GOLD, 2, 4))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 1)
	b.add_child(v)
	var icon := TextureRect.new()
	icon.texture = item_icon(str(it["id"]))
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(icon)
	var nm := Label.new()
	nm.text = str(it["name"])
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.add_theme_font_size_override("font_size", 14)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nm)
	var cost := Label.new()
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost.add_theme_font_size_override("font_size", 14)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cost)
	var tier := Label.new()
	tier.text = TIER_TEXT[clampi(int(it.get("tier", 1)), 1, 3)]
	tier.add_theme_font_size_override("font_size", 12)
	tier.add_theme_color_override("font_color", col.lerp(Color.WHITE, 0.3))
	tier.position = Vector2(6, 2)
	tier.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tier)
	b.pressed.connect(_on_cell_pressed.bind(str(it["id"])))
	return {"btn": b, "item": it, "cost": cost, "name": nm}


# ---------------------------------------------------------------- updating

func _update_all(force: bool) -> void:
	_gold_label.text = "金币 %d" % _gold
	_slot_label.text = "%d/%d" % [_owned_ids.size(), get_max_slots()]
	_update_cells()
	_update_list(force)
	_update_slots(force)
	_update_detail(force)


func _update_cells() -> void:
	for c in _cells:
		var it: Dictionary = c["item"]
		var info := discounted_price(it, _by_id, _owned_ids)
		var act := purchase_action(it)
		var blocked: bool = not act["enabled"] and not (act["mode"] == "replace" and _sel_slot < 0 and _gold >= int(info["price"]))
		var label: Label = c["cost"]
		var shown: String = "%d 金" % int(info["price"])
		if int(info["discount"]) > 0:
			shown = "%d 金（合成）" % int(info["price"])
			label.add_theme_color_override("font_color", COL_GOOD)
		else:
			label.add_theme_color_override("font_color", COL_GOLD)
		if label.text != shown:
			label.text = shown
		var btn: Button = c["btn"]
		var selected: bool = str(it["id"]) == _sel_id and _sel_slot < 0
		btn.modulate = Color(1, 1, 1) if not blocked else Color(0.5, 0.46, 0.5)
		btn.add_theme_stylebox_override("normal", _style(Color(0.17, 0.14, 0.09) if selected else Color(0.1, 0.085, 0.115),
			COL_GOLD if selected else CAT_COLORS.get(str(it.get("cat", "")), Color(0.5, 0.5, 0.5)).darkened(0.55), 2 if selected else 1, 4))


func _update_slots(force: bool) -> void:
	var sig := "%s|%d" % [",".join(PackedStringArray(_owned_ids)), _sel_slot]
	if sig == _slots_sig and not force:
		return
	_slots_sig = sig
	for i in range(_slot_buttons.size()):
		var b: Button = _slot_buttons[i]
		if i < _owned.size():
			var it: Dictionary = _owned[i]
			b.icon = item_icon(str(it["id"]))
			b.text = ""
			b.tooltip_text = item_tooltip(it, _items) + "\n点击查看 / 出售"
			b.modulate = Color(1, 1, 1)
		else:
			b.icon = null
			b.text = "空"
			b.tooltip_text = "空装备栏"
			b.modulate = Color(0.55, 0.55, 0.6)
		var sel: bool = i == _sel_slot
		b.add_theme_stylebox_override("normal", _style(Color(0.12, 0.1, 0.13), COL_GOLD if sel else Color(0.3, 0.25, 0.32), 2 if sel else 1, 4))
	if _sel_slot >= _owned.size():
		_sel_slot = -1


func _update_detail(force: bool) -> void:
	var item: Dictionary = {}
	if _by_id.has(_sel_id):
		item = _by_id[_sel_id]
	elif _sel_slot >= 0 and _sel_slot < _owned.size():
		item = _owned[_sel_slot]
	var sig := "%s|%d|%s|%d|%d|%s" % [str(item.get("id", "")), _sel_slot, ",".join(PackedStringArray(_owned_ids)), _gold, get_max_slots(),
		",".join(PackedStringArray(get_build()))]
	if item.is_empty():
		sig = "none"
	if sig == _detail_sig and not force:
		return
	_detail_sig = sig
	for c in _detail_box.get_children():
		_detail_box.remove_child(c)
		c.queue_free()
	if item.is_empty():
		var hint := Label.new()
		hint.text = "点击左侧道具查看详情与配方\n点击下方装备栏可出售道具"
		hint.add_theme_color_override("font_color", COL_DIM)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(hint)
		return
	_fill_detail(item)


func _fill_detail(item: Dictionary) -> void:
	var cat: String = str(item.get("cat", ""))
	var col: Color = CAT_COLORS.get(cat, Color(0.6, 0.6, 0.6))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_detail_box.add_child(head)
	var icon := TextureRect.new()
	icon.texture = item_icon(str(item["id"]))
	icon.custom_minimum_size = Vector2(76, 76)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(icon)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hv)
	var nm := Label.new()
	nm.text = str(item["name"])
	nm.add_theme_font_size_override("font_size", 20)
	nm.add_theme_color_override("font_color", COL_GOLD)
	hv.add_child(nm)
	var sub := Label.new()
	sub.text = "%s · %s阶 · 原价 %d 金" % [category_name(cat), TIER_TEXT[clampi(int(item.get("tier", 1)), 1, 3)], int(item["cost"])]
	sub.add_theme_color_override("font_color", col.lerp(Color.WHITE, 0.3))
	hv.add_child(sub)

	_detail_box.add_child(HSeparator.new())
	for line in stat_lines(item):
		var l := Label.new()
		l.text = line
		l.add_theme_color_override("font_color", Color(0.85, 0.92, 0.8))
		_detail_box.add_child(l)
	if item.has("unique"):
		var u := Label.new()
		u.text = "特效：%s" % item["unique"]
		u.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		u.add_theme_color_override("font_color", Color(0.9, 0.7, 1.0))
		_detail_box.add_child(u)
	if item.has("desc"):
		var d := Label.new()
		d.text = str(item["desc"])
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.add_theme_color_override("font_color", COL_DIM)
		d.add_theme_font_size_override("font_size", 13)
		_detail_box.add_child(d)

	# recipe tree
	if item.has("build_from"):
		_detail_box.add_child(HSeparator.new())
		var rt := Label.new()
		rt.text = "合成配方"
		rt.add_theme_color_override("font_color", COL_GOLD)
		_detail_box.add_child(rt)
		var info := discounted_price(item, _by_id, _owned_ids)
		var pool: Array = _owned_ids.duplicate()
		for c in item["build_from"]:
			_detail_box.add_child(_recipe_row(str(c), 0, pool))
		var price := Label.new()
		if int(info["discount"]) > 0:
			price.text = "合成价 %d 金（已抵扣 %d，原价 %d）" % [info["price"], info["discount"], item["cost"]]
			price.add_theme_color_override("font_color", COL_GOOD)
		else:
			price.text = "合成价 %d 金（未持有部件）" % int(info["price"])
			price.add_theme_color_override("font_color", COL_GOLD)
		price.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(price)

	# upgrades
	var ups: Array = []
	for it in _items:
		if it.has("build_from") and str(item["id"]) in it["build_from"]:
			ups.append(it)
	if not ups.is_empty():
		_detail_box.add_child(HSeparator.new())
		var ut := Label.new()
		ut.text = "可合成为"
		ut.add_theme_color_override("font_color", COL_GOLD)
		_detail_box.add_child(ut)
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		_detail_box.add_child(flow)
		for u in ups:
			var ub := Button.new()
			ub.icon = item_icon(str(u["id"]))
			ub.expand_icon = true
			ub.add_theme_constant_override("icon_max_width", 40)
			ub.custom_minimum_size = Vector2(48, 48)
			ub.tooltip_text = item_tooltip(u, _items)
			ub.pressed.connect(_on_pick.bind(str(u["id"])))
			flow.add_child(ub)

	# loadout
	_detail_box.add_child(HSeparator.new())
	var build := get_build()
	var in_build: bool = str(item["id"]) in build
	var bb := Button.new()
	bb.custom_minimum_size = Vector2(0, 34)
	if in_build:
		bb.text = "移出出装（第 %d 件）" % (build.find(str(item["id"])) + 1)
		bb.pressed.connect(_on_build_remove.bind(str(item["id"])))
	else:
		bb.text = "加入出装（%d/%d）" % [build.size(), get_max_slots()]
		bb.disabled = build.size() >= get_max_slots()
		bb.pressed.connect(_on_build_add.bind(str(item["id"])))
	_detail_box.add_child(bb)

	# main action: buy or replace
	var act := purchase_action(item)
	var buy := Button.new()
	buy.custom_minimum_size = Vector2(0, 40)
	if act["mode"] == "replace":
		buy.text = "替换已选装备  %d 金" % int(act["price"])
		buy.pressed.connect(_on_replace.bind(_sel_slot, str(item["id"])))
	else:
		buy.text = "购买  %d 金" % int(act["price"])
		buy.pressed.connect(_on_buy.bind(str(item["id"])))
	buy.disabled = not act["enabled"]
	_detail_box.add_child(buy)
	if str(act["hint"]) != "":
		var bl := Label.new()
		bl.text = str(act["hint"])
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bl.add_theme_color_override("font_color", COL_BAD)
		_detail_box.add_child(bl)

	# selected equipment slot: sell
	if _sel_slot >= 0 and _sel_slot < _owned.size():
		var si: Dictionary = _owned[_sel_slot]
		_detail_box.add_child(HSeparator.new())
		var sl := Label.new()
		sl.text = "已选装备栏 %d：%s" % [_sel_slot + 1, si["name"]]
		sl.add_theme_color_override("font_color", COL_GOLD)
		_detail_box.add_child(sl)
		var sell := Button.new()
		sell.text = "出售  +%d 金（%d%%）" % [sell_price(si), int(round(get_sell_ratio() * 100.0))]
		sell.custom_minimum_size = Vector2(0, 40)
		sell.pressed.connect(_on_sell.bind(_sel_slot))
		_detail_box.add_child(sell)
		var cancel := Button.new()
		cancel.text = "取消选择装备栏"
		cancel.pressed.connect(_on_slot_pressed.bind(_sel_slot))
		_detail_box.add_child(cancel)


func _recipe_row(item_id: String, depth: int, pool: Array) -> Control:
	var it: Dictionary = _by_id.get(item_id, {"id": item_id, "name": item_id, "cost": 0})
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 3)
	var owned := false
	if depth == 0:
		var idx := pool.find(item_id)
		if idx >= 0:
			owned = true
			pool.remove_at(idx)
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, 46)
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var ec: Color = COL_GOOD if owned else Color(0.3, 0.26, 0.34)
	row.add_theme_stylebox_override("normal", _style(Color(0.1, 0.16, 0.1) if owned else Color(0.09, 0.08, 0.1), ec, 2 if owned else 1, 4))
	row.pressed.connect(_on_pick.bind(item_id))
	row.tooltip_text = item_tooltip(it, _items)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 4.0
	h.offset_right = -10.0
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	var ic := TextureRect.new()
	ic.texture = item_icon(item_id)
	ic.custom_minimum_size = Vector2(38, 38)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(ic)
	var nl := Label.new()
	nl.text = "%s%s" % [it["name"], "  已拥有" if owned else ""]
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.add_theme_color_override("font_color", COL_GOOD if owned else Color.WHITE)
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(nl)
	var cl := Label.new()
	cl.text = "%d 金" % int(it["cost"])
	cl.add_theme_color_override("font_color", COL_GOOD if owned else COL_GOLD)
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(cl)
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", depth * 18)
	indent.add_child(row)
	wrap.add_child(indent)
	if depth == 0 and not owned and it.has("build_from"):
		var sub := Label.new()
		sub.text = "  ↳ 需要先合成"
		sub.add_theme_color_override("font_color", COL_DIM)
		sub.add_theme_font_size_override("font_size", 12)
		wrap.add_child(sub)
		for c in it["build_from"]:
			wrap.add_child(_recipe_row_plain(str(c), 1))
	return wrap


func _recipe_row_plain(item_id: String, depth: int) -> Control:
	return _recipe_row(item_id, depth, [])


# ---------------------------------------------------------------- list tabs (我的出装 / 推荐)

func _update_list(force: bool) -> void:
	if not _is_built or not _is_list_tab():
		return
	var build := get_build()
	var sig := "%s|%s|%s|%d|%d|%s|%s" % [_tab, _hero_id, ",".join(PackedStringArray(build)), _gold, _sel_slot,
		",".join(PackedStringArray(_owned_ids)), _sel_id]
	if sig == _list_sig and not force:
		return
	_list_sig = sig
	for c in _list_box.get_children():
		_list_box.remove_child(c)
		c.queue_free()
	if _tab == TAB_BUILD:
		_fill_build_list(build)
	else:
		_fill_recommend_list()


func _list_header(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", COL_GOLD)
	return l


func _fill_build_list(build: Array) -> void:
	var max_n := get_max_slots()
	_list_box.add_child(_list_header("我的出装 %d/%d  ·  %s" % [build.size(), max_n, str(_hero.get("name", _hero_id))]))
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	_list_box.add_child(bar)
	var nxt := next_purchase()
	var nb := Button.new()
	nb.custom_minimum_size = Vector2(0, 38)
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if nxt == "" or not _by_id.has(nxt):
		nb.text = "出装已完成" if not build.is_empty() else "购买下一件"
		nb.disabled = true
	else:
		var act := purchase_action(_by_id[nxt])
		nb.text = "%s：%s  %d 金%s" % ["替换并购买" if act["mode"] == "replace" else "购买下一件", _by_id[nxt]["name"], int(act["price"]),
			"" if str(act["hint"]) == "" else "  （%s）" % act["hint"]]
		nb.disabled = not act["enabled"]
	nb.pressed.connect(_on_buy_next)
	bar.add_child(nb)
	var clear := Button.new()
	clear.text = "清空"
	clear.pressed.connect(_on_build_clear)
	bar.add_child(clear)
	var restore := Button.new()
	restore.text = "恢复系统推荐"
	restore.pressed.connect(_on_build_restore)
	bar.add_child(restore)
	if build.is_empty():
		var hint := Label.new()
		hint.text = "还没有出装。在“全部”或分类页选中道具，点右侧“加入出装”，或点“恢复系统推荐”。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_color_override("font_color", COL_DIM)
		_list_box.add_child(hint)
		return
	var states := build_states(build)
	for i in range(build.size()):
		_list_box.add_child(_build_row(str(build[i]), i, states[i], "", true, build.size()))


func _fill_recommend_list() -> void:
	var plan := recommended_build_plan(_hero, _items)
	var roles := hero_roles(_hero)
	_list_box.add_child(_list_header("系统推荐 · %s（%s%s）" % [str(_hero.get("name", _hero_id)), "法术" if roles["dmg"] == "magic" else "物理",
		"·拾荒" if roles["jungle"] else ("·守灯" if roles["support"] else ("·坦克" if roles["tank"] else ""))]))
	if plan.is_empty():
		var hint := Label.new()
		hint.text = "该英雄暂无推荐，试试“全部”页"
		hint.add_theme_color_override("font_color", COL_DIM)
		_list_box.add_child(hint)
		return
	var ids: Array = []
	for e in plan:
		ids.append(e["id"])
	var states := build_states(ids)
	var use := Button.new()
	use.text = "设为我的出装"
	use.custom_minimum_size = Vector2(0, 34)
	use.pressed.connect(_on_build_restore)
	_list_box.add_child(use)
	for i in range(plan.size()):
		_list_box.add_child(_build_row(str(plan[i]["id"]), i, states[i], str(plan[i]["reason"]), false, plan.size()))


func _build_row(item_id: String, index: int, state: String, reason: String, editable: bool, count: int) -> Control:
	var it: Dictionary = _by_id.get(item_id, {"id": item_id, "name": item_id, "cost": 0, "cat": ""})
	var wrap := HBoxContainer.new()
	wrap.add_theme_constant_override("separation", 4)
	var num := Label.new()
	num.text = str(index + 1)
	num.custom_minimum_size = Vector2(18, 0)
	num.add_theme_color_override("font_color", COL_DIM)
	wrap.add_child(num)
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, 58)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var border := Color(0.3, 0.26, 0.34)
	var bg := Color(0.09, 0.08, 0.1)
	var status := ""
	var status_col := COL_DIM
	var info := discounted_price(it, _by_id, _owned_ids)
	match state:
		"owned":
			border = COL_GOOD
			bg = Color(0.1, 0.16, 0.1)
			status = "已拥有"
			status_col = COL_GOOD
		"merged":
			border = COL_GOOD.darkened(0.4)
			bg = Color(0.09, 0.13, 0.1)
			status = "已合成进更高级装备"
			status_col = COL_GOOD
		"next":
			border = COL_GOLD
			bg = Color(0.2, 0.15, 0.07)
			var parts: int = info["owned_components"].size()
			var total: int = it.get("build_from", []).size()
			status = "▶ 下一件" + (" · 已有部件 %d/%d，差价 %d 金" % [parts, total, info["price"]] if parts > 0 else " · %d 金" % int(info["price"]))
			status_col = COL_GOLD
		_:
			status = "%d 金" % int(info["price"])
	row.add_theme_stylebox_override("normal", _style(bg, border, 2 if state == "next" else 1, 4))
	row.pressed.connect(_on_pick.bind(item_id))
	row.tooltip_text = item_tooltip(it, _items)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 4.0
	h.offset_right = -8.0
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	var ic := TextureRect.new()
	ic.texture = item_icon(item_id)
	ic.custom_minimum_size = Vector2(44, 44)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(ic)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var nl := Label.new()
	nl.text = "%s  [%s]" % [it["name"], category_name(str(it.get("cat", "")))]
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nl)
	var sl := Label.new()
	sl.text = reason if reason != "" and state != "owned" else status
	if reason != "" and state != "owned":
		sl.text = "%s    %s" % [status if state != "todo" else "%d 金" % int(info["price"]), reason]
	sl.add_theme_font_size_override("font_size", 12)
	sl.add_theme_color_override("font_color", status_col)
	sl.clip_text = true
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sl)
	wrap.add_child(row)
	if editable:
		var up := Button.new()
		up.text = "▲"
		up.disabled = index == 0
		up.tooltip_text = "上移"
		up.pressed.connect(_on_build_move.bind(index, -1))
		wrap.add_child(up)
		var down := Button.new()
		down.text = "▼"
		down.disabled = index >= count - 1
		down.tooltip_text = "下移"
		down.pressed.connect(_on_build_move.bind(index, 1))
		wrap.add_child(down)
		var rm := Button.new()
		rm.text = "✕"
		rm.tooltip_text = "移出出装"
		rm.pressed.connect(_on_build_remove.bind(item_id))
		wrap.add_child(rm)
	return wrap


# ---------------------------------------------------------------- input

func _on_tab(tab: String) -> void:
	_tab = tab
	_query = ""
	if _search != null:
		_search.text = ""
	_rebuild_grid()


func _on_search(text: String) -> void:
	_query = text
	_rebuild_grid()


func _on_cell_pressed(item_id: String) -> void:
	_sel_id = item_id
	_update_all(false)


func _on_pick(item_id: String) -> void:
	_sel_id = item_id
	_update_all(false)
	_detail_sig = ""
	_update_detail(true)


func _on_slot_pressed(index: int) -> void:
	if index >= _owned.size():
		return
	if _sel_slot == index:
		_sel_slot = -1
	else:
		_sel_slot = index
		if _sel_id == "":
			_sel_id = str(_owned[index]["id"])
	_list_sig = ""
	_update_all(true)


func _edit_build(ids: Array) -> void:
	_builds[_hero_id] = ids
	_list_sig = ""
	_detail_sig = ""
	build_changed.emit(_hero_id, ids.duplicate())
	_update_all(true)


func _on_build_add(item_id: String) -> void:
	var b := get_build().duplicate()
	if item_id not in b and b.size() < get_max_slots():
		b.append(item_id)
		_edit_build(b)


func _on_build_remove(item_id: String) -> void:
	var b := get_build().duplicate()
	b.erase(item_id)
	_edit_build(b)


func _on_build_move(index: int, delta: int) -> void:
	var b := get_build().duplicate()
	var j := index + delta
	if index < 0 or index >= b.size() or j < 0 or j >= b.size():
		return
	var t = b[index]
	b[index] = b[j]
	b[j] = t
	_edit_build(b)


func _on_build_clear() -> void:
	_edit_build([])


func _on_build_restore() -> void:
	_edit_build(recommended_build(_hero, _items))


func _on_buy_next() -> void:
	var id := next_purchase()
	if id == "" or not _by_id.has(id):
		return
	var act := purchase_action(_by_id[id])
	if not act["enabled"]:
		return
	if act["mode"] == "replace":
		replace_requested.emit(_sel_slot, id)
	else:
		set_notice("")
		buy_requested.emit(id)


func _on_replace(slot: int, item_id: String) -> void:
	set_notice("")
	replace_requested.emit(slot, item_id)


func _on_buy(item_id: String) -> void:
	set_notice("")
	buy_requested.emit(item_id)


func _on_sell(slot: int) -> void:
	set_notice("")
	sell_requested.emit(slot)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and TouchMode.is_cancel_key(event):
		close()
		get_viewport().set_input_as_handled()
