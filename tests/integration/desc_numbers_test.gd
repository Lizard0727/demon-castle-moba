extends SceneTree
## Skill text vs skill data: the numbers a player reads in a skill's (or passive's) desc must be the numbers the
## game uses. Balance passes change hero_roster*.json fx values; this test fails when a desc was left behind.
## Rules (checked on every skill and passive of every hero in hero_roster.json + hero_roster_ext_*.json):
##   1. every 「造成N点」/「受到N点」 in the desc must be a `damage` value somewhere in that skill's data;
##   2. every 「M%攻击力」 must be an `atk_ratio` value (×100) somewhere in that skill's data;
##   3. when the skill has a top-level fx.damage / fx.atk_ratio, that exact number must appear in the desc
##      (「N点」 / 「M%攻击力」), so the main hit cannot be described with some other number;
##   4. 「全部命中共N点」 must equal proj.count × fx.damage.
## Heroes with their own script-side damage (烬 / 奈亚 extras written as text only) are only checked where the
## data has the number; text-only numbers without any data key are reported as notes, not failures.
## Run:  $G --headless --path . --script res://tests/integration/desc_numbers_test.gd
## Prints `N checks, M failures`; exits 1 on any failure.

var checks = 0
var failures = 0
var re_hit = RegEx.new()
var re_ratio = RegEx.new()
var re_total = RegEx.new()
var re_pts = RegEx.new()


func _init():
	re_hit.compile("(造成|受到)(\\d+(?:\\.\\d+)?)点")
	re_ratio.compile("(\\d+(?:\\.\\d+)?)%攻击力")
	re_total.compile("共(\\d+)点")
	re_pts.compile("(\\d+(?:\\.\\d+)?)点")
	for h in GameData.heroes():
		if not (h is Dictionary):
			continue
		var name = str(h.get("name", h.get("id", "?")))
		for sk in h.get("skills", []):
			_check(name, str(sk.get("key", "?")), sk)
		if h.get("passive") is Dictionary:
			_check(name, "被动", h["passive"])
	print("desc_numbers_test: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


## Collects every `damage` and `atk_ratio` number below `o` (the desc key itself is skipped by the caller).
func _walk(o, dmg: Array, ratio: Array) -> void:
	if o is Dictionary:
		for k in o:
			var v = o[k]
			if (v is float or v is int) and k == "damage":
				dmg.append(float(v))
			elif (v is float or v is int) and k == "atk_ratio":
				ratio.append(roundi(float(v) * 100.0))
			else:
				_walk(v, dmg, ratio)
	elif o is Array:
		for x in o:
			_walk(x, dmg, ratio)


func _has(arr: Array, x: float) -> bool:
	for v in arr:
		if absf(float(v) - x) < 0.01:
			return true
	return false


## "50" for 50.0, "0.5" for 0.5 (messages only).
func _num(x) -> String:
	var f = float(x)
	return str(int(f)) if absf(f - roundf(f)) < 0.001 else str(f)


func _fail(who: String, msg: String) -> void:
	failures += 1
	print("FAIL %s: %s" % [who, msg])


func _check(hero: String, key: String, sk: Dictionary) -> void:
	var desc = str(sk.get("desc", ""))
	if desc == "":
		return
	var who = "%s %s「%s」" % [hero, key, str(sk.get("name", ""))]
	var data = sk.duplicate()
	data.erase("desc")
	var dmg = []
	var ratio = []
	_walk(data, dmg, ratio)
	# 1. every 造成/受到 N点
	for m in re_hit.search_all(desc):
		var n = float(m.get_string(2))
		checks += 1
		if dmg.is_empty():
			print("NOTE %s: 说明写 %s点，数据里没有 damage（由脚本计算）" % [who, m.get_string(2)])
		elif not _has(dmg, n):
			_fail(who, "说明写 %s点，数据里的 damage 是 %s" % [m.get_string(2), str(dmg)])
	# 2. every M%攻击力
	for m in re_ratio.search_all(desc):
		var r = float(m.get_string(1))
		checks += 1
		if ratio.is_empty():
			print("NOTE %s: 说明写 %s%%攻击力，数据里没有 atk_ratio（由脚本计算）" % [who, m.get_string(1)])
		elif not _has(ratio, r):
			_fail(who, "说明写 %s%%攻击力，数据里的 atk_ratio 是 %s%%" % [m.get_string(1), str(ratio)])
	# 3. the main hit's numbers must be in the text
	var fx = sk.get("fx", {})
	if fx is Dictionary:
		if fx.get("damage") is float or fx.get("damage") is int:
			checks += 1
			var pts = []
			for m in re_pts.search_all(desc):
				pts.append(float(m.get_string(1)))
			if not _has(pts, float(fx["damage"])):
				_fail(who, "fx.damage=%s，说明里没有「%s点」" % [_num(fx["damage"]), _num(fx["damage"])])
		if fx.get("atk_ratio") is float or fx.get("atk_ratio") is int:
			checks += 1
			var rs = []
			for m in re_ratio.search_all(desc):
				rs.append(float(m.get_string(1)))
			var want = roundi(float(fx["atk_ratio"]) * 100.0)
			if not _has(rs, want):
				_fail(who, "fx.atk_ratio=%s，说明里没有「%d%%攻击力」" % [str(fx["atk_ratio"]), want])
	# 4. 全部命中共N点 = count × damage
	var total = re_total.search(desc)
	if total and fx is Dictionary and fx.has("damage") and sk.get("proj") is Dictionary:
		checks += 1
		var want_total = float(sk["proj"].get("count", 1)) * float(fx["damage"])
		if absf(float(total.get_string(1)) - want_total) > 0.5:
			_fail(who, "说明写共 %s点，实际 %d × %s = %s" % [total.get_string(1), int(sk["proj"].get("count", 1)), _num(fx["damage"]), _num(want_total)])
