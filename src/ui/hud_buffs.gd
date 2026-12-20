class_name HudBuffs
extends Control
## Neutral buff strip: small 34 px cells above the health orb for every active buff of the player's team and of the
## player himself (camp buffs 清明 / 狂怒, 深渊巨兽 stacks, 魔王祝福, 暗潮, 魔王之影). Hover = tooltip, click = detail popup.
## The leftmost "BUFF" button opens the codex listing every neutral buff of the game (numbers from match_balance.json).

const CELL = 34.0
const GAP = 4.0
const LANE_NAMES = ["深渊路", "祭坛路", "海潮路"]
## Camp-buff effect numbers implemented in unit.gd (not in match_balance.json); camp_buff.clarity_cdr etc. override them if added.
const CLARITY_CDR = 0.12
const CLARITY_SANITY = 3.0
const FURY_DMG = 0.15

var arena = null
var player = null
var tip = null
var entries = []
var _button = null
var _cells = []
var _popup = null
var _popup_text = null
var _popup_id = ""
var _codex = null
var _t = 0.0
var _overlay = null


func setup(p_arena, p_tip, overlay = null):
	_overlay = overlay if overlay != null else self
	arena = p_arena
	player = arena.player
	tip = p_tip
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(300, CELL)
	_button = BuffCell.new()
	_button.kind = "button"
	_button.size = Vector2(CELL + 6, CELL)
	_button.col = Color(0.8, 0.62, 0.3)
	_button.text = ""
	_button.pressed.connect(toggle_codex)
	add_child(_button)
	tip.add_region(_button, func(): return "[b][color=#f0cc70]中立增益图鉴[/color][/b]\n点击查看每种野怪击杀后能获得的 Buff。")
	_build_popup()
	_build_codex()
	refresh()


# ----------------------------------------------------------------------------- data

func _t_fmt(secs):
	return "%d:%02d" % [int(secs) / 60, int(secs) % 60]


func collect():
	var out = []
	var bal = arena.balance
	var cb = bal["camp_buff"]
	var clar = player.status.get("clarity", null)
	if clar != null:
		var cdr = float(cb.get("clarity_cdr", CLARITY_CDR))
		var san = float(cb.get("clarity_sanity", CLARITY_SANITY))
		out.append({"id": "clarity", "name": "清明", "glyph": "清", "color": Color(0.45, 0.78, 1.0), "secs_left": float(clar["left"]), "total": float(cb["buff_secs"]),
			"source": "击杀野区的灯魂守卫", "lines": ["冷却速度 +%d%%（技能冷却更快恢复）" % int(round(cdr * 100.0)), "理智回复 +%s / 秒" % String.num(san, 1),
			"持续 %d 秒，到期消失。" % int(cb["buff_secs"])]})
	var fur = player.status.get("fury", null)
	if fur != null:
		var d = float(cb.get("fury_dmg", FURY_DMG))
		out.append({"id": "fury", "name": "狂怒", "glyph": "怒", "color": Color(1.0, 0.4, 0.3), "secs_left": float(fur["left"]), "total": float(cb["buff_secs"]),
			"source": "击杀野区的血怒兽", "lines": ["造成的伤害 +%d%%" % int(round(d * 100.0)), "持续 %d 秒，到期消失。" % int(cb["buff_secs"])]})
	var team_entries = arena.team_buffs(player.team) if arena.has_method("team_buffs") else _raw_team_buffs()
	for e in team_entries:
		out.append(_from_team_entry(e))
	if arena.dark_tide_left > 0.0:
		var dt = bal["dark_tide"]
		var safe = arena.near_friendly_light(player)
		out.append({"id": "dark_tide", "name": "暗潮", "glyph": "潮", "color": Color(0.62, 0.35, 0.95), "secs_left": arena.dark_tide_left, "total": float(dt["duration"]),
			"source": "周期性事件（每 %d 秒一次）" % int(dt["interval"]), "lines": ["灯光范围外的所有英雄每秒损失 %s 点理智" % String.num(float(dt["drain"]), 1),
			"你现在%s" % ("在友方灯光范围内，不受影响。" if safe else "不在灯光范围内，正在损失理智！回到防御塔或水晶的灯光里。")]})
	for u in arena.units:
		if is_instance_valid(u) and not u.dead and u.team == player.team and u.kind == "super_minion" and u.has_meta("shadow_lord"):
			var sh = bal["boss"].get("shadow", {})
			var lane_i = clampi(int(u.lane), 0, 2)
			out.append({"id": "shadow", "name": str(sh.get("name", "魔王之影")), "glyph": "影", "color": Color(0.8, 0.35, 0.9), "secs_left": -1.0, "total": 0.0,
				"text": "%d%%" % int(round(100.0 * u.hp / maxf(u.max_hp, 1.0))),
				"source": "击败魔王后召唤的友军巨人", "lines": ["正沿%s推进" % LANE_NAMES[lane_i], "生命 %d / %d    攻击 %d" % [int(u.hp), int(u.max_hp), int(u.atk)],
				"对防御塔伤害 ×%s" % String.num(float(sh.get("tower_dmg_mult", 1.0)), 1),
				"它存活期间全队兵线强化 +30%" if bool(bal["boss"].get("empower_until_lord_dies", false)) else "击败魔王后 %d 秒内全队兵线强化 +30%%" % int(bal["boss"]["buff_secs"])]})
			break
	return out


func _raw_team_buffs():
	var out = []
	var team = player.team
	if arena.beast_stacks.get(team, 0) > 0:
		out.append({"id": "beast", "name": "深渊巨兽之力", "desc": "", "color": Color(0.2, 0.8, 0.85), "secs_left": -1.0, "stacks": arena.beast_stacks[team]})
	if player.team_buff_left > 0.0:
		out.append({"id": "boss", "name": "魔王祝福", "desc": "", "color": Color(0.75, 0.3, 0.85), "secs_left": player.team_buff_left, "stacks": 1})
	return out


func _from_team_entry(e):
	var bal = arena.balance
	var lines = []
	var src = ""
	var total = 0.0
	var id = str(e.get("id", ""))
	if id == "beast":
		var b = bal["beast"]
		var st = int(e.get("stacks", 1))
		src = "击杀深渊巨兽（全队共享，永久）"
		lines.append("当前 %d / %d 层：全队伤害 +%d%%" % [st, int(b["max_stacks"]), int(round(st * float(b["stack_dmg"]) * 100.0))])
		lines.append("每层 +%d%% 伤害，最多 %d 层" % [int(round(float(b["stack_dmg"]) * 100.0)), int(b["max_stacks"])])
	elif id == "boss":
		var b = bal["boss"]
		total = float(b["buff_secs"])
		src = "击杀魔王（全队共享 %d 秒）" % int(total)
		lines.append("全队伤害 +%d%%" % int(round((float(b["buff_dmg"]) - 1.0) * 100.0)))
		if b.has("buff_regen_pct"):
			lines.append("每秒回复 %s%% 最大生命" % String.num(float(b["buff_regen_pct"]) * 100.0, 1))
		if b.has("buff_respawn_mult"):
			lines.append("复活时间 -%d%%" % int(round((1.0 - float(b["buff_respawn_mult"])) * 100.0)))
		if b.get("empower_minions", false):
			lines.append("我方兵线获得强化")
	var d = str(e.get("desc", ""))
	if d != "":
		lines.append("[color=#9a9aa8]%s[/color]" % d)
	var stacks = int(e.get("stacks", 1))
	return {"id": id, "name": str(e.get("name", id)), "glyph": "兽" if id == "beast" else ("魔" if id == "boss" else str(e.get("name", "?")).substr(0, 1)),
		"color": e.get("color", Color(0.8, 0.8, 0.8)), "secs_left": float(e.get("secs_left", -1.0)), "total": total,
		"text": ("x%d" % stacks) if id == "beast" else "", "source": src, "lines": lines}


# ------------------------------------------------------------------------------ strip

func refresh():
	entries = collect()
	while _cells.size() < entries.size():
		var c = BuffCell.new()
		c.size = Vector2(CELL, CELL)
		add_child(c)
		var idx = _cells.size()
		c.pressed.connect(_on_cell.bind(idx))
		tip.add_region(c, _cell_tip.bind(idx))
		_cells.append(c)
	var x = _button.size.x + GAP
	for i in range(_cells.size()):
		var c = _cells[i]
		c.visible = i < entries.size()
		if i < entries.size():
			var e = entries[i]
			c.position = Vector2(x, 0)
			x += CELL + GAP
			c.glyph = e["glyph"]
			c.col = e["color"]
			c.selected = (_popup_id == e["id"] and _popup.visible)
			if e.has("text") and e["text"] != "":
				c.text = e["text"]
			elif e["secs_left"] >= 0.0:
				c.text = _t_fmt(e["secs_left"]) if e["secs_left"] >= 100.0 else "%d" % int(ceil(e["secs_left"]))
			else:
				c.text = ""
			c.frac = clampf(e["secs_left"] / e["total"], 0.0, 1.0) if e["total"] > 0.0 and e["secs_left"] >= 0.0 else -1.0
			c.queue_redraw()
	_button.queue_redraw()
	if _popup.visible:
		var found = false
		for e in entries:
			if e["id"] == _popup_id:
				_fill_popup(e)
				found = true
		if not found:
			_popup.visible = false


func _entry_bb(e):
	var t = "[b][color=#%s]%s[/color][/b]" % [e["color"].lightened(0.25).to_html(false), e["name"]]
	if e["secs_left"] >= 0.0:
		t += "    剩余 %.0f 秒" % e["secs_left"]
	t += "\n[color=#9a9aa8]来源：%s[/color]" % e["source"]
	for l in e["lines"]:
		t += "\n" + (l if l.begins_with("[") else "[color=#8fe08a]%s[/color]" % l)
	return t


func _cell_tip(i):
	if i >= entries.size():
		return ""
	return _entry_bb(entries[i]) + "\n[color=#9a9aa8]点击查看详情[/color]"


func _process(delta):
	if player == null:
		return
	_t -= delta
	if _t <= 0.0:
		_t = 0.2
		refresh()
	if _popup.visible:
		_place_popup()


func _on_cell(i):
	if i >= entries.size():
		return
	var id = entries[i]["id"]
	if _popup.visible and _popup_id == id:
		_popup.visible = false
	else:
		_popup_id = id
		_fill_popup(entries[i])
		_popup.visible = true
		_popup_x = _cells[i].position.x
		_place_popup()
	refresh()


var _popup_x = 0.0


func _build_popup():
	_popup = PanelContainer.new()
	_popup.visible = false
	_popup.z_index = 40
	_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.035, 0.08, 0.97)
	sb.border_color = Color(0.78, 0.6, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(10)
	_popup.add_theme_stylebox_override("panel", sb)
	_popup_text = RichTextLabel.new()
	_popup_text.bbcode_enabled = true
	_popup_text.fit_content = true
	_popup_text.scroll_active = false
	_popup_text.custom_minimum_size = Vector2(250, 0)
	_popup_text.add_theme_font_size_override("normal_font_size", 15)
	_popup_text.add_theme_font_size_override("bold_font_size", 18)
	_popup.add_child(_popup_text)
	add_child(_popup)


func _fill_popup(e):
	_popup_text.text = _entry_bb(e)


func _place_popup():
	_popup.size = Vector2(_popup.get_combined_minimum_size().x, 0)
	_popup.position = Vector2(_popup_x, -_popup.size.y - 8.0)


func close_popup():
	_popup.visible = false


func is_popup_open():
	return _popup.visible


func close_codex():
	_codex.visible = false


func _unhandled_input(event):
	if _popup.visible and event is InputEventMouseButton and event.pressed:
		_popup.visible = false
	if _codex.visible and TouchMode.is_cancel_key(event):
		_codex.visible = false
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------------------ codex

func toggle_codex():
	_codex.visible = not _codex.visible


func is_codex_open():
	return _codex.visible


func codex_entries():
	var b = arena.balance
	var cb = b["camp_buff"]
	var be = b["beast"]
	var bo = b["boss"]
	var dt = b["dark_tide"]
	var cdr = float(cb.get("clarity_cdr", CLARITY_CDR))
	var san = float(cb.get("clarity_sanity", CLARITY_SANITY))
	var fd = float(cb.get("fury_dmg", FURY_DMG))
	var sh = bo.get("shadow", {})
	return [
		{"glyph": "清", "color": Color(0.45, 0.78, 1.0), "name": "清明", "from": "灯魂守卫（野区蓝色野怪，生命 %d，重生 %d 秒）" % [int(cb["hp"]), int(cb["respawn"])],
			"lines": ["击杀者获得 %d 秒：冷却速度 +%d%%，理智回复 +%s / 秒" % [int(cb["buff_secs"]), int(round(cdr * 100.0)), String.num(san, 1)]]},
		{"glyph": "怒", "color": Color(1.0, 0.4, 0.3), "name": "狂怒", "from": "血怒兽（野区红色野怪，生命 %d，重生 %d 秒）" % [int(cb["hp"]), int(cb["respawn"])],
			"lines": ["击杀者获得 %d 秒：造成的伤害 +%d%%" % [int(cb["buff_secs"]), int(round(fd * 100.0))]]},
		{"glyph": "兽", "color": Color(0.2, 0.8, 0.85), "name": be.get("buff_name", "深渊巨兽之力"), "from": "深渊巨兽（河道，%s 首次出现，之后每 %d 秒重生，生命 %d）" % [_t_fmt(be["first_spawn"]), int(be["respawn"]), int(be["hp"])],
			"lines": ["每层：全队伤害 +%d%%，最多 %d 层，永久有效" % [int(round(float(be["stack_dmg"]) * 100.0)), int(be["max_stacks"])], "全队立刻获得 %d 金币" % int(be["stack_gold"]), _jungle_line(b)]},
		{"glyph": "魔", "color": Color(0.75, 0.3, 0.85), "name": bo.get("buff_name", "魔王祝福"), "from": "魔王（地图中央，%s 首次出现，之后每 %d 秒重生，生命 %d）" % [_t_fmt(bo["first_spawn"]), int(bo["respawn"]), int(bo["hp"])],
			"lines": [("%d 秒内全队伤害 +%d%%，每秒回复 %s%% 最大生命，复活时间 -%d%%；兵线强化 +30%%，持续到魔王之影阵亡" if bool(bo.get("empower_until_lord_dies", false)) else "%d 秒内全队伤害 +%d%%，每秒回复 %s%% 最大生命，复活时间 -%d%%，兵线强化 +30%%") % [int(bo["buff_secs"]), int(round((float(bo["buff_dmg"]) - 1.0) * 100.0)),
				String.num(float(bo.get("buff_regen_pct", 0.0)) * 100.0, 1), int(round((1.0 - float(bo.get("buff_respawn_mult", 1.0))) * 100.0))],
				"同时召唤 %s（生命 %d，对防御塔伤害 ×%s）沿兵线推进" % [sh.get("name", "魔王之影"), int(sh.get("hp", 0)), String.num(float(sh.get("tower_dmg_mult", 1.0)), 1)],
				"靠近魔王会持续消耗理智", _jungle_line(b)]},
		{"glyph": "潮", "color": Color(0.62, 0.35, 0.95), "name": "暗潮", "from": "周期事件（%s 首次，之后每 %d 秒）" % [_t_fmt(dt["first"]), int(dt["interval"])],
			"lines": ["持续 %d 秒（提前 %d 秒预警）：灯光范围外每秒损失 %s 点理智" % [int(dt["duration"]), int(dt["warn_secs"]), String.num(float(dt["drain"]), 1)], "这是对所有人的负面效果，躲进友方防御塔 / 水晶的灯光里。"]},
	]


## Jungle rule line shown in the buff codex for the two bosses (balance `jungle`, docs/jungle.md).
func _jungle_line(b):
	var j = b.get("jungle", {})
	return "未携带「猎杀」的英雄对其伤害 -%d%%；它造成的伤害 +%d%%" % [int(round((1.0 - float(j.get("boss_dmg_taken_mult_no_smite", 0.6))) * 100.0)),
		int(round((float(j.get("boss_dmg_dealt_mult", 1.4)) - 1.0) * 100.0))]


func _build_codex():
	_codex = PanelContainer.new()
	_codex.visible = false
	_codex.z_index = 35
	_codex.mouse_filter = Control.MOUSE_FILTER_STOP
	_codex.anchor_left = 0.5
	_codex.anchor_right = 0.5
	_codex.anchor_top = 0.5
	_codex.anchor_bottom = 0.5
	_codex.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_codex.grow_vertical = Control.GROW_DIRECTION_BOTH
	_codex.offset_top = -44.0
	_codex.offset_bottom = -44.0
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_codex.add_child(box)
	var head = HBoxContainer.new()
	box.add_child(head)
	var title = Label.new()
	title.text = "中立增益图鉴"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close = Button.new()
	close.text = "✕"
	close.pressed.connect(func(): _codex.visible = false)
	head.add_child(close)
	for e in codex_entries():
		var h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		box.add_child(h)
		var g = BuffCell.new()
		g.kind = "glyph"
		g.glyph = e["glyph"]
		g.col = e["color"]
		g.custom_minimum_size = Vector2(44, 44)
		g.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h.add_child(g)
		var rt = RichTextLabel.new()
		rt.bbcode_enabled = true
		rt.fit_content = true
		rt.scroll_active = false
		rt.custom_minimum_size = Vector2(560, 0)
		rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rt.add_theme_font_size_override("normal_font_size", 14)
		rt.add_theme_font_size_override("bold_font_size", 18)
		var t = "[b][color=#%s]%s[/color][/b]\n[color=#9a9aa8]来源：%s[/color]" % [e["color"].lightened(0.25).to_html(false), e["name"], e["from"]]
		for l in e["lines"]:
			t += "\n[color=#8fe08a]%s[/color]" % l
		rt.text = t
		h.add_child(rt)
	var foot = Label.new()
	foot.text = "点击左下角 BUFF 按钮或按 Esc 关闭；已获得的增益会显示在生命球上方的小图标里，点击图标查看详情。"
	foot.add_theme_font_size_override("font_size", 13)
	foot.add_theme_color_override("font_color", Color(0.7, 0.66, 0.74))
	box.add_child(foot)
	_overlay.add_child(_codex)
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.045, 0.09, 0.97)
	sb.border_color = Color(0.78, 0.6, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(12)
	_codex.add_theme_stylebox_override("panel", sb)


## One small square: buff icon cell, the "BUFF" button, or a plain glyph disc (codex).
class BuffCell extends Control:
	signal pressed
	var kind = "buff"        # buff | button | glyph
	var glyph = "?"
	var col = Color.WHITE
	var text = ""
	var frac = -1.0          # remaining fraction 0..1 (-1 none)
	var selected = false
	var _hover = false

	func _init():
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _ready():
		mouse_entered.connect(func(): _hover = true; queue_redraw())
		mouse_exited.connect(func(): _hover = false; queue_redraw())
		if kind == "glyph":
			mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _gui_input(event):
		if kind != "glyph" and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			pressed.emit()
			accept_event()

	func _draw():
		var r = Rect2(Vector2.ZERO, size)
		var f = get_theme_default_font()
		if kind == "button":
			draw_rect(r, Color(0.14, 0.1, 0.06, 0.95) if not _hover else Color(0.26, 0.18, 0.08, 0.98))
			draw_rect(r, col, false, 2.0)
			var t = "BUFF"
			var ts = f.get_string_size(t, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
			draw_string(f, Vector2((size.x - ts.x) * 0.5, size.y * 0.5 + 2), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.88, 0.5))
			var t2 = "图鉴"
			var ts2 = f.get_string_size(t2, HORIZONTAL_ALIGNMENT_CENTER, -1, 11)
			draw_string(f, Vector2((size.x - ts2.x) * 0.5, size.y * 0.5 + 14), t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.8, 0.7, 0.55))
			return
		draw_rect(r, col.darkened(0.78))
		var fs = int(size.y * 0.62)
		var gs = f.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		var gp = Vector2((size.x - gs.x) * 0.5, size.y * 0.5 + gs.y * 0.28)
		draw_string_outline(f, gp, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.9))
		draw_string(f, gp, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.lightened(0.3))
		if frac >= 0.0:
			draw_rect(Rect2(Vector2(0, size.y - 3), Vector2(size.x * frac, 3)), col)
		var border = col if not (_hover or selected) else Color(1, 1, 1)
		draw_rect(r, border, false, 2.0)
		if text != "":
			var tfs = 12
			var ts = f.get_string_size(text, HORIZONTAL_ALIGNMENT_RIGHT, -1, tfs)
			var tp = Vector2(size.x - ts.x - 2, size.y - 5)
			draw_string_outline(f, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, 4, Color(0, 0, 0, 0.95))
			draw_string(f, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, Color(1, 0.95, 0.8))
