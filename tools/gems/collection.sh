#!/bin/sh
# Renders the collection: every piece in every mineral (for the board and turning for the vitrine) and the uncut stones.
# Usage: collection.sh <work dir>   (resumes: jobs whose last picture exists are skipped)
set -e
B=/Applications/Blender.app/Contents/MacOS/Blender
G="$(cd "$(dirname "$0")" && pwd)/gems.py"
W="$1"; mkdir -p "$W/board" "$W/rough" "$W/turn"
MINERALS="aquamarine amethyst sapphire emerald ruby topaz rose citrine jade lapis opal obsidian"
for m in $MINERALS; do
  [ -f "$W/board/k-$m.png" ] || $B -b -P "$G" -- "$W/board" p:$m,n:$m,b:$m,r:$m,q:$m,k:$m --res 384 --samples 96 --elev 19 --wide 1.36 --board >/dev/null
  echo "BOARD $m"
done
for m in $MINERALS; do
  [ -f "$W/rough/x-$m-31.png" ] || $B -b -P "$G" -- "$W/rough" x:$m --res 420 --samples 40 --sway 32 --amp 24 >/dev/null
  echo "ROUGH $m"
done
for m in $MINERALS; do
  [ -f "$W/turn/k-$m-23.png" ] || $B -b -P "$G" -- "$W/turn" p:$m,n:$m,b:$m,r:$m,q:$m,k:$m --res 400 --samples 32 --sway 24 --amp 18 >/dev/null
  echo "TURN $m"
done
echo COLLECTION OK
