#!/bin/sh
# Renders every image the app ships. Usage: render.sh <work dir>
set -e
B=/Applications/Blender.app/Contents/MacOS/Blender
G="$(cd "$(dirname "$0")" && pwd)/gems.py"
W="$1"; mkdir -p "$W/set" "$W/stone" "$W/tiles" "$W/hero" "$W/sway"
all() { for p in p n b r q k; do printf '%s:%s,%s:%s,' $p $1 $p $2; done; }
for pair in "pearl onyx" "maple walnut" "carrara marquina" "porcelain graphite"; do
  $B -b -P "$G" -- "$W/set" "$(all $pair | sed 's/,$//')" --res 384 --samples 128 --elev 19 --wide 1.36 --board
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
mkdir -p "$W/scene"
for g in "aquamarine 0.10,0.70,0.95" "amethyst 0.50,0.15,0.95" "sapphire 0.08,0.28,1.0" "emerald 0.08,0.92,0.45" "ruby 1.0,0.05,0.16" "topaz 1.0,0.55,0.08"; do
  $B -b -P "$(dirname "$G")/scene.py" -- "$W/scene/${g%% *}.png" "${g#* }" --res 1206 --samples 96
done
echo CAVES OK
mkdir -p "$W/cluster"
CLUSTERS=cluster:emerald-rough
for c in ruby sapphire emerald topaz amethyst; do CLUSTERS="$CLUSTERS,cluster:$c-half,cluster:$c-lit"; done
$B -b -P "$G" -- "$W/cluster" "$CLUSTERS" --res 360 --samples 128
echo CLUSTERS OK
