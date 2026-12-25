#!/usr/bin/env python3
"""Generate Mahjong Bloom icon/logo PNGs and synthesized WAV audio.
Ivory / jade / rose-gold garden theme. No external assets."""
import math, os, struct, wave
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def make_icon(size=1024):
    img = Image.new('RGB', (size, size))
    d = ImageDraw.Draw(img, 'RGBA')
    top, mid, bot = (10, 77, 62), (18, 122, 96), (7, 46, 54)
    for y in range(size):
        t = y / size
        c = lerp(top, mid, t * 2) if t < .5 else lerp(mid, bot, (t - .5) * 2)
        d.line([(0, y), (size, y)], fill=c)
    # soft radial glow + garden circles / leaves
    glow = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([size*.08, size*.02, size*.92, size*.78], fill=(255, 214, 170, 90))
    img = Image.alpha_composite(img.convert('RGBA'), glow.filter(ImageFilter.GaussianBlur(90)))
    d = ImageDraw.Draw(img, 'RGBA')
    blobs = Image.new('RGBA', (size, size), (0,0,0,0)); bd = ImageDraw.Draw(blobs)
    for (x, y, r, a) in [(.12,.16,90,80),(.88,.2,70,65),(.16,.86,80,60),(.86,.84,95,70),(.72,.08,42,80)]:
        bd.ellipse([size*x-r, size*y-r, size*x+r, size*y+r], fill=(140,255,210,a))
    img = Image.alpha_composite(img, blobs.filter(ImageFilter.GaussianBlur(38)))
    d = ImageDraw.Draw(img, 'RGBA')
    # leaves
    for (x, y, ang, s) in [(.16,.78,-35,1),(.84,.74,35,1),(.2,.24,-50,.7),(.82,.28,50,.7)]:
        leaf = Image.new('RGBA', (220, 120), (0,0,0,0)); ld = ImageDraw.Draw(leaf)
        ld.ellipse([5,25,215,95], fill=(46,204,140,235))
        ld.line([(15,60),(205,60)], fill=(220,255,235,200), width=6)
        leaf = leaf.resize((int(220*s), int(120*s))).rotate(ang, expand=True, resample=Image.BICUBIC)
        img.alpha_composite(leaf, (int(size*x-leaf.width/2), int(size*y-leaf.height/2)))
    d = ImageDraw.Draw(img, 'RGBA')
    # mahjong tile: rose-gold side, ivory face, jade inner border
    x0,y0,x1,y1 = size*.27,size*.13,size*.73,size*.87
    d.rounded_rectangle([x0+26,y0+34,x1+26,y1+34], radius=72, fill=(146,64,54,255))
    d.rounded_rectangle([x0+14,y0+20,x1+14,y1+20], radius=72, fill=(232,145,120,255))
    d.rounded_rectangle([x0,y0,x1,y1], radius=72, fill=(255,248,231,255), outline=(255,205,170,255), width=8)
    d.rounded_rectangle([x0+30,y0+30,x1-30,y1-30], radius=52, outline=(24,150,116,255), width=10)
    # gloss sweep
    gloss = Image.new('RGBA', (size,size),(0,0,0,0)); gd=ImageDraw.Draw(gloss)
    gd.polygon([(x0+40,y1-40),(x0+190,y0+30),(x0+300,y0+30),(x0+150,y1-40)], fill=(255,255,255,70))
    mask = Image.new('L',(size,size),0); ImageDraw.Draw(mask).rounded_rectangle([x0,y0,x1,y1],radius=72,fill=255)
    img.paste(Image.alpha_composite(img,gloss),(0,0),mask)
    d = ImageDraw.Draw(img,'RGBA')
    # blooming flower: 6 rose petals, gold centre
    cx,cy = size*.5,size*.43
    for i in range(6):
        a = math.radians(i*60-90); px,py = cx+math.cos(a)*size*.105, cy+math.sin(a)*size*.105
        petal = Image.new('RGBA',(220,300),(0,0,0,0)); pd=ImageDraw.Draw(petal)
        pd.ellipse([20,10,200,290], fill=(244,114,160,255), outline=(255,190,205,255), width=8)
        pd.ellipse([65,45,155,245], fill=(255,167,196,220))
        petal = petal.rotate(-math.degrees(a)-90, expand=True, resample=Image.BICUBIC)
        img.alpha_composite(petal,(int(px-petal.width/2),int(py-petal.height/2)))
    d = ImageDraw.Draw(img,'RGBA')
    d.ellipse([cx-58,cy-58,cx+58,cy+58], fill=(255,196,64,255), outline=(255,230,160,255), width=8)
    for i in range(8):
        a=math.radians(i*45); d.ellipse([cx+math.cos(a)*34-9,cy+math.sin(a)*34-9,cx+math.cos(a)*34+9,cy+math.sin(a)*34+9], fill=(184,105,20,255))
    # bamboo stalk under flower
    d.rounded_rectangle([cx-16,size*.66,cx+16,size*.80],radius=16,fill=(24,150,116,255))
    d.line([(cx-16,size*.705),(cx+16,size*.705)],fill=(255,248,231,255),width=7)
    d.line([(cx-16,size*.755),(cx+16,size*.755)],fill=(255,248,231,255),width=7)
    # sparkles
    for (x,y,s) in [(.2,.14,34),(.83,.16,26),(.78,.88,30),(.16,.55,20)]:
        px,py=size*x,size*y
        d.polygon([(px,py-s),(px+s*.25,py-s*.25),(px+s,py),(px+s*.25,py+s*.25),(px,py+s),(px-s*.25,py+s*.25),(px-s,py),(px-s*.25,py-s*.25)], fill=(255,236,170,240))
    return img.convert('RGB')

def write_wav(path, samples, rate=44100):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path,'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b''.join(struct.pack('<h', max(-32767,min(32767,int(s*32767)))) for s in samples))

def tone(freq, dur, rate=44100, vol=.5, decay=4.0, kind='sine'):
    out=[]
    for i in range(int(dur*rate)):
        t=i/rate; env=math.exp(-decay*t)*(1-math.exp(-80*t))
        v=math.sin(2*math.pi*freq*t)+.35*math.sin(4*math.pi*freq*t)+.12*math.sin(6*math.pi*freq*t)
        if kind=='buzz': v=math.sin(2*math.pi*freq*t)*.8+math.sin(2*math.pi*freq*1.5*t)*.3
        out.append(vol*env*v/1.4)
    return out

def mix(*tracks):
    n=max(len(t) for t in tracks); out=[0.0]*n
    for tr in tracks:
        for i,v in enumerate(tr): out[i]+=v
    peak=max(1.0,max(abs(v) for v in out)); return [v/peak*.92 for v in out]

def seq(notes, rate=44100, vol=.5, decay=3.0):
    tracks=[]
    for start,freq,dur in notes:
        tr=[0.0]*int(start*rate)+tone(freq,dur,rate,vol,decay); tracks.append(tr)
    return mix(*tracks)

def audio():
    a=os.path.join(ROOT,'assets','audio')
    write_wav(f'{a}/click.wav', tone(880,.12,vol=.45,decay=18))
    write_wav(f'{a}/select.wav', seq([(0,1046,.18),(0.05,1568,.22)],vol=.45))
    write_wav(f'{a}/match.wav', seq([(0,1046,.4),(.07,1318,.4),(.14,1568,.55),(.21,2093,.6)],vol=.5))
    write_wav(f'{a}/wrong.wav', tone(196,.35,vol=.5,decay=5,kind='buzz'))
    write_wav(f'{a}/hint.wav', seq([(0,1568,.3),(.12,2093,.4)],vol=.4))
    write_wav(f'{a}/shuffle.wav', seq([(i*.06,700+i*140,.18) for i in range(6)],vol=.4,decay=8))
    write_wav(f'{a}/win.wav', seq([(0,523,.5),(.14,659,.5),(.28,784,.5),(.42,1046,.9),(.56,1318,.9)],vol=.55))
    write_wav(f'{a}/lose.wav', seq([(0,392,.5),(.22,330,.5),(.44,262,1.0)],vol=.5,decay=2.2))
    write_wav(f'{a}/levelup.wav', seq([(0,784,.35),(.1,1046,.35),(.2,1568,.7)],vol=.5))
    # 32s gentle pentatonic garden melody + soft bass, loopable (22050 Hz)
    rate=22050; scale=[523.25,587.33,659.25,783.99,880.0,1046.5]
    melody=[0,2,4,3,2,4,5,4, 3,2,1,2,0,1,2,None, 0,2,4,5,4,3,2,3, 1,2,0,None,1,2,0,None]
    notes=[]
    for i,n in enumerate(melody):
        if n is not None: notes.append((i*1.0,scale[n],1.6))
        if i%4==0: notes.append((i*1.0,scale[[0,3,4,2][(i//4)%4]]/2,3.6))
    write_wav(f'{a}/music.wav', seq(notes,rate=rate,vol=.34,decay=1.1),rate=rate)

if __name__=='__main__':
    icon=make_icon()
    os.makedirs(os.path.join(ROOT,'assets'),exist_ok=True)
    icon.save(os.path.join(ROOT,'assets','logo.png'))
    icon.resize((512,512),Image.LANCZOS).save(os.path.join(ROOT,'assets','icon.png'))
    for folder,px in [('mipmap-mdpi',48),('mipmap-hdpi',72),('mipmap-xhdpi',96),('mipmap-xxhdpi',144),('mipmap-xxxhdpi',192)]:
        p=os.path.join(ROOT,'android','app','src','main','res',folder); os.makedirs(p,exist_ok=True)
        icon.resize((px,px),Image.LANCZOS).save(os.path.join(p,'ic_launcher.png'))
    audio(); print('assets generated')
