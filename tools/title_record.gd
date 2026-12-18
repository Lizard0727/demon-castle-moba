extends SceneTree
## Records the launch flow (boot screen -> title screen -> 加入房间 dialog -> lobby) for review, or grabs stills.
## Recording (Godot movie maker, one frame per 1/30 s whatever the machine speed):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --resolution 1280x720 \
##       --write-movie build/title/flow.avi --fixed-fps 30 --script res://tools/title_record.gd
## Stills only: add `-- --stills=build/title` (writes boot.png, title.png, title_flash.png, title_join.png).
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
	# boot screen: wait until about two thirds, grab, then wait for the title
	await _secs(1.5)
	await _grab("boot")
	while _flow.state != MetaFlow.State.TITLE:
		await process_frame
	await _secs(4.0)
	await _grab("title")
	var title = _flow._screen as MetaTitleScreen
	var scene: LighthouseScene = title._scene
	scene.strike()
	await _frames(3)
	await _grab("title_flash")
	await _secs(4.0)
	# 加入房间: open the dialog and type a code (not submitted, nothing connects)
	title._ask_room_code()
	await _secs(0.6)
	var e = title.find_child("TitleDialogEdit", true, false) as LineEdit
	for ch in "K7Q2M":
		e.text += ch
		e.caret_column = e.text.length()
		await _secs(0.18)
	await _secs(1.0)
	await _grab("title_join")
	title._close_modal()
	await _secs(1.0)
	# 进入魔王城 -> lobby
	title.enter_game.emit()
	await _secs(3.0)
	await _grab("lobby")
	quit()
