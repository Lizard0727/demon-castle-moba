class_name GameData
extends RefCounted
## Loads JSON gameplay data from assets/data. Schema: docs/data-schema.md.

const HERO_PATH = "res://assets/data/hero_roster.json"
const ITEM_PATH = "res://assets/data/item_catalog.json"
const BALANCE_PATH = "res://assets/data/match_balance.json"
const MODEL_PATH = "res://assets/data/unit_models.json"
const AUDIO_PATH = "res://assets/data/audio_cues.json"
const FONT_PATH = "res://assets/fonts/ui_font.otf"


## Parses a JSON file and returns its content, or null on failure.
static func load_json(path):
	var text = FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if parsed == null:
		push_error("Failed to parse " + path)
	return parsed


static var _models = null


## Files `<base>_ext_*.json` next to `base_path` (e.g. hero_roster_ext_a.json), sorted by name. Lets several authors add
## heroes/items/models without editing the same file.
static func ext_paths(base_path: String) -> Array:
	var dir_path = base_path.get_base_dir()
	var stem = base_path.get_file().get_basename() + "_ext_"
	var out = []
	var d = DirAccess.open(dir_path)
	if d == null:
		return out
	for f in d.get_files():
		var name = f.trim_suffix(".remap")
		if name.begins_with(stem) and name.ends_with(".json"):
			out.append(dir_path + "/" + name)
	out.sort()
	return out


## Hero roster: hero_roster.json followed by every hero_roster_ext_*.json (arrays are concatenated).
static func heroes() -> Array:
	var list = load_json(HERO_PATH)
	for p in ext_paths(HERO_PATH):
		var extra = load_json(p)
		if extra is Array:
			list.append_array(extra)
	return list


## Item catalog: item_catalog.json followed by every item_catalog_ext_*.json (arrays are concatenated).
static func items() -> Array:
	var list = load_json(ITEM_PATH)
	for p in ext_paths(ITEM_PATH):
		var extra = load_json(p)
		if extra is Array:
			list.append_array(extra)
	return list


## Returns the unit model specs (assets/data/unit_models.json), cached after the first load.
static func models():
	if _models == null:
		_models = load_json(MODEL_PATH)
		for p in ext_paths(MODEL_PATH):
			var extra = load_json(p)
			if extra is Dictionary:
				_models.merge(extra, true)
	return _models
