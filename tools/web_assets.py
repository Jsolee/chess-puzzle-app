"""The landing's pictures, made from the art the app ships and from simulator captures.
Usage: python3 tools/web_assets.py <raw captures dir>   (as for store_screenshots.py)
"""
import glob
import os
import shutil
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


for old in glob.glob(f'{OUT}/*'):
    if os.path.basename(old) not in ('icon.png', 'og.jpg'):
        os.remove(old)

for m in MINERALS:
    Image.open(f'{ART}/cave-{m}.jpg').convert('RGB').resize((900, 1044), Image.LANCZOS).save(f'{OUT}/cave-{m}.jpg', quality=78, optimize=True, progressive=True)
    save(art(f'rough-{m}-00'), f'swatch-{m}', (96, 96))
    for p in 'pnbrqk':
        save(art(f'gem-{p}-{m}-00'), f'fig-{p}-{m}', (220, 220))
    for p in 'prk':
        save(art(f'army-{m}-{p}'), f'w-{p}-{m}', (192, 192), 84)
for p in 'pnrk':
    save(art(f'set-crystal-b{p}'), f'onyx-{p}', (192, 192), 84)
# The pieces that turn on the page are drawn live, from the same models as in the app.
for mesh in glob.glob(f'{REPO}/Scachs/Resources/Meshes/*.mesh'):
    shutil.copy(mesh, OUT)

for lang in ('ca', 'es', 'en'):
    for screen in ('review', 'walk', 'openings', 'boards'):
        save(Image.open(f'{raw}/{lang}/{screen}.png').convert('RGB'), f'{screen}-{lang}', (660, 1435), 80)

files = glob.glob(f'{OUT}/*')
print(len(files), 'files', round(sum(map(os.path.getsize, files)) / 1e6, 1), 'MB')
