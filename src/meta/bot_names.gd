class_name BotNames
extends RefCounted
## Player-like usernames for AI players ("夜雨听风", "xiaoming_07", "Lunar丶", "KK233"). Pools and patterns live in
## assets/data/bot_names.json. Deterministic for a given RNG state; never returns a name in `used`; every name fits
## `max_width` (a CJK character counts 2, anything else 1) and `max_chars`, so scoreboard, hero select and kill feed
## keep their layout.

const PATH := "res://assets/data/bot_names.json"

static var _data = null


static func data() -> Dictionary:
	if _data == null:
		var d = GameData.load_json(PATH) if FileAccess.file_exists(PATH) else null
		_data = d if d is Dictionary else {}
	return _data


## Display width: CJK (and full-width) characters count 2, the rest 1.
static func width(s: String) -> int:
	var w = 0
	for ch in s:
		var c = ch.unicode_at(0)
		w += 2 if c >= 0x2E80 else 1
	return w


static func fits(s: String) -> bool:
	var d = data()
	return s != "" and width(s) <= int(d.get("max_width", 11)) and s.length() <= int(d.get("max_chars", 8))


static func is_blocked(s: String) -> bool:
	var low = s.to_lower()
	for b in data().get("blocked", []):
		if low.contains(str(b).to_lower()):
			return true
	return false


static func _pick(rng: RandomNumberGenerator, key: String) -> String:
	var arr: Array = data().get(key, [])
	return str(arr[rng.randi() % arr.size()]) if not arr.is_empty() else ""


static func _pattern(rng: RandomNumberGenerator) -> String:
	var pats: Array = data().get("patterns", [])
	var total = 0.0
	for p in pats:
		total += float(p.get("w", 1.0))
	var r = rng.randf() * total
	for p in pats:
		r -= float(p.get("w", 1.0))
		if r <= 0.0:
			return str(p.get("p", "{cn4}"))
	return "{cn4}" if pats.is_empty() else str(pats[pats.size() - 1].get("p", "{cn4}"))


## One name built from a pattern (may not fit / may repeat; generate() checks).
static func compose(rng: RandomNumberGenerator) -> String:
	var pat = _pattern(rng)
	var out = ""
	var i = 0
	while i < pat.length():
		var ch = pat[i]
		if ch == "{":
			var j = pat.find("}", i)
			if j < 0:
				break
			out += _pick(rng, pat.substr(i + 1, j - i - 1))
			i = j + 1
		else:
			out += ch
			i += 1
	return out


## A unique, fitting, clean player-like name. `used` is not modified.
static func generate(rng: RandomNumberGenerator, used: Array) -> String:
	for _i in range(60):
		var n = compose(rng)
		if fits(n) and not is_blocked(n) and not used.has(n):
			return n
	for _i in range(200):    # crowded: fall back to a pinyin handle with a number
		var n2 = "%s%d" % [_pick(rng, "py").substr(0, 7), rng.randi_range(10, 9999)]
		if fits(n2) and not used.has(n2):
			return n2
	return "player%d" % (used.size() + 1)


## `count` unique names for one match (also unique against `used`).
static func generate_many(rng: RandomNumberGenerator, count: int, used: Array = []) -> Array:
	var taken = used.duplicate()
	var out = []
	for _i in range(count):
		var n = generate(rng, taken)
		taken.append(n)
		out.append(n)
	return out
