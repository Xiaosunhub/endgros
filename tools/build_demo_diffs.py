# -*- coding: utf-8 -*-
"""Derive EZ/HD/IN/Im charts from the demo (neon_overdrive) AT chart.

The demo pack is the chapter-4 boss but shipped with only AT. This builds a
full difficulty ladder so the chapter plays like every other song. Notes are
thinned out deterministically (seeded by pack id) with per-tier density
targets; LINE_NOTE and all line events are always kept. No audio is touched.
Writes both packs/ and .endmsc/ copies and recomputes checksums.
"""
import hashlib, json, os, shutil, tempfile, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINE_NOTE = 4
TARGETS = [
    # name, level, keep_ratio, min_gap_ms
    ("EZ", 4, 0.22, 500.0),
    ("HD", 8, 0.42, 320.0),
    ("IN", 11, 0.66, 220.0),
    ("Im", 12, 0.85, 150.0),
]


def derive(at, name, level, keep, min_gap, seed):
    import random
    rng = random.Random(seed + "-" + name)
    notes = sorted(at["notes"], key=lambda n: float(n["t"]))
    out = []
    last_t = -1e18
    for n in notes:
        if int(n.get("type", 0)) == LINE_NOTE:
            out.append(dict(n))            # line-note + its motion always kept
            continue
        t = float(n["t"])
        if t - last_t < min_gap:
            continue
        if rng.random() > keep:
            continue
        out.append(dict(n))
        last_t = t
    for i, n in enumerate(out):
        n["id"] = i
    chart = {
        "meta": dict(at.get("meta", {}), level=level),
        "notes": out,
        "line_events": at.get("line_events", []),
        "effects": at.get("effects", []),
    }
    return chart, len(out)


def process(path):
    zin = zipfile.ZipFile(path)
    entries = {i.filename: zin.read(i.filename) for i in zin.infolist()}
    zin.close()
    manifest = json.loads(entries["manifest.json"])
    diffs = manifest.get("difficulties", [])
    names = [str(d.get("name", "")) for d in diffs]
    if all(str(t[0]) in names for t in TARGETS):
        print("  already complete: %s" % os.path.relpath(path, ROOT))
        return False
    base_entry = next((d for d in diffs if str(d.get("name", "")) == "AT"), None)
    if base_entry is None:
        print("  no AT base, skip")
        return False
    base_file = str(base_entry.get("file", "charts/at.json"))
    at = json.loads(entries[base_file].decode("utf-8"))
    sid = str(manifest.get("id", "demo"))
    new_diffs = []
    for name, level, keep, gap in TARGETS:
        if name in names:
            continue
        chart, count = derive(at, name, level, keep, gap, sid)
        rel = "charts/%s.json" % name
        entries[rel] = json.dumps(chart, ensure_ascii=False).encode("utf-8")
        new_diffs.append({"name": name, "level": level, "file": rel})
        print("    + %-3s Lv.%-2d  %3d notes" % (name, level, count))
    # Keep difficulty order EZ,HD,IN,Im,AT.
    order = {"EZ": 0, "HD": 1, "IN": 2, "Im": 3, "AT": 4}
    all_diffs = diffs + new_diffs
    all_diffs.sort(key=lambda d: order.get(str(d.get("name", "")), 9))
    manifest["difficulties"] = all_diffs
    manifest["checksums"] = {
        rel: hashlib.sha256(data).hexdigest()
        for rel, data in entries.items() if rel != "manifest.json"
    }
    entries["manifest.json"] = json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8")
    fd, tmp = tempfile.mkstemp(suffix=".endmsc", dir=os.path.dirname(path))
    os.close(fd)
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for rel, data in entries.items():
            zout.writestr(rel, data)
    shutil.move(tmp, path)
    return True


def verify(path):
    z = zipfile.ZipFile(path)
    m = json.loads(z.read("manifest.json"))
    bad = []
    for rel, sha in m.get("checksums", {}).items():
        if hashlib.sha256(z.read(rel)).hexdigest() != sha:
            bad.append(rel)
    z.close()
    return not bad, bad


def main():
    paths = [os.path.join(ROOT, "packs", "demo.endmsc"),
             os.path.join(ROOT, ".endmsc", "demo.endmsc")]
    for p in paths:
        if not os.path.exists(p):
            continue
        print("== %s ==" % os.path.relpath(p, ROOT))
        process(p)
    print("== verify ==")
    ok = True
    for p in paths:
        if not os.path.exists(p):
            continue
        good, bad = verify(p)
        print("  %s %s" % (os.path.relpath(p, ROOT), "OK" if good else "BAD " + str(bad)))
        ok = ok and good
    print("ALL OK" if ok else "FAILURES")


if __name__ == "__main__":
    main()
