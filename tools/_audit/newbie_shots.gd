extends SceneTree
## Screenshots for the new-player / queue / ban-hint changes (检讨会改革 P24, P26, 禁用提示).
## xvfb-run -a -s "-screen 0 1920x1080x24" $G --path . --rendering-driver opengl3 --script res://tools/_audit/newbie_shots.gd -- --out=DIR [--level=N] [--matches=N]
## Shots: modes.png (开始对战 panel, ranked button), ranked_dialog.png (ranked button pressed), ranked_queue.png, heroes.png, draft.png, queue.png, ban_end.png (own ban turn, a hero
## selected, ~3 s left). The profile is a fresh one in user:// (use a fresh XDG_DATA_HOME); --level / --matches fake its
## account level and match count.
var out := "/tmp/newbie_shots"
var level := 1
var matches := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--level="): level = int(v)
		elif a.begins_with("--matches="): matches = int(v)
	seed(5)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _snap(name: String) -> void:
	await _frames(3)
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out)
	img.save_png(out + "/" + name + ".png")
	print("shot saved ", out + "/" + name + ".png")


func _run() -> void:
	await _frames(2)
	var flow := MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	var p: ProfileStore = flow.profile
	if level > 1:
		var xp = 0
		for l in range(1, level):
			xp += p.xp_to_next(l)
		p.data["xp"] = xp
	p.data["stats"]["matches"] = matches
	# menu with the 开始对战 panel open
	flow.debug_open("menu")
	await _frames(30)
	if flow._screen != null and flow._screen.has_method("open_modes"):
		flow._screen.open_modes()
	await _frames(40)
	await _snap("modes")
	if flow._screen != null and flow._screen.has_method("_on_ranked_pressed"):
		flow._screen._on_ranked_pressed()
		await _frames(30)
		await _snap("ranked_dialog")
	flow.debug_open("ranked_queue")
	await _frames(40)
	await _snap("ranked_queue")
	# hero page
	flow.debug_open("heroes")
	await _frames(60)
	await _snap("heroes")
	# champion select (5v5)
	flow.debug_open("draft")
	await _frames(60)
	await _snap("draft")
	# queue
	flow.debug_open("queue")
	if flow._screen is MetaQueueScreen:
		(flow._screen as MetaQueueScreen).auto_find = false
	await _frames(45)
	await _snap("queue")
	# ranked ban phase: my turn, a hero selected, close to the end of the timer
	flow.debug_open("ranked_draft")
	await _frames(20)
	var d = flow._screen
	var guard = 0
	while d != null and not d._is_my_turn() and guard < 2000:
		d._turn_t = d._turn_len    # skip bot turns
		await _frames(1)
		guard += 1
	if d != null and d._is_my_turn():
		var owned = d._owned_for_pick()
		if not owned.is_empty():
			d._on_pick_hero(str(owned[0]))
		d._turn_t = d._turn_len - 3.2
	await _frames(20)
	await _snap("ban_end")
	quit(0)
