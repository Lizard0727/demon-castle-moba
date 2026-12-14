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
##  - camera: a one-finger drag on empty ground pans the camera (a plain tap still orders), two fingers on empty
##    ground or the "回英雄" button recentre, the lock button toggles follow / free. While a skill button is dragged a
##    ✕ cancel zone appears; releasing the finger inside it cancels the cast (so does dragging back onto the button).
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
const JOY_R := 70.0
const JOY_DEAD := 0.2
const MOUSE_IDX := 99

var hud = null
var arena = null
var player = null
var s := 1.0                  ## button scale (TouchMode.scale())
var op := 0.85                ## opacity

var _font: Font = null
var _icons := {}              ## skill index -> Texture2D
var _icon_src := {}           ## skill index -> skill data the icon was loaded for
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
var _world_fingers := {}      ## index -> true for touches that started on empty ground (camera pan / recentre gesture)
var _left := false            ## left-handed layout (touch_left_hand setting): cluster on the left, stick on the right
var _cz := Vector2.ZERO       ## centre of the skill cancel zone
var _cz_pulse := 0.0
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
	op = clampf(float(Settings.get_value("touch_opacity")), 0.25, 1.0)
	_left = bool(Settings.get_value("touch_left_hand"))
	_vs = get_viewport_rect().size
	_ins = TouchMode.safe_insets(get_viewport())
	var cx = _vs.x * 0.5
	var right = _vs.x - _ins.z
	var bottom = _vs.y - _ins.w
	# Right-hand layout (mirrored with `_mx` for the left-hand option). Visual radius `r`, hit radius `hr` >= 24 units.
	# Attack 96 px, skills 72 px (R 80) in an arc around it, D / F / recall 56 px on an outer arc.
	var c = Vector2(_mx(right - 130.0 * s), bottom - 74.0 * s)
	var k = -1.0 if _left else 1.0
	_btn.clear()
	_put("attack", c, 48.0 * s, "攻击", 56.0 * s)
	_put("skill_0", c + Vector2(-104.0 * k, 0) * s, 36.0 * s, "Q", 40.0 * s)
	_put("skill_1", c + Vector2(-80.0 * k, -67.0) * s, 36.0 * s, "W", 40.0 * s)
	_put("skill_2", c + Vector2(-11.0 * k, -103.0) * s, 36.0 * s, "E", 40.0 * s)
	_put("skill_3", c + Vector2(71.0 * k, -91.0) * s, 40.0 * s, "R", 44.0 * s)
	_put("spell_0", c + Vector2(-164.0 * k, -44.0) * s, 28.0 * s, "D", 30.0 * s)
	_put("spell_1", c + Vector2(-97.0 * k, -139.0) * s, 28.0 * s, "F", 30.0 * s)
	_put("recall", c + Vector2(-6.0 * k, -176.0) * s, 28.0 * s, "回城", 30.0 * s)
	for i in range(4):
		var sb = _btn["skill_%d" % i]
		_put("plus_%d" % i, sb["c"] + Vector2(sb["r"] * 0.72 * k, -sb["r"] * 0.86), 13.0 * s, "+", 24.0 * s)
	_put("cancel_cast", c + Vector2(-185.0 * k, 20.0) * s, 26.0 * s, "取消", 28.0 * s)
	_put("spectate", Vector2(cx, bottom - 110.0 * s), 30.0 * s, "观战 ▶")
	# slim icon row on the top edge, left of the recommended-item strip (right edge of the HUD frame)
	var ty = _ins.y + 28.0 * s
	var u = 48.0 * s
	var rx = right - 10.0 * s
	if hud != null and hud._recommend != null and hud._recommend.visible and hud._recommend.size.x > 20.0:
		rx = hud._recommend.get_global_rect().position.x - 6.0 * s
	if _left:
		rx = _ins.x + 6.0 * s + u * 6.0
		if hud != null and hud._minimap != null:
			rx = hud._minimap.get_global_rect().end.x + 12.0 * s + u * 6.0
	var ids = ["pause", "chat", "map", "shop", "score", "ping"]
	var labels = ["暂停", "聊天", "指挥", "商店", "战绩", "信号"]
	for i in range(ids.size()):
		_put(ids[i], Vector2(rx - u * (i + 0.5), ty), 20.0 * s, labels[i], 24.0 * s)
	# camera buttons under the minimap (top-left)
	var my = _ins.y + 196.0 * s
	var mx = _ins.x + 40.0 * s
	if hud != null and hud._minimap != null and hud._minimap.size.y > 20.0:
		var mr = hud._minimap.get_global_rect()
		my = mr.end.y + 30.0 * s
		mx = maxf(mr.position.x + 26.0 * s, _ins.x + 30.0 * s)
	_put("cam_lock", Vector2(mx, my), 22.0 * s, "视角", 24.0 * s)
	_put("cam_home", Vector2(mx + 52.0 * s, my), 22.0 * s, "回英雄", 24.0 * s)
	_cz = Vector2(_mx(right - 56.0 * s), bottom - 380.0 * s)


## Mirrors an x coordinate for the left-handed layout.
func _mx(x: float) -> float:
	return _vs.x - x if _left else x


func _put(id: String, c: Vector2, r: float, label: String, hr: float = -1.0) -> void:
	_btn[id] = {"c": c, "r": r, "hr": maxf(hr if hr > 0.0 else r, 24.0 * s), "label": label}


## Centre of a control in viewport coordinates (tests drive synthetic touches with it).
func button_center(id: String) -> Vector2:
	return _btn[id]["c"] if _btn.has(id) else Vector2.ZERO


func button_radius(id: String) -> float:
	return float(_btn[id]["hr"]) if _btn.has(id) else 0.0


## Joystick: where a drag starts (centre of the idle ring) and its zone.
func joystick_home() -> Vector2:
	return Vector2(_mx(_ins.x + 124.0 * s) if not _left else _mx(_ins.z + 124.0 * s), _vs.y - _ins.w - 112.0 * s)


func _joy_zone() -> Rect2:
	var home = joystick_home()
	var w = 160.0 * s
	var top = home.y - 130.0 * s
	var x0 = 0.0 if not _left else home.x - w
	var x1 = home.x + w if not _left else _vs.x
	return Rect2(Vector2(x0, top), Vector2(x1 - x0, _vs.y - top))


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
	if id == "cam_lock":
		return not (hud._events != null and hud._events.is_scoreboard_open())
	if id == "cam_home":
		return arena.cam_detached() and not (hud._events != null and hud._events.is_scoreboard_open())
	if id == "cancel_cast":
		return not player.dead and player.is_channeling()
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
	if hud._buffs != null and (hud._buffs.is_popup_open() or hud._buffs.is_codex_open()):
		return true
	if hud._inspect != null and hud._inspect.visible and hud._inspect.pinned:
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
	order.sort_custom(func(a, b): return _btn[a]["hr"] < _btn[b]["hr"])
	for id in order:
		var b = _btn[id]
		if pos.distance_to(b["c"]) <= float(b["hr"]) + 4.0 * s:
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
			if not _begin(idx, event.position) and not _modal_open() and not arena.finished:
				_world_touch(idx)
		else:
			_world_fingers.erase(idx)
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
				elif not _modal_open() and not arena.finished:
					_world_touch(MOUSE_IDX)
			else:
				_world_fingers.erase(MOUSE_IDX)
				if _fingers.has(MOUSE_IDX):
					_finish(MOUSE_IDX, event.position)
					get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			if _swallow_mouse:
				get_viewport().set_input_as_handled()
		elif TouchMode.mouse_stands_in() and _fingers.has(MOUSE_IDX):
			_drag(MOUSE_IDX, event.position)
			get_viewport().set_input_as_handled()


## A finger went down on empty ground: two such fingers at once = recentre the camera (one finger = tap / pan, which
## Arena handles through the emulated mouse).
func _world_touch(idx: int) -> void:
	_world_fingers[idx] = true
	if _world_fingers.size() >= 2:
		arena.cancel_tap()
		arena.cam_recenter()
		hud.notify("视角回到英雄", 1.0)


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
			if st["aim"]:
				var inz = in_cancel_zone(pos)
				if inz and not st.get("in_cancel", false):
					_cz_pulse = 1.0
					if TouchMode.is_mobile_os():
						Input.vibrate_handheld(18)
				st["in_cancel"] = inz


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


## Skill cancel zone (✕ circle shown while a skill / spell button is dragged): is `pos` inside it?
func in_cancel_zone(pos: Vector2) -> bool:
	return pos.distance_to(_cz) <= 44.0 * s * 1.25


func cancel_zone_center() -> Vector2:
	return _cz


func _inside(id: String, pos: Vector2) -> bool:
	return pos.distance_to(_btn[id]["c"]) <= float(_btn[id]["hr"]) * 1.35 + 6.0 * s


func _release_button(id: String, st: Dictionary, pos: Vector2) -> void:
	if id == "attack" or not _button_visible(id):
		return
	if (id.begins_with("skill_") or id.begins_with("spell_")) and st["aim"] and in_cancel_zone(pos):
		hud.notify("已取消施法", 0.8)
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
			"cancel_cast":
				player.cancel_cast()
			"cam_lock":
				arena.cam_set_locked(not arena.cam_locked)
				hud.notify("视角已锁定（跟随英雄）" if arena.cam_locked else "视角已解锁：单指拖动空地移动视角", 1.8)
			"cam_home":
				arena.cam_recenter()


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
	_world_fingers.clear()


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
		"shop": "商店：随时随地（含阵亡时）购买与出售装备。", "ping": "信号：点此后再点地图或小地图，标记危险并通知队友。",
		"cancel_cast": "取消施法：中断正在引导的技能（返还部分冷却）。",
		"cam_lock": "视角锁定：锁定时镜头始终跟随英雄；解锁后单指拖动空地可移动视角。",
		"cam_home": "回到英雄：镜头回到英雄身上（两指同时点空地也可以）。",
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


## True while a finger holds the attack button (the Arena shows the basic-attack range ring then).
func attack_held() -> bool:
	return _atk_idx != -1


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
		draw_string_outline(_font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 5, Color(0, 0, 0, 0.9))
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
	draw_colored_polygon(pts, Color(0, 0, 0, 0.72))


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
	_draw_cancel_zone()


## Idle controls are see-through (touch_opacity, default 45%), a pressed one lights up to 90%.
func _o(down: bool) -> float:
	return 0.9 if down else op


func _draw_joystick(gold: Color) -> void:
	if player.dead or arena.finished or _modal_open():
		return
	if hud._events != null and hud._events.is_scoreboard_open():
		return
	var r = JOY_R * s
	var active = _joy_idx != -1
	var base = joystick_home() if not active else _joy_origin
	var o = (0.9 if active else op * 0.8)
	draw_circle(base, r, Color(0.05, 0.04, 0.08, 0.55 * o))
	_ring(base, r, Color(gold.r, gold.g, gold.b, 0.9 * o), 1.8)
	var knob = base
	if active:
		knob = base + (_joy_pos - base).limit_length(r)
	draw_circle(knob, 24.0 * s, Color(0.2, 0.14, 0.1, 0.8 * o))
	_ring(knob, 24.0 * s, Color(gold.r, gold.g, gold.b, o), 2.0)


## Dark disc with a thin gold rim: the shared base of every button.
func _disc(c: Vector2, r: float, down: bool, fill: Color = Color(0.06, 0.045, 0.09), rim: Color = Color(0.95, 0.78, 0.4)) -> void:
	var o = _o(down)
	draw_circle(c, r, Color(fill.r, fill.g, fill.b, minf(0.85 * o + 0.1, 0.92)))
	_ring(c, r, Color(rim.r, rim.g, rim.b, minf(o + 0.25, 1.0)), 2.0)


func _glyph_col(down: bool) -> Color:
	return Color(1, 0.93, 0.75, minf(_o(down) + 0.35, 1.0))


func _draw_button(id: String, gold: Color) -> void:
	var b = _btn[id]
	var c: Vector2 = b["c"]
	var r: float = b["r"]
	var down = _pressed(id)
	if down:
		r *= 0.94
	if id == "spectate":
		var rect = Rect2(c - Vector2(78, 26) * s, Vector2(156, 52) * s)
		draw_rect(rect, Color(0.08, 0.05, 0.12, 0.9))
		draw_rect(rect, gold, false, 2.0)
		_text(str(b["label"]), c, int(22 * s), Color(1, 0.93, 0.75))
		return
	if id == "attack":
		_disc(c, r, down, Color(0.36, 0.08, 0.08), gold)
		_draw_swords(c, r * 0.55, _glyph_col(down))
		return
	if id.begins_with("plus_"):
		var pulse = 0.85 + 0.15 * sin(_t * 6.0)
		draw_circle(c, r, Color(1.0, 0.82, 0.3, 0.95 * pulse))
		_ring(c, r, Color(0.45, 0.3, 0.1), 1.5)
		var k = r * 0.5
		var dk = Color(0.15, 0.08, 0.02)
		draw_line(c + Vector2(-k, 0), c + Vector2(k, 0), dk, 2.5 * s, true)
		draw_line(c + Vector2(0, -k), c + Vector2(0, k), dk, 2.5 * s, true)
		return
	if id.begins_with("skill_"):
		_draw_skill(int(id.substr(6)), c, r, gold, down)
		return
	if id.begins_with("spell_"):
		_draw_spell(int(id.substr(6)), c, r, down)
		return
	if id == "cam_lock":
		_draw_lock(c, r, gold)
		return
	var fill = Color(0.06, 0.045, 0.09)
	if (id == "ping" and _ping_armed) or (id == "score" and hud._events != null and hud._events.is_scoreboard_open()):
		fill = Color(0.4, 0.26, 0.08)
	if id == "recall" and player.recall_left > 0.0:
		fill = Color(0.12, 0.28, 0.5)
	if id == "cancel_cast":
		fill = Color(0.45, 0.1, 0.12)
	_disc(c, r, down, fill, gold)
	var col = _glyph_col(down)
	var u = r * 0.5
	match id:
		"recall":
			if player.recall_left > 0.0:
				_text("%.1f" % player.recall_left, c, int(17 * s), Color(1, 0.95, 0.85))
			else:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -u * 1.2), c + Vector2(u * 1.3, -u * 0.1), c + Vector2(-u * 1.3, -u * 0.1)]), col)
				draw_rect(Rect2(c + Vector2(-u * 0.9, -u * 0.1), Vector2(u * 1.8, u * 1.1)), col)
		"pause":
			draw_rect(Rect2(c + Vector2(-u * 0.8, -u), Vector2(u * 0.55, u * 2.0)), col)
			draw_rect(Rect2(c + Vector2(u * 0.25, -u), Vector2(u * 0.55, u * 2.0)), col)
		"chat":
			draw_rect(Rect2(c + Vector2(-u * 1.1, -u * 0.9), Vector2(u * 2.2, u * 1.4)), col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-u * 0.6, u * 0.5), c + Vector2(-u * 0.6, u * 1.2), c + Vector2(u * 0.1, u * 0.5)]), col)
		"map":
			draw_rect(Rect2(c + Vector2(-u * 1.1, -u * 0.9), Vector2(u * 2.2, u * 1.8)), col, false, 2.0)
			draw_polyline(PackedVector2Array([c + Vector2(-u * 0.7, u * 0.5), c + Vector2(-u * 0.1, -u * 0.3), c + Vector2(u * 0.3, u * 0.2), c + Vector2(u * 0.8, -u * 0.6)]), col, 2.0, true)
		"shop":
			draw_circle(c, u * 1.05, col)
			draw_circle(c, u * 0.62, Color(0.06, 0.045, 0.09, 0.9))
			draw_rect(Rect2(c + Vector2(-u * 0.14, -u * 0.4), Vector2(u * 0.28, u * 0.8)), col)
		"score":
			for k in range(3):
				draw_rect(Rect2(c + Vector2(-u * 1.0, -u * 0.95 + k * u * 0.8), Vector2(u * 2.0, u * 0.45)), col)
		"ping":
			draw_circle(c + Vector2(0, -u * 0.35), u * 0.75, col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-u * 0.6, -u * 0.1), c + Vector2(u * 0.6, -u * 0.1), c + Vector2(0, u * 1.2)]), col)
			draw_circle(c + Vector2(0, -u * 0.35), u * 0.3, Color(0.06, 0.045, 0.09, 0.9))
		"cam_home":
			_ring(c, u * 0.9, col, 2.0)
			draw_circle(c, u * 0.3, col)
			for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
				draw_line(c + d * u * 0.9, c + d * u * 1.4, col, 2.0, true)
		"cancel_cast":
			draw_line(c + Vector2(-u, -u), c + Vector2(u, u), col, 3.0 * s, true)
			draw_line(c + Vector2(-u, u), c + Vector2(u, -u), col, 3.0 * s, true)
		_:
			_text(str(b["label"]), c, int(15 * s), col)


## Crossed swords: the attack button glyph.
func _draw_swords(c: Vector2, u: float, col: Color) -> void:
	for sgn in [-1.0, 1.0]:
		var a = c + Vector2(-u * sgn, -u)
		var z = c + Vector2(u * sgn, u)
		draw_line(a, z, col, 4.0 * s, true)
		var mid = a.lerp(z, 0.68)
		var nrm = Vector2(-(z - a).y, (z - a).x).normalized()
		draw_line(mid - nrm * u * 0.45, mid + nrm * u * 0.45, col, 3.0 * s, true)


func _draw_skill(i: int, c: Vector2, r: float, gold: Color, down: bool) -> void:
	var sl = player.skills[i]
	var lvl = int(sl.get("level", 1))
	var learned = lvl > 0 or sl["data"].get("innate", false)
	if not is_same(_icon_src.get(i, null), sl["data"]):   # dual-form heroes swap the skill data (SkillForm)
		_icon_src[i] = sl["data"]
		var ip = SkillForm.icon_path(str(player.hero_data["id"]), sl["data"])
		if ResourceLoader.exists(ip):
			_icons[i] = load(ip)
	var cd_left = float(sl["cd_left"])
	var cd_total = maxf(Skills.cooldown_of(player, sl), 0.01)
	var can = Skills.can_cast(player, i) and learned
	var o = _o(down)
	draw_circle(c, r + 1.5, Color(0.05, 0.03, 0.07, minf(o + 0.2, 0.95)))
	if _icons.has(i):
		var ia = minf(o + 0.3, 0.95)
		draw_texture_rect(_icons[i], Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(1, 1, 1, ia) if learned else Color(0.32, 0.32, 0.36, ia))
	else:
		draw_circle(c, r, Color(0.25, 0.18, 0.3, o + 0.2))
	if not learned:
		draw_circle(c, r, Color(0, 0, 0, 0.35))
	if cd_left > 0.0 and learned:
		_cd_sweep(c, r - 1.0, clampf(cd_left / cd_total, 0.0, 1.0))
		var txt = "%.1f" % cd_left if cd_left < 10.0 else "%d" % int(ceil(cd_left))
		_text(txt, c, int(22 * s), Color(1, 0.95, 0.85))
	var ring = Color(0.7, 0.58, 0.36)
	if can:
		ring = gold.lerp(Color(1, 0.95, 0.7), 0.5 + 0.5 * sin(_t * 4.0))
	if down:
		ring = Color(1, 1, 0.8)
	_ring(c, r + 1.0, Color(ring.r, ring.g, ring.b, minf(o + 0.3, 1.0)), 2.2 if can else 1.6)
	SkillExtE.draw_slot(self, player, i, c, r, _t)   # batch E: fusion lock / lit glow, evolved skill marker
	# key letter badge + level pips
	var key = str(sl["data"]["key"])
	var kb = Rect2(c + Vector2(-8, r - 7), Vector2(16, 14))
	draw_rect(kb, Color(0.06, 0.04, 0.08, 0.9))
	_text(key, kb.get_center(), 12, Color(1, 0.9, 0.7), -1.0, false)
	var maxl = HudSkillPanel.max_level(player, i)
	var pw = 5.0 * s
	var x0 = c.x - (maxl * pw + (maxl - 1) * 2.0) * 0.5
	for k in range(maxl):
		var pr = Rect2(Vector2(x0 + k * (pw + 2.0), c.y + r + 5.0), Vector2(pw, 3))
		draw_rect(pr, Color(1.0, 0.82, 0.3, 0.9) if k < lvl else Color(0.12, 0.09, 0.14, 0.7))


func _draw_spell(i: int, c: Vector2, r: float, down: bool) -> void:
	var sp = player.spells[i]
	var def = SummonerSpells.get_spell(sp["id"])
	var col = Color.from_string(str(def.get("color", "#cccccc")), Color(0.8, 0.8, 0.8))
	var cd = float(sp["cd_left"])
	_disc(c, r, down, col.darkened(0.6), col.lightened(0.2) if cd <= 0.0 else Color(0.55, 0.46, 0.34))
	_text(str(def.get("icon", "?")), c, int(22 * s), col.lightened(0.35))
	if cd > 0.0:
		_cd_sweep(c, r - 1.0, clampf(cd / maxf(float(def.get("cd", 1)), 0.01), 0.0, 1.0))
		_text("%d" % int(ceil(cd)), c, int(18 * s), Color(1, 0.95, 0.85))
	_text(["D", "F"][i], c + Vector2(0, r + 8.0), 11, Color(1, 0.9, 0.7), -1.0, false)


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
		var tc = UiStyle.color("touch", Color(0.91, 0.84, 0.63))
		var op = UiStyle.opacity()
		var col = Color(tc.r, tc.g, tc.b, clampf(0.62 * op, 0.0, 1.0))
		var halo = Color(0.04, 0.03, 0.06, clampf(0.4 * op, 0.0, 1.0))
		var fillc = Color(tc.r, tc.g, tc.b, clampf(0.11 * op, 0.0, 1.0))
		if self_cast:
			var rr = cam.unproject_position(o + Vector3(_skill_reach(i), 0, 0)).distance_to(a)
			draw_circle(a, rr, fillc)
			draw_arc(a, rr, 0.0, TAU, 64, halo, 3.5, true)
			draw_arc(a, rr, 0.0, TAU, 64, col, 1.6, true)
		else:
			_dashed_line(a, bpt, halo, 3.5, 0.0)
			_dashed_line(a, bpt, col, 1.6, 10.0 * s)
			draw_circle(bpt, 14.0, fillc)
			draw_arc(bpt, 14.0, 0.0, TAU, 24, halo, 3.5, true)
			draw_arc(bpt, 14.0, 0.0, TAU, 24, col, 1.6, true)
		# the drag handle follows the finger
		draw_circle(st["pos"], 22.0 * s, fillc)
		draw_arc(st["pos"], 22.0 * s, 0.0, TAU, 24, halo, 3.5, true)
		draw_arc(st["pos"], 22.0 * s, 0.0, TAU, 24, col, 1.6, true)


## Thin dashed guide line (dash 0 = solid): reads as a UI guide, not as a skill effect.
func _dashed_line(from: Vector2, to: Vector2, c: Color, w: float, dash: float) -> void:
	if dash <= 0.0:
		draw_line(from, to, c, w, true)
		return
	var len = from.distance_to(to)
	if len < 1.0:
		return
	var dir = (to - from) / len
	var t = 0.0
	while t < len:
		draw_line(from + dir * t, from + dir * minf(t + dash, len), c, w, true)
		t += dash * 1.7


## Padlock icon (closed = camera locked / following, open = free to drag).
func _draw_lock(c: Vector2, r: float, gold: Color) -> void:
	var locked = arena.cam_locked
	var down = _pressed("cam_lock")
	_disc(c, r, down, Color(0.4, 0.26, 0.08) if locked else Color(0.06, 0.045, 0.09), gold)
	var w = r * 0.8
	var col = _glyph_col(down)
	draw_rect(Rect2(c + Vector2(-w * 0.5, -r * 0.05), Vector2(w, r * 0.6)), col)
	var sh = c + Vector2(0, -r * 0.05)
	if locked:
		draw_arc(sh, w * 0.32, PI, TAU, 16, col, 2.5, true)
	else:
		draw_arc(sh + Vector2(w * 0.42, -r * 0.12), w * 0.32, PI, TAU, 16, col, 2.5, true)
	draw_rect(Rect2(c + Vector2(-1.5, r * 0.12), Vector2(3, r * 0.24)), Color(0.15, 0.08, 0.02))


## The ✕ zone shown while a skill / spell button is dragged: lights up when the finger is over it.
func _draw_cancel_zone() -> void:
	var active = false
	var hot = false
	for st in _fingers.values():
		if st["kind"] == "btn" and st["aim"] and (str(st["id"]).begins_with("skill_") or str(st["id"]).begins_with("spell_")):
			active = true
			hot = hot or st.get("in_cancel", false)
	_cz_pulse = maxf(0.0, _cz_pulse - get_process_delta_time() * 4.0)
	if not active:
		return
	var r = 44.0 * s * (1.0 + 0.18 * _cz_pulse + (0.08 if hot else 0.0))
	var base = Color(0.85, 0.15, 0.15) if hot else Color(0.35, 0.08, 0.1)
	draw_circle(_cz, r, Color(base.r, base.g, base.b, 0.92 if hot else 0.7))
	_ring(_cz, r, Color(1.0, 0.85, 0.7) if hot else Color(0.95, 0.78, 0.4, 0.9), 4.0 if hot else 3.0)
	var k = r * 0.38
	draw_line(_cz + Vector2(-k, -k), _cz + Vector2(k, k), Color(1, 0.95, 0.9), 6.0 * s, true)
	draw_line(_cz + Vector2(-k, k), _cz + Vector2(k, -k), Color(1, 0.95, 0.9), 6.0 * s, true)
	_text("松手取消" if hot else "拖到此处取消", _cz + Vector2(0, r + 16.0 * s), int(17 * s), Color(1, 0.9, 0.7))
