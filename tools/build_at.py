# -*- coding: utf-8 -*-
"""Generate AT (Harder than IM) charts for every .endmsc pack.

Derives from Im (falls back to IN for packs without one) and cranks the
density way past non-human territory:

- 16th/32nd fills inside every sparse gap (>=120ms) between consecutive notes
- double taps (2-note chords) appended to isolated taps
- a slice of isolated taps converted to flicks
- hard constraints: >=48ms spacing, lanes kept in 0..3, line notes untouched

Writes charts/AT.json, appends the difficulty to the manifest and recomputes
all checksums. Covers packs/, .endmsc/ backups and the shared user pack
library. Deterministic per pack (seeded by title).
"""
import glob, hashlib, json, os, random, shutil, sys, tempfile, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
USER_PACKS = os.path.join(os.environ.get("APPDATA", ""), "Godot",
                          "app_userdata", "Endgros", "endgros_packs")
MIN_GAP = 48.0      # ms, hard floor between any two note times
TAP, HOLD, FLICK, DRAG, LINE_NOTE = 0, 1, 2, 3, 4


def lane_x(lane):
    return 400 + 260 * lane


def isolated(note, notes, window=100.0):
    t = float(note["t"])
    for other in notes:
        if other is note:
            continue
        if abs(float(other["t"]) - t) < window:
            return False
    return True


def build_at_chart(base):
    rng = random.Random("at-" + str(base.get("meta", {}).get("title", "")))
    notes_in = sorted(base["notes"], key=lambda n: float(n["t"]))
    notes_out = [dict(n) for n in notes_in]
    additions = []

    # --- fills inside sparse gaps between consecutive notes ---
    for a, b in zip(notes_in, notes_in[1:]):
        ta, tb = float(a["t"]), float(b["t"])
        g = tb - ta
        if g < 120.0 or g > 2000.0:
            continue
        if int(a.get("type", 0)) == LINE_NOTE or int(b.get("type", 0)) == LINE_NOTE:
            continue
        if g >= 250.0:
            n_ins = min(int(g // 150.0) + 1, 6)  # ~150ms -> 32nd wall feel
        else:
            n_ins = 1
        spacing = g / float(n_ins + 1)
        if spacing < MIN_GAP + 2.0:
            continue
        lane = int(a.get("lane", 0))
        step = rng.choice([1, 1, 3, 2])  # walk pattern
        for j in range(1, n_ins + 1):
            t = ta + g * j / float(n_ins + 1)
            lane = (lane + step) % 4
            r = rng.random()
            ntype = TAP
            if r < 0.14:
                ntype = DRAG
            elif r < 0.28:
                ntype = FLICK
            additions.append({"t": t, "lane": lane, "type": ntype, "line": int(a.get("line", 0))})
            if spacing >= 140.0 and rng.random() < 0.3:
                # stack a second note -> chord walls
                additions.append({"t": t, "lane": (lane + 2) % 4, "type": TAP,
                                  "line": int(a.get("line", 0))})

    # --- doubles + flick conversion on isolated taps ---
    for n in notes_in:
        ntype = int(n.get("type", 0))
        if ntype != TAP or not isolated(n, notes_in):
            continue
        r = rng.random()
        lane = int(n.get("lane", 0))
        if r < 0.35:
            additions.append({"t": float(n["t"]), "lane": (lane + 2) % 4, "type": TAP,
                              "line": int(n.get("line", 0))})
        elif r < 0.52:
            n["type"] = FLICK  # flick the isolated tap (in-place upgrade)

    # merge additions, enforce MIN_GAP against everything
    for a in additions:
        # keep clear of existing note times
        ok = True
        for n in notes_out:
            if abs(float(n["t"]) - a["t"]) < MIN_GAP:
                ok = False
                break
        if ok:
            notes_out.append(a)

    notes_out.sort(key=lambda n: float(n["t"]))
    next_id = 1 + max([int(n.get("id", 0)) for n in notes_out] or [0])
    for n in notes_out:
        n.setdefault("id", 0)
        if int(n.get("id", 0)) == 0 or "id" not in n:
            pass
    # reassign ids cleanly
    for k, n in enumerate(notes_out):
        n["id"] = k
        n.setdefault("x", lane_x(int(n.get("lane", 0))))
        n.setdefault("y", 700)
        n.setdefault("size", 170)
        n.setdefault("line", 0)

    out = {
        "meta": dict(base.get("meta", {})),
        "notes": notes_out,
        "line_events": base.get("line_events", []),
        "effects": base.get("effects", []),
    }
    return out, len(notes_out)


def repack(pack):
    zin = zipfile.ZipFile(pack)
    entries = {}
    for info in zin.infolist():
        entries[info.filename] = zin.read(info.filename)
    zin.close()

    manifest = json.loads(entries["manifest.json"])
    diffs = manifest.get("difficulties", [])
    names = [str(d.get("name", "")) for d in diffs]
    if "AT" in names:
        return None  # already generated
    base_file = None
    for cand in ("Im", "IM", "IN"):
        for d in diffs:
            if str(d.get("name", "")) == cand:
                base_file = str(d.get("file", ""))
                base_level = int(d.get("level", 15))
                break
        if base_file:
            break
    if not base_file or base_file not in entries:
        return None

    base = json.loads(entries[base_file].decode("utf-8"))
    at, count = build_at_chart(base)
    at["meta"]["level"] = base_level + 2
    at_bytes = json.dumps(at, ensure_ascii=False).encode("utf-8")
    entries["charts/AT.json"] = at_bytes
    manifest["difficulties"] = diffs + [{"name": "AT", "level": base_level + 2,
                                         "file": "charts/AT.json"}]
    manifest["checksums"] = {rel: hashlib.sha256(d).hexdigest()
                             for rel, d in entries.items() if rel != "manifest.json"}
    entries["manifest.json"] = json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8")

    fd, tmp = tempfile.mkstemp(suffix=".endmsc", dir=os.path.dirname(pack))
    os.close(fd)
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for rel, data in entries.items():
            zout.writestr(rel, data)
    shutil.move(tmp, pack)
    return count


def main():
    packs = sorted(glob.glob(os.path.join(ROOT, "packs", "*.endmsc"))) \
          + sorted(glob.glob(os.path.join(ROOT, ".endmsc", "*.endmsc"))) \
          + sorted(glob.glob(os.path.join(USER_PACKS, "*.endmsc")))
    if not packs:
        print("no packs found"); sys.exit(1)
    done = []
    for p in packs:
        title = ""
        try:
            z = zipfile.ZipFile(p)
            title = json.loads(z.read("manifest.json").decode("utf-8")).get("title", "")
            z.close()
        except Exception:
            pass
        if str(title).upper().find("NEON") >= 0:
            print("%-42s skip (demo/edit pack)" % os.path.relpath(p, ROOT))
            continue
        n = repack(p)
        if n is None:
            print("%-42s skipped (AT exists or no base)" % os.path.relpath(p, ROOT))
        else:
            done.append(p)
            print("%-42s AT generated, %d notes" % (os.path.relpath(p, ROOT), n))
    print("--- verify ---")
    ok = True
    for p in packs:
        z = zipfile.ZipFile(p)
        m = json.loads(z.read("manifest.json"))
        for rel, sha in m["checksums"].items():
            if hashlib.sha256(z.read(rel)).hexdigest() != sha:
                print("BAD", p, rel); ok = False
        z.close()
    print("ALL OK" if ok else "FAILURES PRESENT")
    print("AT added to %d packs" % len(done))


if __name__ == "__main__":
    main()
