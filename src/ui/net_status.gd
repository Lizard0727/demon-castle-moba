class_name NetStatus
extends Label
## Small online-play status label (top centre): role, ping and a warning when snapshots stop arriving.

var session: NetSession = null
var arena = null


func setup(p_session: NetSession, p_arena) -> void:
	session = p_session
	arena = p_arena
	add_theme_font_size_override("font_size", 14)
	add_theme_color_override("font_outline_color", Color(0, 0, 0))
	add_theme_constant_override("outline_size", 4)
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	anchor_left = 0.5
	anchor_right = 0.5
	offset_left = -170
	offset_right = 170
	offset_top = 46
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if session == null or not session.is_active():
		text = "联机：已断开"
		modulate = Color(1, 0.4, 0.4)
		return
	var ping = session.ping_ms
	var role_txt = "房主" if session.is_host() else "客户端"
	var txt = "联机·%s" % role_txt
	var col = Color(0.55, 1.0, 0.6)
	if session.is_client():
		txt += "  延迟 %s" % (("%d ms" % ping) if ping >= 0 else "--")
		if ping > 250:
			col = Color(1.0, 0.45, 0.4)
		elif ping > 120:
			col = Color(1.0, 0.85, 0.4)
		if arena != null and arena.get("last_snap_time") != null and arena.running:
			var gap = Time.get_ticks_msec() / 1000.0 - float(arena.last_snap_time)
			if gap > 1.5:
				txt += "  （%.0f 秒未收到房主数据）" % gap
				col = Color(1.0, 0.4, 0.4)
	else:
		txt += "  玩家 %d" % session.human_count()
		if ping >= 0:
			txt += "  最高延迟 %d ms" % ping
	text = txt
	modulate = col
