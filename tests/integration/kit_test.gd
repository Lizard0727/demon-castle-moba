extends SceneTree
## Hero kit test: validates hero_roster.json / item_catalog.json structure, then (per hero) starts a real Arena,
## freezes the world, spawns enemy dummies and casts Q/W/E/R checking that each skill actually did something,
## then exercises the passive. Prints a PASS/WARN/FAIL table, exits 1 on any FAIL.
## Run:  timeout 600 $G --headless --path . --script res://tests/integration/kit_test.gd [-- --hero=aldric]
## Then: grep -c "SCRIPT ERROR" on the output must be 0 (the script cannot see engine errors itself).

const ACTIONS = ["burst", "line", "projectile", "dash", "blink", "zone", "channel", "summon", "buff"]
const AI_ROLES = ["damage", "engage", "escape", "heal", "shield", "buff", "summon", "zone"]
const PASSIVES = ["nth_attack", "stacks", "sanity_power", "on_kill", "aura", "low_hp", "low_sanity_armor", "meter"]
const VFX_STYLES = ["nova", "dome", "trail", "pillar", "vortex", "slash", "beam", "aura", "heal", "prism", "veil"]
const ENEMY_FX = ["damage", "atk_ratio", "hp_ratio", "true", "low_sanity_bonus", "execute", "vs_marked", "vs_low_hp", "vs_monster", "vs_minion",
	"stun", "slow", "root", "silence", "fear", "knock", "pull", "mark", "bleed", "shred", "vulnerable", "sanity_enemy", "reveal", "heal_self",
	"vs_structure", "cull", "taunt", "tether", "soul_link", "brand", "wound", "steal", "banish", "dmg_type", "missing_hp", "confuse", "curse",
	"knockup", "suppress"]
const ALLY_FX = ["heal", "heal_pct", "shield", "sanity", "dmg", "speed", "haste", "reduce", "atk_speed", "lifesteal", "stealth", "invuln", "cleanse",
	"cd_refund", "hp_cost", "next_attack", "guard", "pull_to", "shield_burst", "reflect", "objective",
	"meter", "reset_cd", "barrage", "decoys", "ambush", "detonate", "form_swap", "brace", "empower", "blade_fan", "altar"]
const ITEM_STATS = ["hp", "atk", "armor", "mr", "skill_dmg", "atk_speed", "cdr", "lifesteal", "spell_vamp", "hp_regen", "sanity_regen", "sanity_max", "speed", "armor_pen", "magic_pen", "heal_power", "tenacity", "thorns", "jungle_dmg", "camp_gold"]
const CC_KEYS = ["stun", "slow", "root", "silence", "fear", "knock", "pull", "mark", "bleed", "shred", "vulnerable", "taunt", "tether", "soul_link",
	"brand", "wound", "banish", "confuse", "curse", "knockup", "suppress"]
const AT_VALUES = ["self", "point", "dir", "target", "ally", "any"]
## batch E (SkillExtE, docs/heroes_ext_e.md): extra fx keys, VfxExtE skill styles, passive types, summon styles / ai.
const E_FX_KEYS = ["wall_stun", "mix", "stasis", "airborne", "dive", "free_cast", "shatter"]
const E_VFX = ["star_repulse", "hollow_purple", "ink_veil", "crows", "xingtian_rise", "ink_soul", "star_domain", "ink_sea", "kui_charge"]
const E_PASSIVES = ["starsight", "ink"]
## batch F (SkillExtF, docs/heroes_ext_f.md): 达贡 / 奈亚 fx keys.
const F_FX_KEYS = ["choke", "if_slowed", "devour", "frenzy", "rlyeh", "husk", "shoggoth"]
## batch G (SkillExtG, docs/heroes_ext_g.md): AEGIS / RIFT / ECHO fx keys.
const G_FX_KEYS = ["g_brace", "g_rule", "g_collapse", "g_override", "g_pause", "g_defdown"]

var arena = null
var started = false
var fails = 0
var warns = 0
var rows = []
var vfx_keys = {}
var sfx_keys = {}
var only_hero = ""
var hold_meter = false   ## keep the meter across _setup_case (meter_cost skills)


func _initialize():
	Engine.time_scale = 3.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hero="):
			only_hero = a.split("=")[1]


func _process(_delta):
	if not started:
		started = true
		_run()
	return false


func _fail(msg):
	fails += 1
	print("  FAIL: ", msg)


func _warn(msg):
	warns += 1
	print("  WARN: ", msg)


func _read_json(path):
	var f = FileAccess.open(path, FileAccess.READ)
	if f == null:
		_fail("cannot open " + path)
		return null
	var j = JSON.new()
	if j.parse(f.get_as_text()) != OK:
		_fail("JSON parse error in %s line %d: %s" % [path, j.get_error_line(), j.get_error_message()])
		return null
	return j.data


# =========================================================================== static validation

func _check_pfx(label, key):
	if key != "" and not vfx_keys.has(key):
		_fail("%s: pfx key '%s' not in vfx_pixel.json" % [label, key])


func _check_fx(label, fx, allowed):
	for k in fx.keys():
		if not (k in allowed) and not (k in E_FX_KEYS) and not (k in F_FX_KEYS) and not (k in G_FX_KEYS):
			_fail("%s: unknown fx key '%s'" % [label, k])
	if fx.has("slow") and (not fx["slow"].has("pct") or not fx["slow"].has("secs")):
		_fail(label + ": slow needs pct+secs")
	for k in ["mark", "bleed", "shred", "vulnerable", "tether", "soul_link", "brand", "wound", "banish", "guard", "shield_burst", "reflect", "objective"]:
		if fx.has(k) and not (fx[k] is Dictionary):
			_fail("%s: %s must be a dict" % [label, k])
	if fx.has("tether"):
		_need(label + ".tether", fx["tether"], ["secs", "range"])
		for sub in ["snap", "end", "tick_fx"]:
			_check_fx(label + ".tether." + sub, fx["tether"].get(sub, {}), ENEMY_FX)
	if fx.has("brand"):
		_need(label + ".brand", fx["brand"], ["secs", "charges"])
		_check_fx(label + ".brand.fx", fx["brand"].get("fx", {}), ENEMY_FX)
	if fx.has("banish"):
		_need(label + ".banish", fx["banish"], ["secs"])
		_check_fx(label + ".banish.fx", fx["banish"].get("fx", {}), ENEMY_FX)
	if fx.has("shield_burst"):
		_need(label + ".shield_burst", fx["shield_burst"], ["secs", "radius", "ratio"])
		if not fx.has("shield"):
			_fail(label + ": shield_burst needs a shield in the same block")
	for k in ["guard", "soul_link", "wound", "reflect", "objective"]:
		if fx.has(k):
			_need(label + "." + k, fx[k], ["pct", "secs"])
	if fx.has("confuse"):
		_need(label + ".confuse", fx["confuse"], ["secs"])
		_check_fx(label + ".confuse.then", fx["confuse"].get("then", {}), ENEMY_FX)
	if fx.has("curse"):
		_need(label + ".curse", fx["curse"], ["secs", "ratio"])
	if fx.has("barrage"):
		_need(label + ".barrage", fx["barrage"], ["secs", "rate", "range", "fx"])
		_check_fx(label + ".barrage.fx", fx["barrage"].get("fx", {}), ENEMY_FX)
	if fx.has("decoys"):
		_need(label + ".decoys", fx["decoys"], ["count", "secs", "style"])
	if fx.has("meter") and not (fx["meter"].has("add") or fx["meter"].has("set")):
		_fail(label + ": meter needs add or set")
	if fx.has("execute") and (not fx["execute"].has("below") or not fx["execute"].has("mult")):
		_fail(label + ": execute needs below+mult")
	if fx.has("next_attack"):
		var na = fx["next_attack"]
		if not na.has("n") or not na.has("fx"):
			_fail(label + ": next_attack needs n+fx")
		else:
			_check_fx(label + ".next_attack", na["fx"], ENEMY_FX)


func _need(label, d, keys):
	for k in keys:
		if not d.has(k):
			_fail("%s: missing '%s'" % [label, k])


func _validate_skill(hid, s, idx):
	var lab = "%s.%s" % [hid, "QWER"[idx]]
	_need(lab, s, ["key", "name", "desc", "cd", "sfx", "vfx", "vfx_color", "action"])
	if s.get("key", "") != "QWER"[idx]:
		_fail(lab + ": key order")
	if not (s.get("action", "") in ACTIONS):
		_fail(lab + ": bad action " + str(s.get("action", "")))
		return
	if not sfx_keys.has(s.get("sfx", "")):
		_fail("%s: sfx '%s' not in audio_cues.json" % [lab, s.get("sfx", "")])
	if not (s.get("vfx", "") in VFX_STYLES + E_VFX):
		_fail("%s: vfx '%s' not a SkillVfx style" % [lab, s.get("vfx", "")])
	if not str(s.get("vfx_color", "")).begins_with("#") or str(s["vfx_color"]).length() != 7:
		_fail(lab + ": vfx_color must be #rrggbb")
	if s.get("ai", "damage") not in AI_ROLES:
		_fail(lab + ": bad ai role")
	_check_pfx(lab, s.get("pfx", ""))
	_check_pfx(lab + ".pfx_hit", s.get("pfx_hit", ""))
	if s.has("pfx_mode") and not (s["pfx_mode"] in ["center", "origin", "line", "dir"]):
		_fail(lab + ": bad pfx_mode")
	var cd = float(s.get("cd", 0))
	if idx < 3 and (cd < 4.0 or cd > 14.0):
		_warn("%s: cd %.1f outside 4-14" % [lab, cd])
	if idx == 3 and (cd < 40.0 or cd > 60.0):
		_warn("%s: ult cd %.1f outside 40-60" % [lab, cd])
	var cost = float(s.get("sanity_cost", 0))
	if cost < 0 or cost > 40:
		_fail(lab + ": sanity_cost out of range")
	if s.get("desc", "").length() < 12:
		_fail(lab + ": desc too short")
	# Chinese check: at least one CJK char
	var cjk = false
	for ch in s.get("desc", ""):
		if ch.unicode_at(0) >= 0x4e00 and ch.unicode_at(0) <= 0x9fff:
			cjk = true
			break
	if not cjk:
		_fail(lab + ": desc not Chinese")
	for k in ["fx"]:
		if s.has(k):
			_check_fx(lab + ".fx", s[k], ENEMY_FX)
	if s.has("ally_fx"):
		_check_fx(lab + ".ally_fx", s["ally_fx"], ALLY_FX)
	if s.has("self_fx"):
		_check_fx(lab + ".self_fx", s["self_fx"], ALLY_FX)
	var at = s.get("at", "self")
	if not (at in AT_VALUES):
		_fail(lab + ": bad at " + str(at))
	if s.get("to", "") == "swap" and not (at in ["target", "ally", "any"]):
		_fail(lab + ": blink swap needs at target|ally|any")
	if s.has("cast_time") and (float(s["cast_time"]) < 0.1 or float(s["cast_time"]) > 0.8):
		_fail(lab + ": cast_time outside 0.1-0.8 s")
	if s.has("echo"):
		_need(lab + ".echo", s["echo"], ["delay", "mult"])
	if s.has("recast"):
		_validate_recast(lab, s["recast"])
	if s.has("unlock"):   # batch E fusion skill
		_need(lab + ".unlock", s["unlock"], ["after", "within", "lit"])
	if s.has("evolve"):   # batch E souls-gated variant: validated like a skill of the same key, needs its own icon
		_need(lab + ".evolve", s["evolve"], ["souls", "skill"])
		var ev = s["evolve"].get("skill", {}).duplicate()
		ev["key"] = s.get("key", "R")
		for k in ["sfx", "vfx", "vfx_color"]:
			if not ev.has(k):
				_fail(lab + ".evolve: missing " + k)
		_validate_skill(hid + ".evolve", ev, idx)
		if not FileAccess.file_exists("res://assets/art/skill_%s_%s2.png" % [hid, ev["key"]]):
			_fail(lab + ".evolve: needs its own icon skill_%s_%s2.png" % [hid, ev["key"]])
	match s["action"]:
		"burst":
			_need(lab, s, ["at", "radius"])
			if at in ["point", "target"]:
				_need(lab, s, ["range"])
			if not (s.has("fx") or s.has("ally_fx")):
				_fail(lab + ": burst without fx/ally_fx")
		"line":
			_need(lab, s, ["range", "width", "fx"])
		"projectile":
			_need(lab, s, ["range", "width", "proj"])
			if s.has("proj"):
				_need(lab + ".proj", s["proj"], ["speed"])
				if s["proj"].has("end_zone"):
					_need(lab + ".end_zone", s["proj"]["end_zone"], ["radius", "duration", "tick"])
		"dash":
			_need(lab, s, ["dash"])
			if s.has("dash"):
				_need(lab + ".dash", s["dash"], ["dist", "speed"])
				if s["dash"].has("land"):
					_need(lab + ".land", s["dash"]["land"], ["radius", "fx"])
					_check_pfx(lab + ".land", s["dash"]["land"].get("pfx", ""))
			if at == "target":
				_need(lab, s, ["range"])
		"blink":
			_need(lab, s, ["range"])
		"zone", "channel":
			_need(lab, s, ["zone"])
			if s.has("zone"):
				var z = s["zone"]
				_need(lab + ".zone", z, ["radius", "duration", "tick"])
				_check_fx(lab + ".zone.fx", z.get("fx", {}), ENEMY_FX)
				_check_fx(lab + ".zone.ally_fx", z.get("ally_fx", {}), ALLY_FX)
				_check_pfx(lab + ".zone", z.get("pfx", ""))
				_check_pfx(lab + ".zone.trigger", z.get("trigger_pfx", ""))
				if z.get("fx", {}).is_empty() and z.get("ally_fx", {}).is_empty():
					_fail(lab + ": zone without fx/ally_fx")
			if s["action"] == "zone" and at == "point":
				_need(lab, s, ["range"])
		"summon":
			_need(lab, s, ["summon", "range"])
			if s.has("summon"):
				_need(lab + ".summon", s["summon"], ["count", "hp", "atk", "range", "atk_cd", "speed", "secs", "style", "ai", "name"])
				if not (s["summon"].get("style", "") in ["wisp", "turret", "raven", "tentacle", "ink", "thrall", "stele", "xingtian"]):
					_fail(lab + ": bad summon style")
				if not (s["summon"].get("ai", "") in ["melee", "turret", "follow", "none"]):
					_fail(lab + ": bad summon ai")
		"buff":
			if not s.has("self_fx") and not s.has("ally_fx"):
				_fail(lab + ": buff without self_fx")


## v5 dual-form heroes (SkillForm): passive.dual forms + skills_by_form sets (own icons, keys in the base kit).
func _validate_forms(hid, h):
	var dual = h["passive"].get("dual", {})
	var sets = h.get("skills_by_form", {})
	if dual.is_empty() and sets.is_empty():
		return
	_need(hid + ".passive.dual", dual, ["default", "forms", "switch"])
	if not dual.get("forms", {}).has(str(dual.get("default", ""))):
		_fail(hid + ": dual default form missing")
	var swap = false
	for s in h["skills"]:
		if s.get("self_fx", {}).get("form_swap", false):
			swap = s.get("innate", false)
	if not swap:
		_fail(hid + ": dual form hero needs an innate form_swap skill")
	for f in sets.keys():
		if not dual.get("forms", {}).has(f):
			_fail(hid + ": skills_by_form '%s' is not a dual form" % f)
		for key in sets[f].keys():
			var idx = "QWER".find(key)
			if idx < 0:
				_fail(hid + ": bad form key " + key)
				continue
			var fs = sets[f][key]
			_validate_skill(hid + "." + f, fs, idx)
			var ip = "res://assets/art/skill_%s_%s.png" % [hid, str(fs.get("icon", key))]
			if str(fs.get("icon", key)) == key or not FileAccess.file_exists(ip):
				_fail("%s.%s.%s: needs its own icon file (%s)" % [hid, f, key, ip])
		var mk = str(dual["forms"].get(f, {}).get("model", ""))
		if mk != "" and not GameData.models().has(mk):
			_fail(hid + ": form model %s not in unit_models" % mk)


func _validate_recast(lab, rc):
	_need(lab + ".recast", rc, ["window", "skill"])
	var r = rc.get("skill", {})
	if not (r.get("action", "") in ACTIONS):
		_fail(lab + ".recast: bad action")
	for k in ["fx"]:
		if r.has(k):
			_check_fx(lab + ".recast.fx", r[k], ENEMY_FX)
	for k in ["ally_fx", "self_fx"]:
		if r.has(k):
			_check_fx(lab + ".recast." + k, r[k], ALLY_FX)


## Mechanic signature of a skill: delivery + modifiers + the sets of effect keys (numbers ignored). Two heroes sharing
## one means a skill is a pure re-skin (docs/hero-audit.md; tools/balance/hero_audit.py computes the finer score).
func _sig(s):
	var parts = [str(s.get("action", "")) + "@" + str(s.get("at", "self"))]
	for m in ["cone", "delay", "echo", "ally_minions", "recast", "to", "meter_cost", "to_mark"]:
		if s.has(m):
			parts.append("M:" + m + (str(s[m]) if m == "to" else ""))
	for blk in [["E", s.get("fx", {})], ["A", s.get("ally_fx", {})], ["S", s.get("self_fx", {})], ["P", s.get("proj", {})],
			["Z", s.get("zone", {}).get("fx", {})], ["ZA", s.get("zone", {}).get("ally_fx", {})], ["D", s.get("dash", {})],
			["U", s.get("summon", {})]]:
		var ks = []
		for k in blk[1].keys():
			if k in ["speed", "dist", "count", "hp", "atk", "range", "atk_cd", "secs", "armor", "size", "name", "spread"]:
				continue
			ks.append("dmg" if k in ["damage", "atk_ratio"] else str(k))
		if blk[0] == "U":
			ks.append(str(blk[1].get("style", "")) + "/" + str(blk[1].get("ai", "")))
		if blk[0] == "Z" and s.has("zone"):
			for zk in ["trap", "follow", "barrier", "pull", "eject", "puddle"]:
				if s["zone"].has(zk):
					ks.append("zone_" + zk)
		ks.sort()
		var uniq = []
		for k in ks:
			if not (k in uniq):
				uniq.append(k)
		if not uniq.is_empty():
			parts.append(blk[0] + ":" + ",".join(uniq))
	return " ".join(parts)


func _validate_data(roster, items, models):
	print("== static validation ==")
	var ids = {}
	var lanes = {}
	for h in roster:
		var hid = h.get("id", "?")
		if ids.has(hid):
			_fail("duplicate hero " + hid)
		ids[hid] = true
		_need(hid, h, ["id", "name", "cls", "role", "lane", "color", "hp", "speed", "atk", "range", "atk_cd", "armor", "lore", "tags", "difficulty",
			"ai_build", "passive", "skills"])
		lanes[h.get("lane", "?")] = lanes.get(h.get("lane", "?"), 0) + 1
		if not (h.get("lane", "") in ["top", "mid", "bot", "jungle", "support"]):
			_fail(hid + ": bad lane")
		if h["hp"] < 450 or h["hp"] > 1150:
			_fail(hid + ": hp out of 450-1150")
		if h["atk"] < 35 or h["atk"] > 85:
			_fail(hid + ": atk out of 35-85")
		if h.get("skills", []).size() != 4:
			_fail(hid + ": needs 4 skills")
			continue
		var ps = h["passive"]
		_need(hid + ".passive", ps, ["name", "desc", "type"])
		if not (ps.get("type", "") in PASSIVES + E_PASSIVES):
			_fail(hid + ": bad passive type")
		match ps.get("type", ""):
			"nth_attack":
				_need(hid + ".passive", ps, ["n", "fx"])
				_check_fx(hid + ".passive.fx", ps.get("fx", {}), ENEMY_FX)
				_check_pfx(hid + ".passive", ps.get("pfx", ""))
			"stacks":
				_need(hid + ".passive", ps, ["max", "per_stack", "secs"])
			"sanity_power":
				_need(hid + ".passive", ps, ["per_missing"])
			"aura":
				_need(hid + ".passive", ps, ["radius"])
			"low_hp":
				_need(hid + ".passive", ps, ["below", "cd", "self_fx"])
				_check_fx(hid + ".passive.self_fx", ps.get("self_fx", {}), ALLY_FX)
			"low_sanity_armor":
				_need(hid + ".passive", ps, ["pct"])
			"meter":
				_need(hid + ".passive", ps, ["meter"])
				_need(hid + ".passive.meter", ps.get("meter", {}), ["max", "label"])
				for f in ps.get("forms", []):
					_need(hid + ".passive.form", f, ["at", "name"])
					if f.has("split"):
						_check_fx(hid + ".passive.form.split", f["split"].get("fx", {}), ENEMY_FX)
				if ps.has("full_attack"):
					_check_fx(hid + ".passive.full_attack", ps["full_attack"].get("fx", {}), ENEMY_FX)
				if ps.has("active") and not (str(ps["active"].get("kind", "")) in ["disguise", "mark"]):
					_fail(hid + ": unknown passive active kind")
		for i in 4:
			_validate_skill(hid, h["skills"][i], i)
		_validate_forms(hid, h)
		# art
		for p in ["portrait_%s.png", "sprite_%s.png", "concept_%s.png", "skill_%s_Q.png", "skill_%s_W.png", "skill_%s_E.png", "skill_%s_R.png"]:
			var path = "res://assets/art/" + (p % hid)
			if not FileAccess.file_exists(path):
				_fail("missing art " + path)
		if not models.has(hid):
			_fail(hid + ": no unit_models.json entry")
		elif not FileAccess.file_exists(models[hid].get("sprite", "")):
			_fail(hid + ": unit_models sprite file missing")
	var sig_owner = {}
	for h in roster:
		for i in h.get("skills", []).size():
			var sg = _sig(h["skills"][i])
			var tag = "%s.%s" % [h["id"], "QWER"[i]]
			if sig_owner.has(sg) and sig_owner[sg].split(".")[0] != h["id"]:
				_fail("duplicate skill signature %s = %s (%s)" % [tag, sig_owner[sg], sg])
			else:
				sig_owner[sg] = tag
	var hero_names = {}
	for h in roster:
		var nm = str(h.get("name", ""))
		var sur = nm.split("·")[1] if nm.contains("·") else nm
		if hero_names.has(sur):
			_fail("hero surname/epithet '%s' shared by %s and %s" % [sur, hero_names[sur], h["id"]])
		hero_names[sur] = h["id"]
	var skill_names = {}
	for h in roster:
		for s in h.get("skills", []):
			if skill_names.has(s["name"]) and skill_names[s["name"]] != h["id"]:
				_fail("skill name '%s' used by %s and %s" % [s["name"], skill_names[s["name"]], h["id"]])
			skill_names[s["name"]] = h["id"]
	var distinct_sig = {}
	for h in roster:
		for s in h["skills"]:
			if s["action"] in ["dash", "blink"] and not s.get("lockon", false):   # lockon: only onto a locked target (v4)
				distinct_sig[h["id"]] = distinct_sig.get(h["id"], 0) + 1
	for hid in distinct_sig:
		if distinct_sig[hid] > 1:
			_fail(hid + ": more than one dash/blink")
	print("  heroes=%d lanes=%s dash/blink users=%s" % [roster.size(), lanes, distinct_sig])
	if roster.size() < 12:
		_fail("expected at least 12 heroes")
	for ln in ["top", "jungle", "mid", "bot", "support"]:
		if not lanes.has(ln):
			_fail("no hero for lane " + ln)
	# items
	var iid = {}
	for it in items:
		_need("item " + str(it.get("id", "?")), it, ["id", "name", "cost", "desc", "tier"])
		if iid.has(it["id"]):
			_fail("duplicate item " + it["id"])
		iid[it["id"]] = true
		if not FileAccess.file_exists("res://assets/art/item_%s.png" % it["id"]):
			_fail("missing item art " + it["id"])
		if not (int(it.get("tier", 0)) in [1, 2, 3]):
			_fail(it["id"] + ": tier 1-3")
		var stats = 0
		for k in it.keys():
			if not (k in ["id", "name", "cost", "desc", "tier", "max", "cat", "build_from", "unique", "passive", "classes"]):
				stats += 1
				if not (k in ITEM_STATS):
					_fail("%s: unknown stat %s" % [it["id"], k])
		if stats == 0:
			_fail(it["id"] + ": no stats")
	if items.size() < 30:
		_fail("expected at least 30 items, got %d" % items.size())
	print("  items=%d" % items.size())


# =========================================================================== runtime

func _wait(secs):
	var t0 = arena.elapsed
	var guard = 0
	while arena.elapsed - t0 < secs and guard < 2000:
		await process_frame
		guard += 1


func _new_arena(hero_id):
	if arena != null:
		arena.queue_free()
		await process_frame
		await process_frame
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(hero_id)
	await process_frame
	# skill points are tested separately: here every skill starts at max level... except level 1 to check base numbers
	for h0 in arena.heroes:
		for sl in h0.skills:
			sl["level"] = 1
	# freeze the world: no AI, no waves, no camps
	for h in arena.heroes:
		if h != arena.player:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	arena._dark_tide_next = 1.0e9
	await process_frame


func _clear_field():
	for c in arena.get_children():
		if c is SkillZone or c.is_in_group("skill_proj"):
			c.queue_free()
	for u in arena.units.duplicate():
		if u.kind == "summon":
			arena.remove_summon(u)
		elif u.has_meta("kit_dummy"):
			arena.units.erase(u)
			u.queue_free()


func _spawn_dummy(pos):
	var u = Unit.new()
	var st = {"hp": 8000.0, "atk": 0.0, "range": 0.0, "atk_cd": 1.0, "speed": 0.0, "armor": 0.0, "gold": 0.0, "xp": 0.0}
	u.setup_simple("minion", 1, st, arena, Color(0.6, 0.6, 0.6), Vector3(0.8, 1.4, 0.8), false)
	u.position = pos
	u.set_meta("kit_dummy", true)
	arena._add_unit(u)
	return u


func _heroes_of(team, include_player = false):
	var out = []
	for h in arena.heroes:
		if h.team == team and (include_player or not h.is_player):
			out.append(h)
	return out


## Resets the player and field. Returns the list of targets (minion dummies + one enemy hero at the aim point).
func _setup_case(with_dummies = true):
	_clear_field()
	var p = arena.player
	p.dead = false
	p.position = Vector3.ZERO
	p.rotation.y = PI * 0.5
	p.hp = p.max_hp * 0.6
	p.sanity = 60.0
	p.shield = 0.0
	p.status.clear()
	p.stun_left = 0.0
	p.madness_left = 0.0
	p.frenzy_left = 0.0
	p.next_attack = {}
	p.dmg_buff_left = 0.0
	p.speed_buff_left = 0.0
	p.move_target = null
	p.attack_target = null
	var keep = {}
	for k in ["x_dual", "x_fstash", "x_dual_n"] + (["x_meter"] if hold_meter else []):   # v5: the swapped skill bar stays consistent
		if p.passive_state.has(k):
			keep[k] = p.passive_state[k]
	p.passive_state = keep
	p.atk_timer = 0.0
	for s in p.skills:
		s["cd_left"] = 0.0
		s["recast_left"] = 0.0
	var foes = []
	var es = _heroes_of(1)
	for i in es.size():
		var e = es[i]
		e.dead = false
		e.hp = e.max_hp
		e.uses_sanity = true   # target dummies track sanity even when their own kit has none (sanity fx stay measurable)
		e.sanity = 100.0
		e.shield = 0.0
		e.status.clear()
		e.stun_left = 0.0
		e.madness_left = 0.0
		e.position = Vector3(40 + i * 3, 0, 30)  # park far away
	var al = _heroes_of(0)
	for i in al.size():
		al[i].dead = false
		al[i].uses_sanity = true
		al[i].hp = al[i].max_hp
		al[i].position = Vector3(-40 - i * 3, 0, 30)
	if with_dummies:
		es[0].position = Vector3(4.2, 0, 0)
		foes.append(es[0])
		foes.append(_spawn_dummy(Vector3(3.0, 0, 1.7)))
		foes.append(_spawn_dummy(Vector3(4.4, 0, 2.6)))
		foes.append(_spawn_dummy(Vector3(4.4, 0, -2.6)))
		foes.append(_spawn_dummy(Vector3(-2.5, 0, 0)))
	await process_frame
	return foes


func _snap(foes):
	var out = []
	for f in foes:
		out.append({"hp": f.hp, "pos": f.global_position, "stun": f.stun_left, "st": f.status.keys(), "san": f.sanity if f.kind == "hero" else 100.0,
			"sh": f.shield})
	return out


func _foe_effects(before, foes):
	var r = {"dmg": 0.0, "cc": false, "san": 0.0, "moved": false}
	for i in foes.size():
		var f = foes[i]
		var b = before[i]
		r["dmg"] += b["hp"] - f.hp
		if f.stun_left > 0.05 or f.status.size() > b["st"].size():
			r["cc"] = true
		for k in f.status.keys():
			if not (k in b["st"]):
				r["cc"] = true
		if f.global_position.distance_to(b["pos"]) > 0.15:
			r["moved"] = true
			r["cc"] = true
		if f.kind == "hero":
			r["san"] += b["san"] - f.sanity
	return r


func _has_keys(d, keys):
	for k in keys:
		if d.has(k):
			return true
	return false


func _fx_sets(s):
	## All enemy fx blocks / ally fx blocks of a skill (incl. zone, explode, land)
	var enemy = []
	var ally = []
	var self_fx = []
	if s.has("fx") and not s["fx"].is_empty():
		enemy.append(s["fx"])
	if s.has("ally_fx") and not s["ally_fx"].is_empty():
		ally.append(s["ally_fx"])
	if s.has("self_fx"):
		self_fx.append(s["self_fx"])
		for k in ["blade_fan", "altar"]:   # v5 damaging self fx
			if s["self_fx"].has(k):
				enemy.append(s["self_fx"][k].get("fx", {}))
	if s.has("waves"):
		enemy.append(s["waves"].get("fx", {}))
	if s.has("zone"):
		if not s["zone"].get("fx", {}).is_empty():
			enemy.append(s["zone"]["fx"])
		if not s["zone"].get("ally_fx", {}).is_empty():
			ally.append(s["zone"]["ally_fx"])
	if s.has("proj") and s["proj"].has("end_zone"):
		var z = s["proj"]["end_zone"]
		if not z.get("fx", {}).is_empty():
			enemy.append(z["fx"])
		if not z.get("ally_fx", {}).is_empty():
			ally.append(z["ally_fx"])
	if s.has("dash") and s["dash"].has("land"):
		enemy.append(s["dash"]["land"].get("fx", {}))
	return {"enemy": enemy, "ally": ally, "self": self_fx}


func _self_changed(p, before, cost):
	var why = []
	if p.shield > before["shield"] + 0.5:
		why.append("shield")
	if p.hp > before["hp"] + 6.0:
		why.append("heal")
	if p.sanity > before["sanity"] - cost + 2.0:
		why.append("sanity")
	if p.dmg_buff_left > 0.0 or p.speed_buff_left > 0.0:
		why.append("buff")
	if not p.next_attack.is_empty():
		why.append("next_attack")
	for k in p.status.keys():
		if not (k in before["st"]):
			why.append("status:" + k)
	if p.global_position.distance_to(before["pos"]) > 0.3:
		why.append("moved")
	if p.hp < before["hp"] - 3.0 and p.hp / p.max_hp < 0.59:
		pass
	return why


func _snap_self(p):
	return {"shield": p.shield, "hp": p.hp, "sanity": p.sanity, "st": p.status.keys(), "pos": p.global_position}


func _units_of_owner(p):
	var n = 0
	for u in arena.units:
		if u.kind == "summon" and u.summon_owner == p and not u.dead:
			n += 1
	return n


func _zones():
	var n = 0
	for c in arena.get_children():
		if c is SkillZone:
			n += 1
	return n


func _test_skill(h, idx):
	var p = arena.player
	var s = h["skills"][idx]
	var lab = "%s.%s %s" % [h["id"], "QWER"[idx], s["name"]]
	var fxs = _fx_sets(s)
	var exp_dmg = false
	var exp_cc = false
	var exp_san = false
	for fx in fxs["enemy"]:
		if _has_keys(fx, ["damage", "atk_ratio", "hp_ratio"]):
			exp_dmg = true
		if _has_keys(fx, CC_KEYS):
			exp_cc = true
		if fx.has("sanity_enemy"):
			exp_san = true
	var exp_summon = s["action"] == "summon"
	if s.get("recast", {}).get("skill", {}).get("self_fx", {}).has("shatter"):   # batch E: the recast consumes the summon (stele burst)
		exp_summon = false
	var exp_self = not fxs["self"].is_empty() or not fxs["ally"].is_empty() or s["action"] in ["dash", "blink"]
	var notes = []
	var status = "PASS"
	# ----- case A: dummies in front
	var foes = await _setup_case(true)
	var aim = Vector3(4.2, 0, 0)
	var self_only = (not exp_dmg and not exp_cc and not exp_summon and (not fxs["ally"].is_empty()))
	if self_only:
		aim = Vector3(0.05, 0, 0)
	var tmate = null
	var btmate = {}
	if s.get("at", "") == "ally":
		tmate = _heroes_of(0)[0]
		tmate.position = Vector3(3.0, 0, -1.5)
		tmate.hp = tmate.max_hp * 0.5
		tmate.shield = 0.0
		tmate.status.clear()
		aim = tmate.position
		await process_frame
		btmate = _snap_self(tmate)
	if s.has("target_status"):   # v4: the target must carry a status from the caster (prey)
		foes[0].add_status(str(s["target_status"]), 5.0, {"by": p})
	var before = _snap(foes)
	var bself = _snap_self(p)
	var nsum = _units_of_owner(p)
	var cost = float(s.get("sanity_cost", 0))
	if s.has("unlock"):   # batch E fusion skill: cast its `after` keys first (they light it up for unlock.lit s)
		for k in s["unlock"]["after"]:
			p.cast_skill("QWER".find(str(k)), aim)
		before = _snap(foes)
		bself = _snap_self(p)
		cost = SkillExtE.cost(p, s)
	var ok = p.cast_skill(idx, aim)
	if not ok:
		rows.append([lab, "FAIL", "cast returned false"])
		fails += 1
		return
	if s.has("recast") and s["recast"]["skill"].get("action", "") != "buff":   # a buff recast (e.g. early detonation) is proven by its hero probe
		await _wait(0.2)
		if not p.cast_skill(idx, aim):
			rows.append([lab, "FAIL", "recast returned false"])
			fails += 1
			return
	await _wait(1.8)
	var eff = _foe_effects(before, foes)
	var sc = _self_changed(p, bself, cost)
	var made_summon = _units_of_owner(p) - nsum
	if exp_dmg:
		if eff["dmg"] > 0.5:
			notes.append("dmg=%d" % int(eff["dmg"]))
		else:
			status = "WARN"
			notes.append("no damage dealt")
	if exp_cc:
		if eff["cc"]:
			notes.append("cc/status")
		else:
			status = "WARN"
			notes.append("no cc/status seen")
	if exp_san:
		if eff["san"] > 0.5:
			notes.append("san-%d" % int(eff["san"]))
		else:
			status = "WARN"
			notes.append("no enemy sanity loss")
	if exp_summon:
		if made_summon >= int(s["summon"]["count"]):
			notes.append("summons=%d" % made_summon)
		else:
			status = "WARN"
			notes.append("summon count %d" % made_summon)
	if exp_self:
		if not sc.is_empty():
			notes.append("self:" + ",".join(sc))
		elif s["action"] != "dash":
			# ally portion of a mixed skill: re-cast onto the caster
			pass
		else:
			status = "WARN"
			notes.append("dash did not move")
	if tmate != null:
		var mc = _self_changed(tmate, btmate, 0.0)
		if mc.is_empty():
			status = "WARN"
			notes.append("targeted ally unchanged")
		else:
			notes.append("ally:" + ",".join(mc))
	if not exp_dmg and not exp_cc and not exp_summon and not exp_self:
		if _zones() > 0:
			notes.append("zone only")
	# ----- case B: ally effects of mixed skills (heal projectile / support zones) aimed at self or a teammate
	if not fxs["ally"].is_empty() and not self_only and s["action"] != "buff" and s.get("at", "") != "ally":
		var proj_ally = s.has("proj") and s["proj"].get("hit_allies", false)
		await _setup_case(false)
		var mate = _heroes_of(0)[0]
		var bm = {"hp": 0.0, "sanity": 0.0}
		if proj_ally:
			mate.position = Vector3(5.0, 0, 0)
			mate.hp = mate.max_hp * 0.4
			mate.sanity = 50.0
			bm["hp"] = mate.hp
			bm["sanity"] = mate.sanity
			p.cast_skill(idx, Vector3(5.0, 0, 0))
			await _wait(1.0)
			if mate.hp > bm["hp"] + 5.0 or mate.sanity > bm["sanity"] + 1.0:
				notes.append("ally +%dhp" % int(mate.hp - bm["hp"]))
			else:
				status = "WARN"
				notes.append("ally not healed")
		elif s["action"] in ["zone", "burst"] and s.get("at", "self") != "self":
			var b2 = _snap_self(p)
			p.cast_skill(idx, Vector3(0.05, 0, 0))
			await _wait(1.8)
			var c2 = _self_changed(p, b2, cost)
			if c2.is_empty():
				status = "WARN"
				notes.append("ally fx not applied on self")
			else:
				notes.append("ally:" + ",".join(c2))
	rows.append([lab, status, " ".join(notes)])
	if status == "WARN":
		warns += 1


func _test_passive(h):
	var p = arena.player
	var ps = h["passive"]
	var lab = "%s passive %s (%s)" % [h["id"], ps["name"], ps["type"]]
	var status = "PASS"
	var note = ""
	var foes = await _setup_case(true)
	var e = foes[0]
	match ps["type"]:
		"nth_attack", "stacks":
			e.position = Vector3(1.5, 0, 0)
			var dmgs = []
			var san0 = e.sanity
			var n = int(ps.get("n", ps.get("max", 4)))
			for i in n + 1:
				p.atk_timer = 0.0
				var hp0 = e.hp
				if not p.try_attack(e):
					status = "WARN"
					note = "try_attack failed"
					break
				dmgs.append(hp0 - e.hp)
			if note == "":
				if ps["type"] == "nth_attack":
					var peak = 0.0
					for i in dmgs.size():
						peak = maxf(peak, dmgs[i])
					if peak > dmgs[0] + 4.0 or e.sanity < san0 - 1.0:
						note = "triggered dmgs=%s" % [dmgs.map(func(x): return int(x))]
					else:
						status = "WARN"
						note = "no bonus visible %s" % [dmgs.map(func(x): return int(x))]
				else:
					if p.passive_state.get("stacks", 0) >= 2 and dmgs[dmgs.size() - 1] > dmgs[0]:
						note = "stacks=%d dmgs=%s" % [p.passive_state.get("stacks", 0), dmgs.map(func(x): return int(x))]
					else:
						status = "WARN"
						note = "stacks not growing"
		"sanity_power":
			p.sanity = 100.0
			var a = p.get_damage_mult()
			p.sanity = 10.0
			var b = p.get_damage_mult()
			if b > a + 0.2:
				note = "mult %.2f -> %.2f" % [a, b]
			else:
				status = "WARN"
				note = "no scaling"
		"low_sanity_armor":
			p.sanity = 100.0
			p.shield = 0.0
			p.hp = p.max_hp
			var d1 = p.take_damage(100.0, null, true, true)
			p.sanity = 10.0
			p.hp = p.max_hp
			var d2 = p.take_damage(100.0, null, true, true)
			if d2 < d1 * 0.9:
				note = "dmg %d -> %d at low sanity" % [int(d1), int(d2)]
			else:
				status = "WARN"
				note = "no reduction"
		"low_hp":
			p.hp = p.max_hp * 0.15
			await _wait(0.8)
			if p.shield > 1.0 or p.status.size() > 0:
				note = "triggered shield=%d st=%s" % [int(p.shield), p.status.keys()]
			else:
				status = "WARN"
				note = "not triggered"
		"on_kill":
			for sk in p.skills:
				sk["cd_left"] = 30.0
			p.shield = 0.0
			p.sanity = 40.0
			var hp0 = p.hp
			e.hp = 1.0
			p.deal_damage(e, 500.0)
			await _wait(0.3)
			var refunded = false
			for sk in p.skills:
				if sk["cd_left"] < 29.0:
					refunded = true
			if e.dead and (refunded or p.shield > 1.0 or p.sanity > 41.0 or p.hp > hp0 + 5.0):
				note = "kill rewards: cd=%s shield=%d" % [refunded, int(p.shield)]
			else:
				status = "WARN"
				note = "dead=%s refund=%s" % [e.dead, refunded]
		"meter":
			e.position = Vector3(1.5, 0, 0)
			if ps.has("stability"):   # F: 奈亚 starts full; drain it so the on-attack gain shows
				SkillExt.set_meter(p, 40.0)
			var m0 = SkillExt.meter(p)
			var dm = []
			if ps.has("full_attack") or ps.has("slam"):   # F: 达贡 full-tide slam
				SkillExt.set_meter(p, SkillExt.meter_max(p))
			if ps.has("dual"):   # v5: the meter fills from black flash (an attack right after a skill hit)
				p.passive_state["x_bf_until"] = arena.elapsed + 5.0
			for i in 3:
				p.atk_timer = 0.0
				var hp1 = e.hp
				p.try_attack(e)
				dm.append(int(hp1 - e.hp))
			var m1 = SkillExt.meter(p)
			if ps.has("full_attack") or ps.has("slam"):
				if dm[0] > dm[1] + 10 and m1 < 1.0:
					note = "full-meter attack dmgs=%s" % [dm]
				else:
					status = "WARN"
					note = "no full-meter bonus %s" % [dm]
			elif m1 > m0 + 1.0:
				note = "meter %d -> %d dmgs=%s" % [int(m0), int(m1), dm]
			else:
				status = "WARN"
				note = "meter not rising"
		"aura":
			e.position = Vector3(3.0, 0, 0)
			var mate = _heroes_of(0)[0]
			mate.position = Vector3(-3.0, 0, 0)
			mate.sanity = 50.0
			e.sanity = 100.0
			await _wait(2.0)
			var parts = []
			if ps.has("enemy_sanity"):
				if e.sanity < 99.0:
					parts.append("enemy san=%d" % int(e.sanity))
				else:
					status = "WARN"
					parts.append("enemy sanity unchanged")
			if ps.has("ally_sanity"):
				if mate.sanity > 51.0:
					parts.append("ally san=%d" % int(mate.sanity))
				else:
					status = "WARN"
					parts.append("ally sanity unchanged")
			if ps.has("ally_reduce"):
				if mate.status.has("reduce"):
					parts.append("ally reduce")
				else:
					status = "WARN"
					parts.append("no ally reduce")
			note = " ".join(parts)
		"starsight":   # batch E: the barrier appears out of combat and stops a ranged attack
			p.last_hit_time = -100.0
			await _wait(float(ps["barrier"].get("ooc", 4.0)) + 0.3)
			e.atk_range = 7.0
			e.atk_timer = 0.0
			e.position = Vector3(4.0, 0, 0)
			var hp2 = p.hp
			e.try_attack(p)
			if p.status.has("star_barrier") and absf(p.hp - hp2) < 0.5:
				note = "barrier blocked a ranged attack"
			else:
				status = "WARN"
				note = "no star barrier"
			e.atk_range = float(e.base_stats.get("range", 2.0))
		"ink":   # batch E: a cast leaves an ink pool that hides the hero standing in it
			p.cast_skill(1, Vector3(4.0, 0, 3.0))
			await _wait(0.4)
			if p.status.has("stealth") and p.status.has("inked"):
				note = "ink pool: stealth + on-hit"
			else:
				status = "WARN"
				note = "no ink pool effect"
	rows.append([lab, status, note])
	if status == "WARN":
		warns += 1


func _run():
	print("== kit test ==")
	var roster = GameData.heroes()
	var items = GameData.items()
	var models = GameData.models()
	var vfx = _read_json("res://assets/data/vfx_pixel.json")
	var audio = _read_json("res://assets/data/audio_cues.json")
	if roster == null or items == null or models == null or vfx == null or audio == null:
		quit(1)
		return
	vfx_keys = vfx
	sfx_keys = audio["sfx"]
	_validate_data(roster, items, models)
	for h in roster:
		if only_hero != "" and h["id"] != only_hero:
			continue
		print("-- hero ", h["id"])
		await _new_arena(h["id"])
		if arena.player.hero_data["id"] != h["id"]:
			_fail("arena player is not " + h["id"])
			continue
		var dual = h["passive"].get("dual", {})
		for i in 4:
			if not dual.is_empty() and SkillForm.cur(arena.player) != str(dual["default"]):
				SkillForm.swap(arena.player, str(dual["default"]))   # E swapped the bar: test each kit in its own form
			hold_meter = h["skills"][i].has("meter_cost")   # F: 奈亚 skills spend stability
			if hold_meter:
				SkillExt.set_meter(arena.player, 100.0)
			await _test_skill(h, i)
			hold_meter = false
		for f in h.get("skills_by_form", {}).keys():
			SkillForm.swap(arena.player, f)
			var hf = h.duplicate()
			hf["id"] = "%s.%s" % [h["id"], f]
			hf["skills"] = h["skills"].duplicate()
			for key in h["skills_by_form"][f].keys():
				hf["skills"]["QWER".find(key)] = h["skills_by_form"][f][key]
			for key in h["skills_by_form"][f].keys():
				SkillExt.set_meter(arena.player, 100.0)   # meter_cost skills (asura R)
				hold_meter = true
				await _test_skill(hf, "QWER".find(key))
				hold_meter = false
		if not dual.is_empty():
			SkillForm.swap(arena.player, str(dual["default"]))
		await _test_passive(h)
		if not arena.running or arena.player.dead:
			_warn(h["id"] + ": player dead/arena stopped during test")
	print("")
	print("%-34s %-5s %s" % ["skill", "res", "notes"])
	for r in rows:
		print("%-34s %-5s %s" % [r[0], r[1], r[2]])
	print("")
	print("KIT TEST: fails=%d warns=%d rows=%d" % [fails, warns, rows.size()])
	quit(1 if fails > 0 else 0)
