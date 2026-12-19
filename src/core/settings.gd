class_name Settings
extends RefCounted
## Persistent user settings (user://settings.json): audio volumes, effect quality and key bindings.
## Static API so any system can read it without wiring: `Settings.key_for("skill_1")`,
## `Settings.is_pressed(event, "shop")`, `Settings.volume("sfx")`, `Settings.vfx_quality()`.
## The settings screen (src/meta) edits values through `set_value` / `rebind` / `save`.

const PATH := "user://settings.json"

## action id -> [display name (zh), default keycode]. Order is the display order in the UI.
const ACTIONS := {
	"skill_1": ["技能 1", KEY_Q],
	"skill_2": ["技能 2", KEY_W],
	"skill_3": ["技能 3", KEY_E],
	"skill_4": ["终极技能", KEY_R],
	"learn_1": ["升级技能 1（加点）", KEY_F1],
	"learn_2": ["升级技能 2（加点）", KEY_F2],
	"learn_3": ["升级技能 3（加点）", KEY_F3],
	"learn_4": ["升级终极技能（加点）", KEY_F4],
	"learn_all": ["一键加点（按加点顺序）", KEY_F5],
	"spell_1": ["召唤师技能 1", KEY_D],
	"spell_2": ["召唤师技能 2", KEY_F],
	"recall": ["回城", KEY_B],
	"passive_skill": ["被动专属技能键（如千面剧场）", KEY_T],
	"shop": ["商店", KEY_P],
	"buy_rec_1": ["购买推荐装备 1", KEY_1],
	"buy_rec_2": ["购买推荐装备 2", KEY_2],
	"buy_rec_3": ["购买推荐装备 3", KEY_3],
	"minimap_pos": ["小地图换位置", KEY_N],
	"skill_info": ["技能说明 / 加点", KEY_K],
	"inspect": ["查看装备（按住）", KEY_C],
	"map": ["大地图 / 指挥", KEY_M],
	"chat": ["聊天输入", KEY_ENTER],
	"ping": ["信号标记", KEY_G],
	"stop": ["停止行动", KEY_S],
	"attack_move": ["攻击移动（按 A 再左键点地面；Shift + 右键直接走 A）", KEY_A],
	"center_cam": ["视角回到英雄", KEY_SPACE],
	"cam_drag": ["视角拖动（按住 + 左键拖动；中键直接拖动）", KEY_ALT],
	"cam_lock": ["锁定 / 解锁视角", KEY_Y],
	"cancel_cast": ["取消施法 / 取消瞄准", KEY_X],
	"attack_range": ["显示普攻范围（按住）", KEY_V],
	"spectate_next": ["观战：下一位", KEY_TAB],
	"scoreboard": ["战绩面板", KEY_TAB],
}

const DEFAULTS := {
	"volume_master": 1.0,
	"volume_music": 0.7,
	"volume_sfx": 0.9,
	"volume_voice": 1.0,
	"vfx_quality": 2,        # 0 low, 1 medium, 2 high
	"screen_shake": 1.0,     # 0..1 multiplier
	"show_damage_numbers": true,
	"show_fps": false,
	"kill_banner": true,     # 击杀播报: kill / death banners (you, teammates, non-hero killers)
	"kill_banner_pos": 0.09, # banner top as a fraction of screen height: 0.07 更上, 0.09 上 (never the centre band)
	"kill_banner_size": 1.0, # 0.8 small, 1.0 normal, 1.25 large
	"fullscreen": false,
	"cam_sensitivity": 1.8, # 视角灵敏度: drag-pan multiplier 0.5 .. 3 (mouse + touch)
	"hud_scale": 1.0,       # desktop HUD size 0.8 .. 1.2
	"smart_cast": true,      # true: skill keys cast instantly at the cursor; false: key = aim, left click confirms, right click / Esc / same key cancels
	"hit_stop": true,        # 命中停顿: own hits briefly hold your / the target's sprite + camera kick (game never slows)
	"cam_edge_pan": false,   # 镜头贴边滚动: mouse at the window edge pans an unlocked camera (not the old `camera_edge_pan`)
	"hold_aim": true,        # 长按瞄准: hold a skill key to see its range / shape at the cursor, release to cast, Esc / X / S / right click cancels (a tap keeps the smart_cast behaviour)
	"control_scheme": "lol", # "lol": left click = move, right click = attack (red target mark); "classic": right/left click = move or attack (desktop only; touch ignores it)
	"show_attack_range": "target",  # basic-attack range ring: "target" = while targeting an enemy or holding the attack_range key, "always"
	"announcer": true,
	"guide_opacity": 1.0,    # 范围指示透明度: skill / attack-range indicator opacity multiplier 0.5 .. 1.5 (src/ui/ui_style.gd)
	"tower_range": true,     # show tower attack-range rings and threat colours
	"auto_learn": false,    # spend skill points automatically (off: the player picks with the + buttons / Ctrl+key)
	"show_recommend": true, # unused since v0.12 (the recommended strip was removed; kept so old settings files load)
	"quick_buy": true,      # quick-buy card above the bar's item area: pops up only once the next build item is affordable
	"minimap_corner": 3,    # 0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right
	"touch_controls": 0,    # 0 auto (phones / tablets), 1 always on, 2 off  (see src/core/touch_mode.gd)
	"touch_scale": 1.0,     # button size: 0.85 small / 1.0 medium (default) / 1.15 large
	"touch_opacity": 0.45,  # 0.25 .. 1 idle button opacity (a pressed button is drawn at 0.9)
	"touch_left_hand": false, # mirror the touch layout: buttons on the left, stick on the right
	"auto_update_check": true, # 启动时自动检查更新 (the 更新 screen can always check by hand)
	"update_mobile_warn": true, # Android: warn before downloading the apk (may use mobile data)
	"skipped_build": 0,    # update prompt: highest build the player chose 跳过此版本 for (see src/core/updater.gd)
	"max_fps": 0,           # 0 = automatic (60 on mobile, unlimited elsewhere)
}

static var _data: Dictionary = {}
static var _keys: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_data = DEFAULTS.duplicate()
	if TouchMode.is_mobile_os():
		_data["vfx_quality"] = 0   # phones: low effects by default (fewer particles, no sun shadows / glow)
	for a in ACTIONS.keys():
		_keys[a] = int(ACTIONS[a][1])
	if FileAccess.file_exists(PATH):
		var f = FileAccess.open(PATH, FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				for k in DEFAULTS.keys():
					if parsed.has(k):
						_data[k] = parsed[k]
				if not parsed.has("control_scheme"):
					_data["control_scheme"] = "classic"   # existing players keep the old right-click scheme until they change it
				var kb = parsed.get("keys", {})
				if kb is Dictionary:
					for a in kb.keys():
						if _keys.has(a):
							_keys[a] = int(kb[a])


## True when the desktop "left click = move, right click = attack" scheme is active (never in touch mode).
static func lol_controls() -> bool:
	return str(get_value("control_scheme")) == "lol" and not TouchMode.enabled()


## Persist to disk.
static func save() -> void:
	_ensure()
	var out = _data.duplicate()
	out["keys"] = _keys
	var f = FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(out, "\t"))


## Read a setting (falls back to its default).
static func get_value(key: String):
	_ensure()
	return _data.get(key, DEFAULTS.get(key))


## Write a setting in memory; call save() to persist.
static func set_value(key: String, value) -> void:
	_ensure()
	_data[key] = value


## Volume 0..1 of a bus ("master", "music", "sfx", "voice").
static func volume(bus: String) -> float:
	return float(get_value("volume_" + bus))


## Combined linear gain for a bus (bus * master).
static func gain(bus: String) -> float:
	# Master is applied by the Master audio bus (see apply_audio), so it is not multiplied in here.
	return volume(bus)


static func vfx_quality() -> int:
	return int(get_value("vfx_quality"))


## Particle / light budget multiplier for the effect quality: low 0.35, medium 0.7, high 1.0.
static func vfx_scale() -> float:
	return [0.35, 0.7, 1.0][clampi(vfx_quality(), 0, 2)]


## Keycode currently bound to an action.
static func key_for(action: String) -> int:
	_ensure()
	return int(_keys.get(action, KEY_NONE))


## Human readable key name, e.g. "Q", "Space".
static func key_name(action: String) -> String:
	var k = key_for(action)
	return OS.get_keycode_string(k) if k != KEY_NONE else "未绑定"


## Rebind an action. If another action already uses the key they are swapped.
static func rebind(action: String, keycode: int) -> void:
	_ensure()
	if not ACTIONS.has(action):
		return
	var old = int(_keys[action])
	for a in _keys.keys():
		if a != action and int(_keys[a]) == keycode and not _share_ok(a, action):
			_keys[a] = old
	_keys[action] = keycode


## Actions that may legitimately share a key (context-dependent).
static func _share_ok(a: String, b: String) -> bool:
	var pair = [a, b]
	pair.sort()
	return pair == ["scoreboard", "spectate_next"]


static func reset_keys() -> void:
	_ensure()
	for a in ACTIONS.keys():
		_keys[a] = int(ACTIONS[a][1])


static func reset_all() -> void:
	_ensure()
	_data = DEFAULTS.duplicate()
	if TouchMode.is_mobile_os():
		_data["vfx_quality"] = 0
	reset_keys()


## True when `event` is a fresh key press (no echo) bound to `action`.
static func is_pressed(event: InputEvent, action: String) -> bool:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return false
	var k = key_for(action)
	return k != KEY_NONE and (event.keycode == k or event.physical_keycode == k)


# ----------------------------------------------------------------------------- apply helpers

## Creates the 'Music', 'SFX' and 'Voice' buses under Master when missing (idempotent).
static func ensure_buses() -> void:
	for bus_name in ["Music", "SFX", "Voice"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx = AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


## Applies the saved volumes to the audio buses (creating them first if needed). Call at startup and after edits.
static func apply_audio() -> void:
	ensure_buses()
	var map = {"Master": "master", "Music": "music", "SFX": "sfx", "Voice": "voice"}
	for bus_name in map.keys():
		var idx = AudioServer.get_bus_index(bus_name)
		if idx == -1:
			continue
		var v = clamp(volume(map[bus_name]), 0.0, 1.0)
		AudioServer.set_bus_volume_db(idx, linear_to_db(max(v, 0.0001)))
		AudioServer.set_bus_mute(idx, v <= 0.001)


## Applies display settings (fullscreen) to the main window.
static func apply_display() -> void:
	var want = bool(get_value("fullscreen"))
	var mode = DisplayServer.window_get_mode()
	var is_full = mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if want and not is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not want and is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


## Applies the frame-rate cap: the "max_fps" setting, or 60 on phones / tablets (saves battery and heat).
static func apply_fps() -> void:
	var f = int(get_value("max_fps"))
	if f <= 0 and TouchMode.is_mobile_os():
		f = 60
	Engine.max_fps = maxi(f, 0)


## Applies audio, display and frame-rate settings.
static func apply_all() -> void:
	apply_audio()
	apply_display()
	apply_fps()
	var loop = Engine.get_main_loop()
	if loop is SceneTree:
		TouchMode.apply_window((loop as SceneTree).root)
