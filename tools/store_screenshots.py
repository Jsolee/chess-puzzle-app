"""The store screenshots: ten posters that side by side are one picture.

A cave range whose crest is a real game's evaluation graph crosses all ten; real 3D iPhones (Fresnel) stand
in front of it, some across two posters; gems stand on the peaks.

Usage: python3 tools/store_screenshots.py <raw dir> <work dir> [ca es en]
  <raw dir>/<lang>/{guardian,duel,rush,review,walk,home,whole,puzzles,openings}.png  simulator captures (DEBUG `-scene`)
  <work dir>/{back,front}.png   from tools/store/ridge.py
  <work dir>/hero/*.png         `gems.py` stones at --res 900 (b-amethyst, k-topaz, p-aquamarine, q-ruby, r-sapphire)
  <work dir>/big/*.png          `gems.py` n:emerald, n:jade, n:opal
Writes AppStore/screenshots/<lang>/01..10.jpg and <work dir>/panorama-<lang>.png.
"""
import hashlib
import json
import os
import subprocess
import sys

import numpy as np
from PIL import Image

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = f'{REPO}/Scachs/Resources/Art'
FRESNEL = '/Applications/Fresnel.app/Contents/MacOS/fresnel'
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
PANEL, H, N = 1206, 2622, 10
W = PANEL * N
GRAPH = json.load(open(f'{REPO}/tools/store/graph.json'))
TOP, SPAN = 2250, 1100

TONE = ['#4df0a4', '#55d6f7', '#ff6584', '#ffc15e', '#6f9dff', '#ff6584', '#b592ff', '#55d6f7', '#ffc15e', '#4df0a4']

# (screen, centre x on the panorama, top, width, [pitch, yaw, roll]). Panel seams are every 1206 px.
PHONES = [
    ('guardian', 1370, 800, 900, [3, 18, 6]),
    ('duel', 3540, 730, 920, [3, -17, -6]),
    ('rush', 4650, 850, 860, [2, 15, 5]),
    ('review', 5990, 740, 920, [3, -17, -6]),
    ('walk', 7060, 840, 860, [2, 15, 5]),
    ('home', 8330, 740, 900, [3, -14, -5]),
    ('whole', 9390, 850, 860, [2, 15, 5]),
    ('puzzles', 10390, 730, 880, [3, -15, -5]),
    ('openings', 11420, 850, 860, [2, 14, 5]),
]
# (render, centre x, height, how far the foot sinks into the crest)
PIECES = [
    ('big/n-emerald', 500, 1110, 40),
    ('hero/b-amethyst', 2420, 820, 30),
    ('hero/k-topaz', 5300, 720, 30),
    ('hero/p-aquamarine', 6520, 430, 22),
    ('hero/r-sapphire', 7660, 620, 26),
    ('hero/q-ruby', 8850, 640, 30),
]
# Standing in front of the last phone: (render, centre x, foot y, height)
FRONT = [('big/n-jade', 10980, 2560, 600), ('big/n-opal', 11860, 2600, 520)]
GLOW = {'emerald': '#28e08a', 'amethyst': '#8a4bff', 'topaz': '#ff9a1f', 'aquamarine': '#28bdf5', 'sapphire': '#2f62ff',
        'ruby': '#ff2455', 'jade': '#3fcf86', 'opal': '#cfe0ff'}
# (id, stone, centre x, y, tilt)
CHIPS = [
    ('guardian', 'great', 1900, 2250, -5),
    ('duel', 'brilliant', 2990, 2300, 4),
    ('rush', 'best', 4230, 2470, -4),
    ('review', 'great', 5420, 2190, 4),
    ('walk', 'blunder', 6620, 2380, -4),
    ('home', 'best', 7920, 2440, -4),
    ('whole', 'great', 8960, 2230, 4),
    ('puzzles', 'brilliant', 10120, 2440, -3),
]
GLYPH = {'brilliant': '!!', 'great': '!', 'best': '★', 'excellent': '✓', 'mistake': '?', 'miss': '✕', 'blunder': '??', 'book': '♞'}

TEXT = {
    'ca': {
        'brand': ('Aprèn de les teves *pròpies partides*', 'Escacs al teu iPhone, sense compte'),
        'guardian': ('Desafia els *guardians*', 'Dotze rivals, un a cada cova'),
        'duel': ('Juguen amb *les seves peces*', 'Com més dura la pedra, més fort'),
        'rush': ('Contra *el rellotge*', 'Tres minuts i tres errors'),
        'review': ('Les teves partides, *revisades*', 'Precisió i moments clau, al telèfon'),
        'walk': ('Cada jugada, *amb el perquè*', 'Què hi havia millor, i per què'),
        'home': ('Una pedra *per tallar*', "Cada dia que entrenes, s'omple"),
        'whole': ('72 figures *per guanyar*', 'Completa un mineral i juga-hi'),
        'puzzles': ('Puzzles *a la teva mida*', '100.000 posicions de partides reals'),
        'openings': ('On guanyes *i on perds*', 'Les obertures de les teves partides'),
        'chips': {'guardian': 'Primera victòria', 'duel': 'Pista, si la vols', 'rush': 'Nou rècord', 'review': 'Jugada genial', 'walk': 'Pífia: hi havia g3', 'home': 'Pedra a punt', 'whole': 'Joc complet', 'puzzles': 'Mat en 1'},
    },
    'es': {
        'brand': ('Aprende de tus *propias partidas*', 'Ajedrez en tu iPhone, sin cuenta'),
        'guardian': ('Desafía a los *guardianes*', 'Doce rivales, uno en cada cueva'),
        'duel': ('Juegan con *sus piezas*', 'Cuanto más dura la piedra, más fuerte'),
        'rush': ('Contra *el reloj*', 'Tres minutos y tres errores'),
        'review': ('Tus partidas, *revisadas*', 'Precisión y momentos clave, en el teléfono'),
        'walk': ('Cada jugada, *con su porqué*', 'Qué había mejor, y por qué'),
        'home': ('Una piedra *por tallar*', 'Cada día que entrenas, se llena'),
        'whole': ('72 figuras *por ganar*', 'Completa un mineral y juega con él'),
        'puzzles': ('Puzzles *a tu medida*', '100.000 posiciones de partidas reales'),
        'openings': ('Dónde ganas *y dónde pierdes*', 'Las aperturas de tus partidas'),
        'chips': {'guardian': 'Primera victoria', 'duel': 'Pista, si la quieres', 'rush': 'Nuevo récord', 'review': 'Jugada genial', 'walk': 'Error grave: había g3', 'home': 'Piedra lista', 'whole': 'Juego completo', 'puzzles': 'Mate en 1'},
    },
    'en': {
        'brand': ('Learn from your *own games*', 'Chess on your iPhone, no account'),
        'guardian': ('Challenge the *guardians*', 'Twelve rivals, one in each cave'),
        'duel': ('They bring *their own pieces*', 'The harder the stone, the stronger'),
        'rush': ('Race *the clock*', 'Three minutes, three mistakes'),
        'review': ('Your games, *reviewed*', 'Accuracy and key moments, on your phone'),
        'walk': ('Every move, *explained*', 'What was better, and why'),
        'home': ('A stone *to cut*', 'It fills every day you train'),
        'whole': ('72 figures *to win*', 'Complete a mineral and play with it'),
        'puzzles': ('Puzzles *your size*', '100,000 positions from real games'),
        'openings': ('Where you win *and lose*', 'The openings from your own games'),
        'chips': {'guardian': 'First win', 'duel': 'Hint when you want it', 'rush': 'New record', 'review': 'Great move', 'walk': 'Blunder: g3 was there', 'home': 'Stone ready', 'whole': 'Set complete', 'puzzles': 'Mate in 1'},
    },
}
ORDER = ['brand', 'guardian', 'duel', 'rush', 'review', 'walk', 'home', 'whole', 'puzzles', 'openings']


def crest(x):
    g = GRAPH['graph']
    t = (x + 100) / (W + 200) * (len(g) - 1)
    i = max(0, min(len(g) - 2, int(t)))
    u = min(1.0, max(0.0, t - i))
    p0, p1, p2, p3 = g[max(0, i - 1)], g[i], g[i + 1], g[min(len(g) - 1, i + 2)]
    v = 0.5 * (2 * p1 + (p2 - p0) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (3 * p1 - p0 - 3 * p2 + p3) * u ** 3)
    return TOP - v * SPAN / 100


# ---------- 3D phones ----------

def scene(screen, rotation, bg):
    return {
        'size': '1500x2800', 'quality': 3, 'background': {'colors': [bg, bg], 'space': 'screen'},
        'effects': {'set': 'void', 'lighting': 'studio', 'ground': 'none', 'dof': 0, 'bloom': 0, 'vignette': 0, 'grain': 0,
                    'glint': 0.8, 'tonemap': 'agx'},
        'shots': [{'duration': 1, 'camera': {'pitch': 0, 'distance': 4.6, 'fov': 24},
                   'devices': [{'model': 'iphone', 'color': 'titanium', 'screen': screen, 'rotation': rotation}]}],
    }


def matte(black, white, out):
    """The phone without its backdrop, from the same shot over black and over white."""
    k = np.asarray(Image.open(black).convert('RGB'), np.float64)
    w = np.asarray(Image.open(white).convert('RGB'), np.float64)
    k0, w0 = k[0, 0].copy(), w[0, 0].copy()
    alpha = np.clip((1 - (w - k) / (w0 - k0)).mean(axis=2), 0, 1)
    alpha = np.clip(alpha / 0.55, 0, 1)          # the metal reflects the backdrop; inside the outline it is solid
    safe = np.maximum(alpha, 1e-3)[..., None]
    rgb = np.clip((k - (1 - alpha[..., None]) * k0) / safe, 0, 255)
    rgba = np.dstack([rgb, alpha * 255]).astype(np.uint8)
    image = Image.fromarray(rgba)
    image.crop(image.getchannel('A').point(lambda a: 255 if a > 8 else 0).getbbox()).save(out)


def phone(work, lang, raw, rotation):
    os.makedirs(f'{work}/phones', exist_ok=True)
    key = hashlib.sha1(open(raw, 'rb').read() + json.dumps(rotation).encode()).hexdigest()[:10]
    out = f'{work}/phones/{lang}-{os.path.basename(raw)[:-4]}-{key}.png'
    if not os.path.exists(out):
        shots = []
        for bg in ('#000000', '#ffffff'):
            path, png = f'{work}/phones/scene.json', f'{work}/phones/{bg[1:]}.png'
            json.dump(scene(raw, rotation, bg), open(path, 'w'))
            subprocess.run([FRESNEL, 'render', path, png, '--time', '0.5'], check=True, capture_output=True)
            shots.append(png)
        matte(shots[0], shots[1], out)
    return out


# ---------- the panorama ----------

def trimmed(work, name):
    out = f'{work}/{name}-cut.png'
    image = Image.open(f'{work}/{name}.png').convert('RGBA')
    image = image.crop(image.getchannel('A').point(lambda a: 255 if a > 20 else 0).getbbox())
    image.save(out)
    return out, image.width / image.height


def file(path):
    return 'file://' + path


def sky():
    """Light in the air behind each stretch of the range, and dust in it."""
    glows = ''.join(
        f'<ellipse cx="{(i + 0.5) * PANEL}" cy="{crest((i + 0.5) * PANEL) - 160}" rx="760" ry="620" fill="url(#g{i})"/>'
        for i in range(N))
    defs = ''.join(
        f'<radialGradient id="g{i}"><stop offset="0" stop-color="{c}" stop-opacity="0.30"/><stop offset="0.55" stop-color="{c}" stop-opacity="0.09"/>'
        f'<stop offset="1" stop-color="{c}" stop-opacity="0"/></radialGradient>' for i, c in enumerate(TONE))
    rng = np.random.default_rng(5)
    dust = ''.join(
        f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{r:.1f}" fill="#dfe8ff" opacity="{o:.2f}"/>'
        for x, y, r, o in zip(rng.uniform(0, W, 520), rng.uniform(520, 2000, 520), rng.uniform(0.8, 3.4, 520), rng.uniform(0.08, 0.5, 520)))
    return f'<svg class="full" width="{W}" height="{H}"><defs>{defs}</defs>{glows}{dust}</svg>'


def line():
    points = ' '.join(f'{x},{crest(x) - 18:.1f}' for x in range(-20, W + 40, 18))
    stops = ''.join(f'<stop offset="{(i + 0.5) / N:.4f}" stop-color="{c}"/>' for i, c in enumerate(TONE))
    return (f'<svg class="full" width="{W}" height="{H}"><defs><linearGradient id="l" gradientUnits="userSpaceOnUse" x1="0" x2="{W}" y1="0" y2="0">{stops}</linearGradient></defs>'
            f'<polyline points="{points}" fill="none" stroke="url(#l)" stroke-width="34" opacity="0.42" style="filter:blur(22px)"/>'
            f'<polyline points="{points}" fill="none" stroke="url(#l)" stroke-width="12" opacity="0.95" style="filter:blur(3px)"/>'
            f'<polyline points="{points}" fill="none" stroke="#fff" stroke-width="5" stroke-linejoin="round"/></svg>')


def stone(cls, x, y, size):
    return (f'<div class="stone" style="left:{x - size / 2:.0f}px;top:{y - size / 2:.0f}px;width:{size}px;height:{size}px">'
            f'<img src="{file(ART)}/stone-{cls}.png"><b style="font-size:{size * 0.42:.0f}px">{GLYPH[cls]}</b></div>')


def marks():
    """The stones of the moves that mattered, sitting on the graph where they happened."""
    out, last = [], -400
    n = len(GRAPH['graph']) - 1
    for ply, cls in GRAPH['marks']:
        if cls == 'best':
            continue
        x = (ply + 1) / n * (W + 200) - 100
        if 0 < x < W and x - last > 190:
            out.append(stone(cls, x, crest(x) - 18, 92))
            last = x
    return ''.join(out)


def pieces(work):
    out = []
    for name, x, height, sink in PIECES:
        path, ratio = trimmed(work, name)
        colour = GLOW[name.split('-')[-1]]
        width = height * ratio
        foot = min(crest(x - width * 0.3), crest(x), crest(x + width * 0.3)) + sink + (crest(x) - min(crest(x - width * 0.3), crest(x), crest(x + width * 0.3))) * 0.5
        out.append(f'<div class="halo" style="left:{x - height * 0.55:.0f}px;top:{foot - height * 0.8:.0f}px;width:{height * 1.1:.0f}px;height:{height * 0.9:.0f}px;background:radial-gradient(closest-side,{colour}66,{colour}00)"></div>'
                   f'<div class="pool" style="left:{x - width * 0.75:.0f}px;top:{foot - width * 0.16:.0f}px;width:{width * 1.5:.0f}px;height:{width * 0.36:.0f}px;background:radial-gradient(closest-side,{colour}cc,{colour}00)"></div>'
                   f'<img class="piece" src="{file(path)}" style="left:{x - width / 2:.0f}px;top:{foot - height:.0f}px;height:{height}px">')
    return ''.join(out)


def front(work):
    out = []
    for name, x, foot, height in FRONT:
        path, ratio = trimmed(work, name)
        out.append(f'<img class="piece" src="{file(path)}" style="left:{x - height * ratio / 2:.0f}px;top:{foot - height}px;height:{height}px">')
    return ''.join(out)


def words(lang):
    out = []
    for i, key in enumerate(ORDER):
        title, sub = TEXT[lang][key]
        title = title.replace('*', '<em style="color:%s">' % TONE[i], 1).replace('*', '</em>', 1)
        brand = f'<div class="brand"><img src="{file(REPO)}/web/a/icon.png"><span>Scachs</span></div>' if key == 'brand' else ''
        out.append(f'<div class="copy{" first" if brand else ""}" style="left:{i * PANEL + 88}px">{brand}<h1>{title}</h1><p>{sub}</p></div>')
    return ''.join(out)


def chips(lang):
    return ''.join(
        f'<div class="chip" style="left:{x}px;top:{y}px;transform:translate(-50%,-50%) rotate({tilt}deg)">'
        f'<i style="background-image:url({file(ART)}/stone-{cls}.png)"><b>{GLYPH[cls]}</b></i>{TEXT[lang]["chips"][key]}</div>'
        for key, cls, x, y, tilt in CHIPS)


def page(lang, work, phones):
    devices = ''.join(
        f'<img class="phone" src="{file(phones[name])}" style="left:{x - width / 2}px;top:{top}px;width:{width}px">'
        for name, x, top, width, _ in PHONES)
    return f'''<!doctype html><html lang="{lang}"><head><meta charset="utf-8"><style>
@font-face{{font-family:Scachs;src:url(file:///System/Library/Fonts/SFNS.ttf);font-weight:100 900}}
*{{margin:0;padding:0;box-sizing:border-box}}
html,body{{width:{W}px;height:{H}px;overflow:hidden;background:#030307;font-family:Scachs,sans-serif;font-optical-sizing:auto;-webkit-font-smoothing:antialiased}}
.full{{position:absolute;left:0;top:0;display:block}}
img{{display:block}}
.layer{{position:absolute;left:0;top:0;width:{W}px;height:{H}px}}
.back{{opacity:.78;filter:brightness(1.05) saturate(1.1)}}
.front{{filter:brightness(1.22) saturate(1.18) contrast(1.04)}}
.mist{{position:absolute;left:0;width:{W}px;top:1500px;height:700px;background:linear-gradient(transparent,rgba(80,100,160,.10) 55%,transparent)}}
.floor{{position:absolute;left:0;width:{W}px;top:2300px;height:{H - 2300}px;background:linear-gradient(transparent,rgba(3,3,7,.85))}}
.stone{{position:absolute;filter:drop-shadow(0 0 22px rgba(255,255,255,.45))}}
.stone img{{width:100%;height:100%}}
.stone b,.chip b{{position:absolute;inset:0;display:flex;align-items:center;justify-content:center;color:#fff;font-weight:800;text-shadow:0 2px 6px rgba(0,0,0,.55)}}
.halo,.pool{{position:absolute;border-radius:50%}}
.pool{{mix-blend-mode:screen}}
.piece{{position:absolute;filter:drop-shadow(0 30px 40px rgba(0,0,0,.65)) brightness(1.08) saturate(1.08)}}
.phone{{position:absolute;filter:drop-shadow(0 60px 80px rgba(0,0,0,.78)) drop-shadow(0 8px 22px rgba(0,0,0,.6))}}
.chip{{position:absolute;display:flex;align-items:center;gap:22px;padding:22px 40px 22px 24px;border-radius:40px;background:#f6f7fc;color:#0a0b12;font-size:44px;font-weight:700;white-space:nowrap;box-shadow:0 34px 60px rgba(0,0,0,.6),0 4px 14px rgba(0,0,0,.4)}}
.chip i{{position:relative;width:74px;height:74px;background-size:cover;font-style:normal}}
.chip b{{font-size:32px}}
.top{{position:absolute;left:0;top:0;width:{W}px;height:760px;background:linear-gradient(rgba(3,3,7,.92),rgba(3,3,7,.55) 62%,transparent)}}
.copy{{position:absolute;top:170px;width:1030px;color:#f7f8fd}}
.copy.first{{top:128px}}
h1{{font-size:112px;line-height:1.04;font-weight:750;letter-spacing:-.022em;text-wrap:balance}}
h1 em{{font-style:normal}}
p{{margin-top:30px;font-size:46px;font-weight:450;color:#a9afc8;letter-spacing:-.005em}}
.brand{{display:flex;align-items:center;gap:26px;margin-bottom:46px;font-size:62px;font-weight:750}}
.brand img{{width:96px;height:96px;border-radius:23px;box-shadow:0 0 0 1px rgba(255,255,255,.14)}}
.first h1{{font-size:104px}}
</style></head><body>
{sky()}
<img class="layer back" src="{file(work)}/back.png">
<div class="mist"></div>
<img class="layer front" src="{file(work)}/front.png">
{line()}
{marks()}
{pieces(work)}
<div class="floor"></div>
{devices}
{front(work)}
{chips(lang)}
<div class="top"></div>
{words(lang)}
<script>
document.fonts.ready.then(() => {{ for (const h of document.querySelectorAll('h1')) {{
  let size = parseFloat(getComputedStyle(h).fontSize);
  const lines = () => Math.round(h.offsetHeight / (size * 1.04));
  while ((lines() > 2 || h.scrollWidth > h.clientWidth) && size > 70) h.style.fontSize = (size -= 3) + 'px';
}} }});
</script>
</body></html>'''


def main():
    raw, work = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    for lang in sys.argv[3:] or ['ca', 'es', 'en']:
        phones = {name: phone(work, lang, f'{raw}/{lang}/{name}.png', rotation) for name, _, _, _, rotation in PHONES}
        html, png = f'{work}/panorama-{lang}.html', f'{work}/panorama-{lang}.png'
        open(html, 'w').write(page(lang, work, phones))
        subprocess.run([CHROME, '--headless=new', '--hide-scrollbars', '--force-device-scale-factor=1', '--allow-file-access-from-files',
                        f'--window-size={W},{H}', '--virtual-time-budget=20000', f'--screenshot={png}', file(html)],
                       check=True, capture_output=True)
        panorama = Image.open(png).convert('RGB')
        assert panorama.size == (W, H), panorama.size
        for i in range(N):
            panorama.crop((i * PANEL, 0, (i + 1) * PANEL, H)).save(f'{REPO}/AppStore/screenshots/{lang}/{i + 1:02d}.jpg', quality=94, subsampling=0, optimize=True)
        print('composed', lang)


if __name__ == '__main__':
    main()
