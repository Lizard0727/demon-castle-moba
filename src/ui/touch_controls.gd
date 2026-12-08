class_name TouchControls
extends Control
## On-screen controls for phones / tablets (docs/mobile.md). Added by Hud when TouchMode.enabled().
##
##  - left: floating virtual joystick (move). Tapping the ground / an enemy still works like a mouse click.
##  - right cluster: big attack button (auto target, hold = keep attacking), four skill buttons with cooldown rings
##    (quick tap = cast at the auto target, press + drag = aim, release = cast, drag back onto the button = cancel),
##    "+" skill point buttons, two summoner spells, recall.
##  - top row: shop, ping, scoreboard, pause, chat, command map. Top right: recommended-item cells (tap = buy).
##    Minimap: tap = walk there, hold = ping.
##  - long press (0.45 s) on any button shows its tooltip instead of triggering it.
##
## Every order goes through the same Arena / Unit paths as mouse and keyboard (Arena.order_move / order_attack /
## order_ground, Unit.cast_skill / cast_spell / start_recall / learn_skill, Hud shop + ping code), so online clients
## (ClientArena) send the same net commands.
##
## Touch routing: all hit testing is done here from InputEventScreenTouch / ScreenDrag (so several fingers work at
## once). Godot additionally emulates a mouse click for the first finger; events that start on one of our controls are
## swallowed (`_input` + set_input_as_handled) so the emulated click never also moves the hero or presses a GUI
## button underneath (no double fire). With `--touch` on a desktop the left mouse button acts as finger 99.

const LONG_PRESS := 0.45
const AIM_R := 120.0          ## drag distance (units * scale) for full aim length
const AIM_DEAD := 26.0        ## drag distance before a press becomes aiming
const JOY_R := 84.0
const JOY_DEAD := 0.2
const MOUSE_IDX := 99

var hud = null
var arena = null
var player = null
var s := 1.0                  ## button scale (TouchMode.scale())
var op := 0.85                ## opacity

var _font: Font = null
var _icons := {}              ## skill index -> Texture2D
var _btn := {}                ## id -> {c: Vector2, r: float, label: String}
var _fingers := {}            ## index -> state Dictionary of a touch that started on one of our controls
var _mouse_idx := -1          ## finger Godot emulates the mouse from (first pressed, until released)
var _swallow_mouse := false   ## the emulated mouse press that is currently down started on a control
var _ping_armed := false
var _t := 0.0
# joystick
var _joy_idx := -1
var _joy_origin := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _joy_moving := false
var _joy_dir := Vector3.ZERO
var _joy_last_t := -10.0
var _last_dir := Vector3.ZERO  ## last movement direction (auto-aim fallback)
# attack hold
var _atk_idx := -1
var _atk_next := 0.0
var _vs := Vector2(1280, 720)
var _ins := Vector4.ZERO


func setup(p_hud, p_arena) -> void:
	hud = p_hud
	arena = p_arena
	player = arena.player
	_font = load(GameData.FONT_PATH)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	z_index = 20
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var hid = str(player.hero_data["id"])
	for i in range(player.skills.size()):
		var key = str(player.skills[i]["data"]["key"])
		var path = "res://assets/art/skill_%s_%s.png" % [hid, key]
		if ResourceLoader.exists(path):
			_icons[i] = load(path)
	_relayout()


# ------------------------------------------------------------------------------------------------ layout

func _relayout() -> void:
	s = TouchMode.scale()
	op = clampf(float(Settings.get_value("touch_opacity")), 0.3, 1.0)
	_vs = get_viewport_rect().size
	_ins = TouchMode.safe_insets(get_viewport())
	var cx = _vs.x * 0.5
	var right = _vs.x - _ins.z
	var bottom = _vs.y - _ins.w
	var c = Vector2(right - 116.0 * s, bottom - 110.0 * s)
	_btn.clear()
	_put("attack", c, 56.0 * s, "攻击")
	_put("skill_0", c + Vector2(-157, 51) * s, 40.0 * s, "Q")
	_put("skill_1", c + Vector2(-153, -62) * s, 40.0 * s, "W")
	_put("skill_2", c + Vector2(-77, -146) * s, 40.0 * s, "E")
	_put("skill_3", c + Vector2(34, -161) * s, 42.0 * s, "R")
	_put("spell_0", c + Vector2(-161, -206) * s, 30.0 * s, "D")
	_put("spell_1", c + Vector2(-45, -258) * s, 30.0 * s, "F")
	_put("recall", c + Vector2(-240, -107) * s, 30.0 * s, "回城")
	for i in range(4):
		var sb = _btn["skill_%d" % i]
		_put("plus_%d" % i, sb["c"] + Vector2(sb["r"] * 0.78, -sb["r"] * 0.86), 26.0 * s, "+")
	var ty = _ins.y + 40.0 * s
	var u = 60.0 * s
	_put("shop", Vector2(cx - 230.0 * s, ty), 27.0 * s, "商店")
	_put("ping", Vector2(cx - 230.0 * s - u, ty), 27.0 * s, "信号")
	_put("score", Vector2(cx - 230.0 * s - 2.0 * u, ty), 27.0 * s, "战绩")
	_put("pause", Vector2(cx + 230.0 * s, ty), 27.0 * s, "暂停")
	_put("chat", Vector2(cx + 230.0 * s + u, ty), 27.0 * s, "聊天")
	_put("map", Vector2(cx + 230.0 * s + 2.0 * u, ty), 27.0 * s, "指挥")
	_put("spectate", Vector2(cx, bottom - 110.0 * s), 30.0 * s, "观战 ▶")


func _put(id: String, c: Vector2, r: float, label: String) -> void:
	_btn[id] = {"c": c, "r": r, "label": label}


## Centre of a control in viewport coordinates (tests drive synthetic touches with it).
func button_center(id: String) -> Vector2:
	return _btn[id]["c"] if _btn.has(id) else Vector2.ZERO


func button_radius(id: String) -> float:
	return float(_btn[id]["r"]) if _btn.has(id) else 0.0


## Joystick: where a drag starts (centre of the idle ring) and its zone.
func joystick_home() -> Vector2:
	return Vector2(_ins.x + 190.0 * s, _vs.y - _ins.w - 170.0 * s)


func _joy_zone() -> Rect2:
	var home = joystick_home()
	return Rect2(Vector2(0, home.y - 150.0 * s), Vector2(home.x + 190.0 * s, _vs.y - (home.y - 150.0 * s)))


## All ids of the on-screen buttons that are visible right now.
func visible_buttons() -> Array:
	var out = []
	for id in _btn.keys():
		if _button_visible(id):
			out.append(id)
	return out


func _button_visible(id: String) -> bool:
	if player == null or not is_instance_valid(player) or arena.finished:
		return false
	if _modal_open():
		return false
	var dead = player.dead
	if hud._events != null and hud._events.is_scoreboard_open():
		return id == "score"
	if id == "spectate":
		return dead
	if dead:
		return id in ["shop", "score", "pause", "chat", "map"]
	if id.begins_with("plus_"):
		return player.can_learn(int(id.substr(5)))
	if id.begins_with("spell_"):
		return int(id.substr(6)) < player.spells.size()
	if id.begins_with("skill_"):
		return int(id.substr(6)) < player.skills.size()
	if id == "chat" and hud._events == null:
		return false
	return true


func _modal_open() -> bool:
	if hud._shop_panel != null and hud._shop_panel.is_open():
		return true
	if hud._skill_panel != null and hud._skill_panel.visible:
		return true
	if hud._events != null and (hud._events.is_map_open() or hud._events.is_chat_open()):
		return true
	if hud._pause != null and hud._pause.is_open():
		return true
	if hud._buffs != null and hud._buffs.is_popup_open():
		return true
	return false


# ------------------------------------------------------------------------------------------------ hit testing

## What is under `pos`? {} = nothing of ours (the tap belongs to the world / GUI), else {kind, id}.
func _hit_test(pos: Vector2) -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {}
	# buttons: smaller ones first so the "+" badges win over the skill button they overlap
	var order = []
	for id in _btn.keys():
		if _button_visible(id):
			order.append(id)
	order.sort_custom(func(a, b): return _btn[a]["r"] < _btn[b]["r"])
	for id in order:
		var b = _btn[id]
		if pos.distance_to(b["c"]) <= float(b["r"]) + 4.0 * s:
			return {"kind": "btn", "id": id}
	if hud._events != null and hud._events.is_scoreboard_open():
		return {}
	if _modal_open() or arena.finished:
		return {}
	if hud._recommend != null and hud._recommend.visible:
		for i in range(hud._recommend._cells.size()):
			var c = hud._recommend._cells[i]
			if c.get_global_rect().grow(4.0).has_point(pos):
				return {"kind": "rec", "id": i}
	if hud._minimap != null and hud._minimap.visible and hud._minimap.get_global_rect().has_point(pos):
		return {"kind": "minimap"}
	if player.dead:
		return {}
	if _ping_armed:
		return {"kind": "ping_world"}
	if _joy_zone().has_point(pos):
		return {"kind": "joy"}
	return {}


# ------------------------------------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	if player == null or arena == null:
		return
	if event is InputEventScreenTouch:
		var idx = event.index
		if event.pressed:
			if _mouse_idx == -1:
				_mouse_idx = idx
			_begin(idx, event.position)
		else:
			_finish(idx, event.position)
			if idx == _mouse_idx:
				_mouse_idx = -1
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.device == InputEvent.DEVICE_ID_EMULATION or not TouchMode.mouse_stands_in():
			# mouse press emulated from a touch (or a real mouse while real touch is active): swallow when it began on us
			if event.pressed:
				_swallow_mouse = not _hit_test(event.position).is_empty() or _fingers.has(_mouse_idx)
			if _swallow_mouse:
				get_viewport().set_input_as_handled()
			if not event.pressed:
				_swallow_mouse = false
		else:
			# desktop `--touch`: the mouse is finger 99
			if event.pressed:
				if _begin(MOUSE_IDX, event.position):
					get_viewport().set_input_as_handled()
			elif _fingers.has(MOUSE_IDX):
				_finish(MOUSE_IDX, event.position)
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			if _swallow_mouse:
				get_viewport().set_input_as_handled()
		elif TouchMode.mouse_stands_in() and _fingers.has(MOUSE_IDX):
			_drag(MOUSE_IDX, event.position)
			get_viewport().set_input_as_handled()


func _begin(idx: int, pos: Vector2) -> bool:
	var h = _hit_test(pos)
	if h.is_empty():
		return false
	var st = {"kind": h["kind"], "id": h.get("id", ""), "p0": pos, "pos": pos, "t0": _t, "aim": false, "tip": false, "done": false}
	_fingers[idx] = st
	match h["kind"]:
		"joy":
			if _joy_idx == -1:
				_joy_idx = idx
				_joy_origin = pos
				_joy_pos = pos
			else:
				_fingers.erase(idx)
				return false
		"ping_world":
			_ping_armed = false
			var gp = arena.ground_point(pos)
			if gp != null and hud._events != null:
				hud._events.send_command(gp, "danger")
			st["done"] = true
		"btn":
			var id = str(h["id"])
			if id == "attack":
				_atk_idx = idx
				_attack_press()
			elif id.begins_with("plus_"):
				pass
		"minimap":
			pass
	return true


func _drag(idx: int, pos: Vector2) -> void:
	if not _fingers.has(idx):
		return
	var st = _fingers[idx]
	st["pos"] = pos
	if st["kind"] == "joy" and idx == _joy_idx:
		_joy_pos = pos
	elif st["kind"] == "btn":
		var id = str(st["id"])
		if (id.begins_with("skill_") or id.begins_with("spell_")) and not st["tip"]:
			var moved = pos.distance_to(_btn[id]["c"]) if false else pos.distance_to(st["p0"])
			if moved > AIM_DEAD * s:
				st["aim"] = true
				_clear_tip(st)


func _finish(idx: int, pos: Vector2) -> void:
	if not _fingers.has(idx):
		return
	var st = _fingers[idx]
	_fingers.erase(idx)
	st["pos"] = pos
	if st["tip"]:
		_clear_tip(st)
		return
	match st["kind"]:
		"joy":
			if idx == _joy_idx:
				_joy_idx = -1
				if _joy_moving:
					arena.order_stop()
				_joy_moving = false
		"btn":
			_release_button(str(st["id"]), st, pos)
		"rec":
			if hud._recommend._cells[int(st["id"])].get_global_rect().grow(8.0).has_point(pos):
				hud._recommend.buy_index(int(st["id"]))
		"minimap":
			if not st["done"]:
				_minimap_to(pos, false)
	if idx == _atk_idx:
		_atk_idx = -1


func _inside(id: String, pos: Vector2) -> bool:
	return pos.distance_to(_btn[id]["c"]) <= float(_btn[id]["r"]) * 1.35 + 6.0 * s


func _release_button(id: String, st: Dictionary, pos: Vector2) -> void:
	if id == "attack" or not _button_visible(id):
		return
	if id.begins_with("skill_"):
		var i = int(id.substr(6))
		var aim = st["aim"]
		if aim and _inside(id, pos) and pos.distance_to(_btn[id]["c"]) < AIM_DEAD * s:
			return   # dragged back onto the button: cancel
		_cast_skill(i, (pos - _btn[id]["c"]) if aim else Vector2.ZERO)
	elif id.begins_with("spell_"):
		var i2 = int(id.substr(6))
		_cast_spell(i2, (pos - _btn[id]["c"]) if st["aim"] else Vector2.ZERO)
	elif not _inside(id, pos):
		return   # slid off the button: no action
	elif id.begins_with("plus_"):
		var k = int(id.substr(5))
		if player.learn_skill(k):
			arena.sfx("level_up")
	else:
		match id:
			"recall":
				if player.recall_left > 0.0:
					player.cancel_recall()
				else:
					player.start_recall()
			"shop":
				hud._shop_panel.toggle()
				arena.sfx("click")
			"ping":
				_ping_armed = not _ping_armed
				hud.notify("点击地图或小地图标记信号" if _ping_armed else "已取消标记", 2.0)
			"score":
				hud._events.toggle_scoreboard()
			"pause":
				_reset_input()
				hud._pause.toggle()
			"chat":
				hud._events.open_chat()
			"map":
				hud._events.toggle_map()
			"spectate":
				arena.cycle_spectate(1)


## True while any finger rests on one of our controls (HudTip then stays quiet).
func has_fingers() -> bool:
	return not _fingers.is_empty()


## Drops every held finger (pause, modal panels, match end).
func _reset_input() -> void:
	for idx in _fingers.keys():
		_clear_tip(_fingers[idx])
	_fingers.clear()
	if _joy_moving:
		arena.order_stop()
	_joy_idx = -1
	_joy_moving = false
	_atk_idx = -1
	_swallow_mouse = false


# ------------------------------------------------------------------------------------------------ actions

func _attack_press() -> void:
	_acquire_attack()


func _attack_range() -> float:
	return maxf(player.atk_range + 3.0, 5.5)


## Attack the nearest enemy (heroes preferred, then minions / towers / camps). Returns the target or null.
func _acquire_attack():
	var tgt = arena.nearest_enemy(player, _attack_range(), true, "hero")
	if tgt != null:
		arena.order_attack(tgt)
	return tgt


func _minimap_to(pos: Vector2, ping: bool) -> void:
	var mm = hud._minimap
	var local = pos - mm.get_global_rect().position
	var w = mm.to_world(local)
	if ping:
		if hud._events != null:
			hud._events.send_command(w, "danger")
	else:
		arena.order_move(w)


## Screen-space drag vector -> world direction on the ground (through the camera, so "up" on the stick is "up" on screen).
func _screen_to_world(v: Vector2) -> Vector3:
	var o = player.global_position
	o.y = 0.0
	if v.length() < 0.001:
		return _facing()
	var sp = arena.camera.unproject_position(o)
	var gp = arena.ground_point(sp + v.normalized() * 120.0)
	if gp == null:
		return Vector3(v.x, 0.0, v.y).normalized()
	var d = gp - o
	d.y = 0.0
	if d.length() < 0.01:
		return Vector3(v.x, 0.0, v.y).normalized()
	return d.normalized()


func _facing() -> Vector3:
	if _last_dir.length() > 0.1:
		return _last_dir
	return Vector3(sin(player.rotation.y), 0.0, cos(player.rotation.y))


func _skill_reach(i: int) -> float:
	var sk = Skills.normalize(player.skills[i]["data"])
	return maxf(Skills.reach(sk), 2.0)


func _skill_at(i: int) -> String:
	return str(Skills.normalize(player.skills[i]["data"]).get("at", "self"))


## World point a skill is cast at: an aimed drag (`drag` in screen units), else the auto target (nearest enemy in
## reach, heroes first), else straight ahead.
func skill_point(i: int, drag: Vector2) -> Vector3:
	var o = player.global_position
	o.y = 0.0
	var reach = _skill_reach(i)
	var at = _skill_at(i)
	if drag.length() > AIM_DEAD * s:
		var dir = _screen_to_world(drag)
		var f = clampf(drag.length() / (AIM_R * s), 0.2, 1.0)
		var dist = reach * f if at == "point" else reach
		return o + dir * dist
	var tgt = arena.nearest_enemy(player, reach, false, "hero")
	if tgt != null:
		var p = tgt.global_position
		p.y = 0.0
		return p
	var d = _facing()
	return o + d * (reach * 0.7 if at == "point" else maxf(reach, 3.0))


func _cast_skill(i: int, drag: Vector2) -> void:
	if i >= player.skills.size():
		return
	var p = skill_point(i, drag)
	player.cast_skill(i, p)


func _cast_spell(i: int, drag: Vector2) -> void:
	if i >= player.spells.size():
		return
	var def = SummonerSpells.get_spell(player.spells[i]["id"])
	var rng = float(def.get("range", 6.0))
	var o = player.global_position
	o.y = 0.0
	var p = o + _facing() * rng
	if drag.length() > AIM_DEAD * s:
		p = o + _screen_to_world(drag) * rng
	else:
		var tgt = arena.nearest_enemy(player, rng, true, "hero")
		if tgt != null:
			p = tgt.global_position
	player.cast_spell(i, p)


# ------------------------------------------------------------------------------------------------ tooltips

func _tip_text(st: Dictionary) -> String:
	var id = str(st["id"])
	if st["kind"] == "rec":
		return hud._recommend._tip_for(int(id))
	if st["kind"] != "btn":
		return ""
	if id.begins_with("skill_"):
		return hud._extras.skill_tip(int(id.substr(6)))
	if id.begins_with("spell_"):
		return hud._extras.spell_tip(int(id.substr(6)))
	if id.begins_with("plus_"):
		return hud._extras.skill_tip(int(id.substr(5)))
	var names = {"attack": "攻击：自动攻击最近的敌人（英雄优先）；按住持续攻击。", "recall": "回城：原地读条回到泉水，受击或移动会被打断。",
		"shop": "商店：在泉水 / 基地内购买与出售装备。", "ping": "信号：点此后再点地图或小地图，标记危险并通知队友。",
		"score": "战绩：查看双方击杀、装备与经济。", "pause": "暂停菜单：设置、投降、回到大厅。", "chat": "聊天：发送文字，或下达指令。",
		"map": "指挥地图：点击地图向队友下达进攻 / 撤退 / 集合等指令。"}
	return str(names.get(id, ""))


func _clear_tip(st: Dictionary) -> void:
	if st.get("tip", false) and hud != null and hud._tip != null:
		hud._tip.unforce()
	st["tip"] = false


# ------------------------------------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	_t += delta
	if player == null or not is_instance_valid(player):
		return
	if get_viewport_rect().size != _vs or _t < 0.05:
		_relayout()
	if arena.finished or _modal_open():
		if not _fingers.is_empty():
			_reset_input()
		queue_redraw()
		return
	# long presses: tooltip instead of an action
	for idx in _fingers.keys():
		var st = _fingers[idx]
		if st["kind"] in ["btn", "rec"] and not st["tip"] and not st["aim"] and _t - st["t0"] >= LONG_PRESS and st["pos"].distance_to(st["p0"]) < AIM_DEAD * s:
			var id = str(st["id"])
			if st["kind"] == "btn" and (id == "attack" or id.begins_with("plus_") and false):
				continue
			var txt = _tip_text(st)
			if txt != "":
				st["tip"] = true
				hud._tip.force(txt, st["pos"] + Vector2(0, -40))
		elif st["kind"] == "minimap" and not st["done"] and _t - st["t0"] >= LONG_PRESS and st["pos"].distance_to(st["p0"]) < AIM_DEAD * s:
			st["done"] = true
			_minimap_to(st["p0"], true)
	if player.dead:
		if _joy_idx != -1 or _atk_idx != -1:
			_joy_idx = -1
			_atk_idx = -1
			_joy_moving = false
		queue_redraw()
		return
	_tick_joystick()
	_tick_attack()
	queue_redraw()


func _tick_joystick() -> void:
	if _joy_idx == -1:
		return
	var v = _joy_pos - _joy_origin
	var maxr = JOY_R * s
	if v.length() > maxr:
		_joy_origin = _joy_pos - v.normalized() * maxr   # the base follows the thumb (floating stick)
		v = _joy_pos - _joy_origin
	var f = v.length() / maxr
	if f < JOY_DEAD:
		if _joy_moving:
			_joy_moving = false
			arena.order_stop()
		return
	var dir = _screen_to_world(v)
	var changed = _joy_dir.length() < 0.1 or dir.angle_to(_joy_dir) > deg_to_rad(5.0)
	if changed or _t - _joy_last_t > 0.12 or player.move_target == null:
		_joy_dir = dir
		_joy_last_t = _t
		_last_dir = dir
		var o = player.global_position
		o.y = 0.0
		arena.order_move(o + dir * 7.0)
	_joy_moving = true


func _tick_attack() -> void:
	if _atk_idx == -1 or _joy_moving:
		return
	if _t < _atk_next:
		return
	_atk_next = _t + 0.15
	var tgt = player.attack_target
	if tgt == null or not Unit.valid(tgt) or tgt.dead:
		_acquire_attack()


# ------------------------------------------------------------------------------------------------ drawing

func _a(c: Color, k: float = 1.0) -> Color:
	return Color(c.r, c.g, c.b, c.a * op * k)


func _text(txt: String, pos: Vector2, size_px: int, col: Color, width: float = -1.0, outline: bool = true) -> void:
	var ts = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, size_px)
	var p = pos + Vector2(-ts.x * 0.5, ts.y * 0.3)
	if outline:
		draw_string_outline(_font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 5, Color(0, 0, 0, 0.9 * op))
	draw_string(_font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, col)


func _pressed(id: String) -> bool:
	for st in _fingers.values():
		if st["kind"] == "btn" and st["id"] == id:
			return true
	return false


func _ring(c: Vector2, r: float, col: Color, w: float = 3.0) -> void:
	draw_arc(c, r, 0.0, TAU, 48, col, w, true)


func _cd_sweep(c: Vector2, r: float, frac: float) -> void:
	var pts = PackedVector2Array([c])
	var a0 = -PI * 0.5 + TAU * (1.0 - frac)
	var a1 = -PI * 0.5 + TAU
	for k in range(41):
		var a = lerpf(a0, a1, float(k) / 40.0)
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	draw_colored_polygon(pts, Color(0, 0, 0, 0.66 * minf(op + 0.15, 1.0)))


func _draw() -> void:
	if player == null or not is_instance_valid(player) or _font == null:
		return
	var gold = Color(0.95, 0.78, 0.4)
	_draw_joystick(gold)
	for id in _btn.keys():
		if not _button_visible(id):
			continue
		_draw_button(id, gold)
	if _ping_armed and not player.dead:
		_text("点击地图标记信号", Vector2(_vs.x * 0.5, _ins.y + 110.0 * s), 22, Color(1, 0.85, 0.4, 1))
	_draw_aim()


func _draw_joystick(gold: Color) -> void:
	if player.dead or arena.finished or _modal_open():
		return
	if hud._events != null and hud._events.is_scoreboard_open():
		return
	var r = JOY_R * s
	var base = joystick_home() if _joy_idx == -1 else _joy_origin
	draw_circle(base, r, _a(Color(0.05, 0.04, 0.08, 0.4)))
	_ring(base, r, _a(gold, 0.55 if _joy_idx == -1 else 0.9), 3.0)
	_ring(base, r * 0.42, _a(gold, 0.25), 2.0)
	var knob = base
	if _joy_idx != -1:
		knob = base + (_joy_pos - base).limit_length(r)
	draw_circle(knob, 34.0 * s, _a(Color(0.35, 0.22, 0.12, 0.85)))
	_ring(knob, 34.0 * s, _a(gold), 3.0)
	if _joy_idx == -1:
		# arrows on the idle stick
		for a in [0.0, PI * 0.5, PI, PI * 1.5]:
			var d = Vector2(cos(a), sin(a))
			var tip = base + d * (r - 12.0 * s)
			var n = Vector2(-d.y, d.x)
			draw_colored_polygon(PackedVector2Array([tip, tip - d * 12.0 * s + n * 8.0 * s, tip - d * 12.0 * s - n * 8.0 * s]), _a(gold, 0.45))


func _draw_button(id: String, gold: Color) -> void:
	var b = _btn[id]
	var c: Vector2 = b["c"]
	var r: float = b["r"]
	var down = _pressed(id)
	if down:
		r *= 0.92
	if id == "spectate":
		var rect = Rect2(c - Vector2(78, 26) * s, Vector2(156, 52) * s)
		draw_rect(rect, _a(Color(0.08, 0.05, 0.12, 0.9)))
		draw_rect(rect, _a(gold), false, 2.5)
		_text(str(b["label"]), c, int(22 * s), _a(Color(1, 0.93, 0.75), 1.0 / op))
		return
	if id == "attack":
		draw_circle(c, r, _a(Color(0.42, 0.1, 0.1, 0.92)))
		draw_circle(c, r * 0.78, _a(Color(0.62, 0.16, 0.14, 0.95) if not down else Color(0.85, 0.3, 0.2, 0.95)))
		_ring(c, r, _a(gold), 4.0)
		_text("攻击", c, int(26 * s), Color(1, 0.95, 0.85))
		return
	if id.begins_with("plus_"):
		var pulse = 0.8 + 0.2 * sin(_t * 6.0)
		draw_circle(c, r, Color(1.0, 0.82, 0.3, 0.95 * pulse))
		_ring(c, r, Color(0.45, 0.3, 0.1), 2.5)
		_text("+", c, int(30 * s), Color(0.15, 0.08, 0.02), -1.0, false)
		return
	if id.begins_with("skill_"):
		_draw_skill(int(id.substr(6)), c, r, gold, down)
		return
	if id.begins_with("spell_"):
		_draw_spell(int(id.substr(6)), c, r, down)
		return
	# utility buttons
	var fill = Color(0.1, 0.07, 0.15, 0.9)
	if (id == "ping" and _ping_armed) or (id == "score" and hud._events != null and hud._events.is_scoreboard_open()):
		fill = Color(0.4, 0.26, 0.08, 0.95)
	if id == "recall" and player.recall_left > 0.0:
		fill = Color(0.12, 0.28, 0.5, 0.95)
	draw_circle(c, r, _a(fill))
	_ring(c, r, _a(gold, 0.9), 2.5)
	var txt = str(b["label"])
	if id == "recall" and player.recall_left > 0.0:
		txt = "%.1f" % player.recall_left
	_text(txt, c, int((17 if txt.length() > 2 else 20) * s), Color(1, 0.93, 0.75))


func _draw_skill(i: int, c: Vector2, r: float, gold: Color, down: bool) -> void:
	var sl = player.skills[i]
	var lvl = int(sl.get("level", 1))
	var learned = lvl > 0
	var cd_left = float(sl["cd_left"])
	var cd_total = maxf(Skills.cooldown_of(player, sl), 0.01)
	var can = Skills.can_cast(player, i) and learned
	draw_circle(c, r + 3.0, _a(Color(0.05, 0.03, 0.07, 0.95)))
	if _icons.has(i):
		draw_texture_rect(_icons[i], Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(1, 1, 1, 0.95 * minf(op + 0.15, 1.0)) if learned else Color(0.32, 0.32, 0.36, 0.9))
	else:
		draw_circle(c, r, _a(Color(0.25, 0.18, 0.3)))
	if not learned:
		draw_circle(c, r, Color(0, 0, 0, 0.35))
	if cd_left > 0.0 and learned:
		_cd_sweep(c, r - 1.0, clampf(cd_left / cd_total, 0.0, 1.0))
		var txt = "%.1f" % cd_left if cd_left < 10.0 else "%d" % int(ceil(cd_left))
		_text(txt, c, int(24 * s), Color(1, 0.95, 0.85))
	var ring = Color(0.45, 0.38, 0.3)
	if can:
		ring = gold.lerp(Color(1, 0.95, 0.7), 0.5 + 0.5 * sin(_t * 4.0))
	if down:
		ring = Color(1, 1, 0.8)
	_ring(c, r + 1.5, _a(ring, 1.0 / maxf(op, 0.3) * 0.85), 4.0 if can else 3.0)
	# key + level pips
	var key = str(sl["data"]["key"])
	var kb = Rect2(c + Vector2(-12, r - 9), Vector2(24, 18))
	draw_rect(kb, Color(0.06, 0.04, 0.08, 0.95))
	draw_rect(kb, _a(ring), false, 1.5)
	_text(key, kb.get_center(), 15, Color(1, 0.9, 0.7), -1.0, false)
	var maxl = HudSkillPanel.max_level(player, i)
	var pw = 8.0 * s
	var x0 = c.x - (maxl * pw + (maxl - 1) * 2.0) * 0.5
	for k in range(maxl):
		var pr = Rect2(Vector2(x0 + k * (pw + 2.0), c.y + r + 6.0), Vector2(pw, 5))
		draw_rect(pr, Color(1.0, 0.82, 0.3) if k < lvl else Color(0.12, 0.09, 0.14, 0.9))


func _draw_spell(i: int, c: Vector2, r: float, down: bool) -> void:
	var sp = player.spells[i]
	var def = SummonerSpells.get_spell(sp["id"])
	var col = Color.from_string(str(def.get("color", "#cccccc")), Color(0.8, 0.8, 0.8))
	draw_circle(c, r + 2.0, _a(Color(0.05, 0.03, 0.07, 0.95)))
	draw_circle(c, r, _a(col.darkened(0.55)))
	_text(str(def.get("icon", "?")), c, int(28 * s), col.lightened(0.35))
	var cd = float(sp["cd_left"])
	if cd > 0.0:
		_cd_sweep(c, r - 1.0, clampf(cd / maxf(float(def.get("cd", 1)), 0.01), 0.0, 1.0))
		_text("%d" % int(ceil(cd)), c, int(20 * s), Color(1, 0.95, 0.85))
	_ring(c, r + 1.0, _a(Color(1, 1, 0.8) if down else (col.lightened(0.2) if cd <= 0.0 else Color(0.45, 0.38, 0.3)), 1.0 / maxf(op, 0.3) * 0.85), 3.0)
	_text(["D", "F"][i], c + Vector2(0, r + 9.0), 14, Color(1, 0.9, 0.7))


## Aim preview while a skill / spell button is dragged: line + end marker (or a radius ring for self skills) on the ground.
func _draw_aim() -> void:
	for st in _fingers.values():
		if st["kind"] != "btn" or not st["aim"]:
			continue
		var id = str(st["id"])
		var is_skill = id.begins_with("skill_")
		if not is_skill and not id.begins_with("spell_"):
			continue
		var i = int(id.substr(6))
		var drag = st["pos"] - _btn[id]["c"]
		var o = player.global_position
		o.y = 0.0
		var p
		var self_cast = false
		if is_skill:
			p = skill_point(i, drag)
			self_cast = _skill_at(i) == "self"
		else:
			var def = SummonerSpells.get_spell(player.spells[i]["id"])
			p = o + _screen_to_world(drag) * float(def.get("range", 6.0))
		var cam = arena.camera
		var a = cam.unproject_position(o)
		var bpt = cam.unproject_position(p)
		var col = Color(1.0, 0.9, 0.5, 0.95)
		if self_cast:
			var rr = cam.unproject_position(o + Vector3(_skill_reach(i), 0, 0)).distance_to(a)
			draw_arc(a, rr, 0.0, TAU, 48, col, 3.0, true)
		else:
			draw_line(a, bpt, col, 4.0, true)
			draw_circle(bpt, 14.0, Color(1.0, 0.9, 0.5, 0.35))
			draw_arc(bpt, 14.0, 0.0, TAU, 24, col, 3.0, true)
		# the drag handle follows the finger
		draw_circle(st["pos"], 22.0 * s, Color(1, 0.9, 0.5, 0.35))
		draw_arc(st["pos"], 22.0 * s, 0.0, TAU, 24, col, 3.0, true)
