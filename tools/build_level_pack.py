# -*- coding: utf-8 -*-
"""Build the 'Level!' (Dapper Husky) clear-reward pack (.endmsc), 4 difficulties.

Audio: extracted from the user's WeChat MP4 (Level! chase music, 167 s, AAC
44.1 kHz -> ogg). Forced BPM 150.0 (analyze_beat reports 75.4 fundamental with
149.7 double candidate; the real track is the fast ~150 BPM chase arrangement).
Notes are generated from a per-beat / per-half-beat energy table so density
follows the music.

TRACKLESS free-x (same contract as build_djtiton_pack.py): every note carries
a chart-authored design-space `x` inside the ten touched cells (356.7..1223.3).
Frozen once written; the game reads x directly, never re-derives it from the
judgment line pose. Keys 1-0 touch a note when its x falls in that key's cell.

This is a CHAPTER 2 CLEAR-REWARD song: it is listed in ch2 but hidden in the
song select until Beethoven's Blessing has been cleared (see GameConfig
CLEAR_REWARD_SONGS / is_song_visible).
"""
import hashlib
import json
import math
import os
import shutil
import zipfile

import analyze_beat as ab

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = os.path.join(ROOT, "tools", "_level_audio")
OUT = os.path.join(ROOT, "packs", "level.endmsc")
AUDIO_OGG = os.path.join(TMP, "audio.ogg")

SONG_ID = "level"
TITLE = "Level!"
ARTIST = "Dapper Husky"
DIFFS = ["EZ", "HD", "IN", "Im"]
LEVELS = {"EZ": 6, "HD": 9, "IN": 15, "Im": 17}
BPM = 150.0

# Trackless free-x range (10 cells, centre 790, step 86.6667)
X0 = 400.0
DX = 86.6667
X_LO = X0 - DX * 0.5      # 356.67
X_HI = X0 + DX * 9.5      # 1223.33


def make_analysis():
    """Regenerate beats/subs at the forced (double-time) BPM."""
    sr, mono = ab.read_wav(os.path.join(TMP, "audio.wav"))
    dur = len(mono) / sr
    fps = sr / ab.HOP
    env = ab.envelope(mono, sr)
    onset = ab.onset_strength(env)
    bpm = BPM
    offset = ab.detect_phase(onset, bpm, fps)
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
        "duration": round(dur, 3), "bpm": bpm, "offset": round(offset, 4),
        "beats": beats, "subs": subs,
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
        if abs(d.get("bpm", 0) - BPM) < 0.5:
            return d
    return make_analysis()


def make_line_events(an, diff):
    """Main line drifts / slowly rotates; grows with difficulty."""
    dur_ms = int(float(an["duration"]) * 1000.0)
    amp = {"EZ": 18, "HD": 40, "IN": 70, "Im": 100}[diff]
    rot = {"EZ": 0.0, "HD": 0.05, "IN": 0.12, "Im": 0.20}[diff]
    ev = []
    t = 0.0
    i = 0
    while t <= dur_ms:
        x = 800.0 + amp * (1 if (i % 2) else -1) * (0.5 + 0.5 * abs((i % 3) - 1))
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
    bpm = an["bpm"]
    beat = 60000.0 / bpm

    cfg = {
        "EZ": {"step": 2.0, "thr": 0.120, "chance": 0.92, "hold": 0.05, "flick": 0.04, "drag": 0.06},
        "HD": {"step": 1.0, "thr": 0.150, "chance": 0.92, "hold": 0.07, "flick": 0.07, "drag": 0.09},
        "IN": {"step": 0.5, "thr": 0.115, "chance": 0.92, "hold": 0.08, "flick": 0.09, "drag": 0.11},
        "Im": {"step": 0.5, "thr": 0.060, "chance": 0.95, "hold": 0.07, "flick": 0.10, "drag": 0.12},
    }[diff]

    grid = []
    for b in beats:
        grid.append((b["t"] * 1000.0, b["e"]))
    for s in subs:
        grid.append((s["t"] * 1000.0, s["e"]))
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

    # Im: a few exact simultaneous chords for the CHORD mechanic.
    if diff == "Im":
        extra = []
        for i in range(0, len(notes) - 1, 53):
            a = notes[i]
            b = dict(a)
            b["id"] = nid
            b["x"] = max(X_LO, min(X_HI, a["x"] + DX * 3.0))
            b["lane"] = (a["lane"] + 3) % 10
            extra.append(b)
            nid += 1
        notes.extend(extra)
        notes.sort(key=lambda n: n["t"])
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
