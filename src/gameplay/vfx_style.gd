class_name VfxStyle
extends RefCounted
## Data-driven look of the effects (assets/data/vfx_style.json): per-hero accent colour + rune density, impact tints per damage type,
## and hard caps (live ground effects / particles) so a 10v10 fight stays cheap. Cosmetic only.

static var _d: Dictionary = {}
static var live_ground := 0
static var live_particles := 0


static func _data() -> Dictionary:
	if _d.is_empty():
		_d = GameData.load_json("res://assets/data/vfx_style.json")
		if _d.is_empty():
			_d = {"heroes": {}, "dmg": {}, "caps": {}}
	return _d


static func cap(key: String, fallback: float) -> float:
	return float(_data().get("caps", {}).get(key, fallback))


## Secondary colour of a hero's effects (falls back to a lightened `base`).
static func accent(hero_id: String, base: Color = Color.WHITE) -> Color:
	var h = _data().get("heroes", {}).get(hero_id, null)
	if h == null:
		return base.lightened(0.35)
	return Color.from_string(str(h.get("accent", "#ffffff")), base.lightened(0.35))


static func runes(hero_id: String) -> int:
	var h = _data().get("heroes", {}).get(hero_id, null)
	return int(h.get("runes", 6)) if h != null else 6


## Accent colour of the unit's hero (or `base` lightened for non-heroes).
static func accent_of(u, base: Color = Color.WHITE) -> Color:
	if u != null and is_instance_valid(u) and u.kind == "hero":
		var fa = _data().get("heroes", {}).get(str(u.hero_data.get("id", "")), {}).get("forms", {}).get(SkillForm.cur(u), null)
		if fa != null:   # v5 dual-form heroes: per-form accent (vfx_style.json heroes.<id>.forms.<form>.accent)
			return Color.from_string(str(fa.get("accent", "#ffffff")), base.lightened(0.35))
		return accent(str(u.hero_data.get("id", "")), base)
	return base.lightened(0.35)


## {core, edge} colours for an impact of damage type "phys" | "magic" | "true" dealt by `attacker` (null = neutral).
static func impact(dmg_type: String, attacker = null) -> Dictionary:
	var key = dmg_type
	if dmg_type == "magic":
		var teal = false
		if attacker != null and is_instance_valid(attacker) and attacker.kind == "hero":
			var h = _data().get("heroes", {}).get(str(attacker.hero_data.get("id", "")), null)
			teal = h != null and str(h.get("magic", "violet")) == "teal"
		key = "magic_teal" if teal else "magic_violet"
	var e = _data().get("dmg", {}).get(key, null)
	if e == null:
		return {"core": Color.WHITE, "edge": Color(0.8, 0.85, 0.9)}
	return {"core": Color.from_string(str(e["core"]), Color.WHITE), "edge": Color.from_string(str(e["edge"]), Color.WHITE)}


static func release_particles(n: int) -> void:
	live_particles = maxi(0, live_particles - n)


## Adds the caster's accent colour + rune count to a SkillVfx args dict (no-op for non-heroes).
static func decorate(args: Dictionary, caster, base: Color) -> Dictionary:
	if caster != null and is_instance_valid(caster) and caster.kind == "hero":
		var id = str(caster.hero_data.get("id", ""))
		args["accent"] = accent(id, base)
		args["runes"] = runes(id)
	return args
