# Blender frame-animation pipeline (trial: bram, harold)

Turns a hero's painted sprite into a rigged 2.5D model in Blender, animates
idle / walk / attack / cast, renders the frames and packs them into a sprite
sheet that the game plays instead of the vertex puppet rig.

Needs Python 3.13 with `bpy` (pip package, Blender 5.3), `pillow`, `numpy`,
`opencv-python-headless`.

    ./make_hero.sh bram            # all steps below for one hero (OUT=/home/user/anim/out)

    python prep.py bram $OUT/bram/layers    # cut layers, fill hidden parts
    python build.py bram $OUT/bram          # model + bones + actions, render frames, bram.blend
    python pack.py $OUT/bram ../../assets/art/anim/bram_sheet.png ../../assets/art/anim/bram_sheet.json
    python preview.py bram "布拉姆" bram_preview.mp4

Each hero is one module `heroes/<id>.py` defining `CFG`: layer outlines, bone
positions, camera (`view`) and its actions (`anims`). Shared pose helpers are in
`anims.py`. `grid.py` draws a pixel grid on a sprite for picking coordinates,
`contact.py` lays out rendered frames. `build.py HERO OUT walk --quick` re-renders one action
fast while tuning. The `anim` block of the sheet json (feet, impact times)
is kept when re-packing.

In game: `src/gameplay/anim_sheet.gd` loads `assets/art/anim/<id>_sheet.json`
if present; `UnitAnim` picks the frame from the same state machine as the
puppet rig and the shader `fx_sprite_anim.gdshader` samples that cell.
Heroes without a sheet are unchanged. `Unit.use_anim_sheets = false`
turns sheets off (used for before/after recordings).
