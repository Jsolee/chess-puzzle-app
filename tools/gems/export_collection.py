"""Turns a collection.sh work dir into the art the app ships.
Usage: python3 export_collection.py <work dir> <Scachs/Resources/Art>
The work dir may also hold scene/<mineral>.png from scene.py, for the caves of the newer minerals.
"""
import glob
import os
import subprocess
import sys

from PIL import Image

work, out = sys.argv[1], sys.argv[2]
load = lambda p: Image.open(p).convert('RGBA')
MINERALS = 'aquamarine amethyst sapphire emerald ruby topaz rose citrine jade lapis opal obsidian'.split()

for m in MINERALS:
    pieces = {p: load(f'{work}/board/{p}-{m}.png') for p in 'pnbrqk'}
    boxes = [im.getchannel('A').point(lambda a: 255 if a > 20 else 0).getbbox() for im in pieces.values()]
    top, bottom = min(b[1] for b in boxes), max(b[3] for b in boxes)
    # The same square crop as the sets in export.py, so a series stands as tall as the pieces across from it.
    size = round((bottom - top) / 0.9)
    lower = bottom + round(size * 0.02)
    left = (pieces['p'].width - size) // 2
    for p, im in pieces.items():
        im.crop((left, lower - size, left + size, lower)).resize((384, 384), Image.LANCZOS).save(f'{out}/army-{m}-{p}.webp', quality=92, method=5)

for p in glob.glob(f'{work}/turn/*.png'):
    load(p).resize((360, 360), Image.LANCZOS).save(f'{out}/gem-{os.path.basename(p)[:-4]}.webp', quality=78, method=5)
for p in glob.glob(f'{work}/rough/x-*.png'):
    load(p).resize((360, 360), Image.LANCZOS).save(f'{out}/rough-{os.path.basename(p)[2:-4]}.webp', quality=78, method=5)

finish = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'finish.py')
for p in glob.glob(f'{work}/scene/*.png'):
    subprocess.run([sys.executable, finish, p, f'{out}/cave-{os.path.basename(p)[:-4]}.jpg'], check=True)

# The first six figures had longer turns of their own.
for p in glob.glob(f'{out}/gem-*-*.webp'):
    if int(p[:-5].rsplit('-', 1)[1]) >= 24:
        os.remove(p)

total = sum(os.path.getsize(p) for p in glob.glob(f'{out}/*'))
print(len(glob.glob(f'{out}/*')), 'files', round(total / 1e6, 1), 'MB')
