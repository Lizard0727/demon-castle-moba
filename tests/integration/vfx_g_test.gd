extends SceneTree
## NEXUS hero VFX (src/gameplay/vfx_ext_g.gd, VfxExtG): every g_* style is played once through SkillVfx.play with typical
## params, on high and on low effect quality. Checks: each style is handled by VfxExtG (no nova fallback), spawns nodes,
## and once its duration is over everything is freed again (arena fx children, VfxStyle live ground / particle counters).
## Run:   timeout 300 $G --headless --path . --script res://tests/integration/vfx_g_test.gd
## Shots: xvfb-run -a -s "-screen 0 1280x720x24" $G --rendering-driver opengl3 --path . --resolution 1280x720 \
##          --script res://tests/integration/vfx_g_test.gd -- --shots=build/shots/vfx_g
## Prints "N checks, M failures".

var arena = null
var checks = 0
var fails = 0
var shots = ""
var started = false


func _initialize():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.split("=")[1]
	Engine.time_scale = 1.0 if shots != "" else 3.0


func _process(_delta):
	if not started:
		started = true
		_run()
	return false


func _ok(label, cond, note = ""):
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL %-22s %s" % [label, note])


func _wait(secs):
	await create_timer(secs).timeout


## [style, params, seconds until it should be gone, shot delay]
func _cases(c: Vector3) -> Array:
	var f = Vector3(1, 0, 0)
	return [
		["g_hex_shield", {"center": c, "dir": f, "radius": 1.6, "dur": 1.5}, 1.5, 0.5],
		["g_hex_ripple", {"center": c + f * 1.6, "dir": -f}, 0.4, 0.12],
		["g_pulse_wave", {"from": c - f * 3.0, "to": c + f * 4.0, "width": 3.0, "dir": f}, 0.5, 0.18],
		["g_gravity_grid", {"center": c, "radius": 4.0, "dur": 2.0, "collapse_at": 1.6}, 2.1, 1.0],
		["g_gravity_pulse", {"center": c, "radius": 4.0}, 0.7, 0.2],
		["g_thruster", {"from": c - f * 4.0, "to": c + f * 3.0}, 0.6, 0.12],
		["g_shock_ring", {"center": c, "radius": 2.5}, 0.6, 0.15],
		["g_dome", {"center": c, "radius": 5.0, "dur": 2.0}, 2.1, 0.8],
		["g_dome_push", {"center": c, "radius": 5.0}, 0.6, 0.18],
		["g_core_flash", {"center": c}, 0.9, 0.15],
		["g_rift", {"center": c, "dir": f, "dur": 1.5}, 1.6, 0.6],
		["g_rift_line", {"from": c - f * 3.5, "to": c + f * 3.5, "dur": 0.25}, 0.4, 0.1],
		["g_rift_close", {"center": c}, 0.6, 0.15],
		["g_crescent", {"from": c - f * 3.0, "to": c + f * 4.0, "width": 3.0}, 0.6, 0.12],
		["g_phase", {"from": c - f * 3.0, "to": c + f * 3.0}, 0.6, 0.15],
		["g_lightband", {"from": c - f * 4.0, "to": c + f * 3.0, "width": 1.6}, 0.7, 0.12],
		["g_line_burst", {"center": c, "radius": 2.5}, 0.7, 0.1],
		["g_collapse", {"center": c, "radius": 4.0}, 1.4, 0.55],
		["g_chips", {"center": c}, 0.9, 0.2],
		["g_data_hit", {"center": c}, 0.6, 0.1],
		["g_data_field", {"center": c, "radius": 3.0, "dur": 2.0}, 2.1, 0.9],
		["g_glitch_ghost", {"center": c + f * 1.5, "dur": 1.5}, 1.6, 0.5],
		["g_glitch", {"center": c, "radius": 2.0}, 0.6, 0.12],
		["g_override", {"center": c, "radius": 6.5, "dur": 2.0}, 2.5, 1.0],
		["g_rule", {"center": c, "mode": "vector+area"}, 1.2, 0.4],
	]


func _fx_nodes() -> int:
	var n = 0
	for ch in arena.get_children():
		if ch is MeshInstance3D or ch is CPUParticles3D or ch is Sprite3D or ch is OmniLight3D:
			n += 1
	return n


func _run():
	arena = Arena.new()
	root.add_child(arena)
	await process_frame
	arena.start(str(GameData.heroes()[0].get("id", "")))
	await process_frame
	arena.wave_timer = 1.0e9
	for s in arena.slots:
		s["timer"] = 1.0e9
	var p = arena.player
	p.position = Vector3.ZERO
	p.global_position = Vector3.ZERO
	for h in arena.heroes:
		if h != p:
			h.remote_human = true
			h.global_position = Vector3(60, 0, 36 if h.team == 1 else -36)
	await _wait(1.0)
	var q0 = Settings.vfx_quality()
	if shots != "":
		await _shots()
	else:
		for q in [2, 0]:
			Settings.set_value("vfx_quality", q)
			await _pass(q)
	Settings.set_value("vfx_quality", q0)
	_ok("unknown style", not VfxExtG.play(arena, "g_nope", Color.WHITE, Color.WHITE, {"center": Vector3.ZERO}))
	_ok("foreign style", not VfxExtG.play(arena, "star_core", Color.WHITE, Color.WHITE, {"center": Vector3.ZERO}))
	print("%d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _pass(q: int) -> void:
	var base = _fx_nodes()
	var g0 = VfxStyle.live_ground
	var p0 = VfxStyle.live_particles
	var c = Vector3(1.0, 0, 0.5)
	var longest = 0.0
	for e in _cases(c):
		var before = _fx_nodes()
		var handled = VfxExtG.play(arena, e[0], Color.WHITE, Color.WHITE, e[1])
		_ok("q%d %s handled" % [q, e[0]], handled)
		await process_frame
		await process_frame
		_ok("q%d %s spawned" % [q, e[0]], _fx_nodes() > before, "nodes %d -> %d" % [before, _fx_nodes()])
		await _wait(float(e[2]) + 0.3)
		SkillVfx.play(arena, e[0], Color.WHITE, e[1])   # the real entry point (mirror tap + fog check + Juice)
		longest = maxf(longest, float(e[2]))
		await _wait(float(e[2]) + 0.3)
	await _wait(1.0)
	_ok("q%d nodes freed" % q, _fx_nodes() <= base, "nodes %d (base %d)" % [_fx_nodes(), base])
	_ok("q%d ground released" % q, VfxStyle.live_ground <= g0, "live_ground %d (base %d)" % [VfxStyle.live_ground, g0])
	_ok("q%d particles released" % q, VfxStyle.live_particles <= p0, "live_particles %d (base %d)" % [VfxStyle.live_particles, p0])
	print("  quality %d: %d styles played, peak cleanup ok=%s" % [q, _cases(c).size(), str(fails == 0)])


func _shots() -> void:
	Settings.set_value("vfx_quality", 2)
	var c = arena.player.global_position + Vector3(0, 0, -2.0)
	arena.cam_free = true
	arena.cam_free_pos = arena.player.global_position + Vector3(0, 0, -1.5)
	DirAccess.make_dir_recursive_absolute(shots)
	await _wait(0.5)
	for e in _cases(c):
		var st: String = e[0]
		var prm: Dictionary = e[1]
		if st == "g_hex_ripple":   # the ripple shows on a standing shield
			VfxExtG.play(arena, "g_hex_shield", Color.WHITE, Color.WHITE, {"center": c, "dir": Vector3(1, 0, 0), "radius": 1.6, "dur": 0.8})
			await _wait(0.3)
		if st == "g_rift_line":    # the line runs between two tears, re-issued every 0.2 s
			for k in [-1.0, 1.0]:
				VfxExtG.play(arena, "g_rift", Color.WHITE, Color.WHITE, {"center": c + Vector3(3.5 * k, 0, 0), "dir": Vector3(0, 0, 1), "dur": 1.2})
			await _wait(0.3)
		if st == "g_gravity_pulse":
			VfxExtG.play(arena, "g_gravity_grid", Color.WHITE, Color.WHITE, {"center": c, "radius": 4.0, "dur": 1.0, "collapse_at": 0.45})
			await _wait(0.45)
		if st == "g_dome_push":
			VfxExtG.play(arena, "g_dome", Color.WHITE, Color.WHITE, {"center": c, "radius": 5.0, "dur": 1.2})
			await _wait(0.6)
		SkillVfx.play(arena, st, Color.WHITE, prm)
		await _wait(float(e[3]))
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots, st])
		print("  shot %s" % st)
		await _wait(float(e[2]) + 0.3)
