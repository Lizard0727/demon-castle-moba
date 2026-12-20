class_name EventHeroCard
extends PanelContainer
## Featured event hero (docs/events.md): portrait, name, class, price (with coupon) and a 查看 button that opens the hero
## shop on that hero. Heroes whose data has not landed yet show 未上线 and a disabled button.

signal view_hero(hero_id: String)


func _init(info: Dictionary) -> void:
	custom_minimum_size = Vector2(0, 100)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", MetaUI.box(Color(0.06, 0.045, 0.1, 0.92), MetaUI.GOLD_DIM, 2, 6, 8))
	var row = MetaUI.hbox(10)
	add_child(row)
	var live = bool(info["live"])
	var pt = MetaPortrait.new(str(info["id"]), Vector2(64, 64))
	pt.locked = live and not bool(info["owned"])
	pt.dim = 0.0 if live else 0.5
	pt.border = MetaUI.GOLD
	row.add_child(pt)
	var col = MetaUI.vbox(2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col)
	# long crossover names (凯恩·沃克（AEGIS）) show the short name; the tooltip keeps the full one
	var nl = _fit(MetaUI.label(str(info.get("short", info["name"])), 18, MetaUI.CREAM))
	nl.tooltip_text = str(info["name"])
	col.add_child(nl)
	col.add_child(_fit(MetaUI.label(str(info["cls"]), 13, MetaUI.DIM)))
	var sub = ""
	var sc = MetaUI.GOLD_HI
	if not live:
		sub = "未上线"
		sc = MetaUI.DIM
	elif bool(info["owned"]):
		sub = "已拥有"
		sc = MetaUI.GREEN
	elif int(info["coupon_pct"]) > 0:
		sub = "%d 旧印（券 -%d%%）" % [int(info["price"]), int(info["coupon_pct"])]
	else:
		sub = "%d 旧印" % int(info["price"])
	col.add_child(_fit(MetaUI.label(sub, 15, sc)))
	var b = MetaButton.new("查看" if live else "敬请期待", MetaButton.Kind.NORMAL, Vector2(72 if live else 88, 44))
	b.disabled = not live
	b.name = "View_%s" % str(info["id"])
	b.pressed.connect(func(): view_hero.emit(str(info["id"])))
	row.add_child(b)


## Long names / prices end in "…" instead of widening the card (three cards share the row; the tooltip has the text).
static func _fit(l: Label) -> Label:
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.tooltip_text = l.text
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	return l
