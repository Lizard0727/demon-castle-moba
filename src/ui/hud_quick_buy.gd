class_name HudQuickBuy
extends Control
## Quick-buy card (LoL / Wild Rift style): nothing is shown in battle until the player can pay for the next item of
## the loadout; then a small card pops up above the bottom bar's item side (desktop) / above the item row (touch):
## icon, name, price and a 1-2 line summary (stats, then the unique effect or the flavour text; every line cut with
## "…"). One click / tap buys it; the key on the icon (buy_rec_1..3, default 1/2/3) buys it too. Hidden while the gold
## is short, the shop panel is open, the match is over or the 快速购买 setting is off. The build order lives in
## HudRecommend (no visible strip). Docs: docs/controls.md (快速购买), docs/hud-layout.md.

const W := 232.0          ## card width (fits between the skill-point badge and the bar's right edge)
const H := 62.0
const DESC_LINES := 2     ## the unique effect / flavour text wraps to at most this many lines (within TEXT_ROWS), then "…"
const STAT_LINES := 1     ## stat line (whole stats only), cut with "…"
const TEXT_ROWS := 2      ## rows under the name: stats + text together
## Short stat names for the card (the HUD stat panel's words: 攻击 攻速 冷缩 吸血 移速); the tooltip keeps the long ones.
const SHORT := {"攻击力": "攻击", "攻击速度": "攻速", "冷却缩减": "冷缩", "物理吸血": "吸血", "法术吸血": "法吸",
	"移动速度": "移速", "生命回复": "回血", "治疗强度": "治疗"}
const GAP := 42.0         ## desktop: card bottom this far above the bar top (clears the "nothing clickable right above the
                          ## skill keys" strip, docs/hud-layout.md, and the "+" learn buttons)
const ICON := 44.0
const PAD := 6.0
const SHOW_DELAY := 0.35  ## affordable this long before the card pops up (no flash on passing gold ticks)
const FADE_IN := 0.18
const FADE_OUT := 0.12
const SLIDE := 10.0       ## drops in from this many px above its spot (never lower: keeps clear of the bar)

var strip = null          ## HudRecommend (build order: _next entries, player, arena, shop panel)
var entry = null          ## the shown {"item", "tag"} entry (null = nothing to show)
var index := -1           ## its index in the build order (key buy_rec_<index+1>)
var _want = null          ## candidate entry waiting for SHOW_DELAY
var _want_idx := -1
var _want_t := 0.0
var _alpha := 0.0
var _shown := false
var armed := false        ## pressed inside; buys on release inside
var _font = null
var _base := Vector2.ZERO
var _body_id := ""        ## cache of body_lines for the shown item (the text never changes during a match)
var _body = []


## `base` = top-left of the card in its parent (the desktop bar or the touch frame).
func setup(p_strip, tip, base: Vector2) -> void:
	strip = p_strip
	_font = load(GameData.FONT_PATH)
	size = Vector2(W, H)
	_base = base
	position = base
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	visible = false
	gui_input.connect(_on_gui_input)
	if tip != null and not TouchMode.enabled():
		tip.add_region(self, func(): return HudItems.tip_bb(entry["item"], strip.arena.items_data) if _shown and entry != null else "")


## True while the card is up and takes clicks / taps.
func is_shown() -> bool:
	return _shown and entry != null and visible


## Buys the shown item and fades the card out (the next affordable item pops up after SHOW_DELAY).
func buy_shown() -> void:
	if not is_shown():
		return
	var i = index
	_shown = false
	_want = null
	strip.buy_index(i)


func _on_gui_input(ev) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			armed = true
		elif armed:
			armed = false
			if _shown and Rect2(Vector2.ZERO, size).has_point(ev.position):
				buy_shown()
		accept_event()
	elif ev is InputEventMouseButton:
		accept_event()   # right / middle clicks on the card never reach the world


## True when `e` (a build-order entry) can be bought right now: enough gold and a free slot (a 合成 frees its components).
func affordable(e) -> bool:
	if e == null or strip == null or strip.player == null:
		return false
	var p = strip.player
	return p.gold >= int(p.price_of(e["item"])) and (p.items.size() < 6 or e["tag"] == "合成")


## Whether the card may show at all (setting on, shop usable here, shop panel closed, not recalling, match running).
func allowed() -> bool:
	if strip == null or strip.player == null or not is_instance_valid(strip.player):
		return false
	if not bool(Settings.get_value("quick_buy")) or strip.arena.finished:
		return false
	if strip.shop_panel != null and strip.shop_panel.visible:
		return false
	if float(strip.player.recall_left) > 0.0:
		return false   # the 回城中 bar sits in the same spot above the bar; keys still buy
	return strip.arena.can_shop(strip.player)


## The entry to offer: the one already shown while it stays valid (no jumping between items), otherwise the first
## affordable item of the build order. Returns [entry, index] or [null, -1].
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
	position = _base - Vector2(0.0, SLIDE * (1.0 - _alpha) * (1.0 - _alpha))   # settles down onto its spot, never below it
	visible = _alpha > 0.0
	# swallows clicks while drawn at all (also while fading out after a buy, so a double click never walks the hero)
	mouse_filter = Control.MOUSE_FILTER_STOP if visible else Control.MOUSE_FILTER_IGNORE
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
		for ln in wrap_tokens(toks, width, 11, STAT_LINES):
			out.append([ln, 11, Color(0.56, 0.88, 0.54)])
	var rows = mini(DESC_LINES, TEXT_ROWS - out.size())
	if sm["text"] != "" and rows > 0:
		var col = Color(0.91, 0.75, 0.44) if sm["unique"] else Color(0.76, 0.72, 0.8)
		for ln in wrap_tokens(tokenize(sm["text"]), width, 11, rows):
			out.append([ln, 11, col])
	return out


func _draw() -> void:
	if entry == null or _font == null:
		return
	var item = entry["item"]
	var r = Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.03, 0.02, 0.05, 0.8))
	draw_rect(Rect2(0, 0, 3, size.y), Color(0.45, 0.85, 0.45, 0.9))   # green edge = can buy now
	draw_rect(r, Color(0.78, 0.6, 0.3, 0.85), false, 1.5)
	# icon + key badge (desktop) + 合成 / 部件 tag
	var ir = Rect2(PAD + 2.0, (size.y - ICON) * 0.5, ICON, ICON)
	draw_rect(ir, Color(0.05, 0.04, 0.08, 0.95))
	var tex = ShopPanel.item_icon(str(item["id"]))
	if tex != null:
		draw_texture_rect(tex, ir.grow(-2), false)
	draw_rect(ir, HudItems.BORDER[clampi(int(item.get("tier", 1)), 0, 3)], false, 1.5)
	if not TouchMode.enabled():
		draw_rect(Rect2(ir.position, Vector2(16, 15)), Color(0, 0, 0, 0.8))
		draw_string(_font, ir.position + Vector2(0, 12), Settings.key_name("buy_rec_%d" % (index + 1)), HORIZONTAL_ALIGNMENT_CENTER, 16, 11, Color(1, 1, 0.8))
	if entry["tag"] != "":
		var tr = Rect2(ir.position.x, ir.end.y - 13.0, ir.size.x, 13.0)
		draw_rect(tr, Color(0.1, 0.35, 0.12, 0.92) if entry["tag"] == "合成" else Color(0.25, 0.2, 0.1, 0.92))
		draw_string(_font, Vector2(tr.position.x, tr.end.y - 2.0), entry["tag"], HORIZONTAL_ALIGNMENT_CENTER, tr.size.x, 10, Color(1, 1, 0.8))
	var tx = ir.end.x + 8.0
	var tw = size.x - tx - PAD
	# name (left) and price (right) on one row, the name cut so it never runs into the price
	var price = "%d 金" % int(strip.player.price_of(item))
	var pw = _font.get_string_size(price, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(_font, Vector2(tx, 19), fit(str(item.get("name", "?")), tw - pw - 8.0, 14), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.95, 0.8, 0.45))
	draw_string(_font, Vector2(size.x - PAD - pw, 19), price, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.88, 0.4))
	if _body_id != str(item["id"]):
		_body_id = str(item["id"])
		_body = body_lines(item, tw)
	var y = 36.0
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
