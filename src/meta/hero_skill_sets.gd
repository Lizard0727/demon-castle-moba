class_name HeroSkillSets
extends RefCounted
## Data-driven skill sets of a hero for the hero screen (docs/hero-screen.md). No hero ids: everything is derived from the roster
## fields `skills`, `skills_by_form` + `passive.dual` (dual form kits), skill `evolve` (enhanced skill) and skill `unlock` (fusion skill).
##
## sets(hero) -> [{id, label, note, switch: entry | {}, skills: [entry], passive: entry}]; the first set is the regular kit.
## entry = {key, icon_key, name, desc, cd, cost, tags: [String], accent: bool, sealed: bool}.


static func _entry(sk: Dictionary, hero_id: String, tags: Array = [], accent: bool = false) -> Dictionary:
	var key = str(sk.get("key", "Q"))
	var icon = str(sk.get("icon", key))
	var t: Array = tags.duplicate()
	if sk.has("recast"):
		t.append("可二段（%.1f 秒内再次施放）" % float((sk["recast"] as Dictionary).get("window", 0.0)))
	if sk.has("innate"):
		t.append("1 级即可使用")
	var cost = ""
	if sk.has("sanity_cost"):
		cost = "理智 %d" % int(sk["sanity_cost"])
	elif sk.has("meter_cost"):
		cost = "资源 %d" % int(sk["meter_cost"])
	return {"key": key, "icon_key": icon, "name": str(sk.get("name", "")), "desc": MetaData.skill_desc(sk),
		"cd": int(sk.get("cd", 0)), "cost": cost, "tags": t, "accent": accent, "sealed": false, "hero": hero_id}


static func _is_switch(sk: Dictionary) -> bool:
	var f = sk.get("self_fx", null)
	return f is Dictionary and bool((f as Dictionary).get("form_swap", false))


static func _unlock_text(sk: Dictionary) -> String:
	var u: Dictionary = sk.get("unlock", {})
	var keys = []
	for k in u.get("after", []):
		keys.append(str(k))
	return "解锁条件：%.0f 秒内先后释放 %s；解锁后仅亮起 %.0f 秒" % [float(u.get("within", 0.0)), "、".join(keys), float(u.get("lit", 0.0))]


static func _evolve_text(sk: Dictionary, passive: Dictionary) -> String:
	var e: Dictionary = sk.get("evolve", {})
	var res = str((passive.get("hud", {}) as Dictionary).get("label", "层数"))
	return "强化条件：%s 达到 %d 层时，%s [%s] 进化" % [res, int(e.get("souls", 0)), str(sk.get("name", "")), str(sk.get("key", ""))]


## The passive as an entry (key "P"); extra phase lines (e.g. 清醒 / 盲目痴愚) become tags.
static func passive_entry(h: Dictionary) -> Dictionary:
	var p = h.get("passive", null)
	if not (p is Dictionary) or (p as Dictionary).is_empty():
		return {}
	var tags: Array = []
	var forms = (p as Dictionary).get("forms", null)
	if forms is Array:
		for f in forms:
			tags.append("%s（%d+）" % [str(f.get("name", "")), int(f.get("at", 0))])
	var dual: Dictionary = (p as Dictionary).get("dual", {})
	for fid in dual.get("forms", {}).keys():
		tags.append("形态：" + str(dual["forms"][fid].get("name", fid)))
	return {"key": "P", "icon_key": "P", "name": str(p.get("name", "被动")), "desc": str(p.get("desc", "")), "cd": 0, "cost": "",
		"tags": tags, "accent": false, "sealed": false, "hero": str(h.get("id", ""))}


static func sets(h: Dictionary) -> Array:
	var out: Array = []
	var id = str(h.get("id", ""))
	var skills: Array = h.get("skills", [])
	var passive: Dictionary = h.get("passive", {}) if h.get("passive", null) is Dictionary else {}
	var pe = passive_entry(h)
	var by_form: Dictionary = h.get("skills_by_form", {})
	var dual: Dictionary = passive.get("dual", {})
	var plain: Array = []   # regular kit without unlock-gated skills
	var switch_sk: Dictionary = {}
	for sk in skills:
		if _is_switch(sk):
			switch_sk = sk
		elif not sk.has("unlock"):
			plain.append(sk)
	if not by_form.is_empty() and not dual.is_empty():
		var fids: Array = (dual.get("forms", {}) as Dictionary).keys()
		var def = str(dual.get("default", ""))
		fids.sort_custom(func(a, b): return int(str(a) != def) < int(str(b) != def))   # default form first
		var n = 0
		for fid in fids:
			var over: Dictionary = by_form.get(fid, {})
			var list: Array = []
			for sk in plain:
				var k = str(sk.get("key", ""))
				list.append(_entry(over[k] if over.has(k) else sk, id))
			var cn = ["一", "二", "三", "四"][mini(n, 3)]
			var nm = str((dual["forms"][fid] as Dictionary).get("name", fid))
			var sw: Dictionary = {}
			if not switch_sk.is_empty():
				sw = _entry(switch_sk, id, ["形态切换键"])
			out.append({"id": "form_" + str(fid), "label": "形态%s·%s" % [cn, nm], "note": "当前页：%s形态技能组（按 %s 切换形态，两套技能冷却各自独立）" % [nm, str(switch_sk.get("key", ""))] if not switch_sk.is_empty() else "%s形态技能组" % nm,
				"switch": sw, "skills": list, "passive": pe, "form": str(fid)})
			n += 1
		return out
	var base: Array = []
	for sk in plain:
		base.append(_entry(sk, id))
	var unlock_skills: Array = []
	var evolved: Array = []
	for sk in skills:
		if sk.has("unlock"):
			unlock_skills.append(sk)
		if sk.has("evolve"):
			evolved.append(sk)
	var note = "常规技能组"
	if not unlock_skills.is_empty():
		note += "；另有 %d 个需条件解锁的技能，见「解锁技」页" % unlock_skills.size()
	if not evolved.is_empty():
		note += "；满足条件后部分技能进化，见「强化」页"
	out.append({"id": "regular", "label": "常规", "note": note, "switch": {}, "skills": base, "passive": pe})
	if not evolved.is_empty():
		var l: Array = []
		for sk in evolved:
			var ev: Dictionary = (sk["evolve"] as Dictionary).get("skill", {}).duplicate(true)
			ev["key"] = str(sk.get("key", "Q"))
			var e = _entry(ev, id, [_evolve_text(sk, passive)], true)
			if MetaUI.skill_icon(id, e["key"] + "2") != null:
				e["icon_key"] = e["key"] + "2"
			l.append(e)
		out.append({"id": "enhanced", "label": "强化", "note": "强化后的技能（替换对应按键的常规技能）", "switch": {}, "skills": l, "passive": pe})
	if not unlock_skills.is_empty():
		var l2: Array = []
		for sk in unlock_skills:
			var e2 = _entry(sk, id, [_unlock_text(sk)], true)
			e2["sealed"] = true
			l2.append(e2)
		out.append({"id": "unlock", "label": "解锁技", "note": "平时处于封印状态，满足条件后限时开放", "switch": {}, "skills": l2, "passive": pe})
	return out


## Number of entries (passive + skills + switch) a set shows.
static func entry_count(s: Dictionary) -> int:
	return (s["skills"] as Array).size() + (0 if (s["passive"] as Dictionary).is_empty() else 1) + (0 if (s["switch"] as Dictionary).is_empty() else 1)
