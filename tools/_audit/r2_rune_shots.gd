extends SceneTree
## v0.12 round 2: 铭文徽记 screen shots (fresh lvl 1, lvl 40 with gems) per lane. Uses a throwaway profile file.
var out := "/tmp/r2/shots/rune"
var tag := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--tag="):
			tag = "_" + a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _snap(name: String) -> void:
	await _frames(6)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_jpg("%s/%s%s.jpg" % [out, name, tag], 0.9)
	print("shot ", name)


func _run() -> void:
	await _frames(2)
	var flow := MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	var p: ProfileStore = flow.profile
	var keep = p.data.get("runes", {}).duplicate(true)
	p.data["runes"] = {}
	flow.open_runes("top")
	await _snap("01_铭文_战士_1级")
	for r in Runes.all():
		var lane = str(r["lane"])
		p.add_rune_xp(lane, 99999999)
		var eff = r["effects"][r["effects"].size() - 1]["id"]
		var st = [r["stats"][0]["id"], r["stats"][r["stats"].size() - 1]["id"]] if r.has("stats") else []
		p.set_rune_gems(lane, eff, st)
	for r in Runes.all():
		flow.open_runes(str(r["lane"]))
		await _snap("02_铭文_%s_40级" % str(r["name"]))
	p.data["runes"] = keep
	p.save()
	quit(0)
