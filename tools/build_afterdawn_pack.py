# -*- coding: utf-8 -*-
"""Build the After Dawn pack (.endmsc) — S9ryne, 142.93 s, BPM 73.3.

Four difficulties EZ 5 / HD 10 / IN 16 / Im 20, each clearly harder than
the last ("越来越不当人"): Im adds 16th grids on weak beats, 32nd bursts,
double-tap walls and hold chains on top of IN.
"""
import hashlib
import json
import math
import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from note_diversify import diversify, type_counts

TMP = os.path.join(ROOT, "tools", "_pack_tmp_afterdawn")
OUT = os.path.join(ROOT, "packs", "afterdawn.endmsc")
AUDIO_OGG = os.path.join(TMP, "afterdawn.ogg")

TITLE = "After Dawn"
ARTIST = "S9ryne"
SONG_ID = "afterdawn"
DIFF_NAMES = ["EZ", "HD", "IN", "Im"]
LEVELS = {"EZ": 5, "HD": 10, "IN": 16, "Im": 20}

LANES = [0, 2, 1, 3]


def load_analysis():
    with open(os.path.join(TMP, "beats.json")) as f:
        return json.load(f)


def make_charts(an):
    beats = an["beats"]
    subs = an["subs"]
    p25, p50, p75, p90 = an["p25"], an["p50"], an["p75"], an["p90"]
    p10 = max(0.0, p25 - (p50 - p25) * 0.5)
    p40 = p25 + (p50 - p25) * 0.6
    p60 = p50 + (p75 - p50) * 0.4
    p30 = p25 + (p50 - p25) * 0.25
    p45 = p50 + (p75 - p50) * 0.1
    p80 = p75 + (p90 - p75) * 0.5
    p70 = p50 + (p75 - p50) * 0.8
    p85 = p75 + (p90 - p75) * 0.7
    period = 60.0 / an["bpm"]

    notes = []
    nid = [0]

    def add(t, lane, ntype, d=0.0, bounce=0.0):
        n = {"id": nid[0], "t": round(t * 1000.0, 1), "lane": lane,
             "type": ntype, "x": 400 + lane * 260, "y": 700,
             "line": 0, "size": 170}
        if d > 0:
            n["d"] = round(d * 1000.0, 1)
        if bounce > 0:
            n["bounce"] = round(bounce, 2)
        notes.append(n)
        nid[0] += 1

    def lanes_for(idx):
        return LANES[idx % 4]

    def sweep(interval):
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

    # ---------------- EZ 4
    def build_ez():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            if b["e"] >= p30:
                if i % 4 == 0:
                    if i % 16 == 0 and b["e"] >= p60:
                        add(b["t"], lanes_for(cnt), 1, d=1.5 * period)
                    elif i % 16 == 8 and b["e"] >= p40:
                        # mid-bar accent becomes a BOUNCY block in EZ
                        add(b["t"], lanes_for(cnt), 0, bounce=0.5)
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

    # ---------------- HD 11
    def build_hd():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            s = subs[i]
            if b["e"] >= p10:
                bb = 0.7 if i % 8 == 0 and b["e"] >= p50 else 0.0
                if i % 8 == 4 and b["e"] >= p40:
                    add(b["t"], lanes_for(cnt), 2)
                else:
                    add(b["t"], lanes_for(cnt), 0, bounce=bb)
                if b["e"] >= p60 and i % 2 == 0:
                    add(b["t"], (lanes_for(cnt) + 2) % 4, 0)
                cnt += 1
            if s["e"] >= p25:
                add(s["t"], (lanes_for(cnt) + 2) % 4, 0)
                cnt += 1
            if b["e"] >= p60:
                add(b["t"] + period * 0.25, (lanes_for(cnt) + 1) % 4, 0)
                add(b["t"] + period * 0.75, (lanes_for(cnt) + 3) % 4, 0)
                cnt += 2
            if s["e"] >= p80:
                add(s["t"], (lanes_for(cnt) + 1) % 4, 0)
                cnt += 1
        return sweep(0.07)

    # ---------------- IN 20 (brutal: 16th grid + 32nd bursts + chord walls)
    def build_in():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            s = subs[i]
            lane = lanes_for(cnt)
            if b["e"] >= p10:
                bb = 0.9 if i % 4 == 0 and b["e"] >= p30 else 0.0
                if i % 6 == 5 and b["e"] >= p30:
                    add(b["t"], lane, 2)
                else:
                    add(b["t"], lane, 0, bounce=bb)
                    # chord wall on every strong downbeat
                    if i % 2 == 0 and b["e"] >= p50:
                        add(b["t"], (lane + 1) % 4, 0)
                        add(b["t"], (lane + 3) % 4, 0)
                cnt += 1
            if s["e"] >= p10:
                add(s["t"], (lane + 2) % 4, 0)
                if b["e"] >= p60:
                    add(s["t"], (lane + 3) % 4, 0)
                    add(s["t"], (lane + 1) % 4, 0)
                cnt += 1
            # 16th grid on every beat above p30 (was p40)
            if b["e"] >= p30:
                add(b["t"] + period * 0.25, (lane + 1) % 4, 0)
                add(b["t"] + period * 0.5, (lane + 2) % 4, 0)
                add(b["t"] + period * 0.75, (lane + 3) % 4, 0)
                cnt += 3
            # 32nd bursts on the loudest beats
            if b["e"] >= p90:
                for k in range(1, 5):
                    add(b["t"] + period * 0.125 * k,
                        (lane + (k % 4) + 1) % 4, 0)
                cnt += 4
            # 24th-note drag triplet filler
            if b["e"] >= p70 and s["e"] < p25:
                for k in range(3):
                    add(b["t"] + period * (0.5 + k / 6.0),
                        (lane + k) % 4, 3)
                cnt += 3
        return sweep(0.055)

    # ---------------- Im 20: IN on steroids — 16ths everywhere, 32nd
    # bursts earlier, double-tap walls, hold chains, drag walls
    def build_im():
        notes.clear()
        nid[0] = 0
        cnt = 0
        for i, b in enumerate(beats):
            s_ = subs[i]
            lane = lanes_for(cnt)
            # every beat gets a note, no energy gate
            bb = 0.9 if i % 4 == 0 and b["e"] >= p25 else 0.0
            if i % 6 == 5:
                add(b["t"], lane, 2)
            elif i % 8 == 2 and b["e"] >= p40:
                add(b["t"], lane, 1, d=2.0 * period)
            else:
                add(b["t"], lane, 0, bounce=bb)
                if i % 2 == 0 and b["e"] >= p30:
                    add(b["t"], (lane + 1) % 4, 0)
                    add(b["t"], (lane + 3) % 4, 0)
            cnt += 1
            # half-beat always + chord on strong ones
            add(s_["t"], (lane + 2) % 4, 0)
            if b["e"] >= p50:
                add(s_["t"], (lane + 3) % 4, 0)
            cnt += 1
            # 16th grid on every beat (Im: no energy gate)
            add(b["t"] + period * 0.25, (lane + 1) % 4, 0)
            add(b["t"] + period * 0.5, (lane + 2) % 4, 0)
            add(b["t"] + period * 0.75, (lane + 3) % 4, 0)
            cnt += 3
            # 32nd bursts from p75 upward
            if b["e"] >= p75:
                for k in range(1, 6):
                    add(b["t"] + period * 0.125 * k,
                        (lane + (k % 4) + 1) % 4, 0)
                cnt += 5
            # drag triplet walls
            if b["e"] >= p50 and s_["e"] < p25:
                for k in range(3):
                    add(b["t"] + period * (0.5 + k / 6.0),
                        (lane + k) % 4, 3)
                cnt += 3
        return sweep(0.05)

    charts = {
        "EZ": build_ez(),
        "HD": build_hd(),
        "IN": build_in(),
        "Im": build_im(),
    }
    # Balance note types: pure tap walls are boring — mix flicks, drags,
    # holds. Params per difficulty: (flick_mod, drag_mod, hold_mod,
    # hold_min_factor).
    mix = {
        "EZ": (16, 7, 12, 1.4),
        "HD": (12, 4, 9, 1.05),
        "IN": (7, 3, 12, 0.95),
        "Im": (6, 3, 10, 0.9),
    }
    for name, ns in charts.items():
        fm, dm, hm, hf = mix[name]
        diversify(ns, fm, dm, hm, period, hold_min_factor=hf)
    return charts


def make_line_events(an, diff):
    """Segmented motion: NORMAL for a while -> TILT for a while -> back to
    normal -> occasionally SNAP 90 degrees (smooth quarter turn), play a
    while vertical, then return. Never permanently tilted."""
    import random
    dur = an["duration"]  # seconds; all phase math below is in seconds
    seed_map = {"EZ": 61, "HD": 62, "IN": 63, "Im": 64}
    rnd = random.Random(20261209 + seed_map[diff])
    cfg = {
        # normal-phase seconds, max tilt (rad), snap-90 probability
        "EZ": (11.0, 0.18, 0.00),
        "HD": (8.0, 0.38, 0.30),
        "IN": (5.5, 0.65, 0.50),
        "Im": (4.0, 0.75, 0.60),
    }
    normal_len, max_rot, jump_p = cfg[diff]

    ev = []

    def kf(t_s, x=800.0, y=700.0, rot=0.0, sx=1.0, sy=1.0, alpha=1.0, ease="smooth"):
        ev.append({"t": round(t_s * 1000.0, 1), "x": round(x, 1), "y": round(y, 1),
                   "rot": round(rot, 4), "sx": round(sx, 3), "sy": round(sy, 3),
                   "alpha": round(alpha, 3), "ease": ease})

    kf(0.0)  # start flat and centered
    t = normal_len * rnd.uniform(0.7, 1.1)
    sign = 1.0
    while t < dur - 2.5:
        if rnd.random() < jump_p:
            # ---- QUARTER TURN: rotate SMOOTHLY to 90 degrees ----
            jr = sign * math.pi * 0.5
            rot_up = {"EZ": 2.2, "HD": 1.8, "IN": 1.1, "Im": 0.95}[diff]
            kf(t, rot=0.0, ease="smooth")
            kf(t + rot_up, rot=jr, ease="smooth")   # smooth quarter turn
            hold = rnd.uniform(2.5, 4.5)
            t2 = t + rot_up + hold
            if rnd.random() < 0.4 and diff != "EZ":
                # double turn: keep rotating to the opposite side
                kf(t2, rot=jr, ease="smooth")
                kf(t2 + rot_up, rot=-jr, ease="smooth")
                hold2 = rnd.uniform(2.0, 3.5)
                t3 = t2 + rot_up + hold2
                kf(t3, rot=-jr, ease="smooth")
                kf(t3 + 1.4, rot=0.0, ease="smooth")  # ease back to flat
                t = t3 + 1.4 + normal_len * rnd.uniform(0.7, 1.1)
            else:
                kf(t2, rot=jr, y=700.0 + rnd.uniform(-50.0, 50.0), ease="smooth")
                kf(t2 + 1.4, rot=0.0, ease="smooth")  # ease back to flat
                t = t2 + 1.4 + normal_len * rnd.uniform(0.7, 1.1)
        else:
            # ---- TILT phase: lean over, sway, come back ----
            tilt = sign * max_rot * rnd.uniform(0.6, 1.0)
            up = rnd.uniform(1.0, 1.6)
            kf(t, rot=0.0, ease="smooth")
            kf(t + up, rot=tilt, x=800.0 + sign * 120.0, ease="smooth")
            hold = rnd.uniform(3.0, 6.0)
            kf(t + up + hold, rot=tilt * 0.8, x=800.0 - sign * 80.0, ease="smooth")
            kf(t + up + hold + up, rot=0.0, ease="smooth")
            t = t + up * 2.0 + hold + normal_len * rnd.uniform(0.7, 1.1)
        sign = -sign
    return ev


def _interp_events(events, t_ms):
    """Linear/sampled state of the main line at t_ms (for phrase anchors)."""
    evs = sorted(events, key=lambda e: e["t"])
    if t_ms <= evs[0]["t"]:
        return evs[0]
    if t_ms >= evs[-1]["t"]:
        return evs[-1]
    for k in range(len(evs) - 1):
        a, b = evs[k], evs[k + 1]
        if a["t"] <= t_ms <= b["t"]:
            f = (t_ms - a["t"]) / max(b["t"] - a["t"], 1e-6)
            out = {}
            for key in ("x", "y", "rot", "sx", "sy", "alpha"):
                out[key] = a[key] + (b[key] - a[key]) * f
            return out
    return evs[-1]


def apply_line_phrases(charts, an, main_events):
    """Replace a phrase of notes with a LINE_NOTE that spawns a real extra
    judgment line; the following notes ride that line ("line": spawn id)."""
    period = 60.0 / an["bpm"]
    beats = an["beats"]
    p75 = an["p75"]
    counts = {"EZ": 1, "HD": 2, "IN": 4, "Im": 5}
    phrase_len = 10  # beats the spawned line lives for

    for diff, notes in charts.items():
        want = counts[diff]
        total = len(beats)
        # candidate starts: energetic downbeats, spread through the song
        cand = [i for i, b in enumerate(beats)
                if i % 8 == 0 and i > 40 and i + phrase_len + 30 < total
                and b["e"] >= p75]
        if not cand:
            cand = [i for i, b in enumerate(beats) if i % 8 == 0 and i > 40]
        if not cand:
            continue
        picks = [cand[int(k * (len(cand) - 1) / max(want, 1))] for k in range(want)]
        picks = sorted(set(picks))

        for pi, i0 in enumerate(picks):
            t0 = beats[i0]["t"] * 1000.0
            t_end = t0 + phrase_len * period * 1000.0
            K = 100 + pi
            # strip main-line notes inside the phrase window
            notes[:] = [n for n in notes
                        if not (t0 - 200.0 <= n["t"] <= t_end)]
            anchor = _interp_events(main_events[diff], t0)
            base_rot = float(anchor.get("rot", 0.0))
            off = 0.55 if pi % 2 == 0 else -0.55
            # spawned line keyframes: appear at hit, dance, fade out
            kfs = []
            steps = [
                (0.0, 0.0, off),
                (2.0, 0.35 * (1 if pi % 2 else -1), off * 1.6),
                (5.0, -0.4 * (1 if pi % 2 else -1), -off * 0.4),
                (float(phrase_len), 0.2 * (1 if pi % 2 else -1), off),
            ]
            for (jb, dx, dr) in steps:
                tt = t0 + jb * period * 1000.0
                xx = max(320.0, min(1280.0, anchor["x"] + dx * 260.0))
                yy = max(520.0, min(730.0, anchor["y"]))
                rr = max(-1.35, min(1.35, base_rot + dr))
                kfs.append({"t": round(tt, 1), "x": round(xx, 1),
                            "y": round(yy, 1), "rot": round(rr, 4),
                            "sx": 1.0, "sy": 1.0, "alpha": 1.0,
                            "ease": "smooth"})
            kfs.append({"t": round(t_end + 1400.0, 1),
                        "x": kfs[-1]["x"], "y": kfs[-1]["y"],
                        "rot": kfs[-1]["rot"], "sx": 1.3, "sy": 1.3,
                        "alpha": 0.0, "ease": "smooth"})

            # the line-note itself rides the main line
            ln_lane = LANES[i0 % 4]
            notes.append({"t": round(t0, 1), "lane": ln_lane, "type": 4,
                          "x": 400 + ln_lane * 260, "y": 700, "line": 0,
                          "size": 170, "spawn_line": K, "line_kfs": kfs})
            # notes that ride the spawned line (start 3 beats after the hit:
            # >= approach window so they only render once the line exists)
            cnt = i0
            for j in range(3, phrase_len + 1):
                tb = t0 + j * period * 1000.0
                lane = LANES[cnt % 4]
                if diff == "EZ":
                    if j % 2 == 0:
                        notes.append({"t": round(tb, 1), "lane": lane,
                                      "type": 0, "x": 400 + lane * 260,
                                      "y": 700, "line": K, "size": 170})
                        cnt += 1
                elif diff == "HD":
                    notes.append({"t": round(tb, 1), "lane": lane, "type": 0,
                                  "x": 400 + lane * 260, "y": 700,
                                  "line": K, "size": 170})
                    cnt += 1
                    if j >= 6 and j % 2 == 0:
                        notes.append({"t": round(tb + period * 500.0, 1),
                                      "lane": (lane + 2) % 4, "type": 0,
                                      "x": 400 + lane * 260, "y": 700,
                                      "line": K, "size": 170})
                        cnt += 1
                else:  # IN: eighth grid, 16th pairs, flicks, doubles
                    ntype = 2 if j % 5 == 4 else 0
                    notes.append({"t": round(tb, 1), "lane": lane,
                                  "type": ntype, "x": 400 + lane * 260,
                                  "y": 700, "line": K, "size": 170})
                    notes.append({"t": round(tb + period * 500.0, 1),
                                  "lane": (lane + 2) % 4, "type": 0,
                                  "x": 400 + lane * 260, "y": 700,
                                  "line": K, "size": 170})
                    if j % 2 == 1:
                        notes.append({"t": round(tb + period * 250.0, 1),
                                      "lane": (lane + 3) % 4, "type": 0,
                                      "x": 400 + lane * 260, "y": 700,
                                      "line": K, "size": 170})
                        notes.append({"t": round(tb + period * 750.0, 1),
                                      "lane": (lane + 1) % 4, "type": 0,
                                      "x": 400 + lane * 260, "y": 700,
                                      "line": K, "size": 170})
                    cnt += 1
        notes.sort(key=lambda n: (n["t"], n["lane"]))
        for i, n in enumerate(notes):
            n["id"] = i
    return charts


def chart_json(meta, notes, line_events):
    return {"meta": meta, "notes": notes, "line_events": line_events, "effects": []}


def main():
    art_src = os.path.join(ROOT, "tools", "_pack_tmp", "art")
    art_dir = os.path.join(TMP, "art")
    os.makedirs(art_dir, exist_ok=True)
    for f in os.listdir(art_src):
        shutil.copyfile(os.path.join(art_src, f), os.path.join(art_dir, f))

    an = load_analysis()
    charts = make_charts(an)
    bpm = an["bpm"]
    main_events_by_diff = {name: make_line_events(an, name) for name in charts}
    apply_line_phrases(charts, an, main_events_by_diff)

    art_slots = {
        "tap": "art/tap.png", "hold": "art/hold.png", "hold_body": "art/hold_body.png",
        "flick": "art/flick.png", "drag": "art/drag.png", "line_note": "art/line_note.png",
        "judgment_line": "art/judgment_line.png", "hit": "art/hit.png",
    }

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
        "audio": "audio.ogg",
        "preview": preview_ms,
        "art": art_slots,
        "difficulties": [
            {"name": name, "level": LEVELS[name], "file": "charts/%s.json" % name}
            for name in DIFF_NAMES
        ],
    }

    files = {"audio.ogg": open(AUDIO_OGG, "rb").read()}
    for slot, rel in art_slots.items():
        files[rel] = open(os.path.join(TMP, rel.replace("/", os.sep)), "rb").read()
    for name, notes in charts.items():
        rel = "charts/%s.json" % name
        data = json.dumps(chart_json(
            {"title": TITLE, "artist": ARTIST, "bpm": bpm, "level": LEVELS[name]},
            notes, main_events_by_diff[name]),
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

    sync_dir = os.path.join(ROOT, ".endmsc")
    os.makedirs(sync_dir, exist_ok=True)
    shutil.copyfile(OUT, os.path.join(sync_dir, os.path.basename(OUT)))

    print("built", OUT, "%.1f MB" % (os.path.getsize(OUT) / 1048576.0))
    print("bpm=%.1f preview=%dms" % (bpm, preview_ms))
    for name in DIFF_NAMES:
        ns = charts[name]
        ts = [n["t"] for n in ns]
        gaps = [round(b - a, 1) for a, b in zip(ts, ts[1:])]
        med = sorted(gaps)[len(gaps) // 2] if gaps else 0
        nln = sum(1 for n in ns if n.get("type") == 4)
        nbn = sum(1 for n in ns if float(n.get("bounce", 0.0)) > 0.0)
        tc = type_counts(ns)
        snaps = sum(1 for e in main_events_by_diff[name]
                    if abs(abs(e.get("rot", 0.0)) - math.pi / 2) < 0.01)
        print("  %s Lv%d: %d notes, median gap %.0f ms, %d line-notes, "
              "%d bouncy, %d quarter-turns, types tap/hold/flick/drag=%d/%d/%d/%d"
              % (name, LEVELS[name], len(ns), med, nln, nbn, snaps,
                 tc.get(0, 0), tc.get(1, 0), tc.get(2, 0), tc.get(3, 0)))


if __name__ == "__main__":
    main()
