# -*- coding: utf-8 -*-
"""Build Rush E pack (.endmsc) with 4 difficulties: EZ 3 / HD 8 / IN 17 / Im 20.

Original synthesized audio in the style of an accelerating repeated-E piano
riff. Charts are generated from the SAME event list as the audio, so notes
are perfectly in sync. No third-party dependencies.
"""
import hashlib
import json
import math
import os
import struct
import wave
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "packs", "rushe.endmsc")
SR = 32000
BPM = 130.0
BEAT = 60.0 / BPM          # 0.46154 s
TOTAL_BEATS = 68
DURATION = TOTAL_BEATS * BEAT + 1.2

E2, E4, E5 = 82.41, 329.63, 659.25
GS4, B4 = 415.30, 493.88


# ---------------------------------------------------------------- composition
def compose():
    """Return (piano_events, drums_on) - piano events: dicts(t,freq,dur,vel,kind)."""
    ev = []

    def piano(beat, freq, dur_beats=0.4, vel=0.9, kind="single"):
        ev.append({"t": beat * BEAT, "f": freq, "d": dur_beats * BEAT,
                   "v": vel, "kind": kind})

    # A: intro - sparse E quarters over a pad (beats 0..8)
    for b in range(8):
        piano(b, E4, 0.9, 0.55 if b % 2 else 0.7)

    # B: riff - E5 eighths (beats 8..24)
    b = 8.0
    while b < 24.0:
        piano(b, E5, 0.35, 0.85)
        b += 0.5

    # C: acceleration (beats 24..32): eighths -> sixteenths
    b = 24.0
    while b < 28.0:
        piano(b, E5, 0.3, 0.85)
        b += 0.5
    while b < 32.0:
        piano(b, E5, 0.25, 0.9)
        b += 0.25

    # D: sixteenth runs with chord stabs (beats 32..48)
    b = 32.0
    group = 0
    while b < 48.0:
        if group % 4 == 0:
            piano(b, B4, 0.45, 0.8, "chord")   # chord stab (rendered as E-G#-B-E)
        else:
            piano(b, E5, 0.22, 0.9)
        b += 0.25
        group += 1

    # E: THE burst - thirty-seconds (beats 48..56)
    b = 48.0
    while b < 56.0:
        piano(b, E5, 0.15, 0.95)
        b += 0.125

    # F: finale chords + quarters (beats 56..64)
    for b in range(56, 64, 2):
        piano(float(b), B4, 1.6, 0.9, "chord")
        piano(float(b) + 1.0, E5, 0.5, 0.8)
    # G: slow outro (beats 64..68)
    for b in range(64, 68):
        piano(float(b), E4, 1.5, 0.6)
    return ev


# ------------------------------------------------------------------- audio
def make_audio(path, piano_ev):
    n = int(SR * DURATION)
    buf = [0.0] * n
    rng_state = 987654321

    def noise():
        nonlocal rng_state
        rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
        return (rng_state / 0x7FFFFFFF) * 2.0 - 1.0

    # piano events (additive synth with plucked decay)
    for e in piano_ev:
        i0 = int(e["t"] * SR)
        length = int((e["d"] * 3.0 + 0.25) * SR)
        freqs = [e["f"]] if e["kind"] != "chord" else [E4, GS4, B4, e["f"] * 1.5]
        base_v = e["v"] / max(1, len(freqs) - 1)
        for f in freqs:
            fv = base_v
            for k in range(1, 5):
                amp = fv * (0.6 if k == 1 else 0.25 / k)
                w = 2.0 * math.pi * f * k
                for j in range(0, length, 1):
                    idx = i0 + j
                    if idx >= n:
                        break
                    ts = j / SR
                    env = min(1.0, ts / 0.004) * math.exp(-ts * (5.0 if k == 1 else 7.0))
                    buf[idx] += amp * env * math.sin(w * ts + 0.3 * k)

    # drums & bass (per-sample procedural)
    kick_i0 = int(8 * BEAT * SR)
    for i in range(kick_i0, n):
        t = i / SR
        beat_pos = t / BEAT
        in_beat = (beat_pos - int(beat_pos)) * BEAT
        kick = math.exp(-in_beat * 18.0) * math.sin(2.0 * math.pi * (50.0 + 60.0 * math.exp(-in_beat * 20.0)) * t)
        hat_pos = t % (BEAT * 0.5)
        hat = noise() * math.exp(-hat_pos * 110.0) * 0.14
        bass = math.sin(2.0 * math.pi * E2 * t) * 0.20 * (0.4 + 0.6 * math.exp(-in_beat * 5.0))
        # pad fades in at intro, out at the end
        pad = math.sin(2.0 * math.pi * E4 * 0.5 * t) * 0.03
        fade = min(1.0, t / 0.5, max(0.0, (DURATION - t) / 1.2))
        buf[i] += (kick * 0.38 + hat + bass + pad) * max(0.0, fade)

    frames = bytearray()
    for v in buf:
        value = max(-1.0, min(1.0, v))
        frames.extend(struct.pack("<h", int(value * 25000)))
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(bytes(frames))


# ------------------------------------------------------------------- charts
def make_charts(piano_ev):
    """Derive 4 difficulties from the same event list (ms timing)."""
    singles = [e for e in piano_ev if e["kind"] == "single"]
    chords = [e for e in piano_ev if e["kind"] == "chord"]

    def beat_of(e):
        return e["t"] / BEAT

    lanes_cycle = [0, 2, 1, 3]

    def note(nid, e, lane, ntype, d=0.0):
        n = {"id": nid, "t": round(e["t"] * 1000.0, 1), "lane": lane,
             "type": ntype, "x": 400 + lane * 260, "y": 700,
             "line": 0, "size": 170}
        if d > 0:
            n["d"] = round(d * 1000.0, 1)
        return n

    def build(min_gap_beats, skip_after_beat, drags, drag_gap, flick_every,
              double_range, hold_chords):
        """min_gap_beats: smallest allowed gap between taps.
        skip_after_beat: ignore singles past this beat (easier diffs).
        drags: add a drag note drag_gap beats after singles in 32..48.
        flick_every: every Nth tap becomes a flick (0 = none).
        double_range: (lo, hi) beat range where every tap is doubled.
        """
        notes = []
        nid = 0
        last_t = -999.0
        idx = 0
        for e in singles:
            b = beat_of(e)
            if b >= skip_after_beat:
                continue
            if e["t"] - last_t < min_gap_beats * BEAT - 1e-6:
                continue
            lane = lanes_cycle[idx % 4]
            if double_range and double_range[0] <= b < double_range[1]:
                notes.append(note(nid, e, lane, 0)); nid += 1
                notes.append(note(nid, e, (lane + 1) % 4, 0)); nid += 1
            elif flick_every > 0 and idx % flick_every == flick_every - 1:
                notes.append(note(nid, e, lane, 2)); nid += 1
            else:
                notes.append(note(nid, e, lane, 0)); nid += 1
            last_t = e["t"]
            idx += 1
        if hold_chords:
            for e in chords:
                lane = lanes_cycle[idx % 4]
                notes.append(note(nid, e, lane, 1, d=1.5 * BEAT)); nid += 1
                idx += 1
        if drags:
            for e in singles:
                b = beat_of(e)
                if not (32.0 <= b < 48.0):
                    continue
                t2 = e["t"] + drag_gap * BEAT
                if skip_after_beat < 56.0 and b + drag_gap >= skip_after_beat:
                    continue
                lane = (lanes_cycle[idx % 4] + 2) % 4
                nd = {"id": nid, "t": round(t2 * 1000.0, 1), "lane": lane,
                      "type": 3, "x": 400 + lane * 260, "y": 700,
                      "line": 0, "size": 170}
                notes.append(nd); nid += 1
                idx += 1
        notes.sort(key=lambda x: x["t"])
        for i, nn in enumerate(notes):
            nn["id"] = i
        return notes

    charts = {
        # EZ 3: quarter-note feel, no burst, holds on chords
        "EZ": build(0.75, 48.0, False, 0, 0, None, True),
        # HD 8: eighths + 16th tail, drags on offbeats
        "HD": build(0.25, 48.0, True, 0.5, 0, None, True),
        # IN 17: everything incl. 32nd burst, flick accents, tight drags
        "IN": build(0.125, 68.0, True, 0.25, 6, None, True),
        # Im 20: everything + double taps through the climax burst
        "Im": build(0.125, 68.0, True, 0.125, 8, (48.0, 56.0), True),
    }
    # Balance note types across difficulties (flick_mod, drag_mod, hold_mod).
    from note_diversify import diversify
    beat_s = BEAT / 1000.0 if BEAT > 10.0 else BEAT  # BEAT may be ms or s
    mix = {
        "EZ": (30, 7, 12),
        "HD": (14, 4, 10),
        "IN": (8, 3, 14),
        "Im": (7, 3, 18),
    }
    for name, ns in charts.items():
        fm, dm, hm = mix[name]
        diversify(ns, fm, dm, hm, beat_s)
    return charts


def chart_json(meta, notes):
    return {"meta": meta, "notes": notes, "line_events": [], "effects": []}


# -------------------------------------------------------------------- pack
def main():
    tmp = os.path.join(ROOT, "tools", "_pack_tmp_rushe")
    os.makedirs(tmp, exist_ok=True)
    art_src = os.path.join(ROOT, "tools", "_pack_tmp", "art")
    art_dir = os.path.join(tmp, "art")
    os.makedirs(art_dir, exist_ok=True)
    import shutil
    for f in os.listdir(art_src):
        shutil.copyfile(os.path.join(art_src, f), os.path.join(art_dir, f))

    audio_path = os.path.join(tmp, "audio.wav")
    ev = compose()
    make_audio(audio_path, ev)

    levels = {"EZ": 3, "HD": 8, "IN": 17, "Im": 20}
    charts = make_charts(ev)
    art_slots = {
        "tap": "art/tap.png", "hold": "art/hold.png", "hold_body": "art/hold_body.png",
        "flick": "art/flick.png", "drag": "art/drag.png", "line_note": "art/line_note.png",
        "judgment_line": "art/judgment_line.png", "hit": "art/hit.png",
    }
    manifest = {
        "format": "endmsc",
        "version": 1,
        "id": "rush_e",
        "title": "Rush E",
        "artist": "ENDERGROS SYNTH",
        "bpm": BPM,
        "audio": "audio.wav",
        "preview": int(24 * BEAT * 1000),
        "art": art_slots,
        "difficulties": [
            {"name": name, "level": levels[name], "file": "charts/%s.json" % name}
            for name in ["EZ", "HD", "IN", "Im"]
        ],
    }

    files = {"audio.wav": open(audio_path, "rb").read()}
    for slot, rel in art_slots.items():
        files[rel] = open(os.path.join(tmp, rel.replace("/", os.sep)), "rb").read()
    for name, notes in charts.items():
        rel = "charts/%s.json" % name
        data = json.dumps(chart_json(
            {"title": "Rush E", "artist": "ENDERGROS SYNTH", "bpm": BPM,
             "level": levels[name]}, notes),
            separators=(",", ":")).encode("utf-8")
        os.makedirs(os.path.join(tmp, "charts"), exist_ok=True)
        with open(os.path.join(tmp, "charts", "%s.json" % name), "wb") as f:
            f.write(data)
        files[rel] = data
    manifest["checksums"] = {rel: hashlib.sha256(data).hexdigest() for rel, data in files.items()}

    import zipfile
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2))
        for rel, data in files.items():
            z.writestr(rel, data)

    print("built", OUT, os.path.getsize(OUT), "bytes")
    from note_diversify import type_counts
    for name in ["EZ", "HD", "IN", "Im"]:
        tc = type_counts(charts[name])
        print("  %s Lv%d: %d notes, types tap/hold/flick/drag=%d/%d/%d/%d"
              % (name, levels[name], len(charts[name]),
                 tc.get(0, 0), tc.get(1, 0), tc.get(2, 0), tc.get(3, 0)))


if __name__ == "__main__":
    main()
