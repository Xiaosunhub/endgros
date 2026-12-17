# -*- coding: utf-8 -*-
"""Build the 'DJ Titon - Windows XP' pack (.endmsc), 5 difficulties.

Audio: the user's real MP3 from E:\\DJ Titon - windows xp.mp3 (converted to
ogg). BPM 100.3, 249 s, 416 detected beats. Notes are generated from the
per-beat / per-half-beat energy table so density follows the music.

TRACKLESS chart: every note carries a FREE, chart-authored design-space `x`
inside the ten touched cells (356.7..1223.3). Once written it is frozen; the
game reads x directly and never re-derives it from the judgment line pose,
so a moving/rotating line cannot drift notes sideways. Keys 1-0 touch a note
when its x falls inside that key's cell.
"""
import hashlib
import json
import os
import shutil
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = os.path.join(ROOT, "tools", "_pack_tmp_djtiton")
OUT = os.path.join(ROOT, "packs", "djtiton.endmsc")
AUDIO_OGG = os.path.join(TMP, "audio.ogg")

SONG_ID = "djtiton"
TITLE = "Windows XP"
ARTIST = "DJ Titon"
DIFFS = ["EZ", "HD", "IN", "Im", "AT"]
LEVELS = {"EZ": 6, "HD": 12, "IN": 17, "Im": 21, "AT": 26}

# Trackless free-x range (10 cells, centre 790, step 86.6667)
X0 = 400.0
DX = 86.6667
X_LO = X0 - DX * 0.5      # 356.67
X_HI = X0 + DX * 9.5      # 1223.33


def load_analysis():
    with open(os.path.join(TMP, "beats.json")) as f:
        return json.load(f)


def make_line_events(an, diff):
    """Main judgment line (id 0) drifts and slowly rotates through the song,
    exercise the 'fixed x while line moves' behaviour. Idle charts stay flat."""
    bpm = an["bpm"]
    beat = 60000.0 / bpm
    dur_ms = int(float(an["duration"]) * 1000.0) if "duration" in an else 249000
    amp = {"EZ": 20, "HD": 45, "IN": 80, "Im": 110, "AT": 140}[diff]
    rot = {"EZ": 0.0, "HD": 0.06, "IN": 0.14, "Im": 0.22, "AT": 0.30}[diff]
    ev = []
    t = 0.0
    i = 0
    while t <= dur_ms:
        ph = t / 8000.0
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
    p50 = an["p50"]
    bpm = an["bpm"]
    beat = 60000.0 / bpm

    # density config per difficulty: beat-subdivision + energy threshold
    cfg = {
        "EZ": {"step": 2.0, "thr": 0.134, "chance": 0.95, "hold": 0.05, "flick": 0.05, "drag": 0.06},
        "HD": {"step": 1.0, "thr": 0.184, "chance": 0.92, "hold": 0.07, "flick": 0.08, "drag": 0.10},
        "IN": {"step": 1.0, "thr": 0.057, "chance": 0.95, "hold": 0.08, "flick": 0.10, "drag": 0.12},
        "Im": {"step": 0.5, "thr": 0.100, "chance": 0.88, "hold": 0.08, "flick": 0.11, "drag": 0.12},
        "AT": {"step": 0.5, "thr": 0.040, "chance": 0.95, "hold": 0.06, "flick": 0.12, "drag": 0.13},
    }[diff]

    # grid of candidate hits from beats + offbeats, with energy
    grid = []
    for b in beats:
        grid.append((b["t"] * 1000.0, b["e"]))
    for s in subs:
        grid.append((s["t"] * 1000.0, s["e"]))
    grid.sort()
    # deterministic filter to configured subdivision
    step_ms = cfg["step"] * beat
    picked = []
    last_t = -1e9
    for t_ms, e in grid:
        if e < cfg["thr"]:
            continue
        if t_ms - last_t < step_ms * 0.75:
            continue
        # deterministic pseudo-random gate from time (no RNG state dependence)
        r = ((int(t_ms) * 1103515245 + 12345) & 0x7FFFFFFF) / float(0x7FFFFFFF)
        if r > cfg["chance"]:
            continue
        picked.append((t_ms, e))
        last_t = t_ms

    notes = []
    nid = 0
    # free-x: wander across the whole field deterministically, no lane snap
    xwander = 0
    for idx, (t_ms, e) in enumerate(picked):
        xwander = (xwander + 3 + (idx % 7)) % 10
        # add a small non-grid jitter so x is genuinely authored/free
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

    # AT: sprinkle a few exact simultaneous chords for the CHORD mechanic
    if diff == "AT":
        extra = []
        chord_n = 0
        for i in range(0, len(notes) - 1, 37):
            a = notes[i]
            b = dict(a)
            b["id"] = nid
            b["x"] = max(X_LO, min(X_HI, a["x"] + DX * 3.0))
            b["lane"] = (a["lane"] + 3) % 10
            extra.append(b)
            nid += 1
            chord_n += 1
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
        rel = "charts/%s.json" % (d if d != "Im" else "Im")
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
    print("bpm=%.1f" % bpm)
    for d in DIFFS:
        print("  %-3s L%-2d notes=%d" % (d, LEVELS[d], len(charts[d])))


if __name__ == "__main__":
    main()
