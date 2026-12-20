# -*- coding: utf-8 -*-
"""Build the 'Rush E 2' (Sheet Music Boss) pack (.endmsc), 5 difficulties.

Audio: extracted from the user's WeChat MP4 (Rush E 2, 168.6 s, AAC 44.1 kHz
-> ogg). analyze_beat reports 93.1 BPM (half-time); the track is the classic
186 BPM rush arrangement, so the chart grid is forced to 186.2 BPM.

Trackless free-x (same contract as build_level_pack.py): every note carries a
chart-authored design-space `x` in the ten touched cells (356.7..1223.3).
Frozen once written; the game reads x directly, never re-derives it from the
judgment line pose.

Difficulty ladder (user's handwritten table, top of every band):
EZ7 / HD13 / IN18 / Im22 / AT27. AT adds a quarter-beat grid and dense
simultaneous chords so each tier is clearly harder than the last.
"""
import hashlib
import json
import os
import shutil
import zipfile

import analyze_beat as ab

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = os.path.join(ROOT, "tools", "_e2_audio")
OUT = os.path.join(ROOT, "packs", "rush_e2.endmsc")
AUDIO_OGG = os.path.join(TMP, "audio.ogg")

SONG_ID = "rush_e2"
TITLE = "Rush E 2"
ARTIST = "Sheet Music Boss"
DIFFS = ["EZ", "HD", "IN", "Im", "AT"]
LEVELS = {"EZ": 7, "HD": 13, "IN": 18, "Im": 22, "AT": 27}
BPM = 186.2

# Trackless free-x range (10 cells, centre 790, step 86.6667)
X0 = 400.0
DX = 86.6667
X_LO = X0 - DX * 0.5
X_HI = X0 + DX * 9.5


def make_analysis():
    """Regenerate beats/subs/quarters at the forced double-time BPM."""
    sr, mono = ab.read_wav(os.path.join(TMP, "audio.wav"))
    dur = len(mono) / sr
    fps = sr / ab.HOP
    env = ab.envelope(mono, sr)
    onset = ab.onset_strength(env)
    bpm = BPM
    offset = ab.detect_phase(onset, bpm, fps)
    period = 60.0 / bpm

    def energy_at(t, before, after):
        f0 = int(max(0, (t - period * before) * fps))
        f1 = int(min(len(env), (t + period * after) * fps))
        seg = env[f0:f1]
        return sum(seg) / max(1, len(seg)) if f1 > f0 else 0.0

    beats = []
    subs = []
    quarters = []
    t = offset
    while t + period <= dur:
        beats.append({"t": round(t, 4), "e": round(energy_at(t, 0.15, 0.5), 5)})
        subs.append({"t": round(t + period * 0.5, 4),
                     "e": round(energy_at(t + period * 0.5, 0.12, 0.35), 5)})
        quarters.append({"t": round(t + period * 0.25, 4),
                         "e": round(energy_at(t + period * 0.25, 0.10, 0.30), 5)})
        quarters.append({"t": round(t + period * 0.75, 4),
                         "e": round(energy_at(t + period * 0.75, 0.10, 0.30), 5)})
        t += period

    sorted_e = sorted(b["e"] for b in beats)

    def pct(p):
        return sorted_e[min(len(sorted_e) - 1, int(p * len(sorted_e)))]

    data = {
        "duration": round(dur, 3), "bpm": bpm, "offset": round(offset, 4),
        "beats": beats, "subs": subs, "quarters": quarters,
        "p25": pct(0.25), "p50": pct(0.50), "p75": pct(0.75), "p90": pct(0.90),
    }
    with open(os.path.join(TMP, "beats.json"), "w") as f:
        json.dump(data, f)
    return data


def load_analysis():
    path = os.path.join(TMP, "beats.json")
    if os.path.exists(path):
        with open(path) as f:
            d = json.load(f)
        if abs(d.get("bpm", 0) - BPM) < 0.5 and "quarters" in d:
            return d
    return make_analysis()


def make_line_events(an, diff):
    """Judgment line drift / rotation; grows with difficulty."""
    dur_ms = int(float(an["duration"]) * 1000.0)
    amp = {"EZ": 20, "HD": 45, "IN": 75, "Im": 105, "AT": 140}[diff]
    rot = {"EZ": 0.0, "HD": 0.05, "IN": 0.12, "Im": 0.20, "AT": 0.28}[diff]
    ev = []
    t = 0.0
    i = 0
    while t <= dur_ms:
        x = 790.0 + amp * (1 if (i % 2) else -1) * (0.5 + 0.5 * abs((i % 3) - 1))
        y = 700.0 - 12.0 * (i % 4)
        r = rot * ((i % 4) - 1.5) / 1.5
        ev.append({"t": round(t, 1), "x": round(x, 1), "y": round(y, 1),
                   "rot": round(r, 4), "sx": 1.0, "sy": 1.0,
                   "alpha": 1.0, "ease": "smooth", "line": 0})
        t += 4000.0
        i += 1
    return ev


def build_chart(an, diff):
    beats = an["beats"]
    subs = an["subs"]
    quarters = an["quarters"]
    beat = 60000.0 / an["bpm"]

    cfg = {
        "EZ": {"step": 2.0, "thr": 0.110, "chance": 0.92, "hold": 0.06, "flick": 0.05, "drag": 0.07},
        "HD": {"step": 1.0, "thr": 0.130, "chance": 0.92, "hold": 0.07, "flick": 0.07, "drag": 0.09},
        "IN": {"step": 0.5, "thr": 0.095, "chance": 0.94, "hold": 0.08, "flick": 0.09, "drag": 0.11},
        "Im": {"step": 0.25, "thr": 0.055, "chance": 0.96, "hold": 0.07, "flick": 0.10, "drag": 0.12},
        "AT": {"step": 0.25, "thr": 0.025, "chance": 0.99, "hold": 0.06, "flick": 0.11, "drag": 0.13},
    }[diff]

    grid = []
    for b in beats:
        grid.append((b["t"] * 1000.0, b["e"]))
    for s in subs:
        grid.append((s["t"] * 1000.0, s["e"]))
    if diff in ("Im", "AT"):
        for q in quarters:
            grid.append((q["t"] * 1000.0, q["e"]))
    grid.sort()

    step_ms = cfg["step"] * beat
    picked = []
    last_t = -1e9
    for t_ms, e in grid:
        if e < cfg["thr"]:
            continue
        if t_ms - last_t < step_ms * 0.75:
            continue
        r = ((int(t_ms) * 1103515245 + 12345) & 0x7FFFFFFF) / float(0x7FFFFFFF)
        if r > cfg["chance"]:
            continue
        picked.append((t_ms, e))
        last_t = t_ms

    notes = []
    nid = 0
    xwander = 0
    for idx, (t_ms, e) in enumerate(picked):
        xwander = (xwander + 3 + (idx % 7)) % 10
        jitter = (((idx * 37) % 13) - 6) * 2.1
        x = X0 + xwander * DX + jitter
        x = max(X_LO, min(X_HI, round(x, 1)))
        r = ((idx * 2654435761) & 0x7FFFFFFF) / float(0x7FFFFFFF)
        if r < cfg["hold"]:
            ntype = 1
        elif r < cfg["hold"] + cfg["flick"]:
            ntype = 2
        elif r < cfg["hold"] + cfg["flick"] + cfg["drag"]:
            ntype = 3
        else:
            ntype = 0
        n = {"id": nid, "t": round(t_ms, 1), "lane": (idx % 10),
             "type": ntype, "x": x, "y": 700.0, "line": 0, "size": 170}
        if ntype == 1:
            n["d"] = round(beat * (1.0 if diff in ("EZ", "HD") else 0.5), 1)
        notes.append(n)
        nid += 1

    # Dense exact simultaneous chords for the CHORD mechanic, scaled by tier.
    chord_every = {"EZ": 0, "HD": 97, "IN": 53, "Im": 31, "AT": 19}[diff]
    if chord_every:
        extra = []
        for i in range(0, len(notes) - 1, chord_every):
            a = notes[i]
            for k in range(1, 3 if diff == "AT" else 2):
                b = dict(a)
                b["id"] = nid
                b["x"] = max(X_LO, min(X_HI, a["x"] + DX * (2.0 * k)))
                b["lane"] = (a["lane"] + 2 * k) % 10
                extra.append(b)
                nid += 1
        notes.extend(extra)
        notes.sort(key=lambda n: n["t"])
        for i, nn in enumerate(notes):
            nn["id"] = i
    return notes


def chart_json(meta, notes, line_events):
    return {"meta": meta, "notes": notes, "line_events": line_events, "effects": []}


def main():
    an = load_analysis()
    bpm = an["bpm"]

    art_src = os.path.join(ROOT, "tools", "_pack_tmp", "art")
    art_slots = {
        "tap": "art/tap.png", "hold": "art/hold.png", "hold_body": "art/hold_body.png",
        "flick": "art/flick.png", "drag": "art/drag.png", "line_note": "art/line_note.png",
        "judgment_line": "art/judgment_line.png", "hit": "art/hit.png",
    }
    files = {"audio.ogg": open(AUDIO_OGG, "rb").read()}
    for rel in art_slots.values():
        src = os.path.join(art_src, os.path.basename(rel))
        files[rel] = open(src, "rb").read()

    charts = {}
    for d in DIFFS:
        notes = build_chart(an, d)
        charts[d] = notes
        rel = "charts/%s.json" % d
        data = json.dumps(chart_json(
            {"title": TITLE, "artist": ARTIST, "bpm": bpm, "level": LEVELS[d]},
            notes, make_line_events(an, d)),
            ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        files[rel] = data

    manifest = {
        "format": "endmsc", "version": 1,
        "id": SONG_ID, "title": TITLE, "artist": ARTIST,
        "bpm": bpm, "audio": "audio.ogg", "preview": 30000,
        "art": art_slots,
        "difficulties": [
            {"name": d, "level": LEVELS[d], "file": "charts/%s.json" % d} for d in DIFFS
        ],
    }
    manifest["checksums"] = {rel: hashlib.sha256(data).hexdigest()
                             for rel, data in files.items()}

    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2))
        for rel, data in files.items():
            z.writestr(rel, data)

    sync_dir = os.path.join(ROOT, ".endmsc")
    os.makedirs(sync_dir, exist_ok=True)
    shutil.copyfile(OUT, os.path.join(sync_dir, os.path.basename(OUT)))

    print("built", OUT, "%.1f MB" % (os.path.getsize(OUT) / 1048576.0))
    print("bpm=%.1f duration=%.1fs" % (bpm, an["duration"]))
    for d in DIFFS:
        print("  %-3s L%-2d notes=%d" % (d, LEVELS[d], len(charts[d])))


if __name__ == "__main__":
    main()
