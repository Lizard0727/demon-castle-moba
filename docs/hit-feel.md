# Hit feel and impact sounds

`src/gameplay/juice.gd` (class `Juice`) adds cosmetic feedback on top of `CombatFx` / `SkillVfx`. It never reads or
changes combat state. Ideas come from Juicee (MIT, github.com/Kelpekk/Juicee); the code is our own.

## What it does
- **Every hit** (`Unit.take_damage`, and `ClientArena` when a puppet's hp drops online): the painted sprite is knocked
  back a little and springs back. Hits that involve a hero, a jungle monster, a building or the local player also get
  sparks flying away from the attacker and a short flash. Minion-only fights only get the small knockback.
- **The local player's own hits**: camera kick along the hit direction, a trauma-style shake on big hits, and a hit stop
  (45 ms, 85 ms on big hits; not on minions), see below.
- **Skill extras** (`Juice.on_vfx`, called at the end of `SkillVfx.play`, so online clients draw them from the mirrored
  `svfx` event with no extra traffic):
  - `slash`: a crescent that sweeps across the cone, dust, `slash_hit` sound.
  - `pillar` / `slam`: screen-space shockwave, debris, dust, glowing ground cracks, `slam` (radius >= 2.8) or
    `impact_big` sound. Impact frame + camera punch + hit stop only for the local player's own skill; a lighter shake
    when the player stands near.
  - `nova` / `vortex` / `dome` / `form_burst` / `wave` / `skyfall`: `burst` sound, small shake when it is yours / near.
- Camera: `Arena.kick(v)` (spring) and the noise-based shake are added on top of the follow position, so they never
  drift the camera.
- Telegraphed skills (`delay` > 0) whose `sfx` is a hit sound play `swing` at cast; the impact sound comes on landing.

All of it is off at effect quality 0; camera parts follow the screen-shake setting.

## Hit stop (命中停顿, setting `hit_stop`, 设置 > 游戏, default on)
`CombatFx.hit_stop(arena, secs, target)` is **visual only**: the game never slows (`Engine.time_scale` is not touched, so the
simulation, bots, towers, cooldowns and online clients run on, and it works the same online). For `secs`:
- the local player's sprite pose is held (`Unit.hold_visual` -> `vis_hold`: `UnitAnim.update` and the Blender sheet frame pause;
  `UnitAnim.hold_end` drops the distance walked meanwhile so the walk cycle does not hiccup);
- the struck target's pose is held too and its hit flash stays on; `Juice._knock` pauses the sprite at the peak of its knockback;
- the camera kick jumps to about its peak and stays there (`Arena.hold_kick`), then springs back.
Callers: `Juice.hit` (player's hits on non-minions: 45 / 85 ms), `Juice.slam` (own slam skills: 70 / 120 ms, player pose + camera),
`Skills` (ultimate hitting a hero, 50 ms), `SkillForm` (black flash 60 ms, grapple 80 ms). Off with the setting or at effect quality 0.

## Wind-up, attack bolts and cast times (v0.12, `Unit.try_attack` / `AttackBolt` / `Unit.cast_skill`)
Numbers: `match_balance.json` hero `attack_windup`, `attack_bolt`, `cast_time_cancel_refund`. Heroes only; towers, minions,
summons and monsters keep the instant hit (towers keep their tracer beam and shot cadence).
- **Wind-up**: an attack started by the hero's own tick (player orders, HeroAI, taunt) waits `frac` (0.25) of the live
  attack interval, clamped to 0.10-0.30 s (roster override `windup` = fraction, `windup_secs` = fixed). The attack
  cooldown starts at wind-up start; the swing animation (`_swing`, net `anim swing`) and sound start then too. The hero
  stands still facing the target. Damage comes when the wind-up ends (`release_attack`).
- **Cancel** (no damage, `atk_timer` reset to 0 so the next attack can start at once): a move order, stop, a new target
  (`attack_target` changes), a skill or summoner spell, recall, stun / fear / stasis / taunt by someone else /
  displacement / madness, the target dying, turning untargetable or invisible, or leaving reach by more than
  `melee_tolerance` 0.8 m (`ranged_tolerance` 1.5 m). AI heroes skip their brain while winding up, so they never
  cancel their own swings; kiting steps happen between attacks.
- **Attack bolts**: heroes with range > `attack_bolt.min_range` (3 m) fire a homing `AttackBolt` (speed 22 m/s, roster
  override `bolt_speed`) at release. Everything on-hit happens on arrival (`Unit.land_attack`: damage, brand, empowered
  `next_attack` fx, SkillExt / SkillForm / SkillExtF on_attack, the hero passive, item passives); the star-barrier check
  and the empowered charge are taken at release. It fizzles when the target dies, becomes untargetable or turns
  stealthed to the attacker. Look: small glowing orb + stretched glow in the hero colour; online it is a `bolt` event
  (from, target net id, [colour, speed]) and clients draw the same bolt (`AttackBolt.show_only`). The old instant tracer
  for hero attacks is gone.
- `try_attack` called from outside the unit's own tick (tests, tools) still hits at once, without a bolt.
- **Cast times**: skills with `cast_time` (docs/skill-schema.md) root the hero, show the area telegraph (`SkillVfx` "tele",
  mirrored) and fire after the time. Stun, silence, fear, stasis, taunt, knock-up, banish, displacement or madness
  interrupt it ("施法被打断"): nothing fires and the cooldown is `(1 - cast_time_cancel_refund)` of the full cd (refund 1.0
  = none). X / Esc (`cancel_cast`) cancels for free. No basic attacks, skills or spells during a cast time.

## Audio
- `AudioFx` routes sfx through an `SFX` bus (short reverb, compressor, limiter at -1 dB).
- A cue may list several `files` (takes); the same take never plays twice in a row.
- A cue may list `layers` (other cues played with it). Layers and Juice sounds are local only
  (`AudioFx.play(cue, pos, false)`): clients expand them themselves, so the host does not mirror them twice.
- Sound sources and the CC BY credit line: `assets/audio/CREDITS.md`.
