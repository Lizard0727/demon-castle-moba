class_name UiStyle
extends RefCounted
## Look of the UI aim guides, read from assets/data/ui_style.json (colours / alphas curated there, not in code).
## `opacity()` is the 范围指示透明度 setting (0.5 .. 1.5) every indicator multiplies its alphas with.

static var _d: Dictionary = {}


static func _data() -> Dictionary:
	if _d.is_empty():
		_d = GameData.load_json("res://assets/data/ui_style.json")
		if _d.is_empty():
			_d = {"guide": {}, "colors": {}}
	return _d


static func color(key: String, fallback: Color = Color.WHITE) -> Color:
	return Color.from_string(str(_data().get("colors", {}).get(key, "")), fallback)


static func g(key: String, fallback: float) -> float:
	return float(_data().get("guide", {}).get(key, fallback))


static func opacity() -> float:
	return clampf(float(Settings.get_value("guide_opacity")), 0.5, 1.5)


## 1.0 on high / medium, 0.0 on low effects quality (no soft edge / inner ring).
static func quality() -> float:
	return 0.0 if Settings.vfx_quality() <= 0 else 1.0
