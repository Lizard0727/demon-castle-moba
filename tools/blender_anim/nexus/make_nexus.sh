#!/bin/bash
# Regenerate the NEXUS heroes' art (aegis / rift / echo): 3D model + actions -> frames -> sheet, stills, icons.
# usage: ./make_nexus.sh [aegis rift echo]     (OUT defaults to /home/user/nexus_out; the three run in parallel)
set -e
cd "$(dirname "$0")"
PY=${PY:-/tmp/bpyenv/bin/python}
OUT=${OUT:-/home/user/nexus_out}
ROOT=$(cd ../../.. && pwd)
HEROES=${*:-aegis rift echo}
for h in $HEROES; do $PY build_nexus.py $h $OUT/$h --threads 2 > $OUT/build_$h.log 2>&1 & done
wait
for h in $HEROES; do
  SC=$(case $h in aegis) echo 0.64;; *) echo 0.68;; esac)
  $PY ../pack.py $OUT/$h $ROOT/assets/art/anim/${h}_sheet.png $ROOT/assets/art/anim/${h}_sheet.json $SC > /dev/null
  $PY - "$ROOT" "$h" <<'PYEOF'
import json, sys
root, h = sys.argv[1], sys.argv[2]
p = f"{root}/assets/art/anim/{h}_sheet.json"
j = json.load(open(p)); j["texture"] = f"res://assets/art/anim/{h}_sheet.png"; json.dump(j, open(p, "w"), indent=1)
PYEOF
  cp $OUT/$h/stills/sprite.png $ROOT/assets/art/sprite_$h.png
  cp $OUT/$h/stills/portrait.png $ROOT/assets/art/portrait_$h.png
  cp $OUT/$h/stills/concept.png $ROOT/assets/art/concept_$h.png
  OUT=$OUT $PY ../preview.py $h "${h^^}" $OUT/${h}_preview.mp4
done
$PY icons.py $ROOT/assets/art
$PY contact_sheet.py $ROOT $OUT/NEXUS_contact.png
echo "make_nexus done: $HEROES"
