"""Turns a render.sh work dir into the art the app ships.
Usage: python3 export.py <work dir> <Scachs/Resources/Art>
"""
import glob
import os
import subprocess
import sys

from PIL import Image

work, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
load = lambda p: Image.open(p).convert('RGBA')

SETS = {'crystal': ('pearl', 'onyx'), 'ceramic': ('porcelain', 'graphite'), 'wood': ('maple', 'walnut'), 'marble': ('carrara', 'marquina')}
for name, (light, dark) in SETS.items():
    pieces = {side + p: load(f'{work}/set/{p}-{material}.png') for side, material in (('w', light), ('b', dark)) for p in 'pnbrqk'}
    boxes = [im.getchannel('A').point(lambda a: 255 if a > 20 else 0).getbbox() for im in pieces.values()]
    top, bottom = min(b[1] for b in boxes), max(b[3] for b in boxes)
    # One square crop for the whole set: the tallest piece fills nine tenths, every foot on the same line.
    size = round((bottom - top) / 0.9)
    lower = bottom + round(size * 0.02)
    left = (next(iter(pieces.values())).width - size) // 2
    for code, im in pieces.items():
        im.crop((left, lower - size, left + size, lower)).resize((384, 384), Image.LANCZOS).save(f'{out}/set-{name}-{code}.png', optimize=True)

for name in ('wood', 'marble'):
    load(f'{work}/tiles/board-{name}.png').convert('RGB').save(f'{out}/board-{name}.jpg', quality=90)

for p in glob.glob(f'{work}/stone/stone-*.png'):
    load(p).resize((144, 144), Image.LANCZOS).save(f'{out}/{os.path.basename(p)}', optimize=True)

for p in glob.glob(f'{work}/sway/*.png'):
    load(p).resize((480, 480), Image.LANCZOS).save(f'{out}/gem-{os.path.basename(p)[:-4]}.webp', quality=82, method=5)

for gem in ('aquamarine', 'amethyst', 'sapphire', 'emerald', 'ruby', 'topaz'):
    finish = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'finish.py')
    subprocess.run([sys.executable, finish, f'{work}/scene/{gem}.png', f'{out}/cave-{gem}.jpg'], check=True)

for state in ['rough'] + [f'{c}-{s}' for c in ('ruby', 'sapphire', 'emerald', 'topaz', 'amethyst') for s in ('half', 'lit')]:
    name = 'emerald-rough' if state == 'rough' else state
    load(f'{work}/cluster/cluster-{name}.png').resize((300, 300), Image.LANCZOS).save(f'{out}/cluster-{state}.webp', quality=86, method=5)

total = sum(os.path.getsize(p) for p in glob.glob(f'{out}/*'))
print(len(glob.glob(f'{out}/*')), 'files', round(total / 1e6, 1), 'MB')
