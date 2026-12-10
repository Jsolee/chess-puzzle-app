#!/bin/sh
# Renders the collection: every piece in every mineral (for the board and as a still) and the uncut stones.
# What turns on screen is drawn live from the meshes: gems.py -- Scachs/Resources/Meshes mesh:p,mesh:n,...,mesh:x
# Usage: collection.sh <work dir>   (resumes: jobs whose last picture exists are skipped)
set -e
B=/Applications/Blender.app/Contents/MacOS/Blender
G="$(cd "$(dirname "$0")" && pwd)/gems.py"
W="$1"; mkdir -p "$W/board" "$W/rough" "$W/still"
MINERALS="aquamarine amethyst sapphire emerald ruby topaz rose citrine jade lapis opal obsidian"
for m in $MINERALS; do
  [ -f "$W/board/k-$m.png" ] || $B -b -P "$G" -- "$W/board" p:$m,n:$m,b:$m,r:$m,q:$m,k:$m --res 384 --samples 96 --elev 19 --wide 1.36 --board >/dev/null
  echo "BOARD $m"
  [ -f "$W/rough/x-$m.png" ] || $B -b -P "$G" -- "$W/rough" x:$m --res 420 --samples 40 >/dev/null
  echo "ROUGH $m"
  [ -f "$W/still/k-$m.png" ] || $B -b -P "$G" -- "$W/still" p:$m,n:$m,b:$m,r:$m,q:$m,k:$m --res 400 --samples 32 >/dev/null
  echo "STILL $m"
done
echo COLLECTION OK
