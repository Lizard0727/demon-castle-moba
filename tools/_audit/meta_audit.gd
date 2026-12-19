extends SceneTree
## Audit: menu screens.  ... --script res://tools/_audit/meta_audit.gd -- --screen=menu --out=FILE [--touch=1] [--frames=90]
var out := "/home/user/shots/meta.png"
var screen := "menu"
var frames := 90
var select := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--screen="): screen = v
		elif a.begins_with("--frames="): frames = int(v)
		elif a.begins_with("--select="): select = v
		elif a.begins_with("--touch="): TouchMode.force = v == "1"
	TouchMode.apply_window(root)
	seed(5)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _run() -> void:
	await _frames(2)
	var flow := MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	if screen == "result":
		flow.show_result_demo(true)
	elif screen == "result_lose":
		flow.show_result_demo(false)
	elif screen == "update":
		flow.open_update() if flow.has_method("open_update") else flow.debug_open("menu")
	elif not flow.debug_open(screen):
		printerr("unknown screen ", screen)
	await _frames(20)
	if select != "" and flow._screen != null and flow._screen.has_method("_set_preview"):
		flow._screen._set_preview(select)
	elif select != "" and flow._screen != null and flow._screen.has_method("select_hero"):
		flow._screen.select_hero(select)
	await _frames(frames)
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	if out.ends_with(".jpg"):
		img.save_jpg(out, 0.9)
	else:
		img.save_png(out)
	print("shot saved ", out, " ", img.get_size())
	quit(0)
