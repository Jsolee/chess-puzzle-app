#!/bin/sh
# Renders every image the app ships. Usage: render.sh <work dir>
set -e
B=/Applications/Blender.app/Contents/MacOS/Blender
G="$(cd "$(dirname "$0")" && pwd)/gems.py"
W="$1"; mkdir -p "$W/set" "$W/stone" "$W/tiles" "$W/hero" "$W/sway"
all() { for p in p n b r q k; do printf '%s:%s,%s:%s,' $p $1 $p $2; done; }
for pair in "pearl onyx" "maple walnut" "carrara marquina"; do
  $B -b -P "$G" -- "$W/set" "$(all $pair | sed 's/,$//')" --res 384 --samples 128 --elev 16 --wide 1.28
  echo "SET $pair OK"
done
$B -b -P "$G" -- "$W/tiles" tiles:wood,tiles:marble --res 1536 --samples 64
echo TILES OK
$B -b -P "$G" -- "$W/stone" stone:brilliant,stone:great,stone:best,stone:excellent,stone:good,stone:book,stone:inaccuracy,stone:mistake,stone:miss,stone:blunder --res 192 --samples 96
echo STONES OK
GEMS=p:aquamarine,b:amethyst,r:sapphire,n:emerald,q:ruby,k:topaz
[ -f "$W/hero/k-topaz.png" ] || $B -b -P "$G" -- "$W/hero" $GEMS --res 900 --samples 192
echo HERO OK
$B -b -P "$G" -- "$W/sway" $GEMS --res 600 --samples 72 --sway 48
echo SWAY OK
