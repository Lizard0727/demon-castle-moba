# NEXUS heroes (aegis / rift / echo) — real low-poly 3D models

Unlike the painted 2.5D rigs in `../heroes/`, these three heroes are modelled from primitives in bpy
(`aegis.py`, `rift.py`, `echo.py`: parts, extra bones, poses), using the shared helpers in `lib.py`
(materials, meshes, rig with parts parented rigidly to bones, game camera = the same `view` maths as
`../build.py`). `build_nexus.py` builds one hero, keys the actions `<ID>_idle/walk/attack/cast` on the rig,
renders the sheet frames (Cycles + OIDN, energy glow added in `post.py`), the stills
(sprite / portrait / concept) and saves `<id>_game.blend`. Sheets are packed with `../pack.py`.

    ./make_nexus.sh                 # all three in parallel -> assets/art/... + previews in $OUT
    python build_nexus.py rift OUT/rift --quick --no-stills     # fast look while tuning
    python build_nexus.py echo OUT/echo --only attack --no-stills   # re-render one action (keeps the .blend)
    python icons.py ../../../assets/art                          # 15 skill icons (PIL)

FX objects in `COL_VFX` (bash ring, slash arcs, ground grids, rings…) and emission pulses are set per
frame for the sheet only and are not keyed in the .blend; the rig actions (incl. core / shield / blade /
module / ring bones) are.
