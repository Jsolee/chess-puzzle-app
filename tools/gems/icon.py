"""App icon and launch art from a render of the amethyst knight.
Usage: python3 icon.py <n-amethyst.png> <AppIcon.appiconset> <Art dir>
"""
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

src, iconset, art = sys.argv[1], sys.argv[2], sys.argv[3]
knight = Image.open(src).convert('RGBA')
knight = knight.crop(knight.getchannel('A').point(lambda a: 255 if a > 20 else 0).getbbox())
knight.resize((round(knight.width * 520 / knight.height), 520), Image.LANCZOS).save(f'{art}/launch-knight.png', optimize=True)


def ground(centre, edge):
    base = Image.new('RGB', (1024, 1024), edge)
    mask = Image.new('L', (1024, 1024), 0)
    ImageDraw.Draw(mask).ellipse((80, 40, 944, 904), fill=255)
    return Image.composite(Image.new('RGB', (1024, 1024), centre), base, mask.filter(ImageFilter.GaussianBlur(170)))


def icon(centre, edge, name, grey=False):
    bg = ground(centre, edge).convert('RGBA')
    k = knight.resize((round(knight.width * 800 / knight.height), 800), Image.LANCZOS)
    at = ((1024 - k.width) // 2 + 10, 118)
    shadow = Image.new('RGBA', bg.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).ellipse((250, 872, 790, 950), fill=(120, 70, 255, 170))
    bg.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(32)))
    bg.alpha_composite(k, at)
    out = bg.convert('RGB')
    if grey:
        out = out.convert('L').convert('RGB')
    out.save(f'{iconset}/{name}', optimize=True)


icon((74, 44, 150), (9, 7, 26), 'AppIcon.png')
icon((44, 26, 96), (4, 3, 12), 'AppIcon-Dark.png')
icon((60, 60, 60), (0, 0, 0), 'AppIcon-Tinted.png', grey=True)
