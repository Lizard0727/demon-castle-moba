extends SceneTree
## Records the launch flow (title screen -> 点击开始 -> loading line -> lobby -> mode picker) for review, or grabs stills.
## Recording (Godot movie maker, one frame per 1/30 s whatever the machine speed):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --resolution 1280x720 \
##       --write-movie build/title/flow.avi --fixed-fps 30 --script res://tools/title_record.gd
## Stills only: add `-- --stills=build/title` (writes title.png, title_flash.png, loading.png, lobby.png, lobby_next.png, modes.png).
## Run with an empty XDG_DATA_HOME so the real profile under user:// is not used.

var stills_dir := ""
var _main: Node = null
var _flow: MetaFlow = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--stills="):
			stills_dir = a.get_slice("=", 1)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _secs(s: float) -> void:
	await _frames(int(s * 30.0))


func _grab(name: String) -> void:
	if stills_dir == "":
		return
	await _frames(2)
	DirAccess.make_dir_recursive_absolute(stills_dir)
	var img: Image = root.get_texture().get_image()
	img.save_png("%s/%s.png" % [stills_dir, name])
	print("saved ", name)


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _frames(2)
	_flow = _main.get_node("MetaFlow")
	while _flow.state != MetaFlow.State.TITLE:
		await process_frame
	await _secs(3.5)
	await _grab("title")
	var title = _flow._screen as MetaTitleScreen
	var scene: LighthouseScene = title._scene
	scene.strike()
	await _frames(3)
	await _grab("title_flash")
	await _secs(3.0)
	# 点击开始: same as a click
	title.start_loading()
	await _secs(0.9)
	await _grab("loading")
	while _flow.state != MetaFlow.State.MAIN_MENU:
		await process_frame
	await _secs(3.0)
	await _grab("lobby")
	await _secs(4.5)
	await _grab("lobby_next")
	# 开始对战 -> mode picker
	var menu = _flow._screen as MetaMainMenu
	menu.open_modes()
	await _secs(1.2)
	await _grab("modes")
	await _secs(1.5)
	menu.close_modes()
	await _secs(1.0)
	quit()
