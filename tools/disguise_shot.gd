extends SceneTree
## Evidence shot of 哈斯塔's own view while disguised (HUD slot "拟态中" card, T key chip, world marker).
## Run: xvfb-run -a $G --path . --resolution 1600x900 --script res://tools/disguise_shot.gd -- --out=<png>

var out = "user://disguise_owner.png"
var started = false


func _initialize():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.split("=")[1]


func _process(_d):
	if not started:
		started = true
		_run()
	return false


func _run():
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("hastur")
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	var p = arena.player
	for i in 30:
		await process_frame
	var foe = null
	for h in arena.heroes:
		if h.team != p.team:
			foe = h
			break
	for h in arena.heroes:
		if h != p:
			h.remote_human = true   # idle: keep the frame uncluttered
	p.global_position = Vector3(-24, 0, 0)   # open ground in the mid lane, away from the fountain crowd
	p.position = p.global_position
	arena.cam_recenter()
	SkillExt.set_meter(p, 55.0)
	p.add_status("disguise", 15.0, {"as": foe.slot})
	p.passive_state["x_dg_on"] = true
	for i in 40:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
