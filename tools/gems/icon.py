"""App icon and launch art from a render of the amethyst knight.
Usage: python3 icon.py <n-amethyst.png> <AppIcon.appiconset> <Art dir>
"""
import sys

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

src, iconset, art = sys.argv[1], sys.argv[2], sys.argv[3]
knight = Image.open(src).convert('RGBA')
knight = knight.crop(knight.getchannel('A').point(lambda a: 255 if a > 20 else 0).getbbox())
knight.resize((round(knight.width * 520 / knight.height), 520), Image.LANCZOS).save(f'{art}/launch-knight.png', optimize=True)


def ground(centre, edge):
    base = Image.new('RGB', (1024, 1024), edge)
    mask = Image.new('L', (1024, 1024), 0)
    ImageDraw.Draw(mask).ellipse((60, 0, 964, 900), fill=255)
    return Image.composite(Image.new('RGB', (1024, 1024), centre), base, mask.filter(ImageFilter.GaussianBlur(190)))


def icon(centre, edge, name, grey=False):
    bg = ground(centre, edge).convert('RGBA')
    k = knight.resize((round(knight.width * 900 / knight.height), 900), Image.LANCZOS)
    lit = ImageEnhance.Contrast(ImageEnhance.Brightness(k.convert('RGB')).enhance(1.22)).enhance(1.08)
    lit.putalpha(k.getchannel('A'))
    at = ((1024 - k.width) // 2 + 12, 70)
    halo = Image.new('RGBA', bg.size, (0, 0, 0, 0))
    halo.paste(Image.new('RGBA', k.size, (150, 95, 255, 150)), at, k.getchannel('A'))
    bg.alpha_composite(halo.filter(ImageFilter.GaussianBlur(46)))
    bg.alpha_composite(lit, at)
    out = bg.convert('RGB')
    if grey:
        out = out.convert('L').convert('RGB')
    out.save(f'{iconset}/{name}', optimize=True)


icon((52, 30, 118), (5, 4, 16), 'AppIcon.png')
icon((34, 20, 80), (2, 2, 8), 'AppIcon-Dark.png')
icon((60, 60, 60), (0, 0, 0), 'AppIcon-Tinted.png', grey=True)
