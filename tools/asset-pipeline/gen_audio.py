#!/usr/bin/env python3
"""Procedural audio generator for the game (no external samples, deterministic).

Writes OGG files to assets/audio/: sfx_*.ogg one-shots and music_*.ogg loops.
Usage: python3 tools/asset-pipeline/gen_audio.py   (needs numpy + ffmpeg with libvorbis)
"""
import os, subprocess, tempfile, wave
import numpy as np

SR = 32000
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio")
rng = np.random.default_rng(1234)


def t_arr(dur):
    return np.arange(int(dur * SR)) / SR


def env(n, a=0.005, d=0.1, s=0.6, r=0.1):
    e = np.ones(n)
    na, nd, nr = int(a * SR), int(d * SR), int(r * SR)
    e[:na] = np.linspace(0, 1, max(na, 1))
    e[na:na + nd] = np.linspace(1, s, max(nd, 1))[: max(0, min(nd, n - na))]
    e[na + nd:] = s
    if nr > 0:
        e[-nr:] *= np.linspace(1, 0, nr)
    return e


def expdecay(n, tau):
    return np.exp(-np.arange(n) / SR / tau)


def sine(f, dur, ph=0.0):
    t = t_arr(dur)
    f = np.broadcast_to(f, t.shape) if np.ndim(f) else f
    if np.ndim(f):
        return np.sin(2 * np.pi * np.cumsum(f) / SR + ph)
    return np.sin(2 * np.pi * f * t + ph)


def saw(f, dur, det=0.0):
    t = t_arr(dur)
    return 2.0 * ((f * (1 + det) * t) % 1.0) - 1.0


def noise(dur):
    return rng.standard_normal(int(dur * SR))


def fft_filter(x, lo=None, hi=None, order=2):
    """Zero-phase brickwall-ish band filter via FFT with soft edges."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    g = np.ones_like(f)
    if hi is not None:
        g *= 1.0 / (1.0 + (f / hi) ** (2 * order))
    if lo is not None:
        g *= 1.0 - 1.0 / (1.0 + (f / lo) ** (2 * order))
    return np.fft.irfft(X * g, n)


def lowpass(x, fc):
    return fft_filter(x, hi=fc)


def highpass(x, fc):
    return fft_filter(x, lo=fc)


def bandpass(x, lo, hi):
    return fft_filter(x, lo=lo, hi=hi)


def norm(x, peak=0.9):
    m = np.max(np.abs(x)) or 1.0
    return x / m * peak


def fade_edges(x, ms=4):
    n = int(ms / 1000 * SR)
    x = x.copy()
    x[:n] *= np.linspace(0, 1, n)
    x[-n:] *= np.linspace(1, 0, n)
    return x


def reverb(x, tail=1.5, wet=0.3, circular=False):
    n = int(tail * SR)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / SR / (tail / 4))
    ir = lowpass(ir, 4000)
    ir /= np.sqrt(np.sum(ir ** 2))
    if circular:
        L = len(x)
        irp = np.zeros(L)
        irp[: min(L, n)] = ir[: min(L, n)]
        y = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(irp), L)
    else:
        L = len(x) + n
        y = np.fft.irfft(np.fft.rfft(x, L) * np.fft.rfft(ir, L), L)
        x = np.concatenate([x, np.zeros(n)])
    return x * (1 - wet) + y * wet * 1.5


def save(name, x, stereo=None, loop=False):
    x = np.asarray(x)
    if stereo is None:
        x = np.stack([x, x], 1)
    else:
        x = stereo
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
    tmp.close()
    with wave.open(tmp.name, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    out = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp.name, "-c:a", "libvorbis", "-q:a", "4", out], check=True)
    os.unlink(tmp.name)
    print("wrote", name, "%.1fs" % (len(x) / SR))


# ------------------------------------------------------------------ sfx

def sfx_hit(heavy=False, wet=False):
    d = 0.28 if heavy else 0.18
    n = int(d * SR)
    body = sine(np.linspace(180 if heavy else 260, 60, n), d) * expdecay(n, 0.07)
    crack = highpass(noise(d), 1500) * expdecay(n, 0.02)
    sq = lowpass(noise(d), 700) * expdecay(n, 0.06) if wet else 0
    return norm(body * 0.9 + crack * 0.45 + sq * 0.6)


def sfx_swing():
    d = 0.3
    n = int(d * SR)
    x = noise(d)
    sweep = np.linspace(500, 3500, n)
    out = np.zeros(n)
    # time-varying bandpass by blending three fixed bands
    for fc, w in [(600, np.linspace(1, 0, n)), (1500, np.sin(np.linspace(0, np.pi, n))), (3200, np.linspace(0, 1, n))]:
        out += bandpass(x, fc * 0.6, fc * 1.4) * w
    return fade_edges(norm(out * np.sin(np.linspace(0, np.pi, n)) ** 0.8, 0.6))


def sfx_shot():
    d = 0.35
    n = int(d * SR)
    z = sine(np.linspace(2200, 180, n), d) * expdecay(n, 0.09)
    k = lowpass(noise(d), 1200) * expdecay(n, 0.05)
    return norm(z * 0.7 + k * 0.5)


def sfx_cast(base=400, dark=False, up=True):
    d = 0.7
    n = int(d * SR)
    f = np.linspace(base, base * 2.4, n) if up else np.linspace(base * 2, base * 0.5, n)
    x = sine(f, d) * 0.5 + sine(f * 1.5, d) * 0.25 + sine(f * 2.01, d) * 0.15
    if dark:
        x = x * 0.6 + saw(base * 0.5, d, 0.01) * 0.3
        x += lowpass(noise(d), 500) * 0.5
    x *= env(n, 0.03, 0.2, 0.5, 0.35)
    return norm(reverb(x, 0.8, 0.25)[: int(0.95 * SR)])


def sfx_heal():
    notes = [523.25, 659.25, 783.99, 1046.5]
    d = 0.9
    out = np.zeros(int(d * SR))
    for i, f in enumerate(notes):
        s = int(i * 0.09 * SR)
        nn = int(0.5 * SR)
        v = (sine(f, 0.5) + 0.3 * sine(f * 2, 0.5)) * expdecay(nn, 0.18)
        out[s:s + nn] += v[: len(out) - s]
    return norm(reverb(out, 1.0, 0.3))


def sfx_shield():
    d = 0.6
    out = np.zeros(int(d * SR))
    for i, f in enumerate([880, 1318.5, 1760]):
        s = int(i * 0.04 * SR)
        nn = int(0.45 * SR)
        v = (sine(f, 0.45) + 0.4 * sine(f * 3.01, 0.45)) * expdecay(nn, 0.2)
        out[s:s + nn] += v[: len(out) - s]
    return norm(reverb(out, 0.8, 0.3))


def sfx_dash():
    d = 0.35
    n = int(d * SR)
    x = bandpass(noise(d), 300, 2500) * np.sin(np.linspace(0, np.pi, n)) ** 0.6
    lowthud = sine(np.linspace(120, 50, n), d) * expdecay(n, 0.1) * 0.5
    return fade_edges(norm(x * 0.8 + lowthud))


def sfx_stun():
    d = 0.5
    n = int(d * SR)
    x = sine(900, d) * np.sin(2 * np.pi * 18 * t_arr(d)) * expdecay(n, 0.25)
    x += sine(1350, d) * expdecay(n, 0.15) * 0.4
    return norm(reverb(x, 0.5, 0.2))


def sfx_death(hero=False):
    d = 0.9 if hero else 0.45
    n = int(d * SR)
    x = sine(np.linspace(140 if hero else 220, 35, n), d) * expdecay(n, d / 3)
    x += lowpass(noise(d), 600) * expdecay(n, 0.15) * 0.7
    if hero:
        x += sine(np.linspace(520, 200, n), d) * expdecay(n, 0.4) * 0.25 * (1 + 0.3 * sine(6, d))
    return norm(reverb(x, 1.2 if hero else 0.5, 0.25))


def sfx_tower_hit():
    d = 0.3
    n = int(d * SR)
    x = sine(np.linspace(140, 90, n), d) * expdecay(n, 0.08)
    x += bandpass(noise(d), 800, 5000) * expdecay(n, 0.015) * 0.8
    return norm(x)


def sfx_tower_fall():
    d = 2.2
    n = int(d * SR)
    x = lowpass(noise(d), 300) * np.sin(np.linspace(0, np.pi, n)) ** 0.5
    for s in rng.uniform(0, 1.5, 12):
        i = int(s * SR)
        ln = int(0.25 * SR)
        c = bandpass(noise(0.25), 200, 3000) * expdecay(ln, 0.05)
        x[i:i + ln] += c[: n - i] * 0.7
    x += sine(np.linspace(70, 30, n), d) * expdecay(n, 0.9) * 0.8
    return norm(reverb(x, 1.5, 0.25)[: int(2.5 * SR)])


def sfx_level_up():
    notes = [392, 493.9, 587.3, 784]
    out = np.zeros(int(1.4 * SR))
    for i, f in enumerate(notes):
        s = int(i * 0.1 * SR)
        nn = int(0.8 * SR)
        v = (sine(f, 0.8) + 0.5 * sine(f * 2, 0.8) + 0.25 * sine(f * 3, 0.8)) * expdecay(nn, 0.3)
        out[s:s + nn] += v[: len(out) - s]
    return norm(reverb(out, 1.2, 0.3))


def sfx_buy():
    out = np.zeros(int(0.7 * SR))
    for i, f in enumerate([2093, 2793]):
        s = int(i * 0.07 * SR)
        nn = int(0.4 * SR)
        v = (sine(f, 0.4) + 0.5 * sine(f * 2.76, 0.4)) * expdecay(nn, 0.08)
        out[s:s + nn] += v[: len(out) - s]
    return norm(out)


def sfx_click():
    d = 0.08
    n = int(d * SR)
    return norm(sine(1100, d) * expdecay(n, 0.02) + highpass(noise(d), 3000) * expdecay(n, 0.005) * 0.3)


def sfx_madness():
    d = 2.0
    n = int(d * SR)
    x = sine(np.linspace(80, 55, n), d) * 0.7
    for f in (311, 330, 466):
        x += sine(f * (1 + 0.03 * sine(0.7 + f / 1000, d)), d) * 0.2
    x += bandpass(noise(d), 1500, 4000) * 0.15 * (0.5 + 0.5 * sine(7, d))
    x *= env(n, 0.2, 0.2, 0.8, 0.8)
    return norm(reverb(x, 1.8, 0.35))


def sfx_boss_roar():
    d = 2.0
    n = int(d * SR)
    f = np.linspace(95, 55, n) * (1 + 0.04 * sine(11, d))
    x = (saw_f(f) * 0.6 + sine(f, d) * 0.5)
    x = lowpass(x, 700) + bandpass(noise(d), 200, 900) * 0.7
    x *= env(n, 0.1, 0.3, 0.8, 0.8)
    return norm(reverb(x, 1.6, 0.3))


def saw_f(f):
    ph = np.cumsum(f) / SR
    return 2 * (ph % 1.0) - 1


def sfx_horn(low=True):
    d = 1.6
    n = int(d * SR)
    f0 = 98 if low else 130
    x = np.zeros(n)
    for h, a in [(1, 1), (2, 0.6), (3, 0.4), (4, 0.25)]:
        x += a * saw(f0 * h, d, 0.003)
    x = lowpass(x, 1100)
    x *= env(n, 0.25, 0.2, 0.8, 0.6)
    return norm(reverb(x, 1.6, 0.3))


def sfx_result(win=True):
    notes = [293.7, 370, 440, 587.3] if win else [293.7, 277.2, 246.9, 196]
    out = np.zeros(int(3.0 * SR))
    for i, f in enumerate(notes):
        s = int(i * 0.28 * SR)
        nn = int(1.8 * SR)
        v = (sine(f, 1.8) + 0.5 * sine(f * 2, 1.8) + 0.3 * saw(f, 1.8, 0.004) * 0.5) * env(nn, 0.02, 0.3, 0.6, 1.0)
        out[s:s + nn] += v[: len(out) - s]
    return norm(reverb(out, 2.2, 0.4))


def sfx_beam():
    d = 0.6
    n = int(d * SR)
    x = (sine(300, d) + 0.5 * sine(600.5, d) + 0.3 * sine(1203, d)) * np.sin(np.linspace(0, np.pi, n)) ** 0.5
    x += highpass(noise(d), 2000) * 0.2 * np.sin(np.linspace(0, np.pi, n))
    return norm(reverb(x, 0.6, 0.2))


# ------------------------------------------------------------------ music

BPM = 96
BEAT = 60.0 / BPM
BARS = 16
LOOP = BARS * 4 * BEAT   # 40 s


def midi(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def place(buf, x, t0):
    i = int(t0 * SR)
    L = len(buf)
    if i >= L:
        return
    seg = x[: L - i]
    buf[i:i + len(seg)] += seg
    # wrap tail for seamless looping
    if len(x) > L - i:
        tail = x[L - i:]
        buf[: len(tail)] += tail[:L]


def pad(m_list, dur, vol=0.12):
    n = int(dur * SR)
    out = np.zeros(n)
    for m in m_list:
        f = midi(m)
        for det in (-0.004, 0.0, 0.005):
            out += saw(f, dur, det) * vol
    out = lowpass(out, 900)
    return out * env(n, 2.0, 1.0, 0.8, 2.0)


def bell(f, dur=2.5, vol=0.2):
    n = int(dur * SR)
    x = (sine(f, dur) + 0.4 * sine(f * 2.76, dur) + 0.2 * sine(f * 5.4, dur)) * expdecay(n, 0.9) * vol
    return x


def music_calm():
    n = int(LOOP * SR)
    buf = np.zeros(n)
    prog = [[50, 57, 62, 65], [46, 53, 58, 62], [43, 50, 55, 58], [45, 52, 57, 61]]   # Dm, Bb, Gm, A
    bar_len = 4 * BEAT
    for i in range(BARS // 4):
        chord = prog[i]
        for k in range(1):
            place(buf, pad(chord, 4 * bar_len + 2.0), i * 4 * bar_len - 1.0 + (LOOP if i == 0 else 0) % LOOP) if False else None
        dur = 4 * bar_len
        p = pad(chord, dur + 3.0)
        place(buf, p, (i * dur) % LOOP)
    # drone
    drone = (sine(midi(26), LOOP) + 0.5 * sine(midi(38), LOOP) + 0.25 * sine(midi(45), LOOP)) * (0.55 + 0.25 * sine(1 / 13.3, LOOP))
    buf += drone * 0.25
    # wind
    w = bandpass(noise(LOOP), 300, 1400)
    w *= 0.5 + 0.5 * sine(1 / 9.0, LOOP, 0.3)
    buf += w * 0.05
    # sparse bells on the D phrygian scale
    scale = [74, 75, 77, 79, 81, 82, 84]
    for i in range(14):
        t0 = (i * LOOP / 14 + rng.uniform(0, 1.5)) % LOOP
        place(buf, bell(midi(int(rng.choice(scale)))), t0)
    buf = reverb(buf, 2.5, 0.35, circular=True)
    return norm(buf, 0.7)


def music_battle():
    n = int(LOOP * SR)
    buf = np.zeros(n)
    # taiko every beat 1 and 3, softer fills
    for bar in range(BARS):
        for beat in (0, 2):
            t0 = bar * 4 * BEAT + beat * BEAT
            d = 0.5
            nn = int(d * SR)
            hit = sine(np.linspace(110, 48, nn), d) * expdecay(nn, 0.12) + lowpass(noise(d), 900) * expdecay(nn, 0.03) * 0.5
            place(buf, hit * (1.0 if beat == 0 else 0.7), t0)
        for beat in (1, 3):
            if bar % 2 == 1 or beat == 3:
                t0 = bar * 4 * BEAT + (beat + 0.5) * BEAT
                nn = int(0.25 * SR)
                place(buf, sine(np.linspace(90, 55, nn), 0.25) * expdecay(nn, 0.06) * 0.35, t0)
    # low ostinato pluck, 8th notes following root of the progression
    roots = [38, 34, 31, 33]
    for bar in range(BARS):
        r = roots[(bar // 4) % 4]
        for e in range(8):
            if e % 2 == 0 or (bar % 4 == 3 and e == 5):
                t0 = bar * 4 * BEAT + e * BEAT / 2
                m = r + (12 if e == 6 else 0) + (3 if (e == 4 and bar % 2) else 0)
                nn = int(0.3 * SR)
                note = lowpass(saw(midi(m), 0.3, 0.004), 1200) * expdecay(nn, 0.09)
                place(buf, note * 0.35, t0)
    # string tremolo swell high pad
    for i in range(BARS // 4):
        chord = [[62, 65, 69], [58, 62, 65], [55, 58, 62], [57, 61, 64]][i]
        dur = 4 * 4 * BEAT
        x = np.zeros(int((dur + 2) * SR))
        for m in chord:
            x += saw(midi(m + 12), dur + 2, 0.004)
        x = lowpass(x, 2200) * (0.6 + 0.4 * sine(7, dur + 2)) * env(len(x), 1.5, 1, 0.8, 1.5)
        place(buf, x * 0.06, (i * dur) % LOOP)
    buf = reverb(buf, 1.4, 0.2, circular=True)
    return norm(buf, 0.7)


def music_heart():
    d = 1.0
    n = int(d * SR)
    buf = np.zeros(n)
    for t0, v in [(0.0, 1.0), (0.22, 0.7)]:
        nn = int(0.3 * SR)
        h = sine(np.linspace(70, 40, nn), 0.3) * expdecay(nn, 0.07) + lowpass(noise(0.3), 300) * expdecay(nn, 0.04) * 0.5
        place(buf, h * v, t0)
    return norm(buf, 0.9)


def sfx_ink_stealth():
    """墨渊 slipping into stealth: a soft wet drop sinking into ink, then a short airy hush (counterplay cue)."""
    d = 0.55
    n = int(d * SR)
    drop = sine(np.linspace(520, 140, n), d) * expdecay(n, 0.06)
    gloop = lowpass(noise(d), 600) * expdecay(n, 0.09)
    hush = bandpass(noise(d), 1800, 4200) * np.sin(np.linspace(0, np.pi, n)) ** 2 * 0.35
    x = drop * 0.7 + gloop * 0.5 + hush
    return fade_edges(norm(reverb(x, 0.5, 0.2)[:n], 0.8))


ONLY = {"sfx_ink_stealth": sfx_ink_stealth}   # `gen_audio.py sfx_ink_stealth` writes just that file


def main():
    os.makedirs(OUT, exist_ok=True)
    import sys
    picks = [a for a in sys.argv[1:] if a in ONLY]
    if picks:
        for name in picks:
            save(name, ONLY[name]())
        return
    save("sfx_hit", sfx_hit())
    save("sfx_hit_heavy", sfx_hit(True))
    save("sfx_hit_wet", sfx_hit(False, True))
    save("sfx_swing", sfx_swing())
    save("sfx_shot", sfx_shot())
    save("sfx_beam", sfx_beam())
    save("sfx_cast_light", sfx_cast(520))
    save("sfx_cast_dark", sfx_cast(220, True))
    save("sfx_cast_abyss", sfx_cast(180, True, False))
    save("sfx_heal", sfx_heal())
    save("sfx_shield", sfx_shield())
    save("sfx_dash", sfx_dash())
    save("sfx_stun", sfx_stun())
    save("sfx_death_minion", sfx_death())
    save("sfx_death_hero", sfx_death(True))
    save("sfx_tower_hit", sfx_tower_hit())
    save("sfx_tower_fall", sfx_tower_fall())
    save("sfx_level_up", sfx_level_up())
    save("sfx_buy", sfx_buy())
    save("sfx_click", sfx_click())
    save("sfx_madness", sfx_madness())
    save("sfx_boss_roar", sfx_boss_roar())
    save("sfx_horn", sfx_horn())
    save("sfx_victory", sfx_result(True))
    save("sfx_defeat", sfx_result(False))
    save("sfx_ink_stealth", sfx_ink_stealth())
    save("music_calm", music_calm())
    save("music_battle", music_battle())
    save("music_heartbeat", music_heart())


if __name__ == "__main__":
    main()
