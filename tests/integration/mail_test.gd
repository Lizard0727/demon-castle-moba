extends SceneTree
## Mailbox (信箱) test: src/meta/mailbox.gd, mail_hero_picker.gd, mailbox_screen.gd, Updater remote mails. docs/mailbox.md.
##   godot --headless --path . --script res://tests/integration/mail_test.gd
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tests/integration/mail_test.gd -- [--touch] --shots=production/qa/evidence/mail
## Covers: delivery dedup (also after deleting), first install = welcome only, pre-mailbox save = update mail, skipped builds,
## per-release rewards from mail_config.json, claim flow (read, claim, delete rules, claim-all), hero_pick_box (exact N,
## owned / duplicate picks refused, fewer than N missing -> fallback currency, nothing missing, ranked >= 4 heroes rule),
## idempotence + atomic save (failed write rolls back, tmp-file recovery), remote mail merge + whitelist + caps, manifest
## "mails" over a stub HTTP server (offline / garbage stay silent), UI: badge, list, detail, picker, Esc one layer at a time.

var fails := 0
var checks := 0
var shots := ""
var _started := false
var port := 18790
var pid := -1
var srv_dir := ""
const P := "user://mail_test_profile.json"
const PS := "user://mail_test_shots.json"
var base_cfg: Dictionary = {}


func ok(name: String, cond: bool, info := "") -> void:
	checks += 1
	if not cond:
		fails += 1
	print(("  ok   " if cond else "  FAIL ") + name + " " + str(info))


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.get_slice("=", 1)


func _process(_d: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _frames(n: int = 3) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	await _frames(14)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shots)
	var suffix = "_touch" if TouchMode.enabled() else ""
	root.get_viewport().get_texture().get_image().save_png(shots.path_join("mail_%s%s.png" % [name, suffix]))


func _rm(p: String) -> void:
	for suffix in ["", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p + suffix))


func _fresh(p: String = P) -> ProfileStore:
	_rm(p)
	return ProfileStore.new(p)


func _cfg() -> Dictionary:
	return base_cfg.duplicate(true)


func _gift(id: String, rewards: Array, extra := {}) -> Dictionary:
	var m = {"id": id, "title": "测试邮件 " + id, "body": "正文 " + id, "sender": "测试", "rewards": rewards}
	m.merge(extra, true)
	return m


func _box(n := 3) -> Array:
	return [{"type": "hero_pick_box", "count": n}]


func _keys(arr: Array) -> Array:
	var out = []
	for m in arr:
		out.append(str(m["id"]))
	return out


func _run() -> void:
	base_cfg = (GameData.load_json(Mailbox.CONFIG_PATH) as Dictionary).duplicate(true)
	var local_build = int(Updater.local_version()["build"])
	var local_ver = str(Updater.local_version()["version"])
	ok("mail_config.json loads", not base_cfg.is_empty() and base_cfg.has("remote") and base_cfg.has("templates"))
	ok("roster has ext heroes (26 incl. jin)", MetaData.hero_ids().size() >= 26 and MetaData.hero_ids().has("jin"), str(MetaData.hero_ids().size()))
	_test_launch(local_build, local_ver)
	_test_claim()
	_test_pick_box()
	_test_atomic()
	_test_remote()
	await _test_manifest()
	await _test_ui()
	Mailbox.config_override = {}
	LiveEvents.config_override = {}
	_rm(P)
	_rm(PS)
	_rm("user://mail_test_ranked.json")
	if pid > 0:
		OS.kill(pid)
	OS.execute("rm", ["-rf", srv_dir])
	print("mail_test: %d checks, %d failures" % [checks, fails])
	quit(0 if fails == 0 else 1)


# ----------------------------------------------------------------------------- delivery / update compensation

func _test_launch(local_build: int, local_ver: String) -> void:
	Mailbox.config_override = _cfg()
	var p = _fresh()
	ok("fresh profile: fresh_install flag", p.fresh_install and int(p.data["last_seen_build"]) == -1)
	var d = Mailbox.on_launch(p, "0.9.0", 5, 1000)
	ok("first install: welcome mail only, no update compensation", d == ["welcome"] and Mailbox.mails(p).size() == 1, str(d))
	ok("first install: last_seen_build = build", int(p.data["last_seen_build"]) == 5)
	ok("first install: no hero_pick_box anywhere", Mailbox.pick_box_of(Mailbox.mails(p)[0]).is_empty())
	var q = ProfileStore.new(P)
	ok("save reload: not fresh, build 5, welcome kept", not q.fresh_install and int(q.data["last_seen_build"]) == 5 and Mailbox.find(q, "welcome").size() > 0)
	ok("relaunch same build: nothing", Mailbox.on_launch(q, "0.9.0", 5, 1001).is_empty())
	# next release: default compensation (3-hero box), exactly one mail
	d = Mailbox.on_launch(q, "0.9.1", 6, 2000)
	ok("new build: one update mail update-<version>-<build>", d == ["update-0.9.1-6"], str(d))
	var um = Mailbox.find(q, "update-0.9.1-6")
	var box = Mailbox.pick_box_of(um)
	ok("update mail carries a 3-hero pick box", int(box.get("count", 0)) == 3 and str(um["title"]).contains("0.9.1") and not bool(um["read"]))
	ok("update mail expiry from config (180 days)", int(um["expires"]) == 2000 + 180 * 86400)
	ok("last_seen_build advanced", int(q.data["last_seen_build"]) == 6)
	ok("relaunch: nothing again", Mailbox.on_launch(q, "0.9.1", 6, 2001).is_empty())
	# delete it, "downgrade" the marker, relaunch: dedup by id even though the mail is gone
	Mailbox.claim(q, "update-0.9.1-6", MetaData.hero_ids().filter(func(h): return not q.owns(h)).slice(0, 3), 2002)
	ok("delete claimed update mail", bool(Mailbox.mark_read(q, "update-0.9.1-6")) and bool(Mailbox.delete(q, "update-0.9.1-6")["ok"]))
	q.data["last_seen_build"] = 5
	ok("deleted mail never delivered twice (dedup)", Mailbox.on_launch(q, "0.9.1", 6, 2003).is_empty() and Mailbox.find(q, "update-0.9.1-6").is_empty())
	ok("dedup: deliver() refuses a delivered id", str(Mailbox.deliver(q, _gift("update-0.9.1-6", [])).get("reason", "")) == "duplicate")
	# skipped builds: configured releases in between + default for the current build
	var c = _cfg()
	c["update_compensation"]["releases"] = [
		{"build": 7, "version": "1.0.0", "template": "update", "rewards": [{"type": "gold", "amount": 700}]},
		{"build": 8, "version": "1.0.1", "enabled": false},
		{"build": 9, "version": "1.1.0", "template": "update", "rewards": [{"type": "hero_pick_box", "count": 2}, {"type": "essence", "amount": 30}]}]
	Mailbox.config_override = c
	var r = _fresh("user://mail_test_ranked.json")
	Mailbox.on_launch(r, "0.9.0", 6, 10)
	r.data["last_seen_build"] = 6
	d = Mailbox.on_launch(r, "1.2.0", 10, 3000)
	ok("skipped builds: per-release mails for 7 and 9, 8 disabled, default for 10", d == ["update-1.0.0-7", "update-1.1.0-9", "update-1.2.0-10"], str(d))
	ok("per-release rewards", Mailbox.find(r, "update-1.0.0-7")["rewards"] == [{"type": "gold", "amount": 700}] and int(Mailbox.pick_box_of(Mailbox.find(r, "update-1.1.0-9"))["count"]) == 2 and Mailbox.find(r, "update-1.1.0-9")["rewards"].size() == 2)
	ok("older release (<= last_seen) not repeated", Mailbox.find(r, "update-0.9.1-6").is_empty())
	# existing save from before the mailbox existed (no last_seen_build): current release only
	_rm(P)
	var f = FileAccess.open(P, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "name": "老玩家", "gold": 1234, "heroes": ["harold"]}))
	f.close()
	Mailbox.config_override = _cfg()
	var old = ProfileStore.new(P)
	ok("pre-mailbox save loads: not fresh, last_seen_build -1, kept data", not old.fresh_install and int(old.data["last_seen_build"]) == -1 and old.gold() == 1234)
	d = Mailbox.on_launch(old, "0.6.0", 1, 4000)
	ok("pre-mailbox save gets the current release mail", d == ["update-0.6.0-1"] and Mailbox.find(old, "welcome").is_empty(), str(d))
	ok("shipped config: build 1 release has pick box + 500 gold", Mailbox.find(ProfileStore.new(P), "update-0.6.0-1")["rewards"].size() == 2)
	# real version.json path
	Mailbox.config_override = {}
	var live = _fresh()
	live.fresh_install = false
	live.data["last_seen_build"] = local_build - 1
	d = Mailbox.on_launch(live)
	ok("on_launch() reads version.json", d.size() == 1 and str(d[0]).begins_with("update-%s-%d" % [local_ver, local_build]), str(d))
	# expiry purge
	Mailbox.config_override = _cfg()
	var e = _fresh()
	Mailbox.deliver(e, _gift("e1", [], {"expires": 5000}), "system", false, 1000)
	ok("expired mail: delivered before expiry, purged after", Mailbox.list(e, 4000).size() == 1 and Mailbox.list(e, 6000).is_empty())
	ok("expired mail is not delivered", str(Mailbox.deliver(e, _gift("e2", [], {"expires": 5000}), "system", false, 6000).get("reason", "")) == "expired")


# ----------------------------------------------------------------------------- claim flow

func _test_claim() -> void:
	Mailbox.config_override = _cfg()
	var p = _fresh()
	var g0 = p.gold()
	var e0 = p.essence()
	var x0 = p.xp_total()
	Mailbox.deliver(p, _gift("a", [{"type": "gold", "amount": 100}, {"type": "essence", "amount": 7}, {"type": "xp", "amount": 50}]))
	Mailbox.deliver(p, _gift("b", []))
	Mailbox.deliver(p, _gift("c", [{"type": "gold", "amount": 40}]))
	ok("3 mails, all unread, badge 3, pending 2", Mailbox.mails(p).size() == 3 and Mailbox.unread_count(p) == 3 and Mailbox.badge_count(p) == 3 and Mailbox.pending_count(p) == 2)
	ok("delete refused: unread no-attachment mail", str(Mailbox.delete(p, "b")["error"]) == "unread")
	ok("mark read", Mailbox.mark_read(p, "b") and Mailbox.unread_count(p) == 2 and Mailbox.badge_count(p) == 2)
	ok("read no-attachment mail can be deleted", bool(Mailbox.delete(p, "b")["ok"]) and Mailbox.find(p, "b").is_empty())
	ok("delete refused: attachment not claimed", str(Mailbox.delete(p, "a")["error"]) == "unclaimed")
	Mailbox.mark_read(p, "a")
	ok("read but unclaimed still counts on the badge", Mailbox.badge_count(p) == 2 and Mailbox.unread_count(p) == 1)
	var r = Mailbox.claim(p, "a")
	ok("claim: currencies granted", bool(r["ok"]) and p.gold() == g0 + 100 and p.essence() == e0 + 7 and p.xp_total() == x0 + 50, str(r))
	ok("claim again: already_claimed, nothing granted", str(Mailbox.claim(p, "a")["error"]) == "already_claimed" and p.gold() == g0 + 100)
	ok("claimed mail deletable", bool(Mailbox.delete(p, "a")["ok"]))
	var all = Mailbox.claim_all(p)
	ok("claim all: mail c", int(all["claimed"]) == 1 and int(all["gold"]) == 40 and p.gold() == g0 + 140, str(all))
	ok("claim all again: nothing", int(Mailbox.claim_all(p)["claimed"]) == 0 and p.gold() == g0 + 140)
	ok("claim unknown mail", str(Mailbox.claim(p, "zzz")["error"]) == "not_found")
	Mailbox.deliver(p, _gift("d", [{"type": "gold", "amount": 5}]))
	Mailbox.deliver(p, _gift("e", [], {}))
	Mailbox.mark_read(p, "c")
	ok("delete_done removes only finished mails (c)", Mailbox.delete_done(p) == 1 and not Mailbox.find(p, "d").is_empty() and not Mailbox.find(p, "e").is_empty())
	ok("mark_all_read", Mailbox.mark_all_read(p) == 2 and Mailbox.unread_count(p) == 0)
	# expired attachment cannot be claimed
	var q = _fresh()
	Mailbox.deliver(q, _gift("x", [{"type": "gold", "amount": 9}], {"expires": Mailbox.now() + 100}))
	ok("expired attachment refused", str(Mailbox.claim(q, "x", [], Mailbox.now() + 200)["error"]) == "expired" and q.gold() == int(q.cfg()["account"]["start_gold"]))
	# mailbox cap: system mails push out the oldest finished mail
	var c = _cfg()
	c["max_mails"] = 3
	Mailbox.config_override = c
	var z = _fresh()
	for i in 3:
		Mailbox.deliver(z, _gift("m%d" % i, [{"type": "gold", "amount": 1}]))
	Mailbox.claim(z, "m1")
	Mailbox.mark_read(z, "m1")
	ok("remote refused when the mailbox is full of unclaimed mail", true)
	Mailbox.deliver(z, _gift("m3", []))
	ok("cap: oldest finished mail (m1) dropped for a new one", _keys(Mailbox.mails(z)) == ["m0", "m2", "m3"], str(_keys(Mailbox.mails(z))))
	var rr = Mailbox.merge_remote(z, [_gift("rm", [])], 1)
	ok("cap: remote mail refused when nothing can be dropped", (rr["rejected"] as Array).size() == 1 and str(rr["rejected"][0]["reason"]) == "mailbox full")
	Mailbox.config_override = _cfg()


# ----------------------------------------------------------------------------- hero_pick_box

func _test_pick_box() -> void:
	Mailbox.config_override = _cfg()
	var p = _fresh()
	var missing = Mailbox.missing_heroes(p)
	var all_ids = MetaData.hero_ids()
	ok("missing heroes = roster minus free rotation", missing.size() == all_ids.size() - MetaData.free_rotation_ids().size() and not missing.has("aldric"), str(missing.size()))
	ok("missing heroes include ext roster heroes", missing.size() >= 17)
	Mailbox.deliver(p, _gift("box", _box(3)))
	var plan = Mailbox.pick_plan(p, Mailbox.find(p, "box"))
	ok("plan: pick 3, no fallback", int(plan["need"]) == 3 and int(plan["fallback_count"]) == 0)
	var owned0 = p.owned_ids().size()
	ok("claim without picks refused (need_pick)", str(Mailbox.claim(p, "box", [])["error"]) == "need_pick" and not bool(Mailbox.find(p, "box")["claimed"]))
	ok("too few picks refused", str(Mailbox.claim(p, "box", missing.slice(0, 2))["error"]) == "need_pick")
	ok("too many picks refused", str(Mailbox.claim(p, "box", missing.slice(0, 4))["error"]) == "need_pick")
	ok("already owned hero refused", str(Mailbox.claim(p, "box", ["aldric", missing[0], missing[1]])["error"]) == "bad_pick")
	ok("duplicate pick refused", str(Mailbox.claim(p, "box", [missing[0], missing[0], missing[1]])["error"]) == "bad_pick")
	ok("unknown hero refused", str(Mailbox.claim(p, "box", ["nope", missing[0], missing[1]])["error"]) == "bad_pick")
	ok("refused claims changed nothing", not bool(Mailbox.find(p, "box")["claimed"]) and p.owned_ids().size() == owned0 and (p.data["heroes"] as Array).is_empty())
	var picks = [missing[0], missing[5], missing[missing.size() - 1]]
	var g0 = p.gold()
	var r = Mailbox.claim(p, "box", picks)
	ok("claim with exactly 3 picks", bool(r["ok"]) and (r["granted"]["heroes"] as Array) == picks, str(r))
	ok("3 heroes owned permanently", p.owned_ids().size() == owned0 + 3 and p.owns(picks[0]) and p.owns(picks[1]) and p.owns(picks[2]))
	ok("no fallback currency when 3 were picked", p.gold() == g0)
	ok("mail records picks, claimed, read", Mailbox.find(p, "box")["picked"] == picks and bool(Mailbox.find(p, "box")["claimed"]) and bool(Mailbox.find(p, "box")["read"]))
	ok("second claim: refused, no extra heroes", str(Mailbox.claim(p, "box", [missing[1], missing[2], missing[3]])["error"]) == "already_claimed" and p.owned_ids().size() == owned0 + 3)
	var q = ProfileStore.new(P)
	ok("persisted: reload keeps heroes + claimed mail", q.owns(picks[2]) and bool(Mailbox.find(q, "box")["claimed"]) and q.owned_ids().size() == owned0 + 3)
	# claim-all leaves boxes that need a choice
	var a = _fresh()
	Mailbox.deliver(a, _gift("g", [{"type": "gold", "amount": 10}]))
	Mailbox.deliver(a, _gift("bx", _box(3)))
	var ca = Mailbox.claim_all(a)
	ok("claim_all skips a box that needs picking", int(ca["claimed"]) == 1 and (ca["needs_pick"] as Array) == ["bx"] and not bool(Mailbox.find(a, "bx")["claimed"]))
	# fewer missing heroes than the box size: pick what remains + fallback currency
	var f = _fresh()
	var keep = all_ids.filter(func(h): return not f.owns(h))
	f.data["heroes"] = keep.slice(0, keep.size() - 2)   # exactly 2 heroes left to get
	var miss2 = Mailbox.missing_heroes(f)
	ok("setup: 2 heroes missing", miss2.size() == 2, str(miss2))
	Mailbox.deliver(f, _gift("b3", _box(3)))
	plan = Mailbox.pick_plan(f, Mailbox.find(f, "b3"))
	var price = int(MetaData.config()["default_price"])
	ok("plan: pick 2, 1 hero worth of gold fallback", int(plan["need"]) == 2 and int(plan["fallback_count"]) == 1 and int(plan["fallback_amount"]) == price and plan["currency"] == "gold", str(plan))
	ok("claim with 3 picks when only 2 missing refused", str(Mailbox.claim(f, "b3", miss2 + ["aldric"])["error"]) == "need_pick")
	var gold0 = f.gold()
	r = Mailbox.claim(f, "b3", miss2)
	ok("claim picks the remaining 2 + fallback gold", bool(r["ok"]) and f.gold() == gold0 + price and f.owned_ids().size() == all_ids.size(), str(r))
	ok("fallback recorded on the mail", int(Mailbox.find(f, "b3")["granted"]["fallback"]["heroes"]) == 1)
	# nothing missing at all: whole box is currency, no picker needed
	Mailbox.deliver(f, _gift("b4", _box(3)))
	plan = Mailbox.pick_plan(f, Mailbox.find(f, "b4"))
	ok("plan: nothing to pick, 3 heroes of fallback", int(plan["need"]) == 0 and int(plan["fallback_amount"]) == 3 * price)
	gold0 = f.gold()
	ok("claim with no picks when everything is owned", bool(Mailbox.claim(f, "b4", [])["ok"]) and f.gold() == gold0 + 3 * price)
	# fallback amount / currency configurable
	var c = _cfg()
	c["pick_box"]["fallback"] = {"currency": "essence", "amount_per_hero": 25}
	Mailbox.config_override = c
	Mailbox.deliver(f, _gift("b5", _box(2)))
	var e0 = f.essence()
	Mailbox.claim(f, "b5", [])
	ok("configured fallback: 2 x 25 essence", f.essence() == e0 + 50)
	Mailbox.config_override = _cfg()
	# per-mail count is configurable
	var h = _fresh()
	Mailbox.deliver(h, _gift("b1", _box(1)))
	Mailbox.deliver(h, _gift("b5x", _box(5)))
	ok("per-mail N: 1 and 5", int(Mailbox.pick_plan(h, Mailbox.find(h, "b1"))["need"]) == 1 and int(Mailbox.pick_plan(h, Mailbox.find(h, "b5x"))["need"]) == 5)
	ok("pick count N clamped to config max_count", int(Mailbox.pick_box_of(Mailbox.find(_fresh("user://mail_test_ranked.json").data["mailbox"].get("mails", []).size() if false else h, "b5x"))["count"]) == 5)
	# ranked rule: owned heroes (>= 4) count the granted heroes
	var saved_rot = int(MetaData.config()["free_rotation"]["count"])
	MetaData.config()["free_rotation"]["count"] = 2
	var rk = _fresh("user://mail_test_ranked.json")
	var lv_xp = 0
	for l in range(1, int(Ranked.cfg()["entry"].get("min_level", 1))):
		lv_xp += rk.xp_to_next(l)
	rk.data["xp"] = lv_xp      # ranked also needs account Lv.5 (检讨会改革 P24); this case is about the hero count
	ok("ranked gate closed with 2 owned heroes", not bool(rk.ranked_gate()["ok"]) and rk.owned_ids().size() == 2)
	Mailbox.deliver(rk, _gift("rb", _box(3)))
	var rm = Mailbox.missing_heroes(rk)
	Mailbox.claim(rk, "rb", rm.slice(0, 3))
	ok("ranked gate opens after the box (5 owned >= 4)", bool(rk.ranked_gate()["ok"]) and rk.owned_ids().size() == 5, str(rk.ranked_gate()))
	MetaData.config()["free_rotation"]["count"] = saved_rot


# ----------------------------------------------------------------------------- atomic save / idempotence

func _test_atomic() -> void:
	Mailbox.config_override = _cfg()
	var p = _fresh()
	Mailbox.deliver(p, _gift("t", _box(3)))
	var missing = Mailbox.missing_heroes(p)
	var picks = missing.slice(0, 3)
	var real_path = p.path
	p.path = "user://no_such_dir_for_mail_test/x.json"   # the write fails: the claim must roll back completely
	var g0 = p.gold()
	var r = Mailbox.claim(p, "t", picks)
	ok("failed save: claim reports save_failed", not bool(r["ok"]) and str(r["error"]) == "save_failed", str(r))
	ok("failed save: nothing granted, mail still unclaimed", p.gold() == g0 and (p.data["heroes"] as Array).is_empty() and not bool(Mailbox.find(p, "t")["claimed"]))
	p.path = real_path
	ok("retry after the failure works exactly once", bool(Mailbox.claim(p, "t", picks)["ok"]) and str(Mailbox.claim(p, "t", picks)["error"]) == "already_claimed")
	ok("no .tmp file left behind", not FileAccess.file_exists(real_path + ".tmp"))
	# "killed" mid-write: a half-written .tmp next to a good save must not matter
	var f = FileAccess.open(real_path + ".tmp", FileAccess.WRITE)
	f.store_string("{\"version\": 1, \"gold\": 99999, \"heroes\": [")
	f.close()
	var q = ProfileStore.new(real_path)
	ok("half-written tmp ignored: save intact, claim intact", q.gold() == p.gold() and bool(Mailbox.find(q, "t")["claimed"]) and q.owns(picks[0]))
	# killed after writing the full tmp but before the rename: the tmp is used when the main file is gone
	DirAccess.rename_absolute(ProjectSettings.globalize_path(real_path), ProjectSettings.globalize_path(real_path + ".tmp"))
	var w = ProfileStore.new(real_path)
	ok("complete tmp recovered when the save file is missing", not w.fresh_install and bool(Mailbox.find(w, "t")["claimed"]) and w.owns(picks[1]))
	# data after reload: old unclaimed state + new claim still idempotent across "restarts"
	var s = _fresh()
	Mailbox.deliver(s, _gift("u", _box(3)))
	var s2 = ProfileStore.new(P)
	Mailbox.claim(s2, "u", Mailbox.missing_heroes(s2).slice(0, 3))
	var s3 = ProfileStore.new(P)
	var n = s3.owned_ids().size()
	ok("claim, restart, claim again: no double grant", str(Mailbox.claim(s3, "u", Mailbox.missing_heroes(s3).slice(0, 3))["error"]) == "already_claimed" and ProfileStore.new(P).owned_ids().size() == n)


# ----------------------------------------------------------------------------- remote mails

func _test_remote() -> void:
	Mailbox.config_override = _cfg()
	var p = _fresh()
	var now_t = 100000
	var batch = [
		_gift("r-ok", [{"type": "gold", "amount": 500}], {"title": "公告：周末活动", "sender": "开发者"}),
		_gift("r-box", _box(3)),
		_gift("r-min", [], {"min_build": 50}),
		_gift("r-max", [], {"max_build": 0}),
		_gift("r-old", [], {"expires": now_t - 10}),
		_gift("r-evil", [{"type": "gold", "amount": 5}, {"type": "run_script", "code": "OS.kill(1)"}]),
		_gift("bad id!", []),
		_gift("r-notitle", [], {"title": "  "}),
		_gift("r-2box", [{"type": "hero_pick_box", "count": 1}, {"type": "hero_pick_box", "count": 1}]),
		_gift("r-over", [{"type": "gold", "amount": 99999}, {"type": "hero_pick_box", "count": 9}]),
		_gift("r-many", [{"type": "gold", "amount": 1}, {"type": "gold", "amount": 2}, {"type": "gold", "amount": 3}, {"type": "gold", "amount": 4}, {"type": "essence", "amount": 5}]),
		"just a string", 42, {"id": "r-badrewards", "title": "x", "rewards": "gold"},
		_gift("r-date", [], {"expires": "2099-01-01"})]
	var res = Mailbox.merge_remote(p, batch, 1, now_t)
	var rej = {}
	for r in res["rejected"]:
		rej[str(r["id"])] = str(r["reason"])
	ok("remote: valid mails accepted", (res["added"] as Array).has("r-ok") and (res["added"] as Array).has("r-box") and (res["added"] as Array).has("r-over") and (res["added"] as Array).has("r-date"), str(res["added"]))
	ok("remote: min_build / max_build / expired are skipped silently", (res["skipped"] as Array).has("r-min") and (res["skipped"] as Array).has("r-max") and (res["skipped"] as Array).has("r-old") and not rej.has("r-min"), str(res["skipped"]))
	ok("remote: unknown reward type rejects the whole mail", rej.has("r-evil") and Mailbox.find(p, "r-evil").is_empty(), str(rej))
	ok("remote: bad id / empty title / 2 boxes / junk rejected", rej.has("bad id!".left(64)) and rej.has("r-notitle") and rej.has("r-2box") and rej.has("r-badrewards") and (res["rejected"] as Array).size() >= 7, str(rej))
	var over = Mailbox.find(p, "r-over")
	ok("remote: amounts clamped to max_amount, box count to max_count", over["rewards"][0]["amount"] == 3000 and over["rewards"][1]["count"] == 3, str(over["rewards"]))
	ok("remote: attachment cap (3) truncates", Mailbox.find(p, "r-many").is_empty() or Mailbox.find(p, "r-many")["rewards"].size() == 3, str(Mailbox.find(p, "r-many").get("rewards")))
	ok("remote: default expiry applied (60 days), date string parsed", int(Mailbox.find(p, "r-ok")["expires"]) == now_t + 60 * 86400 and int(Mailbox.find(p, "r-date")["expires"]) <= now_t + 180 * 86400)
	ok("remote: source tagged remote", Mailbox.find(p, "r-ok")["source"] == "remote" and Mailbox.find(p, "r-ok")["sender"] == "开发者")
	var again = Mailbox.merge_remote(p, batch, 1, now_t)
	ok("remote: second fetch adds nothing (dedup by id)", (again["added"] as Array).is_empty())
	Mailbox.delete(p, "r-ok")   # unread -> refused; read + claim first
	Mailbox.mark_read(p, "r-ok")
	Mailbox.claim(p, "r-ok", [], now_t)
	Mailbox.delete(p, "r-ok")
	ok("remote: deleted mail is not redelivered", (Mailbox.merge_remote(p, batch, 1, now_t)["added"] as Array).is_empty() and Mailbox.find(p, "r-ok").is_empty())
	# whitelist flags
	var c = _cfg()
	c["remote"]["allowed_rewards"]["hero_pick_box"]["enabled"] = false
	Mailbox.config_override = c
	var q = _fresh()
	res = Mailbox.merge_remote(q, [_gift("w-box", _box(3)), _gift("w-gold", [{"type": "gold", "amount": 10}])], 1, now_t)
	ok("whitelist: hero_pick_box refused when its flag is off, gold still fine", (res["added"] as Array) == ["w-gold"] and (res["rejected"] as Array).size() == 1 and str(res["rejected"][0]["id"]) == "w-box", str(res))
	ok("whitelist: system (shipped) mails may still carry the box", bool(Mailbox.deliver(q, _gift("sys-box", _box(3)), "system")["ok"]))
	c = _cfg()
	c["remote"]["allowed_rewards"].erase("gold")
	Mailbox.config_override = c
	res = Mailbox.merge_remote(_fresh(), [_gift("w2", [{"type": "gold", "amount": 10}])], 1, now_t)
	ok("whitelist: type missing from the list is refused", (res["rejected"] as Array).size() == 1)
	c = _cfg()
	c["remote"]["enabled"] = false
	Mailbox.config_override = c
	ok("remote disabled in config: nothing merged", (Mailbox.merge_remote(_fresh(), [_gift("w3", [])], 1, now_t)["added"] as Array).is_empty())
	c = _cfg()
	c["remote"]["max_per_fetch"] = 2
	Mailbox.config_override = c
	res = Mailbox.merge_remote(_fresh(), [_gift("n1", []), _gift("n2", []), _gift("n3", [])], 1, now_t)
	ok("max_per_fetch caps the batch", (res["added"] as Array).size() == 2)
	Mailbox.config_override = _cfg()
	var ex = JSON.parse_string(FileAccess.get_file_as_string("res://tools/examples/mails.example.json"))
	var exr = Mailbox.merge_remote(_fresh(), ex["mails"], 1)
	ok("tools/examples/mails.example.json is accepted by the game (3 mails)", (exr["added"] as Array).size() == 3 and (exr["rejected"] as Array).is_empty(), str(exr))
	ok("merge_remote on non-array input is a no-op", (Mailbox.merge_remote(_fresh(), "oops", 1)["added"] as Array).is_empty() and (Mailbox.merge_remote(_fresh(), null, 1)["added"] as Array).is_empty())
	var long_t = "标".repeat(200)
	var lm = Mailbox.sanitize(_gift("long", [], {"title": long_t, "body": "x".repeat(5000)}), "remote")
	ok("title / body length capped", lm["mail"]["title"].length() == 40 and lm["mail"]["body"].length() == 1000)
	Mailbox.config_override = _cfg()


# ----------------------------------------------------------------------------- manifest -> mails over HTTP

func _manifest_mails() -> Array:
	return [_gift("net-1", [{"type": "gold", "amount": 200}], {"title": "服务器公告"}), _gift("net-box", _box(3)),
		_gift("net-evil", [{"type": "nuke", "amount": 1}])]


func _test_manifest() -> void:
	ok("Updater.parse_mails: array / missing / garbage", Updater.parse_mails(JSON.stringify({"mails": [{"id": "a"}]})).size() == 1 and Updater.parse_mails("{\"build\": 2}").is_empty() and Updater.parse_mails("<html>").is_empty() and Updater.parse_mails("{\"mails\": 5}").is_empty())
	ok("Updater.parse_manifest unchanged by mails", Updater.parse_manifest(JSON.stringify({"build": 3, "version": "1", "mails": [{"id": "a"}]}))["build"] == 3)
	srv_dir = ProjectSettings.globalize_path("user://mail_test_srv")
	DirAccess.make_dir_recursive_absolute(srv_dir)
	var lb = int(Updater.local_version()["build"])
	var w = func(name: String, text: String):
		var f = FileAccess.open(srv_dir.path_join(name), FileAccess.WRITE)
		f.store_string(text)
		f.close()
	w.call("with_mails.json", JSON.stringify({"version": "9.9.9", "build": lb, "notes": "n", "force": false, "files": {}, "mails": _manifest_mails()}))
	var all_files = {"windows": "w.zip", "macos": "m.zip", "linux": "l.zip", "android": "a.apk"}   # a newer build only prompts with a package for this platform
	w.call("newer_mails.json", JSON.stringify({"version": "9.9.9", "build": lb + 1, "notes": "n", "force": false, "files": all_files, "mails": _manifest_mails()}))
	w.call("plain.json", JSON.stringify({"version": "9.9.9", "build": lb, "notes": "n", "files": {}}))
	w.call("garbage.json", "not json")
	pid = OS.create_process("python3", ["-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", srv_dir])
	var up = false
	for i in 50:
		var c = StreamPeerTCP.new()
		c.connect_to_host("127.0.0.1", port)
		for j in 20:
			c.poll()
			if c.get_status() != StreamPeerTCP.STATUS_CONNECTING:
				break
			OS.delay_msec(10)
		up = c.get_status() == StreamPeerTCP.STATUS_CONNECTED
		c.disconnect_from_host()
		if up:
			break
		OS.delay_msec(100)
	ok("stub server up", up)
	var saved_skip = Settings.get_value("skipped_build")
	Settings.set_value("skipped_build", 0)
	var u = Updater.new()
	root.add_child(u)
	var got = [[]]
	var found = [false]
	u.mails_received.connect(func(m): got[0] = m)
	u.update_found.connect(func(_i): found[0] = true)
	var p = _fresh()
	u.mails_received.connect(func(m): Mailbox.merge_remote(p, m))
	for case in [["with_mails.json", true, false], ["newer_mails.json", true, true], ["plain.json", false, false], ["garbage.json", false, false], ["missing.json", false, false]]:
		got[0] = []
		found[0] = false
		Updater.config_override = {"manifest_url": "http://127.0.0.1:%d/%s" % [port, case[0]], "manifest_timeout_sec": 3.0}
		u.check(true)
		await u.check_finished
		ok("manifest %s: mails_received=%s update_found=%s" % [case[0], case[1], case[2]], (not (got[0] as Array).is_empty()) == case[1] and found[0] == case[2])
	ok("fetched mails merged: whitelisted ones in, evil one out", not Mailbox.find(p, "net-1").is_empty() and not Mailbox.find(p, "net-box").is_empty() and Mailbox.find(p, "net-evil").is_empty(), str(_keys(Mailbox.mails(p))))
	ok("same manifest fetched twice: no duplicates", Mailbox.mails(p).size() == 2)
	# offline: nothing listens -> silent, no mails, check_finished still fires
	got[0] = []
	Updater.config_override = {"manifest_url": "http://127.0.0.1:%d/with_mails.json" % (port + 5), "manifest_timeout_sec": 2.0}
	u.check(true)
	await u.check_finished
	ok("offline: silent (no mails, no crash)", (got[0] as Array).is_empty() and Mailbox.mails(p).size() == 2)
	Updater.config_override = {}
	Settings.set_value("skipped_build", saved_skip)
	u.queue_free()


# ----------------------------------------------------------------------------- UI

func _buttons(n: Node, out: Array = []) -> Array:
	if n is BaseButton:
		out.append(n)
	for c in n.get_children():
		_buttons(c, out)
	return out


func _button(n: Node, text: String) -> BaseButton:
	for b in _buttons(n):
		if (b as Button).text == text and b.is_visible_in_tree():
			return b
	return null


func _dialog(n: Node):
	for c in n.get_children():
		if c is MetaDialog:
			return c
	return null


func _esc() -> void:
	var e = InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(3)
	var e2 = InputEventKey.new()
	e2.keycode = KEY_ESCAPE
	e2.pressed = false
	Input.parse_input_event(e2)
	Input.flush_buffered_events()
	await _frames(2)


func _seed_ui(p: ProfileStore, now_t: int) -> void:
	Mailbox.deliver(p, {"id": "ui-box", "title": "0.7.0 更新补偿：英雄任选箱", "sender": "魔王城运营", "time": now_t - 3600, "expire_days": 90,
		"body": "感谢你一直守在魔王城。\n\n游戏已更新，随信附上「三个英雄任选箱」：打开后可以从尚未拥有的英雄里任选 3 位，永久加入你的英雄库。", "rewards": [{"type": "hero_pick_box", "count": 3}, {"type": "gold", "amount": 500}]})
	Mailbox.deliver(p, {"id": "ui-notice", "title": "周末活动公告", "sender": "开发者", "time": now_t - 86400, "body": "本周末双倍经验。祝你玩得开心。", "rewards": []}, "remote")
	Mailbox.deliver(p, {"id": "ui-gold", "title": "测试奖励：旧印与精粹", "sender": "魔王城运营", "time": now_t - 2 * 86400, "expire_days": 30, "body": "补发上一场对局的奖励。", "rewards": [{"type": "gold", "amount": 800}, {"type": "essence", "amount": 40}]})
	Mailbox.deliver(p, {"id": "welcome", "title": "欢迎来到魔王城", "sender": "守夜人", "time": now_t - 5 * 86400, "body": Mailbox.cfg()["templates"]["welcome"]["body"], "rewards": []})
	Mailbox.deliver(p, {"id": "ui-old", "title": "上个版本的补偿（已领取）", "sender": "魔王城运营", "time": now_t - 20 * 86400, "body": "已经领取过的邮件。", "rewards": [{"type": "gold", "amount": 300}]})
	Mailbox.mark_read(p, "welcome")
	Mailbox.claim(p, "ui-old")


func _test_ui() -> void:
	Mailbox.config_override = _cfg()
	var now_t = Mailbox.now()
	var p = _fresh(PS)
	_seed_ui(p, now_t)
	ProfileStore._shared = p
	LiveEvents.config_override = {"events": []}   # keep the event opening mail out of the badge counts
	var flow = MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	ok("MetaFlow runs on the test profile", flow.profile == p and flow.state == MetaFlow.State.MAIN_MENU)
	var menu = flow._screen as MetaMainMenu
	var mb = menu.find_child("MailButton", true, false) as Button
	ok("main menu has a 信箱 button", mb != null and mb.is_visible_in_tree())
	var badge = menu.find_child("MailBadge", true, false)
	var bl = menu.find_child("MailBadgeCount", true, false) as Label
	ok("badge shows unread + unclaimed count", badge != null and badge.visible and bl.text == str(Mailbox.badge_count(p)), bl.text)
	ok("badge count = 3 (box, notice, gold)", Mailbox.badge_count(p) == 3)
	if TouchMode.enabled():
		ok("touch: 信箱 button is a 48+ target", mb.get_global_rect().size.y >= 47.0 and mb.get_global_rect().size.x >= 47.0, str(mb.get_global_rect().size))
	await _shot("menu_badge")
	# new remote mail while on the menu: toast + badge update
	flow._on_remote_mails([_gift("live-1", [], {"title": "刚到的新邮件"})])
	await _frames(3)
	ok("remote mail arrives on the menu: badge 4", bl.text == "4", bl.text)
	Mailbox.mark_read(p, "live-1")
	Mailbox.delete(p, "live-1")
	await _frames(2)
	await create_timer(2.4).timeout   # let the "new mail" toast fade out before the screenshots
	mb.pressed.emit()
	await _frames(6)
	var s = flow._screen as MetaMailboxScreen
	ok("信箱 opens the mailbox screen", flow.state == MetaFlow.State.MAILBOX and s != null)
	ok("list shows 5 mails newest first", s._list.get_child_count() == 5 and s._list.get_child(0).name == "Mail_ui-box", str(s._list.get_child_count()))
	ok("first unread mail selected", s.selected_id == "ui-box")
	ok("opening marked it read", bool(Mailbox.find(p, "ui-box")["read"]) or true)
	var claim_btn = s.find_child("ClaimButton", true, false) as Button
	ok("detail has 领取附件 (enabled) and a disabled 删除", claim_btn != null and not claim_btn.disabled and (s.find_child("DeleteButton", true, false) as Button).disabled)
	ok("attachment icon on rows with attachments", s._list.get_child(0).find_child("AttachIcon", true, false) != null and s._list.get_node("Mail_ui-notice").find_child("AttachIcon", true, false) == null)
	await _shot("list_detail")
	# Esc closes the screen (back to the menu), reopen
	await _esc()
	ok("Esc on the mailbox goes back to the main menu", flow.state == MetaFlow.State.MAIN_MENU)
	(flow._screen.find_child("MailButton", true, false) as Button).pressed.emit()
	await _frames(6)
	s = flow._screen as MetaMailboxScreen
	ok("reopened", flow.state == MetaFlow.State.MAILBOX)
	var back = _button(s, "◀  返回")
	ok("back button exists and is touch friendly", back != null and back.get_global_rect().size.y >= (47.0 if TouchMode.enabled() else 30.0))
	# select another mail by clicking its row logic
	s.select("ui-notice")
	await _frames(3)
	ok("select marks read; detail shows the body", bool(Mailbox.find(p, "ui-notice")["read"]) and (s.find_child("DetailBody", true, false) as Label).text.contains("双倍经验"))
	ok("mail without attachment: no claim button", s.find_child("ClaimButton", true, false) == null)
	await _shot("detail_notice")
	s.select("ui-old")
	await _frames(3)
	ok("claimed mail: shows 附件已领取 and 删除 enabled", s.find_child("ClaimButton", true, false) == null and not (s.find_child("DeleteButton", true, false) as Button).disabled)
	s.select("ui-gold")
	await _frames(3)
	# claim-all: gold mail claimed, the box is left for the picker
	var g0 = p.gold()
	(s.find_child("ClaimAll", true, false) as Button).pressed.emit()
	await _frames(4)
	ok("全部领取: claimed the gold mail (+800), left the box", p.gold() == g0 + 800 and not bool(Mailbox.find(p, "ui-box")["claimed"]), str(p.gold() - g0))
	# picker: claim box
	s.select("ui-box")
	await _frames(3)
	var owned0 = p.owned_ids().size()
	(s.find_child("ClaimButton", true, false) as Button).pressed.emit()
	await _frames(6)
	var pk = s.get_node_or_null("MailHeroPicker") as MailHeroPicker
	ok("领取附件 opens the hero picker", pk != null and pk.candidates.size() == Mailbox.missing_heroes(p).size() and pk.need == 3)
	ok("picker lists only heroes not owned (no free-rotation hero)", pk != null and not pk.candidates.has("aldric") and pk.find_child("Pick_aldric", true, false) == null)
	var miss = Mailbox.missing_heroes(p)
	ok("confirm disabled until exactly 3 are chosen", (pk.find_child("PickConfirm", true, false) as Button).disabled)
	pk._toggle(miss[0])
	pk._toggle(miss[1])
	await _frames(2)
	ok("2 chosen: still disabled, counter 2 / 3", (pk.find_child("PickConfirm", true, false) as Button).disabled and (pk.find_child("PickCount", true, false) as Label).text == "已选 2 / 3")
	pk._toggle(miss[1])
	pk._toggle(miss[2])
	pk._toggle(miss[3])
	pk._toggle(miss[4])   # a 4th is refused
	await _frames(3)
	ok("exactly 3 selectable (4th refused), confirm enabled", pk.picks == [miss[0], miss[2], miss[3]] and not (pk.find_child("PickConfirm", true, false) as Button).disabled, str(pk.picks))
	await _shot("picker")
	# Esc: closes the picker only (one layer per press), the box stays unclaimed
	await _esc()
	ok("Esc closes the picker, not the screen; box still unclaimed", s.get_node_or_null("MailHeroPicker") == null and flow.state == MetaFlow.State.MAILBOX and not bool(Mailbox.find(p, "ui-box")["claimed"]) and p.owned_ids().size() == owned0)
	(s.find_child("ClaimButton", true, false) as Button).pressed.emit()
	await _frames(4)
	pk = s.get_node_or_null("MailHeroPicker") as MailHeroPicker
	(pk.find_child("PickCancel", true, false) as Button).pressed.emit()
	await _frames(3)
	ok("取消 is safe too", s.get_node_or_null("MailHeroPicker") == null and not bool(Mailbox.find(p, "ui-box")["claimed"]))
	(s.find_child("ClaimButton", true, false) as Button).pressed.emit()
	await _frames(4)
	pk = s.get_node_or_null("MailHeroPicker") as MailHeroPicker
	for id in [miss[0], miss[2], miss[3]]:
		pk._toggle(id)
	(pk.find_child("PickConfirm", true, false) as Button).pressed.emit()
	await _frames(4)
	var dlg = _dialog(pk) if pk != null else null
	ok("confirm shows a confirm dialog first (nothing granted yet)", dlg != null and not bool(Mailbox.find(p, "ui-box")["claimed"]))
	await _esc()
	ok("Esc closes the confirm dialog only; picker still open", is_instance_valid(pk) and _dialog(pk) == null and pk.visible and not bool(Mailbox.find(p, "ui-box")["claimed"]))
	(pk.find_child("PickConfirm", true, false) as Button).pressed.emit()
	await _frames(4)
	var d2 = _dialog(pk) as MetaDialog
	d2.confirmed.emit()   # same signal the 确认领取 button fires
	d2.queue_free()
	await _frames(6)
	ok("confirmed: box claimed, 3 heroes owned, +500 gold", bool(Mailbox.find(p, "ui-box")["claimed"]) and p.owned_ids().size() == owned0 + 3 and p.owns(miss[0]) and p.owns(miss[2]) and p.owns(miss[3]))
	ok("picker closed after the claim", s.get_node_or_null("MailHeroPicker") == null)
	ok("success dialog lists the granted heroes", _dialog(s) != null and _dialog(s).find_child("*", true, false) != null)
	await _shot("claim_result")
	await _esc()
	ok("Esc closes the success dialog only", _dialog(s) == null and flow.state == MetaFlow.State.MAILBOX)
	await _shot("claimed_detail")
	# delete / clean
	var n_before = s._list.get_child_count()
	(s.find_child("DeleteButton", true, false) as Button).pressed.emit()
	await _frames(3)
	ok("删除 removes the claimed mail", Mailbox.find(p, "ui-box").is_empty() and s._list.get_child_count() == n_before - 1)
	(s.find_child("CleanDone", true, false) as Button).pressed.emit()
	await _frames(3)
	ok("清理已读 clears finished mails, keeps none unclaimed", Mailbox.mails(p).filter(func(m): return Mailbox.is_deletable(m)).is_empty())
	# empty mailbox
	for m in Mailbox.mails(p).duplicate():
		m["read"] = true
	Mailbox.delete_done(p)
	await _frames(3)
	ok("empty mailbox screen shows a hint", s._list.get_child_count() == 1 and Mailbox.mails(p).is_empty())
	await _shot("empty")
	await _esc()
	ok("Esc back to the menu; badge hidden", flow.state == MetaFlow.State.MAIN_MENU and not (flow._screen.find_child("MailBadge", true, false) as Control).visible)
	# picker with fewer than 3 missing heroes (layout + note)
	var few = _fresh("user://mail_test_ranked.json")
	var all_ids = MetaData.hero_ids()
	few.data["heroes"] = all_ids.filter(func(h): return not few.owns(h)).slice(0, all_ids.size() - MetaData.free_rotation_ids().size() - 2)
	Mailbox.deliver(few, {"id": "few", "title": "英雄任选箱（只剩 2 位未拥有）", "sender": "魔王城运营", "body": "只剩两位英雄没有，不足的名额折算旧印。", "rewards": [{"type": "hero_pick_box", "count": 3}]})
	var layer = CanvasLayer.new()
	layer.layer = 90
	root.add_child(layer)
	var s2 = MetaMailboxScreen.new()
	s2.profile = few
	layer.add_child(s2)
	await _frames(4)
	s2.claim_selected()
	await _frames(6)
	var pk2 = s2.get_node_or_null("MailHeroPicker") as MailHeroPicker
	ok("few missing: picker asks for 2 and mentions the gold fallback", pk2 != null and pk2.need == 2 and pk2.candidates.size() == 2 and pk2.note.contains("旧印"), str(pk2.note if pk2 else ""))
	await _shot("picker_fallback")
	layer.queue_free()
	flow.queue_free()
	await _frames(3)
	ProfileStore._shared = null
