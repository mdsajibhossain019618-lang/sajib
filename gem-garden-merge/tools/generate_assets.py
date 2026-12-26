#!/usr/bin/env python3
"""Regenerate Gem Garden Merge launcher icons + synthesized audio.

Icons: resize assets/logo.png (the owner logo) into every Android
mipmap density and assets/icon.png. Audio: small synthesized WAV
music/SFX written to assets/audio/ (merge=match.wav, grow=shoot.wav,
deliver=rainbow.wav, remove=bomb.wav, plus click/select/wrong/
hint/shuffle/levelup/win/lose/music). Binaries are not in GitHub.
"""
import math
import os
import struct
import wave

ROOT = os.path.join(os.path.dirname(__file__), "..")
RATE = 22050


def icons():
    from PIL import Image

    logo = Image.open(os.path.join(ROOT, "assets/logo.png")).convert("RGB")
    logo.save(os.path.join(ROOT, "assets/icon.png"))
    for density, size in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96),
                          ("xxhdpi", 144), ("xxxhdpi", 192)]:
        out = os.path.join(
            ROOT, f"android/app/src/main/res/mipmap-{density}/ic_launcher.png")
        logo.resize((size, size), Image.LANCZOS).save(out)
        print("icon", density, size)


def tone(freq, dur, vol=0.6, decay=4.0, sweep=1.0, sparkle=False):
    frames = []
    n = int(RATE * dur)
    for i in range(n):
        t = i / RATE
        f = freq * (1 + (sweep - 1) * (i / n))
        v = math.sin(2 * math.pi * f * t)
        if sparkle:  # crystal shimmer
            v += 0.4 * math.sin(2 * math.pi * f * 2.76 * t)
            v /= 1.4
        v *= vol * math.exp(-decay * t)
        frames.append(struct.pack("<h", int(max(-1, min(1, v)) * 32767)))
    return b"".join(frames)


def seq(notes, vol=0.5, decay=2.0, sparkle=True):
    return b"".join(tone(f, d, vol=vol, decay=decay, sparkle=sparkle)
                    for f, d in notes)


def write_wav(name, data):
    path = os.path.join(ROOT, "assets/audio", name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)
    print("audio", name, len(data))


def audio():
    write_wav("click.wav", tone(880, 0.08, decay=18))
    write_wav("select.wav", tone(660, 0.12, decay=10, sparkle=True))
    write_wav("shoot.wav", tone(520, 0.22, decay=6, sweep=1.8, sparkle=True))  # grow
    write_wav("match.wav", seq([(784, .09), (1047, .09), (1568, .16)]))  # merge
    write_wav("rainbow.wav", seq([(523, .1), (659, .1), (784, .1), (1047, .22)]))  # deliver
    write_wav("bomb.wav", tone(140, 0.35, vol=0.8, decay=7, sweep=0.4))  # remove
    write_wav("wrong.wav", tone(220, 0.18, decay=8, sweep=0.8))
    write_wav("hint.wav", seq([(988, .1), (1319, .18)]))
    write_wav("shuffle.wav", seq([(440, .06), (587, .06), (740, .06), (880, .12)]))
    write_wav("levelup.wav", seq([(523, .1), (659, .1), (784, .1), (1047, .25)]))
    write_wav("win.wav", seq([(523, .14), (659, .14), (784, .14),
                              (1047, .2), (1319, .35)]))
    write_wav("lose.wav", seq([(392, .2), (330, .2), (262, .4)], sparkle=False))
    # Gentle greenhouse music loop: soft arpeggio in C major.
    melody = [(523, .32), (659, .32), (784, .32), (659, .32),
              (587, .32), (740, .32), (880, .32), (740, .32),
              (523, .32), (659, .32), (784, .32), (1047, .32),
              (880, .32), (784, .32), (659, .32), (587, .32)]
    write_wav("music.wav", seq(melody * 2, vol=0.34, decay=1.2))


if __name__ == "__main__":
    icons()
    audio()
