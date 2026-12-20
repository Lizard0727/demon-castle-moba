extends SceneTree
## Unified wording (检讨会 P28, docs/terms.md): no player-visible string in assets/data/*.json or in a string literal in
## src/**/*.gd uses a word the term table lists as 「不用」. Comments, ids and dictionary keys are not checked.
## hero_roster*.json (skill texts) are checked too once the skill-text pass is merged: set CHECK_ROSTERS below.
## Run: timeout 120 $G --headless --path . --script res://tests/integration/terms_test.gd

const BANNED := ["上路", "中路", "下路", "上单", "中单", "巨龙", "打龙", "来龙", "暗影领主", "物防", "法防", "法抗", "魔法抗性",
	"法术防御", "物理防御", "禁锢", "被处决", "法术伤害", "法术穿透", "打野伤害"]
## Words players may still TYPE: chat / signal keywords that map to commands (arena.gd COMMAND_WORDS style table).
const INPUT_ALLOW := {"res://src/gameplay/arena.gd": ["打龙", "打大龙"]}
## Files owned by other work in progress (NEXUS event page). Remove once that thread follows docs/terms.md.
const SKIP_FILES := ["res://assets/data/events.json"]
const CHECK_ROSTERS := false

var fails := 0
var checks := 0


func _initialize() -> void:
	_scan_json("res://assets/data")
	_scan_gd("res://src")
	_check_tips()
	print("terms_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _fail(msg: String) -> void:
	fails += 1
	print("FAIL: ", msg)


func _hits(text: String, path: String) -> Array:
	var out = []
	for w in BANNED:
		if text.contains(w) and not (w in INPUT_ALLOW.get(path, [])):
			out.append(w)
	return out


func _scan_json(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		if not f.ends_with(".json"):
			continue
		var path = dir + "/" + f
		if path in SKIP_FILES or (f.begins_with("hero_roster") and not CHECK_ROSTERS):
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		checks += 1
		_walk(data, path, "")


func _walk(v, path: String, where: String) -> void:
	if v is Dictionary:
		for k in v.keys():
			if str(k) == "_doc" or str(k) == "note":
				continue   # developer notes
			_walk(v[k], path, where + "." + str(k))
	elif v is Array:
		for i in range(v.size()):
			_walk(v[i], path, "%s[%d]" % [where, i])
	elif v is String:
		var h = _hits(v, path)
		if not h.is_empty():
			_fail("%s%s uses %s: %s" % [path, where, "、".join(h), v])


func _scan_gd(dir: String) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_scan_gd(dir + "/" + sub)
	var lit = RegEx.new()
	lit.compile("\"(?:[^\"\\\\]|\\\\.)*\"")
	for f in DirAccess.get_files_at(dir):
		if not f.ends_with(".gd"):
			continue
		var path = dir + "/" + f
		checks += 1
		var n = 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			if line.strip_edges().begins_with("#"):
				continue
			for m in lit.search_all(line):
				var h = _hits(m.get_string(), path)
				if not h.is_empty():
					_fail("%s:%d uses %s: %s" % [path, n, "、".join(h), m.get_string()])


## 检讨会 P20: the shop tip names the key 商店 is really bound to, and follows a rebind.
func _check_tips() -> void:
	var tips = MetaData.config().get("tips", [])
	var idx = -1
	for i in range(tips.size()):
		if str(tips[i]).contains("商店"):
			idx = i
	checks += 1
	if idx < 0:
		_fail("no shop tip")
		return
	var shown = MetaData.tip(idx)
	checks += 1
	if not shown.contains("按 %s " % Settings.key_name("shop")) or shown.contains("{"):
		_fail("shop tip names the shop key (%s): %s" % [Settings.key_name("shop"), shown])
	var old = Settings.key_for("shop")
	Settings.rebind("shop", KEY_O)
	checks += 1
	if not MetaData.tip(idx).contains("按 O "):
		_fail("shop tip follows a rebind: %s" % MetaData.tip(idx))
	Settings.rebind("shop", old)
	for i in range(tips.size()):
		checks += 1
		if MetaData.tip(i).contains("{key:"):
			_fail("tip %d keeps a placeholder" % i)
