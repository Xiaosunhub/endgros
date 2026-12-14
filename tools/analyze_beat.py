# -*- coding: utf-8 -*-
"""Beat analysis for real audio (pure Python, no deps).

Reads audio.wav (16-bit PCM), computes onset-strength envelope, finds BPM via
autocorrelation, finds beat phase, and dumps per-beat energies to JSON for the
chart builder.
"""
import json
import math
import os
import struct
import sys
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WAV = os.path.join(ROOT, "tools", "_pack_tmp_astro", "audio.wav")
OUT = os.path.join(ROOT, "tools", "_pack_tmp_astro", "beats.json")
if len(sys.argv) >= 3:
    WAV = sys.argv[1]
    OUT = sys.argv[2]

HOP = 512          # samples per envelope frame
SR_EXPECT = 44100


def read_wav(path):
    with wave.open(path, "rb") as w:
        sr = w.getframerate()
        ch = w.getnchannels()
        sw = w.getsampwidth()
        n = w.getnframes()
        raw = w.readframes(n)
    assert sw == 2, "16-bit PCM required"
    count = len(raw) // 2
    samples = struct.unpack("<%dh" % count, raw)
    if ch == 2:
        mono = [(samples[2 * i] + samples[2 * i + 1]) * 0.5 for i in range(count // 2)]
    else:
        mono = list(samples)
    return sr, mono


def envelope(mono, sr):
    frames = len(mono) // HOP
    env = []
    for i in range(frames):
        seg = mono[i * HOP:(i + 1) * HOP]
        s = 0
        for v in seg:
            s += v * v
        env.append(math.sqrt(s / HOP) / 32768.0)
    return env


def onset_strength(env):
    n = len(env)
    onset = [0.0] * n
    for i in range(n):
        lo = max(0, i - 6)
        prev = sum(env[lo:i]) / max(1, i - lo)
        d = env[i] - prev
        if d > 0:
            onset[i] = d
    return onset


def detect_tempo(onset, fps, bpm_lo=70, bpm_hi=190):
    best = None
    results = []
    for bpm10 in range(bpm_lo * 10, bpm_hi * 10 + 1):
        bpm = bpm10 / 10.0
        lag = fps * 60.0 / bpm
        li = int(round(lag))
        if li < 2 or li >= len(onset) - 1:
            continue
        frac = lag - li
        s = 0.0
        # correlate onset with its own lag (linear interp for fractional lag)
        for i in range(len(onset) - li - 1):
            v = onset[i + li] * (1.0 - frac) + onset[i + li + 1] * frac
            s += onset[i] * v
        results.append((s, bpm))
    results.sort(reverse=True)
    # prefer BPMs whose half/double are also strong (avoid octave errors)
    def score(item):
        s, bpm = item
        bonus = 0.0
        for mult in (2.0, 0.5):
            for r in results:
                if abs(r[1] - bpm * mult) < 1.5:
                    bonus += r[0] * 0.25
                    break
        return s + bonus
    results.sort(key=score, reverse=True)
    return results[0][1], results[:8]


def detect_phase(onset, bpm, fps):
    period = fps * 60.0 / bpm
    pi = int(round(period))
    best_off = 0
    best_sum = -1.0
    for off in range(pi):
        s = 0.0
        i = off
        while i < len(onset):
            s += onset[i]
            i += pi
        if s > best_sum:
            best_sum = s
            best_off = off
    return best_off / fps


def main():
    sr, mono = read_wav(WAV)
    dur = len(mono) / sr
    fps = sr / HOP
    print("sr=%d dur=%.2fs frames=%d" % (sr, dur, len(mono)))
    env = envelope(mono, sr)
    onset = onset_strength(env)
    bpm, top = detect_tempo(onset, fps)
    offset = detect_phase(onset, bpm, fps)
    print("BPM = %.1f  first-beat offset = %.3f s" % (bpm, offset))
    for s, b in top:
        print("   cand %6.1f BPM  score %.1f" % (b, s))

    # per-beat energy (average envelope over the beat window, slight lead)
    period = 60.0 / bpm
    beats = []
    t = offset
    while t + period <= dur:
        f0 = int(max(0, (t - period * 0.15) * fps))
        f1 = int(min(len(env), (t + period * 0.5) * fps))
        seg = env[f0:f1]
        e = sum(seg) / max(1, len(seg))
        beats.append({"t": round(t, 4), "e": round(e, 5)})
        t += period
    # half-beat grid energies (for 8th-note chart density decisions)
    period = 60.0 / bpm
    subs = []
    for b in beats:
        t2 = b["t"] + period * 0.5
        f0 = int(max(0, (t2 - period * 0.12) * fps))
        f1 = int(min(len(env), (t2 + period * 0.35) * fps))
        seg = env[f0:f1]
        e = sum(seg) / max(1, len(seg)) if f1 > f0 else 0.0
        subs.append({"t": round(t2, 4), "e": round(e, 5)})
    sorted_e = sorted(b["e"] for b in beats)

    def pct(p):
        return sorted_e[min(len(sorted_e) - 1, int(p * len(sorted_e)))]

    data = {
        "duration": round(dur, 3),
        "bpm": round(bpm, 2),
        "offset": round(offset, 4),
        "beats": beats,
        "subs": subs,
        "p25": pct(0.25), "p50": pct(0.50), "p75": pct(0.75), "p90": pct(0.90),
    }
    with open(OUT, "w") as f:
        json.dump(data, f)
    print("beats=%d  p25=%.4f p50=%.4f p75=%.4f p90=%.4f"
          % (len(beats), data["p25"], data["p50"], data["p75"], data["p90"]))
    print("wrote", OUT)


if __name__ == "__main__":
    main()
