extends SceneTree
## AI usernames (src/meta/bot_names.gd, assets/data/bot_names.json): player-like, deterministic per seed, unique in a
## match, short enough for the scoreboard / hero select / kill feed, no blocked words.
##   godot --headless --path . --script res://tests/integration/bot_names_test.gd

var fails := 0
var checks := 0


func ok(name: String, cond: bool, info := "") -> void:
	checks += 1
	if not cond:
		fails += 1
	print(("  ok   " if cond else "  FAIL ") + name + " " + str(info))


func _initialize() -> void:
	var d = BotNames.data()
	ok("pools load", not d.is_empty() and not (d.get("patterns", []) as Array).is_empty())
	# every pool word is clean, and every pattern can produce a fitting name
	var dirty = []
	for k in d.keys():
		if d[k] is Array and k != "blocked" and k != "patterns":
			for w in d[k]:
				if BotNames.is_blocked(str(w)):
					dirty.append(str(w))
	ok("no blocked word in the pools", dirty.is_empty(), str(dirty))
	# many matches: 9 bots + the player, unique, fit, clean, deterministic
	var all_ok = true
	var bad = ""
	var styles = {"cjk": 0, "latin": 0, "mixed": 0, "digits": 0}
	var total = 0
	for seed_value in range(300):
		var rng = RandomNumberGenerator.new()
		rng.seed = seed_value
		var names = BotNames.generate_many(rng, 9, ["无名旅人"])
		var rng2 = RandomNumberGenerator.new()
		rng2.seed = seed_value
		if BotNames.generate_many(rng2, 9, ["无名旅人"]) != names:
			all_ok = false
			bad = "not deterministic for seed %d" % seed_value
		var seen = {"无名旅人": true}
		for n in names:
			total += 1
			if seen.has(n) or not BotNames.fits(n) or BotNames.is_blocked(n) or n.strip_edges() != n:
				all_ok = false
				bad = "seed %d: %s" % [seed_value, n]
			seen[n] = true
			var cjk = BotNames.width(n) > n.length()
			var latin = n.to_lower() != n.to_upper() or n.is_valid_identifier()
			if cjk and latin:
				styles["mixed"] += 1
			elif cjk:
				styles["cjk"] += 1
			else:
				styles["latin"] += 1
			for ch in n:
				if ch >= "0" and ch <= "9":
					styles["digits"] += 1
					break
	ok("9 names x 300 seeds: unique, fit, clean, deterministic", all_ok, bad)
	ok("a real mix of styles (Chinese / latin / mixed / numbers)", styles["cjk"] > total * 0.25 and styles["latin"] > total * 0.15 and styles["mixed"] > total * 0.05 and styles["digits"] > total * 0.1, str(styles))
	ok("width rule: 汉字 2, latin 1", BotNames.width("夜雨听风") == 8 and BotNames.width("KK233") == 5 and BotNames.width("Lunar丶") == 7)
	ok("too long names rejected", not BotNames.fits("这是一个特别特别长的名字") and not BotNames.fits("abcdefghijklm"))
	# crowded: still unique
	var rng3 = RandomNumberGenerator.new()
	rng3.seed = 5
	var many = BotNames.generate_many(rng3, 200)
	var uniq = {}
	for n in many:
		uniq[n] = true
	ok("200 names from one RNG stay unique", uniq.size() == 200 and many.all(func(n): return BotNames.fits(n)), str(uniq.size()))
	# MatchBuilder uses it: lobby names deterministic per seed and unique
	var a = MatchBuilder.make_lobby("5v5", 1234, "无名旅人")
	var b = MatchBuilder.make_lobby("5v5", 1234, "无名旅人")
	var an = (a["players"] as Array).map(func(p): return str(p["name"]))
	var bn = (b["players"] as Array).map(func(p): return str(p["name"]))
	var u2 = {}
	for n in an:
		u2[n] = true
	ok("make_lobby names deterministic per seed", an == bn, str(an))
	ok("make_lobby names unique (incl. the player)", u2.size() == 10)
	ok("old eldritch pool no longer used", an.all(func(n): return not str(n).ends_with("旅人") or n == "无名旅人"))
	print("    sample: ", an.slice(1))
	print("bot_names_test: %s (%d checks, %d failures)" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(0 if fails == 0 else 1)
