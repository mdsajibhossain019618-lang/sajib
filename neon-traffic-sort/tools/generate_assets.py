#!/usr/bin/env python3
"""Generate Neon Traffic Sort assets.

- assets/logo.png + assets/icon.png + launcher mipmaps: from the
  professional logo at ~/workspace/app-logos/neon-traffic-sort.png
  (../../app-logos relative to this project).
- assets/logos/<slug>.png: the 50 More Games logos from the same
  folder, resized to 256px so the APK stays reasonable.
- assets/audio/*.wav: synthesized night-city sounds (engine rev,
  horn, garage chime, synthwave music loop). No external audio.
Binaries are not committed to GitHub; run this to regenerate them.
"""
import math, os, random, struct, wave
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOGO_SRC = os.path.join(ROOT, '..', 'app-logos')

# The 50 research-list games (Mahjong Bloom .. Firework Finale).
SLUGS = """mahjong-bloom pixel-reef bubble-bakery neon-traffic-sort
gem-garden-merge lantern-river candy-conveyor pyramid-pairs
bubble-reef-rescue clockwork-keys fruit-slice-stand ice-cream-stack
starlight-sudoku garden-hose-puzzle robot-repair-sort pearl-dive
pizza-topping-rush crystal-cave-match paper-plane-post
bamboo-panda-merge treasure-map-tiles neon-brick-breaker tea-house-sort
firefly-forest burger-tower snow-globe-shake kite-festival
aquarium-builder honeycomb-harvest metro-line-puzzle cupcake-match
volcano-gem-drop origami-birds farm-harvest-sort moon-bakery-merge
bubble-tea-sort castle-brick-sort rainy-day-puddles safari-photo-snap
sushi-train aurora-tiles toy-train-sort rose-garden-pairs
space-cargo-sort lemonade-stand-merge ink-brush-stroke
coral-castle-match hot-air-balloon-pop chocolate-factory-sort
firework-finale""".split()


def images():
    src = os.path.join(LOGO_SRC, 'neon-traffic-sort.png')
    if not os.path.exists(src):
        print('logo source missing, keeping existing images:', src)
        return
    icon = Image.open(src).convert('RGB')
    os.makedirs(os.path.join(ROOT, 'assets', 'logos'), exist_ok=True)
    icon.save(os.path.join(ROOT, 'assets', 'logo.png'), optimize=True)
    icon.resize((512, 512), Image.LANCZOS).save(
        os.path.join(ROOT, 'assets', 'icon.png'), optimize=True)
    for folder, px in [('mipmap-mdpi', 48), ('mipmap-hdpi', 72),
                       ('mipmap-xhdpi', 96), ('mipmap-xxhdpi', 144),
                       ('mipmap-xxxhdpi', 192)]:
        p = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res', folder)
        os.makedirs(p, exist_ok=True)
        icon.resize((px, px), Image.LANCZOS).save(
            os.path.join(p, 'ic_launcher.png'), optimize=True)
    missing = []
    for slug in SLUGS:
        s = os.path.join(LOGO_SRC, slug + '.png')
        if not os.path.exists(s):
            missing.append(slug)
            continue
        Image.open(s).convert('RGB').resize((256, 256), Image.LANCZOS).save(
            os.path.join(ROOT, 'assets', 'logos', slug + '.png'),
            optimize=True)
    print('logos:', len(SLUGS) - len(missing), 'missing:', missing)


def write_wav(path, samples, rate=44100):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b''.join(
            struct.pack('<h', max(-32767, min(32767, int(s * 32767))))
            for s in samples))


def tone(freq, dur, rate=44100, vol=.5, decay=4.0, kind='sine', sweep=0.0):
    out = []
    phase = 0.0
    for i in range(int(dur * rate)):
        t = i / rate
        env = math.exp(-decay * t) * (1 - math.exp(-80 * t))
        f = freq * (1 + sweep * t)
        phase += 2 * math.pi * f / rate
        if kind == 'engine':  # saw-ish rev with sub thump
            v = (math.sin(phase) + .55 * math.sin(2 * phase)
                 + .3 * math.sin(3 * phase) + .5 * math.sin(phase / 2))
            v /= 2.2
        elif kind == 'horn':
            v = math.sin(phase) * .7 + math.sin(phase * 1.26) * .5
            env = min(1.0, t * 40) * math.exp(-2.2 * t)
            v /= 1.2
        elif kind == 'bell':
            v = (math.sin(phase) + .4 * math.sin(2.76 * phase)
                 + .15 * math.sin(5.4 * phase)) / 1.5
        elif kind == 'buzz':
            v = math.sin(phase) * .8 + math.sin(phase * 1.5) * .3
        else:
            v = (math.sin(phase) + .35 * math.sin(2 * phase)
                 + .12 * math.sin(3 * phase)) / 1.4
        out.append(vol * env * v)
    return out


def noise(dur, rate=44100, vol=.4, sweep=0.0):
    rng = random.Random(5)
    out, last = [], 0.0
    for i in range(int(dur * rate)):
        t = i / rate
        # Low-passed noise whose brightness follows the sweep (whoosh).
        alpha = .04 + .3 * max(0.0, min(1.0, .5 + sweep * (t / dur - .5)))
        last += alpha * (rng.uniform(-1, 1) - last)
        env = math.sin(math.pi * t / dur) ** 1.5
        out.append(vol * env * last * 2.2)
    return out


def mix(*tracks):
    n = max(len(t) for t in tracks)
    out = [0.0] * n
    for tr in tracks:
        for i, v in enumerate(tr):
            out[i] += v
    peak = max(1.0, max(abs(v) for v in out))
    return [v / peak * .92 for v in out]


def seq(notes, rate=44100, vol=.5, decay=3.0, kind='sine'):
    tracks = []
    for start, freq, dur in notes:
        tracks.append([0.0] * int(start * rate)
                      + tone(freq, dur, rate, vol, decay, kind))
    return mix(*tracks)


def audio():
    a = os.path.join(ROOT, 'assets', 'audio')
    write_wav(f'{a}/click.wav', tone(980, .1, vol=.4, decay=20, kind='bell'))
    write_wav(f'{a}/engine.wav',
              mix(tone(82, .5, vol=.65, decay=2.4, kind='engine', sweep=2.6),
                  noise(.45, vol=.16, sweep=1.6)))
    write_wav(f'{a}/horn.wav', tone(392, .38, vol=.55, kind='horn'))
    write_wav(f'{a}/arrive.wav',
              seq([(0, 1318, .35), (.07, 1760, .4), (.14, 2349, .55)],
                  vol=.5, decay=5, kind='bell'))
    write_wav(f'{a}/hint.wav',
              seq([(0, 1568, .3), (.13, 2093, .45)], vol=.42, kind='bell'))
    write_wav(f'{a}/shuffle.wav',
              mix(noise(.55, vol=.5, sweep=2.0),
                  seq([(i * .07, 520 + i * 160, .16) for i in range(6)],
                      vol=.3, decay=9, kind='bell')))
    write_wav(f'{a}/lane.wav',
              mix(tone(110, .55, vol=.5, decay=2.0, kind='engine', sweep=1.8),
                  seq([(0, 880, .3), (.12, 1318, .45)], vol=.4, kind='bell')))
    write_wav(f'{a}/tick.wav', tone(1568, .07, vol=.35, decay=26, kind='bell'))
    write_wav(f'{a}/levelup.wav',
              seq([(0, 880, .3), (.1, 1174, .3), (.2, 1760, .6)],
                  vol=.5, kind='bell'))
    write_wav(f'{a}/win.wav',
              mix(seq([(0, 659, .5), (.14, 880, .5), (.28, 1108, .5),
                       (.42, 1318, .9), (.56, 1760, .9)],
                      vol=.55, kind='bell'),
                  tone(98, 1.1, vol=.45, decay=2.2, kind='engine', sweep=1.2)))
    write_wav(f'{a}/lose.wav',
              seq([(0, 440, .5), (.24, 370, .5), (.48, 294, 1.0)],
                  vol=.5, decay=2.2, kind='horn'))
    # Synthwave night-drive loop: minor bass pulse + neon arp.
    rate = 22050
    bass = [110.0, 110.0, 130.81, 98.0]        # A A C G roots
    arp_notes = [440.0, 523.25, 659.25, 880.0, 659.25, 523.25]
    notes = []
    step = 0.42
    for bar in range(8):
        root = bass[bar % 4]
        for beat in range(4):
            notes.append(((bar * 4 + beat) * step, root, step * 1.6))
            notes.append(((bar * 4 + beat) * step, root * 2, step * .9))
        for i in range(8):
            f = arp_notes[(i + bar) % len(arp_notes)]
            if bar % 4 == 2:
                f *= 1.1892  # lift over the C bar
            notes.append(((bar * 4 + i * .5) * step, f, step * 1.1))
    write_wav(f'{a}/music.wav', seq(notes, rate=rate, vol=.3, decay=1.6,
                                    kind='bell'), rate=rate)


if __name__ == '__main__':
    images()
    audio()
    print('assets generated')
