#!/usr/bin/env python3
"""Generate Pixel Reef icon/logo PNGs and synthesized WAV audio.
Navy / cyan / coral deep-sea theme. No external assets: the logo is a
glossy pixel-art tropical fish over coral, drawn pixel by pixel."""
import math, os, struct, wave
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

FISH = [
    "......PP........",
    ".....PPPP.......",
    "..OO.PPPP.......",
    ".OOOOYYYYYY.....",
    "OOOOYYYYYYYYY...",
    "OOOYYOOYYYYYKY..",
    ".OOOYYOOYYYYY...",
    "..OOYYYYYYYY....",
    ".OOOYYYYYY......",
    "OOO...TT........",
    "..OO..TTT.......",
    "................",
]
PALETTE = {'Y': (255, 201, 64), 'O': (255, 122, 89), 'P': (244, 114, 160),
           'W': (255, 255, 255), 'K': (8, 32, 56), 'T': (46, 196, 182)}

def make_icon(size=1024):
    img = Image.new('RGB', (size, size))
    d = ImageDraw.Draw(img, 'RGBA')
    top, mid, bot = (16, 92, 140), (7, 52, 96), (3, 22, 52)
    for y in range(size):
        t = y / size
        c = lerp(top, mid, t * 2) if t < .5 else lerp(mid, bot, (t - .5) * 2)
        d.line([(0, y), (size, y)], fill=c)
    rays = Image.new('RGBA', (size, size), (0, 0, 0, 0)); rd = ImageDraw.Draw(rays)
    for x in [.08, .3, .52, .74]:
        rd.polygon([(size*x, 0), (size*(x+.1), 0), (size*(x+.34), size*.82),
                    (size*(x+.12), size*.82)], fill=(140, 230, 255, 42))
    img = Image.alpha_composite(img.convert('RGBA'), rays.filter(ImageFilter.GaussianBlur(26)))
    d = ImageDraw.Draw(img, 'RGBA')
    d.ellipse([-size*.25, size*.86, size*1.25, size*1.3], fill=(240, 214, 160, 255))
    d.ellipse([-size*.25, size*.86, size*1.25, size*1.3], outline=(255, 236, 190, 255), width=6)
    for base, col in [(.08, (32, 190, 130)), (.16, (24, 160, 110)),
                      (.86, (32, 190, 130)), (.94, (24, 160, 110))]:
        pts = [(size*(base + .022*math.sin(y*11 + base*40)), size*y)
               for y in [i/40 for i in range(18, 37)]]
        d.line(pts, fill=col+(255,), width=18, joint='curve')
        d.line(pts, fill=(170, 255, 215, 160), width=8, joint='curve')
    for cx, col, hi in [(.22, (255, 107, 138), (255, 190, 205)),
                        (.78, (255, 122, 89), (255, 200, 170)),
                        (.5, (170, 100, 255), (220, 190, 255))]:
        for i in range(7):
            x0 = size*cx + (i-3)*size*.032
            h = size*(.10 + .05*((i*37) % 3)/2)
            lean = (i-3)*size*.02
            d.line([(x0, size*.97), (x0+lean, size*.97-h)], fill=col+(255,), width=28)
            d.ellipse([x0+lean-24, size*.97-h-24, x0+lean+24, size*.97-h+24], fill=col+(255,))
            d.ellipse([x0+lean-13, size*.97-h-16, x0+lean+5, size*.97-h+2], fill=hi+(230,))
    cx, cy = size*.36, size*.93
    pts = []
    for i in range(10):
        a = math.radians(i*36 - 90); r = size*.055 if i % 2 == 0 else size*.024
        pts.append((cx + math.cos(a)*r, cy + math.sin(a)*r*.8))
    d.polygon(pts, fill=(255, 92, 92, 255), outline=(255, 200, 180, 255))
    px = size * .052
    ox, oy = size*.5 - px*8, size*.40 - px*6
    shadow = Image.new('RGBA', (size, size), (0, 0, 0, 0)); sd = ImageDraw.Draw(shadow)
    for row, line in enumerate(FISH):
        for col, ch in enumerate(line):
            if ch == '.': continue
            x, y = ox + col*px, oy + row*px
            sd.rounded_rectangle([x+8, y+16, x+px-2, y+px+6], radius=px*.28, fill=(0, 10, 30, 130))
    img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(14)))
    d = ImageDraw.Draw(img, 'RGBA')
    for row, line in enumerate(FISH):
        for col, ch in enumerate(line):
            if ch == '.': continue
            x, y = ox + col*px, oy + row*px
            base = PALETTE[ch]
            d.rounded_rectangle([x+2, y+2, x+px-2, y+px-2], radius=px*.30,
                                fill=base+(255,), outline=lerp(base, (255, 255, 255), .45)+(255,), width=3)
            d.ellipse([x+px*.16, y+px*.10, x+px*.52, y+px*.34], fill=(255, 255, 255, 120))
    for (x, y, r) in [(.72, .16, 34), (.80, .30, 24), (.66, .06, 20),
                      (.20, .20, 26), (.13, .34, 17), (.88, .12, 15)]:
        bx, by = size*x, size*y
        d.ellipse([bx-r, by-r, bx+r, by+r], outline=(190, 240, 255, 220), width=6)
        d.ellipse([bx-r*.55, by-r*.6, bx-r*.1, by-r*.15], fill=(255, 255, 255, 200))
    for (x, y, s) in [(.16, .12, 30), (.86, .52, 24), (.10, .58, 20)]:
        bx, by = size*x, size*y
        d.polygon([(bx, by-s), (bx+s*.25, by-s*.25), (bx+s, by), (bx+s*.25, by+s*.25),
                   (bx, by+s), (bx-s*.25, by+s*.25), (bx-s, by), (bx-s*.25, by-s*.25)],
                  fill=(255, 240, 190, 235))
    gloss = Image.new('RGBA', (size, size), (0, 0, 0, 0)); gd = ImageDraw.Draw(gloss)
    gd.ellipse([-size*.3, -size*.55, size*1.3, size*.28], fill=(255, 255, 255, 46))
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
    write_wav(f'{a}/click.wav', tone(740, .12, vol=.45, decay=18, kind='bubble'))
    write_wav(f'{a}/select.wav', seq([(0, 880, .18), (0.05, 1318, .22)], vol=.45, kind='bubble'))
    write_wav(f'{a}/shoot.wav', tone(520, .28, vol=.55, decay=6, sweep=2.6))
    write_wav(f'{a}/match.wav', seq([(0, 784, .35), (.06, 1046, .35), (.12, 1318, .45),
                                     (.18, 1760, .55)], vol=.5, kind='bubble'))
    write_wav(f'{a}/wrong.wav', tone(174, .35, vol=.5, decay=5, kind='buzz'))
    write_wav(f'{a}/hint.wav', seq([(0, 1318, .3), (.12, 1760, .4)], vol=.4, kind='bubble'))
    write_wav(f'{a}/rainbow.wav', seq([(i*.07, f, .4) for i, f in
                                       enumerate([523, 659, 784, 1046, 1318, 1568])], vol=.45, kind='bubble'))
    write_wav(f'{a}/shuffle.wav', seq([(i*.06, 600+i*120, .18) for i in range(6)], vol=.4, decay=8, kind='bubble'))
    write_wav(f'{a}/win.wav', seq([(0, 523, .5), (.14, 659, .5), (.28, 784, .5),
                                   (.42, 1046, .9), (.56, 1318, .9)], vol=.55, kind='bubble'))
    write_wav(f'{a}/lose.wav', seq([(0, 370, .5), (.22, 311, .5), (.44, 247, 1.0)], vol=.5, decay=2.2))
    write_wav(f'{a}/levelup.wav', seq([(0, 659, .35), (.1, 880, .35), (.2, 1318, .7)], vol=.5, kind='bubble'))
    rate = 22050; scale = [392.0, 440.0, 523.25, 587.33, 659.25, 783.99]
    melody = [2, 4, 3, 4, 5, 4, 3, 2, 1, 2, 3, None, 2, 1, 0, None,
              2, 4, 5, 4, 3, 4, 2, 3, 1, 2, 0, None, 1, 2, 3, None,
              4, 3, 2, 1]
    notes = []
    for i, n in enumerate(melody):
        if n is not None: notes.append((i*1.0, scale[n], 1.9))
        if i % 4 == 0: notes.append((i*1.0, scale[[0, 2, 3, 1][(i//4) % 4]]/2, 4.2))
    write_wav(f'{a}/music.wav', seq(notes, rate=rate, vol=.32, decay=1.0, kind='bubble'), rate=rate)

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
