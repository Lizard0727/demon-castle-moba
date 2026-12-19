extends SceneTree
## Ranked ban phase: when a ban turn's timer runs out, the turn counts as "no ban" and the next actor goes. The draft must
## never get stuck at 0 s (single player screen and the party / online draft). Headless. Exit code 1 on FAIL.
## Run:  timeout 300 $G --headless --path . --script res://tests/integration/ban_timeout_test.gd

var failures: int = 0
var checks: int = 0
const PROF := "user://ban_timeout_test_profile.json"


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)


func _initialize() -> void:
	await _test_screen()
	_test_party()
	print("ban_timeout_test: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _profile() -> ProfileStore:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROF))
	return ProfileStore.new(PROF, false)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


## Steps the screen's clock until it finishes or `limit` simulated seconds pass. Returns simulated seconds used.
func _run(s, limit: float, on_turn: Callable = Callable()) -> float:
	var t = 0.0
	var last_cur = -2
	while t < limit and not s._finished:
		if s._cur != last_cur:
			last_cur = s._cur
			if on_turn.is_valid():
				on_turn.call(s)
		s._process(0.25)
		t += 0.25
	return t


func _test_screen() -> void:
	var combos = []
	for owns_all in [false, true]:
		for tier in [4, 7]:
			combos.append([owns_all, tier])
	for combo in combos:
		var owns_all: bool = combo[0]
		var tier: int = combo[1]
		for mode in ["idle", "select_banned", "select_valid"]:
			for sd in [21, 22, 23]:
				var host = Control.new()
				host.size = Vector2(1280, 720)
				root.add_child(host)
				var s = MetaRankedDraftScreen.new()
				s.profile = _profile()
				if owns_all:
					for id in MetaData.hero_ids():
						if not s.profile.owns(id):
							(s.profile.data["heroes"] as Array).append(id)
				var lobby = MatchBuilder.make_lobby("ranked", sd, "测试者")
				lobby["ranked"] = {"tier": tier, "div": 1, "stars": 0, "points": 0}
				s.lobby = lobby
				var done = [false]
				s.finished.connect(func(_cfg): done[0] = true)
				host.add_child(s)
				await _frames(2)
				var nbans = Ranked.ban_count(tier)
				var human_ban_turns = 0
				var human_bans_done = [0]
				for tn in s._turns:
					if str(tn["kind"]) == "ban" and bool(tn["player"]):
						human_ban_turns += 1
				var cb = func(scr):
					if not scr._is_my_turn() or str(scr._turn()["kind"]) != "ban":
						return
					if mode == "select_banned" and not scr._banned.is_empty():
						scr._selected = str(scr._banned[0])
					elif mode == "select_valid":
						for id in MetaData.hero_ids():
							if not scr._banned.has(id):
								scr._selected = id
								break
				var used = _run(s, 900.0, cb)
				var tag = "%s tier %d seed %d %s" % ["owns all" if owns_all else "starter", tier, sd, mode]
				check(done[0] and s._finished, "%s: draft finished (%.0f s simulated, %d human ban turns)" % [tag, used, human_ban_turns])
				check(s._banned.size() <= nbans * 2, "%s: at most %d bans (%d)" % [tag, nbans * 2, s._banned.size()])
				if mode != "select_valid" and human_ban_turns > 0:
					check(s._banned.size() <= nbans * 2 - human_ban_turns, "%s: timed-out human ban turns count as no ban (%d bans)" % [tag, s._banned.size()])
				host.queue_free()
				await _frames(2)


## 组队 / 联机房间 ranked draft (PartyDraft, used by the host for party and online rooms): idle humans time out -> no ban.
func _test_party() -> void:
	for tier in [4, 7]:
		for humans in [[0], [0, 2], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]]:
			for sd in [31, 32]:
				var r = []
				for slot in range(10):
					r.append({"slot": slot, "team": slot / 5, "kind": "human" if humans.has(slot) else "bot", "ai_level": "normal", "name": "p%d" % slot, "hero": ""})
				var d = PartyDraft.new()
				d.setup("ranked", tier, sd, r)
				var human_ban_turns = 0
				for tn in d.turns:
					if str(tn["kind"]) == "ban" and humans.has(int(tn["slot"])):
						human_ban_turns += 1
				var n = 0
				var stuck_at_zero = 0
				while not d.done() and n < 8000:
					d.tick(0.25)
					if d.t <= 0.0 and d.phase == "ban":
						stuck_at_zero += 1
					n += 1
				var tag = "party tier %d humans %d seed %d" % [tier, humans.size(), sd]
				var nb = (d.bans[0] as Array).size() + (d.bans[1] as Array).size()
				check(d.done(), "%s: draft finished (%.0f s simulated)" % [tag, n * 0.25])
				check(stuck_at_zero <= 1, "%s: never sits at 0 s on a ban turn (%d ticks)" % [tag, stuck_at_zero])
				check(nb == 2 * Ranked.ban_count(tier) - human_ban_turns, "%s: idle humans' ban turns count as no ban (%d bans, %d human turns)" % [tag, nb, human_ban_turns])
				var bad = false
				for b in (d.bans[0] as Array) + (d.bans[1] as Array):
					if str(b) == "" or MetaData.hero(str(b)).is_empty():
						bad = true
				check(not bad, "%s: no empty entries in the ban list" % tag)
