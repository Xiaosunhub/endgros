# -*- coding: utf-8 -*-
"""Build the Beethoven Blessing pack (.endmsc) from the user's Phigros asset pack.

Source: 贝多芬祝福_(Beethoven_Blessing)_all-assets.zip
  music.ogg           - original track (133.4 s, kept verbatim)
  illustration.png    - cover art
  charts/EZ|HD|IN.json - official Phigros v3 charts (multi-judge-line)

Conversion notes
  * Phigros time unit is 1/32 beat at BPM 170 -> t_ms = time * 60000/(170*32).
    Verified: last note 11776 ticks = 129.9 s vs audio 133.4 s.
  * Official types 1=Tap 2=Drag 3=Hold 4=Flick -> Endgros 0/3/1/2.
  * positionX in [-7,7] is quantised to the 4 keyboard lanes; simultaneous
    notes that land on the same lane are nudged to a free lane.
  * Official charts use several judge lines with per-line motion. Endgros keeps
    ONE main line with notes riding it (per the user's explicit requirement),
    so line motion is authored as keyframed segments that escalate per difficulty
    (tilt phases + smooth 90-degree quarter turns).
  * Im does not exist officially; it is derived from IN with 32nd bursts,
    double taps, flicks/drags and bouncy blocks, then 'line notes' spawn real
    extra judgment lines for short phrases.
Difficulties: EZ 5 / HD 10 / IN 16 / Im 20.
"""
import hashlib
import json
import math
import os
import random
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = os.path.join(ROOT, "tools", "_pack_tmp_beethoven")
OUT = os.path.join(ROOT, "packs", "beethoven.endmsc")

TITLE = "Beethoven Blessing"
ARTIST = "Nauts"
SONG_ID = "beethoven"
BPM = 170.0
TICK_MS = 60000.0 / (BPM * 32.0)
PERIOD_MS = 60000.0 / BPM
DURATION_MS = 133417.0
LEVELS = {"EZ": 5, "HD": 10, "IN": 16, "Im": 20}
SOURCE_DIFFS = ["EZ", "HD", "IN"]

# Phigros type -> Endgros type (TAP=0 HOLD=1 FLICK=2 DRAG=3 LINE=4)
TYPE_MAP = {1: 0, 2: 3, 3: 1, 4: 2}


def _lane_of(px: float) -> int:
    return max(0, min(3, int((px + 7.0) / 14.0 * 4.0)))


def convert_notes(chart: dict) -> list:
    """Flatten all official judge lines into one lane-based note list."""
    out = []
    for line in chart.get("judgeLineList", []):
        for side in ("notesAbove", "notesBelow"):
            for n in line.get(side, []):
                out.append({
                    "t": round(float(n["time"]) * TICK_MS, 1),
                    "lane": _lane_of(float(n.get("positionX", 0.0))),
                    "type": TYPE_MAP.get(int(n.get("type", 1)), 0),
                    "d": round(float(n.get("holdTime", 0.0)) * TICK_MS, 1),
                })
    out.sort(key=lambda n: (n["t"], n["lane"]))

    # Resolve simultaneous same-lane collisions (official had >1 judge line).
    # Prefer keeping the original lane of the earlier note; nudge later ones
    # to the nearest free lane in the same 20 ms bucket.
    buckets = {}
    for n in out:
        key = round(n["t"] / 20.0)
        buckets.setdefault(key, []).append(n)
    for key, group in buckets.items():
        if len(group) < 2:
            continue
        used = set()
        for n in group:
            if n["lane"] not in used:
                used.add(n["lane"])
                continue
            for cand in (n["lane"] + 1, n["lane"] - 1, n["lane"] + 2, n["lane"] - 2):
                if 0 <= cand <= 3 and cand not in used:
                    n["lane"] = cand
                    used.add(cand)
                    break
            else:
                # more than 4 notes in one bucket: drop the extras
                n["_drop"] = True
    out = [n for n in out if not n.get("_drop")]
    out.sort(key=lambda n: (n["t"], n["lane"]))
    for i, n in enumerate(out):
        n["id"] = i
        n["x"] = 400 + n["lane"] * 260
        n["y"] = 700
        n["line"] = 0
        n["size"] = 170
        if n["d"] <= 0:
            del n["d"]
    return out


def derive_im(in_notes: list) -> list:
    """IN -> Im: 32nd bursts, doubles, flicks/drags and bouncy blocks."""
    rnd = random.Random(20261208)
    src = [dict(n) for n in in_notes]
    out = []

    def add(t, lane, typ, d=0.0, bounce=0.0):
        if t < 0 or t > DURATION_MS - 2000:
            return
        n = {"t": round(t, 1), "lane": lane, "type": typ,
             "x": 400 + lane * 260, "y": 700, "line": 0, "size": 170}
        if d > 0:
            n["d"] = round(d, 1)
        if bounce > 0:
            n["bounce"] = round(bounce, 2)
        out.append(n)

    for i, n in enumerate(src):
        t = n["t"]
        lane = n["lane"]
        typ = n["type"]
        out.append(dict(n))
        nxt_t = src[i + 1]["t"] if i + 1 < len(src) else t + 1000.0
        gap = nxt_t - t
        progress = t / DURATION_MS
        # 32nd burst: fill gaps with a run of 1/32 notes. Im is the most
        # inhuman tier, so bursts start early (gap > ~1/8 beat) and can stack
        # up to four extra notes between two IN notes.
        if gap >= PERIOD_MS * 0.16 and typ in (0, 2, 3):
            step = PERIOD_MS / 4.0
            burst = int(min(4, (gap - 30.0) / step))
            for k in range(1, burst + 1):
                tt = t + step * k
                if tt < nxt_t - 28.0:
                    bl = (lane + k) % 4
                    bt = 2 if (k % 3 == 0 and progress > 0.2) else 0
                    add(tt, bl, bt, bounce=1.0 if (i % 16 == 0 and k == 1) else 0.0)
        # double tap on strong notes, escalating with song progress
        if typ == 0 and gap > PERIOD_MS * 0.18 and rnd.random() < 0.30 + 0.35 * progress:
            dl = (lane + 2) % 4
            add(t, dl, 3 if rnd.random() < 0.25 else 0)
        # offbeat 16th extra hit to break the straight rhythm
        if typ == 0 and gap > PERIOD_MS * 0.35 and rnd.random() < 0.22 + 0.2 * progress:
            add(t + PERIOD_MS * 0.5, (lane + 1) % 4, 0)
        # convert some taps to flicks to break up tap walls
        if typ == 0 and i % 23 == 7 and gap > PERIOD_MS * 0.3:
            out[-1]["type"] = 2
        # bouncy accents on quarter-note grid
        if typ == 0 and i % 13 == 0:
            out[-1]["bounce"] = 0.9

    # lane collision pass (32nd bursts can stack on the same lane/time)
    buckets = {}
    for n in out:
        buckets.setdefault(round(n["t"] / 18.0), []).append(n)
    for group in buckets.values():
        if len(group) < 2:
            continue
        used = set()
        for n in group:
            if n["lane"] not in used:
                used.add(n["lane"])
                continue
            for cand in (n["lane"] + 1, n["lane"] - 1, n["lane"] + 2, n["lane"] - 2):
                if 0 <= cand <= 3 and cand not in used:
                    n["lane"] = cand
                    n["x"] = 400 + cand * 260
                    used.add(cand)
                    break
            else:
                n["_drop"] = True
    out = [n for n in out if not n.get("_drop")]
    out.sort(key=lambda n: (n["t"], n["lane"]))
    for i, n in enumerate(out):
        n["id"] = i
    return out


def make_line_events(diff: str) -> list:
    """Segmented motion: normal -> tilt -> normal -> smooth 90-degree turn."""
    seed_map = {"EZ": 11, "HD": 22, "IN": 33, "Im": 44}
    rnd = random.Random(20261208 + seed_map[diff])
    cfg = {
        "EZ": (11.0, 0.16, 0.0),
        "HD": (8.5, 0.34, 0.22),
        "IN": (6.5, 0.55, 0.42),
        "Im": (4.5, 0.85, 0.6),
    }
    normal_len, max_rot, jump_p = cfg[diff]
    ev = []

    def kf(t_s, x=800.0, y=700.0, rot=0.0, sx=1.0, sy=1.0, alpha=1.0, ease="smooth"):
        ev.append({"t": round(t_s * 1000.0, 1), "x": round(x, 1), "y": round(y, 1),
                   "rot": round(rot, 4), "sx": round(sx, 3), "sy": round(sy, 3),
                   "alpha": round(alpha, 3), "ease": ease, "line": 0})

    kf(0.0)
    t = normal_len * rnd.uniform(0.7, 1.1)
    sign = 1.0
    dur_s = DURATION_MS / 1000.0
    while t < dur_s - 2.5:
        if rnd.random() < jump_p:
            jr = sign * math.pi * 0.5
            rot_up = {"EZ": 2.2, "HD": 1.8, "IN": 1.4, "Im": 1.1}[diff]
            kf(t, rot=0.0, ease="smooth")
            kf(t + rot_up, rot=jr, ease="smooth")
            hold = rnd.uniform(2.5, 4.5)
            t2 = t + rot_up + hold
            if rnd.random() < 0.4 and diff != "EZ":
                kf(t2, rot=jr, ease="smooth")
                kf(t2 + rot_up, rot=-jr, ease="smooth")
                t3 = t2 + rot_up + rnd.uniform(2.0, 3.5)
                kf(t3, rot=-jr, ease="smooth")
                kf(t3 + 1.4, rot=0.0, ease="smooth")
                t = t3 + 1.4 + normal_len * rnd.uniform(0.7, 1.1)
            else:
                kf(t2, rot=jr, y=700.0 + rnd.uniform(-50.0, 50.0), ease="smooth")
                kf(t2 + 1.4, rot=0.0, ease="smooth")
                t = t2 + 1.4 + normal_len * rnd.uniform(0.7, 1.1)
        else:
            tilt = sign * max_rot * rnd.uniform(0.6, 1.0)
            up = rnd.uniform(1.0, 1.6)
            kf(t, rot=0.0, ease="smooth")
            kf(t + up, rot=tilt, x=800.0 + sign * 120.0, ease="smooth")
            hold = rnd.uniform(3.0, 6.0)
            kf(t + up + hold, rot=tilt * 0.8, x=800.0 - sign * 80.0, ease="smooth")
            kf(t + up * 2.0 + hold, rot=0.0, ease="smooth")
            t = t + up * 2.0 + hold + normal_len * rnd.uniform(0.7, 1.1)
        sign = -sign
    return ev


def _interp(events, t_ms):
    evs = sorted(events, key=lambda e: e["t"])
    if t_ms <= evs[0]["t"]:
        return evs[0]
    if t_ms >= evs[-1]["t"]:
        return evs[-1]
    for a, b in zip(evs, evs[1:]):
        if a["t"] <= t_ms <= b["t"]:
            f = (t_ms - a["t"]) / max(b["t"] - a["t"], 1e-6)
            return {k: a[k] + (b[k] - a[k]) * f for k in ("x", "y", "rot")}
    return evs[-1]


def apply_line_phrases(charts, main_events):
    """Turn a phrase of notes into a LINE_NOTE that spawns a real extra line."""
    counts = {"EZ": 1, "HD": 2, "IN": 3, "Im": 4}
    phrase_beats = 10
    for diff, notes in charts.items():
        want = counts[diff]
        total = len(notes)
        cand = [i for i in range(0, total, 8)
                if 40 < i < total - phrase_beats - 30
                and notes[i]["t"] > 20000.0]
        if not cand:
            continue
        picks = [cand[int(k * (len(cand) - 1) / max(want, 1))] for k in range(want)]
        picks = sorted(set(picks))
        for pi, i0 in enumerate(picks):
            t0 = notes[i0]["t"]
            t_end = t0 + phrase_beats * PERIOD_MS
            new_id = 100 + pi
            notes[:] = [n for n in notes if not (t0 - 200.0 <= n["t"] <= t_end)]
            anchor = _interp(main_events[diff], t0)
            base_rot = anchor["rot"]
            off = 0.55 if pi % 2 == 0 else -0.55
            kfs = []
            for (jb, dx, dr) in [
                (0.0, 0.0, off),
                (2.0, 0.35 * (1 if pi % 2 else -1), off * 1.6),
                (5.0, -0.4 * (1 if pi % 2 else -1), -off * 0.4),
                (float(phrase_beats), 0.2 * (1 if pi % 2 else -1), off),
            ]:
                tt = t0 + jb * PERIOD_MS
                xx = max(320.0, min(1280.0, anchor["x"] + dx * 260.0))
                yy = max(520.0, min(730.0, anchor["y"]))
                rr = max(-1.35, min(1.35, base_rot + dr))
                kfs.append({"t": round(tt, 1), "x": round(xx, 1), "y": round(yy, 1),
                            "rot": round(rr, 4), "sx": 1.0, "sy": 1.0,
                            "alpha": 1.0, "ease": "smooth"})
            kfs.append({"t": round(t_end + 1400.0, 1), "x": kfs[-1]["x"],
                        "y": kfs[-1]["y"], "rot": kfs[-1]["rot"],
                        "sx": 1.3, "sy": 1.3, "alpha": 0.0, "ease": "smooth"})
            ln_lane = notes[i0 % len(notes)]["lane"] if notes else 0
            notes.append({"t": round(t0, 1), "lane": ln_lane, "type": 4,
                          "x": 400 + ln_lane * 260, "y": 700, "line": 0,
                          "size": 170, "spawn_line": new_id, "line_kfs": kfs})
            cnt = i0
            for j in range(3, phrase_beats + 1):
                tb = t0 + j * PERIOD_MS
                lane = cnt % 4
                if diff == "EZ" and j % 2 == 1:
                    continue
                ntype = 2 if (diff in ("IN", "Im") and j % 5 == 4) else 0
                notes.append({"t": round(tb, 1), "lane": lane, "type": ntype,
                              "x": 400 + lane * 260, "y": 700, "line": new_id,
                              "size": 170})
                if diff in ("IN", "Im"):
                    notes.append({"t": round(tb + PERIOD_MS * 0.5, 1),
                                  "lane": (lane + 2) % 4, "type": 0,
                                  "x": 400 + ((lane + 2) % 4) * 260, "y": 700,
                                  "line": new_id, "size": 170})
                    if diff == "Im" and j % 2 == 0:
                        notes.append({"t": round(tb, 1), "lane": (lane + 1) % 4,
                                      "type": 0, "x": 400 + ((lane + 1) % 4) * 260,
                                      "y": 700, "line": new_id, "size": 170})
                cnt += 1
        notes.sort(key=lambda n: (n["t"], n["lane"]))
        for i, n in enumerate(notes):
            n["id"] = i


def main():
    # copy art from the existing GRRRLS pack (Phigros-exact note sprites)
    src_pack = os.path.join(ROOT, "packs", "grrrls.endmsc")
    with zipfile.ZipFile(src_pack) as zsrc:
        art = {name: zsrc.read(name) for name in zsrc.namelist()
               if name.startswith("art/")}

    charts = {}
    official = {}
    for diff in SOURCE_DIFFS:
        data = json.load(open(os.path.join(TMP, "charts", "%s.json" % diff), encoding="utf-8"))
        official[diff] = data
        charts[diff] = convert_notes(data)
    charts["Im"] = derive_im(charts["IN"])

    main_events = {d: make_line_events(d) for d in LEVELS}
    apply_line_phrases(charts, main_events)

    audio = open(os.path.join(TMP, "music.ogg"), "rb").read()
    cover = open(os.path.join(TMP, "illustration.png"), "rb").read()
    files = {"audio.ogg": audio, "art/cover.png": cover}
    files.update(art)

    art_slots = {
        "tap": "art/tap.png", "hold": "art/hold.png", "hold_body": "art/hold_body.png",
        "flick": "art/flick.png", "drag": "art/drag.png", "line_note": "art/line_note.png",
        "judgment_line": "art/judgment_line.png", "hit": "art/hit.png",
        "cover": "art/cover.png",
    }

    manifest = {
        "format": "endmsc", "version": 1, "id": SONG_ID,
        "title": TITLE, "artist": ARTIST, "bpm": BPM,
        "audio": "audio.ogg", "preview": 30000,
        "art": art_slots,
        "difficulties": [
            {"name": d, "level": LEVELS[d], "file": "charts/%s.json" % d}
            for d in ["EZ", "HD", "IN", "Im"]
        ],
    }
    for d, notes in charts.items():
        rel = "charts/%s.json" % d
        data = json.dumps({"meta": {"title": TITLE, "artist": ARTIST,
                                    "bpm": BPM, "level": LEVELS[d]},
                           "notes": notes, "line_events": main_events[d],
                           "effects": []}, separators=(",", ":")).encode("utf-8")
        files[rel] = data
    manifest["checksums"] = {rel: hashlib.sha256(d).hexdigest()
                             for rel, d in files.items()}

    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2))
        for rel, data in files.items():
            z.writestr(rel, data)

    sync_dir = os.path.join(ROOT, ".endmsc")
    os.makedirs(sync_dir, exist_ok=True)
    shutil.copyfile(OUT, os.path.join(sync_dir, os.path.basename(OUT)))

    print("built", OUT, "%.1f MB" % (os.path.getsize(OUT) / 1048576.0))
    for d in ["EZ", "HD", "IN", "Im"]:
        ns = charts[d]
        ts = sorted(n["t"] for n in ns)
        gaps = [b - a for a, b in zip(ts, ts[1:])]
        med = sorted(gaps)[len(gaps) // 2] if gaps else 0
        tc = {}
        for n in ns:
            tc[n["type"]] = tc.get(n["type"], 0) + 1
        turns = sum(1 for e in main_events[d]
                    if abs(abs(e["rot"]) - math.pi / 2) < 0.01)
        print("  %s Lv%d: %d notes, median gap %.0fms, types(tap/hold/flick/drag/line)=%d/%d/%d/%d/%d, turns=%d"
              % (d, LEVELS[d], len(ns), med, tc.get(0,0), tc.get(1,0),
                 tc.get(2,0), tc.get(3,0), tc.get(4,0), turns))


if __name__ == "__main__":
    main()
