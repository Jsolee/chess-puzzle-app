import glob
import os
import sys

from PIL import Image

d = sys.argv[1]
out = os.path.join(d, 'site', 'img')
os.makedirs(out, exist_ok=True)
load = lambda p: Image.open(p).convert('RGBA')

board = {os.path.basename(p)[:-4]: load(p) for p in glob.glob(f'{d}/board/*.png')}
# One crop for all, so relative sizes and the baseline stay true.
boxes = [im.getchannel('A').point(lambda a: 255 if a > 20 else 0).getbbox() for im in board.values()]
top, bottom = min(b[1] for b in boxes), max(b[3] for b in boxes)
size = bottom - top
left = (next(iter(board.values())).width - size) // 2
for name, im in board.items():
    piece, gem = name.split('-')
    code = ('w' if gem == 'pearl' else 'k') + piece
    im.crop((left, top, left + size, bottom)).resize((180, 180), Image.LANCZOS).save(f'{out}/b-{code}.webp', quality=92, method=6)

for p in glob.glob(f'{d}/hero/*.png'):
    load(p).resize((640, 640), Image.LANCZOS).save(f'{out}/{os.path.basename(p)[:-4]}.webp', quality=90, method=6)

frames = [load(p).resize((560, 560), Image.LANCZOS) for p in sorted(glob.glob(f'{d}/sway/*.png'))]
frames[0].save(f'{out}/sway.webp', save_all=True, append_images=frames[1:], duration=120, loop=0, quality=84, method=4)
# The still must be frame 0 so pausing does not jump.
frames[0].save(f'{out}/n-emerald.webp', quality=92, method=6)

total = sum(os.path.getsize(p) for p in glob.glob(f'{out}/*'))
print(len(glob.glob(f'{out}/*')), 'files', round(total / 1e6, 2), 'MB')
