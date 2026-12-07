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


## Returns the unit model specs (assets/data/unit_models.json), cached after the first load.
static func models():
	if _models == null:
		_models = load_json(MODEL_PATH)
	return _models
