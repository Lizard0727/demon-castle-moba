# 傩面武僧·烬 (`jin`) — dual-form crossover hero

Spec: `docs/spec-heroes-e.md` §b. Data: `assets/data/hero_roster_ext_e.json` (`jin`),
`assets/data/unit_models_ext_e.json` (`jin`, `jin_asura`). Engine: `src/gameplay/skill_form.gd`
(SkillForm, "v5 primitives", see `docs/skill-schema.md`). Probe: `tests/integration/hero_probe_jin_test.gd`.

战士/刺客, jungle (top as fallback). Two complete kits share one body; **E 傩面反转** permanently
swaps between them. Skill levels are shared per slot, cooldowns are per form (the off-form cooldowns keep
ticking, with CDR, in the stash).

## Passive 一心同体 · 业火 (0–100)

| | 少年 (youth, default) | 修罗 (asura) |
|---|---|---|
| Stats | +10 armor, +8 MR, +2.5 HP/s regen | range x2.3 (2.2 -> 5.1 m 中程), 25 % armor pen, move speed x1.08 |
| 业火 | +25 per 破邪黑闪 | drains: 8 + 6 % missing HP per attack, 2 + 3 % missing HP per skill tick (drains to heal) |
| Hook | 破邪黑闪: a basic attack within 0.5 s after a youth skill hits crits for +75 % atk and heals 12 % missing HP | crescent sword-qi on attacks |

Switching (either way): attack timer reset + 60 shield for 2 s, form burst VFX, subtitle voice line
(`lines`), announcer cue `hero_voice(jin, "switch_<form>")` (sfx stinger; no voice audio exists).

## Youth kit
- **Q 崩山重拳** — charge 4.5 m, stops at the first enemy (heroes first), 60 + 0.6 atk, 0.75 s knock-up
  (stun + `airborne`); refunds 50 % cooldown on a hero hit.
- **W 不动金刚身** — 1.2 s brace: 50 % damage reduction + CC immune; when it ends (or on its first hit
  taken) releases a 3.5 m shockwave 45 + 0.4 atk + slow and empowers the next attack (3 s).
- **R 舍身·业火焚心** — lock-on grapple onto a hero within 6.5 m: costs 8 % current HP, Jin is
  unstoppable, target suppressed 1 s, 110 + 0.85 atk, slam; **sets 业火 to 100**.

## Asura kit
- **Q 解·瞬身裂空** — 6 m blink (phases 4 m of wall), then 3 golden after-image waves along the path
  (0.3 s delay, 0.22 s apart, 1.3 m wide), 22 + 0.22 atk each + 12 armor shred 3 s.
- **W 捌·万刃绞杀** — 1.5 s channel, 70° x 5.5 m blade fan; ticks of 10 + 0.12 atk that apply on-hit
  items; tick interval shortens as Jin's HP drops (0.3 s x (0.4 + 0.6 x hp ratio)).
- **R 伏魔·血月屠场** — costs 50 业火; 4 s blood-moon altar, radius 8 m around Jin. Enemy heroes inside
  at cast are leashed back to the edge; 10 falling slashes/s spread round-robin over enemies inside
  (heroes, then neutrals, then structures at 50 %), 4 + 0.04 atk each.

E 傩面反转 is innate (castable at skill level 0), cd 6 s -> 3 s over levels.

## Balance (v0.8.2 bands)
Altar was cut from 5 + 5 % to 4 + 4 % per slash: one full altar on a single L1 squishy now lands ~30 % of
max HP (it was 52 %). No single skill one-shots a full-HP squishy in the probe. `hero_audit.py --check`
reports no problem for jin. Short 5v5 bot match: both jin bots used both forms (16 swaps, 12 black
flashes, 3 altars, 4 grapples in 240 s). Not yet validated by a long ranked sweep.

## AI (`SkillForm.ai_skip`)
Switches to asura at >= 50 业火 or when a hero is low enough to finish; back to youth when 业火 runs out
or HP is low. Brace only with an enemy hero < 6 m; altar only with an enemy hero inside 0.75 x radius.
Jungles as youth (regen / armor).

## Presentation
HUD + touch slots swap icons, cooldown totals and portrait with the form (`Hud._sync_form`,
`SkillForm.icon_path` -> `skill_jin_<icon or key>.png`, asura icons `AQ/AW/AR`). The passive tile reads
`业火 N/100 · 修罗/少年`. Sprites swap `sprite_jin.png` / `sprite_jin_asura.png`. VFX styles
(`form_burst, lightning, crescent, bell, slam, wave, altar, skyfall`) use per-form accents from
`vfx_style.json heroes.jin.forms` and replicate over net via SkillVfx. Net: `pz.fm` (form) and `pz.fc`
(off-form cooldowns). Art: Figma AI (gpt-image) concept sheets cut into 8 icons, 2 portraits, 2 sprites.
Evidence: `production/qa/evidence/heroes_e/jin_*.jpg`.

## Limitations
- Knock-up is a stun with an `airborne` tag; there is no vertical hop animation.
- The altar ends if Jin dies; leash applies only to heroes inside at cast.
- No recorded voice: switch "voice" is subtitle + announcer sfx cue.
- Asura Q blink + youth Q charge means two mobility skills across the forms (by design of the spec).
