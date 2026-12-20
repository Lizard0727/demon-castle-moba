class_name NetSnapshot
extends RefCounted
## Compact world snapshot (host -> clients, ~15 Hz, unreliable ordered). See docs/netplay.md for the byte layout.
##
## Layout (before zstd): u32 seq | f32 elapsed | var globals | u16 unit_count | per unit:
##   u16 net_id | i16 x*100 | i16 z*100 | u8 rot | f32 hp | f32 max_hp | u16 flags | [f32 shield, only when F_SHIELD]
## `globals` is a Dictionary: team scores, neutral timers, buff timers and one detail Dictionary per hero
## (level, gold, items, skill levels / cooldowns, statuses, stats).

const F_DEAD := 1
const F_STUN := 2
const F_SLOW := 4
const F_ROOT := 8
const F_SILENCE := 16
const F_STEALTH := 32
const F_FEAR := 64
const F_MADNESS := 128
const F_FRENZY := 256
const F_RECALL := 512
const F_SHIELD := 1024


static func unit_flags(u) -> int:
	var f = 0
	if u.dead:
		f |= F_DEAD
	if u.stun_left > 0.0:
		f |= F_STUN
	if u.status.has("slow"):
		f |= F_SLOW
	if u.status.has("root"):
		f |= F_ROOT
	if u.status.has("silence"):
		f |= F_SILENCE
	if u.status.has("stealth"):
		f |= F_STEALTH
	if u.status.has("fear"):
		f |= F_FEAR
	if u.madness_left > 0.0:
		f |= F_MADNESS
	if u.frenzy_left > 0.0:
		f |= F_FRENZY
	if u.recall_left > 0.0:
		f |= F_RECALL
	if u.shield > 0.0:
		f |= F_SHIELD
	return f


static func hero_detail(h) -> Dictionary:
	var sp = []
	for s in h.spells:
		sp.append(snappedf(float(s["cd_left"]), 0.05))
	var sk = []
	for s in h.skills:
		sk.append([int(s.get("level", 0)), snappedf(float(s["cd_left"]), 0.05), snappedf(float(s.get("recast_left", 0.0)), 0.05), bool(s.get("recast_pending", false))])
	var items = []
	for it in h.items:
		items.append(str(it["id"]))
	var st = {}
	for k in h.status.keys():
		st[k] = snappedf(float(h.status[k].get("left", 1.0)), 0.1)
	var stats = {}
	for k in h.stats.keys():
		stats[k] = h.stats[k]
	return {"s": h.slot, "lv": h.level, "xp": h.xp, "gold": h.gold, "sh": h.shield, "san": h.sanity, "mad": h.madness_left,
		"fr": h.frenzy_left, "stun": h.stun_left, "resp": h.respawn_left, "rec": h.recall_left, "sp": sp, "sk": sk, "it": items, "st": st, "stats": stats,
		"db": h.dmg_buff_left, "tb": h.team_buff_left, "sb": h.speed_buff_left, "scc": h.skill_cast_count, "pz": SkillExt.net_state(h), "pe": SkillExtE.net_state(h),
		"ro": str(h.rune_info.get("lane", ""))}   # 铭文徽记: the lane whose rune the hero uses (clients re-resolve it)


## `team` >= 0: anti-maphack. Enemy units outside that team's vision are left out of the unit list and only their ids
## go into g["hid"], so the client keeps the puppet but learns neither position nor hp.
static func encode(arena, seq: int, team: int = -1) -> PackedByteArray:
	var sb = StreamPeerBuffer.new()
	sb.put_u32(seq)
	sb.put_float(arena.elapsed)
	var slots = []
	for s in arena.slots:
		slots.append([float(s["timer"]), (s["unit"].net_id if is_instance_valid(s["unit"]) else -1)])
	var details = []
	for h in arena.heroes:
		details.append(hero_detail(h))
	var g = {"tk": arena.team_kills, "tt": arena.team_towers, "td": arena.team_dragons, "tb": arena.team_bosses,
		"ta": arena.team_altars, "tg": arena.team_gold_totals(),
		"bs": [arena.beast_stacks[0], arena.beast_stacks[1]], "em": [arena.empower_left[0], arena.empower_left[1]],
		"dt": arena.dark_tide_left, "wc": arena.wave_count, "fb": arena.first_blood_slot, "sl": slots, "h": details}
	var list = []
	var hid = []
	var sight = arena.sight_list(team) if team >= 0 else []
	for u in arena.units:
		if is_instance_valid(u):
			if team >= 0 and not u.dead and not arena.seen_by(u, team, sight):
				hid.append(u.net_id)
			else:
				list.append(u)
	if team >= 0:
		g["hid"] = hid
	sb.put_var(g)
	sb.put_u16(list.size())
	for u in list:
		var p = u.global_position
		sb.put_u16(u.net_id)
		sb.put_16(clampi(int(round(p.x * 100.0)), -32760, 32760))
		sb.put_16(clampi(int(round(p.z * 100.0)), -32760, 32760))
		sb.put_u8(int(fposmod(u.rotation.y, TAU) / TAU * 255.0))
		sb.put_float(u.hp)
		sb.put_float(u.max_hp)
		var fl = unit_flags(u)
		sb.put_u16(fl)
		if fl & F_SHIELD:
			sb.put_float(u.shield)   # overhead shield segment for minions / towers too (heroes also send it in their detail)
	var raw = sb.data_array
	var out = PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


## Returns {seq, elapsed, g, units: [[id, x, z, rot, hp, max_hp, flags, shield], ...]} or {} for a malformed packet.
static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 8:
		return {}
	var raw_size = bytes.decode_u32(0)
	if raw_size <= 0 or raw_size > 4000000:
		return {}
	var raw = bytes.slice(4).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return {}
	var sb = StreamPeerBuffer.new()
	sb.data_array = raw
	var seq = sb.get_u32()
	var elapsed = sb.get_float()
	var g = sb.get_var()
	if not (g is Dictionary):
		return {}
	var n = sb.get_u16()
	var units = []
	for _i in n:
		var id = sb.get_u16()
		var x = sb.get_16() / 100.0
		var z = sb.get_16() / 100.0
		var rot = sb.get_u8() / 255.0 * TAU
		var hp = sb.get_float()
		var mhp = sb.get_float()
		var fl = sb.get_u16()
		var sh = sb.get_float() if fl & F_SHIELD else 0.0
		units.append([id, x, z, rot, hp, mhp, fl, sh])
	return {"seq": seq, "elapsed": elapsed, "g": g, "units": units}
