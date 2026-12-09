"""Melts a cave render into the app's black at its edges and saves it as the app ships it.
Usage: python3 finish.py <render.png> <out.jpg>
"""
import sys

from PIL import Image, ImageChops

src = Image.open(sys.argv[1]).convert('RGB')
w, h = src.size


def ramp(length, stops):
    """A 1-pixel gradient through (position, value) stops, positions 0..1."""
    out = []
    for i in range(length):
        t = i / (length - 1)
        for (a, va), (b, vb) in zip(stops, stops[1:]):
            if a <= t <= b:
                k = (t - a) / (b - a)
                out.append(round(va + (vb - va) * k * k * (3 - 2 * k)))
                break
    return out


vertical = Image.new('L', (1, h))
vertical.putdata(ramp(h, [(0, 0), (0.34, 255), (0.80, 255), (1, 0)]))
across = Image.new('L', (w, 1))
across.putdata(ramp(w, [(0, 60), (0.2, 255), (0.8, 255), (1, 60)]))
mask = ImageChops.multiply(vertical.resize((w, h)), across.resize((w, h)))
black = Image.new('RGB', (w, h), (3, 3, 6))
Image.composite(src, black, mask).save(sys.argv[2], quality=88, optimize=True)
