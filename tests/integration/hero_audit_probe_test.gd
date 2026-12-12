extends SceneTree
## Bot-match probe for the heroes changed by the hero audit (docs/hero-audit.md): three all-AI 5v5 practice matches
## (the player slot is an unchanged hero) run `--seconds=N` sim seconds each and print, per AI hero, how often each
## skill was cast (counted from cooldown restarts) plus K/D/A. A changed skill an AI never casts is listed as
## "unused" (information for the AI owner, not a failure). Exit 0; grep the output for "SCRIPT ERROR" (must be 0).
## Run: timeout 900 $G --headless --path . --script res://tests/integration/hero_audit_probe_test.gd -- --seconds=120

const MATCHES = [
	[["aldric", "viola", "lila", "harold", "nyx"], ["selena", "gideon", "mara", "jasper", "thorne"]],
	[["ezra", "gregor", "isabeau", "lucan", "mirel"], ["brannoch", "hollis", "maelis", "morwen", "orrin"]],
	[["tamsin", "bram", "sevrin", "harold", "nyx"], ["aldric", "hollis", "maelis", "morwen", "thorne"]],
]
const CHANGED = {"aldric": "Q", "selena": "Q", "orrin": "Q", "lila": "W", "gideon": "R", "mara": "R", "thorne": "WE", "nyx": "W",
	"jasper": "R", "harold": "E", "ezra": "Q", "isabeau": "Q", "mirel": "E", "lucan": "Q", "maelis": "QWER", "brannoch": "QER",
	"hollis": "QWR", "sevrin": "QWR", "morwen": "QW", "tamsin": "QW"}

var arena = null
var limit = 120.0
var idx = -1
var casts = {}
var last_cd = {}
var used = {}
var seen = []


func _initialize():
	Engine.time_scale = 6.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			limit = float(a.split("=")[1])


func _config(m):
	var players = []
	for team in [0, 1]:
		for i in 5:
			var is_pl = team == 0 and i == 1
			players.append({"slot": team * 5 + i, "team": team, "name": "你" if is_pl else "旅人%d" % (team * 5 + i), "hero": m[team][i],
				"is_player": is_pl, "ai_level": "" if is_pl else "normal", "spells": []})
	return {"mode": "practice", "player_slot": 1, "players": players, "seed": 7 + idx}


func _next():
	if arena != null:
		_report()
		arena.queue_free()
		arena = null
	idx += 1
	if idx >= MATCHES.size():
		print("PROBE unused changed skills: ", seen.filter(func(t): return not used.has(t)))
		quit(0)
		return
	casts = {}
	last_cd = {}
	arena = Arena.new()
	root.add_child(arena)
	arena.start(_config(MATCHES[idx]))
	print("PROBE match %d heroes=%d" % [idx, arena.heroes.size()])


func _report():
	for h in arena.heroes:
		if h.is_player:
			continue
		var hid = h.hero_data["id"]
		var c = casts.get(h.slot, [0, 0, 0, 0])
		print("  %d %-9s lvl=%d K/D/A=%d/%d/%d casts Q%d W%d E%d R%d" % [h.slot, hid, h.level, h.stats["kills"], h.stats["deaths"], h.stats["assists"], c[0], c[1], c[2], c[3]])
		for k in CHANGED.get(hid, ""):
			var tag = hid + "." + k
			if c["QWER".find(k)] > 0:
				used[tag] = true
			elif not (tag in seen):
				seen.append(tag)


func _process(_delta):
	if arena == null:
		_next()
		return false
	if not arena.running:
		return false
	for h in arena.heroes:
		if h.is_player:
			continue
		var c = casts.get(h.slot, [0, 0, 0, 0])
		for i in h.skills.size():
			var key = "%d:%d" % [h.slot, i]
			var cd = float(h.skills[i]["cd_left"])
			if cd > float(last_cd.get(key, 0.0)) + 0.25:
				c[i] += 1
			last_cd[key] = cd
		casts[h.slot] = c
	if arena.elapsed > limit:
		_next()
	return false
