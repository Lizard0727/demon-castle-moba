class_name Unit
extends Node3D
## A combatant on the arena: hero, minion, tower, throne, camp monster or boss.
## All tuning numbers come from assets/data (see docs/data-schema.md).

signal died(unit, killer)

var kind = "minion"   # hero, minion, ranged_minion, tower, throne, camp, boss
var team = 0          # 0 defenders (left), 1 invaders (right), -1 neutral
var is_player = false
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
var last_attacker = null

# Hero state
var hero_data = {}
var level = 1
var xp = 0.0
var gold = 0.0
var items = []
var skills = []
var sanity = 100.0
var madness_left = 0.0
var frenzy_left = 0.0
var respawn_left = 0.0
var move_target = null
var attack_target = null
var kills = 0
var base_stats = {}
var item_bonus = {"hp": 0.0, "atk": 0.0, "speed": 0.0, "sanity_regen": 0.0, "skill_dmg": 0.0, "lifesteal": 0.0}

# Timers and buffs
var atk_timer = 0.0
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
var _madness_dir = Vector3.ZERO
var _madness_timer = 0.0
var _bar_width = 1.6
var _bar_root = null     # bars/labels counter-rotated so they ignore the unit's facing
var _sprite = null       # Sprite3D painted character (preferred over the primitive model)
var _sprite_h = 2.0
var _model = null        # ModelBuilder result {root, groups, mats}
var _walk_phase = 0.0
var _swing = 0.0
var _last_pos = Vector3.ZERO
var _state_key = ""
var _anim_time = 0.0


static func valid(u):
	return u != null and is_instance_valid(u) and not u.dead


func setup_hero(data, p_team, p_is_player, p_arena):
	kind = "hero"
	hero_data = data
	team = p_team
	is_player = p_is_player
	arena = p_arena
	unit_name = data["cls"]
	base_stats = {"hp": data["hp"], "atk": data["atk"], "speed": data["speed"], "range": data["range"], "atk_cd": data["atk_cd"]}
	for s in data["skills"]:
		skills.append({"data": s, "cd_left": 0.0})
	gold = arena.balance["match"]["start_gold"]
	sanity = arena.balance["sanity"]["max"]
	radius = 0.6
	recalc_stats()
	hp = max_hp
	var c = data["color"]
	_build_visual(Color(c[0], c[1], c[2]), Vector3(1.0, 1.8, 1.0), true)


func setup_simple(p_kind, p_team, stats, p_arena, color, size, show_name):
	kind = p_kind
	team = p_team
	arena = p_arena
	max_hp = stats["hp"]
	hp = max_hp
	atk = stats.get("atk", 0.0)
	atk_range = stats.get("range", 0.0)
	atk_cd = stats.get("atk_cd", 1.0)
	speed = stats.get("speed", 0.0)
	reward_gold = stats.get("gold", 0.0)
	reward_xp = stats.get("xp", 0.0)
	radius = size.x * 0.5
	_build_visual(color, size, show_name)


func recalc_stats():
	var per = arena.balance["hero"]["stat_per_level"]
	var mult = 1.0 + per * (level - 1)
	var old_max = max_hp
	max_hp = (base_stats["hp"] + item_bonus["hp"]) * mult
	atk = (base_stats["atk"] + item_bonus["atk"]) * mult
	speed = base_stats["speed"] + item_bonus["speed"]
	atk_range = base_stats["range"]
	atk_cd = base_stats["atk_cd"]
	hp = min(max_hp, hp + max(0.0, max_hp - old_max))


func buy_item(item):
	if items.size() >= 6 or gold < item["cost"]:
		return false
	gold -= item["cost"]
	items.append(item)
	for k in item_bonus.keys():
		if item.has(k):
			item_bonus[k] += item[k]
	recalc_stats()
	return true


func _build_visual(color, size, show_name):
	_color = color
	var key = hero_data["id"] if kind == "hero" else kind
	var specs = GameData.models()
	if specs.has(key) and specs[key].has("sprite"):
		var sp = specs[key]
		_sprite_h = sp["height"]
		size.y = _sprite_h
		_sprite = Sprite3D.new()
		_sprite.texture = load(sp["sprite"])
		_sprite.pixel_size = _sprite_h / float(_sprite.texture.get_height())
		_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
		_sprite.shaded = false
		_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_sprite.position = Vector3(0, _sprite_h * 0.5, 0)
		add_child(_sprite)
		if sp.has("light"):
			var lc = sp["light"]
			var l = OmniLight3D.new()
			l.light_color = Color.html(lc["c"])
			l.light_energy = lc["energy"]
			l.omni_range = lc["range"]
			l.position = Vector3(0, lc["y"], 0.3)
			add_child(l)
	elif specs.has(key):
		var spec = specs[key]
		var tc = Color(0.8, 0.3, 0.9)
		if team != -1:
			tc = Color(0.35, 0.6, 1.0) if team == arena.player_team else Color(1.0, 0.3, 0.3)
		_model = ModelBuilder.build(spec, tc)
		_model["root"].scale = Vector3.ONE * (size.y / spec["h"])
		add_child(_model["root"])
	if kind == "hero" or kind == "minion" or kind == "ranged_minion":
		var disc = MeshInstance3D.new()
		var dc = CylinderMesh.new()
		var dr = 0.8 if kind == "hero" else 0.5
		dc.top_radius = dr
		dc.bottom_radius = dr
		dc.height = 0.03
		disc.mesh = dc
		var dm = StandardMaterial3D.new()
		dm.albedo_color = Color(0.35, 0.6, 1.0, 0.5) if team == arena.player_team else Color(1.0, 0.3, 0.3, 0.5)
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		disc.material_override = dm
		disc.position = Vector3(0, 0.04, 0)
		add_child(disc)
	var top = size.y + 0.7
	_bar_root = Node3D.new()
	add_child(_bar_root)
	_bar_width = max(1.6, size.x * 1.4)
	var bg = MeshInstance3D.new()
	var bg_quad = QuadMesh.new()
	bg_quad.size = Vector2(_bar_width, 0.16)
	bg.mesh = bg_quad
	bg.material_override = _bar_material(Color(0, 0, 0, 0.7), 0)
	bg.position = Vector3(0, top, 0)
	_bar_root.add_child(bg)
	_fg_mesh = QuadMesh.new()
	_fg_mesh.size = Vector2(_bar_width, 0.16)
	_fg_mesh.center_offset = Vector3(_bar_width * 0.5, 0, 0)
	var fg = MeshInstance3D.new()
	fg.mesh = _fg_mesh
	var bar_color = Color(0.7, 0.3, 0.9)
	if team != -1:
		bar_color = Color(0.25, 0.8, 0.35) if team == arena.player_team else Color(0.85, 0.2, 0.2)
	fg.material_override = _bar_material(bar_color, 1)
	fg.position = Vector3(-_bar_width * 0.5, top, 0.0)
	_bar_root.add_child(fg)
	if is_player:
		var ring = MeshInstance3D.new()
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.9
		cyl.bottom_radius = 0.9
		cyl.height = 0.03
		ring.mesh = cyl
		var ring_mat = StandardMaterial3D.new()
		ring_mat.albedo_color = Color(0.3, 0.9, 1.0, 0.55)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.material_override = ring_mat
		ring.position = Vector3(0, 0.06, 0)
		add_child(ring)
	if show_name:
		var label = Label3D.new()
		label.text = unit_name
		label.font = load(GameData.FONT_PATH)
		label.font_size = 26
		label.pixel_size = 0.01
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.position = Vector3(0, top + 0.45, 0)
		_bar_root.add_child(label)


func _bar_material(color, priority):
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	m.render_priority = priority
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _update_bar():
	_bar_root.rotation.y = -rotation.y
	var ratio = clamp(hp / max_hp, 0.0, 1.0)
	_fg_mesh.size = Vector2(_bar_width * ratio + 0.001, 0.16)
	_fg_mesh.center_offset = Vector3(_bar_width * ratio * 0.5, 0, 0)


func is_targetable():
	if dead:
		return false
	if shielded_by == null:
		return true
	if not is_instance_valid(shielded_by):
		return true
	return shielded_by.dead


func get_damage_mult():
	var m = 1.0
	if dmg_buff_left > 0.0:
		m *= dmg_buff_mult
	if frenzy_left > 0.0:
		m *= arena.balance["sanity"]["frenzy_dmg"]
	if team_buff_left > 0.0:
		m *= arena.balance["boss"]["buff_dmg"]
	return m


func current_speed():
	if speed_buff_left > 0.0:
		return speed * speed_buff_mult
	return speed


func deal_damage(target, amount):
	var total = amount * get_damage_mult()
	target.take_damage(total, self)
	if item_bonus["lifesteal"] > 0.0:
		heal(total * item_bonus["lifesteal"])


func take_damage(amount, source):
	if dead or not is_targetable():
		return
	if shield > 0.0:
		var absorbed = min(shield, amount)
		shield -= absorbed
		amount -= absorbed
	hp -= amount
	last_attacker = source
	_flash = 0.1
	arena.spawn_blood(self, 6 if kind == "hero" else 3, false)
	if is_player:
		arena.shake(min(0.4, amount / max_hp * 3.0 + 0.05))
	if amount >= 1.0 and (kind == "hero" or amount >= 60.0):
		arena.spawn_popup(global_position + Vector3(0, 2.6, 0), str(int(amount)), Color(1.0, 0.85, 0.5))
	if hp <= 0.0:
		hp = 0.0
		dead = true
		died.emit(self, source)


func heal(amount):
	if dead:
		return
	hp = min(max_hp, hp + amount)


func change_sanity(delta):
	if kind != "hero" or dead or madness_left > 0.0:
		return
	sanity = clamp(sanity + delta, 0.0, arena.balance["sanity"]["max"])
	if sanity <= 0.0:
		_enter_madness()


func _enter_madness():
	madness_left = arena.balance["sanity"]["madness_secs"]
	move_target = null
	attack_target = null
	arena.spawn_popup(global_position + Vector3(0, 3.2, 0), "疯狂!", Color(0.85, 0.2, 0.9))


func revive(pos):
	dead = false
	visible = true
	hp = max_hp
	shield = 0.0
	sanity = 60.0
	madness_left = 0.0
	frenzy_left = 0.0
	stun_left = 0.0
	move_target = null
	attack_target = null
	global_position = pos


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
	var d = p - global_position
	d.y = 0.0
	var dist = d.length()
	var step = current_speed() * delta
	if dist <= step:
		global_position = arena.clamp_point(Vector3(p.x, 0, p.z))
		return true
	face_point(p)
	global_position = arena.clamp_point(global_position + d.normalized() * step)
	return false


func madness_move(delta):
	_madness_timer -= delta
	if _madness_timer <= 0.0:
		_madness_timer = 0.6
		var a = randf() * TAU
		_madness_dir = Vector3(cos(a), 0, sin(a))
	global_position = arena.clamp_point(global_position + _madness_dir * current_speed() * 0.6 * delta)


func try_attack(target):
	if atk_timer > 0.0 or stun_left > 0.0 or not in_reach(target):
		return false
	atk_timer = atk_cd
	_swing = 0.3
	face_point(target.global_position)
	deal_damage(target, atk)
	if atk_range > 3.0:
		arena.spawn_beam(global_position, target.global_position, _color)
	return true


func cast_skill(idx, point):
	return Skills.cast(self, idx, point)


func _process(delta):
	if arena == null or not arena.running or dead:
		return
	atk_timer = max(0.0, atk_timer - delta)
	stun_left = max(0.0, stun_left - delta)
	dmg_buff_left = max(0.0, dmg_buff_left - delta)
	speed_buff_left = max(0.0, speed_buff_left - delta)
	team_buff_left = max(0.0, team_buff_left - delta)
	if kind == "hero":
		for s in skills:
			s["cd_left"] = max(0.0, s["cd_left"] - delta)
		gold += arena.balance["hero"]["gold_per_sec"] * delta
		_tick_sanity(delta)
	_update_visual(delta)
	if stun_left > 0.0:
		return
	match kind:
		"hero":
			if is_player:
				_player_update(delta)
			else:
				HeroAI.update(self, delta)
		"minion", "ranged_minion":
			MinionAI.update(self, delta)
		"tower":
			_tower_update()
		"camp", "boss":
			_monster_update(delta)


func _tick_sanity(delta):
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
	if arena.in_dark(self):
		rate -= s["drain_dark"]
	sanity = clamp(sanity + rate * delta, 0.0, s["max"])
	if sanity <= 0.0:
		_enter_madness()


func _update_visual(delta):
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
	if _sprite != null:
		_sprite.modulate = Color.WHITE.lerp(state_color, amount)
	if key != _state_key and _model != null:
		_state_key = key
		for m in _model["mats"]:
			if m["tint"]:
				m["mat"].albedo_color = m["base"].lerp(state_color, amount)
	_animate(delta)
	_update_bar()


func _animate_sprite(delta):
	if _anim_time == 0.0:
		_last_pos = global_position
	_anim_time += delta
	var moved = (global_position - _last_pos).length() / max(delta, 0.0001)
	_last_pos = global_position
	var moving = clamp(moved / max(speed, 0.1), 0.0, 1.0)
	_walk_phase += moved * delta * 2.4
	var hop = abs(sin(_walk_phase)) * 0.16 * moving
	var idle = sin(_anim_time * 2.0) * 0.02
	var sx = 1.0
	var sy = 1.0 + idle
	if _swing > 0.0:
		_swing = max(0.0, _swing - delta)
		var k = sin(PI * (1.0 - _swing / 0.3))
		sx = 1.0 + 0.18 * k
		sy = 1.0 - 0.1 * k
	_sprite.position.y = _sprite_h * 0.5 * sy + hop
	_sprite.scale = Vector3(sx, sy, 1.0)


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
	if attack_target != null and not Unit.valid(attack_target):
		attack_target = null
	if attack_target != null:
		if in_reach(attack_target):
			face_point(attack_target.global_position)
			try_attack(attack_target)
		else:
			move_toward_point(attack_target.global_position, delta)
	elif move_target != null:
		if move_toward_point(move_target, delta):
			move_target = null


func _tower_update():
	var target = arena.nearest_enemy(self, atk_range + 1.0, false, "minion")
	if target != null:
		try_attack(target)


func _monster_update(delta):
	var leash = arena.balance["camp"]["leash"]
	var target = null
	if Unit.valid(last_attacker) and last_attacker.global_position.distance_to(home) < leash + 4.0:
		target = last_attacker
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
