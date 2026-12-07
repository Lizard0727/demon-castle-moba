#!/usr/bin/env python3
"""Procedural generator for the four situational music tracks (no samples, deterministic).

Writes assets/audio/music_lobby.ogg, music_prep.ogg, music_boss.ogg, music_result.ogg.
The in-match track reuses music_calm / music_battle / music_heartbeat from gen_audio.py.
Usage: python3 tools/asset-pipeline/gen_music.py   (numpy + ffmpeg with libvorbis)
"""
import os, sys
import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import gen_audio as g

SR = g.SR


def place(buf, x, t0):
    """Mix x into the looping buffer at t0 seconds; the tail wraps so loops are seamless."""
    L = len(buf)
    i = int(t0 * SR) % L
    seg = x[: L - i]
    buf[i:i + len(seg)] += seg
    rest = x[L - i:]
    while len(rest) > 0:
        take = rest[:L]
        buf[: len(take)] += take
        rest = rest[L:]


def pluck(m, dur=0.3, lp=1400, det=0.004):
    n = int(dur * SR)
    return g.lowpass(g.saw(g.midi(m), dur, det), lp) * g.expdecay(n, dur * 0.3)


def tom(f0=110, f1=48, d=0.5, tau=0.12, noise_amt=0.5):
    n = int(d * SR)
    return g.sine(np.linspace(f0, f1, n), d) * g.expdecay(n, tau) + g.lowpass(g.noise(d), 900) * g.expdecay(n, 0.03) * noise_amt


def choir(ms, dur, vol=0.08, vib=5.0, lp=1800):
    n = int(dur * SR)
    out = np.zeros(n)
    for m in ms:
        f = g.midi(m)
        for det in (-0.006, 0.0, 0.007):
            out += g.saw(f, dur, det) * vol
    out = g.lowpass(out, lp)
    out *= 0.8 + 0.2 * g.sine(vib, dur)
    return out * g.env(n, min(1.5, dur * 0.3), 0.3, 0.85, min(1.8, dur * 0.35))


def rise(dur, lo=300, hi=6000, vol=0.25):
    n = int(dur * SR)
    x = g.noise(dur)
    sweep = np.zeros(n)
    steps = 8
    for k in range(steps):
        a, b = int(k * n / steps), int((k + 1) * n / steps)
        fc = lo * (hi / lo) ** (k / (steps - 1))
        sweep[a:b] = g.bandpass(x[a:b], fc * 0.6, fc * 1.4)
    return sweep * np.linspace(0, 1, n) ** 2 * vol


# ------------------------------------------------------------------ lobby
def music_lobby():
    bpm = 62.0
    beat = 60.0 / bpm
    bars = 16
    loop = bars * 4 * beat
    buf = np.zeros(int(loop * SR))
    chords = [[52, 55, 59, 64], [48, 55, 59, 64], [50, 54, 57, 62], [47, 50, 54, 59]]   # Em Cmaj7 D Bm
    roots = [28, 24, 26, 23]
    bar_len = 4 * beat
    for i in range(8):                     # one chord per 2 bars
        c = chords[i % 4]
        place(buf, choir(c, 2 * bar_len + 2.0, 0.07), i * 2 * bar_len)
        place(buf, g.sine(g.midi(roots[i % 4]), 2 * bar_len + 1.0) * g.env(int((2 * bar_len + 1.0) * SR), 1.0, 0.3, 0.9, 1.0) * 0.35, i * 2 * bar_len)
    # slow low pulse
    for b in range(bars * 4):
        if b % 2 == 0:
            place(buf, tom(90, 42, 0.6, 0.15, 0.2) * 0.28, b * beat)
    # music-box motif: 2-bar phrase over each chord
    motifs = [
        [(0, 83), (1.5, 79), (2, 76), (3, 79), (4, 83), (5.5, 86), (6, 83)],
        [(0, 84), (1.5, 83), (2, 79), (3, 76), (4, 79), (5.5, 83), (6, 79)],
        [(0, 81), (1.5, 78), (2, 74), (3, 78), (4, 81), (5.5, 86), (6, 85)],
        [(0, 83), (1.5, 78), (2, 74), (3, 71), (4, 74), (5.5, 78), (6, 83)],
    ]
    for i in range(8):
        for off, m in motifs[i % 4]:
            if i % 2 == 1 and off in (1.5, 5.5):
                continue
            place(buf, g.bell(g.midi(m), 2.6, 0.17), i * 2 * bar_len + off * beat)
    buf += g.lowpass(g.noise(loop), 1200) * (0.5 + 0.5 * g.sine(1 / 11.0, loop)) * 0.03
    buf = g.reverb(buf, 3.0, 0.4, circular=True)
    return g.norm(buf, 0.7)


# ------------------------------------------------------------------ prep (queue / draft / loading)
def music_prep():
    bpm = 108.0
    beat = 60.0 / bpm
    bars = 16
    loop = bars * 4 * beat
    buf = np.zeros(int(loop * SR))
    bar_len = 4 * beat
    # tense cluster pad that shifts every 4 bars
    pads = [[45, 52, 58, 64], [43, 50, 56, 62], [44, 51, 57, 63], [45, 52, 59, 65]]
    for i in range(4):
        place(buf, choir(pads[i], 4 * bar_len + 1.5, 0.05, 6.0, 1500), i * 4 * bar_len)
    # 16th-note plucked ostinato with accents on a minor-second tension
    roots = [33, 33, 34, 33]
    for bar in range(bars):
        r = roots[(bar // 2) % 4]
        for s in range(16):
            if s in (0, 3, 6, 8, 11, 14) or (bar % 4 == 3 and s in (12, 13, 15)):
                m = r + (12 if s in (6, 14) else 0) + (1 if s == 11 else 0)
                place(buf, pluck(m, 0.2, 1100) * (0.34 if s % 4 == 0 else 0.22), bar * bar_len + s * beat / 4)
    # clock ticks
    for e in range(bars * 8):
        nn = int(0.04 * SR)
        tick = g.highpass(g.noise(0.04), 4500) * g.expdecay(nn, 0.01)
        place(buf, tick * (0.18 if e % 2 == 0 else 0.1), e * beat / 2)
    # low toms on 1 and the 3.5 push
    for bar in range(bars):
        place(buf, tom(100, 44, 0.5) * 0.45, bar * bar_len)
        if bar % 2 == 1:
            place(buf, tom(90, 50, 0.3, 0.08) * 0.3, bar * bar_len + 3.5 * beat)
    # riser into the loop point
    place(buf, rise(4 * bar_len, 300, 5500, 0.22), (bars - 4) * bar_len)
    buf = g.reverb(buf, 1.6, 0.22, circular=True)
    return g.norm(buf, 0.7)


# ------------------------------------------------------------------ boss kill (emergency interlude)
def music_boss():
    bpm = 168.0
    beat = 60.0 / bpm
    bars = 16
    loop = bars * 4 * beat
    buf = np.zeros(int(loop * SR))
    bar_len = 4 * beat
    # siren: tritone glides, one per beat
    for b in range(bars * 4):
        lo, hi = (g.midi(76), g.midi(82)) if b % 2 == 0 else (g.midi(82), g.midi(76))
        d = beat * 0.95
        n = int(d * SR)
        s = g.sine(np.linspace(lo, hi, n), d) + 0.3 * g.sine(np.linspace(lo, hi, n) * 2, d)
        place(buf, s * g.env(n, 0.01, 0.05, 0.8, 0.06) * 0.11, b * beat)
    # taiko: every beat, double hits on the "and" of 2 and 4
    for bar in range(bars):
        for b in range(4):
            place(buf, tom(120, 46, 0.45, 0.1) * (1.0 if b == 0 else 0.75), bar * bar_len + b * beat)
        for b in (1, 3):
            place(buf, tom(100, 55, 0.25, 0.06) * 0.5, bar * bar_len + (b + 0.5) * beat)
    # saw bass, 8th notes, chromatic root motion
    seq = [28, 28, 29, 28, 28, 31, 30, 29]
    for bar in range(bars):
        for e in range(8):
            m = seq[(e + (bar % 2) * 3) % 8]
            place(buf, g.lowpass(g.saw(g.midi(m), 0.22, 0.004), 900) * g.expdecay(int(0.22 * SR), 0.1) * 0.4, bar * bar_len + e * beat / 2)
    # brass stabs on 1 of every bar (power fifth + tritone)
    for bar in range(bars):
        if bar % 2 == 0:
            stab = sum(g.lowpass(g.saw(g.midi(m), 0.5, 0.005), 2200) for m in (40, 47, 52, 58)) * g.expdecay(int(0.5 * SR), 0.18)
            place(buf, stab * 0.12, bar * bar_len)
    # rising chromatic string run, bars 4 of every phrase
    for ph in range(4):
        t0 = ph * 4 * bar_len + 3 * bar_len
        for k in range(12):
            m = 64 + k
            place(buf, g.lowpass(g.saw(g.midi(m), 0.3, 0.005), 3000) * g.env(int(0.3 * SR), 0.01, 0.1, 0.5, 0.1) * 0.08, t0 + k * bar_len / 12)
    # cymbal swell on each phrase start
    for ph in range(4):
        n = int(1.8 * SR)
        place(buf, g.highpass(g.noise(1.8), 3000) * g.expdecay(n, 0.5) * 0.12, ph * 4 * bar_len)
    buf = g.reverb(buf, 1.0, 0.15, circular=True)
    return g.norm(buf, 0.78)


# ------------------------------------------------------------------ result screen
def music_result():
    bpm = 72.0
    beat = 60.0 / bpm
    bars = 16
    loop = bars * 4 * beat
    buf = np.zeros(int(loop * SR))
    bar_len = 4 * beat
    chords = [[48, 55, 60, 64], [43, 50, 55, 62], [45, 52, 57, 60], [41, 48, 53, 60]]   # C G Am F
    arp = [[60, 64, 67, 72, 67, 64, 67, 64], [55, 62, 67, 71, 67, 62, 67, 62], [57, 60, 64, 69, 64, 60, 64, 60], [53, 57, 60, 65, 60, 57, 60, 57]]
    for i in range(8):
        c = chords[i % 4]
        place(buf, choir(c, 2 * bar_len + 1.5, 0.06, 4.5, 2200), i * 2 * bar_len)
        place(buf, g.sine(g.midi(c[0] - 12), 2 * bar_len + 1.0) * g.env(int((2 * bar_len + 1.0) * SR), 1.0, 0.3, 0.9, 1.0) * 0.3, i * 2 * bar_len)
        for bar in range(2):
            for e in range(8):
                m = arp[i % 4][e]
                place(buf, g.bell(g.midi(m + 12 * (1 if e % 4 == 3 else 0)), 1.8, 0.1), (i * 2 + bar) * bar_len + e * beat / 2)
    # soft timpani on 1 of every other bar, swell at the loop point
    for bar in range(0, bars, 2):
        place(buf, tom(80, 40, 0.8, 0.2, 0.1) * 0.3, bar * bar_len)
    place(buf, rise(2 * bar_len, 400, 3000, 0.08), (bars - 2) * bar_len)
    buf = g.reverb(buf, 3.2, 0.42, circular=True)
    return g.norm(buf, 0.7)


def main():
    os.makedirs(g.OUT, exist_ok=True)
    g.save("music_lobby", music_lobby())
    g.save("music_prep", music_prep())
    g.save("music_boss", music_boss())
    g.save("music_result", music_result())


if __name__ == "__main__":
    main()
