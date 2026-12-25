#!/usr/bin/env python3
"""Generate Bubble Bakery icon/logo PNGs and synthesized WAV audio.
Cream / blush / mint patisserie theme. No external assets: a glossy
cupcake with pastry bubbles, drawn with PIL shapes."""
import math, os, struct, wave
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

FLAVOURS = [(255, 92, 138), (46, 211, 166), (255, 201, 60),
            (74, 141, 255), (155, 107, 255), (154, 91, 51)]

def bubble(d, cx, cy, r, base):
    d.ellipse([cx-r+4, cy-r+r*.16, cx+r+4, cy+r+r*.16], fill=(90, 40, 50, 70))
    for i in range(12, 0, -1):
        t = i/12
        col = lerp(base, (255, 255, 255), (1-t)*.45) if t > .5 else lerp(base, (0, 0, 0), (.5-t)*.4)
        rr = r*t
        ox, oy = cx - r*.3*(1-t), cy - r*.35*(1-t)
        d.ellipse([ox-rr, oy-rr, ox+rr, oy+rr], fill=col+(255,))
    d.arc([cx-r*.62, cy-r*.62, cx+r*.62, cy+r*.62], 20, 340,
          fill=(255, 255, 255, 95), width=max(3, int(r*.09)))
    d.ellipse([cx-r*.62, cy-r*.78, cx-r*.08, cy-r*.42], fill=(255, 255, 255, 215))

def make_icon(size=1024):
    img = Image.new('RGB', (size, size))
    d = ImageDraw.Draw(img, 'RGBA')
    top, mid, bot = (255, 246, 226), (255, 217, 228), (255, 183, 205)
    for y in range(size):
        t = y/size
        c = lerp(top, mid, t*2) if t < .5 else lerp(mid, bot, (t-.5)*2)
        d.line([(0, y), (size, y)], fill=c)
    # soft background bubbles
    bg = Image.new('RGBA', (size, size), (0, 0, 0, 0)); bd = ImageDraw.Draw(bg)
    for (x, y, r) in [(.12, .14, 60), (.88, .12, 46), (.08, .55, 38),
                      (.93, .5, 56), (.2, .88, 44), (.84, .86, 36)]:
        bd.ellipse([size*x-r, size*y-r, size*x+r, size*y+r],
                   outline=(255, 255, 255, 190), width=7)
        bd.ellipse([size*x-r*.55, size*y-r*.6, size*x-r*.1, size*y-r*.15],
                   fill=(255, 255, 255, 200))
    img = Image.alpha_composite(img.convert('RGBA'), bg)
    d = ImageDraw.Draw(img, 'RGBA')
    cx = size*.5
    # cupcake wrapper
    top_y, bot_y = size*.62, size*.92
    d.polygon([(cx-size*.27, top_y), (cx+size*.27, top_y),
               (cx+size*.19, bot_y), (cx-size*.19, bot_y)],
              fill=(255, 182, 46, 255), outline=(255, 255, 255, 255))
    for i in range(-3, 4):
        x0 = cx + i*size*.072
        d.line([(x0, top_y+8), (cx + i*size*.05, bot_y-8)],
               fill=(224, 138, 20, 255), width=13)
        d.line([(x0-7, top_y+8), (cx + i*size*.05-7, bot_y-8)],
               fill=(255, 224, 150, 200), width=5)
    d.rounded_rectangle([cx-size*.30, top_y-size*.035, cx+size*.30, top_y+size*.035],
                        radius=26, fill=(255, 92, 138, 255),
                        outline=(255, 255, 255, 255), width=6)
    # frosting scoops (big glossy bubbles)
    bubble(d, cx-size*.20, size*.55, size*.145, FLAVOURS[1])
    bubble(d, cx+size*.20, size*.55, size*.145, FLAVOURS[3])
    bubble(d, cx, size*.47, size*.175, FLAVOURS[0])
    bubble(d, cx-size*.11, size*.33, size*.115, FLAVOURS[2])
    bubble(d, cx+size*.12, size*.32, size*.105, FLAVOURS[4])
    # cherry on top
    bubble(d, cx, size*.20, size*.085, (230, 30, 70))
    d.line([(cx, size*.14), (cx+size*.05, size*.07)], fill=(90, 52, 39, 255), width=11)
    d.ellipse([cx+size*.03, size*.045, cx+size*.13, size*.10], fill=(46, 190, 130, 255))
    # sprinkles
    import random
    rng = random.Random(3)
    for _ in range(46):
        x = cx + rng.uniform(-.24, .24)*size
        y = size*rng.uniform(.30, .60)
        a = rng.uniform(0, math.pi)
        col = FLAVOURS[rng.randrange(len(FLAVOURS))]
        d.line([(x, y), (x+math.cos(a)*22, y+math.sin(a)*22)],
               fill=col+(255,), width=8)
    # sparkles
    for (x, y, s) in [(.16, .30, 30), (.85, .34, 24), (.78, .68, 20)]:
        bx, by = size*x, size*y
        d.polygon([(bx, by-s), (bx+s*.25, by-s*.25), (bx+s, by), (bx+s*.25, by+s*.25),
                   (bx, by+s), (bx-s*.25, by+s*.25), (bx-s, by), (bx-s*.25, by-s*.25)],
                  fill=(255, 205, 80, 240))
    gloss = Image.new('RGBA', (size, size), (0, 0, 0, 0)); gd = ImageDraw.Draw(gloss)
    gd.ellipse([-size*.3, -size*.55, size*1.3, size*.28], fill=(255, 255, 255, 52))
    img = Image.alpha_composite(img, gloss.filter(ImageFilter.GaussianBlur(40)))
    return img.convert('RGB')

def write_wav(path, samples, rate=44100):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b''.join(struct.pack('<h', max(-32767, min(32767, int(s*32767)))) for s in samples))

def tone(freq, dur, rate=44100, vol=.5, decay=4.0, kind='sine', sweep=0.0):
    out = []
    for i in range(int(dur*rate)):
        t = i/rate; env = math.exp(-decay*t)*(1-math.exp(-80*t))
        f = freq * (1 + sweep*t)
        v = math.sin(2*math.pi*f*t) + .35*math.sin(4*math.pi*f*t) + .12*math.sin(6*math.pi*f*t)
        if kind == 'buzz': v = math.sin(2*math.pi*f*t)*.8 + math.sin(2*math.pi*f*1.5*t)*.3
        if kind == 'bubble': v = math.sin(2*math.pi*f*t + 2.2*math.sin(2*math.pi*9*t))
        if kind == 'pop': v = math.sin(2*math.pi*f*(1+3*math.exp(-40*t))*t)
        out.append(vol*env*v/1.4)
    return out

def mix(*tracks):
    n = max(len(t) for t in tracks); out = [0.0]*n
    for tr in tracks:
        for i, v in enumerate(tr): out[i] += v
    peak = max(1.0, max(abs(v) for v in out)); return [v/peak*.92 for v in out]

def seq(notes, rate=44100, vol=.5, decay=3.0, kind='sine'):
    tracks = []
    for start, freq, dur in notes:
        tracks.append([0.0]*int(start*rate) + tone(freq, dur, rate, vol, decay, kind))
    return mix(*tracks)

def audio():
    a = os.path.join(ROOT, 'assets', 'audio')
    write_wav(f'{a}/click.wav', tone(820, .12, vol=.45, decay=18, kind='pop'))
    write_wav(f'{a}/select.wav', seq([(0, 740, .16), (0.05, 1108, .2)], vol=.45, kind='pop'))
    write_wav(f'{a}/shoot.wav', tone(460, .3, vol=.55, decay=6, sweep=3.0, kind='bubble'))
    write_wav(f'{a}/match.wav', seq([(0, 880, .3), (.05, 1174, .3), (.1, 1568, .4),
                                     (.16, 2093, .5)], vol=.5, kind='pop'))
    write_wav(f'{a}/bomb.wav', mix(tone(90, .6, vol=.8, decay=5, kind='buzz'),
                                   seq([(0, 523, .3), (.08, 784, .3), (.16, 1046, .45)],
                                       vol=.45, kind='pop')))
    write_wav(f'{a}/wrong.wav', tone(196, .35, vol=.5, decay=5, kind='buzz'))
    write_wav(f'{a}/hint.wav', seq([(0, 1318, .3), (.12, 1760, .4)], vol=.4, kind='pop'))
    write_wav(f'{a}/rainbow.wav', seq([(i*.07, f, .4) for i, f in
                                       enumerate([587, 740, 880, 1174, 1480, 1760])],
                                      vol=.45, kind='pop'))
    write_wav(f'{a}/shuffle.wav', seq([(i*.06, 660+i*130, .18) for i in range(6)],
                                      vol=.4, decay=8, kind='pop'))
    write_wav(f'{a}/win.wav', seq([(0, 587, .5), (.14, 740, .5), (.28, 880, .5),
                                   (.42, 1174, .9), (.56, 1480, .9)], vol=.55, kind='pop'))
    write_wav(f'{a}/lose.wav', seq([(0, 392, .5), (.22, 330, .5), (.44, 262, 1.0)],
                                   vol=.5, decay=2.2))
    write_wav(f'{a}/levelup.wav', seq([(0, 740, .35), (.1, 988, .35), (.2, 1480, .7)],
                                      vol=.5, kind='pop'))
    rate = 22050; scale = [440.0, 493.88, 587.33, 659.25, 739.99, 880.0]
    melody = [2, 3, 4, 3, 2, 3, 1, 2, 0, 1, 2, None, 3, 2, 1, None,
              2, 3, 4, 5, 4, 3, 2, 1, 2, 3, 2, None, 1, 0, 1, None,
              2, 3, 4, 3]
    notes = []
    for i, n in enumerate(melody):
        if n is not None: notes.append((i*0.9, scale[n], 1.7))
        if i % 4 == 0: notes.append((i*0.9, scale[[0, 2, 3, 1][(i//4) % 4]]/2, 3.8))
    write_wav(f'{a}/music.wav', seq(notes, rate=rate, vol=.32, decay=1.0, kind='bubble'),
              rate=rate)

if __name__ == '__main__':
    icon = make_icon()
    os.makedirs(os.path.join(ROOT, 'assets'), exist_ok=True)
    icon.save(os.path.join(ROOT, 'assets', 'logo.png'))
    icon.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, 'assets', 'icon.png'))
    for folder, px in [('mipmap-mdpi', 48), ('mipmap-hdpi', 72), ('mipmap-xhdpi', 96),
                       ('mipmap-xxhdpi', 144), ('mipmap-xxxhdpi', 192)]:
        p = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res', folder)
        os.makedirs(p, exist_ok=True)
        icon.resize((px, px), Image.LANCZOS).save(os.path.join(p, 'ic_launcher.png'))
    audio(); print('assets generated')
