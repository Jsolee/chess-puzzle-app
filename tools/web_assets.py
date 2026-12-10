"""The landing's pictures, made from the art the app ships and from simulator captures.
Usage: python3 tools/web_assets.py <raw captures dir>   (as for store_screenshots.py)
"""
import glob
import os
import sys

from PIL import Image

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART, OUT = f'{REPO}/Scachs/Resources/Art', f'{REPO}/web/a'
MINERALS = 'aquamarine amethyst sapphire emerald ruby topaz rose citrine jade lapis opal obsidian'.split()
raw = sys.argv[1]


def art(name):
    path = f'{ART}/{name}.png' if os.path.exists(f'{ART}/{name}.png') else f'{ART}/{name}.webp'
    return Image.open(path).convert('RGBA')


def save(image, name, size, quality=76):
    image.resize(size, Image.LANCZOS).save(f'{OUT}/{name}.webp', quality=quality, method=6)


def sheet(frames, columns, cell, name, quality=72):
    page = Image.new('RGBA', (columns * cell, -(-len(frames) // columns) * cell))
    for i, frame in enumerate(frames):
        page.paste(frame.resize((cell, cell), Image.LANCZOS), ((i % columns) * cell, (i // columns) * cell))
    page.save(f'{OUT}/{name}.webp', quality=quality, method=6)


for old in glob.glob(f'{OUT}/*'):
    if os.path.basename(old) not in ('icon.png', 'og.jpg'):
        os.remove(old)

for m in MINERALS:
    Image.open(f'{ART}/cave-{m}.jpg').convert('RGB').resize((900, 1044), Image.LANCZOS).save(f'{OUT}/cave-{m}.jpg', quality=78, optimize=True, progressive=True)
    # Every other frame is enough on a page: sixteen of a stone, twelve of a figure.
    sheet([art(f'rough-{m}-{i:02d}') for i in range(0, 32, 2)], 4, 360, f'rough-{m}')
    save(art(f'rough-{m}-00'), f'swatch-{m}', (96, 96))
    for p in 'pnbrqk':
        sheet([art(f'gem-{p}-{m}-{i:02d}') for i in range(0, 24, 2)], 4, 300, f'turn-{p}-{m}', 70)
        save(art(f'gem-{p}-{m}-00'), f'fig-{p}-{m}', (220, 220))
    for p in 'prk':
        save(art(f'army-{m}-{p}'), f'w-{p}-{m}', (192, 192), 84)
for p in 'pnrk':
    save(art(f'set-crystal-b{p}'), f'onyx-{p}', (192, 192), 84)

for lang in ('ca', 'es', 'en'):
    for screen in ('review', 'walk', 'openings', 'boards'):
        save(Image.open(f'{raw}/{lang}/{screen}.png').convert('RGB'), f'{screen}-{lang}', (660, 1435), 80)

files = glob.glob(f'{OUT}/*')
print(len(files), 'files', round(sum(map(os.path.getsize, files)) / 1e6, 1), 'MB')
