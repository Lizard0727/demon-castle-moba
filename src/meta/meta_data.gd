class_name MetaData
extends RefCounted
## Read-only data access for the meta game: meta_config.json plus hero / item / AI level tables.
## Everything is data-driven; no hero or item ids are hardcoded in src/meta.

const CONFIG_PATH := "res://assets/data/meta_config.json"
const AI_LEVELS_PATH := "res://assets/data/ai_levels.json"

static var _config = null
static var _heroes = null
static var _levels = null
static var _items = null


## Drops cached tables (tests / hot reload).
static func reload() -> void:
	_config = null
	_heroes = null
	_levels = null
	_items = null


## meta_config.json as a Dictionary.
static func config() -> Dictionary:
	if _config == null:
		var d = GameData.load_json(CONFIG_PATH)
		_config = d if d is Dictionary else {}
	return _config


## Hero roster (array of dictionaries).
static func heroes() -> Array:
	if _heroes == null:
		var d = GameData.heroes()
		_heroes = d if d is Array else []
	return _heroes


static func hero_ids() -> Array:
	var out = []
	for h in heroes():
		out.append(str(h["id"]))
	return out


## Hero dictionary by id, or an empty Dictionary.
static func hero(id: String) -> Dictionary:
	for h in heroes():
		if str(h["id"]) == id:
			return h
	return {}


## Passive types whose effect depends on the hero's own sanity.
const SANITY_PASSIVES := ["sanity_power", "low_sanity_armor"]


## True when the hero really uses sanity: a skill (any form) costs sanity, or its passive scales with its own sanity.
## An explicit "uses_sanity" in the hero data wins. Heroes that don't use it never lose sanity, go mad or frenzy
## (Unit.uses_sanity); their sanity stays full and the HUD hides the sanity gauge / overhead strip.
static func hero_uses_sanity(h: Dictionary) -> bool:
	if h.has("uses_sanity"):
		return bool(h["uses_sanity"])
	if str(h.get("passive", {}).get("type", "")) in SANITY_PASSIVES:
		return true
	var lists = [h.get("skills", [])]
	for form in h.get("skills_by_form", {}).values():
		lists.append(form.values() if form is Dictionary else form)   # form: {"Q": skill, ...}
	for lst in lists:
		if not (lst is Array):
			continue
		for sk in lst:
			if sk is Dictionary and float(sk.get("sanity_cost", 0.0)) > 0.0:
				return true
	return false


static func hero_name(id: String) -> String:
	var h = hero(id)
	return str(h.get("name", "未知英雄")) if not h.is_empty() else "未知英雄"


## Short display name: the personal name before the middle dot.
static func hero_short_name(id: String) -> String:
	if hero(id).has("short_name"):   # e.g. crossover heroes with a code name: 凯恩（AEGIS）
		return str(hero(id)["short_name"])
	var n = hero_name(id)
	var p = n.find("·")
	return n.substr(0, p) if p > 0 else n


static func ai_levels() -> Array:
	if _levels == null:
		var d = GameData.load_json(AI_LEVELS_PATH)
		_levels = d["levels"] if d is Dictionary and d.has("levels") else []
	return _levels


static func ai_level(id: String) -> Dictionary:
	for l in ai_levels():
		if str(l["id"]) == id:
			return l
	return {}


static func ai_level_name(id: String) -> String:
	var l = ai_level(id)
	return str(l.get("name", "玩家")) if not l.is_empty() else "玩家"


## Plain tag shown for a bot on slots / scoreboards / result rows (never its AI level or personality).
## Tip `i` of meta_config.json "tips" (main menu, loading and queue screens) with its key placeholders filled from the current key bindings:
## "{key:shop}" reads "按 P " on desktop (whatever key 商店 is bound to) and "点「商店」按钮" in touch mode.
static func tip(i: int) -> String:
	var tips = config().get("tips", [])
	if i < 0 or i >= tips.size():
		return ""
	return fill_keys(str(tips[i]))


static func fill_keys(t: String) -> String:
	var re = RegEx.new()
	re.compile("\\{key:([a-z0-9_]+)\\}")
	for m in re.search_all(t):
		var act = m.get_string(1)
		var said = ""
		if TouchMode.enabled():
			said = "点「%s」按钮" % str(Settings.ACTIONS.get(act, [act])[0])
		else:
			said = "按 %s " % Settings.key_name(act)
		t = t.replace(m.get_string(), said)
	return t


static func bot_tag() -> String:
	return str(config().get("bot_tag", "机器人"))


## Neutral bot chat line (same pool for every bot, so the lines do not give the AI level away).
static func bot_chat_line(rng: RandomNumberGenerator) -> String:
	var lines: Array = config().get("bot_chat", [])
	if lines.is_empty():
		return ""
	return str(lines[rng.randi() % lines.size()])


static func ai_level_color(id: String) -> Color:
	var cols = config().get("ai_level_colors", {})
	return Color.from_string(str(cols.get(id, "#e8e0d0")), Color(0.9, 0.88, 0.8))


static func items() -> Array:
	if _items == null:
		var d = GameData.items()
		_items = d if d is Array else []
	return _items


static func item(id: String) -> Dictionary:
	for it in items():
		if str(it["id"]) == id:
			return it
	return {}


## Role tab id ("tank", "mage", ...) for a hero, derived from the hero's `role` text and the
## `role_tabs` keywords in meta_config.json. The first segment of the role ("坦克/发起") wins.
static func role_category(h: Dictionary) -> String:
	var role = str(h.get("role", ""))
	var tabs = config().get("role_tabs", [])
	var first = role.split("/")[0]
	for scope in [first, role]:
		for t in tabs:
			for kw in t["keywords"]:
				if scope.find(str(kw)) != -1:
					return str(t["id"])
	return "other"


## Tabs that contain at least one hero: array of {id, name}. Does not include the "all" tab.
static func role_tabs_in_use() -> Array:
	var used = {}
	for h in heroes():
		used[role_category(h)] = true
	var out = []
	for t in config().get("role_tabs", []):
		if used.has(str(t["id"])):
			out.append({"id": str(t["id"]), "name": str(t["name"])})
	if used.has("other"):
		out.append({"id": "other", "name": "其他"})
	return out


static func hero_price(id: String) -> int:
	var cfg = config()
	var over = cfg.get("hero_price_override", {})
	var ev_price = LiveEvents.price_override(id)   # featured event heroes may carry a limited-time price (events.json)
	if ev_price >= 0:
		return ev_price
	if over.has(id):
		return int(over[id])
	var cat = role_category(hero(id))
	for t in cfg.get("role_tabs", []):
		if str(t["id"]) == cat and t.has("price"):
			return int(t["price"])
	return int(cfg.get("default_price", 1350))


## Ids of the free rotation (first N roster entries; optionally shifted weekly).
static func free_rotation_ids() -> Array:
	var ids = hero_ids()
	var rot = config().get("free_rotation", {})
	var count = mini(int(rot.get("count", 6)), ids.size())
	if ids.is_empty():
		return []
	var offset = 0
	if bool(rot.get("rotate_weekly", false)):
		offset = int(Time.get_unix_time_from_system() / 604800.0) % ids.size()
	var out = []
	for i in range(count):
		out.append(ids[(i + offset) % ids.size()])
	return out


## Grade string (S+/S/A/B/C/D) for a 0..10 score.
static func grade_for(score: float) -> String:
	for g in config().get("grades", []):
		if score >= float(g[0]):
			return str(g[1])
	return "D"


static func grade_color(grade: String) -> Color:
	match grade:
		"S+": return Color(1.0, 0.85, 0.35)
		"S": return Color(0.98, 0.72, 0.3)
		"A": return Color(0.45, 0.85, 0.5)
		"B": return Color(0.45, 0.65, 0.95)
		"C": return Color(0.7, 0.7, 0.7)
	return Color(0.75, 0.35, 0.35)


static func spells() -> Array:
	return SummonerSpells.all()


static func spell(id: String) -> Dictionary:
	for s in spells():
		if str(s["id"]) == id:
			return s
	return {}


static func spell_color(id: String) -> Color:
	return Color.from_string(str(spell(id).get("color", "#cccccc")), Color(0.8, 0.8, 0.8))


## "mm:ss" for a duration in seconds.
static func fmt_time(seconds: float) -> String:
	var s = int(max(seconds, 0.0))
	return "%02d:%02d" % [s / 60, s % 60]


## Human readable skill text: uses `desc` when the data provides it, else summarises the numeric fields.
static func skill_desc(skill: Dictionary) -> String:
	if skill.has("desc") and str(skill["desc"]) != "":
		return str(skill["desc"])
	var parts = []
	if skill.has("damage"):
		parts.append("造成 %d 点伤害" % int(skill["damage"]))
	if skill.has("heal"):
		parts.append("恢复 %d 点生命" % int(skill["heal"]))
	if skill.has("shield"):
		parts.append("获得 %d 点护盾" % int(skill["shield"]))
	if skill.has("stun"):
		parts.append("眩晕 %.1f 秒" % float(skill["stun"]))
	if skill.has("dash"):
		parts.append("位移 %d 码" % int(abs(float(skill["dash"]))))
	if skill.has("buff"):
		var b = skill["buff"]
		var bits = []
		if b.has("dmg_mult"):
			bits.append("伤害 x%.1f" % float(b["dmg_mult"]))
		if b.has("speed_mult"):
			bits.append("移速 x%.1f" % float(b["speed_mult"]))
		parts.append("%s，持续 %d 秒" % ["、".join(bits), int(b.get("secs", 0))])
	if skill.has("sanity_enemy"):
		parts.append("敌方理智 -%d" % int(abs(float(skill["sanity_enemy"]))))
	if skill.has("sanity_ally"):
		parts.append("友军理智 +%d" % int(skill["sanity_ally"]))
	if skill.has("sanity_self"):
		var v = int(skill["sanity_self"])
		parts.append("自身理智 %s%d" % ["+" if v >= 0 else "", v])
	var text = "，".join(parts) if not parts.is_empty() else "特殊技能"
	if skill.has("cd"):
		text += "  冷却 %d 秒" % int(skill["cd"])
	return text
