#!/usr/bin/env python3
"""Announcer + hero voice generator for 魔王城 (offline Mandarin TTS + 'eldritch' post-processing).

Writes mono 44.1 kHz OGG Vorbis files to assets/audio/voice_<id>.ogg:
  voice_<event>.ogg                       announcer lines (ANNOUNCER table)
  voice_<hero>_<pick|atk1..3|death|ult>.ogg   per-hero voice (HERO_STYLE table)

TTS engine: Kokoro-82M v1.1-zh (multilingual, 103 speakers) through the `sherpa-onnx` python wheel.
Model (365 MB, NOT committed): download once
  https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_1.tar.bz2
and point KOKORO_DIR at the extracted folder (or pass --model-dir).
Needs: pip install sherpa-onnx numpy scipy ; ffmpeg with libvorbis + rubberband + ebur128.

Usage:
  python3 tools/asset-pipeline/gen_voice.py --model-dir /path/kokoro-multi-lang-v1_1
  python3 tools/asset-pipeline/gen_voice.py --only first_blood,aldric_pick   # subset
  python3 tools/asset-pipeline/gen_voice.py --roster-only                    # skip planned heroes
  python3 tools/asset-pipeline/gen_voice.py --skip-json                      # audio only

Adding a hero: add one entry to HERO_STYLE (speaker id `sid`, pitch/fx knobs, five short lines). Hero ids
that exist in assets/data/hero_roster.json but not in HERO_STYLE are reported. The script also regenerates the
`voice` group of assets/data/audio_cues.json and the hero_voice block of assets/data/announcer.json
(the event table in announcer.json is hand-edited and left untouched if it already exists).

Speaker ids were chosen by median F0 (see --survey): 58..102 are male zm_*, 3..57 female zf_*.
"""
import argparse, json, os, re, subprocess, sys, tempfile, wave
import numpy as np
from scipy import signal

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "audio")
SR = 44100
TTS_SR = 24000
rng = np.random.default_rng(20260607)

# ---------------------------------------------------------------------------------------------
# Announcer: one dark, deep voice, three processing tiers.
#   normal = pitch down + octave layer + hall;  big = + sub swell + ring growl + light drive;
#   epic = deeper, longer hall, more drive.   LUFS target -16.
# id -> (text, tier, speed)
# ---------------------------------------------------------------------------------------------
ANNOUNCER_SID = 62
ANNOUNCER_LUFS = -16.0
HERO_LUFS = -20.0

TIERS = {
    "normal": dict(pitch=0.90, oct=0.32, chorus=0.25, rev_wet=0.22, rev_t=1.3, sub=0.0, ring=0.0, drive=0.0, tail=0.9),
    "big":    dict(pitch=0.87, oct=0.45, chorus=0.30, rev_wet=0.28, rev_t=1.8, sub=0.30, ring=0.10, drive=0.18, tail=1.3),
    "epic":   dict(pitch=0.84, oct=0.60, chorus=0.35, rev_wet=0.34, rev_t=2.4, sub=0.50, ring=0.16, drive=0.40, tail=1.8),
}

ANNOUNCER = {
    # match flow
    "welcome":            ("欢迎来到魔王城", "big", 0.85),
    "minions_spawn":      ("黑潮将至，小兵即将出击", "normal", 0.92),
    "countdown_30":       ("三十秒后，战斗开始", "normal", 0.92),
    "battle_begin":       ("战斗开始", "big", 0.85),
    "victory":            ("胜利", "epic", 0.75),
    "defeat":             ("失败", "epic", 0.70),
    # kills
    "first_blood":        ("第一滴血", "big", 0.85),
    "double_kill":        ("双杀", "normal", 0.88),
    "triple_kill":        ("三杀", "big", 0.88),
    "quadra_kill":        ("四杀", "big", 0.85),
    "penta_kill":         ("五杀", "epic", 0.78),
    "killing_spree":      ("大杀特杀", "normal", 0.90),
    "rampage":            ("杀人如麻", "normal", 0.90),
    "unstoppable":        ("势不可挡", "big", 0.88),
    "godlike":            ("接近神了", "big", 0.85),
    "legendary":          ("超越神了", "epic", 0.80),
    "shutdown":           ("终结连杀", "big", 0.88),
    "ace":                ("团灭", "epic", 0.75),
    "you_slain":          ("你被击杀了", "normal", 0.88),
    "you_slew":           ("你击杀了敌人", "normal", 0.92),
    "ally_slain":         ("我方英雄被击杀", "normal", 0.92),
    "enemy_slain":        ("敌方英雄被击杀", "normal", 0.92),
    # structures
    "ally_tower_destroyed":  ("我方防御塔被摧毁", "big", 0.90),
    "enemy_tower_destroyed": ("敌方防御塔被摧毁", "big", 0.90),
    "ally_inhibitor_destroyed":  ("我方封印被破坏", "big", 0.88),
    "enemy_inhibitor_destroyed": ("敌方封印被破坏", "big", 0.88),
    "throne_attack":      ("王座正在遭受攻击", "big", 0.90),
    # objectives
    "beast_spawn_soon":   ("深渊巨兽即将现身", "normal", 0.90),
    "beast_spawned":      ("深渊巨兽已经降临", "big", 0.85),
    "beast_slain_ally":   ("我方击杀了深渊巨兽", "big", 0.90),
    "beast_slain_enemy":  ("敌方击杀了深渊巨兽", "big", 0.90),
    "boss_spawned":       ("魔王已经苏醒", "epic", 0.78),
    "boss_slain_ally":    ("我方击杀了魔王", "epic", 0.82),
    "boss_slain_enemy":   ("敌方击杀了魔王", "epic", 0.82),
    # revive
    "you_revived":        ("你已复活", "normal", 0.92),
    "enemy_revived":      ("敌人已复活", "normal", 0.92),
}

# ---------------------------------------------------------------------------------------------
# Heroes. Keys: sid (kokoro speaker), pitch (rubberband ratio, <1 deeper), speed (TTS), fx knobs, lines.
# fx knobs: oct (lower-octave layer), up (octave-up shimmer), detune (cents, doubled voice),
#           ring (ring-mod depth), vib (vibrato depth), drive, rev (wet), rasp (breath-noise), lp/hp (Hz)
# lines: pick, atk (3 variants, very short), death, ult
# ---------------------------------------------------------------------------------------------
HERO_STYLE = {
    "aldric": dict(note="沉稳男声", sid=76, pitch=0.88, speed=0.95, oct=0.15, rev=0.10,
                   pick="守夜，开始。", atk=["喝！", "哈！", "嗯！"], death="光……熄了……", ult="以灯之名！"),
    "selena": dict(note="凌厉女声", sid=26, pitch=0.95, speed=1.05, hp=180, rev=0.08, drive=0.05,
                   pick="异端，当诛。", atk=["哈！", "嘿！", "呀！"], death="呃啊……", ult="血誓成立！"),
    "orrin":  dict(note="阴沉男", sid=60, pitch=0.90, speed=0.92, oct=0.20, rev=0.16, lp=7500,
                   pick="深渊，在看着你。", atk=["嘿。", "哼！", "呵。"], death="我……沉下去了……", ult="沉入深渊！"),
    "lila":   dict(note="空灵少女", sid=11, pitch=1.00, speed=0.95, up=0.18, detune=18, rev=0.32, vib=0.2,
                   pick="它们在低语……", atk=["嘻。", "呀！", "嗯！"], death="啊……", ult="疯狂，降临吧！"),
    "harold": dict(note="低沉老者", sid=72, pitch=0.92, speed=0.88, oct=0.18, rasp=0.04, rev=0.12, vib=0.12,
                   pick="灯塔，还亮着。", atk=["嗯！", "哈！", "喝！"], death="灯……灭了……", ult="光啊，穿透一切！"),
    "viola":  dict(note="温柔女", sid=29, pitch=0.97, speed=0.90, rev=0.20, lp=8500,
                   pick="别怕，我在这里。", atk=["嗯！", "呀！", "唔！"], death="对不起……", ult="药剂，生效。"),
    # planned hero ids (roster v2)
    "gideon": dict(note="冷峻男", sid=88, pitch=0.94, speed=1.0, hp=140, rev=0.07, drive=0.06,
                   pick="秩序，不容破坏。", atk=["喝！", "哈！", "嘿！"], death="秩序……崩塌……", ult="宣判！"),
    "mara":   dict(note="轻柔书记官女", sid=13, pitch=1.00, speed=0.88, rev=0.22, lp=8000, rasp=0.03,
                   pick="记录在案。", atk=["嗯。", "呀！", "嘿！"], death="墨……干了……", ult="此页，翻过。"),
    "thorne": dict(note="低沉僧侣男", sid=68, pitch=0.90, speed=0.85, oct=0.25, rev=0.28, vib=0.08,
                   pick="愿虚空宽恕你。", atk=["嗯！", "喝！", "哈！"], death="归于虚空……", ult="虚空，听我号令！"),
    "nyx":    dict(note="迷幻女", sid=56, pitch=0.96, speed=0.92, detune=35, up=0.12, ring=0.05, rev=0.30, vib=0.3,
                   pick="梦，才刚开始。", atk=["嘻。", "呀！", "嗯！"], death="醒来……", ult="坠入幻梦！"),
    "jasper": dict(note="疯癫男", sid=66, pitch=0.93, speed=1.10, vib=0.45, drive=0.18, detune=22, rev=0.14,
                   pick="哈哈哈，来玩吧！", atk=["嘿嘿！", "哈！", "嘻！"], death="哈哈……哈……", ult="全都，疯掉吧！"),
    "ezra":   dict(note="沙哑男", sid=71, pitch=0.90, speed=0.92, rasp=0.10, drive=0.25, oct=0.12, rev=0.12,
                   pick="别吵醒它们。", atk=["喝！", "哼！", "哈！"], death="咳……", ult="烧个干净！"),
}
HERO_SLOTS = ["pick", "atk1", "atk2", "atk3", "death", "ult"]


def hero_lines(hid):
    s = HERO_STYLE[hid]
    return {"pick": s["pick"], "atk1": s["atk"][0], "atk2": s["atk"][1], "atk3": s["atk"][2],
            "death": s["death"], "ult": s["ult"]}


# ---------------------------------------------------------------------------------------------
# TTS
# ---------------------------------------------------------------------------------------------
_tts = None


def load_tts(model_dir):
    global _tts
    if _tts is not None:
        return _tts
    import sherpa_onnx
    d = model_dir.rstrip("/") + "/"
    k = sherpa_onnx.OfflineTtsKokoroModelConfig(
        model=d + "model.onnx", voices=d + "voices.bin", tokens=d + "tokens.txt",
        data_dir=d + "espeak-ng-data", dict_dir=d + "dict",
        lexicon=d + "lexicon-zh.txt," + d + "lexicon-us-en.txt", lang="zh")
    cfg = sherpa_onnx.OfflineTtsConfig(model=sherpa_onnx.OfflineTtsModelConfig(kokoro=k, num_threads=4))
    _tts = sherpa_onnx.OfflineTts(cfg)
    return _tts


def synth(model_dir, text, sid, speed, cache_dir):
    key = re.sub(r"\W", "_", f"{sid}_{speed}_{text}")
    path = os.path.join(cache_dir, key + ".npy")
    if os.path.exists(path):
        return np.load(path)
    a = load_tts(model_dir).generate(text, sid=sid, speed=speed)
    x = np.asarray(a.samples, dtype=np.float32)
    np.save(path, x)
    return x


# ---------------------------------------------------------------------------------------------
# DSP helpers
# ---------------------------------------------------------------------------------------------
def to_sr(x, sr_in=TTS_SR, sr_out=SR):
    return signal.resample_poly(x, sr_out // np.gcd(sr_in, sr_out) , sr_in // np.gcd(sr_in, sr_out)).astype(np.float32)


def trim_silence(x, thresh_db=-42.0, pad=0.02):
    pk = np.max(np.abs(x)) + 1e-9
    idx = np.where(np.abs(x) > pk * 10 ** (thresh_db / 20))[0]
    if len(idx) == 0:
        return x
    a = max(0, idx[0] - int(pad * SR))
    b = min(len(x), idx[-1] + int(pad * SR * 2.5))
    return x[a:b]


def run_ff(args):
    r = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"] + args, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr)


def write_wav(path, x, sr=SR):
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype(np.int16).tobytes())


def read_wav(path):
    with wave.open(path, "rb") as w:
        n = w.getnframes()
        return np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float32) / 32768.0


def pitch_shift(x, ratio, tempo=1.0):
    """rubberband pitch shift (formants move with pitch, like a bigger/smaller throat)."""
    with tempfile.TemporaryDirectory() as td:
        a, b = os.path.join(td, "a.wav"), os.path.join(td, "b.wav")
        write_wav(a, x)
        run_ff(["-i", a, "-af", f"rubberband=pitch={ratio}:tempo={tempo}:transients=smooth:detector=soft", "-ar", str(SR), b])
        return read_wav(b)


def lowpass(x, fc, order=4):
    return signal.sosfilt(signal.butter(order, fc / (SR / 2), "low", output="sos"), x)


def highpass(x, fc, order=2):
    return signal.sosfilt(signal.butter(order, fc / (SR / 2), "high", output="sos"), x)


def fit(x, n):
    return np.pad(x, (0, max(0, n - len(x))))[:n]


def make_ir(rt60, wet_dark=True, seed=7):
    r = np.random.default_rng(seed)
    n = int(rt60 * SR)
    t = np.arange(n) / SR
    tau = rt60 / 6.9
    hi = lowpass(r.standard_normal(n), 5500) * np.exp(-t / tau)
    lo = lowpass(r.standard_normal(n), 1200) * np.exp(-t / (tau * 1.5))
    ir = hi * 0.6 + lo * 0.9
    pre = int(0.018 * SR)
    ir = np.concatenate([np.zeros(pre), ir])
    ir[:pre + int(0.004 * SR)] *= np.linspace(0, 1, pre + int(0.004 * SR))
    # a couple of early reflections
    for d, g in ((0.031, 0.5), (0.047, 0.4), (0.071, 0.3)):
        ir[int(d * SR)] += g * np.abs(ir).max() * 0.6
    return ir / np.sqrt((ir ** 2).sum())


def reverb(x, wet, rt60, tail):
    x = np.concatenate([x, np.zeros(int(tail * SR))])
    if wet <= 0:
        return x
    y = signal.fftconvolve(x, make_ir(rt60))[: len(x)]
    y *= np.sqrt((x ** 2).mean() + 1e-12) / (np.sqrt((y ** 2).mean()) + 1e-12)  # match rms
    return x * (1 - wet) + y * wet * 1.2


def chorus(x, amt):
    if amt <= 0:
        return x
    t = np.arange(len(x)) / SR
    out = x.copy()
    for rate, depth, base, g in ((0.7, 0.0025, 0.022, 0.6), (1.1, 0.003, 0.031, 0.5)):
        d = (base + depth * np.sin(2 * np.pi * rate * t + rate)) * SR
        idx = np.arange(len(x)) - d
        i0 = np.clip(np.floor(idx).astype(int), 0, len(x) - 1)
        f = idx - np.floor(idx)
        i1 = np.clip(i0 + 1, 0, len(x) - 1)
        out += amt * g * ((1 - f) * x[i0] + f * x[i1])
    return out


def vibrato(x, depth):
    if depth <= 0:
        return x
    t = np.arange(len(x)) / SR
    d = (0.004 + 0.0006 * depth * 6 * np.sin(2 * np.pi * 5.2 * t)) * SR
    idx = np.clip(np.arange(len(x)) - d, 0, len(x) - 2)
    i0 = idx.astype(int)
    f = idx - i0
    return (1 - f) * x[i0] + f * x[i0 + 1]


def ring_mod(x, depth, f=58.0):
    if depth <= 0:
        return x
    t = np.arange(len(x)) / SR
    return x * (1 - depth + depth * np.sin(2 * np.pi * f * t))


def drive(x, amt):
    if amt <= 0:
        return x
    g = 1 + amt * 7
    y = np.tanh(x * g) / np.tanh(g)
    # keep highs from fizzing
    y = lowpass(y, 9000, 2)
    return x * (1 - amt) + y * amt * 1.0


def rasp(x, amt):
    """breath/noise gated by the voice envelope."""
    if amt <= 0:
        return x
    env = lowpass(np.abs(x), 60, 2)
    noise = highpass(rng.standard_normal(len(x)), 2500)
    return x + noise * env * amt * 2.0


def sub_swell(x, level, f0=52.0, lead=0.35):
    """sine sub-bass that rises into the line and follows its envelope."""
    if level <= 0:
        return x
    nlead = int(lead * SR)
    xp = np.concatenate([np.zeros(nlead), x])
    env = lowpass(np.abs(xp), 5, 2)
    env = env / (env.max() + 1e-9)
    ramp = np.ones(len(xp))
    ramp[:nlead] = np.linspace(0, 1, nlead) ** 2 * 0.8
    env = np.maximum(env, ramp * (np.arange(len(xp)) < nlead + int(0.05 * SR)))
    t = np.arange(len(xp)) / SR
    freq = f0 * (1.25 - 0.25 * np.minimum(t / 1.2, 1.0))
    s = np.sin(2 * np.pi * np.cumsum(freq) / SR) * env
    peak = np.abs(x).max() + 1e-9
    return xp + s * level * peak


def norm_lufs(x, target, tp=-1.5):
    """gain to integrated loudness target (ffmpeg ebur128 on a silence-padded copy), then soft-limit."""
    for _ in range(3):
        L = measure_lufs(x)
        x = x * 10 ** ((target - L) / 20)
        pk = 10 ** (tp / 20)
        if np.abs(x).max() > pk:
            x = np.tanh(x / pk * 0.9) / np.tanh(0.9) * pk if np.abs(x).max() > 1.6 * pk else np.clip(x, -pk, pk)
    return x


def measure_lufs(x):
    x = np.concatenate([x, np.zeros(max(0, int(1.5 * SR) - len(x)))])
    with tempfile.TemporaryDirectory() as td:
        a = os.path.join(td, "a.wav")
        write_wav(a, x)
        r = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", a, "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
                           capture_output=True, text=True)
        m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr)
        return float(m[-1]) if m else -30.0


def fade_out_trim(x, floor_db=-52.0, fade=0.08):
    pk = np.abs(x).max() + 1e-9
    idx = np.where(np.abs(x) > pk * 10 ** (floor_db / 20))[0]
    if len(idx):
        x = x[: min(len(x), idx[-1] + int(0.05 * SR))]
    nf = min(int(fade * SR), len(x))
    x[-nf:] *= np.linspace(1, 0, nf)
    nf = int(0.004 * SR)
    x[:nf] *= np.linspace(0, 1, nf)
    return x


def encode_ogg(x, path):
    with tempfile.TemporaryDirectory() as td:
        a = os.path.join(td, "a.wav")
        write_wav(a, x)
        run_ff(["-i", a, "-ac", "1", "-ar", str(SR), "-c:a", "libvorbis", "-q:a", "4", path])


# ---------------------------------------------------------------------------------------------
# Voice chains
# ---------------------------------------------------------------------------------------------
def announcer_chain(raw, tier):
    p = TIERS[tier]
    x = trim_silence(to_sr(raw))
    x = highpass(x, 60)
    main = pitch_shift(x, p["pitch"])
    low = lowpass(pitch_shift(x, p["pitch"] * 0.5), 1800)
    n = max(len(main), len(low))
    y = fit(main, n) + p["oct"] * fit(low, n)
    y = ring_mod(y, p["ring"])
    y = chorus(y, p["chorus"])
    y = drive(y, p["drive"])
    y = sub_swell(y, p["sub"])
    y = reverb(y, p["rev_wet"], p["rev_t"], p["tail"])
    # dark EQ: tame fizz, keep consonants
    y = lowpass(y, 9500, 2)
    y = fade_out_trim(y)
    return norm_lufs(y, ANNOUNCER_LUFS)


def hero_chain(raw, st, slot):
    x = trim_silence(to_sr(raw))
    x = highpass(x, st.get("hp", 90))
    ratio = st.get("pitch", 1.0)
    tempo = 1.0
    if slot == "death":
        tempo = 0.85
    if slot == "ult":
        ratio *= 0.97
    main = pitch_shift(x, ratio, tempo) if (abs(ratio - 1) > 0.01 or tempo != 1.0) else x
    n = len(main)
    y = main.copy()
    ult = slot == "ult"
    if st.get("oct", 0) > 0 or ult:
        low = lowpass(pitch_shift(x, ratio * 0.5, tempo), 1600)
        y = y + (st.get("oct", 0) + (0.25 if ult else 0)) * fit(low, n)
    if st.get("up", 0) > 0:
        hi = highpass(pitch_shift(x, ratio * 2.0, tempo), 700)
        y = y + st["up"] * fit(hi, n)
    if st.get("detune", 0) > 0:
        c = st["detune"] / 1200.0
        y = y + 0.5 * fit(pitch_shift(x, ratio * 2 ** c, tempo), n) + 0.5 * fit(pitch_shift(x, ratio * 2 ** -c, tempo), n)
    y = vibrato(y, st.get("vib", 0))
    y = ring_mod(y, st.get("ring", 0), 92.0)
    y = rasp(y, st.get("rasp", 0))
    y = drive(y, st.get("drive", 0) + (0.15 if ult else 0))
    rev = st.get("rev", 0.1) * (1.6 if (ult or slot == "death") else 1.0)
    grunt = slot.startswith("atk")
    if grunt:
        rev *= 0.6
    y = reverb(y, min(rev, 0.5), (0.5 if grunt else 1.1) if not ult else 1.8, (0.2 if grunt else 0.5) if not ult else 1.0)
    if "lp" in st:
        y = lowpass(y, st["lp"], 2)
    y = fade_out_trim(y, floor_db=-38.0 if grunt else -52.0, fade=0.05 if grunt else 0.08)
    return norm_lufs(y, HERO_LUFS)


# ---------------------------------------------------------------------------------------------
# JSON
# ---------------------------------------------------------------------------------------------
def update_audio_cues(entries):
    """Add/refresh the `voice` group (additive; other groups untouched)."""
    p = os.path.join(ROOT, "assets", "data", "audio_cues.json")
    d = json.load(open(p, encoding="utf-8"))
    d["voice"] = entries
    json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    open(p, "a").write("\n")


def survey(model_dir):
    from numpy import median
    tts = load_tts(model_dir)
    for sid in range(tts.num_speakers):
        a = tts.generate("欢迎来到魔王城", sid=sid)
        print(sid, len(a.samples) / a.sample_rate)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model-dir", default=os.environ.get("KOKORO_DIR", ""))
    ap.add_argument("--cache", default=os.path.join(tempfile.gettempdir(), "demon_voice_cache"))
    ap.add_argument("--only", default="")
    ap.add_argument("--roster-only", action="store_true")
    ap.add_argument("--skip-json", action="store_true")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    os.makedirs(a.cache, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    roster = [h["id"] for h in json.load(open(os.path.join(ROOT, "assets", "data", "hero_roster.json"), encoding="utf-8"))]
    for r in roster:
        if r not in HERO_STYLE:
            print("WARNING: roster hero without HERO_STYLE entry:", r)
    heroes = [h for h in HERO_STYLE if (not a.roster_only or h in roster)]
    only = set(a.only.split(",")) if a.only else None

    jobs = []  # (id, kind, text, builder)
    for eid, (text, tier, speed) in ANNOUNCER.items():
        jobs.append((eid, text, ANNOUNCER_SID, speed, lambda raw, tier=tier: announcer_chain(raw, tier)))
    for hid in heroes:
        st = HERO_STYLE[hid]
        for slot, text in hero_lines(hid).items():
            jobs.append((f"{hid}_{slot}", text, st["sid"], st["speed"], lambda raw, st=st, slot=slot: hero_chain(raw, st, slot)))
    if a.list:
        for j in jobs:
            print(j[0], j[1])
        return
    if not a.model_dir:
        sys.exit("need --model-dir or KOKORO_DIR (see docstring)")
    for jid, text, sid, speed, build in jobs:
        if only and jid not in only:
            continue
        raw = synth(a.model_dir, text, sid, speed, a.cache)
        y = build(raw)
        encode_ogg(y, os.path.join(OUT, f"voice_{jid}.ogg"))
        print(f"voice_{jid}.ogg  {len(y) / SR:5.2f}s  {text}")

    if not a.skip_json:
        cues = {}
        for jid, text, sid, speed, _ in jobs:
            hero = not jid in ANNOUNCER
            cues[f"voice_{jid}"] = {
                "files": [f"voice_{jid}"],
                "volume_db": -4 if not hero else -8,
                "pitch_var": 0.0 if not hero else 0.03,
                "cooldown": 0.5 if not hero else 0.25,
                "bus": "Voice",
                "text": text,
            }
        update_audio_cues(cues)


if __name__ == "__main__":
    main()
