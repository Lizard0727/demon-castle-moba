extends SceneTree
## Deterministic screen capture for the screenshot regression (tools/shot_diff.py, tools/capture_baselines.sh).
## One screen per process:
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --fixed-fps 60 --path . \
##       --script res://tools/capture_baselines.gd -- --scene=hud_classic --out=build/shots
## Scenes: menu_main, hud_classic, hud_canyon, hud_touch, shop_panel, ranked_draft  (see SCENES).
##
## What makes it deterministic: the global RNG is seeded, the engine runs with --fixed-fps 60 (every frame has
## delta = 1/60 whatever the machine speed), a fixed number of frames is simulated, then Engine.time_scale = 0 freezes
## tweens / animations / particles before the grab. Only the player's hero is left running in the HUD scenes (the AI
## heroes are paused, like the earlier ad-hoc /tmp/shot*.gd scripts). Run with an empty XDG_DATA_HOME so the
## player's real profile / settings under user:// cannot leak into the picture (capture_baselines.sh does this).

const SCENES := ["menu_main", "hud_classic", "hud_canyon", "hud_touch", "shop_panel", "ranked_draft"]
const SEED := 20240601

var scene := ""
var out_dir := "build/shots"
var frames := 150   # frames simulated before the freeze
var _host: Control = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
		elif a.begins_with("--frames="):
			frames = int(a.get_slice("=", 1))
	if not scene in SCENES:
		printerr("capture_baselines: unknown --scene='%s' (one of %s)" % [scene, str(SCENES)])
		quit(2)
		return
	seed(SEED)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _run() -> void:
	await _frames(2)
	match scene:
		"menu_main": await _menu_main()
		"hud_classic": await _hud("classic", false, false)
		"hud_canyon": await _hud("canyon", false, false)
		"hud_touch": await _hud("classic", true, false)
		"shop_panel": await _hud("classic", false, true)
		"ranked_draft": await _ranked_draft()
	# let the scene run a fixed number of frames, freeze time, settle the layout, grab
	await _frames(frames)
	Engine.time_scale = 0.0
	await _frames(6)
	var img: Image = root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out_dir)
	var path := "%s/%s.png" % [out_dir, scene]
	var err := img.save_png(path)
	print("capture_baselines: %s -> %s (%dx%d, err=%d)" % [scene, path, img.get_width(), img.get_height(), err])
	quit(0 if err == OK else 1)


func _menu_main() -> void:
	var flow := MetaFlow.new()
	flow.host = root
	root.add_child(flow)
	await _frames(8)
	flow.debug_open("menu")


func _hud(map_id: String, touch: bool, shop: bool) -> void:
	if touch:
		TouchMode.force = true
		TouchMode.apply_window(root)
	Settings.set_value("auto_learn", false)
	var arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.heroes_data = GameData.heroes()
	var cfg: Dictionary = arena._default_config("harold")
	cfg["map"] = map_id
	cfg["seed"] = SEED
	arena.start(cfg)
	var hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	for h in arena.heroes:
		if h != arena.player:
			h.process_mode = Node.PROCESS_MODE_DISABLED
	if shop:
		arena.player.gold = 5000
		await _frames(10)
		hud._shop_panel.toggle()


func _ranked_draft() -> void:
	_host = Control.new()
	_host.theme = MetaUI.theme()
	MetaUI.fill(_host)
	root.add_child(_host)
	var prof := ProfileStore.new("user://baseline_profile.json", false)
	var st: Dictionary = prof.ranked_state()
	st["tier"] = 5
	st["div"] = 2
	st["stars"] = 3
	for i in range(6):
		if not (Ranked.tier_id(i) in st["reached"]):
			st["reached"].append(Ranked.tier_id(i))
	prof.data["gold"] = 40000
	for id in MetaData.hero_ids().slice(6, 9):
		prof.buy_hero(id)
	prof.data["mastery"] = {MetaData.hero_ids()[2]: 900, MetaData.hero_ids()[1]: 300}
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var lobby: Dictionary = MatchBuilder.make_lobby("ranked", SEED, "测试者", {"levels": Ranked.ai_levels_for(5, rng)})
	lobby["ranked"] = {"tier": 5, "div": 2, "stars": 1, "points": 0, "season": 1, "shield": false, "bans_per_team": Ranked.ban_count(5)}
	var s := MetaRankedDraftScreen.new()
	s.profile = prof
	s.lobby = lobby
	_host.add_child(s)
	s.time_scale = 6.0
	# fast-forward (deterministically, frame count is fixed by --fixed-fps) to the human's first ban turn
	var n := 0
	while not (s._is_my_turn() and s._current_kind() == "ban") and n < 4000:
		await process_frame
		n += 1
	s.time_scale = 0.0
