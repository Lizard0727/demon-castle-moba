class_name PassiveInfo
extends RefCounted
## Data-driven read-out of a hero's passive for the HUD (see HudPassive) and the world meter (PassiveMeter3D).
## Hero data may carry `passive.hud = {kind: meter|stacks|cooldown|state|passive, max?, color?, label?, when?}`;
## heroes without it fall back to `default_hud()` by passive type. Works on host and on online clients (reads only
## replicated state: passive_state, statuses, sanity, hp; see SkillExt.net_state).
##   meter    - bar 0..max (passive_state.x_meter)           stacks   - n / max pips (stacks, or the n-th attack counter)
##   cooldown - ready / seconds left (low_hp trigger cd)     state    - lit while a condition holds (when: "low_sanity")
##   passive  - always-on, shows a plain "被动" badge

const STATEFUL_TYPES := ["meter", "stacks", "nth_attack", "low_hp", "low_sanity_armor", "starsight", "ink"]
const KINDS := ["meter", "stacks", "cooldown", "state", "passive", "ext"]   # ext: SkillExtE.hud_read (星轨屏障 / 墨魂)


## True when a passive of this data has changing state worth showing (needs a `hud` entry in the data).
static func is_stateful(ps: Dictionary) -> bool:
	return str(ps.get("type", "")) in STATEFUL_TYPES


## Fallback `hud` block by passive type (used when the data has none).
static func default_hud(ps: Dictionary) -> Dictionary:
	match str(ps.get("type", "")):
		"meter":
			var m = ps.get("meter", {})
			return {"kind": "meter", "max": float(m.get("max", 100.0)), "color": str(m.get("color", "#c8a0ff")), "label": str(m.get("label", "能量"))}
		"stacks":
			return {"kind": "stacks", "max": int(ps.get("max", 5)), "color": "#ffb060", "label": "层数"}
		"nth_attack":
			return {"kind": "stacks", "max": int(ps.get("n", 3)), "color": "#ffd070", "label": "普攻"}
		"low_hp":
			return {"kind": "cooldown", "color": "#ff7070", "label": "冷却"}
		"low_sanity_armor":
			return {"kind": "state", "when": "low_sanity", "color": "#8fd0ff", "label": "护甲"}
	return {"kind": "passive", "color": "#c8c8d8", "label": "被动"}


## Resolved hud block: data overrides the type default.
static func spec(ps: Dictionary) -> Dictionary:
	var d = default_hud(ps)
	var h = ps.get("hud", {})
	for k in h.keys():
		d[k] = h[k]
	if str(d["kind"]) == "stacks" and not h.has("max"):
		d["max"] = int(default_hud(ps).get("max", 3))
	return d


## Current state of unit `u`'s passive as plain values:
## {has, name, desc, kind, label, color, value, max, ratio, text, ready, active, form, cd_left, cd_total, key_wait}
## + for passives with an active key: key_hint ("T 拟态" / "T 解除"), and while disguised `disguise` = DisguiseView.info().
static func read(u) -> Dictionary:
	var ps = u.hero_data.get("passive", null) if u != null else null
	if ps == null:
		return {"has": false}
	var sp = spec(ps)
	var st = u.passive_state
	var out = {"has": true, "name": str(ps.get("name", "被动")), "desc": str(ps.get("desc", "")), "kind": str(sp["kind"]),
		"label": str(sp.get("label", "")), "color": Color.html(str(sp.get("color", "#c8c8d8"))), "value": 0.0, "max": 0.0, "ratio": 0.0,
		"text": "", "ready": true, "active": false, "form": "", "cd_left": 0.0, "cd_total": 0.0, "key_wait": -1.0}
	match str(sp["kind"]):
		"meter":
			var m = SkillExt.meter(u)
			var mx = float(sp.get("max", SkillExt.meter_max(u)))
			out["value"] = m
			out["max"] = mx
			out["ratio"] = clampf(m / maxf(mx, 1.0), 0.0, 1.0)
			var f = SkillExt.form(u)
			out["form"] = str(f.get("name", ""))
			out["active"] = (not f.is_empty() and float(f.get("at", 0.0)) > 0.0) or ((ps.has("full_attack") or ps.has("slam")) and m >= mx - 0.01)
			out["text"] = "%s %d/%d" % [out["label"], int(m), int(mx)]
			if out["form"] != "":
				out["text"] += " · " + out["form"]
			var w = SkillExt.passive_wait(u)
			out["key_wait"] = w
			var key = Settings.key_name("passive_skill")
			var verb = str(SkillExt.active_cfg(u).get("verb", "拟态"))   # F: 达贡 "印记"
			if u.status.has("disguise"):
				var dg = DisguiseView.info(u)
				out["active"] = true
				out["form"] = "拟态中"
				out["disguise"] = dg
				out["key_hint"] = "%s 解除" % key
				out["text"] = "%s %d/%d · 拟态中" % [out["label"], int(m), int(mx)]
			elif w == 0.0:
				out["key_hint"] = "%s %s" % [key, verb]
				out["text"] += " · [%s]%s" % [key, verb]
			elif w > 0.0:
				out["key_hint"] = "%s %s %ds" % [key, verb, int(ceil(w))]
		"stacks":
			var n = int(st.get("stacks", 0)) if str(ps.get("type", "")) == "stacks" else int(st.get("n", 0))
			var mx2 = int(sp.get("max", 3))
			out["value"] = float(n)
			out["max"] = float(mx2)
			out["ratio"] = clampf(float(n) / float(maxi(mx2, 1)), 0.0, 1.0)
			out["active"] = n >= mx2 and mx2 > 0 or (str(ps.get("type", "")) == "nth_attack" and n >= mx2 - 1)
			out["text"] = "%s %d/%d" % [out["label"], n, mx2]
		"cooldown":
			var tot = float(ps.get("cd", 10.0))
			var cl = float(st.get("cd", 0.0))
			out["cd_total"] = tot
			out["cd_left"] = cl
			out["ready"] = cl <= 0.0
			out["ratio"] = 1.0 - clampf(cl / maxf(tot, 0.1), 0.0, 1.0)
			out["active"] = cl <= 0.0
			out["text"] = "就绪" if cl <= 0.0 else "冷却 %ds" % int(ceil(cl))
		"state":
			var on = false
			if str(sp.get("when", "")) == "low_sanity":
				on = u.sanity < float(u.arena.balance["sanity"]["low_threshold"])
			out["active"] = on
			out["ratio"] = 1.0 if on else 0.0
			out["text"] = "%s 生效中" % out["label"] if on else "%s 待命" % out["label"]
		"ext":
			SkillExtE.hud_read(u, sp, out)   # batch E: star barrier state / 墨魂 stacks + ink pool
		_:
			out["text"] = "被动"
			out["ratio"] = 1.0
	return out
