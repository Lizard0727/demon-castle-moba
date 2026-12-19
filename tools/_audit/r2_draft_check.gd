extends SceneTree
## v0.12 round 2: ranked draft plan over many seeds (pick pattern, first side, player seat varies, bans).
func _initialize() -> void:
	var players = []
	for s in range(10):
		players.append({"slot": s, "team": 0 if s < 5 else 1})
	var seats = {}
	var firsts = [0, 0]
	var bad = 0
	for sd in range(1, 41):
		for tier in [0, 4, 8]:
			var p = Ranked.draft_plan(tier, sd * 977 + 13, players, 0)
			var pat = []
			var last = -1
			var no = 0
			var my_no = 0
			var bans = [0, 0]
			for t in p["turns"]:
				if t["kind"] == "ban":
					bans[int(t["team"])] += 1
					continue
				no += 1
				if int(t["slot"]) == 0:
					my_no = no
				if int(t["team"]) != last:
					pat.append(1)
					last = int(t["team"])
				else:
					pat[pat.size() - 1] += 1
			if pat != [1, 2, 2, 2, 2, 1]:
				bad += 1
				print("BAD pattern ", pat)
			if tier == 8:
				seats[my_no] = seats.get(my_no, 0) + 1
				firsts[int(p["first_team"])] += 1
			if sd == 1:
				print("tier ", tier, " bans ", bans, " first ", p["first_team"])
	print("pattern bad ", bad, " player pick-number histogram ", seats, " first team ", firsts)
	print("mask 5v5 team0 view: ", DraftRules.masked_for("5v5", [{"team": 1, "hero": "x", "spells": ["a"]}, {"team": 0, "hero": "y", "spells": ["b"]}], 0))
	print("mask ranked team0 view: ", DraftRules.masked_for("ranked", [{"team": 1, "hero": "x", "spells": ["a"]}], 0))
	quit()
