class_name Unit
extends Node3D
## A combatant on the arena: hero, minion, tower, throne, camp monster or boss.
## All tuning numbers come from assets/data (see docs/data-schema.md).

signal died(unit, killer)

const AttackMove = preload("res://src/gameplay/attack_move.gd")

var kind = "minion"   # hero, minion, ranged_minion, tower, throne, camp, boss
var team = 0          # 0 defenders (left), 1 invaders (right), -1 neutral
var is_player = false
var puppet = false          # online client replica: no simulation, driven by snapshots (src/net/client_arena.gd)
var net_id = -1             # id shared by host and clients (Arena._add_unit)
var remote_human = false    # host side: hero of an online human, driven by net commands instead of HeroAI
var remote_auto_learn = true
var net_setup = {}          # setup_simple args, so the host can describe this unit to clients
var arena = null
var unit_name = ""
var max_hp = 100.0
var hp = 100.0
var shield = 0.0
var atk = 10.0
var atk_range = 2.0
var atk_cd = 1.0
var speed = 4.0
var radius = 0.5
var reward_gold = 0.0
var reward_xp = 0.0
var dead = false
var home = Vector3.ZERO
var shielded_by = null   # towers/thrones are untargetable until this unit dies
var req_any = []         # untargetable until at least one of these units is dead (nexus towers need a seal down)
var req_all = []         # untargetable until all of these units are dead (throne needs its guard towers down)
var tier = 0             # tower tier (1 outer, 2 inner, 3 nexus)
var model_key = ""        # overrides the unit_models.json key (camps, summons)
var buff_kind = ""        # camp monsters: buff granted to the killer ("" none)
var last_attacker = null

# Hero state
var hero_data = {}
var level = 1
var xp = 0.0
var gold = 0.0
var items = []
var skills = []
var sanity = 100.0
var uses_sanity = true   # false: hero's kit has no sanity (MetaData.hero_uses_sanity) - never drains, never mad
var madness_left = 0.0
var frenzy_left = 0.0
var respawn_left = 0.0
var move_target = null
var attack_target = null
var amove_point = null   # attack-move (A + click): walk here and attack the first enemy that comes into range (AttackMove)
var kills = 0
var base_stats = {}
var item_bonus = {"hp": 0.0, "atk": 0.0, "speed": 0.0, "sanity_regen": 0.0, "skill_dmg": 0.0, "lifesteal": 0.0,
	"armor": 0.0, "cdr": 0.0, "atk_speed": 0.0, "hp_regen": 0.0, "mr": 0.0, "spell_vamp": 0.0, "sanity_max": 0.0,
	"armor_pen": 0.0, "magic_pen": 0.0, "heal_power": 0.0, "tenacity": 0.0, "thorns": 0.0, "jungle_dmg": 0.0, "camp_gold": 0.0}
var armor = 0.0
var mr = 0.0               # magic resist (see design/roadmap-v3.md)
var tower_target = null    # towers: current target (read by TowerRings / HUD)
var ward = false           # towers: viewer-side flag, true while no minion of the viewer's team is in range (shield strip on the bar)
var spells = []            # summoner spells [{id, cd_left}], keys D / F
var channel_zone = null    # SkillZone of the channel being cast (Unit.cancel_cast ends it)
var channel_slot = null    # skill slot Dictionary of that channel (cooldown refund on cancel)
var recall_left = -1.0     # >0 while channelling a recall (B)
var skill_cast_count = 0
var status = {}            # status effects: name -> {left: secs, ...data}, see add_status
var stats = {"kills": 0, "deaths": 0, "assists": 0, "gold_earned": 0.0, "damage_dealt": 0.0, "damage_taken": 0.0,
	"healing": 0.0, "minions": 0, "monsters": 0, "towers": 0, "streak": 0, "best_streak": 0}
var slot = -1              # match slot (0..9) for heroes
var display_name = ""      # player/bot name
var ai_level = ""          # AI skill level id (ai_levels.json) for AI heroes
var brain = {}             # per-AI scratch state (see HeroAI)
var lane = 1               # lane index for minions / assigned lane for AI heroes (0 top, 1 mid, 2 bottom)
var wp_index = 0           # next lane waypoint for minions
var summon_owner = null
var summon_ai = "melee"    # melee | turret | follow
var life_left = -1.0       # summons: seconds left
var next_attack = {}       # empowered basic attacks: {n, fx, secs}
var passive_state = {}
var item_passives = []     # passives of owned items (ItemPassives.collect, one per passive id)
var item_state = {}        # item passive cooldowns / counters (ItemPassives)
var rune_bonus = {}        # 铭文徽记 flat stats for this match (Runes.resolve, set by Arena._apply_runes)
var rune_passive = {}      # 铭文效果宝石: one ItemPassives passive (id rune_*), appended to item_passives
var rune_info = {}         # {rune, level, effect, stats} for HUD / results
var _damage_log = {}       # attacker instance id -> elapsed time of last damage (assists)
var _disp_vel = Vector3.ZERO
var _disp_left = 0.0
var _regen_acc = 0.0
var _fear_dir = Vector3.ZERO
var last_hit_time = -100.0
var enemy_hit_time = -100.0   # last time an enemy unit actually damaged this unit
var _visual_skipped = false
var seen = true               # visible to the player's team (fog of war)
var velocity = Vector3.ZERO   # measured world velocity (AI target leading)
var _prev_pos = Vector3.ZERO

# Timers and buffs
var atk_timer = 0.0
var wind = {}              # basic-attack wind-up in progress {target, left, total} (heroes, try_attack / _tick_windup)
var cast_wait = {}         # ultimate cast time in progress {idx, point, target, left, total} (cast_skill / _tick_cast_wait)
var _ticking = false       # true while this unit's own _process makes decisions (orders / AI): attacks get a wind-up
var stun_left = 0.0
var dmg_buff_mult = 1.0
var dmg_buff_left = 0.0
var speed_buff_mult = 1.0
var speed_buff_left = 0.0
var team_buff_left = 0.0

var _color = Color.WHITE
var _mat = null
var _fg_mesh = null
var _flash = 0.0
var vis_hold := 0.0      # hit stop: seconds the sprite pose is held (visual only, CombatFx.hit_stop)
var _madness_dir = Vector3.ZERO
var _madness_timer = 0.0
var _bar_width = 1.6
var _bar_root = null     # bars/labels, turned to the camera each frame (offsets run along the screen's up axis)
var _name_label = null
var bar_lift := 0.0       ## extra screen-up offset of the overhead bar (OverheadLayout staggers stacked heroes)
var _sprite = null       # Sprite3D painted character (preferred over the primitive model)
var _sprite_h = 2.0
var _sprite_w = 1.0
var _sprite_mat = null
var _bar_mat = null
var _bar_sh_trail = 0.0   # lagging shield (fraction of max hp) for the overhead bar
var _bar_trail = 1.0
var _cast = 0.0
var _hit = 0.0
var _atk_dir = 1.0
var _level_label = null
var _model = null        # ModelBuilder result {root, groups, mats}
var _walk_phase = 0.0
var _swing = 0.0
var _last_pos = Vector3.ZERO
var _state_key = ""
var _anim_time = 0.0
var _anim = null         # UnitAnim: puppet-rig state machine for the sprite (src/gameplay/unit_anim.gd)


static func valid(u):
	return u != null and is_instance_valid(u) and not u.dead


func setup_hero(data, p_team, p_is_player, p_arena):
	kind = "hero"
	hero_data = data
	team = p_team
	is_player = p_is_player
	arena = p_arena
	unit_name = data["cls"]
	display_name = data["name"]
	base_stats = {"hp": data["hp"], "atk": data["atk"], "speed": data["speed"], "range": data["range"], "atk_cd": data["atk_cd"], "armor": data.get("armor", 0.0)}
	for s in data["skills"]:
		skills.append({"data": s, "cd_left": 0.0, "level": 0})
	gold = arena.balance["match"]["start_gold"]
	stats["gold_earned"] = 0.0
	sanity = arena.balance["sanity"]["max"]
	uses_sanity = MetaData.hero_uses_sanity(data)
	radius = 0.6
	recalc_stats()
	hp = max_hp
	var c = data["color"]
	_build_visual(Color(c[0], c[1], c[2]), Vector3(1.0, 1.8, 1.0), true)


func setup_simple(p_kind, p_team, st, p_arena, color, size, show_name):
	kind = p_kind
	team = p_team
	arena = p_arena
	max_hp = st["hp"]
	hp = max_hp
	atk = st.get("atk", 0.0)
	atk_range = st.get("range", 0.0)
	atk_cd = st.get("atk_cd", 1.0)
	speed = st.get("speed", 0.0)
	armor = st.get("armor", 0.0)
	mr = st.get("mr", armor * 0.6)
	reward_gold = st.get("gold", 0.0)
	reward_xp = st.get("xp", 0.0)
	radius = size.x * 0.5
	net_setup = {"st": st.duplicate(), "color": color, "size": size, "show": show_name}
	_build_visual(color, size, show_name)


func recalc_stats():
	var per = arena.balance["hero"]["stat_per_level"]
	var mult = 1.0 + per * (level - 1)
	var old_max = max_hp
	# level growth scales the hero's own stats; item stats are flat (what the shop shows is what you get, v0.7)
	max_hp = base_stats["hp"] * mult + item_bonus["hp"]
	max_hp += SkillExtF.hp_bonus(self)   # F: 奈亚 devour stacks (permanent max hp)
	atk = base_stats["atk"] * mult + item_bonus["atk"]
	speed = base_stats["speed"] + item_bonus["speed"]
	armor = base_stats.get("armor", 0.0) + item_bonus["armor"] + level * 1.5
	mr = (hero_data.get("mr", 12.0) if kind == "hero" else base_stats.get("mr", armor * 0.6)) + item_bonus["mr"] + (level * 1.2 if kind == "hero" else 0.0)
	if kind == "hero":
		armor += SkillForm.armor_bonus(self)   # v5 dual form (youth: tougher)
		mr += SkillForm.mr_bonus(self)
	atk_range = base_stats["range"]
	atk_cd = base_stats["atk_cd"]
	hp = min(max_hp, hp + max(0.0, max_hp - old_max))


## Net price of `item` for this hero after crediting owned recipe components.
func price_of(item):
	var cost = float(item["cost"])
	var pool = items.duplicate()
	for cid in item.get("build_from", []):
		for i in range(pool.size()):
			if pool[i]["id"] == cid:
				cost -= float(pool[i]["cost"])
				pool.remove_at(i)
				break
	return maxf(cost, 0.0)


func buy_item(item):
	var cost = price_of(item)
	# components consumed by the recipe
	var consumed = []
	var pool = items.duplicate()
	for cid in item.get("build_from", []):
		for i in range(pool.size()):
			if pool[i]["id"] == cid:
				consumed.append(pool[i])
				pool.remove_at(i)
				break
	if gold < cost or items.size() - consumed.size() >= 6:
		return false
	gold -= cost
	for c in consumed:
		items.erase(c)
	items.append(item)
	rebuild_item_bonus()
	return true


## Replaces the item in slot `idx` with `item` (sells the old one at the refund ratio first). Returns false and changes
## nothing when the swap is not affordable.
func replace_item(idx, item):
	if idx < 0 or idx >= items.size():
		return false
	var old = items[idx]
	var refund = float(old["cost"]) * float(arena.balance["hero"].get("sell_ratio", 0.7))
	var saved_items = items.duplicate()
	var saved_gold = gold
	items.remove_at(idx)
	gold += refund
	if buy_item(item):
		return true
	items = saved_items
	gold = saved_gold
	rebuild_item_bonus()
	return false


## Sells the item in slot `idx`; returns gold refunded (0 when invalid).
func sell_item(idx):
	if idx < 0 or idx >= items.size():
		return 0.0
	var it = items[idx]
	var refund = float(it["cost"]) * float(arena.balance["hero"].get("sell_ratio", 0.7))
	items.remove_at(idx)
	gold += refund
	rebuild_item_bonus()
	return refund


func rebuild_item_bonus():
	for k in item_bonus.keys():
		item_bonus[k] = 0.0
	for it in items:
		for k in item_bonus.keys():
			if it.has(k):
				item_bonus[k] += float(it[k])
	for k in rune_bonus.keys():   # 铭文徽记 stats count like item stats (src/meta/runes.gd)
		if item_bonus.has(k):
			item_bonus[k] += float(rune_bonus[k])
	item_bonus["cdr"] = minf(item_bonus["cdr"], float(arena.balance["hero"].get("cdr_cap", 0.4)))
	item_passives = ItemPassives.collect(items)
	if not rune_passive.is_empty():
		item_passives.append(rune_passive)
	recalc_stats()


## Sanity ceiling (base from balance + items).
func sanity_cap():
	return arena.balance["sanity"]["max"] + item_bonus["sanity_max"]


# ---------------------------------------------------------------- skill points

func skill_level(idx):
	return int(skills[idx].get("level", 1))


func skill_points():
	var used = 0
	for s in skills:
		used += int(s.get("level", 0))
	return maxi(0, level - used)


## True when a skill point can be spent on skill `idx` now.
func can_learn(idx):
	if kind != "hero" or idx < 0 or idx >= skills.size() or skill_points() <= 0:
		return false
	var cfg = arena.balance["hero"]
	var cur = skill_level(idx)
	if idx == 3:
		if cur >= int(cfg["skill_ult_max"]):
			return false
		return level >= int(cfg["ult_unlock_levels"][cur])
	if cur >= int(cfg["skill_normal_max"]):
		return false
	return level >= cur * int(cfg["normal_unlock_step"]) + 1


func learn_skill(idx):
	if puppet:
		if not can_learn(idx):
			return false
		arena.net_send({"t": "learn", "i": int(idx)})
		return true
	if not can_learn(idx):
		return false
	skills[idx]["level"] = skill_level(idx) + 1
	PixelFx.play(arena, "level_up", global_position, {"scale": 0.5, "minor": true})
	return true


## Spends all available points following hero_data["skill_order"] (AI heroes / auto mode).
func auto_learn():
	var order = hero_data.get("skill_order", ["Q", "W", "E"])
	var keys = ["Q", "W", "E", "R"]
	var guard = 0
	while skill_points() > 0 and guard < 20:
		guard += 1
		var done = false
		if can_learn(3):
			done = learn_skill(3)
		if not done:
			# first point in every basic skill (order of the hint) before maxing any of them
			for k in order + ["Q", "W", "E"]:
				var ki = keys.find(k)
				if ki >= 0 and ki < 3 and skill_level(ki) == 0 and learn_skill(ki):
					done = true
					break
		if not done:
			for k in order:
				if learn_skill(keys.find(k)):
					done = true
					break
		if not done:
			for i in range(3):
				if learn_skill(i):
					done = true
					break
		if not done:
			break


## Test helper: every skill at its maximum level.
func max_all_skills():
	for i in range(skills.size()):
		skills[i]["level"] = arena.balance["hero"]["skill_ult_max"] if i == 3 else arena.balance["hero"]["skill_normal_max"]


# ---------------------------------------------------------------- recall / spells

func start_recall():
	if puppet:
		arena.net_send({"t": "recall"})
		return true
	if dead or kind != "hero" or recall_left > 0.0 or arena.near_base(self) or stun_left > 0.0:
		return false
	recall_left = float(arena.balance["hero"]["recall_secs"])
	PixelFx.play(arena, "respawn", global_position, {"scale": 0.7, "minor": true})
	return true


func cancel_recall():
	if recall_left > 0.0:
		recall_left = -1.0
		arena.spawn_popup(global_position + Vector3(0, 3.0, 0), "回城中断", Color(0.8, 0.8, 0.8))


func _tick_recall(delta):
	if recall_left <= 0.0:
		return
	if stun_left > 0.0 or status.has("fear"):
		cancel_recall()
		return
	recall_left -= delta
	if recall_left <= 0.0:
		recall_left = -1.0
		PixelFx.play(arena, "poof", global_position, {"scale": 1.0})
		global_position = arena.fountain_point(team) + Vector3(0, 0, randf_range(-1.5, 1.5))
		PixelFx.play(arena, "respawn", global_position, {"scale": 1.0, "minor": true})
		arena.audio.play("level_up", global_position)


func cast_spell(idx, point):
	if puppet:
		arena.net_send({"t": "spell", "i": int(idx), "p": point})
		return true
	if not cast_wait.is_empty():
		return false   # rooted in an ultimate's cast time
	var ok = SummonerSpells.cast(self, idx, point)
	if ok:
		cancel_recall()
		cancel_windup()
		_cast = 0.3
	return ok


func _resolve_spec(specs, key):
	if not specs.has(key):
		return null
	var sp = specs[key]
	if sp.has("alias") and specs.has(sp["alias"]):
		var base = specs[sp["alias"]].duplicate(true)
		base["height"] = base["height"] * sp.get("scale", 1.0)
		base["bar_width"] = base.get("bar_width", 1.6) * sp.get("scale", 1.0)
		for k in sp.keys():
			if k != "alias" and k != "scale":
				base[k] = sp[k]
		return base
	return sp


## Use the Blender-rendered frame animations where a hero has one (false = the old single painted cut-out).
static var use_anim_sheets := true

## Visual-only size of heroes / minions / monsters (collision radius, skill radii and ranges are untouched).
const VISUAL_SCALE := 0.82
## Health bars and name tags stay legible next to the smaller models and the farther camera.
const BAR_BOOST := 1.2


func _build_visual(color, size, show_name):
	_color = color
	var vscale = 1.0 if kind in ["tower", "throne", "seal"] else VISUAL_SCALE
	var key = hero_data["id"] if kind == "hero" else (model_key if model_key != "" else kind)
	var specs = GameData.models()
	var spec_r = _resolve_spec(specs, key)
	if spec_r == null and model_key != "":
		spec_r = _resolve_spec(specs, kind)
		if spec_r == null:
			spec_r = _resolve_spec(specs, "summon_wisp")
	if spec_r != null and spec_r.has("sprite"):
		var sp = spec_r
		_sprite_h = sp["height"] * vscale
		size.y = _sprite_h
		var tex = load(sp["sprite"])
		var aspect = float(tex.get_width()) / float(tex.get_height())
		_sprite_w = _sprite_h * aspect
		# Blender-rendered frame animation (assets/art/anim/<id>_sheet.json), see docs/animation.md
		var sheet = AnimSheet.load_for(key) if use_anim_sheets else {}
		var spa = sp
		if not sheet.is_empty():
			spa = sp.duplicate()
			var sa = sheet.get("anim", null)
			sa = sa.duplicate() if sa is Dictionary else {}
			if not sa.has("archetype"):
				sa["archetype"] = "sheet_rig"  # rendered frames carry the pose; no puppet motion on top
			spa["anim"] = sa
		var anim_prof = UnitAnim.profile_for(key, kind, hero_data, spa)
		var quad = QuadMesh.new()
		var qsize = Vector2(_sprite_w, _sprite_h)
		quad.center_offset = Vector3(0, _sprite_h * 0.5, 0)
		if not sheet.is_empty():
			tex = load(sheet["texture"])
			var cell = sheet["cell_px"]
			qsize.y = _sprite_h / float(sheet["char_frac"])
			qsize.x = qsize.y * float(cell[0]) / float(cell[1])
			var feet = sheet["feet"]
			quad.center_offset = Vector3(qsize.x * (0.5 - float(feet[0])), qsize.y * (0.5 - float(feet[1])), 0)
		quad.size = qsize
		quad.subdivide_width = int(anim_prof["mesh"][0])   # subdivided so the shader rig can bend legs / arms / head
		quad.subdivide_depth = int(anim_prof["mesh"][1])
		_sprite = MeshInstance3D.new()
		_sprite.mesh = quad
		_sprite.extra_cull_margin = 3.0
		_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sprite_mat = ShaderMaterial.new()
		_sprite_mat.shader = load("res://assets/shaders/fx_sprite_anim.gdshader")
		_sprite_mat.set_shader_parameter("tex", tex)
		_sprite_mat.set_shader_parameter("size", qsize)
		_sprite.material_override = _sprite_mat
		add_child(_sprite)
		_anim = UnitAnim.new()
		_anim.setup(self, _sprite_mat, anim_prof, _sprite_w, _sprite_h)
		if not sheet.is_empty():
			_anim.set_sheet(sheet, tex)
		died.connect(_anim_on_died)   # connected before the arena's handler: spawns the death ghost first
		if sp.has("light"):
			var lc = sp["light"]
			var l = OmniLight3D.new()
			l.light_color = Color.html(lc["c"])
			l.light_energy = lc["energy"]
			l.omni_range = lc["range"]
			l.position = Vector3(0, lc["y"], 0.3)
			add_child(l)
	elif spec_r != null:
		var spec = spec_r
		var tc = Color(0.8, 0.3, 0.9)
		if team != -1:
			tc = Color(0.35, 0.6, 1.0) if team == arena.player_team else Color(1.0, 0.3, 0.3)
		_model = ModelBuilder.build(spec, tc)
		size.y *= vscale
		_model["root"].scale = Vector3.ONE * (size.y / spec["h"])
		add_child(_model["root"])
	if kind in ["hero", "minion", "ranged_minion", "super_minion", "cannon", "summon"]:
		var disc = MeshInstance3D.new()
		var dc = CylinderMesh.new()
		var dr = 0.6 if kind == "hero" else 0.4
		dc.top_radius = dr
		dc.bottom_radius = dr
		dc.height = 0.03
		disc.mesh = dc
		var dm = StandardMaterial3D.new()
		dm.albedo_color = Color(0.35, 0.6, 1.0, 0.5) if team == arena.player_team else Color(1.0, 0.3, 0.3, 0.5)
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.render_priority = -3
		disc.material_override = dm
		set_meta("x_disc", dm)   # SkillExt disguise look recolours the team disc
		disc.position = Vector3(0, 0.04, 0)
		add_child(disc)
	var top = size.y + 0.45
	_bar_root = Node3D.new()
	_bar_root.scale = Vector3.ONE * BAR_BOOST
	top /= BAR_BOOST
	add_child(_bar_root)
	var bar_h = 0.3 if kind == "hero" else 0.16
	_bar_width = spec_r.get("bar_width", 1.6) if spec_r != null else 1.6
	var bar_quad = QuadMesh.new()
	bar_quad.size = Vector2(_bar_width, bar_h)
	_bar_mat = ShaderMaterial.new()
	_bar_mat.shader = load("res://assets/shaders/fx_unit_bar.gdshader")
	_bar_mat.render_priority = 5
	var bar_color = Color(0.7, 0.3, 0.9)
	if team != -1:
		bar_color = Color(0.3, 0.8, 0.45) if team == arena.player_team else Color(0.9, 0.22, 0.22)
	_bar_mat.set_shader_parameter("team_col", bar_color)
	_bar_mat.set_shader_parameter("aspect", _bar_width / bar_h)
	_bar_mat.set_shader_parameter("hero", 1.0 if kind == "hero" else 0.0)
	var segs = 0
	if kind == "hero":
		segs = clamp(int(round(max_hp / 100.0)), 4, 14)
	elif kind in ["tower", "boss", "throne", "beast", "seal"]:
		segs = 8
	_bar_mat.set_shader_parameter("seg", float(segs))
	var bar = MeshInstance3D.new()
	bar.mesh = bar_quad
	bar.material_override = _bar_mat
	bar.position = Vector3(0, top, 0)
	bar.extra_cull_margin = 2.0
	_bar_root.add_child(bar)
	if kind == "hero":
		_level_label = Label3D.new()
		_level_label.text = "1"
		_level_label.font = load(GameData.FONT_PATH)
		_level_label.font_size = 40
		_level_label.pixel_size = 0.008
		_level_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_level_label.no_depth_test = true
		_level_label.outline_size = 8
		_level_label.modulate = Color(1.0, 0.9, 0.6)
		_level_label.position = Vector3(-(_bar_width * 0.5 + 0.2) / BAR_BOOST, top, 0)   # the bar quad ignores BAR_BOOST
		_level_label.render_priority = 6
		_bar_root.add_child(_level_label)
	if is_player:
		var ring = MeshInstance3D.new()
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.75
		cyl.bottom_radius = 0.75
		cyl.height = 0.03
		ring.mesh = cyl
		var ring_mat = StandardMaterial3D.new()
		ring_mat.albedo_color = Color(0.3, 0.9, 1.0, 0.55)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.render_priority = -2
		ring.material_override = ring_mat
		ring.position = Vector3(0, 0.06, 0)
		add_child(ring)
	if show_name:
		var label = Label3D.new()
		label.text = unit_name
		label.font = load(GameData.FONT_PATH)
		label.font_size = 24
		label.pixel_size = 0.008
		label.outline_size = 8
		label.render_priority = 6
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.position = Vector3(0, top + 0.5, 0)
		_bar_root.add_child(label)
		_name_label = label


func _update_bar(delta):
	# The sprite is a camera-facing billboard, so its head sits _sprite_h along the camera's up axis. Lay the bar out on
	# that same axis (a world-vertical offset shows only cos(pitch) ~ 0.54 of its length and put the bar on the head).
	var cam = arena.camera
	if cam != null:
		var cb: Basis = cam.global_transform.basis.orthonormalized()
		var grow = absf(scale.y)   # giant / frenzy forms tween Unit.scale
		_bar_root.global_transform = Transform3D(cb * Basis.from_scale(Vector3.ONE * BAR_BOOST), global_position + cb.y * (_sprite_h * (grow - 1.0) + bar_lift))
	else:
		_bar_root.rotation.y = -rotation.y
	var ratio = SkillExt.bar_ratio(self, clamp(hp / max_hp, 0.0, 1.0))   # disguise look / curse illusion (cosmetic)
	_bar_trail = max(ratio, _bar_trail - delta * 0.45)
	var sh = shield_bar(ratio, maxf(shield, 0.0) / max_hp, _bar_sh_trail, delta)
	_bar_sh_trail = sh["trail_raw"]
	_bar_mat.set_shader_parameter("hp", ratio * sh["k"])
	_bar_mat.set_shader_parameter("trail", _bar_trail * sh["k"])
	_bar_mat.set_shader_parameter("shield", sh["shield"])
	_bar_mat.set_shader_parameter("shield_trail", sh["trail"])
	_bar_mat.set_shader_parameter("seg_scale", 1.0 / sh["k"])
	_bar_mat.set_shader_parameter("ward", 1.0 if ward else 0.0)
	_bar_mat.set_shader_parameter("t", _anim_time)
	if kind == "hero":
		var san_max = sanity_cap()
		_bar_mat.set_shader_parameter("show_sanity", 1.0 if uses_sanity else 0.0)
		_bar_mat.set_shader_parameter("sanity", clamp(sanity / san_max, 0.0, 1.0))
		_bar_mat.set_shader_parameter("low_sanity", 1.0 if sanity < arena.balance["sanity"]["low_threshold"] else 0.0)
		if _level_label.text != str(level):
			_level_label.text = str(level)


## MOBA-style hp + shield layout (overhead bars and the HUD gauge). hp / sh are fractions of max hp.
## When hp + shield > max hp the whole bar is squeezed by k so both still fit (LoL / Dota style).
## trail_raw: lagging shield amount (fraction of max hp) kept by the caller between frames.
static func shield_bar(hp_ratio, sh, trail_raw, delta):
	var k = 1.0 / maxf(1.0, hp_ratio + sh)
	var tr = maxf(sh, trail_raw - delta * 0.6)
	return {"k": k, "shield": sh * k, "trail": tr * k, "trail_raw": tr}


func is_targetable():
	if dead:
		return false
	if shielded_by != null and is_instance_valid(shielded_by) and not shielded_by.dead:
		return false
	if not req_any.is_empty():
		var any = false
		for u in req_any:
			if not is_instance_valid(u) or u.dead:
				any = true
		if not any:
			return false
	for u in req_all:
		if is_instance_valid(u) and not u.dead:
			return false
	return not has_status("invuln")


## True when `viewer` (an enemy) can see/target this unit (stealth reveals within a short range).
func visible_to(viewer):
	if not status.is_empty() and SkillExt.hidden_by_disguise(self, viewer):
		return false   # disguise: towers / minions / AI heroes of the fooled team ignore this hero
	if kind == "hero" and viewer != null and viewer.team != team and arena != null and arena.terrain != null and viewer.kind not in ["tower", "seal", "throne"] and arena.terrain.hides(self, viewer.team):
		return false   # hiding in a bush
	if not status.has("stealth") or status.has("revealed"):
		return true
	if viewer != null and viewer.kind in ["tower", "seal", "throne"] and kind == "hero" and str(hero_data.get("id", "")) == "moyuan":
		return true   # 墨渊's ink stealth does not hide him from buildings (检讨会 P13); other heroes' stealth unchanged
	return viewer == null or viewer.team == team or distance_to(viewer) < 3.0


## Adds or refreshes a status effect. `data` carries effect numbers (e.g. {"pct": 0.3}); stronger values win.
## Names: slow{pct}, root, silence, fear{from: Vector3}, stealth, invuln, mark{bonus}, bleed{dps}, shred{pct},
## vulnerable{pct}, haste{pct}, reduce{pct} (damage taken), atk_speed{pct}, empower, channel.
func add_status(sname, secs, data = {}):
	if dead:
		return
	if has_status("invuln") and sname in ["slow", "root", "silence", "fear", "stun", "bleed", "mark", "shred", "vulnerable", "taunt", "wound", "brand", "confuse", "curse", "stasis", "airborne"]:
		return
	if has_status("cc_immune") and sname in ["slow", "root", "silence", "fear", "stun", "weaken", "confuse", "stasis", "airborne"]:
		return
	var st = status.get(sname, null)
	if st == null:
		st = {"left": secs}
		status[sname] = st
		if sname in ["root", "slow", "silence", "fear", "mark"] and kind in ["hero", "minion", "ranged_minion", "super_minion", "summon"]:
			SkillVfx.play(arena, "cc", Color.WHITE, {"center": global_position, "kind": sname, "minor": true})
	else:
		st["left"] = maxf(st["left"], secs)
	for k in data.keys():
		if k in ["pct", "dps", "bonus"] and st.has(k):
			st[k] = maxf(st[k], data[k])
		else:
			st[k] = data[k]


func has_status(sname):
	return status.has(sname)


func status_val(sname, key, default = 0.0):
	if status.has(sname):
		return status[sname].get(key, default)
	return default


func clear_status(names = null):
	if names == null:
		names = ["slow", "root", "silence", "fear", "bleed", "mark", "shred", "vulnerable", "taunt", "wound", "tether", "brand", "soul_link", "confuse", "curse", "prey", "stasis", "airborne"]
		stun_left = 0.0
	for n in names:
		status.erase(n)


func _tick_status(delta):
	for sname in status.keys():
		var st = status[sname]
		st["left"] -= delta
		if sname == "bleed":
			var dps = st.get("dps", 10.0)
			take_damage(dps * delta, st.get("by", null), true, true)
		if st["left"] <= 0.0:
			status.erase(sname)


## Pushes the unit smoothly: total displacement `vec` over `secs`.
func displace(vec, secs = 0.2):
	vec.y = 0.0
	_disp_left = maxf(secs, 0.02)
	_disp_vel = vec / _disp_left


func get_damage_mult():
	var m = 1.0
	if dmg_buff_left > 0.0:
		m *= dmg_buff_mult
	if frenzy_left > 0.0:
		m *= arena.balance["sanity"]["frenzy_dmg"]
	if team_buff_left > 0.0:
		m *= arena.balance["boss"]["buff_dmg"]
	m *= 1.0 + arena.team_buff_damage(team)
	if status.has("weaken"):
		m *= 1.0 - clampf(status["weaken"].get("pct", 0.3), 0.0, 0.8)
	if status.has("fury"):
		m *= 1.15
	var ps = hero_data.get("passive", null)
	if ps != null:
		if ps["type"] == "sanity_power":
			m *= 1.0 + ps["per_missing"] * (sanity_cap() - sanity)
		elif ps["type"] == "stacks":
			m *= 1.0 + ps["per_stack"] * passive_state.get("stacks", 0)
	return m


func current_speed():
	var sp = speed
	if speed_buff_left > 0.0:
		sp *= speed_buff_mult
	if status.has("haste"):
		sp *= 1.0 + status["haste"].get("pct", 0.3)
	if status.has("slow"):
		sp *= 1.0 - clampf(status["slow"].get("pct", 0.3), 0.0, 0.85)
	if status.has("root") or status.has("channel_root"):
		return 0.0
	if kind == "hero":
		sp *= SkillForm.speed_mult(self)   # v5 dual form
	return sp


## Effective seconds between basic attacks (attack-speed items and buffs applied).
func attack_interval():
	var asp = item_bonus["atk_speed"]
	if status.has("atk_speed"):
		asp += status["atk_speed"].get("pct", 0.3)
	asp += SkillExt.atk_speed_bonus(self)   # meter form (skill primitives v4)
	return atk_cd / (1.0 + asp)


func can_act():
	return stun_left <= 0.0 and not status.has("fear") and not status.has("stasis")


## Default damage type of this unit's skills ("phys" | "magic"); summons use their owner's.
func default_dmg_type():
	if kind == "summon" and Unit.valid(summon_owner):
		return summon_owner.default_dmg_type()
	return str(hero_data.get("dmg_type", "magic")) if kind == "hero" else "phys"


## `dmg_type`: "phys" (armor), "magic" (mr), "true". `from_skill` enables spell vamp instead of lifesteal.
func deal_damage(target, amount, true_dmg = false, dmg_type = "phys", from_skill = false):
	var total = amount * get_damage_mult()
	if has_meta("shadow_lord") and target.kind in ["tower", "seal", "throne"]:
		total *= float(arena.balance["boss"]["shadow"]["tower_dmg_mult"])
	if status.has("objective") and (target.team == -1 or target.kind in Skills.STRUCTURE_KINDS):
		total *= 1.0 + status_val("objective", "pct", 0.0)   # skill fx `objective` (docs/skill-schema.md)
	if target.team == -1 and item_bonus["jungle_dmg"] > 0.0:
		total *= 1.0 + item_bonus["jungle_dmg"]
	if not item_passives.is_empty():
		total *= ItemPassives.damage_mult(self, target)
	if true_dmg:
		dmg_type = "true"
	var pen = item_bonus["magic_pen"] if dmg_type == "magic" else item_bonus["armor_pen"] + SkillExt.attack_pen(self, from_skill, dmg_type)
	if (kind == "boss" or kind == "beast") and target.team != team:
		total *= float(arena.balance.get("jungle", {}).get("boss_dmg_dealt_mult", 1.4))   # abyss bosses hit +40 %
	var dealt = target.take_damage(total, self, dmg_type == "true", false, dmg_type, pen)
	if from_skill and item_bonus["spell_vamp"] > 0.0 and dealt > 0.0:
		heal(dealt * item_bonus["spell_vamp"] * (0.5 if kind != "hero" else 1.0))
	if dmg_type == "phys" and item_bonus["lifesteal"] > 0.0 and dealt > 0.0:
		heal(dealt * item_bonus["lifesteal"] * (0.5 if kind != "hero" else 1.0))
	if status.has("lifesteal") and dealt > 0.0:
		heal(dealt * status["lifesteal"].get("pct", 0.2))
	if from_skill and not item_passives.is_empty() and Unit.valid(target):
		ItemPassives.on_spell(self, target)
	return dealt


## Applies damage after armor / reductions / shields. Returns the damage actually taken (hp lost).
func take_damage(amount, source, true_dmg = false, silent = false, dmg_type = "phys", pen = 0.0):
	if dead or not is_targetable():
		return 0.0
	if recall_left > 0.0 and amount > 0.0 and not silent and arena.balance["hero"].get("recall_cancel_on_damage", true):
		cancel_recall()
	if kind == "tower" and amount > 0.0 and source != null:
		amount *= arena.tower_hero_dmg_mult(self, source)   # backdoor rule: heroes alone hit towers for 30 %
	if (kind == "tower" or kind == "throne") and amount > 0.0 and source != null:
		amount *= arena.base_open_minion_mult(self, source)   # open base: enemy waves finish it (检讨会 P4)
	if amount > 0.0 and source != null and (kind == "camp" or kind == "boss" or kind == "beast"):
		amount *= arena.jungle_dmg_mult(self, source)   # jungle rule: no 猎杀 = camps x0.7, bosses x0.6
	if amount > 0.0 and source != null and (kind == "boss" or kind == "beast") and not arena.boss_reach_allows(self, source):
		arena.boss_reach_hint(self, source)   # reach rule: hits from outside the boss's attack range do nothing
		last_attacker = source                # ...but it still aggroes / chases (within its leash)
		return 0.0
	if not true_dmg:
		var resist = (mr if dmg_type == "magic" else armor + status_val("shred", "flat", 0.0))
		resist = maxf(resist * (1.0 - clampf(pen, 0.0, 0.8)) * SkillExtG.resist_mult(self), -50.0)   # G: overloaded gravity
		amount *= 100.0 / (100.0 + resist)
		amount *= 1.0 - clampf(status_val("reduce", "pct", 0.0), 0.0, 0.9)
		amount *= 1.0 + status_val("vulnerable", "pct", 0.0)
		if status.has("mark") and source != null and is_instance_valid(source) and status["mark"].get("by", null) == source:
			amount *= 1.0 + status["mark"].get("bonus", 0.2)
	if hero_data.get("passive", {}).get("type", "") == "low_sanity_armor" and sanity < arena.balance["sanity"]["low_threshold"]:
		amount *= 1.0 - hero_data["passive"]["pct"]
	amount = Skills.on_hurt(self, amount, source, silent)   # guard / soul_link / reflect (skill primitives v3)
	var shield_absorbed = 0.0
	if shield > 0.0:
		var sbf = ItemPassives.shield_factor(source)   # item passive shield_break: damage is worth more vs shields
		shield_absorbed = min(shield, amount * sbf)
		shield -= shield_absorbed
		amount -= shield_absorbed / sbf
	var before = hp
	hp -= amount
	last_attacker = source
	if item_bonus["thorns"] > 0.0 and dmg_type == "phys" and not true_dmg and source != null and is_instance_valid(source) \
			and source.kind != "tower" and source.team != team and amount > 0.0:
		source.take_damage(amount * item_bonus["thorns"], self, true, true)
	last_hit_time = arena.elapsed
	if source != null and is_instance_valid(source) and source.team != team and amount + shield_absorbed > 0.0:
		enemy_hit_time = arena.elapsed   # 墨渊's ink pool: no re-stealth for a moment after enemy damage
	if source != null and is_instance_valid(source):
		var attacker = source
		if source.kind == "summon" and Unit.valid(source.summon_owner):
			attacker = source.summon_owner
		_damage_log[attacker.get_instance_id()] = arena.elapsed
		attacker.stats["damage_dealt"] += amount + shield_absorbed
		arena.on_damage(attacker, self, amount + shield_absorbed)
	SkillExtF.on_damage(self, source, amount + shield_absorbed)   # F: tide from the abyss mark, husk pop, giant spray
	SkillExtG.on_damage(self, source, amount + shield_absorbed)   # G: AEGIS quantum charge, brace absorb record
	stats["damage_taken"] += amount
	if not silent:
		_flash = 0.1
		_hit = 1.0
		arena.note_combat(global_position)
		match kind:
			"tower", "throne", "seal":
				arena.audio.play("tower_hit", global_position)
			"camp", "boss", "beast":
				arena.audio.play("hit_wet", global_position)
			_:
				arena.audio.play("hit_heavy" if amount >= 100.0 else "hit", global_position)
		arena.spawn_blood(self, 6 if kind == "hero" else 3, false)
		if amount >= 1.0:
			PixelFx.play(arena, "hit_blunt" if amount >= 100.0 else "hit_spark", global_position, {"height": 1.0, "scale": 0.45 if kind in ["minion", "ranged_minion"] else 0.7, "minor": true, "tint": CombatFx.impact_tint(dmg_type, source)})
			CombatFx.impact(arena, self, dmg_type, source, amount)
			Juice.hit(arena, self, source, amount)   # knockback, sparks, camera kick (src/gameplay/juice.gd)
		if is_player and amount / max_hp >= 0.07:   # only big hits shake the camera
			arena.shake(min(0.4, amount / max_hp * 3.0 + 0.05))
		if amount >= 1.0 and (kind == "hero" or amount >= 60.0):
			arena.spawn_popup(global_position + Vector3(0, 2.6, 0), str(int(amount)), Color(1.0, 0.85, 0.5))
	SkillExtF.pre_death(self)   # F: 拉莱耶的恩赐 keeps the target at 1 hp (records the debt)
	if hp <= 0.0:
		hp = 0.0
		dead = true
		died.emit(self, source)
	return before - hp if hp < before else 0.0


func heal(amount):
	if dead or status.has("choke"):   # F: 窒息 blocks all healing
		return
	amount *= 1.0 - clampf(status_val("wound", "pct", 0.0), 0.0, 0.8)   # anti-heal (skill fx `wound`)
	var before = hp
	hp = min(max_hp, hp + amount)
	stats["healing"] += hp - before


func change_sanity(delta):
	if kind != "hero" or dead or madness_left > 0.0 or not uses_sanity:
		return
	sanity = clamp(sanity + delta, 0.0, sanity_cap())
	if sanity <= 0.0:
		_enter_madness()


func _enter_madness():
	if not uses_sanity:
		return
	madness_left = arena.balance["sanity"]["madness_secs"]
	move_target = null
	attack_target = null
	amove_point = null
	arena.spawn_popup(global_position + Vector3(0, 3.2, 0), "疯狂!", Color(0.85, 0.2, 0.9))
	if is_player:
		arena.audio.play("madness")


## Drops everything a hero was doing when it died that could act after the respawn: an unfinished recall, a dash /
## knockback, a cast time or wind-up, and open recast windows. Cooldowns (and recast windows) do not tick while dead,
## so a two-stage skill cast just before dying (伊莎贝拉 W 回溯沙漏 / 玛莉丝 W 镜中门 "back to the mark", 哈斯塔 Q puppet swap) still had its window open
## after the respawn and the next press teleported the hero back to the anchor beside where it died. The window now
## closes as if it had expired unused (the real cooldown starts) and the anchor is forgotten. Called on death and on
## revive (idempotent).
func clear_death_state():
	recall_left = -1.0
	_disp_left = 0.0
	_disp_vel = Vector3.ZERO
	wind = {}
	cast_wait = {}
	move_target = null
	attack_target = null
	amove_point = null
	for s in skills:
		if float(s.get("recast_left", 0.0)) > 0.0 or bool(s.get("recast_pending", false)):
			s["recast_left"] = 0.0
			s["recast_pending"] = false
			if arena != null:
				s["cd_left"] = maxf(float(s.get("cd_left", 0.0)), Skills.cooldown_of(self, s))
		s.erase("anchor")
	# 烬 R 血月屠场: an altar ends with its caster (its timer would otherwise freeze while dead and leash enemies after
	# the respawn)
	passive_state.erase("x_altars")


func revive(pos):
	clear_death_state()
	dead = false
	visible = true
	hp = max_hp
	shield = 0.0
	sanity = 60.0 if uses_sanity else sanity_cap()
	madness_left = 0.0
	frenzy_left = 0.0
	stun_left = 0.0
	status.clear()
	_disp_left = 0.0
	move_target = null
	attack_target = null
	amove_point = null
	next_attack = {}
	wind = {}
	cast_wait = {}
	global_position = pos
	brain = {}


func distance_to_point(p):
	var d = p - global_position
	d.y = 0.0
	return d.length()


func distance_to(other):
	var d = other.global_position - global_position
	d.y = 0.0
	return d.length()


func in_reach(target):
	return distance_to(target) - target.radius <= atk_range


func face_point(p):
	var d = p - global_position
	d.y = 0.0
	if d.length() > 0.01:
		rotation.y = atan2(d.x, d.z)


func move_toward_point(p, delta):
	var goal = arena.terrain.steer(self, p) if arena.terrain != null else p   # detour around obstacles
	var d = goal - global_position
	d.y = 0.0
	if status.has("confuse"):   # skill fx confuse (v4): movement direction reversed
		d = -d
		goal = global_position + d
	var dist = d.length()
	var step = current_speed() * delta
	if step <= 0.0:
		return false
	if recall_left > 0.0:
		cancel_recall()
	if dist <= step:
		global_position = arena.clamp_point(Vector3(goal.x, 0, goal.z))
		return goal == p
	face_point(goal)
	global_position = arena.clamp_point(global_position + d.normalized() * step)
	return false


func madness_move(delta):
	_madness_timer -= delta
	if _madness_timer <= 0.0:
		_madness_timer = 0.6
		var a = randf() * TAU
		_madness_dir = Vector3(cos(a), 0, sin(a))
	global_position = arena.clamp_point(global_position + _madness_dir * current_speed() * 0.6 * delta)


## Starts a basic attack on `target`. Returns false when it cannot attack now (cooldown, cc, reach, vision).
## Heroes in real play (called from their own `_process` tick: player orders, HeroAI, taunt) get a wind-up first
## (`wind`, see windup_secs / _tick_windup): the attack cooldown starts now, damage comes after the wind-up, and a move /
## stop / new target / skill / cc cancels it with no damage and a reset timer. Ranged heroes then fire a homing
## AttackBolt and every on-hit effect lands on arrival (land_attack). Called from anywhere else (tests, tools) or by
## any other unit kind, the hit lands at once as before.
func try_attack(target):
	if atk_timer > 0.0 or not can_act() or not in_reach(target) or not Unit.valid(target) or SkillExtG.disarmed(self):   # G: error pause
		return false
	if not target.visible_to(self):
		return false
	if not cast_wait.is_empty():
		return false   # rooted in an ultimate's cast time
	if kind == "hero" and _ticking and status.has("channel_root"):
		return false   # rooted in a channel: a wind-up would only break at once (and drop stealth / reveal for nothing)
	cancel_recall()
	if arena.terrain != null:
		arena.terrain.reveal(self)
	atk_timer = attack_interval()
	_atk_dir = 1.0 if target.global_position.x >= global_position.x else -1.0
	face_point(target.global_position)
	if status.has("stealth"):
		status.erase("stealth")
	if kind == "hero" and _ticking:
		var w = windup_secs()
		if w > 0.0:
			wind = {"target": target, "left": w, "total": w}   # UnitAnim draws the anticipation pose from it
			return true
	release_attack(target, kind == "hero" and _ticking)
	return true


## Strike visuals / sound of one basic attack (at release: the swing or shot leaves now; mirrored as net anim "swing").
func _strike_fx(target) -> void:
	_swing = 0.3
	if atk_range <= 3.0:
		CombatFx.melee_swing(arena, self, target.global_position)
	if arena.net_tap.is_valid():
		arena.net_tap.call("anim", self, "swing", target.global_position)
	arena.audio.play("shot" if atk_range > 3.0 else "swing", global_position)


## Wind-up of this hero's basic attack in seconds: match_balance hero.attack_windup.frac x the live attack interval,
## clamped to [min, max]; a roster entry may override the fraction (`windup`) or give fixed seconds (`windup_secs`).
func windup_secs() -> float:
	var cfg = arena.balance["hero"].get("attack_windup", {})
	if hero_data.has("windup_secs"):
		return maxf(0.0, float(hero_data["windup_secs"]))
	var frac = float(hero_data.get("windup", cfg.get("frac", 0.0)))
	if frac <= 0.0:
		return 0.0
	return clampf(frac * attack_interval(), float(cfg.get("min", 0.1)), float(cfg.get("max", 0.3)))


## True while a basic-attack wind-up is running.
func is_winding_up() -> bool:
	return not wind.is_empty()


## Drops the running wind-up without damage. `reset` (default) zeroes the attack timer, so the next attack can start at
## once (animation cancel); cc cancels pass reset too (the timer does not matter while stunned).
func cancel_windup(reset := true) -> void:
	if wind.is_empty():
		return
	wind = {}
	_swing = 0.0
	if reset:
		atk_timer = 0.0


func _windup_broken() -> bool:
	var t = wind.get("target", null)
	if not Unit.valid(t) or not t.is_targetable() or not t.visible_to(self):
		return true
	if not can_act() or madness_left > 0.0 or _disp_left > 0.0 or status.has("taunt") and status["taunt"].get("by", null) != t:
		return true
	if status.has("channel_root") or not cast_wait.is_empty() or recall_left > 0.0:
		return true
	if (is_player or remote_human) and attack_target != t:
		return true   # move order, stop or a new target
	var cfg = arena.balance["hero"].get("attack_windup", {})
	var tol = float(cfg.get("melee_tolerance", 0.8) if atk_range <= 3.0 else cfg.get("ranged_tolerance", 1.5))
	return distance_to(t) - t.radius > atk_range + tol


func _tick_windup(delta) -> void:
	var t = wind["target"]
	face_point(t.global_position)
	wind["left"] = float(wind["left"]) - delta
	if wind["left"] <= 0.0:
		wind = {}
		release_attack(t, true)


## The moment the attack leaves the hero: star-barrier check, damage roll and empowered-attack charge, then either a
## homing bolt (`travel`, ranged heroes) or the hit at once.
func release_attack(target, travel := false):
	_strike_fx(target)
	if SkillExtE.pre_attack(self, target):   # E: star barrier stops ranged shots; shadow step blink; ink-pool on-hit
		return
	var dmg = arena.structure_shot_damage(self, target) if kind == "tower" or kind == "throne" else atk
	var extra = null
	if not next_attack.is_empty():
		extra = next_attack.get("fx", null)
		next_attack["n"] -= 1
		if next_attack["n"] <= 0:
			next_attack = {}
	var bcfg = arena.balance["hero"].get("attack_bolt", {})
	if atk_range > float(bcfg.get("min_range", 3.0)):
		if kind == "hero":
			if travel:
				AttackBolt.launch(arena, self, target, dmg, extra, float(hero_data.get("bolt_speed", bcfg.get("speed", 22.0))))
				if arena.announcer != null:
					arena.announcer.hero_voice(self, "attack")
				return
		else:
			var beam_col = _color
			if kind == "tower":
				beam_col = TowerRings.color_for(arena.tower_threat(self, target))
			arena.spawn_beam(global_position, target.global_position, beam_col)
	land_attack(target, dmg, extra)
	if kind == "hero" and arena.announcer != null:
		arena.announcer.hero_voice(self, "attack")


## Every on-hit effect of one basic attack (called at once, or by AttackBolt on arrival).
func land_attack(target, dmg, extra = null):
	if not Unit.valid(target):
		return
	deal_damage(target, dmg)
	if target.status.has("brand"):
		Skills.consume_brand(self, target)
	if extra != null and Unit.valid(target):
		Skills.apply_enemy_fx(self, extra, target, 1.0 + arena.balance["hero"]["stat_per_level"] * (level - 1), {"origin": global_position})
	if kind == "hero":
		SkillExt.on_attack(self, target)   # meter / form split / ambush / disguise (skill primitives v4)
		SkillForm.on_attack(self, target)   # dual form: black flash / asura drain (v5)
		SkillExtF.on_attack(self, target)   # F: full-tide tentacle slam, giant-form cleave
		SkillExtG.on_attack(self, target)   # G: ECHO fragment from a hero hit
	_passive_on_attack(target)
	if not item_passives.is_empty() and Unit.valid(target):
		ItemPassives.on_attack(self, target)


func _passive_on_attack(target):
	var ps = hero_data.get("passive", null)
	if ps == null:
		return
	match ps["type"]:
		"nth_attack":
			passive_state["n"] = passive_state.get("n", 0) + 1
			if passive_state["n"] >= int(ps["n"]):
				passive_state["n"] = 0
				if Unit.valid(target):
					Skills.apply_enemy_fx(self, ps["fx"], target, 1.0 + arena.balance["hero"]["stat_per_level"] * (level - 1), {"origin": global_position})
				if ps.has("self_fx"):
					Skills.apply_self_fx(self, ps["self_fx"])
				if ps.has("pfx"):
					PixelFx.play(arena, ps["pfx"], target.global_position, {"height": 1.0, "scale": 0.8})
		"stacks":
			if passive_state.get("target", null) != target:
				passive_state["stacks"] = 0
				passive_state["target"] = target
			passive_state["stacks"] = mini(int(ps["max"]), passive_state.get("stacks", 0) + 1)
			passive_state["stack_left"] = ps.get("secs", 4.0)


## Called by the arena when this unit scores a kill (passives like cooldown refund / heal).
## `assist` true when called for a takedown assist: only passives with "assist": true react to those.
func on_scored_kill(victim, assist = false):
	SkillExtE.on_takedown(self, victim, assist)   # E: 墨魂 souls
	SkillExtF.on_takedown(self, victim, assist)   # F: a takedown under 拉莱耶的恩赐 cancels the debt
	if not item_passives.is_empty():
		ItemPassives.on_takedown(self, victim)
	var ps = hero_data.get("passive", null)
	if ps == null or ps["type"] != "on_kill" or (assist and not ps.get("assist", false)):
		return
	if ps.has("heal"):
		heal(ps["heal"])
	if ps.has("sanity"):
		change_sanity(ps["sanity"])
	if ps.has("cd_refund"):
		for sk in skills:
			sk["cd_left"] = maxf(0.0, sk["cd_left"] - ps["cd_refund"])
	if ps.has("shield"):
		shield += ps["shield"]
	if ps.has("speed"):
		add_status("haste", ps.get("speed_secs", 2.0), {"pct": ps["speed"]})


## Presses the hero passive's active key (e.g. 哈斯塔 千面剧场 disguise; SkillExt.activate_passive). Online clients send
## a `passive` command; the host does the work. Returns true when it fired.
func cast_passive(point = Vector3.ZERO):
	if puppet:
		arena.net_send({"t": "passive", "p": point})
		return true
	return SkillExt.activate_passive(self, point)


func cast_skill(idx, point):
	if puppet:
		arena.net_send({"t": "cast", "i": int(idx), "p": point})
		return true
	if not cast_wait.is_empty():
		return false   # already in an ultimate's cast time
	var ct = cast_time_of(idx)
	if ct > 0.0:
		return _begin_cast_wait(idx, point, ct)
	var ok = Skills.cast(self, idx, point)
	if ok:
		_after_cast(idx, point)
	return ok


func _after_cast(idx, point):
	cancel_windup()   # a skill cancels a basic-attack wind-up (its timer resets)
	cancel_recall()
	if arena.terrain != null:
		arena.terrain.reveal(self)
	if arena.net_tap.is_valid():
		arena.net_tap.call("anim", self, "cast", point)
	if idx == 3 and arena.announcer != null:
		arena.announcer.hero_voice(self, "ult")
	_cast = 0.45
	_atk_dir = 1.0 if point.x >= global_position.x else -1.0


## Cast time (seconds) of skill slot `idx`: the skill's `cast_time` (docs/skill-schema.md). 0 = fires at once.
## A recast half of a two-stage skill has none.
func cast_time_of(idx) -> float:
	if idx < 0 or idx >= skills.size():
		return 0.0
	var sl = skills[idx]
	if sl.get("recast_left", 0.0) > 0.0 and sl["data"].has("recast"):
		return 0.0
	return maxf(0.0, float(sl["data"].get("cast_time", 0.0)))


## True while an ultimate's cast time is running (the hero is rooted, the telegraph is showing).
func is_casting() -> bool:
	return not cast_wait.is_empty()


## Starts a cast time: checks the cast is possible now, roots the hero, shows the area telegraph (SkillVfx "tele",
## mirrored to online clients) and fires the skill when the time is up (_tick_cast_wait). Nothing is spent yet.
func _begin_cast_wait(idx, point, ct) -> bool:
	if not Skills.can_cast(self, idx) or _disp_left > 0.0:
		return false
	var sl = skills[idx]
	var sk = Skills.normalize(sl["data"])
	var cost = SkillExtE.cost(self, sk)
	if cost > 0.0 and sanity <= cost + 1.0:
		return false
	var tgt = null
	if str(sk.get("at", "self")) == "target":
		tgt = Skills.find_target(self, point, float(sk.get("range", 8.0)))
		if tgt == null:
			return false
		point = tgt.global_position
	cancel_windup()
	cancel_recall()
	if arena.terrain != null:
		arena.terrain.reveal(self)
	if status.has("stealth") and sk.get("breaks_stealth", true):
		status.erase("stealth")
	cast_wait = {"idx": idx, "point": point, "target": tgt, "left": ct, "total": ct}
	add_status("channel_root", ct + 0.05)
	face_point(point)
	_cast = maxf(0.45, ct + 0.2)
	_atk_dir = 1.0 if point.x >= global_position.x else -1.0
	if arena.net_tap.is_valid():
		arena.net_tap.call("anim", self, "cast", point)
	arena.audio.play("swing", global_position)
	_cast_telegraph(sl["data"], point, ct)
	return true


func _cast_telegraph(sk0, point, ct) -> void:
	var spec = SkillPreview.describe(self, sk0, point)
	var col = Color.html(str(sk0.get("vfx_color", "#ffffff")))
	var o = global_position
	o.y = 0.0
	var tele = {"center": spec["center"], "radius": maxf(0.6, float(spec.get("radius", 1.0))), "origin": o, "dir": spec["dir"], "dur": ct, "shape": "circle"}
	match str(spec.get("kind", "")):
		"cone":
			tele["shape"] = "cone"
			tele["radius"] = maxf(0.6, float(spec["length"]))
			tele["half"] = float(spec["angle"]) * 0.5
		"line":
			tele["shape"] = "line"
			tele["from"] = o
			tele["to"] = o + spec["dir"] * float(spec["length"])
			tele["width"] = float(spec["width"])
		"self":
			tele["center"] = o
	SkillVfx.play(arena, "tele", col, VfxStyle.decorate(tele, self, col))


func _cast_wait_broken() -> bool:
	if stun_left > 0.0 or status.has("silence") or status.has("fear") or status.has("stasis") or madness_left > 0.0:
		return true
	if status.has("taunt") or status.has("airborne") or status.has("banished") or _disp_left > 0.0:
		return true
	var t = cast_wait.get("target", null)
	return t != null and not Unit.valid(t)


func _tick_cast_wait(delta) -> void:
	var t = cast_wait.get("target", null)
	if t != null and Unit.valid(t):
		cast_wait["point"] = t.global_position
		face_point(t.global_position)
	cast_wait["left"] = float(cast_wait["left"]) - delta
	if cast_wait["left"] > 0.0:
		return
	var idx = int(cast_wait["idx"])
	var point = cast_wait["point"]
	cast_wait = {}
	status.erase("channel_root")
	if Skills.cast(self, idx, point):
		_after_cast(idx, point)


## Interrupts a running cast time. Nothing was spent; `by_cc` interruptions (stun / silence / knock...) still put the
## skill on (1 - match_balance hero.cast_time_cancel_refund) of its cooldown, a voluntary cancel costs nothing.
func cancel_cast_wait(by_cc := false) -> bool:
	if cast_wait.is_empty():
		return false
	var idx = int(cast_wait["idx"])
	cast_wait = {}
	status.erase("channel_root")
	_cast = 0.0
	if by_cc and idx >= 0 and idx < skills.size():
		var refund = clampf(float(arena.balance["hero"].get("cast_time_cancel_refund", 1.0)), 0.0, 1.0)
		var sl = skills[idx]
		sl["cd_left"] = maxf(float(sl["cd_left"]), Skills.cooldown_of(self, sl) * (1.0 - refund))
	arena.spawn_popup(global_position + Vector3(0, 3.0, 0), "施法被打断" if by_cc else "施法取消", Color(0.8, 0.8, 0.8))
	return true


## True while a channelled skill is being cast (the hero is rooted by it, or its zone is alive).
func is_channeling() -> bool:
	return channel_zone != null and is_instance_valid(channel_zone) and not channel_zone.is_queued_for_deletion()


## Aborts a channelled skill that is still running (there is no separate windup phase in the skill data: every
## skill releases at once, a channel is the only "cast in progress"). The skill's cooldown is refunded by
## match_balance.json hero.cancel_cd_refund (default 0.5 of the full cooldown). Returns true when something was
## cancelled. On an online client this sends a `cancel` command; the host does the real work.
func cancel_cast():
	if puppet:
		arena.net_send({"t": "cancel"})
		return true
	if cancel_cast_wait(false):
		return true
	if not is_channeling():
		return false
	var slot = channel_slot
	var zone = channel_zone
	channel_zone = null
	channel_slot = null
	var ok = zone.cancel_channel()
	if ok and slot != null:
		var cfg = arena.balance["hero"]
		var refund = clampf(float(cfg.get("cancel_cd_refund", 0.5)), 0.0, 1.0)
		var total = Skills.cooldown_of(self, slot)
		slot["cd_left"] = maxf(0.0, float(slot["cd_left"]) - total * refund)
	if ok:
		arena.spawn_popup(global_position + Vector3(0, 3.0, 0), "施法取消", Color(0.8, 0.8, 0.8))
	return ok


func _process(delta):
	if puppet:
		if arena != null and arena.running:
			arena.puppet_tick(self, delta)
			_update_visual(delta)
		return
	if arena == null or not arena.running or dead:
		return
	atk_timer = max(0.0, atk_timer - delta)
	stun_left = max(0.0, stun_left - delta)
	dmg_buff_left = max(0.0, dmg_buff_left - delta)
	speed_buff_left = max(0.0, speed_buff_left - delta)
	team_buff_left = max(0.0, team_buff_left - delta)
	_tick_status(delta)
	if dead:
		return
	velocity = (global_position - _prev_pos) / maxf(delta, 0.0001) if _prev_pos != Vector3.ZERO else Vector3.ZERO
	_prev_pos = global_position
	if _disp_left > 0.0:
		var step = minf(delta, _disp_left)
		_disp_left -= step
		global_position = SkillExt.disp_clamp(self, global_position + _disp_vel * step)   # phasing dashes ignore walls
	if life_left > 0.0:
		life_left -= delta
		if life_left <= 0.0:
			arena.remove_summon(self)
			return
	if kind == "hero":
		var cd_rate = 1.0 + minf(item_bonus["cdr"], float(arena.balance["hero"].get("cdr_cap", 0.4))) + (0.12 if status.has("clarity") else 0.0)
		for sp in spells:
			sp["cd_left"] = maxf(0.0, sp["cd_left"] - delta)
		_tick_recall(delta)
		if skill_points() > 0 and (remote_auto_learn if remote_human else (not is_player or Settings.get_value("auto_learn"))):
			auto_learn()
		for s in skills:
			s["cd_left"] = max(0.0, s["cd_left"] - delta * cd_rate * SkillExtG.cd_mult(self, s))   # G: ECHO fragments
			if s.get("recast_left", 0.0) > 0.0:
				s["recast_left"] -= delta
				if s["recast_left"] <= 0.0 and s.get("recast_pending", false):
					# recast window expired unused: start the real cooldown now
					s["recast_pending"] = false
					s["cd_left"] = Skills.cooldown_of(self, s)
		gold += arena.balance["hero"]["gold_per_sec"] * delta
		stats["gold_earned"] += arena.balance["hero"]["gold_per_sec"] * delta
		arena.tick_passive_xp(self, delta)
		_tick_sanity(delta)
		_tick_passive(delta)
		SkillExt.tick(self, delta)
		SkillExtE.tick(self, delta)   # E: star barrier, ink pools, souls, giants
		SkillExtF.tick(self, delta)   # F: abyss mark, stability regen, slime drops
		SkillExtG.tick(self, delta)   # G: AEGIS overclock / brace, RIFT rifts and lines, ECHO rule glyph / override end
		SkillForm.tick(self, delta)
		ItemPassives.tick(self, delta)
		var regen = item_bonus["hp_regen"] + base_stats.get("regen", 1.0) + SkillForm.regen_bonus(self)
		if team_buff_left > 0.0:
			regen += max_hp * arena.balance["boss"]["buff_regen_pct"]
		if arena.elapsed - last_hit_time > 5.0 or arena.near_base(self):
			regen += 2.0 + max_hp * 0.004
			if arena.near_base(self):
				regen += max_hp * 0.05
		if status.has("choke"):
			regen = 0.0   # F: 窒息 blocks regeneration too
		hp = min(max_hp, hp + regen * delta)
	_update_visual(delta)
	if kind == "hero":
		if not wind.is_empty() and _windup_broken():
			cancel_windup()
		if not cast_wait.is_empty() and _cast_wait_broken():
			cancel_cast_wait(true)
	if stun_left > 0.0 or status.has("stasis"):   # E stasis: hard lock (summoner cleanse still works)
		return
	if not cast_wait.is_empty():
		_tick_cast_wait(delta)   # rooted until the ultimate fires
		return
	if not wind.is_empty():
		_tick_windup(delta)   # stand still facing the target until the attack releases (AI holds still too)
		return
	_ticking = true
	_decide(delta)
	_ticking = false


## Orders / AI part of `_process` (taunt, fear, then the unit kind's brain). Attacks started here get a wind-up.
func _decide(delta):
	if status.has("taunt") and Skills.taunt_update(self, delta):
		return
	if status.has("fear"):
		var away = global_position - status["fear"].get("from", global_position)
		away.y = 0.0
		if away.length() < 0.1:
			away = Vector3(randf() - 0.5, 0, randf() - 0.5)
		global_position = arena.clamp_point(global_position + away.normalized() * current_speed() * 0.9 * delta)
		return
	match kind:
		"hero":
			if is_player or remote_human:
				_player_update(delta)
			else:
				HeroAI.update(self, delta)
		"minion", "ranged_minion", "super_minion", "cannon":
			MinionAI.update(self, delta)
		"summon":
			MinionAI.update_summon(self, delta)
		"tower", "seal", "throne":
			_tower_update()
		"camp", "boss", "beast":
			_monster_update(delta)


func _tick_passive(delta):
	var ps = hero_data.get("passive", null)
	if ps == null:
		return
	match ps["type"]:
		"stacks":
			if passive_state.get("stacks", 0) > 0:
				passive_state["stack_left"] = passive_state.get("stack_left", 0.0) - delta
				if passive_state["stack_left"] <= 0.0:
					passive_state["stacks"] = 0
		"aura":
			passive_state["tick"] = passive_state.get("tick", 0.0) - delta
			if passive_state["tick"] <= 0.0:
				passive_state["tick"] = 0.5
				for u in arena.units:
					if u.dead or u.kind != "hero":
						continue
					if distance_to(u) > ps["radius"]:
						continue
					if u.team == team:
						if ps.has("ally_sanity"):
							u.change_sanity(ps["ally_sanity"] * 0.5)
						if ps.has("ally_reduce") and u != self:
							u.add_status("reduce", 0.7, {"pct": ps["ally_reduce"]})
						if ps.has("self_reduce") and u == self:
							u.add_status("reduce", 0.7, {"pct": ps["self_reduce"]})
					elif ps.has("enemy_sanity"):
						u.change_sanity(-ps["enemy_sanity"] * 0.5)
		"low_hp":
			passive_state["cd"] = maxf(0.0, passive_state.get("cd", 0.0) - delta)
			if passive_state["cd"] <= 0.0 and hp / max_hp < ps["below"]:
				passive_state["cd"] = ps["cd"]
				Skills.apply_self_fx(self, ps["self_fx"])
				arena.spawn_popup(global_position + Vector3(0, 3.0, 0), ps.get("text", "触发"), Color(1, 0.9, 0.4))


func _tick_sanity(delta):
	if not uses_sanity:   # no sanity in this kit: keep it full so no low-sanity effect or madness can ever apply
		sanity = sanity_cap()
		madness_left = 0.0
		frenzy_left = 0.0
		return
	var s = arena.balance["sanity"]
	if madness_left > 0.0:
		madness_left -= delta
		if madness_left <= 0.0:
			sanity = s["regen_after_madness"]
			frenzy_left = s["frenzy_secs"]
		return
	if frenzy_left > 0.0:
		frenzy_left -= delta
	var rate = s["regen_base"] + item_bonus["sanity_regen"]
	if arena.near_friendly_light(self):
		rate += s["regen_near_tower"]
	if arena.near_boss(self):
		rate -= s["drain_near_boss"]
	rate -= arena.dark_drain(self)
	if status.has("clarity"):
		rate += 3.0
	sanity = clamp(sanity + rate * delta, 0.0, sanity_cap())
	if sanity <= 0.0:
		_enter_madness()


func _update_visual(delta):
	# Off-screen or fogged units skip shader/bar updates (big saving with 60+ units).
	if team != arena.player_team and team != -1 and not seen and kind != "tower" and kind != "seal" and kind != "throne":
		_visual_skipped = true
		return
	if arena.cam_focus.distance_squared_to(global_position) > 2025.0:
		_visual_skipped = true
		return
	if _visual_skipped:
		_visual_skipped = false
		_last_pos = global_position
		if _anim != null:
			_anim.resync()
	var key = "n"
	var state_color = Color.WHITE
	var amount = 0.0
	if _flash > 0.0:
		_flash -= delta
		key = "f"
		amount = 0.85
	elif madness_left > 0.0:
		key = "m"
		state_color = Color(0.6, 0.1, 0.7)
		amount = 0.6
	elif frenzy_left > 0.0:
		key = "r"
		state_color = Color(1, 0.1, 0.1)
		amount = 0.5
	elif stun_left > 0.0:
		key = "s"
		state_color = Color(1, 1, 0.3)
		amount = 0.5
	elif status.has("slow"):
		key = "l"
		state_color = Color(0.5, 0.8, 1.0)
		amount = 0.35
	elif status.has("root") or status.has("silence"):
		key = "o"
		state_color = Color(0.6, 0.9, 0.5)
		amount = 0.3
	var alpha = 1.0
	if kind == "hero" and team == arena.player_team and arena.terrain != null and arena.terrain.in_bush(self):
		alpha = 0.55   # allies standing in a bush look translucent
	var stealthed = status.has("stealth")
	if stealthed:
		var seen = team == arena.player_team or visible_to(arena.player)
		alpha = 0.4 if seen else 0.0
		if _bar_root != null:
			_bar_root.visible = seen
	elif _bar_root != null and not _bar_root.visible:
		_bar_root.visible = true
	SkillExt.visual_tick(self)   # disguise look for the local viewer
	SkillForm.visual_tick(self)   # dual-form sprite (v5)
	if stun_left > 0.0 and fmod(_anim_time, 0.9) < delta:
		PixelFx.play(arena, "stunned", global_position, {"height": _sprite_h + 0.3, "scale": 0.5, "minor": true})
	if team != arena.player_team and team != -1 and kind in ["hero", "minion", "ranged_minion", "super_minion", "cannon", "summon"] and not dead:
		visible = seen
	if _sprite != null:
		var tc = Color.WHITE.lerp(state_color, amount * (0.0 if key == "f" else 1.0))
		tc.a = alpha
		_sprite_mat.set_shader_parameter("tint", tc)
	if key != _state_key and _model != null:
		_state_key = key
		for m in _model["mats"]:
			if m["tint"]:
				m["mat"].albedo_color = m["base"].lerp(state_color, amount)
	_animate(delta)
	_update_bar(delta)


func _animate_sprite(delta):
	## Puppet-rig animation: UnitAnim polls velocity / _swing / _cast / _hit / stun / recall and drives the shader.
	_anim_time += delta
	if vis_hold > 0.0:   # hit stop: the pose (rig + sheet frame) stays put, the game itself runs on
		vis_hold -= delta
		if vis_hold <= 0.0 and _anim != null:
			_anim.hold_end()
		return
	if _anim != null:
		_anim.update(delta)


## Hit stop (visual only): holds the sprite pose for `secs`; `flash` also keeps the hit flash on that long.
func hold_visual(secs: float, flash := false) -> void:
	vis_hold = maxf(vis_hold, secs)
	if flash:
		_flash = maxf(_flash, secs)


## Death hook (visual only): hands the sprite over to a detached death ghost before the arena hides / frees us.
func _anim_on_died(_unit, killer):
	if _anim != null:
		_anim.on_died(killer)


func _animate(delta):
	if _sprite != null:
		_animate_sprite(delta)
		return
	if _model == null:
		return
	if _anim_time == 0.0:
		_last_pos = global_position
	_anim_time += delta
	var g = _model["groups"]
	var moved = (global_position - _last_pos).length() / max(delta, 0.0001)
	_last_pos = global_position
	var moving = clamp(moved / max(speed, 0.1), 0.0, 1.5)
	_walk_phase += moved * delta * 2.2
	var swing_a = sin(_walk_phase) * 0.7 * min(moving, 1.0)
	if g.has("leg_l"):
		g["leg_l"].rotation.x = swing_a
		g["leg_r"].rotation.x = -swing_a
		g["arm_l"].rotation.x = -swing_a * 0.8
		var arm = swing_a * 0.8
		if _swing > 0.0:
			_swing = max(0.0, _swing - delta)
			arm = -1.7 * sin(PI * (1.0 - _swing / 0.3))
		g["arm_r"].rotation.x = arm
	_model["root"].position.y = abs(sin(_walk_phase)) * 0.06 * min(moving, 1.0)
	for name in g.keys():
		if name.begins_with("spin"):
			g[name].rotation.y += delta * 1.6
		elif name == "flame":
			var f = 1.0 + 0.12 * sin(_anim_time * 17.0) + 0.08 * sin(_anim_time * 29.0)
			g[name].scale = Vector3(f, 2.0 - f, f)


func _player_update(delta):
	if madness_left > 0.0:
		madness_move(delta)
		return
	if status.has("channel_root"):
		return
	if attack_target != null and not Unit.valid(attack_target):
		attack_target = null
	if attack_target != null and not attack_target.visible_to(self):
		attack_target = null
	if attack_target == null and amove_point != null:
		attack_target = AttackMove.acquire(self)   # attack-move: the first enemy in range on the way
	if attack_target != null:
		if in_reach(attack_target):
			face_point(attack_target.global_position)
			try_attack(attack_target)
		else:
			move_toward_point(attack_target.global_position, delta)
	elif move_target != null:
		if move_toward_point(move_target, delta):
			move_target = null
	elif amove_point != null:
		if move_toward_point(amove_point, delta):
			amove_point = null


func _tower_update():
	if kind == "seal":
		return
	var target = arena.nearest_enemy(self, atk_range + 1.0, false, "minion")
	tower_target = target
	if target != null and try_attack(target):
		# structure cadence (docs/towers.md): heroes are shot every hero_atk_cd, everything else every atk_cd
		atk_timer = arena.structure_shot_interval(self, target) * attack_interval() / maxf(atk_cd, 0.01)


func _monster_update(delta):
	var leash = arena.balance["camp"]["leash"] if kind == "camp" else 12.0
	var target = null
	if Unit.valid(last_attacker) and last_attacker.global_position.distance_to(home) < leash + 4.0:
		target = last_attacker
		if target.kind == "summon" and Unit.valid(target.summon_owner):
			target = target.summon_owner
	else:
		last_attacker = null
		var near = arena.nearest_enemy(self, 4.0, false)
		if near != null and near.kind == "hero":
			target = near
	if target != null and global_position.distance_to(home) < leash + 2.0:
		if in_reach(target):
			try_attack(target)
		else:
			move_toward_point(target.global_position, delta)
	else:
		last_attacker = null
		if move_toward_point(home, delta):
			hp = min(max_hp, hp + max_hp * 0.2 * delta)
