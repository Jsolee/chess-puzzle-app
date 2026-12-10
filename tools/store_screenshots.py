"""Composes the nine store screenshots per language into AppStore/screenshots/<lang>/.

Usage: python3 tools/store_screenshots.py <raw dir> <knight render.png> [ca es en]
<raw dir>/<lang>/{review,walk,home,puzzles,train,themes,openings,boards}.png are simulator captures (DEBUG `-scene`);
the knight is `tools/gems/gems.py` job n:amethyst.
"""
import os
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
REPO=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW=KNIGHT=''
ART=REPO+'/Scachs/Resources/Art'
W,H=1206,2622

def font(size, weight):
    f=ImageFont.truetype('/System/Library/Fonts/SFNS.ttf', size)
    f.set_variation_by_axes([100, 96 if size>60 else 28, 400, weight])
    return f

GLOW={'sapphire':(40,80,255),'emerald':(30,200,120),'aquamarine':(40,180,230),'amethyst':(130,70,240),'ruby':(230,40,90),'topaz':(240,150,40)}
SHOTS=[('review','emerald'),('walk','amethyst'),('home','sapphire'),('puzzles','aquamarine'),('train','sapphire'),('themes','ruby'),('openings','emerald'),('boards','topaz')]
TEXT={
 'ca':{'cover':('Scachs','Aprèn de les teves\npròpies partides'),
  'review':('Les teves partides,\nrevisades','Precisió i moments clau, al teu iPhone'),
  'walk':('Cada jugada,\namb el perquè',"Què hi havia millor, i per què"),
  'home':('Una gemma\nper constància',"Cada dia que entrenes, s'omple"),
  'puzzles':('Puzzles\na la teva mida','100.000 posicions de partides reals'),
  'train':('Tot per\nmillorar','Puzzles, lliçons, temes i joc a cegues'),
  'themes':('45 temes\nque creixen','Cada tàctica i cada mat, un cristall'),
  'openings':('On guanyes\ni on perds','Les obertures de les teves partides'),
  'boards':('Guanya fusta\ni marbre','Analitzant uns quants dies seguits')},
 'es':{'cover':('Scachs','Aprende de tus\npropias partidas'),
  'review':('Tus partidas,\nrevisadas','Precisión y momentos clave, en tu iPhone'),
  'walk':('Cada jugada,\ncon su porqué','Qué había mejor, y por qué'),
  'home':('Una gema\npor constancia','Cada día que entrenas, se llena'),
  'puzzles':('Puzzles\na tu medida','100.000 posiciones de partidas reales'),
  'train':('Todo para\nmejorar','Puzzles, lecciones, temas y juego a ciegas'),
  'themes':('45 temas\nque crecen','Cada táctica y cada mate, un cristal'),
  'openings':('Dónde ganas\ny dónde pierdes','Las aperturas de tus partidas'),
  'boards':('Gana madera\ny mármol','Analizando varios días seguidos')},
 'en':{'cover':('Scachs','Learn from your\nown games'),
  'review':('Your games,\nreviewed','Accuracy and key moments, on your iPhone'),
  'walk':('Every move,\nexplained','What was better, and why'),
  'home':('A gem for\nkeeping at it','It fills every day you train'),
  'puzzles':('Puzzles\nyour size','100,000 positions from real games'),
  'train':('Everything\nto improve','Puzzles, lessons, themes and blindfold'),
  'themes':('45 themes\nthat grow','Every tactic and mate, a crystal'),
  'openings':('Where you win\nand lose','The openings from your own games'),
  'boards':('Earn wood\nand marble','By analysing a few days in a row')},
}

def fade(size, stops):
    """vertical alpha ramp from (y, alpha) stops"""
    w,h=size
    col=Image.new('L',(1,h))
    for y in range(h):
        t=y/(h-1)
        for (a,va),(b,vb) in zip(stops,stops[1:]):
            if a<=t<=b:
                col.putpixel((0,y), int(va+(vb-va)*((t-a)/(b-a) if b>a else 0))); break
    return col.resize((w,h))

def ground(gem, cave_top=0):
    bg=Image.new('RGB',(W,H),(3,3,6))
    cave=Image.open(f'{ART}/cave-{gem}.jpg').convert('RGB')
    cave=cave.resize((W, round(cave.height*W/cave.width)), Image.LANCZOS)
    bg.paste(cave,(0,cave_top), fade(cave.size,[(0,170),(0.12,255),(0.7,255),(1,0)]))
    return bg.convert('RGBA')

def glow(bg, box, colour, alpha, blur):
    g=Image.new('RGBA',bg.size,(0,0,0,0))
    ImageDraw.Draw(g).ellipse(box, fill=colour+(alpha,))
    bg.alpha_composite(g.filter(ImageFilter.GaussianBlur(blur)))

def centred(draw, text, y, f, fill, spacing):
    for line in text.split('\n'):
        w=draw.textlength(line, font=f)
        draw.text(((W-w)/2, y), line, font=f, fill=fill)
        y+=spacing
    return y

def headline(bg, title, sub):
    shade=Image.new('RGBA',(W,760),(2,2,5,0))
    shade.putalpha(fade((W,760),[(0,225),(0.6,170),(1,0)]))
    bg.alpha_composite(shade)
    d=ImageDraw.Draw(bg)
    size=112
    while max(d.textlength(l,font=font(size,760)) for l in title.split('\n'))>W-110: size-=4
    y=centred(d,title,150,font(size,760),(248,248,252),int(size*1.12))
    s=46
    while d.textlength(sub,font=font(s,450))>W-100: s-=2
    centred(d,sub,y+34,font(s,450),(178,184,205),60)

def rounded(size, r):
    m=Image.new('L',(size[0]*3,size[1]*3),0)
    ImageDraw.Draw(m).rounded_rectangle((0,0,size[0]*3-1,size[1]*3-1), radius=r*3, fill=255)
    return m.resize(size, Image.LANCZOS)

def phone(bg, shot, top):
    sw=920; sh=round(shot.height*sw/shot.width)
    shot=shot.convert('RGB').resize((sw,sh), Image.LANCZOS)
    d=ImageDraw.Draw(shot)
    d.rounded_rectangle((sw/2-140, 26, sw/2+140, 106), radius=40, fill=(0,0,0))
    b=18; fw,fh=sw+2*b, sh+2*b; x=(W-fw)//2
    shadow=Image.new('RGBA',bg.size,(0,0,0,0))
    ImageDraw.Draw(shadow).rounded_rectangle((x,top+30,x+fw,top+fh+30), radius=140, fill=(0,0,0,230))
    bg.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(50)))
    rim=Image.new('RGBA',(fw,fh),(0,0,0,0))
    ramp=Image.new('RGB',(fw,fh)); rd=ImageDraw.Draw(ramp)
    for y in range(fh):
        t=y/fh; v=int(150-95*min(t*2.4,1))
        rd.line((0,y,fw,y), fill=(v,v+3,v+14))
    rim.paste(ramp,(0,0),rounded((fw,fh),136))
    inner=Image.new('RGBA',(sw+8,sh+8),(0,0,0,255))
    rim.paste(inner,(b-4,b-4),rounded((sw+8,sh+8),122))
    rim.paste(shot,(b,b),rounded((sw,sh),118))
    bg.alpha_composite(rim,(x,top))

def cover(lang):
    title,sub=TEXT[lang]['cover']
    top=520
    bg=ground('amethyst', top)
    cave_h=round(W*1.16); foot=top+int(cave_h*0.7683)
    glow(bg,(170,foot-1000,1036,foot+60),GLOW['amethyst'],120,150)
    k=Image.open(KNIGHT).convert('RGBA')
    k=k.crop(k.getchannel('A').point(lambda a:255 if a>20 else 0).getbbox())
    kh=1080; k=k.resize((round(k.width*kh/k.height),kh), Image.LANCZOS)
    bg.alpha_composite(k,((W-k.width)//2+14, foot-kh+46))
    d=ImageDraw.Draw(bg)
    centred(d,title,230,font(250,800),(250,250,255),0)
    centred(d,sub,2190,font(82,650),(235,236,246),100)
    return bg.convert('RGB')

def page(lang,name,gem):
    bg=ground(gem, -120)
    glow(bg,(60,700,1146,1900),GLOW[gem],70,190)
    title,sub=TEXT[lang][name]
    phone(bg, Image.open(f'{RAW}/{lang}/{name}.png'), 610)
    headline(bg,title,sub)
    return bg.convert('RGB')

if __name__=='__main__':
    RAW,KNIGHT=sys.argv[1],sys.argv[2]
    langs=sys.argv[3:] or ['ca','es','en']
    for lang in langs:
        out=f'{REPO}/AppStore/screenshots/{lang}'
        cover(lang).save(f'{out}/01.png', optimize=True)
        for i,(name,gem) in enumerate(SHOTS, start=2):
            page(lang,name,gem).save(f'{out}/{i:02d}.png', optimize=True)
        print('composed',lang)
