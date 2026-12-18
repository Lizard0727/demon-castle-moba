#!/bin/bash
# Full pipeline for one hero: layers -> model/bones/actions/frames -> game sprite sheet -> preview video.
# usage: ./make_hero.sh <id> [--quick]      (OUT defaults to /home/user/anim/out)
set -e
cd "$(dirname "$0")"
PY=${PY:-/tmp/bpyenv/bin/python}
export OUT=${OUT:-/home/user/anim/out}
id=$1; shift || true
$PY prep.py $id $OUT/$id/layers
$PY build.py $id $OUT/$id "$@"
if [[ " $* " != *" --quick "* ]]; then
  ROOT=$(cd ../.. && pwd)
  $PY pack.py $OUT/$id $ROOT/assets/art/anim/${id}_sheet.png $ROOT/assets/art/anim/${id}_sheet.json
  $PY preview.py $id "$id" $OUT/$id/${id}_preview.mp4
fi
echo "make_hero done $id"
