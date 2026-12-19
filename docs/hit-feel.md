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

## Audio
- `AudioFx` routes sfx through an `SFX` bus (short reverb, compressor, limiter at -1 dB).
- A cue may list several `files` (takes); the same take never plays twice in a row.
- A cue may list `layers` (other cues played with it). Layers and Juice sounds are local only
  (`AudioFx.play(cue, pos, false)`): clients expand them themselves, so the host does not mirror them twice.
- Sound sources and the CC BY credit line: `assets/audio/CREDITS.md`.
