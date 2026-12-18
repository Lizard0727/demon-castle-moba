class_name AnimSheet
extends RefCounted
## Frame-animation sheets rendered in Blender (tools/blender_anim/). One atlas + json per hero:
## assets/art/anim/<id>_sheet.png / <id>_sheet.json. UnitAnim picks the frame (idle / walk / attack / cast)
## and fx_sprite_anim.gdshader samples that cell; the puppet rig is switched off by the "sheet_rig" profile.

const DIR = "res://assets/art/anim/"
static var _cache: Dictionary = {}


static func load_for(key: String) -> Dictionary:
	if _cache.has(key):
		return _cache[key]
	var d: Dictionary = {}
	var path = DIR + key + "_sheet.json"
	if FileAccess.file_exists(path):
		var j = JSON.parse_string(FileAccess.get_file_as_string(path))
		if j is Dictionary and ResourceLoader.exists(str(j.get("texture", ""))):
			d = j
	_cache[key] = d
	return d


## Frame index for an animation at progress x (0..1). Loops wrap, one-shots clamp.
static func frame(sheet: Dictionary, anim: String, x: float) -> int:
	var a = sheet["anims"].get(anim, null)
	if a == null:
		a = sheet["anims"]["idle"]
	var n = int(a["count"])
	var i = 0
	if bool(a.get("loop", false)):
		i = int(floor(fposmod(x, 1.0) * n)) % n
	else:
		i = clampi(int(round(clampf(x, 0.0, 1.0) * float(n - 1))), 0, n - 1)
	return int(a["start"]) + i
