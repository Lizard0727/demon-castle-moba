# Blender frame-animation pipeline (trial: bram, harold)

Turns a hero's painted sprite into a rigged 2.5D model in Blender, animates
idle / walk / attack / cast, renders the frames and packs them into a sprite
sheet that the game plays instead of the vertex puppet rig.

Needs Python 3.13 with `bpy` (pip package, Blender 5.3), `pillow`, `numpy`,
`opencv-python-headless`.

    python prep.py bram            # cut layers, fill hidden parts -> out/bram/layers
    python build.py bram out/bram  # model + bones + actions, render -> out/bram/frames, bram.blend
    python pack.py out/bram ../../assets/art/anim/bram_sheet.png ../../assets/art/anim/bram_sheet.json
    python preview.py bram "布拉姆" bram_preview.mp4

Per-hero setup lives in `heroes.py` (layer outlines, bone positions, style),
poses in `anims.py`. `build.py HERO OUT walk --quick` re-renders one action
fast while tuning. The `anim` block of the sheet json (feet, impact times)
is kept when re-packing.

In game: `src/gameplay/anim_sheet.gd` loads `assets/art/anim/<id>_sheet.json`
if present; `UnitAnim` picks the frame from the same state machine as the
puppet rig and the shader `fx_sprite_anim.gdshader` samples that cell.
Heroes without a sheet are unchanged. `Unit.use_anim_sheets = false`
turns sheets off (used for before/after recordings).
