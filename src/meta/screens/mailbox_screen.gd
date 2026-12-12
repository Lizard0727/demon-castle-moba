class_name MetaMailboxScreen
extends MetaScreen
## 信箱 (docs/mailbox.md): mail list on the left (title, sender, date, unread dot, attachment icon), detail on the right
## (body, attachments, 领取附件 / 删除). Header: 全部领取, 全部已读, 清理已读. Claiming a 英雄任选箱 opens MailHeroPicker.
## Esc / back: closes the picker (or its confirm dialog) first, then the screen.

const ROW_H := 68.0

var selected_id: String = ""
var _list: VBoxContainer
var _detail: VBoxContainer
var _unread_label: Label
var _btn_all: MetaButton
var _btn_read: MetaButton
var _btn_clean: MetaButton
var _tap_from: Vector2 = Vector2.ZERO


func _build() -> void:
	add_background(Color(0.3, 0.12, 0.4), Color(0.08, 0.25, 0.32), 0.35)
	add_content(true, "信箱")
	_unread_label = MetaUI.label("", 18, MetaUI.GOLD)
	_unread_label.name = "UnreadLabel"
	_header.add_child(_unread_label)
	_header.move_child(_unread_label, 2)
	_btn_all = MetaButton.new("全部领取", MetaButton.Kind.PRIMARY, Vector2(130, 40))
	_btn_all.name = "ClaimAll"
	_btn_all.pressed.connect(_on_claim_all)
	_header.add_child(_btn_all)
	_btn_read = MetaButton.new("全部已读", MetaButton.Kind.NORMAL, Vector2(110, 40))
	_btn_read.name = "ReadAll"
	_btn_read.pressed.connect(func():
		Mailbox.mark_all_read(profile)
		refresh())
	_header.add_child(_btn_read)
	_btn_clean = MetaButton.new("清理已读", MetaButton.Kind.NORMAL, Vector2(110, 40))
	_btn_clean.name = "CleanDone"
	_btn_clean.pressed.connect(func():
		var n = Mailbox.delete_done(profile)
		MetaUI.toast(self, "已删除 %d 封邮件" % n if n > 0 else "没有可清理的邮件（未领取附件的邮件不能删除）", MetaUI.GOLD_HI)
		refresh())
	_header.add_child(_btn_clean)
	var row = MetaUI.hbox(14)
	_content.add_child(row)
	var left = MetaUI.panel(Color(0.04, 0.03, 0.07, 0.9), MetaUI.GOLD_DIM, 2, 5, 8)
	left.custom_minimum_size = Vector2(440, 0)
	row.add_child(left)
	var sc = ScrollContainer.new()
	sc.name = "MailScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(sc)
	_list = MetaUI.vbox(6)
	_list.name = "MailList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	var right = MetaUI.panel(Color(0.05, 0.04, 0.08, 0.92), MetaUI.GOLD_DIM, 2, 5, 16)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	_detail = MetaUI.vbox(10)
	_detail.name = "MailDetail"
	right.add_child(_detail)
	if profile != null:
		profile.changed.connect(_on_profile_changed)
	refresh()


func _on_profile_changed() -> void:
	if is_inside_tree():
		refresh()


## Rebuilds list + detail from the profile.
func refresh() -> void:
	if profile == null or _list == null:
		return
	var mails = Mailbox.list(profile)
	var ids = []
	for m in mails:
		ids.append(str(m["id"]))
	if selected_id == "" or not ids.has(selected_id):
		selected_id = ""
		for m in mails:   # first unread (or first with an attachment), else the newest
			if not bool(m.get("read", false)) or Mailbox.is_pending(m):
				selected_id = str(m["id"])
				break
		if selected_id == "" and not mails.is_empty():
			selected_id = str(mails[0]["id"])
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	if mails.is_empty():
		var e = MetaUI.label("信箱是空的", 20, MetaUI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
		e.custom_minimum_size = Vector2(0, 420)
		e.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_list.add_child(e)
	for m in mails:
		_list.add_child(_row(m))
	var unread = Mailbox.unread_count(profile)
	_unread_label.text = "未读 %d" % unread if unread > 0 else ""
	_btn_all.disabled = Mailbox.pending_count(profile) == 0
	_btn_read.disabled = unread == 0
	var any_done = false
	for m in mails:
		if Mailbox.is_deletable(m):
			any_done = true
	_btn_clean.disabled = not any_done
	_show_detail()


func _row(m: Dictionary) -> Control:
	var id = str(m["id"])
	var unread = not bool(m.get("read", false))
	var sel = id == selected_id
	var p = PanelContainer.new()
	p.name = "Mail_" + id
	var bg = Color(0.16, 0.12, 0.08, 0.96) if unread else Color(0.08, 0.06, 0.12, 0.92)
	p.add_theme_stylebox_override("panel", MetaUI.box(bg, MetaUI.GOLD_HI if sel else MetaUI.GOLD_DIM.darkened(0.2), 3 if sel else 1, 4, 8))
	p.custom_minimum_size = Vector2(0, ROW_H)
	p.mouse_filter = Control.MOUSE_FILTER_PASS   # taps select, drags still scroll the list
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.gui_input.connect(_row_input.bind(id, p))
	var h = MetaUI.hbox(10)
	p.add_child(h)
	var ic = MetaIcon.new("mail", 30)
	ic.modulate = Color(1, 1, 1, 1.0 if unread else 0.5)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	var col = MetaUI.vbox(2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(col)
	var t = MetaUI.label(("● " if unread else "") + str(m["title"]), 18, MetaUI.CREAM if unread else MetaUI.DIM)
	t.name = "Title"
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(t)
	col.add_child(MetaUI.label("%s  ·  %s" % [m["sender"], Mailbox.fmt_date(int(m["time"]), false)], 13, MetaUI.DIM))
	if Mailbox.has_rewards(m):
		var box = MetaUI.vbox(0)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.custom_minimum_size = Vector2(54, 0)
		var claimed = bool(m.get("claimed", false))
		var gi = MetaIcon.new("check" if claimed else "gift", 26)
		gi.name = "AttachIcon"
		gi.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(gi)
		box.add_child(MetaUI.label("已领取" if claimed else "附件", 12, MetaUI.GREEN if claimed else MetaUI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER))
		h.add_child(box)
	return p


func _row_input(event: InputEvent, id: String, row: Control) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_tap_from = event.global_position
		elif event.global_position.distance_to(_tap_from) < 14.0 and row.get_global_rect().has_point(event.global_position):
			select(id)


## Opens a mail in the detail pane and marks it read.
func select(id: String) -> void:
	selected_id = id
	MetaUI.sfx("click")
	Mailbox.mark_read(profile, id)   # emits profile.changed -> refresh()
	refresh()


func _show_detail() -> void:
	for c in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	var m = Mailbox.find(profile, selected_id)
	if m.is_empty():
		var c = CenterContainer.new()
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_detail.add_child(c)
		c.add_child(MetaUI.label("选择左边的邮件查看", 20, MetaUI.DIM))
		return
	var title = MetaUI.label(str(m["title"]), 26, MetaUI.GOLD_HI)
	title.name = "DetailTitle"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(title)
	_detail.add_child(MetaUI.label("%s  ·  %s  ·  %s" % [m["sender"], Mailbox.fmt_date(int(m["time"])), Mailbox.fmt_left(int(m["expires"]))], 14, MetaUI.DIM))
	_detail.add_child(MetaUI.hsep(MetaUI.GOLD))
	var sc = ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail.add_child(sc)
	var body = MetaUI.label(str(m["body"]), 18, MetaUI.CREAM)
	body.name = "DetailBody"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(body)
	if not Mailbox.has_rewards(m):
		return
	_detail.add_child(MetaUI.hsep(MetaUI.GOLD_DIM))
	_detail.add_child(MetaUI.label("附件", 16, MetaUI.GOLD))
	_detail.add_child(_attachments(m))
	var foot = MetaUI.hbox(12)
	_detail.add_child(foot)
	var claimed = bool(m.get("claimed", false))
	if claimed:
		foot.add_child(MetaUI.label("附件已领取", 18, MetaUI.GREEN))
	else:
		var cb = MetaButton.new("领取附件", MetaButton.Kind.PRIMARY, Vector2(170, 50))
		cb.name = "ClaimButton"
		cb.pressed.connect(func(): claim_selected())
		foot.add_child(cb)
	foot.add_child(MetaUI.spacer())
	var del = MetaButton.new("删除", MetaButton.Kind.DANGER, Vector2(100, 50))
	del.name = "DeleteButton"
	del.disabled = not Mailbox.is_deletable(m)
	del.tooltip_text = "领取附件后才能删除" if not claimed else ""
	del.pressed.connect(func(): _delete(str(m["id"])))
	foot.add_child(del)


func _attachments(m: Dictionary) -> Control:
	var flow = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 8)
	var plan = Mailbox.pick_plan(profile, m)
	for r in m["rewards"]:
		var ty = str(r["type"])
		var chip = MetaUI.panel(Color(0.1, 0.08, 0.15), MetaUI.GOLD_DIM, 1, 4, 8)
		var hb = MetaUI.hbox(8)
		chip.add_child(hb)
		if ty == "hero_pick_box":
			hb.add_child(MetaIcon.new("gift", 28))
			var vb = MetaUI.vbox(0)
			hb.add_child(vb)
			vb.add_child(MetaUI.label(Mailbox.reward_label(r), 17, MetaUI.GOLD_HI))
			var picked: Array = m.get("picked", [])
			if bool(m.get("claimed", false)):
				var names = []
				for id in picked:
					names.append(MetaData.hero_short_name(str(id)))
				var g: Dictionary = m.get("granted", {})
				var fb: Dictionary = g.get("fallback", {})
				var txt = "已选：" + ("、".join(names) if not names.is_empty() else "无")
				if not fb.is_empty():
					txt += "  ·  折算 %s ×%d" % ["旧印" if str(fb["currency"]) == "gold" else "精粹", int(fb["amount"])]
				vb.add_child(MetaUI.label(txt, 13, MetaUI.GREEN))
			else:
				var txt2 = "领取时从未拥有的英雄中选 %d 位" % int(plan["need"])
				if int(plan["fallback_count"]) > 0:
					txt2 = "只剩 %d 位英雄未拥有，其余折算 %s ×%d" % [int(plan["need"]), "旧印" if str(plan["currency"]) == "gold" else "精粹", int(plan["fallback_amount"])]
				vb.add_child(MetaUI.label(txt2, 13, MetaUI.DIM))
			if bool(m.get("claimed", false)):
				for id in picked:
					hb.add_child(MetaPortrait.new(str(id), Vector2(40, 40)))
		else:
			hb.add_child(MetaIcon.new("essence" if ty == "essence" else "gold", 24))
			hb.add_child(MetaUI.label(Mailbox.reward_label(r), 18, MetaUI.CREAM))
		flow.add_child(chip)
	return flow


# ----------------------------------------------------------------------------- actions

## 领取附件 for the selected mail (opens the hero picker when the mail has a pick box that needs a choice).
func claim_selected() -> void:
	var m = Mailbox.find(profile, selected_id)
	if m.is_empty() or not Mailbox.is_pending(m):
		return
	var plan = Mailbox.pick_plan(profile, m)
	if int(plan["need"]) > 0:
		var note = ""
		if int(plan["fallback_count"]) > 0:
			note = "你只剩 %d 位英雄未拥有：选完这些，其余 %d 个名额折算 %s ×%d。" % [int(plan["need"]), int(plan["fallback_count"]), "旧印" if str(plan["currency"]) == "gold" else "精粹", int(plan["fallback_amount"])]
		var pk = MailHeroPicker.open(self, Mailbox.missing_heroes(profile), int(plan["need"]), note)
		var id = selected_id
		pk.confirmed.connect(func(picks: Array): _finish_claim(id, picks))
		return
	_finish_claim(selected_id, [])


func _finish_claim(id: String, picks: Array) -> void:
	var r = Mailbox.claim(profile, id, picks)
	if not bool(r["ok"]):
		match str(r["error"]):
			"bad_pick", "need_pick":
				MetaUI.toast(self, "英雄状态已变化，请重新选择", MetaUI.RED)
			"already_claimed":
				MetaUI.toast(self, "这封邮件的附件已经领取", MetaUI.GOLD_HI)
			"expired":
				MetaUI.toast(self, "邮件已过期", MetaUI.RED)
			_:
				MetaUI.toast(self, "领取失败，请重试", MetaUI.RED)
		refresh()
		return
	MetaUI.sfx("win")
	_show_granted(r["granted"])
	refresh()


func _granted_text(g: Dictionary) -> String:
	var parts = []
	if int(g.get("gold", 0)) > 0:
		parts.append("旧印 +%d" % int(g["gold"]))
	if int(g.get("essence", 0)) > 0:
		parts.append("精粹 +%d" % int(g["essence"]))
	if int(g.get("xp", 0)) > 0:
		parts.append("经验 +%d" % int(g["xp"]))
	var hs: Array = g.get("heroes", [])
	if not hs.is_empty():
		var names = []
		for id in hs:
			names.append(MetaData.hero_name(str(id)))
		parts.append("获得英雄：" + "、".join(names))
	return "\n".join(parts) if not parts.is_empty() else "已领取"


func _show_granted(g: Dictionary) -> void:
	MetaDialog.ask(self, "领取成功", _granted_text(g), "好的", "")


func _on_claim_all() -> void:
	var r = Mailbox.claim_all(profile)
	var txt = ""
	if int(r["claimed"]) > 0:
		MetaUI.sfx("win")
		txt = "已领取 %d 封邮件的附件" % int(r["claimed"])
		var bits = []
		for k in [["gold", "旧印"], ["essence", "精粹"], ["xp", "经验"]]:
			if int(r[k[0]]) > 0:
				bits.append("%s +%d" % [k[1], int(r[k[0]])])
		if not bits.is_empty():
			txt += "：" + "  ".join(bits)
	var np: Array = r["needs_pick"]
	if not np.is_empty():
		txt += ("\n" if txt != "" else "") + "有 %d 个英雄任选箱需要单独选择英雄" % np.size()
		selected_id = str(np[0])
	if txt != "":
		MetaUI.toast(self, txt, MetaUI.GOLD_HI)
	refresh()


func _delete(id: String) -> void:
	var r = Mailbox.delete(profile, id)
	if not bool(r["ok"]):
		MetaUI.toast(self, "领取附件后才能删除" if str(r["error"]) == "unclaimed" else "无法删除", MetaUI.RED)
		return
	selected_id = ""
	refresh()


func _exit_tree() -> void:
	if profile != null and profile.changed.is_connected(_on_profile_changed):
		profile.changed.disconnect(_on_profile_changed)
