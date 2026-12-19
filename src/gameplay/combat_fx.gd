class_name CombatFx
extends RefCounted
## Basic-attack and hit-feedback visuals: melee swing arcs, ranged tracers + muzzle flash, damage-type tinted impacts, hit-stop for big
## skill hits. Cosmetic only. Network: the host mirrors attacks through the existing "anim" / "beam" / "px" / "svfx" taps, clients call
## melee_swing from their own "anim" handler, so nothing here taps by itself.

static var _last_swing := {}   # unit instance id -> arena.elapsed of the last arc (throttle)


## Small sweeping arc in front of a melee attacker, tinted with the hero accent (steel white for non-heroes).
static func melee_swing(arena, u, target_pos: Vector3) -> void:
	if Settings.vfx_quality() == 0 and u.kind != "hero":
		return
	if u.kind != "hero" and u.kind != "summon":
		return   # minion / camp swings would flood a lane fight
	var id = u.get_instance_id()
	var now = float(arena.elapsed)
	if now - float(_last_swing.get(id, -9.0)) < VfxStyle.cap("melee_arc_min_interval", 0.12):
		return
	_last_swing[id] = now
	var d = target_pos - u.global_position
	d.y = 0.0
	if d.length() < 0.05:
		return
	var dir = d.normalized()
	var base: Color = u._color if "_color" in u else Color(0.85, 0.9, 1.0)
	var acc = VfxStyle.accent_of(u, base)
	var steel = Color(0.82, 0.88, 0.98)
	var col = steel.lerp(acc, 0.35) if u.default_dmg_type() == "phys" else base.lerp(acc, 0.5)
	var flip = 1.0 if (int(now * 10.0) % 2 == 0) else -1.0   # alternate sweep direction so a combo reads as left-right
	var yaw = atan2(dir.x, dir.z)
	var pos = u.global_position + dir * 0.9 + Vector3(0, 1.0, 0)
	var r = clampf(u.atk_range * 0.55 + 0.7, 1.3, 2.2)
	SkillVfx.swipe(arena, pos, yaw, r, col, acc, flip)


## Ranged attack / tower shot: thin glowing tracer with a muzzle flare and an impact flare.
static func tracer(arena, a: Vector3, b: Vector3, color: Color) -> void:
	var from = Vector3(a.x, 1.2, a.z)
	var to = Vector3(b.x, 1.2, b.z)
	var d = to - from
	if d.length() < 0.05:
		return
	SkillVfx.tracer(arena, from, to, color)


## Impact feedback for one hit: particles tinted by damage type on heroes (the pixel hit sprite is tinted by the caller via impact_tint).
static func impact(arena, target, dmg_type: String, source, amount: float) -> void:
	if target.kind != "hero" or amount < 1.0:
		return
	var c = VfxStyle.impact(dmg_type, source)
	var big = amount >= 100.0
	SkillVfx.play(arena, "spark", c["edge"], {"center": target.global_position, "core": c["core"], "amount": 1.6 if big else 1.0})


static func impact_tint(dmg_type: String, source) -> Color:
	var c = VfxStyle.impact(dmg_type, source)
	return c["edge"].lerp(Color.WHITE, 0.45)


## Hit stop for the local player's own hits (setting 命中停顿 `hit_stop`, on by default; off on low effect quality).
## Visual only: the simulation never slows (Engine.time_scale is not touched, so bots, towers, cooldowns and online
## clients run on). For `secs` the player's sprite pose and the struck `target`'s pose + hit flash are held
## (Unit.hold_visual) and the camera kick is held at its peak (Arena.hold_kick).
static func hit_stop(arena, secs: float, target = null) -> void:
	if arena == null or not is_instance_valid(arena) or arena.finished or secs <= 0.0:
		return
	if Settings.vfx_quality() == 0 or not bool(Settings.get_value("hit_stop")):
		return
	var pl = arena.player
	if pl != null and is_instance_valid(pl) and pl.has_method("hold_visual"):
		pl.hold_visual(secs, false)
	if target != null and is_instance_valid(target) and target != pl and target.has_method("hold_visual"):
		target.hold_visual(secs, true)
	if arena.has_method("hold_kick"):
		arena.hold_kick(secs)
