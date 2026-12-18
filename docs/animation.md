# Sprite animation (puppet rig)

Units are single painted cut-outs. They are animated by a vertex "puppet rig" in
`assets/shaders/fx_sprite_anim.gdshader` driven by a state machine, `UnitAnim`
(`src/gameplay/unit_anim.gd`). Per-character feel is data: `assets/data/unit_anim.json`.

## Pieces

| Piece | Role |
|---|---|
| `fx_sprite_anim.gdshader` | Billboard shader on a subdivided `QuadMesh` (default 12x20). Deforms the sprite in zones: legs (scissor step with foot lift, left/right halves in antiphase), torso (roll, lean, breathing), head (lags the torso), arm band (outer third of the torso band swings about a shoulder pivot, arms rise for casts). Also turn/flip, squash/stretch, hit recoil, stun wobble, recall levitation, spawn rise + dissolve-in, death fall/melt + ember dissolve. |
| `UnitAnim` | One per sprite unit. Polls the unit each visible frame and produces eased channels (`u_a..u_g` vec4 uniforms). Resolves the profile. Owns the blob shadow and the recall rune ring. |
| `UnitAnim.Corpse` | Death ghost: a detached copy of the sprite + material that plays stagger / fall / melt / dissolve (+ CPU embers) after the arena hid or freed the unit. Not spawned for towers, seals, thrones (the arena's `_collapse` handles them) or for units outside the visual radius / in fog. |
| `unit_anim.json` | `defaults`, `archetypes` (with `extends`), `units` (per hero id / model key overrides), `kind_map`, `role_map`, `action_styles`, `cast_styles`. |
| `unit.gd` | Only the visual functions: `_build_visual` creates the mesh + `UnitAnim`, `_animate_sprite` calls `UnitAnim.update`, `_anim_on_died` spawns the death ghost. |

## States and how they are detected (no hooks in gameplay code)

| State | Source |
|---|---|
| idle | always: breathing, weight shift, float, cloth/tentacle wave; each unit has a random phase |
| walk / run | measured position delta; `moving = speed / unit.speed` (0..1.3, so haste/slow scale the cadence), walk phase advances with distance (`walk.stride` = cycle length in sprite heights) so feet do not skate. Knock-backs and teleports are not "walking" |
| attack | rising edge of `Unit._swing` (set by `try_attack`, the instant damage is dealt): strike pose peaks within `attack.peak` s, then recovers. Anticipation: if the unit attacked recently and `atk_timer < attack.wind`, it winds up before the next strike so the swing lands on the damage tick |
| cast | rising edge of `Unit._cast`; the skill slot whose `cd_left` jumped is the key; style = `units[id].cast.keys[Q/W/E/R]`, else `action_styles[skill.action]`. R is 1.25x bigger. `channel` style holds while `channel_root` lasts |
| hit | rising edge of `Unit._hit`; recoil away from `last_attacker`; rapid hits (< 0.15 s) are damped |
| stun | `stun_left > 0` (wobble + slump, eased in/out) |
| recall | `recall_left > 0`: levitate, glow, spinning rune ring on the ground |
| spawn / respawn | absolute `arena.elapsed` timer (so fog-skipped units do not "spawn" when they come into view). Respawn is detected when a hero that died is alive again |
| death | `died` signal (connected before the arena's handler): sprite handed to a `Corpse` |
| victory | channel exists (`UnitAnim.victory`, 0..1) but units stop updating when the match ends; nothing drives it yet |

Turning: sprites with `flip.native` = +1 (image faces right) or -1 (faces left) mirror through a quick
squash when the unit changes screen direction. `native` 0 = never mirrored (front-facing art).
`arm_side` (image side of the weapon arm, -1/+1, 0 = the side facing the target) picks which arm swings.

## Tuning a character

Resolution order: `defaults` <- `archetypes[arch]` (recursive `extends`) <- `units[key]` <- the model's
`anim` block in `unit_models*.json`. The archetype name comes from `anim.archetype` in the model, else
`units[key].archetype`, else for heroes the `role_map` (substring of the role text, e.g. "刺客" -> assassin; ranged
heroes fall back to `marksman`), else `kind_map[kind]`. A new hero with no entry therefore still animates.
In `unit_models*.json` `anim` only needs `{"archetype": "..."}`; `pulse` (glow) and `float_amp` (idle hover, world
units) are also read there; dict-valued groups override like `units[key]`.

Archetypes: `humanoid_light`, `humanoid_heavy`, `assassin`, `marksman`, `caster`, `caster_float`, `floating`,
`flyer`, `beast_quadruped`, `brute`, `colossus`, `swarm`, `blob`, `tentacle`, `turret`, `cart`, `tower`.

Groups (lengths are fractions of the sprite height H unless noted):
- `zones [leg_top, torso_top]`, `mesh [cols, rows]`, `rigid` (0 puppet .. 1 stiff), `arm_side`, `pulse`
- `idle`: `breath`, `sway`, `sway_speed`, `float` (world units), `wave`, `wave_speed`, `slither`
- `walk`: `gait` (biped, quad, float, rigid, slither, hop), `stride`, `lift` (foot), `swing` (leg), `bob`, `hip`, `roll`,
  `lean`, `head_lag` (rad), `stomp` (footfall squash), `pitch` (quad), `hop`/`hop_stretch`, `dust` (poof scale, 0 = off)
- `attack`: `style` (melee, shoot, cast, lunge, pulse), `time`, `wind`, `peak`, `lunge`, `lean`, `dip`, `reach`, `rot` (rad),
  `twist` (arm lift), `arm_strike`, `recoil`, `kick`, `wind_body`
- `cast`: `time`, `rise`, `arm`, `crouch`, `glow`, `amp`, `keys {Q,W,E,R: style}`; styles in `cast_styles`
  (`raise`, `thrust`, `slam`, `surge`, `lunge`, `channel`; fields raise/thrust/crouch/shake/body/arm, `curve` pulse|snap|slam|surge|hold)
- `hit`: `recoil`, `squash`, `head`, `time`, `scale` (0 = no hit reaction); `stun`: `wobble`, `slump`
- `death`: `style` (fall_back, fall_forward, melt, collapse, fade), `time`, `stagger`, `color`, `embers`, `bias` (dissolve direction)
- `spawn`: `time`, `respawn_time`; `flip`: `enabled`, `native`, `rate`; `shadow`: `w` (x sprite width), `aspect`, `a` (0 = none), `x`, `z`

## Verifying

- `tests/integration/anim_test.gd` (headless): every hero + model key resolves an archetype, builds, runs every state, dies and respawns; prints the per-unit update cost.
- Visual: `production/qa/evidence/anim/capture_anim.gd` forces states and saves crops (rows `walk_r walk_l attack cast_q..r hit stun recall death respawn`, plus `sweep_<channel>` static pose sweeps for rig debugging); `make_sheets.py` tiles them. Contact sheets live next to them.

```
xvfb-run -a -s "-screen 0 1280x720x24" timeout 600 $G --rendering-driver opengl3 --path . \
  --script res://production/qa/evidence/anim/capture_anim.gd -- --heroes=aldric,minion --out=/tmp/frames
python3 -I production/qa/evidence/anim/make_sheets.py /tmp/frames production/qa/evidence/anim 0.5
```

## Performance

~10 us per unit per visible frame in GDScript (about 0.7 ms for 70 units), 7 vec4 uniform writes (cached, skipped when unchanged), ~270 vertices per hero
(8x14 for minions). Units skipped by fog / distance (`_visual_skipped`) do no work. Shadows share one mesh and one material.

## Known limits

- One image: arms and legs are weighted regions, so large arm rotations stretch thin limbs; keep `attack.rot` small and lean on lunge/lean/dip.
- No victory/defeat pose yet (units stop updating at match end).
- A unit removed without dying (summon timeout, match cleanup) just vanishes.
- `Corpse` ghosts are real-time nodes; `capture_anim.gd` steps them by hand for deterministic frames.

## Rendered sprite sheets (Blender)

A unit with `assets/art/anim/<id>_sheet.json` plays pre-rendered frames
instead of the puppet deformation (archetype `sheet_rig` keeps only small
hit/stun squash). Frames are picked in `UnitAnim._sheet_frame()` from the same
state detection: idle loop, walk by stride phase, attack/cast by wind-up
progress with the json's `impact` fraction lined up to the hit moment.
Pipeline and how to add a hero: `tools/blender_anim/README.md`.
All 30 heroes have a sheet. Special walks: selena, orrin, jin, maelis, gregor,
tindalos, morwen, moyuan, dagon. Sheets import as lossy WebP (`compress/mode=1`,
alpha stored in 32 levels by `pack.py`, project setting
`rendering/textures/webp_compression/compression_method=6`): about 0.28 MB each,
8.3 MB for all 30. `Unit.use_anim_sheets = false` turns them off.
