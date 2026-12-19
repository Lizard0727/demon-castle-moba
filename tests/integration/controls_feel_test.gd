extends SceneTree
## Handling feel (docs/controls.md, docs/hit-feel.md): attack-move (A + click / Shift + right click: target near the
## cursor, first enemy on the way, cancel rules, host "amove" command, client intent), hold-to-move re-issue, soft hero
## separation (gentle, no wall push, dashing heroes fixed), visual-only hit stop (Engine.time_scale untouched, setting),
## edge pan only when enabled. Headless.
## Run:  timeout 200 $G --headless --path . --script res://tests/integration/controls_feel_test.gd

var fails := 0
var checks := 0
var started := false
var arena = null
var hud = null


class FakeClient extends ClientArena:
	var sent: Array = []

	func net_send(cmd):
		sent.append(cmd)


func _process(_d) -> bool:
	if not started:
		started = true
		_run()
	return false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL: ", msg)


func _frames(n: int = 3) -> void:
	for i in range(n):
		await process_frame


func _wait(secs: float) -> void:
	await create_timer(secs).timeout


func _key(code: int, pressed: bool) -> void:
	var ev = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _press(code: int) -> void:
	_key(code, true)
	await _frames(2)
	_key(code, false)
	await _frames(1)


func _mouse(btn: int, p: Vector2, pressed: bool = true, shift := false) -> void:
	var ev = InputEventMouseButton.new()
	ev.button_index = btn
	ev.position = root.get_final_transform() * p
	ev.global_position = ev.position
	ev.pressed = pressed
	ev.shift_pressed = shift
	ev.button_mask = (1 << (btn - 1)) if pressed else 0
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _click(btn: int, p: Vector2, shift := false) -> void:
	_mouse(btn, p, true, shift)
	await _frames(1)
	_mouse(btn, p, false, shift)
	await _frames(2)


func _scr(w: Vector3) -> Vector2:
	return arena.camera.unproject_position(w)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Parks every hero except `keep` far apart in their fountains' direction so they do not interfere.
func _park(list: Array, keep: Array) -> void:
	var i = 0
	for h in arena.heroes:
		if h in keep:
			continue
		h.process_mode = Node.PROCESS_MODE_DISABLED
		h.global_position = Vector3(-40.0 + i * 4.0, 0, 34.0)
		i += 1


func _run() -> void:
	# --- settings / key binding
	_check(Settings.ACTIONS.has("attack_move") and int(Settings.ACTIONS["attack_move"][1]) == KEY_A, "attack_move action defaults to A")
	var a_users = []
	for a in Settings.ACTIONS.keys():
		if int(Settings.ACTIONS[a][1]) == KEY_A:
			a_users.append(a)
	_check(a_users == ["attack_move"], "A is bound to nothing else by default (%s)" % [a_users])
	_check(Settings.DEFAULTS.get("hit_stop", null) == true, "命中停顿 defaults on")
	_check(Settings.DEFAULTS.get("cam_edge_pan", null) == false, "镜头贴边滚动 defaults off")
	Settings.set_value("control_scheme", "lol")
	Settings.set_value("auto_learn", false)
	Settings.set_value("smart_cast", true)
	Settings.set_value("hit_stop", true)
	Settings.set_value("cam_edge_pan", false)
	arena = load("res://src/gameplay/arena.gd").new()
	root.add_child(arena)
	arena.start("harold")
	hud = load("res://src/ui/hud.gd").new()
	root.add_child(hud)
	hud.setup(arena)
	await _frames(8)
	var p = arena.player
	p.level = 6
	p.sanity = 100.0
	p.global_position = Vector3(0, 0, 0)
	var enemies = []
	for h in arena.heroes:
		if h.team != p.team:
			enemies.append(h)
	var e1 = enemies[0]
	var e2 = enemies[1]
	_park(arena.heroes, [p, e1, e2])
	for h in arena.heroes:
		if h != p:
			h.max_hp = 1.0e7   # nothing dies (and respawns) in the middle of a check
			h.hp = h.max_hp
	e1.process_mode = Node.PROCESS_MODE_DISABLED
	e2.process_mode = Node.PROCESS_MODE_DISABLED
	e1.global_position = Vector3(4, 0, -2.5)
	e2.global_position = Vector3(4, 0, 2.5)
	arena.cam_peek(Vector3(2, 0, 0))   # fixed camera, so screen <-> ground stays put
	await _wait(0.6)
	arena.update_vision()
	_check(e1.visible_to(p) and e2.visible_to(p), "test enemies are visible")

	# --- attack-move: A then left click near an enemy -> that enemy (nearest to the cursor)
	arena.cursor_override = _scr(Vector3(4.5, 0, 1.8))
	await _press(KEY_A)
	_check(arena.amove_pending, "A starts a pending attack-move")
	await _frames(2)
	_check(arena._amove_hint != null and arena._amove_hint.visible, "cursor ring shown while A is pending")
	await _click(MOUSE_BUTTON_LEFT, _scr(Vector3(4.5, 0, 1.8)))
	_check(not arena.amove_pending, "the click consumes the pending A")
	_check(p.attack_target == e2, "A + click near an enemy attacks the one nearest to the cursor")
	_check(arena._amove_hint == null or not arena._amove_hint.visible, "ring hidden after the click")
	await _click(MOUSE_BUTTON_LEFT, _scr(Vector3(0, 0, -6)))   # plain walk (lol left click)
	_check(p.attack_target == null and p.amove_point == null, "a plain move clears attack / attack-move")
	# cancel rules
	await _press(KEY_A)
	await _press(KEY_ESCAPE)
	_check(not arena.amove_pending, "Esc cancels a pending A")
	await _press(KEY_A)
	await _press(KEY_X)
	_check(not arena.amove_pending, "X (cancel_cast) cancels a pending A")
	await _press(KEY_A)
	await _click(MOUSE_BUTTON_RIGHT, _scr(Vector3(-2, 0, -2)))
	_check(not arena.amove_pending and p.amove_point == null and p.move_target != null, "right click cancels A and is a normal order")
	# --- attack-move on the ground: walks and attacks the first enemy that comes into range on the way
	p.global_position = Vector3(-12, 0, -2.5)
	e2.global_position = Vector3(30, 0, -30)
	p.attack_target = null
	p.move_target = null
	arena.update_vision()
	await _press(KEY_A)
	var goal = Vector3(12, 0, -2.5)
	await _click(MOUSE_BUTTON_LEFT, _scr(goal))
	_check(p.amove_point != null and p.attack_target == null and p.move_target == null, "A + click on empty ground = attack-move order")
	var hit_e1 = false
	for i in 40:
		await _wait(0.05)
		if p.attack_target == e1:
			hit_e1 = true
			break
	_check(hit_e1, "attack-move acquires the first enemy in range on the way (got %s)" % [p.attack_target])
	_check(p.amove_point != null, "the attack-move goal is kept while fighting")
	_check(_flat(p.global_position, e1.global_position) <= p.atk_range + e1.radius + 1.2, "acquired once in attack range")
	# the target is gone (died / out of sight) -> walking on to the goal
	e1.global_position = Vector3(30, 0, 30)
	p.attack_target = null
	var x0 = p.global_position.x
	await _wait(0.5)
	_check(p.attack_target == null, "nothing else in range: no target")
	_check(p.global_position.x > x0 + 0.5, "resumes walking toward the attack-move goal")
	# Shift + right click = attack-move at once
	p.global_position = Vector3(0, 0, 0)
	await _click(MOUSE_BUTTON_RIGHT, _scr(Vector3(-6, 0, -4)), true)
	_check(p.amove_point != null and _flat(p.amove_point, Vector3(-6, 0, -4)) < 0.3 and p.attack_target == null, "Shift + right click = attack-move")
	await _press(KEY_S)
	_check(p.amove_point == null and p.move_target == null, "S stops an attack-move")
	# classic scheme: A + left click works the same
	Settings.set_value("control_scheme", "classic")
	await _press(KEY_A)
	await _click(MOUSE_BUTTON_LEFT, _scr(Vector3(-5, 0, 3)))
	_check(p.amove_point != null, "classic scheme: A + left click = attack-move")
	Settings.set_value("control_scheme", "lol")
	order_stop_all(p)

	# --- host command + client intent (network)
	var nh = NetHost.new()
	nh.arena = arena
	e2.remote_human = true
	arena.hero_by_slot[77] = e2
	e2.global_position = Vector3(-10, 0, 10)
	nh._on_command(77, {"t": "amove", "p": Vector3(-14, 0, 12)})
	_check(e2.amove_point != null and _flat(e2.amove_point, arena.clamp_point(Vector3(-14, 0, 12))) < 0.05, "host: amove command sets the remote hero's attack-move goal")
	nh._on_command(77, {"t": "move", "p": Vector3(-12, 0, 12)})
	_check(e2.amove_point == null and e2.move_target != null, "host: a move command replaces the attack-move")
	nh._on_command(77, {"t": "amove", "p": Vector3(-14, 0, 12)})
	nh._on_command(77, {"t": "stop"})
	_check(e2.amove_point == null and e2.move_target == null, "host: stop clears the attack-move")
	e2.remote_human = false
	arena.hero_by_slot.erase(77)
	nh.free()
	var fc = FakeClient.new()
	p.move_target = null
	p.attack_target = null
	p.amove_point = Vector3(8, 0, 8)
	fc._player_intent(p)
	_check(fc.sent.size() == 1 and fc.sent[0].get("t", "") == "amove", "client: attack-move becomes one amove command (%s)" % [fc.sent])
	fc._player_intent(p)
	_check(fc.sent.size() == 1, "client: no repeat while unchanged")
	p.amove_point = null
	fc._player_intent(p)
	_check(fc.sent.size() == 2 and fc.sent[1].get("t", "") == "stop", "client: clearing it sends stop")
	fc.free()

	# --- hold-to-move: the walk button held re-issues the move toward the cursor; release stops re-issuing
	p.global_position = Vector3(0, 0, 0)
	var ga = Vector3(-6, 0, -3)
	var gb = Vector3(-6, 0, 4)
	arena.cursor_override = _scr(ga)
	_mouse(MOUSE_BUTTON_LEFT, _scr(ga), true)
	await _frames(2)
	_check(p.move_target != null and _flat(p.move_target, ga) < 0.5, "press = walk order")
	_check(arena._hold_btn == MOUSE_BUTTON_LEFT, "walk press starts a hold")
	arena.cursor_override = _scr(gb)
	await _wait(0.3)
	_check(p.move_target != null and _flat(p.move_target, gb) < 0.6, "holding: the order follows the cursor (%s)" % [p.move_target])
	_mouse(MOUSE_BUTTON_LEFT, _scr(gb), false)
	await _frames(2)
	_check(arena._hold_btn == 0, "release ends the hold")
	arena.cursor_override = _scr(ga)
	await _wait(0.3)
	_check(p.move_target == null or _flat(p.move_target, gb) < 0.6, "after release the last goal is kept (no re-issue)")
	# throttle: count orders during a 1 s hold while the cursor moves every frame
	var orders := [0]
	var last = [null]
	p.global_position = Vector3(0, 0, 0)
	_mouse(MOUSE_BUTTON_LEFT, _scr(Vector3(-5, 0, 0)), true)
	var t_end = Time.get_ticks_msec() + 1000
	var k = 0
	while Time.get_ticks_msec() < t_end:
		k += 1
		arena.cursor_override = _scr(Vector3(-5, 0, -4 + float(k % 80) * 0.1))
		await process_frame
		if p.move_target != last[0]:
			last[0] = p.move_target
			orders[0] += 1
	_mouse(MOUSE_BUTTON_LEFT, Vector2.ZERO, false)
	await _frames(2)
	_check(orders[0] >= 5 and orders[0] <= 13, "hold re-issue is throttled to ~0.1 s (%d orders in 1 s)" % orders[0])
	# holding the right button (lol: attacks) over an enemy: attacks it and does not keep cancelling the attack
	e2.global_position = Vector3(-3, 0, 0)
	arena.update_vision()
	p.global_position = Vector3(0, 0, 0)
	arena.cursor_override = _scr(Vector3(0, 0, 4))
	_mouse(MOUSE_BUTTON_RIGHT, _scr(Vector3(0, 0, 4)), true)
	await _frames(2)
	_check(p.move_target != null and p.attack_target == null, "right press on ground walks")
	arena.cursor_override = _scr(e2.global_position)
	await _wait(0.25)
	_check(p.attack_target == e2, "holding over an enemy switches to attacking it")
	var kept = true
	for i in 8:
		arena.cursor_override = _scr(e2.global_position + Vector3(0.3 * (i % 3), 0, 0.2))
		await _wait(0.05)
		if p.attack_target != e2:
			kept = false
	_check(kept, "holding near the attacked enemy keeps attacking (no move re-issue)")
	_mouse(MOUSE_BUTTON_RIGHT, Vector2.ZERO, false)
	await _frames(2)
	order_stop_all(p)
	arena.cursor_override = null

	# --- soft hero separation
	var allies = []
	for h in arena.heroes:
		if h.team == p.team and h != p:
			allies.append(h)
	var h1 = allies[0]
	var h2 = enemies[2]
	var spot = Vector3(-20, 0, 0)
	if arena.terrain != null and arena.terrain.near_obstacle(spot):
		spot = Vector3(-24, 0, 2)
	h1.global_position = spot
	h2.global_position = spot
	var md = (h1.radius + h2.radius) * float(arena.balance["hero_separation"]["dist_mult"])
	await _wait(0.12)
	var d_early = _flat(h1.global_position, h2.global_position)
	var vmax = float(arena.balance["hero_separation"]["max_speed"])
	_check(d_early > 0.01 and d_early < md, "stacked heroes start to part, gently (%.2f after 0.12 s)" % d_early)
	_check(d_early <= 2.0 * vmax * 0.2 + 0.05, "push speed stays small (<= max_speed per hero)")
	await _wait(1.0)
	var d_late = _flat(h1.global_position, h2.global_position)
	_check(d_late >= md * 0.9, "after ~1 s they no longer overlap (%.2f / %.2f)" % [d_late, md])
	_check(d_late <= md + 0.3, "no overshoot / hard shove (%.2f)" % d_late)
	# a dashing hero is not moved, the other takes the push
	h1.global_position = spot
	h2.global_position = spot + Vector3(0.3, 0, 0)
	h1._disp_left = 5.0
	h1._disp_vel = Vector3.ZERO
	await _wait(0.5)
	_check(_flat(h1.global_position, spot) < 0.001, "dashing / displaced hero is not pushed")
	_check(_flat(h2.global_position, spot) > 0.5, "the other hero is pushed instead")
	h1._disp_left = 0.0
	# no wall push: two heroes against an obstacle
	var wall_ok = true
	var ob = null
	if arena.terrain != null:
		for o in arena.terrain.obstacles:
			if int(o.get("k", -1)) == 0 and float(o.get("r", 0.0)) > 0.8:
				ob = o
				break
	if ob != null:
		var c = Vector3(ob["a"].x, 0, ob["a"].y)
		var r = float(ob["r"])
		var n = Vector3(1, 0, 0)
		h1.global_position = arena.clamp_point(c + n * (r + 0.55))
		h2.global_position = arena.clamp_point(c + n * (r + 0.9))
		for i in 20:
			await _wait(0.05)
			if arena.terrain.is_blocked(h1.global_position) or arena.terrain.is_blocked(h2.global_position):
				wall_ok = false
		_check(wall_ok, "separation never pushes a hero into an obstacle")
		_check(_flat(h1.global_position, h2.global_position) >= md * 0.85, "they still part along the wall")
	else:
		_check(false, "no circle obstacle found for the wall check")
	# puppets are never moved by the client
	var ca = FakeClient.new()
	_check(ca.is_client, "client arena flag")
	ca.free()
	h1.global_position = Vector3(30, 0, -30)
	h2.global_position = Vector3(34, 0, -30)

	# --- hit stop: visual only (the target runs its visuals: stunned so its AI stays put)
	e2.global_position = Vector3(1.2, 0, 0)
	e2.stun_left = 99.0
	e2.process_mode = Node.PROCESS_MODE_INHERIT
	p.global_position = Vector3(0, 0, 0)
	Engine.time_scale = 1.0
	var el0 = arena.elapsed
	var anim_t0 = p._anim.t if p._anim != null else 0.0
	CombatFx.hit_stop(arena, 0.12, e2)
	_check(Engine.time_scale == 1.0, "hit stop does not touch Engine.time_scale")
	_check(p.vis_hold > 0.0 and e2.vis_hold > 0.0, "hit stop holds the player's and the target's sprites")
	_check(e2._flash > 0.0, "target keeps its hit flash")
	_check(arena._kick_hold > 0.0, "camera kick is held")
	await _frames(1)
	var anim_t1 = p._anim.t if p._anim != null else 0.0
	await _wait(0.05)
	if p._anim != null:
		_check(absf(p._anim.t - anim_t1) < 0.0001, "player pose frozen during the hold")
	_check(Engine.time_scale == 1.0, "time scale still 1 during the hold")
	await _wait(0.2)
	_check(arena.elapsed - el0 > 0.2, "the simulation keeps running (elapsed %.3f)" % (arena.elapsed - el0))
	_check(p.vis_hold <= 0.0 and e2.vis_hold <= 0.0, "hold ends")
	if p._anim != null:
		var a2 = p._anim.t
		await _wait(0.1)
		_check(p._anim.t > a2, "pose animates again after the hold")
	# the player's hit through Juice: same rule, still no time scale change
	Juice.hit(arena, e2, p, 150.0)
	_check(Engine.time_scale == 1.0 and e2.vis_hold > 0.0, "Juice.hit by the player: visual hold only")
	await _wait(0.2)
	Settings.set_value("hit_stop", false)
	CombatFx.hit_stop(arena, 0.12, e2)
	_check(p.vis_hold <= 0.0 and e2.vis_hold <= 0.0 and arena._kick_hold <= 0.0, "setting off: no hit stop")
	Settings.set_value("hit_stop", true)
	_check(Engine.time_scale == 1.0, "time scale untouched at the end")
	e2.process_mode = Node.PROCESS_MODE_DISABLED
	var _u = anim_t0

	# --- edge pan
	arena.cam_recenter()
	var rect = arena.get_viewport().get_visible_rect()
	arena.cursor_override = rect.get_center()   # the per-frame edge pan reads this cursor: keep it away from the edges
	var left_edge = Vector2(rect.position.x + 1.0, rect.get_center().y)
	Settings.set_value("cam_edge_pan", false)
	_check(arena.tick_edge_pan(0.1, left_edge) == Vector2.ZERO and not arena.cam_detached(), "edge pan off by default: nothing moves")
	Settings.set_value("cam_edge_pan", true)
	_check(arena.tick_edge_pan(0.1, rect.get_center()) == Vector2.ZERO and not arena.cam_detached(), "edge pan on: centre of the screen does nothing")
	var before = arena.camera_target().global_position
	var dir = arena.tick_edge_pan(0.1, left_edge)
	_check(dir == Vector2(-1, 0), "edge pan on: left edge pans left")
	_check(arena.cam_detached() and arena.cam_free_pos.x < before.x - 0.5, "camera detaches and moves (%.2f -> %.2f)" % [before.x, arena.cam_free_pos.x])
	var x1 = arena.cam_free_pos.x
	Settings.set_value("cam_sensitivity", 3.0)
	arena.tick_edge_pan(0.1, left_edge)
	var fast = x1 - arena.cam_free_pos.x
	Settings.set_value("cam_sensitivity", 1.0)
	var x2 = arena.cam_free_pos.x
	arena.tick_edge_pan(0.1, left_edge)
	var slow = x2 - arena.cam_free_pos.x
	_check(fast > slow * 2.0, "edge pan speed scales with 视角灵敏度 (%.2f vs %.2f)" % [fast, slow])
	Settings.set_value("cam_sensitivity", Settings.DEFAULTS["cam_sensitivity"])
	var br = arena.tick_edge_pan(0.1, Vector2(rect.end.x - 1.0, rect.end.y - 1.0))
	_check(br == Vector2(1, 1), "corner pans diagonally")
	_check(arena.tick_edge_pan(0.1, Vector2(-30, rect.get_center().y)) == Vector2.ZERO, "mouse outside the window: no pan")
	await _press(KEY_SPACE)
	_check(not arena.cam_detached(), "Space returns the camera to the hero")
	arena.cam_set_locked(true)
	_check(arena.tick_edge_pan(0.1, left_edge) == Vector2.ZERO and not arena.cam_detached(), "locked camera (Y): no edge pan")
	arena.cam_set_locked(false)
	Settings.set_value("cam_edge_pan", false)
	arena.cursor_override = null

	print("controls_feel_test: %d checks, %d failures" % [checks, fails])
	quit(1 if fails > 0 else 0)


func order_stop_all(p) -> void:
	p.attack_target = null
	p.move_target = null
	p.amove_point = null
	arena.cancel_attack_move()
