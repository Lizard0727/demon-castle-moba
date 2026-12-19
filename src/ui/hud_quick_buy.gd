class_name HudQuickBuy
extends Control
## Quick-buy card under the recommended-items strip (HudRecommend): pops up only once the player can pay for one of the
## next recommended items, shows its icon, name, price and a short summary (its stats, then the unique effect or the
## flavour text; three rows in all, each cut with "…" when it runs out of room), and buys it on a click / tap (or the strip's key for that cell, on the badge).
## Lives at the right screen edge as a child of the strip, so it follows the strip's hud_scale and touch position and
## never reaches the middle of the screen where the hero is. Every text line is cut to its own fixed width with "…",
## so nothing overlaps. Docs: docs/controls.md (快速购买), docs/hud-layout.md.

const W := 290.0          ## card width (as wide as the kill feed column; wider than the strip, grows to the left)
const H := 110.0
const DESC_LINES := 3     ## the unique effect / flavour text wraps to at most this many lines (within TEXT_ROWS), then "…"
const STAT_LINES := 2     ## stat line wraps (by whole stat) to at most this many lines
const TEXT_ROWS := 4      ## rows under the name: stats + text together
## Short stat names for the card (the HUD stat panel's words: 攻击 攻速 冷缩 吸血 移速); the tooltip keeps the long ones.
const SHORT := {"攻击力": "攻击", "攻击速度": "攻速", "冷却缩减": "冷缩", "物理吸血": "吸血", "法术吸血": "法吸",
	"移动速度": "移速", "生命回复": "回血", "治疗强度": "治疗"}
const GAP := 8.0          ## gap between the strip and the card (anti-misclick rule: >= 8 design px to the cells)
const ICON := 46.0
const PAD := 8.0
const SHOW_DELAY := 0.35  ## affordable this long before the card pops up (no flash on passing gold ticks)
const FADE_IN := 0.18
const FADE_OUT := 0.12
const SLIDE := 14.0       ## slides in from the right edge by this many px

var strip = null          ## HudRecommend (owner: _next entries, player, arena, shop panel)
var entry = null          ## the shown {"item", "tag"} entry (null = nothing to show)
var index := -1           ## its cell index in the strip (key buy_rec_<index+1>)
var _want = null          ## candidate entry waiting for SHOW_DELAY
var _want_idx := -1
var _want_t := 0.0
var _alpha := 0.0
var _shown := false
var armed := false        ## pressed inside; buys on release inside
var _font = null
var _base_x := 0.0
var _body_id := ""        ## cache of body_lines for the shown item (the text never changes during a match)
var _body = []


func setup(p_strip, tip) -> void:
	strip = p_strip
	_font = load(GameData.FONT_PATH)
	size = Vector2(W, H)
	var sw = strip.offset_right - strip.offset_left   # the strip's own size (offsets are set before this runs)
	var sh = strip.offset_bottom - strip.offset_top
	_base_x = sw - W
	position = Vector2(_base_x, sh + GAP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	visible = false
	gui_input.connect(_on_gui_input)
	if tip != null:
		tip.add_region(self, func(): return HudItems.tip_bb(entry["item"], strip.arena.items_data) if _shown and entry != null else "")


func _on_gui_input(ev) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			armed = true
		elif armed:
			armed = false
			if _shown and Rect2(Vector2.ZERO, size).has_point(ev.position):
				var i = index
				_shown = false   # fade out; the next affordable item pops up after SHOW_DELAY
				_want = null
				strip.buy_index(i)
		accept_event()
	elif ev is InputEventMouseButton:
		accept_event()   # right / middle clicks on the card never reach the world


## True when `e` (a strip entry) can be bought right now: enough gold and a free slot (a 合成 frees its components).
func affordable(e) -> bool:
	if e == null or strip == null or strip.player == null:
		return false
	var p = strip.player
	return p.gold >= int(p.price_of(e["item"])) and (p.items.size() < 6 or e["tag"] == "合成")


## Whether the card may show at all (setting on, strip shown, shop usable here, shop panel closed, match running).
func allowed() -> bool:
	if strip == null or strip.player == null or not is_instance_valid(strip.player):
		return false
	if not bool(Settings.get_value("quick_buy")) or not strip.visible or strip.arena.finished:
		return false
	if strip.shop_panel != null and strip.shop_panel.visible:
		return false
	return strip.arena.can_shop(strip.player)


## The entry to offer: the one already shown while it stays valid (no jumping between items), otherwise the first
## affordable item of the strip, in loadout order. Returns [entry, index] or [null, -1].
func pick() -> Array:
	var nx = strip._next
	if entry != null:
		for i in nx.size():
			if str(nx[i]["item"]["id"]) == str(entry["item"]["id"]) and affordable(nx[i]):
				return [nx[i], i]
	for i in nx.size():
		if affordable(nx[i]):
			return [nx[i], i]
	return [null, -1]


func _process(delta) -> void:
	if strip == null:
		return
	var got = pick() if allowed() else [null, -1]
	var e = got[0]
	var same = e != null and entry != null and str(e["item"]["id"]) == str(entry["item"]["id"])
	if e == null:
		_want = null
		_shown = false
	elif same and _shown:
		entry = e
		index = got[1]
	else:
		# a new item (first time, or the previous one was bought): wait SHOW_DELAY before popping up
		if _want == null or str(_want["item"]["id"]) != str(e["item"]["id"]):
			_want = e
			_want_t = 0.0
		_want_idx = got[1]
		_want_t += delta
		if _shown and not same:
			_shown = false   # fade the old one out first
		if not _shown and _alpha <= 0.0 and _want_t >= SHOW_DELAY:
			entry = _want
			index = _want_idx
			_shown = true
	var target = 1.0 if _shown else 0.0
	var rate = (1.0 / FADE_IN) if _shown else (1.0 / FADE_OUT)
	_alpha = move_toward(_alpha, target, delta * rate)
	modulate.a = _alpha
	position.x = _base_x + SLIDE * (1.0 - _alpha) * (1.0 - _alpha)
	visible = _alpha > 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP if _shown else Control.MOUSE_FILTER_IGNORE
	if not _shown:
		armed = false
	if visible:
		queue_redraw()


## `text` cut to `width` px at font size `fs` with a trailing "…" when it does not fit.
func fit(text: String, width: float, fs: int) -> String:
	if _font == null or text == "":
		return text
	if _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= width:
		return text
	var n = text.length()
	while n > 0 and _font.get_string_size(text.substr(0, n) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		n -= 1
	return text.substr(0, n) + "…"


## The card's summary: the stat lines ("攻击力 +20", ...) and one text, the unique effect or else the flavour text.
static func summary(item: Dictionary) -> Dictionary:
	var text = ""
	if item.has("unique") and str(item["unique"]) != "":
		text = str(item["unique"])
	elif item.has("desc"):
		text = str(item["desc"])
	var stats = []
	for st in ShopPanel.stat_lines(item):
		var k = st.get_slice(" ", 0)
		stats.append(SHORT.get(k, k) + st.substr(k.length()))
	return {"stats": stats, "text": text, "unique": item.has("unique")}


## The lines drawn under the name: [[line, font size, colour], ...]. Stats wrap by whole stat to STAT_LINES lines,
## the text gets the rest of TEXT_ROWS (at most DESC_LINES); every line fits `width` (cut with "…" when text is left).
func body_lines(item: Dictionary, width: float) -> Array:
	var sm = summary(item)
	var out = []
	if not sm["stats"].is_empty():
		var toks = []
		for i in sm["stats"].size():
			toks.append(("  " if i > 0 else "") + str(sm["stats"][i]))
		for ln in wrap_tokens(toks, width, 12, STAT_LINES):
			out.append([ln, 12, Color(0.56, 0.88, 0.54)])
	var rows = mini(DESC_LINES, TEXT_ROWS - out.size())
	if sm["text"] != "" and rows > 0:
		var col = Color(0.91, 0.75, 0.44) if sm["unique"] else Color(0.76, 0.72, 0.8)
		for ln in wrap_tokens(tokenize(sm["text"]), width, 11, rows):
			out.append([ln, 11, col])
	return out


## Key hint for the header ("按 1 / 点击" on desktop, "点击购买" on touch).
func hint_text() -> String:
	if TouchMode.enabled():
		return "点击购买"
	return "按 %s / 点击" % Settings.key_name("buy_rec_%d" % (index + 1))


func _draw() -> void:
	if entry == null or _font == null:
		return
	var item = entry["item"]
	var r = Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.03, 0.02, 0.05, 0.74))
	draw_rect(Rect2(0, 0, 3, size.y), Color(0.45, 0.85, 0.45, 0.9))   # green edge = can buy now
	draw_rect(r, Color(0.78, 0.6, 0.3, 0.85), false, 1.5)
	var tx = PAD + ICON + 8.0
	var tw = size.x - tx - PAD
	# header row: "可以购买" + tag on the left, how to buy on the right (each cut to its half)
	var head = "可以购买"
	if entry["tag"] == "合成":
		head += " · 合成"
	elif entry["tag"] == "部件":
		head += " · %s的部件" % entry.get("for", "") if str(entry.get("for", "")) != "" else " · 部件"
	var hint = hint_text()
	var hint_w = minf(_font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x, (size.x - PAD * 2.0) * 0.45)
	draw_string(_font, Vector2(PAD, 14), fit(head, size.x - PAD * 2.0 - hint_w - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.55, 0.92, 0.55))
	draw_string(_font, Vector2(size.x - PAD - hint_w, 14), fit(hint, hint_w, 11), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.72, 0.62))
	# icon + key badge
	var ir = Rect2(PAD, 22, ICON, ICON)
	draw_rect(ir, Color(0.05, 0.04, 0.08, 0.95))
	var tex = ShopPanel.item_icon(str(item["id"]))
	if tex != null:
		draw_texture_rect(tex, ir.grow(-2), false)
	draw_rect(ir, HudItems.BORDER[clampi(int(item.get("tier", 1)), 0, 3)], false, 1.5)
	if not TouchMode.enabled():
		draw_rect(Rect2(ir.position, Vector2(18, 16)), Color(0, 0, 0, 0.78))
		draw_string(_font, ir.position + Vector2(0, 13), Settings.key_name("buy_rec_%d" % (index + 1)), HORIZONTAL_ALIGNMENT_CENTER, 18, 12, Color(1, 1, 0.8))
	# name (left) and price (right) on one row, the name cut so it never runs into the price
	var price = "%d 金" % int(strip.player.price_of(item))
	var pw = _font.get_string_size(price, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(_font, Vector2(tx, 36), fit(str(item.get("name", "?")), tw - pw - 8.0, 15), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.95, 0.8, 0.45))
	draw_string(_font, Vector2(size.x - PAD - pw, 36), price, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.88, 0.4))
	if _body_id != str(item["id"]):
		_body_id = str(item["id"])
		_body = body_lines(item, tw)
	var y = 54.0
	for ln in _body:
		draw_string(_font, Vector2(tx, y), ln[0], HORIZONTAL_ALIGNMENT_LEFT, -1, ln[1], ln[2])
		y += 15.0


const _NO_START := "，。、：；！？）」』》"   ## never begins a wrapped line


## Splits `text` for wrapping: each CJK character is a token, runs of latin letters / digits / signs ("30%", "+2.5")
## stay whole; closing punctuation sticks to the token before it, so it never starts a line.
static func tokenize(text: String) -> Array:
	var tokens = []
	var run = ""
	for ch in text:
		if ch.unicode_at(0) < 0x2E80 and ch != " ":
			run += ch
			continue
		if run != "":
			tokens.append(run)
			run = ""
		if ch in _NO_START and not tokens.is_empty():
			tokens[tokens.size() - 1] += ch
		else:
			tokens.append(ch)
	if run != "":
		tokens.append(run)
	return tokens


## Greedy wrap of `tokens` (joined as they are) into at most `max_lines` lines of `width` px at font size `fs`; a
## line never starts with spaces; the last line gets "…" when tokens are left over; every line is cut to `width`.
func wrap_tokens(tokens: Array, width: float, fs: int, max_lines: int) -> Array:
	var lines = []
	var cur = ""
	var i = 0
	while i < tokens.size():
		var t = str(tokens[i])
		if cur == "":
			t = t.strip_edges(true, false)
		var w = _font.get_string_size(cur + t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if _font != null else 0.0
		if w <= width or cur == "":
			cur += t
			i += 1
			continue
		lines.append(cur.strip_edges())
		cur = ""
		if lines.size() == max_lines:
			break
	if lines.size() < max_lines:
		if cur.strip_edges() != "":
			lines.append(cur.strip_edges())
		return lines.map(func(l): return fit(l, width, fs))   # a single over-long token is still cut
	var rest = "".join(PackedStringArray(tokens.slice(i).map(func(x): return str(x))))
	if rest.strip_edges() != "":
		lines[max_lines - 1] = fit(lines[max_lines - 1] + rest, width, fs)
	return lines.map(func(l): return fit(l, width, fs))
