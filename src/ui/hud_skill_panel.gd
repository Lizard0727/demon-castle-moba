class_name HudSkillPanel
extends PanelContainer
## Skill info / level-up panel (key K): big icon, name, key, description, level, cooldown and damage per level,
## [+] learn buttons, free points and the auto-learn checkbox. Also hosts the static skill-number helpers
## (current / next-level values) shared with the HUD slot tooltips.

const ROLE_NAMES = {"damage": "输出", "cc": "控制", "heal": "治疗", "shield": "护盾", "engage": "突进", "escape": "脱身",
	"buff": "增益", "summon": "召唤", "zone": "区域", "ult": "大招"}
const ROLE_PURPOSE = {
	"damage": "用来输出伤害：消耗对手、收割残血、清理兵线。",
	"cc": "用来控制：打断敌人、保护队友、锁定目标。",
	"heal": "用来治疗：为自己和队友续航，抢救残血。",
	"shield": "用来护盾：抵挡爆发伤害，保护自己或队友。",
	"engage": "用来突进：拉近距离开团或追击残血。",
	"escape": "用来脱身：躲开技能，撤离战场。",
	"buff": "用来增益：强化自己或队友，开团前使用。",
	"summon": "用来召唤：放出随从分担火力、牵制敌人。",
	"zone": "用来控场：占据区域，逼退敌人，封锁路线。",
	"ult": "大招：决定团战的关键技能，留给关键时刻。",
}
const GOLD = "#f0cc70"

var arena = null
var player = null
var _rows = []
var _points_label = null
var _auto_box = null
var _auto_on = true
var _t = 0.0


# ------------------------------------------------------------------ static helpers (also used by tooltips)

static func max_level(p, idx):
	var cfg = p.arena.balance["hero"]
	return int(cfg["skill_ult_max"] if idx == 3 else cfg["skill_normal_max"])


## Hero level required to learn the next level of skill idx (-1 at max).
static func unlock_level(p, idx):
	var cfg = p.arena.balance["hero"]
	var cur = p.skill_level(idx)
	if cur >= max_level(p, idx):
		return -1
	if idx == 3:
		return int(cfg["ult_unlock_levels"][cur])
	return cur * int(cfg["normal_unlock_step"]) + 1


static func role_of(p, idx):
	var sk = p.skills[idx]["data"]
	var r = str(Skills.ai_role(sk))
	if idx == 3 and not ROLE_NAMES.has(r):
		r = "ult"
	return r


static func role_label(p, idx):
	var r = role_of(p, idx)
	var base = ROLE_NAMES.get(r, "输出")
	return ("大招 · " + base) if idx == 3 and r != "ult" else base


static func per_level(p, idx):
	var slot = p.skills[idx]
	return Skills.skill_per_level(p, slot["data"], slot)


static func scale_at(p, idx, lvl):
	return 1.0 + per_level(p, idx) * float(maxi(lvl - 1, 0))


static func cd_at(p, idx, lvl):
	var cfg = p.arena.balance["hero"]
	var sk = p.skills[idx]["data"]
	var per = float(sk.get("scale", {}).get("cd_per_level", cfg["ult_cd_per_level"] if idx == 3 else cfg["cd_per_level"]))
	return float(sk["cd"]) * (1.0 - per * float(maxi(lvl - 1, 0)))


## Hero-level/gear multiplier of skill numbers WITHOUT the skill-level part.
static func power_base(p, idx):
	var slot = p.skills[idx]
	var sk = slot["data"]
	var cur = Skills.power_of(p, sk, slot)
	return cur / scale_at(p, idx, p.skill_level(idx))


## Level-1 base numbers of a skill: array of [label, value] (damage / heal / shield, zones per tick).
static func numbers(sk):
	sk = Skills.normalize(sk)
	var out = []
	var seen = {}
	_collect(sk, "", out, seen)
	return out


static func _collect(d, path, out, seen):
	for k in d.keys():
		var v = d[k]
		if v is Dictionary:
			if k in ["desc", "scale", "summon"]:
				continue
			_collect(v, path + "." + str(k), out, seen)
		elif k in ["damage", "heal", "shield"] and (v is float or v is int) and float(v) > 0.0:
			var base = {"damage": "伤害", "heal": "治疗", "shield": "护盾"}[k]
			var label = base
			if path.contains("zone") or path.contains("end_zone"):
				label = "区域" + base + "/跳"
			elif path.contains("next_attack"):
				label = "强化普攻" + base
			if not seen.has(label) and out.size() < 4:
				seen[label] = true
				out.append([label, float(v)])


static func level_values(p, idx, lvl):
	var out = []
	var sk = p.skills[idx]["data"]
	var mult = power_base(p, idx) * scale_at(p, idx, lvl)
	for n in numbers(sk):
		out.append([n[0], n[1] * mult])
	return out


## BBCode tooltip for the HUD skill slot idx.
static func tip_bb(p, idx, key_text):
	var sk = p.skills[idx]["data"]
	var lvl = p.skill_level(idx)
	var mx = max_level(p, idx)
	var lines = []
	var lv_txt = "[color=#9a9aa8]未学习[/color]" if lvl <= 0 else "[color=#8fe08a]等级 %d/%d[/color]" % [lvl, mx]
	lines.append("[b][color=%s]%s  [%s][/color][/b]   %s" % [GOLD, sk["name"], key_text, lv_txt])
	var shown = maxi(lvl, 1)
	lines.append("[color=#c8a0ff]%s[/color]   冷却 %.1f 秒" % [role_label(p, idx), cd_at(p, idx, shown)])
	lines.append(str(sk.get("desc", "")))
	var cur = level_values(p, idx, shown)
	if not cur.is_empty():
		var parts = []
		for n in cur:
			parts.append("%s [color=#ffd870]%d[/color]" % [n[0], int(round(n[1]))])
		lines.append("当前数值（含英雄等级与装备）：" + "  ".join(PackedStringArray(parts)))
	if lvl >= 1 and lvl < mx:
		var nxt = level_values(p, idx, lvl + 1)
		var parts = []
		for i in range(nxt.size()):
			parts.append("%s %d (+%d)" % [nxt[i][0], int(round(nxt[i][1])), int(round(nxt[i][1] - cur[i][1]))])
		parts.append("冷却 %.1f" % cd_at(p, idx, lvl + 1))
		lines.append("[color=#8fe08a]下一级：[/color]" + "  ".join(PackedStringArray(parts)))
	if p.can_learn(idx):
		lines.append("[color=%s]可加点：点击 [+] 或 Ctrl+%s[/color]" % [GOLD, key_text])
	elif lvl < mx:
		var need = unlock_level(p, idx)
		if p.skill_points() <= 0:
			lines.append("[color=#9a9aa8]没有可用技能点（下一级需要英雄 %d 级）[/color]" % need)
		else:
			lines.append("[color=#e08a7a]下一级需要英雄 %d 级[/color]" % need)
	else:
		lines.append("[color=#9a9aa8]已满级[/color]")
	return "\n".join(PackedStringArray(lines))


# --------------------------------------------------------------------------------- panel

func setup(p_arena, p_player):
	arena = p_arena
	player = p_player
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 30
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var head = HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	box.add_child(head)
	var title = Label.new()
	title.text = "技能说明 / 加点"
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
	title.add_theme_font_size_override("font_size", 22)
	head.add_child(title)
	_points_label = Label.new()
	_points_label.add_theme_font_size_override("font_size", 18)
	head.add_child(_points_label)
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_auto_box = Button.new()
	_auto_box.toggle_mode = true
	_auto_box.tooltip_text = "开启后升级时自动分配技能点（按英雄推荐加点顺序）"
	_auto_box.toggled.connect(func(v):
		Settings.set_value("auto_learn", v)
		Settings.save()
		_sync_auto())
	head.add_child(_auto_box)
	var close = Button.new()
	close.text = "✕"
	close.pressed.connect(func(): visible = false)
	head.add_child(close)
	for i in range(player.skills.size()):
		box.add_child(_build_row(i))
	_sync_auto()
	var foot = Label.new()
	foot.text = "按 %s 或 Esc 关闭    Ctrl+技能键 也可以加点    Q/W/E 最高 %d 级，大招最高 %d 级    数值为固定部分（不含攻击力加成）" % [Settings.key_name("skill_info"),
		int(arena.balance["hero"]["skill_normal_max"]), int(arena.balance["hero"]["skill_ult_max"])]
	foot.add_theme_font_size_override("font_size", 14)
	foot.add_theme_color_override("font_color", Color(0.7, 0.66, 0.74))
	box.add_child(foot)


func _build_row(i):
	var pc = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.075, 0.14, 0.9)
	sb.border_color = Color(0.4, 0.32, 0.22)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(6)
	pc.add_theme_stylebox_override("panel", sb)
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	pc.add_child(h)
	var icon = TextureRect.new()
	var sk = player.skills[i]["data"]
	icon.texture = load("res://assets/art/skill_%s_%s.png" % [player.hero_data["id"], sk["key"]])
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(76, 76)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(icon)
	var rt = RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.custom_minimum_size = Vector2(640, 0)
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.add_theme_font_size_override("normal_font_size", 14)
	rt.add_theme_font_size_override("bold_font_size", 17)
	h.add_child(rt)
	var b = Button.new()
	b.text = "＋"
	b.custom_minimum_size = Vector2(44, 44)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_color_override("font_color", Color(1, 0.88, 0.4))
	b.pressed.connect(func():
		if player.learn_skill(i):
			arena.sfx("level_up")
			refresh())
	h.add_child(b)
	_rows.append({"icon": icon, "text": rt, "btn": b, "icon_dim": icon})
	return pc


func _sync_auto():
	_auto_on = bool(Settings.get_value("auto_learn"))
	_auto_box.set_pressed_no_signal(_auto_on)
	_auto_box.text = ("[√] 自动加点：开" if _auto_on else "[  ] 自动加点：关")
	_auto_box.add_theme_color_override("font_color", Color(0.55, 0.9, 0.5) if _auto_on else Color(0.8, 0.75, 0.7))


func open_panel(v = null):
	visible = (not visible) if v == null else v
	if visible:
		_sync_auto()
		refresh()


func _process(delta):
	if not visible or player == null:
		return
	_t -= delta
	if _t <= 0.0:
		_t = 0.25
		refresh()


func refresh():
	var pts = player.skill_points()
	_points_label.text = "可用技能点：%d    英雄等级 %d" % [pts, player.level]
	_points_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3) if pts > 0 else Color(0.7, 0.66, 0.74))
	var keys = ["skill_1", "skill_2", "skill_3", "skill_4"]
	for i in range(_rows.size()):
		var sk = player.skills[i]["data"]
		var lvl = player.skill_level(i)
		var mx = max_level(player, i)
		var r = _rows[i]
		var role = role_of(player, i)
		var lines = []
		var pips = "●".repeat(lvl) + "○".repeat(maxi(mx - lvl, 0))
		lines.append("[b][color=%s]%s[/color][/b]  [color=#e8d8b0][%s][/color]   [color=#8fe08a]%s[/color] %s" % [GOLD, sk["name"], Settings.key_name(keys[i]),
			"等级 %d/%d" % [lvl, mx] if lvl > 0 else "未学习", pips])
		lines.append("[color=#c8a0ff]这个技能适合：%s[/color]  %s" % [role_label(player, i), ROLE_PURPOSE.get(role, "")])
		lines.append(str(sk.get("desc", "")))
		var cds = []
		for l in range(1, mx + 1):
			cds.append(("[color=#ffd870]%.1f[/color]" if l == lvl else "%.1f") % cd_at(player, i, l))
		lines.append("冷却（1→%d 级）：%s 秒" % [mx, " / ".join(PackedStringArray(cds))])
		var base = numbers(sk)
		for n in range(base.size()):
			var vs = []
			for l in range(1, mx + 1):
				var v = int(round(level_values(player, i, l)[n][1]))
				vs.append(("[color=#ffd870]%d[/color]" if l == lvl else "%d") % v)
			lines.append("%s：%s" % [base[n][0], " / ".join(PackedStringArray(vs))])
		r["text"].text = "\n".join(PackedStringArray(lines))
		r["icon"].modulate = Color.WHITE if lvl > 0 else Color(0.35, 0.35, 0.4)
		var can = player.can_learn(i)
		r["btn"].disabled = not can
		r["btn"].visible = lvl < mx
		r["btn"].tooltip_text = "学习 / 升级" if can else ("需要英雄 %d 级且有技能点" % unlock_level(player, i) if lvl < mx else "")
