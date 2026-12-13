extends SceneTree
## Evidence screenshots of the shop with the v0.7 items (docs/balance-v0.7.md). Starts a practice match, gives the
## player gold, opens the in-match shop (HUD ShopPanel), and saves PNGs: the "全部" grid, a new item's detail page
## (passive text + recipe) and the hero's recommended build. Pass --touch for the touch layout.
## Run (needs a display):
##   xvfb-run -a -s "-screen 0 1600x900x24" $G --rendering-driver opengl3 --path . --script res://tools/balance/shop_shots.gd \
##       -- --out=build/shots/items [--touch] [--hero=sevrin] [--item=shadow_fang]
## then convert to <=1400 px JPEG for production/qa/evidence/items/.

var out_dir := "build/shots/items"
var hero_id := "sevrin"
var item_id := "shadow_fang"
var touch := false
var started := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.split("=")[1]
		elif a.begins_with("--hero="):
			hero_id = a.split("=")[1]
		elif a.begins_with("--item="):
			item_id = a.split("=")[1]
		elif a == "--touch":
			touch = true


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(4)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir))
	var img := root.get_texture().get_image()
	var path := "res://%s/shop_%s_%s.png" % [out_dir, "touch" if touch else "desktop", name]
	img.save_png(ProjectSettings.globalize_path(path))
	print("saved ", path)


func _run() -> void:
	Settings.set_value("touch_controls", 1 if touch else 2)
	var arena = Arena.new()
	root.add_child(arena)
	await _frames(2)
	arena.start(hero_id)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(10)
	arena.running = false
	var p = arena.player
	p.gold = 2400.0
	var items = arena.items_data
	var panel = hud._shop_panel
	panel.open()
	panel.refresh(p, items)
	await _frames(3)
	panel._on_tab("all")
	await _shot("all")
	panel._on_tab("attack")
	panel.select_item(item_id)
	await _shot("detail_" + item_id)
	panel._on_tab("recommend")
	await _shot("recommend")
	Settings.set_value("touch_controls", 0)
	quit(0)
