class_name PartyDraft
extends RefCounted
## Host-side 组队 champion select. Pure logic: NetSession (host) ticks it, applies members' actions and sends
## state_for(team) to everyone (docs/netplay.md "Party").
## 匹配 ("5v5"): everyone picks at once, first to lock gets the hero (per team), `draft.pick_secs` (30 s); when all 10 have
## locked, `draft.spell_secs` (15 s) to change summoner spells (also after locking), then done.
## 排位 ("ranked"): MLBB style. Bans first (Ranked.ban_count per team, alternating, the first-pick team first), then
## picks first 1 -> other 2 -> first 2 -> other 2 -> first 2 -> other 1 (Ranked.draft_plan). Human members act on their
## own turns, AI seats act by themselves; a human who runs out of time gets their selection (or an AI choice). Spells can
## be changed until the player's own pick is locked. A short pause after the last pick, then done.
## Visibility (DraftRules): 匹配 hides the other team's heroes, both modes hide the other team's spells.

var mode: String = "5v5"
var tier: int = 0
var phase: String = "pick"          ## ban | pick | spells | final | done
var t: float = 30.0                 ## seconds left on the current timer
var secs: float = 30.0              ## length of the current timer
var turns: Array = []               ## ranked: [{kind, team, slot}]
var cur: int = -1
var first_team: int = -1
var bans: Array = [[], []]
var heroes: Dictionary = {}         ## slot -> hero id (selected; final once `locked`)
var locked: Dictionary = {}         ## slot -> true
var spells: Dictionary = {}         ## slot -> [id, id]
var seats: Array = [[], []]         ## per team: slots top to bottom (ranked: pick order)
var pick_no: Dictionary = {}        ## ranked: slot -> pick number (1-based)
var humans: Dictionary = {}         ## slot -> true
var teams: Dictionary = {}          ## slot -> team
var levels: Dictionary = {}         ## slot -> AI level
var ban_sel: Dictionary = {}        ## ranked: slot -> hero the human has selected to ban
var revision: int = 0               ## bumps on every change (not on the timer)
var _rng := RandomNumberGenerator.new()
var _elapsed: float = 0.0
var _bot_lock_at: Dictionary = {}   ## 匹配: slot -> elapsed seconds when the AI locks
var _act_at: float = 1e9            ## ranked: elapsed turn time when the AI acts


## roster: NetSession.roster entries (slot, team, kind human|bot, ai_level). Call once.
func setup(p_mode: String, p_tier: int, seed_value: int, roster: Array) -> void:
	mode = "ranked" if p_mode == "ranked" else "5v5"
	tier = p_tier
	_rng.seed = seed_value
	var players = []
	for e in roster:
		var slot = int(e["slot"])
		teams[slot] = int(e["team"])
		if str(e["kind"]) == "human":
			humans[slot] = true
			spells[slot] = _default_spells()
		else:
			levels[slot] = str(e.get("ai_level", "normal")) if str(e.get("ai_level", "")) != "" else "normal"
			spells[slot] = MatchBuilder.random_spells(_rng)
		players.append({"slot": slot, "team": int(e["team"])})
	if mode == "5v5":
		for team in range(2):
			seats[team] = DraftRules.seat_order(players, team, seed_value)
		secs = float(_mcfg().get("pick_secs", 30.0))
		t = secs
		phase = "pick"
		for slot in levels.keys():
			var lo = float(_mcfg().get("bot_pick_min", 3.0))
			var hi = minf(float(_mcfg().get("bot_pick_max", 20.0)), secs - 4.0)
			_bot_lock_at[slot] = _rng.randf_range(lo, maxf(lo + 0.5, hi))
	else:
		var plan = Ranked.draft_plan(tier, seed_value, players, -1)
		first_team = int(plan["first_team"])
		var picks = [[], []]
		for tn in plan["turns"]:
			if str(tn["kind"]) == "pick":
				(picks[int(tn["team"])] as Array).append(int(tn["slot"]))
				pick_no[int(tn["slot"])] = pick_no.size() + 1
		seats = picks
		var nban = [0, 0]
		for tn in plan["turns"]:
			var tm = int(tn["team"])
			var slot = int(tn["slot"])
			if str(tn["kind"]) == "ban":      # the k-th ban of a team goes to the k-th seat (humans in those seats ban too)
				var order: Array = picks[tm]
				slot = int(order[nban[tm] % order.size()]) if not order.is_empty() else slot
				nban[tm] += 1
			turns.append({"kind": str(tn["kind"]), "team": tm, "slot": slot})
		_next_turn()
	revision += 1


static func _mcfg() -> Dictionary:
	return MetaData.config().get("draft", {})


static func _rcfg() -> Dictionary:
	return Ranked.cfg().get("draft", {})


func _default_spells() -> Array:
	var out = []
	for s in ["flash", "barrier"]:
		if not MetaData.spell(s).is_empty():
			out.append(s)
	for s in MetaData.spells():
		if out.size() >= 2:
			break
		var id = str(s["id"])
		if not out.has(id) and not SummonerSpells.restricted(SummonerSpells.get_spell(id)):
			out.append(id)
	return out


func is_human(slot: int) -> bool:
	return humans.has(slot)


func done() -> bool:
	return phase == "done"


func current_turn() -> Dictionary:
	return turns[cur] if mode == "ranked" and cur >= 0 and cur < turns.size() else {}


## A member left during hero select: an AI takes the seat.
func make_bot(slot: int, ai_level: String = "normal") -> void:
	if not humans.has(slot):
		return
	humans.erase(slot)
	levels[slot] = ai_level
	if mode == "5v5" and not locked.has(slot):
		_bot_lock_at[slot] = _elapsed + _rng.randf_range(1.0, 3.0)
	if mode == "ranked" and current_turn().get("slot", -2) == slot:
		_plan_bot_act()
	revision += 1


func _team_heroes(team: int, locked_only: bool = true) -> Array:
	var out = []
	for slot in heroes.keys():
		if int(teams.get(slot, -1)) == team and (not locked_only or locked.has(slot)):
			out.append(str(heroes[slot]))
	return out


func _banned() -> Array:
	return (bans[0] as Array) + (bans[1] as Array)


## Error text for `slot` taking `id` ("" = fine).
func pick_error(slot: int, id: String) -> String:
	var team = int(teams.get(slot, 0))
	if mode == "ranked":
		return Ranked.pick_error(id, _banned(), _team_heroes(team), [], _team_heroes(1 - team) if Ranked.shared_pool() else [])
	if MetaData.hero(id).is_empty():
		return "未知英雄"
	if _team_heroes(team).has(id):
		return "该英雄已被队友选择"
	return ""


# ----------------------------------------------------------------------------- member actions

## A member's action. `what`: "select" (choose / preselect a hero) or "lock" (lock the selection; on a ranked ban turn:
## ban it). Returns "" or an error text for the member.
func act(slot: int, what: String, id: String = "") -> String:
	if phase in ["final", "done", "spells"] and what != "select":
		return "选人已经结束"
	if locked.has(slot) and phase != "ban":
		return "你已经锁定了英雄"
	if mode == "5v5":
		if phase != "pick":
			return "选人已经结束"
		if what == "select":
			var err = pick_error(slot, id)
			if err != "":
				return err
			heroes[slot] = id
			revision += 1
			return ""
		var hid = str(heroes.get(slot, id))
		var err2 = pick_error(slot, hid)
		if err2 != "":
			return err2
		heroes[slot] = hid
		_lock(slot)
		return ""
	var tn = current_turn()
	var mine = not tn.is_empty() and int(tn["slot"]) == slot
	if phase == "ban":
		if what == "select":
			if MetaData.hero(id).is_empty() or _banned().has(id):
				return "该英雄已被禁用"
			ban_sel[slot] = id
			revision += 1
			return ""
		if not mine:
			return "还没轮到你禁用"
		var bid = str(ban_sel.get(slot, id))
		if MetaData.hero(bid).is_empty() or _banned().has(bid):
			return "请先选一位要禁用的英雄"
		_do_ban(int(tn["team"]), bid)
		return ""
	# ranked pick phase
	if what == "select":
		var err3 = pick_error(slot, id)
		if err3 != "":
			return err3
		heroes[slot] = id
		revision += 1
		return ""
	if not mine:
		return "还没轮到你选择"
	var pid = str(heroes.get(slot, id))
	var err4 = pick_error(slot, pid)
	if err4 != "":
		return err4
	heroes[slot] = pid
	_lock(slot)
	_next_turn()
	return ""


## Summoner spells of a member (two ids). 匹配: until the end of the spell phase; 排位: until the own pick is locked.
func set_spells(slot: int, arr: Array) -> String:
	if phase in ["final", "done"]:
		return "选人已经结束"
	if mode == "ranked" and locked.has(slot):
		return "锁定英雄后不能更换召唤师技能"
	var clean = []
	for s in arr:
		if not MetaData.spell(str(s)).is_empty() and not clean.has(str(s)):
			clean.append(str(s))
	if clean.size() != 2:
		return "请选择 2 个召唤师技能"
	var h = MetaData.hero(str(heroes.get(slot, "")))
	for s in clean:
		var sp = SummonerSpells.get_spell(s)
		if SummonerSpells.restricted(sp) and (h.is_empty() or not SummonerSpells.allowed(sp, h)):
			return "「%s」只有拾荒者（打野）和刺客英雄可以携带" % str(MetaData.spell(s).get("name", s))
	spells[slot] = clean
	revision += 1
	return ""


func _lock(slot: int) -> void:
	locked[slot] = true
	var h = MetaData.hero(str(heroes[slot]))
	spells[slot] = SummonerSpells.fix_choice(spells.get(slot, []), h, _rng, not humans.has(slot))
	revision += 1
	if mode == "5v5" and locked.size() >= teams.size():
		_start_spells()


func _start_spells() -> void:
	phase = "spells"
	secs = maxf(float(_mcfg().get("spell_secs", 15.0)), 0.1)
	t = secs
	revision += 1


## `id` "" = the turn ends without a ban (timer ran out / nothing to ban); the draft goes on to the next actor.
func _do_ban(team: int, id: String) -> void:
	if id == "" or MetaData.hero(id).is_empty() or _banned().has(id):
		revision += 1
		_next_turn()
		return
	(bans[team] as Array).append(id)
	for s in ban_sel.keys():
		if str(ban_sel[s]) == id:
			ban_sel.erase(s)
	for s in heroes.keys():          # selections that are now banned are dropped
		if not locked.has(s) and str(heroes[s]) == id:
			heroes.erase(s)
	revision += 1
	_next_turn()


func _next_turn() -> void:
	cur += 1
	if cur >= turns.size():
		phase = "final"
		secs = float(_rcfg().get("finish_delay", 1.6))
		t = secs
		revision += 1
		return
	var tn = turns[cur]
	phase = str(tn["kind"])
	secs = float(_rcfg().get("ban_secs", 15.0)) if phase == "ban" else float(_rcfg().get("pick_secs", 30.0))
	t = secs
	_act_at = 1e9
	if not humans.has(int(tn["slot"])):
		_plan_bot_act()
	revision += 1


func _plan_bot_act() -> void:
	var tn = current_turn()
	if tn.is_empty():
		return
	var slot = int(tn["slot"])
	var used = secs - t
	_act_at = used + (Ranked.bot_ban_think_secs(_rng) if str(tn["kind"]) == "ban" else Ranked.bot_think_secs(str(levels.get(slot, "normal")), _rng))
	if _act_at > secs:
		var afk = float(_rcfg().get("afk_turn_secs", 8.0))
		if secs - used > afk:
			t = afk
			secs = used + afk


# ----------------------------------------------------------------------------- clock + AI

## Advances the clocks; returns true when something other than the timer changed.
func tick(dt: float) -> bool:
	if phase == "done":
		return false
	var rev = revision
	t = maxf(t - dt, 0.0)
	_elapsed += dt
	match phase:
		"pick":
			if mode == "5v5":
				for slot in _bot_lock_at.keys():
					if not locked.has(slot) and not humans.has(slot) and _elapsed >= float(_bot_lock_at[slot]):
						_bot_pick(int(slot))
				if t <= 0.0:
					for slot in teams.keys():
						if not locked.has(slot):
							_auto_pick(int(slot))
			else:
				_ranked_tick()
		"ban":
			_ranked_tick()
		"spells", "final":
			if t <= 0.0:
				phase = "done"
				revision += 1
	return revision != rev


func _ranked_tick() -> void:
	var tn = current_turn()
	if tn.is_empty():
		return
	var slot = int(tn["slot"])
	var human = humans.has(slot)
	if (not human and secs - t >= _act_at) or t <= 0.0:
		if str(tn["kind"]) == "ban":
			# a bot bans when its think time comes; when the timer runs out (human or AFK bot) the turn is "no ban"
			_do_ban(int(tn["team"]), "" if t <= 0.0 else _ai_ban(int(tn["team"])))
		else:
			_auto_pick(slot)
			_next_turn()


func _bot_pick(slot: int) -> void:
	var team = int(teams[slot])
	heroes[slot] = MatchBuilder.pick_bot_hero(_rng, _team_heroes(team))
	_lock(slot)


## Locks a valid hero for `slot`: its selection when still legal, else an AI choice.
func _auto_pick(slot: int) -> void:
	var team = int(teams[slot])
	var id = str(heroes.get(slot, ""))
	if id == "" or pick_error(slot, id) != "":
		if mode == "ranked":
			id = Ranked.ai_pick({"banned": _banned(), "team_picked": _team_heroes(team), "enemy_picked": _team_heroes(1 - team),
				"shared_pool": Ranked.shared_pool(), "ai_level": str(levels.get(slot, "normal")), "rng": _rng, "guard_pool": []})
		else:
			id = MatchBuilder.pick_bot_hero(_rng, _team_heroes(team))
	if id == "" or pick_error(slot, id) != "":
		for h in MetaData.hero_ids():
			if pick_error(slot, str(h)) == "":
				id = str(h)
				break
	heroes[slot] = id
	_lock(slot)


func _ai_ban(team: int) -> String:
	var r = Ranked.ai_ban({"banned": _banned(), "tier": tier, "side": "ally" if team == 0 else "enemy", "owned": [],
		"mastery": {}, "popularity": {}, "likely": [], "rng": _rng})
	var id = str(r.get("id", ""))
	if id == "" or _banned().has(id):
		for h in MetaData.hero_ids():
			if not _banned().has(str(h)) and not heroes.values().has(str(h)):
				return str(h)
	return id


# ----------------------------------------------------------------------------- views

## What a player of `viewer_team` may see (DraftRules: 匹配 hides the other team's heroes, spells are hidden across teams).
func state_for(viewer_team: int) -> Dictionary:
	var h = {}
	var sp = {}
	for slot in teams.keys():
		var team = int(teams[slot])
		if heroes.has(slot):
			h[slot] = str(heroes[slot]) if DraftRules.hero_visible(mode, viewer_team, team) else "?"
		if DraftRules.spells_visible(mode, viewer_team, team) and spells.has(slot):
			sp[slot] = (spells[slot] as Array).duplicate()
	var bs = {}
	for slot in ban_sel.keys():
		if int(teams.get(slot, -1)) == viewer_team:
			bs[slot] = ban_sel[slot]
	return {"mode": mode, "phase": phase, "t": t, "secs": secs, "turn": current_turn().duplicate(), "first_team": first_team,
		"bans": bans.duplicate(true), "heroes": h, "locked": locked.duplicate(), "spells": sp, "seats": seats.duplicate(true),
		"pick_no": pick_no.duplicate(), "ban_sel": bs, "humans": humans.duplicate(), "revision": revision}
