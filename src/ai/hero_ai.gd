class_name HeroAI
extends RefCounted
## Hero brain v2. Behaviour depends on the AI level (assets/data/ai_levels.json -> params):
## reaction time, aim error, skill usage, dodging, retreat threshold, farming, objectives,
## obedience to player commands, mistakes, decision rate, team-fight appetite, roaming, item quality.
##
## Modes (b["mode"]): recall, fight, order, farm, jungle, objective, push, return, follow, idle.
## Roles (AiRoles.role_of: top, mid, bot, jungle, support) are assigned by TeamBrain / AiRoles (class based, one per lane)
## and played by RoleAI (assets/data/ai_roles.json, docs/ai-roles.md); modes added by roles: gank, roam via order, wander.

const SIGHT = 14.0
const AiRoles = preload("res://src/ai/ai_roles.gd")
const TeamBrain = preload("res://src/ai/team_brain.gd")
const RoleAI = preload("res://src/ai/role_ai.gd")


static func update(u, delta):
	if u.madness_left > 0.0:
		u.madness_move(delta)
		return
	var arena = u.arena
	var b = u.brain
	var tb = TeamBrain.of(arena, u.team)
	tb.tick()
	if not b.has("P"):
		b["role"] = AiRoles.role_of(u)
		b["P"] = AiLevels.params(u.ai_level if u.ai_level != "" else "normal")
		b["mode"] = "return"
		b["t"] = randf() * 0.5
		b["skill_t"] = 0.5
		b["goal"] = u.global_position
		b["shop_t"] = 0.0
		b["order_seen"] = -1.0
		b["obey"] = true
	var P = b["P"]
	if P["skill_use"] <= 0.0 and P["farm"] <= 0.0:
		_afk(u, delta)
		return
	b["t"] -= delta
	if b["t"] <= 0.0:
		b["t"] = P["decision_interval"] * randf_range(0.8, 1.2) + P["reaction"] * 0.25
		_think(u)
	b["skill_t"] -= delta
	if b["skill_t"] <= 0.0:
		b["skill_t"] = maxf(0.12, P["reaction"] * 0.7)
		_skills(u)
		SkillExt.ai_passive(u)   # passive active key (disguise) when out of combat
		_spells(u)
		_dodge(u)
	if arena.can_shop(u):
		b["shop_t"] -= delta
		if b["shop_t"] <= 0.0:
			b["shop_t"] = 2.0
			_shop(u)
	_act(u, delta)


static func _afk(u, delta):
	# Away from keyboard: stands at the fountain, occasionally shuffles.
	var b = u.brain
	b["t"] = b.get("t", 0.0) - delta
	if b["t"] <= 0.0:
		b["t"] = randf_range(4.0, 9.0)
		b["goal"] = u.arena.base_point(u.team) + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
	if b.has("goal") and u.global_position.distance_to(b["goal"]) > 0.5:
		u.move_toward_point(b["goal"], delta)


# ------------------------------------------------------------------ thinking

static func _think(u):
	var arena = u.arena
	var b = u.brain
	var P = b["P"]
	var hp_r = u.hp / u.max_hp
	var near_enemy = _best_enemy_hero(u)
	var allies_near = _count_near(u, u.team, 10.0)
	var enemies_near = _count_near(u, 1 - u.team, 10.0)
	# mistakes: sometimes do something silly
	if randf() < P["mistake"] * 0.5:
		var r = randf()
		if r < 0.4:
			b["mode"] = "wander"
			b["goal"] = arena.clamp_point(u.global_position + Vector3(randf_range(-12, 12), 0, randf_range(-12, 12)))
			b["t"] = randf_range(1.5, 3.0)
			return
		elif r < 0.7 and near_enemy != null:
			b["mode"] = "fight"
			b["target"] = near_enemy
			return
	# recall
	var retreat = P["retreat_hp"]
	if b["mode"] == "recall":
		if hp_r >= 0.85 and arena.near_base(u):
			b["mode"] = "return"
		else:
			b["goal"] = arena.fountain_point(u.team)
			return
	# with `shop.anywhere` a rich bot shops on the spot and only recalls for health
	var shop_trip = u.gold > 1400 and u.items.size() < 6 and near_enemy == null and P["item_quality"] > 0.5 and randf() < 0.3 and not arena.shop_anywhere()
	if hp_r < retreat or shop_trip:
		b["mode"] = "recall"
		b["goal"] = arena.fountain_point(u.team)
		return
	# commands from the player
	var order = arena.latest_order(u.team)
	if order != null and not u.is_player:
		if b["order_seen"] != order["time"]:
			b["order_seen"] = order["time"]
			b["obey"] = randf() < P["follow_commands"]
			if b["obey"] and randf() < 0.5:
				arena.game_event.emit("ai_ack", {"slot": u.slot, "type": order["type"]})
		if b["obey"]:
			_follow_order(u, order, near_enemy)
			return
	# fight
	if near_enemy != null and not RoleAI.allow_fight(u, near_enemy, TeamBrain.of(arena, u.team)):
		near_enemy = null
	if near_enemy != null:
		var power = _power_ratio(u, near_enemy, allies_near, enemies_near)
		var under_tower = _under_enemy_tower(u, near_enemy)
		var want = P["teamfight"] * 1.2 - 0.25 + (power - 1.0) * 0.8
		if under_tower and P["objective"] < 0.9:
			want -= 0.5
		if hp_r < 0.5:
			want -= 0.3
		if want > randf() * 0.8:
			b["mode"] = "fight"
			b["target"] = RoleAI.focus_target(u, near_enemy, TeamBrain.of(arena, u.team))
			return
		elif enemies_near > allies_near and hp_r < 0.7:
			b["mode"] = "return"
			b["goal"] = _lane_goal(u, 0.12)
			return
	# role plan: objective calls, jungle / support / lane behaviour (RoleAI)
	var plan = RoleAI.plan(u, TeamBrain.of(arena, u.team))
	if not plan.is_empty():
		b["mode"] = plan["mode"]
		b["goal"] = plan["goal"]
		b["why"] = plan.get("why", "")
		b["target"] = plan.get("target", null)
		return
	# lane farming and pushing
	b["why"] = "lane"
	b["mode"] = "farm" if P["farm"] > randf() else "return"
	b["goal"] = _lane_goal(u, 0.0)


static func _follow_order(u, order, near_enemy):
	var arena = u.arena
	var b = u.brain
	match order["type"]:
		"retreat":
			b["mode"] = "recall" if u.hp / u.max_hp < 0.9 else "return"
			b["goal"] = arena.base_point(u.team) + Vector3(0, 0, 0)
			if b["mode"] == "return":
				b["goal"] = _lane_goal(u, 0.05)
		"gather":
			b["mode"] = "order"
			b["goal"] = order["pos"] if order["pos"] != null else arena.base_point(u.team)
		"defend":
			b["mode"] = "order"
			b["goal"] = _lane_goal(u, 0.15, order["lane"] if order["lane"] >= 0 else u.lane)
		"push":
			b["mode"] = "order"
			b["goal"] = _lane_goal(u, 0.55, order["lane"] if order["lane"] >= 0 else u.lane)
		"farm":
			b["mode"] = "farm"
			b["goal"] = _lane_goal(u, 0.0, order["lane"] if order["lane"] >= 0 else u.lane)
		"objective":
			var tgt = _alive_objective(u)
			b["mode"] = "order"
			b["goal"] = tgt.global_position if tgt != null else (order["pos"] if order["pos"] != null else u.global_position)
			if tgt != null and u.distance_to(tgt) < 10.0:
				b["mode"] = "objective"
				b["target"] = tgt
		"attack":
			b["mode"] = "order"
			b["goal"] = order["pos"] if order["pos"] != null else _lane_goal(u, 0.6)
			if near_enemy != null:
				b["mode"] = "fight"
				b["target"] = near_enemy
	if b["mode"] == "order" and near_enemy != null and u.distance_to(near_enemy) < 8.0:
		b["mode"] = "fight"
		b["target"] = near_enemy


# ------------------------------------------------------------------- acting

static func _act(u, delta):
	var arena = u.arena
	var b = u.brain
	var mode = b["mode"]
	var tgt = b.get("target", null)
	if tgt != null and (not is_instance_valid(tgt) or tgt.dead or not tgt.is_targetable() or not tgt.visible_to(u)):
		tgt = null
		b["target"] = null
		if mode in ["fight", "jungle", "objective"]:
			b["t"] = 0.0
	match mode:
		"recall":
			var bp = arena.fountain_point(u.team)
			if u.recall_left > 0.0:
				return   # channelling the recall: stand still
			if not arena.near_base(u) and u.distance_to_point(bp) > 28.0 and _near_enemy_hero(u, 16.0) == null \
					and arena.elapsed - u.last_hit_time > 3.0 and u.start_recall():
				return
			if u.distance_to_point(bp) > 2.0:
				u.move_toward_point(bp, delta)
			# still fire at things in reach while retreating
			_auto_attack(u, false)
		"fight", "jungle", "objective":
			if tgt == null:
				_goto_goal(u, delta)
				return
			var d = u.distance_to(tgt)
			if u.in_reach(tgt) and (not Arena.is_reach_boss(tgt) or arena.boss_reach_ok(tgt, u)):
				u.face_point(tgt.global_position)
				u.try_attack(tgt)
				# kite: ranged heroes with good control step back from close melee
				if u.atk_range > 5.0 and d < 2.6 and b["P"]["dodge"] > 0.4 and not Arena.is_reach_boss(tgt) and not u.is_winding_up():
					var away = u.global_position - tgt.global_position
					away.y = 0.0
					u.move_toward_point(u.global_position + away.normalized() * 2.0, delta)
			else:
				u.move_toward_point(tgt.global_position, delta)
			# do not chase fleeing heroes forever
			if mode == "fight" and d > SIGHT + 3.0:
				b["mode"] = "return"
				b["t"] = 0.0
		_:
			if not _auto_attack(u, mode in ["farm", "push"]):
				_goto_goal(u, delta)
			else:
				# stay put while attacking, except keep to the goal if far
				if u.distance_to_point(b["goal"]) > 9.0 and not u.is_winding_up():
					_goto_goal(u, delta)


static func _goto_goal(u, delta):
	var g = u.brain["goal"]
	if u.global_position.distance_to(g) > 1.0:
		u.move_toward_point(g, delta)


static func _auto_attack(u, prefer_last_hit):
	var arena = u.arena
	var t = arena.nearest_enemy(u, u.atk_range + 0.6, AiRoles.role_of(u) == "jungle" or u.brain["mode"] in ["jungle", "objective"] or u.brain.get("neutral_ok", false), "hero")
	if t == null:
		return false
	if Arena.is_reach_boss(t) and not arena.boss_reach_ok(t, u):
		return false   # boss reach rule: walk in first (the goal logic does)
	if prefer_last_hit and t.kind in ["minion", "ranged_minion", "cannon", "super_minion"]:
		var best = t
		for e in arena.units:
			if e.dead or e.team == u.team or e.team == -1 or not e.is_targetable():
				continue
			if e.kind in ["minion", "ranged_minion", "cannon"] and u.in_reach(e) and e.hp < best.hp:
				best = e
		t = best
	u.try_attack(t)
	return true


# ------------------------------------------------------------------- spells

static func _near_enemy_hero(u, r):
	var best = null
	for h in u.arena.heroes:
		if h.dead or h.team == u.team or not h.is_targetable() or not h.visible_to(u):
			continue
		var d = u.distance_to(h)
		if d <= r and (best == null or d < u.distance_to(best)):
			best = h
	return best


## Summoner spells (D / F) for AI heroes, by the spell's `ai` tag in summoner_spells.json.
static func _spells(u):
	if u.spells.is_empty() or u.recall_left > 0.0:
		return
	var P = u.brain["P"]
	var arena = u.arena
	var hp_r = u.hp / u.max_hp
	var enemy = _near_enemy_hero(u, 9.0)
	for i in range(u.spells.size()):
		if not SummonerSpells.can_cast(u, i):
			continue
		var def = SummonerSpells.get_spell(u.spells[i]["id"])
		if def.is_empty() or randf() > 0.4 + P["skill_use"] * 0.6:
			continue
		var fire = false
		var point = u.global_position + Vector3(sin(u.rotation.y), 0, cos(u.rotation.y)) * 6.0
		match str(def.get("ai", "")):
			"escape":
				if hp_r < 0.3 and enemy != null:
					fire = true
					var away = u.global_position - enemy.global_position
					away.y = 0.0
					if away.length() > 0.1:
						point = u.global_position + away.normalized() * 8.0
			"low_hp":
				if hp_r < 0.4 and enemy != null:
					fire = true
			"cc":
				if u.stun_left > 0.6 or u.has_status("root") or u.has_status("silence") or u.has_status("fear"):
					fire = true
			"fight":
				if enemy != null and hp_r > 0.3 and u.brain["mode"] in ["fight", "order"] and P["teamfight"] > 0.2:
					fire = true
			"finish":
				if enemy != null and u.distance_to(enemy) <= float(def.get("range", 6.0)):
					fire = enemy.hp <= SummonerSpells.execute_damage(def, u.level, enemy)
			"camp":
				for c in arena.units:
					if c.dead or not (c.kind in ["camp", "beast", "boss"]) or u.distance_to(c) > float(def.get("range", 6.0)) - 0.5:
						continue
					var dmg2 = float(def["damage"]) + float(def.get("per_level", 0.0)) * (u.level - 1)
					var valuable = c.kind != "camp" or c.buff_kind != ""
					if valuable and c.hp <= dmg2:
						fire = true
						break
		if fire:
			u.cast_spell(i, point)
			return


# ------------------------------------------------------------------- skills

static func _skills(u):
	var arena = u.arena
	var b = u.brain
	var P = b["P"]
	var enemy = _best_enemy_hero(u)
	var tgt = b.get("target", null)
	if tgt != null and (not is_instance_valid(tgt) or tgt.dead):
		tgt = null
	if enemy == null and tgt == null:
		# clear waves with skills sometimes
		tgt = arena.nearest_enemy(u, 8.0, b["mode"] in ["jungle", "objective"])
		if tgt == null or randf() > P["skill_use"] * 0.35:
			_support_skills(u, P)
			return
	var focus = enemy if enemy != null else tgt
	if b["mode"] in ["jungle", "objective"] and tgt != null:
		focus = tgt
	if focus != null and Arena.is_reach_boss(focus) and not arena.boss_reach_ok(focus, u):
		_support_skills(u, P)   # outside the boss's reach every hit would be nullified
		return
	var hp_r = u.hp / u.max_hp
	for i in range(u.skills.size()):
		if not Skills.can_cast(u, i):
			continue
		var sk = Skills.normalize(u.skills[i]["data"])
		var role = Skills.ai_role(sk)
		if randf() > P["skill_use"]:
			continue
		if SkillExt.ai_skip(u, i, sk, focus) or SkillForm.ai_skip(u, i, sk, focus):   # hints + v5 dual-form timing; data hints (ai_roles.json hero_hints): prey leap, puppet swap, curse timing
			continue
		var xe = SkillExtG.ai(u, i, sk, focus) if SkillExtG.owns(u) else (SkillExtF.ai(u, i, sk, focus) if SkillExtF.owns(u) else SkillExtE.ai(u, i, sk, focus))   # batch F timing (mark W/R, husk, giant); batch E combos: fusion Q->W->E, stele then shove, dive / domain range
		if xe != 0:
			if xe > 0:
				return
			continue
		var reach = Skills.reach(sk)
		match role:
			"heal", "shield":
				var needy = _needy_ally(u, sk, reach)
				if needy != null:
					u.cast_skill(i, needy.global_position)
					return
			"escape":
				if hp_r < P["retreat_hp"] + 0.25 and focus != null and u.distance_to(focus) < 9.0:
					var away = u.global_position + (u.global_position - focus.global_position).normalized() * 6.0
					u.cast_skill(i, away)
					return
			"engage":
				if b["mode"] == "fight" and focus != null:
					var d = u.distance_to(focus)
					if d > u.atk_range + 1.0 and d <= reach + 0.5:
						u.cast_skill(i, _aim(u, focus, P, 0.0))
						return
			"buff", "summon", "zone":
				if focus != null and u.distance_to(focus) <= maxf(reach, 6.0) + 1.0:
					u.cast_skill(i, _aim(u, focus, P, Skills.speed_of(sk)))
					return
			_:
				if focus == null:
					continue
				var d = u.distance_to(focus)
				var r_eff = reach + focus.radius
				if d > r_eff + 0.3:
					continue
				var is_ult = i == 3
				if is_ult:
					var count = _count_near_point(u, focus.global_position, 5.0, 1 - u.team, true)
					var killable = focus.kind == "hero" and focus.hp / focus.max_hp < 0.55
					if not (count >= 2 or killable or P["skill_use"] > 0.95 or b.get("fight_ult", false)) and randf() > 0.25:
						continue
				if focus.kind != "hero" and randf() > 0.4 and not is_ult:
					continue
				u.cast_skill(i, _aim(u, focus, P, Skills.speed_of(sk)))
				return


static func _support_skills(u, P):
	for i in range(u.skills.size()):
		if not Skills.can_cast(u, i):
			continue
		var sk = Skills.normalize(u.skills[i]["data"])
		var role = Skills.ai_role(sk)
		if role in ["heal", "shield"] and randf() < P["skill_use"]:
			var needy = _needy_ally(u, sk, Skills.reach(sk))
			if needy != null:
				u.cast_skill(i, needy.global_position)
				return


## Aim point with level-dependent error and (for good players) target leading.
static func _aim(u, tgt, P, proj_speed):
	var p = tgt.global_position
	if proj_speed > 0.0 and P["aim_error_deg"] < 12.0:
		var t = u.distance_to(tgt) / proj_speed
		p += tgt.velocity * t * (1.0 - P["aim_error_deg"] / 14.0)
	var origin = u.global_position
	var err = deg_to_rad(randf_range(-1.0, 1.0) * P["aim_error_deg"])
	return origin + (p - origin).rotated(Vector3.UP, err)


static func _dodge(u):
	var P = u.brain["P"]
	if P["dodge"] <= 0.0 or randf() > P["dodge"]:
		return
	for pr in u.arena.get_tree().get_nodes_in_group("skill_proj"):
		if not is_instance_valid(pr) or pr.caster.team == u.team:
			continue
		var rel = u.global_position - pr.global_position
		rel.y = 0.0
		var along = rel.dot(pr.dir)
		if along < 0.0 or along > 8.0:
			continue
		var perp = rel - pr.dir * along
		if perp.length() < pr.width * 0.5 + u.radius + 0.4:
			var side = perp.normalized() if perp.length() > 0.05 else pr.dir.cross(Vector3.UP)
			u.displace(side * 2.2, 0.18)
			return


# ---------------------------------------------------------------- positioning

## Point on a lane: slightly behind the friendly minion front (shift = extra fraction toward own base).
static func _lane_goal(u, shift, lane = -1):
	var arena = u.arena
	if lane < 0:
		lane = u.lane
	var front = -1.0
	var best_prog = -1.0
	for e in arena.units:
		if e.dead or e.team != u.team or e.lane != lane or not (e.kind in ["minion", "ranged_minion", "super_minion", "cannon"]):
			continue
		var s = arena.geo.project(lane, e.global_position)
		var prog = s if u.team == 0 else 1.0 - s
		if prog > best_prog:
			best_prog = prog
			front = s
	var prog_goal
	if best_prog < 0.0:
		prog_goal = 0.22
	else:
		prog_goal = best_prog - 0.03
	prog_goal = clampf(prog_goal - shift, 0.06, 0.9)
	# never stand beyond the enemy's first living tower line
	var limit = _safe_progress(u, lane)
	prog_goal = minf(prog_goal, limit)
	var f = prog_goal if u.team == 0 else 1.0 - prog_goal
	var jitter = Vector3(0, 0, ((u.slot % 5) - 2) * 0.6)
	return arena.geo.sample(lane, f) + jitter


## Furthest lane progress (0..1 from own base) that is safe: just short of the enemy's outermost living tower.
static func _safe_progress(u, lane):
	var arena = u.arena
	var limit = 0.98
	for t in arena.towers[1 - u.team]:
		if not is_instance_valid(t) or t.dead or int(t.get_meta("lane", -1)) != lane:
			continue
		var s = arena.geo.project(lane, t.global_position)
		var prog = s if u.team == 0 else 1.0 - s
		# stay just outside the tower's range (the push layer, push_ai.gd, decides when to go in with the wave)
		limit = minf(limit, prog - (t.atk_range + t.radius + 2.0) / maxf(float(arena.geo.lane_len[lane]), 10.0))
	return limit


static func _nearest_camp(u):
	var arena = u.arena
	var best = null
	var bd = 1e9
	for s in arena.slots:
		if s["kind"] != "camp" or s["unit"] == null or not is_instance_valid(s["unit"]):
			continue
		# prefer own side of the map
		var side_pen = 0.0 if (s["side"] == u.team or s["side"] == -1) else 25.0
		var d = u.global_position.distance_to(s["pos"]) + side_pen
		if d < bd:
			bd = d
			best = s["unit"]
	return best


static func _alive_objective(u):
	var arena = u.arena
	var best = null
	var bd = 1e9
	for s in arena.slots:
		if s["kind"] in ["beast", "boss"] and s["unit"] != null and is_instance_valid(s["unit"]):
			var d = u.global_position.distance_to(s["pos"])
			if d < bd:
				bd = d
				best = s["unit"]
	return best


# ---------------------------------------------------------------- evaluation

static func _best_enemy_hero(u):
	var arena = u.arena
	var best = null
	var bd = SIGHT
	for h in arena.heroes:
		if h.team == u.team or h.dead or not h.visible_to(u):
			continue
		var d = u.distance_to(h)
		var d_eff = d - (4.0 if h.hp / h.max_hp < 0.4 else 0.0)
		if d_eff < bd:
			bd = d_eff
			best = h
	return best


static func _count_near(u, team, r):
	var n = 0
	for h in u.arena.heroes:
		if h.team == team and not h.dead and h != u and u.distance_to(h) <= r:
			n += 1
	return n + (1 if team == u.team else 0)


static func _count_near_point(u, p, r, team, heroes_only):
	var n = 0
	for h in u.arena.heroes:
		if h.team == team and not h.dead and Vector2(h.global_position.x - p.x, h.global_position.z - p.z).length() <= r:
			n += 1
	return n


static func _power_ratio(u, enemy, allies, enemies):
	var mine = (u.hp / u.max_hp) * (u.atk + u.level * 8.0) * allies
	var theirs = (enemy.hp / enemy.max_hp) * (enemy.atk + enemy.level * 8.0) * maxf(enemies, 1)
	return mine / maxf(theirs, 1.0)


static func _under_enemy_tower(u, enemy):
	for t in u.arena.towers[1 - u.team]:
		if is_instance_valid(t) and not t.dead and t.global_position.distance_to(enemy.global_position) < t.atk_range + 1.0:
			return true
	return false


static func _needy_ally(u, sk, reach):
	var cfg = u.arena.balance["ai"]
	var low_sanity = u.arena.balance["sanity"]["low_threshold"] * cfg["support_sanity_mult"]
	var best = null
	var bscore = 0.0
	for a in u.arena.heroes:
		if a.dead or (a.team != u.team and not SkillExt.fooled(a, u)):   # a disguised enemy looks like a teammate
			continue
		if u.distance_to(a) > reach + 2.0:
			continue
		var need = (1.0 - a.hp / a.max_hp)
		if a.sanity < low_sanity:
			need += 0.3
		if need > cfg["support_hp_ratio"] * 0.5 and need > bscore:
			best = a
			bscore = need
	return best


# ------------------------------------------------------------------ shopping

static func _shop(u):
	var P = u.brain["P"]
	# good shoppers follow the hero's recommended build (ShopPanel.recommended_build: start, boots, signature + cores,
	# defensive item), buying the priciest affordable missing component on the way; they save gold instead of filling
	# slots with off-plan components (docs/balance-v0.7.md). Everyone else keeps the old greedy pick below.
	# (1 - item_quality) sets how often a purchase is an impulse buy instead (shop runs every 2 s, so keep it rare)
	if randf() >= (1.0 - P["item_quality"]) * 0.08 and _shop_plan(u):
		return
	var owned = {}
	for it in u.items:
		owned[it["id"]] = owned.get(it["id"], 0) + 1
	var affordable = []
	for item in u.arena.items_data:
		if owned.get(item["id"], 0) >= item.get("max", 1):
			continue
		if item.get("cat", "") == "consumable":
			continue
		if u.price_of(item) > u.gold:
			continue
		# a full inventory only allows recipes that consume a component
		if u.items.size() >= 6:
			var uses = false
			for cid in item.get("build_from", []):
				if owned.has(cid):
					uses = true
			if not uses:
				continue
		# boots: only one pair
		if item.get("cat", "") == "move" and _has_cat(u, "move") and not _upgrades_owned(u, item):
			continue
		affordable.append(item)
	if affordable.is_empty():
		return
	var pick = null
	var prefs = _prefs(u)
	if randf() < P["item_quality"]:
		var best = -1.0
		for item in affordable:
			var sc = 0.0
			for k in prefs.keys():
				if item.has(k):
					sc += prefs[k] * item[k] * _stat_weight(k)
			# efficiency per gold actually paid, with a bias to finished (higher tier) items
			sc = sc / maxf(float(u.price_of(item)), 50.0) * 100.0 * (1.0 + 0.15 * float(item.get("tier", 1)))
			if sc > best:
				best = sc
				pick = item
		if pick == null or best <= 0.0:
			pick = affordable[0]
			for item in affordable:
				if item["cost"] > pick["cost"]:
					pick = item
	else:
		pick = affordable[randi() % affordable.size()]
	if pick != null:
		u.buy_item(pick)


## Buys toward the next unfinished item of the hero's build plan. Returns true when it bought something or is saving
## for the plan, false when the plan is complete (caller may then shop freely).
static func _shop_plan(u) -> bool:
	if not u.has_meta("build_plan"):
		u.set_meta("build_plan", ShopPanel.recommended_build(u.hero_data, u.arena.items_data))
	var plan: Array = u.get_meta("build_plan")
	if plan.is_empty():
		return false
	var by_id = {}
	for it in u.arena.items_data:
		by_id[it["id"]] = it
	var have = []
	for it in u.items:
		have.append(it["id"])
		have.append_array(ShopPanel._lineage(it["id"], by_id))   # a component already built into something counts
	for id in plan:
		if id in have or not by_id.has(id):
			continue
		var target = by_id[id]
		var free_slots = 6 - u.items.size()
		if u.price_of(target) <= u.gold and (free_slots > 0 or _consumes_owned(u, target)):
			u.buy_item(target)
			return true
		# the priciest affordable missing piece of its recipe tree (needs a free slot)
		if free_slots <= 0:
			_sell_off_plan(u, plan, by_id)
			return true
		var best = null
		for cid in ShopPanel._lineage(id, by_id):
			if cid in have or not by_id.has(cid):
				continue
			var c = by_id[cid]
			if u.price_of(c) <= u.gold and (best == null or float(c["cost"]) > float(best["cost"])):
				best = c
		if best != null:
			u.buy_item(best)
		return true
	return false


## Sells the cheapest owned item that is neither in the build plan nor a component of a plan item (frees a slot).
static func _sell_off_plan(u, plan: Array, by_id: Dictionary) -> void:
	var keep = []
	for id in plan:
		keep.append(id)
		keep.append_array(ShopPanel._lineage(id, by_id))
	var idx = -1
	for i in range(u.items.size()):
		if not (u.items[i]["id"] in keep) and (idx < 0 or float(u.items[i]["cost"]) < float(u.items[idx]["cost"])):
			idx = i
	if idx >= 0:
		u.sell_item(idx)


static func _consumes_owned(u, item):
	for cid in item.get("build_from", []):
		for it in u.items:
			if it["id"] == cid:
				return true
	return false


static func _has_cat(u, cat):
	for it in u.items:
		if it.get("cat", "") == cat:
			return true
	return false


static func _upgrades_owned(u, item):
	for cid in item.get("build_from", []):
		for it in u.items:
			if it["id"] == cid:
				return true
	return false


## Stat preferences of an AI hero: class defaults by damage type, role extras, then the hero's own ai_build.
static func _prefs(u):
	var prefs = {}
	if u.default_dmg_type() == "phys":
		prefs = {"atk": 1.0, "armor_pen": 0.3, "lifesteal": 0.3, "atk_speed": 0.4, "hp": 0.4, "armor": 0.3, "cdr": 0.2, "speed": 0.3}
	else:
		prefs = {"skill_dmg": 1.0, "magic_pen": 0.3, "cdr": 0.5, "hp": 0.4, "mr": 0.3, "sanity_regen": 0.3, "spell_vamp": 0.2, "speed": 0.3}
	var role = AiRoles.role_of(u)
	if role == "jungle":
		prefs["jungle_dmg"] = 1.0
		prefs["camp_gold"] = 0.8
	if role == "support":
		prefs["heal_power"] = 0.5
		prefs["sanity_regen"] = 0.6
		prefs["armor"] = 0.5
		prefs["mr"] = 0.5
	var own = u.hero_data.get("ai_build", {})
	for k in own.keys():
		prefs[k] = own[k]
	if not u.uses_sanity:   # sanity stats do nothing for this hero: don't spend gold on them
		prefs.erase("sanity_regen")
		prefs.erase("sanity_max")
	return prefs


static func _stat_weight(k):
	match k:
		"hp":
			return 0.1
		"atk":
			return 1.0
		"speed":
			return 18.0
		"sanity_regen":
			return 12.0
		"skill_dmg":
			return 220.0
		"lifesteal":
			return 260.0
		"armor":
			return 1.6
		"cdr":
			return 250.0
		"atk_speed":
			return 220.0
		"hp_regen":
			return 4.0
		"mr":
			return 1.6
		"spell_vamp":
			return 200.0
		"sanity_max":
			return 3.0
		"armor_pen", "magic_pen":
			return 120.0
		"heal_power":
			return 150.0
		"tenacity":
			return 80.0
		"thorns":
			return 60.0
		"jungle_dmg", "camp_gold":
			return 100.0
	return 1.0
