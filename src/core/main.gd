extends Node
## Entry point: hero select screen, then builds the arena and HUD.

var _menu = null
var _menu_audio = null


func _ready():
	_build_menu()


func _build_menu():
	_menu_audio = AudioFx.new()
	add_child(_menu_audio)
	_menu_audio.start_music()
	_menu = CanvasLayer.new()
	add_child(_menu)
	var theme = Theme.new()
	theme.default_font = load(GameData.FONT_PATH)
	theme.default_font_size = 18
	var root = Control.new()
	root.theme = theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(root)
	var bg = ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)
	var title = Label.new()
	title.text = "魔王城"
	title.add_theme_font_size_override("font_size", 56)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub = Label.new()
	sub.text = "选择你的英雄  ·  鼠标左键或右键点地面移动/点敌人攻击  ·  Q W E R 技能（指向鼠标）  ·  B 商店（基地内）"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var grid = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)
	for h in GameData.load_json(GameData.HERO_PATH):
		var b = Button.new()
		b.custom_minimum_size = Vector2(330, 130)
		b.icon = load("res://assets/art/portrait_%s.png" % h["id"])
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 110)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "%s\n%s · %s\n生命 %d  攻击 %d  射程 %.1f" % [h["name"], h["cls"], h["role"], int(h["hp"]), int(h["atk"]), h["range"]]
		b.pressed.connect(_start.bind(h["id"]))
		b.mouse_entered.connect(_menu_audio.play.bind("click"))
		grid.add_child(b)
	var hint = Label.new()
	hint.text = "理智会在黑暗、魔王附近下降；归零后短暂疯狂，随后获得狂暴增益。"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)


func _start(hero_id):
	_menu_audio.play("buy")
	_menu_audio.stop_music()
	_menu.queue_free()
	var arena = Arena.new()
	add_child(arena)
	arena.start(hero_id)
	var hud = Hud.new()
	add_child(hud)
	hud.setup(arena)
