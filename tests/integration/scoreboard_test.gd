extends SceneTree
## Scoreboard (Tab) and team totals, 检讨会 P31: hero column shows the hero name (title in the row tooltip), the
## 位置 column replaces 「AI 等级」, enemy gold stays hidden, the footer carries altars / 魔王 / 经济差, and the team
## totals (altars, gold earned) travel in the net snapshot so online clients show the same footer.
## Run: timeout 120 $G --headless --path . --script res://tests/integration/scoreboard_test.gd

var fails := 0
var checks := 0
var started := false


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL: ", msg)


func _frames(n: int = 3) -> void:
	for i in range(n):
		await process_frame


func _texts(node: Node, out: Array) -> void:
	if node is Label:
		out.append(node.text)
	for c in node.get_children():
		_texts(c, out)


func _run() -> void:
	# number format
	_check(HudEvents.gold_diff_text(2345) == "+2.3k", "gold diff +2.3k (%s)" % HudEvents.gold_diff_text(2345))
	_check(HudEvents.gold_diff_text(-850) == "-850", "gold diff -850")
	_check(HudEvents.gold_diff_text(0) == "0", "gold diff 0")
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(5)
	var me = arena.player_team
	for h in arena.heroes:
		h.stats["gold_earned"] = 3000.0 if h.team == me else 2500.0
	# altar counter: destroying an enemy lane altar counts for the player's team
	var seal = null
	for s in arena.seals[1 - me].values():
		seal = s
		break
	_check(seal != null, "enemy team has lane altars")
	if seal != null:
		arena._on_structure_died(seal, null, null)
	_check(arena.team_altars[me] == 1 and arena.team_altars[1 - me] == 0, "team_altars counts the destroyed enemy altar (%s)" % str(arena.team_altars))
	arena.team_bosses[me] = 2
	var tg = arena.team_gold_totals()
	_check(tg[me] == 15000 and tg[1 - me] == 12500, "team_gold_totals sums gold earned (%s)" % str(tg))
	# scoreboard
	var ev = hud._events
	ev.force_scoreboard = true
	await _frames(4)
	await create_timer(0.5).timeout
	var all = []
	_texts(ev._score_box, all)
	_check(not all.has("AI 等级"), "no AI 等级 column")
	_check(all.has("位置"), "位置 column header")
	var lanes = ["深渊路", "祭坛路", "海潮路", "拾荒者", "守灯人"]
	var rows_ok = 0
	var lane_seen = {}
	for r in ev._score_rows:
		var h = r["hero"]
		var name_cell = r["labels"][0].text
		var lane_cell = r["labels"][6].text
		if name_cell == str(h.hero_data["name"]) and lane_cell in lanes:
			rows_ok += 1
		lane_seen[str(h.team) + lane_cell] = true
		if h.team != me:
			_check(r["labels"][5].text == "—", "enemy gold hidden for %s" % h.hero_data["id"])
	_check(rows_ok == arena.heroes.size(), "every row: hero name + a lane name (%d/%d)" % [rows_ok, arena.heroes.size()])
	_check(lane_seen.size() == 10, "five different positions per team (%d)" % lane_seen.size())
	var foot = ev._score_foot.text
	_check(foot.contains("祭坛 1 : 0") and foot.contains("魔王 2 : 0") and foot.contains("深渊巨兽"), "footer: altars, 魔王, 深渊巨兽 (%s)" % foot)
	_check(ev._score_econ.text == "经济 +2.5k", "footer: 经济 +2.5k (%s)" % ev._score_econ.text)
	var tip_ok = false
	for r in ev._score_rows:
		var row = r["labels"][0].get_parent().get_parent().get_parent()
		if row is PanelContainer and row.tooltip_text.contains(str(r["hero"].hero_data["cls"])):
			tip_ok = true
	_check(tip_ok, "hero title moved to the row tooltip")
	# net snapshot carries the team totals
	var snap = NetSnapshot.decode(NetSnapshot.encode(arena, 1, me))
	var g = snap.get("g", {})
	_check(g.has("ta") and int(g["ta"][me]) == 1, "snapshot: team altars (ta)")
	_check(g.has("tg") and int(g["tg"][me]) == 15000 and int(g["tg"][1 - me]) == 12500, "snapshot: team gold (tg)")
	var ca = ClientArena.new()
	ca._net_team_gold = g.get("tg", [])
	_check(ca.team_gold_totals() == [int(g["tg"][0]), int(g["tg"][1])], "client: team_gold_totals uses the host totals")
	ca.free()
	# kill feed / structure lines (检讨会 P28 + P32): non-hero killers are named, lane and building are separated
	var feed = []
	arena.announcer.feed.connect(func(t, _c): feed.append(t))
	var victim = null
	for h in arena.heroes:
		if h.team == me and h != arena.player:
			victim = h
			break
	arena.game_event.emit("kill", {"victim_slot": victim.slot, "victim_team": me, "killer_slot": -1, "killer_team": 1 - me, "assists": [],
		"streak": 0, "multikill": 0, "first_blood": false, "shutdown": false, "ace": false, "killer_kind": "tower", "killer_name": "防御塔"})
	arena.game_event.emit("kill", {"victim_slot": victim.slot, "victim_team": me, "killer_slot": -1, "killer_team": 1 - me, "assists": [],
		"streak": 0, "multikill": 0, "first_blood": false, "shutdown": false, "ace": false, "killer_kind": "boss", "killer_name": "魔王之影"})
	arena.game_event.emit("tower_destroyed", {"team": 1 - me, "lane": 1, "tier": 1, "killer_slot": -1})
	arena.game_event.emit("inhibitor_destroyed", {"team": 1 - me, "lane": 1})
	var joined = " | ".join(PackedStringArray(feed))
	_check(feed.has("防御塔 击杀了 %s" % victim.display_name), "feed names the tower as killer (%s)" % joined)
	_check(feed.has("魔王之影 击杀了 %s" % victim.display_name), "feed names 魔王之影 as killer (%s)" % joined)
	_check(feed.has("敌方 祭坛路 · 外塔被摧毁"), "tower line: lane · building (%s)" % joined)
	_check(feed.has("敌方 祭坛路 · 祭坛被破坏"), "altar line: lane · building (%s)" % joined)
	_check(not joined.contains("被处决"), "no 被处决了")
	print("scoreboard_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)
