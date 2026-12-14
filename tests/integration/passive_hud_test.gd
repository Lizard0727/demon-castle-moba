extends SceneTree
## Passive HUD: every stateful passive has a data `hud` block, PassiveInfo reads meter / stacks / cooldown / state,
## the HUD slot + tooltip + world meter exist, and the online net state round-trips the extra passive fields.
## Run:  timeout 120 $G --headless --path . --script res://tests/integration/passive_hud_test.gd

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


func _run() -> void:
	# --- data audit
	var stateful := []
	for h in GameData.heroes():
		var ps = h.get("passive", null)
		_check(ps != null, "%s has a passive" % h["id"])
		if ps == null:
			continue
		var hud = ps.get("hud", null)
		_check(hud is Dictionary and str(hud.get("kind", "")) in PassiveInfo.KINDS, "%s passive has a valid hud kind" % h["id"])
		if PassiveInfo.is_stateful(ps):
			stateful.append(h["id"])
			_check(hud is Dictionary and hud.get("kind", "passive") != "passive", "%s stateful passive (%s) has a non-badge hud entry" % [h["id"], ps["type"]])
			_check(str(hud.get("label", "")) != "", "%s hud has a label" % h["id"])
	_check(stateful.has("tindalos") and stateful.has("hastur") and stateful.has("harold"), "audit covers tindalos / hastur / harold")
	print("stateful passives: ", stateful)
	# --- reading state
	for hid in ["tindalos", "hastur", "harold", "viola", "lila", "thorne", "aldric", "jin", "sikong_yao", "moyuan"]:
		var arena = load("res://src/gameplay/arena.gd").new()
		root.add_child(arena)
		arena.start(hid)
		var p = arena.player
		var i0 = PassiveInfo.read(p)
		_check(i0["has"] and i0["name"] != "", "%s: passive info readable" % hid)
		match hid:
			"tindalos":
				SkillExt.set_meter(p, 62.0)
				var i = PassiveInfo.read(p)
				_check(i["kind"] == "meter" and int(i["value"]) == 62 and i["active"] and i["form"] == "盲目痴愚", "tindalos meter 62 -> blind form active (%s)" % i["text"])
				SkillExt.set_meter(p, 20.0)
				i = PassiveInfo.read(p)
				_check(not i["active"] and i["form"] == "清醒", "tindalos meter 20 -> lucid form")
			"jin":   # v5 dual form: the slot shows 业火 + the current form (少年 / 修罗)
				var j0 = PassiveInfo.read(p)
				SkillForm.swap(p, "asura")
				SkillExt.set_meter(p, 60.0)
				var j1 = PassiveInfo.read(p)
				_check(j0["form"] == "少年" and not j0["active"] and j1["form"] == "修罗" and j1["active"] and int(j1["value"]) == 60,
					"jin form indicator 少年 -> 修罗 (%s)" % j1["text"])
			"hastur":
				SkillExt.set_meter(p, 100.0)
				var i2 = PassiveInfo.read(p)
				_check(i2["active"] and int(i2["max"]) == 100, "hastur full frenzy lights up")
				_check(i2["key_wait"] >= -1.0, "hastur reports passive key wait")
				# disguise (千面剧场): slot reads "拟态中" + impersonated hero, key hint toggles to 解除
				var foe = null
				for h in arena.heroes:
					if h.team != p.team:
						foe = h
						break
				p.add_status("disguise", 15.0, {"as": foe.slot})
				p.passive_state["x_dg_on"] = true
				var i7 = PassiveInfo.read(p)
				_check(i7["form"] == "拟态中" and i7["disguise"].get("as_name", "") == str(foe.hero_data["name"]) and float(i7["disguise"]["left"]) > 14.0,
					"hastur disguised: slot shows 拟态中 as %s (%s)" % [foe.hero_data["name"], i7["text"]])
				_check(str(i7.get("key_hint", "")).ends_with("解除"), "hastur key hint toggles to 解除 (%s)" % i7.get("key_hint", ""))
				_check(DisguiseView.marker_visible(p), "own hero shows the 拟态 marker to its own side")
				arena.player_team = 1 - p.team
				_check(not DisguiseView.marker_visible(p) and SkillExt.look_hero(p) == foe, "enemy side: no marker, sees the fake look")
				arena.player_team = p.team
				_check(SkillExt.activate_passive(p) and not p.has_status("disguise") and str(p.passive_state.get("x_dg_why", "")) == "manual", "T again drops the disguise (toggle)")
				p.passive_state["x_dg_cd"] = 0.0
				p.last_hit_time = -100.0
				p.passive_state["x_combat_t"] = -100.0
				_check(str(PassiveInfo.read(p).get("key_hint", "")).contains("拟态"), "hastur key hint back to 拟态")
			"harold":
				p.passive_state["stacks"] = 3
				var i3 = PassiveInfo.read(p)
				_check(i3["kind"] == "stacks" and int(i3["value"]) == 3, "harold stacks read")
			"viola":
				p.passive_state["cd"] = 12.0
				var i4 = PassiveInfo.read(p)
				_check(i4["kind"] == "cooldown" and not i4["ready"] and i4["cd_left"] == 12.0, "viola cooldown read")
			"lila":
				p.passive_state["n"] = 2
				var i5 = PassiveInfo.read(p)
				_check(i5["kind"] == "stacks" and int(i5["value"]) == 2, "lila nth-attack counter read")
			"thorne":
				p.sanity = 5.0
				_check(PassiveInfo.read(p)["active"], "thorne low-sanity armor state active at low sanity")
				p.sanity = 100.0
				_check(not PassiveInfo.read(p)["active"], "thorne state off at full sanity")
			"aldric":
				var i6 = PassiveInfo.read(p)
				_check(i6["kind"] == "passive" and i6["text"] == "被动", "aldric always-on passive badge")
			"sikong_yao":   # batch E: 星轨屏障 state (charging -> up with block count)
				p.passive_state["x_combat_t"] = arena.elapsed
				p.last_hit_time = arena.elapsed
				var s0 = PassiveInfo.read(p)
				p.add_status("star_barrier", 999.0, {"blocks": 4})
				var s1 = PassiveInfo.read(p)
				_check(s0["kind"] == "ext" and s0["text"].contains("蓄能") and s1["active"] and s1["text"].contains("可挡4"), "sikong barrier read (%s / %s)" % [s0["text"], s1["text"]])
			"moyuan":   # batch E: 墨魂 pips + 刑天 ready
				p.passive_state["x_souls"] = 3
				var m1 = PassiveInfo.read(p)
				_check(int(m1["value"]) == 3 and m1.get("pips", false) and m1["text"].contains("刑天"), "moyuan souls 3/3 -> 刑天可唤 (%s)" % m1["text"])
		# --- HUD widget
		if hid in ["tindalos", "aldric", "hastur", "sikong_yao"]:
			var hud = load("res://src/ui/hud.gd").new()
			root.add_child(hud)
			hud.setup(arena)
			for f in 3:
				await process_frame
			_check(hud._passive != null and hud._passive.visible, "%s: HUD passive slot visible" % hid)
			_check(hud._passive.tip_text().contains(str(p.hero_data["passive"]["name"])), "%s: tooltip has passive name" % hid)
			_check((hud._passive.world != null) == (hid != "aldric"), "%s: world meter only for stateful passives" % hid)
			if hid == "sikong_yao":   # batch E: fusion E slot sealed, then lit (glow) after Q + W
				p.skills[2]["level"] = 1
				await process_frame
				var sealed = hud._slots[2].locked
				var el0 = arena.elapsed
				p.passive_state["x_cast_Q"] = el0
				p.passive_state["x_cast_W"] = el0
				p.skills[2]["x_lit"] = el0 + 3.0
				await process_frame
				_check(sealed and not hud._slots[2].locked and hud._slots[2].glow > 0.5, "sikong E slot sealed -> lit after Q+W (glow %.2f)" % hud._slots[2].glow)
			if hid == "tindalos":
				SkillExt.set_meter(p, 80.0)
				await process_frame
				await process_frame
				_check(hud._passive.world._label.text.contains("80"), "world meter label shows 80")
			if hid == "hastur":
				var foe2 = null
				for h in arena.heroes:
					if h.team != p.team:
						foe2 = h
						break
				p.add_status("disguise", 15.0, {"as": foe2.slot})
				p.passive_state["x_dg_on"] = true
				await process_frame
				await process_frame
				_check(hud._passive.last_toast.contains(str(foe2.hero_data["name"])) and hud._notice_label.text == hud._passive.last_toast, "toast on entering the disguise (%s)" % hud._passive.last_toast)
				var gave = {"heal": 100.0}
				SkillExt.absorb(p, gave, 1.0, foe2)
				await process_frame
				await process_frame
				_check(hud._passive.last_toast.contains("识破"), "forced reveal (buff theft) toasts 拟态被识破 (%s)" % hud._passive.last_toast)
			hud.queue_free()
		# --- net round trip
		if hid in ["harold", "viola", "hastur"]:
			p.passive_state["stacks"] = 4
			p.passive_state["cd"] = 7.0
			var d = SkillExt.net_state(p)
			var wire = JSON.parse_string(JSON.stringify(d))
			var arena2 = load("res://src/gameplay/arena.gd").new()
			root.add_child(arena2)
			arena2.start(hid)
			SkillExt.apply_net(arena2.player, wire)
			_check(int(arena2.player.passive_state.get("stacks", 0)) == 4 and absf(float(arena2.player.passive_state.get("cd", 0.0)) - 7.0) < 0.6, "%s: stacks / cd replicate through net_state" % hid)
			if hid == "hastur":
				_check(wire.has("pw") or p.status.has("disguise"), "hastur net state carries the passive key wait")
			arena2.queue_free()
		arena.queue_free()
		await process_frame
	print("passive_hud_test: %d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)
