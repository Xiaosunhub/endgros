# -*- coding: utf-8 -*-
"""Build the Astronomia pack (.endmsc) with 4 difficulties.

Audio: real track (converted from the user's mp3). Charts are generated from
beat analysis (beats.json produced by analyze_beat.py): every note lands on the
detected beat/half-beat grid, and density follows the measured per-beat
energy, so notes stay in sync with the actual music.
Difficulties: EZ 3 / HD 8 / IN 17 / Im 20.
"""
import hashlib
import json
import math
import os
import shutil
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = os.path.join(ROOT, "tools", "_pack_tmp_astro")
OUT = os.path.join(ROOT, "packs", "astronomia.endmsc")

TITLE = "Astronomia"
ARTIST = "Tony Igy"
SONG_ID = "astronomia"
LEVELS = {"EZ": 4, "HD": 9, "IN": 18, "Im": 21}

LANES = [0, 2, 1, 3]
LANES_ALT = [3, 1, 2, 0]


def load_analysis():
    with open(os.path.join(TMP, "beats.json")) as f:
        return json.load(f)


def make_charts(an):
    beats = an["beats"]
    subs = an["subs"]
    p25, p50, p75, p90 = an["p25"], an["p50"], an["p75"], an["p90"]
    p40 = p25 + (p50 - p25) * 0.6
    p60 = p50 + (p75 - p50) * 0.4
    p30 = p25 + (p50 - p25) * 0.25
    p45 = p50 + (p75 - p50) * 0.1
    p80 = p75 + (p90 - p75) * 0.5
    p85 = p75 + (p90 - p75) * 0.7
    period = 60.0 / an["bpm"]

    notes = []
    nid = [0]

    def add(t, lane, ntype, d=0.0):
        notes.append({"id": nid[0], "t": round(t * 1000.0, 1), "lane": lane,
                      "type": ntype, "x": 400 + lane * 260, "y": 700,
                      "line": 0, "size": 170,
                      **({"d": round(d * 1000.0, 1)} if d > 0 else {})})
        nid[0] += 1

    def lanes_for(idx):
        return LANES[idx % 4]

    def sweep(interval):
        """Sort notes, enforce min spacing between distinct times (keep
        simultaneous notes = doubles), re-id."""
        notes.sort(key=lambda n: (n["t"], n["lane"]))
        out = []
        last = -999.0
        for n in notes:
            gap = n["t"] - last
            if 1e-6 < gap < interval - 1e-6:
                continue
            out.append(n)
            last = n["t"]
        for i, n in enumerate(out):
            n["id"] = i
        return out

    # ---------------- EZ 4: all active beats + hot offbeats, holds on bars
    def build_ez():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            if b["e"] >= p30:
                if i % 4 == 0:
                    if i % 8 == 0 and b["e"] >= p60:
                        add(b["t"], lanes_for(cnt), 1, d=1.5 * period)
                    else:
                        add(b["t"], lanes_for(cnt), 0)
                    cnt += 1
                elif i % 4 == 2 and b["e"] >= p60:
                    add(b["t"], lanes_for(cnt), 0)
                    cnt += 1
                elif i % 4 == 1 and b["e"] >= p85:
                    add(b["t"], lanes_for(cnt), 0)
                    cnt += 1
        return sweep(0.38)

    # ---------------- HD 9: full eighth grid, 16th pairs on hot parts, flicks
    def build_hd():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            s = subs[i]
            if b["e"] >= p25:
                if i % 8 == 4 and b["e"] >= p40:
                    add(b["t"], lanes_for(cnt), 2)  # flick accent
                else:
                    add(b["t"], lanes_for(cnt), 0)
                cnt += 1
            if s["e"] >= p45:
                add(s["t"], (lanes_for(cnt) + 2) % 4, 0)
                cnt += 1
            if b["e"] >= p80:
                add(b["t"] + period * 0.25, (lanes_for(cnt) + 1) % 4, 0)
                add(b["t"] + period * 0.75, (lanes_for(cnt) + 3) % 4, 0)
                cnt += 2
            if s["e"] >= p90:
                add(s["t"], (lanes_for(cnt) + 1) % 4, 0)  # offbeat double
                cnt += 1
        return sweep(0.09)

    # ---------------- IN 18: constant 16ths on hot sections, doubles, drags
    def build_in():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            s = subs[i]
            lane = lanes_for(cnt)
            if b["e"] >= p25:
                if i % 6 == 5 and b["e"] >= p40:
                    add(b["t"], lane, 2)
                else:
                    add(b["t"], lane, 0)
                    if i % 4 == 0 and b["e"] >= p75:
                        add(b["t"], (lane + 1) % 4, 0)  # downbeat double
                cnt += 1
            if s["e"] >= p25:
                add(s["t"], (lane + 2) % 4, 0)
                if b["e"] >= p85:
                    add(s["t"], (lane + 3) % 4, 0)  # offbeat double
                cnt += 1
            if b["e"] >= p40:
                add(b["t"] + period * 0.25, (lane + 1) % 4, 0)
                add(b["t"] + period * 0.75, (lane + 3) % 4, 0)
                cnt += 2
            if b["e"] >= p85:
                add(b["t"] + period * 0.5, (lane + 2) % 4, 0)  # full 16th bar
                cnt += 1
            if b["e"] >= p60 and s["e"] < p25:
                add(b["t"] + period * 0.5, (lane + 1) % 4, 3)  # syncopated drag
                cnt += 1
        return sweep(0.062)

    # ---------------- Im 21: 8ths everywhere, 16th fills, 32nd bursts on drops
    def build_im():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            s = subs[i]
            lane = lanes_for(cnt)
            if b["e"] >= p25:
                if i % 16 == 8 and b["e"] >= p40:
                    add(b["t"], lane, 2)
                else:
                    add(b["t"], lane, 0)
                    if i % 4 == 0 and b["e"] >= p60:
                        add(b["t"], (lane + 1) % 4, 0)  # downbeat doubles
                cnt += 1
            if s["e"] >= p25:
                add(s["t"], (lane + 2) % 4, 0)
                if b["e"] >= p80:
                    add(s["t"], (lane + 3) % 4, 0)  # double on hot offbeats
                cnt += 1
            if b["e"] >= p30:
                add(b["t"] + period * 0.25, (lane + 1) % 4, 0)
                add(b["t"] + period * 0.75, (lane + 3) % 4, 0)
                cnt += 2
            if b["e"] >= p85:
                # 32nd burst: fills 0.25..0.75 in eighth-of-a-beat steps
                for k, frac in enumerate((0.375, 0.5, 0.625)):
                    add(b["t"] + period * frac, (lane + 1 + (k % 2)) % 4, 0)
                add(b["t"] + period * 0.5, (lane + 2) % 4, 0)
                cnt += 4
            elif b["e"] >= p60:
                add(b["t"] + period * 0.5, (lane + 2) % 4, 3)  # drag on top of 16th
                cnt += 1
        return sweep(0.042)

    return {
        "EZ": build_ez(),
        "HD": build_hd(),
        "IN": build_in(),
        "Im": build_im(),
    }


def make_line_events(an, diff):
    """Keyframes for the moving judgment line, one profile per difficulty."""
    period = 60.0 / an["bpm"]
    beats = an["beats"]
    p75, p90 = an["p75"], an["p90"]

    profiles = {
        # step (beats), x amp, rot amp (rad), y range, scale amp, alpha dip
        "EZ": (16, 160.0, 0.10, 24.0, 0.00, 0.0),
        "HD": (8, 300.0, 0.30, 40.0, 0.06, 0.0),
        "IN": (8, 420.0, 0.55, 70.0, 0.12, 0.08),
        "Im": (4, 480.0, 1.05, 90.0, 0.18, 0.15),
    }
    step, ax, arot, ayv, asc, adip = profiles[diff]

    events = [{"t": 0.0, "x": 800.0, "y": 700.0, "rot": 0.0,
               "sx": 1.0, "sy": 1.0, "alpha": 1.0, "ease": "smooth"}]
    sign = 1.0
    for i, b in enumerate(beats):
        if i % step != 0 or i == 0:
            continue
        t = b["t"]
        hot = b["e"] >= p75
        very_hot = b["e"] >= p90
        rot = sign * arot * (1.35 if very_hot else (1.0 if hot else 0.7))
        x = 800.0 + sign * ax * (1.2 if very_hot else 1.0)
        y = 700.0 - ayv * (0.6 + 0.4 * math.sin(i * 0.7))
        sc = 1.0 + asc * (1.4 if very_hot else 1.0) * abs(math.sin(i * 0.5))
        al = 1.0 - adip * (1.0 if hot else 0.4)
        events.append({"t": round(t * 1000.0, 1),
                       "x": round(x, 1), "y": round(y, 1),
                       "rot": round(rot, 4),
                       "sx": round(sc, 3), "sy": round(sc, 3),
                       "alpha": round(al, 3), "ease": "smooth"})
        sign = -sign
    return events


def chart_json(meta, notes, line_events):
    return {"meta": meta, "notes": notes, "line_events": line_events, "effects": []}


def main():
    # stage audio + art
    art_src = os.path.join(ROOT, "tools", "_pack_tmp", "art")
    art_dir = os.path.join(TMP, "art")
    os.makedirs(art_dir, exist_ok=True)
    for f in os.listdir(art_src):
        shutil.copyfile(os.path.join(art_src, f), os.path.join(art_dir, f))

    audio_path = os.path.join(TMP, "audio.wav")
    an = load_analysis()
    charts = make_charts(an)
    bpm = an["bpm"]

    art_slots = {
        "tap": "art/tap.png", "hold": "art/hold.png", "hold_body": "art/hold_body.png",
        "flick": "art/flick.png", "drag": "art/drag.png", "line_note": "art/line_note.png",
        "judgment_line": "art/judgment_line.png", "hit": "art/hit.png",
    }

    # preview = first high-energy beat after 30 s (the drop)
    preview_ms = 30000
    for b in an["beats"]:
        if b["t"] >= 30.0 and b["e"] >= an["p90"]:
            preview_ms = int(b["t"] * 1000)
            break

    manifest = {
        "format": "endmsc",
        "version": 1,
        "id": SONG_ID,
        "title": TITLE,
        "artist": ARTIST,
        "bpm": bpm,
        "audio": "audio.wav",
        "preview": preview_ms,
        "art": art_slots,
        "difficulties": [
            {"name": name, "level": LEVELS[name], "file": "charts/%s.json" % name}
            for name in ["EZ", "HD", "IN", "Im"]
        ],
    }

    files = {"audio.wav": open(audio_path, "rb").read()}
    for slot, rel in art_slots.items():
        files[rel] = open(os.path.join(TMP, rel.replace("/", os.sep)), "rb").read()
    for name, notes in charts.items():
        rel = "charts/%s.json" % name
        data = json.dumps(chart_json(
            {"title": TITLE, "artist": ARTIST, "bpm": bpm, "level": LEVELS[name]},
            notes, make_line_events(an, name)),
            separators=(",", ":")).encode("utf-8")
        os.makedirs(os.path.join(TMP, "charts"), exist_ok=True)
        with open(os.path.join(TMP, "charts", "%s.json" % name), "wb") as f:
            f.write(data)
        files[rel] = data
    manifest["checksums"] = {rel: hashlib.sha256(d).hexdigest() for rel, d in files.items()}

    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2))
        for rel, data in files.items():
            z.writestr(rel, data)

    # keep the .endmsc backup folder in sync
    sync_dir = os.path.join(ROOT, ".endmsc")
    os.makedirs(sync_dir, exist_ok=True)
    shutil.copyfile(OUT, os.path.join(sync_dir, os.path.basename(OUT)))

    print("built", OUT, "%.1f MB" % (os.path.getsize(OUT) / 1048576.0))
    print("bpm=%.1f preview=%dms" % (bpm, preview_ms))
    for name in ["EZ", "HD", "IN", "Im"]:
        ns = charts[name]
        ts = [n["t"] for n in ns]
        gaps = [round(b - a, 1) for a, b in zip(ts, ts[1:])]
        med = sorted(gaps)[len(gaps) // 2] if gaps else 0
        ne = len(make_line_events(an, name))
        print("  %s Lv%d: %d notes, median gap %.0f ms, %d line keyframes"
              % (name, LEVELS[name], len(ns), med, ne))


if __name__ == "__main__":
    main()
