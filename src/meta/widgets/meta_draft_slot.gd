class_name MetaDraftSlot
extends Control
## One player's card in champion select: portrait ('?' until picked), name, AI level (colour coded),
## hero name / 'picking' state and the two summoner spell chips.

var player: Dictionary = {}
var state: String = "waiting"     # waiting | picking | locked
var hero_id: String = ""
var is_you: bool = false
## 匹配: the enemy's pick stays hidden until the loading screen (portrait '?', no hero name, no spells).
var conceal: bool = false
## Summoner spell chips (off for the enemy team in champion select: they are revealed on the loading screen).
var show_spells: bool = true
var _portrait: MetaPortrait
var _name: Label
var _level: Label
var _status: Label
var _t: float = 0.0
var _lock_flash: float = 0.0


func _init(p_player: Dictionary = {}) -> void:
	player = p_player
	is_you = bool(player.get("is_player", false))
	custom_minimum_size = Vector2(250, 96)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_PASS   # hover shows the summoner spells (tooltip)
	_portrait = MetaPortrait.new("", Vector2(80, 80))
	_portrait.position = Vector2(8, 8)
	add_child(_portrait)
	_name = MetaUI.label(str(player.get("name", "")), 17, MetaUI.GOLD_HI if is_you else MetaUI.CREAM)
	_name.position = Vector2(96, 6)
	_name.size = Vector2(148, 22)
	_name.clip_text = true
	add_child(_name)
	var lvl_text = "玩家（你）" if is_you else (MetaData.bot_tag() if str(player.get("ai_level", "")) != "" else "玩家")
	var lvl_col = MetaUI.GOLD_HI if is_you else MetaUI.DIM
	_level = MetaUI.label(lvl_text, 13, lvl_col)
	_level.position = Vector2(96, 28)
	_level.size = Vector2(148, 18)
	add_child(_level)
	_status = MetaUI.label("等待中", 14, MetaUI.DIM)
	_status.position = Vector2(96, 49)
	_status.size = Vector2(148, 18)
	_status.clip_text = true
	add_child(_status)


## Sets the displayed hero. `locked` true = final pick.
func set_hero(id: String, locked: bool) -> void:
	if conceal:
		_set_concealed(id, locked)
		return
	hero_id = id
	_portrait.set_hero(id)
	_portrait.dim = 0.0 if locked else 0.45
	if locked:
		state = "locked"
		_lock_flash = 1.0
		_status.text = MetaData.hero_short_name(id)
		_status.add_theme_color_override("font_color", MetaUI.CREAM)
	elif id != "":
		_status.text = "选择中…" + (("  " + MetaData.hero_short_name(id)) if is_you else "")
		_status.add_theme_color_override("font_color", MetaUI.DIM)
	_portrait.queue_redraw()


## Hidden enemy pick: keeps the '?' portrait and only says whether the player has locked in.
func _set_concealed(id: String, locked: bool) -> void:
	hero_id = ""
	_portrait.set_hero("")
	_portrait.dim = 0.0 if locked else 0.45
	if locked:
		state = "locked"
		_lock_flash = 1.0
		_status.text = "已锁定"
		_status.add_theme_color_override("font_color", MetaUI.CREAM)
	elif id != "":
		_status.text = "选择中…"
		_status.add_theme_color_override("font_color", MetaUI.DIM)
	_portrait.queue_redraw()


## Overrides the small status line (ranked draft: "禁用中…", "第3手") unless the slot is locked.
func set_note(text: String, color: Color = MetaUI.DIM) -> void:
	if state == "locked":
		return
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func set_state(s: String) -> void:
	state = s
	if s == "picking":
		if hero_id == "":
			_status.text = "选择中…"
		_status.add_theme_color_override("font_color", MetaUI.DIM)
		_portrait.dim = 0.45
	elif s == "waiting":
		_status.text = "等待中"
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	_lock_flash = maxf(0.0, _lock_flash - delta * 2.2)
	queue_redraw()


func _draw() -> void:
	var r = Rect2(Vector2.ZERO, size)
	var team_col: Color = MetaUI.TEAM_COLORS[int(player.get("team", 0))]
	draw_rect(r, Color(0.07, 0.05, 0.11, 0.94))
	draw_rect(Rect2(0, 0, 4, size.y), team_col)
	var edge = MetaUI.GOLD_DIM
	var w = 2.0
	if is_you:
		edge = MetaUI.GOLD_HI
		w = 3.0
	elif state == "picking":
		edge = team_col.lerp(Color(1, 1, 1), 0.2 + 0.2 * sin(_t * 5.0))
	elif state == "locked":
		edge = team_col.darkened(0.2)
	draw_rect(r, edge, false, w)
	if _lock_flash > 0.0:
		draw_rect(r, Color(1, 0.9, 0.6, 0.35 * _lock_flash))
	# spells
	if not show_spells:
		tooltip_text = ""
		return
	var spells: Array = player.get("spells", [])
	tooltip_text = spell_tip(spells)
	var f = MetaUI.font()
	for i in range(mini(2, spells.size())):
		var sp = str(spells[i])
		var chip = Rect2(size.x - 8.0 - (2 - i) * 26.0, size.y - 28.0, 24.0, 24.0)
		draw_rect(chip, Color(0.04, 0.03, 0.07))
		draw_rect(chip, MetaData.spell_color(sp), false, 1.5)
		var ic = str(MetaData.spell(sp).get("icon", "?"))
		var sz = f.get_string_size(ic, HORIZONTAL_ALIGNMENT_CENTER, -1, 15)
		draw_string(f, Vector2(chip.position.x + (24.0 - sz.x) * 0.5, chip.position.y + 18.0), ic, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, MetaData.spell_color(sp))


## "召唤师技能：闪现、点燃" for a tooltip ("" without spells).
static func spell_tip(spells: Array) -> String:
	var names = []
	for sp in spells:
		names.append(str(MetaData.spell(str(sp)).get("name", sp)))
	return "召唤师技能：" + "、".join(names) if not names.is_empty() else ""
