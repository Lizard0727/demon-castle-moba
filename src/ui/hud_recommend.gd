class_name HudRecommend
extends Node
## Build-order tracker (no visible strip since v0.12 — LoL / Wild Rift style: the always-on recommended-items
## column on the right was removed because it covered the battlefield). It keeps the next items of the player's
## loadout (custom build or the system recommendation) for:
##  - the quick-buy card at the bottom bar (HudQuickBuy), which pops up only when the next item is affordable;
##  - the buy-recommended keys (default 1/2/3 = the 1st/2nd/3rd next item), which keep working without any strip.
## The full recommended build stays in the shop panel (我的出装 / 推荐 tabs). Docs: docs/controls.md (快速购买).

signal buy_pressed(item)

const CELLS := 3

var arena = null
var player = null
var shop_panel = null      # ShopPanel (open / closed state)
var _cells = []            # kept empty (no strip); old callers iterate it safely
var _next = []             # next CELLS entries: {"item", "tag", "for"?}
var _acc := 0.0
var quick = null           # HudQuickBuy card (set by the HUD)


## Wires the tracker to the arena/player and the shop panel that owns the loadout.
func setup(p_arena, p_shop_panel, _tip = null) -> void:
	arena = p_arena
	player = arena.player
	shop_panel = p_shop_panel
	refresh()


func _tip_for(i):
	if i >= _next.size():
		return ""
	return HudItems.tip_bb(_next[i]["item"], arena.items_data)


## Buys the i-th next item (emits `buy_pressed`).
func buy_index(i: int) -> void:
	if i >= 0 and i < _next.size():
		buy_pressed.emit(_next[i]["item"])
		refresh()   # at once: a second press must not offer (and buy) the same item again


## Recomputes the next items now (normally every 0.25 s).
func refresh() -> void:
	if player == null or not is_instance_valid(player):
		return
	_acc = 0.0
	_next = compute_next(_loadout(), arena.items_data, player.items)


## Computes the first CELLS purchases of the loadout. A recipe item is split into its missing components first;
## once every component is held the item itself is offered as "合成" (the engine consumes the components at a discount).
## Returns [{"item": Dictionary, "tag": "" | "部件" | "合成", "for"?: name of the recipe a 部件 belongs to}].
func compute_next(build: Array, items_data: Array, owned: Array) -> Array:
	var by_id = {}
	for it in items_data:
		by_id[str(it["id"])] = it
	var have = {}
	var satisfied = {}
	for o in owned:
		have[str(o["id"])] = int(have.get(str(o["id"]), 0)) + 1
		for cid in o.get("build_from", []):
			satisfied[str(cid)] = true
	var out = []
	for id in build:
		var sid = str(id)
		if have.has(sid) or satisfied.has(sid) or not by_id.has(sid):
			continue
		var target = by_id[sid]
		var comps = target.get("build_from", [])
		if comps.is_empty():
			out.append({"item": target, "tag": ""})
		else:
			var pool = have.duplicate()
			var missing = []
			for cid in comps:
				var c = str(cid)
				if int(pool.get(c, 0)) > 0:
					pool[c] = int(pool[c]) - 1
				elif by_id.has(c):
					missing.append(by_id[c])
			if missing.is_empty():
				out.append({"item": target, "tag": "合成"})
			else:
				for m in missing:
					out.append({"item": m, "tag": "部件", "for": str(target.get("name", ""))})
		if out.size() >= CELLS:
			break
	return out.slice(0, CELLS)


var _default_build = []


## The player's saved custom loadout, or the system recommendation when none is saved.
func _loadout() -> Array:
	var saved = ProfileStore.shared().get_build(str(player.hero_data["id"]))
	if not saved.is_empty():
		return saved
	if _default_build.is_empty():
		_default_build = ShopPanel.recommended_build(player.hero_data, arena.items_data)
	return _default_build


func _process(delta) -> void:
	if player == null or not is_instance_valid(player):
		return
	_acc += delta
	if _acc >= 0.25:
		refresh()


## Keys buy_rec_1..3 buy the 1st..3rd next item (no strip needed; same rule as before: at the fountain / base or
## anywhere when shop.anywhere is on — arena.request_buy decides, the HUD shows the reason when it can't).
func _unhandled_input(event) -> void:
	if arena == null or arena.finished or player == null or not is_instance_valid(player):
		return
	for i in range(CELLS):
		if Settings.is_pressed(event, "buy_rec_%d" % (i + 1)):
			buy_index(i)
			get_viewport().set_input_as_handled()
			return
