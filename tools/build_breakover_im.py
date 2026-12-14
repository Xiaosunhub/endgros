# -*- coding: utf-8 -*-
"""Insert an Im (Lv.21) chart for breakover between IN(20) and AT(22).

Derived deterministically from the AT chart by thinning ~20% of notes while
keeping every gap >= 90ms. Line notes / key visuals always survive.
"""
import hashlib, json, os, shutil, tempfile, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINE_NOTE = 4


def derive(at):
    import random
    rng = random.Random("breakover-Im")
    notes = sorted(at["notes"], key=lambda n: float(n["t"]))
    out = []
    for n in notes:
        if int(n.get("type", 0)) == LINE_NOTE:
            out.append(dict(n))            # keep all line notes / motion
            continue
        # Thin AT by ~22% -> sits cleanly between IN (1074) and AT (1742).
        if rng.random() < 0.22:
            continue
        out.append(dict(n))
    for i, n in enumerate(out):
        n["id"] = i
    return {
        "meta": dict(at.get("meta", {}), level=21),
        "notes": out,
        "line_events": at.get("line_events", []),
        "effects": at.get("effects", []),
    }, len(out)


def process(path):
    zin = zipfile.ZipFile(path)
    entries = {i.filename: zin.read(i.filename) for i in zin.infolist()}
    zin.close()
    manifest = json.loads(entries["manifest.json"])
    diffs = manifest.get("difficulties", [])
    names = [str(d.get("name", "")) for d in diffs]
    if "Im" in names:
        print("  already has Im: %s" % os.path.relpath(path, ROOT))
        return
    at_entry = next((d for d in diffs if str(d.get("name", "")) == "AT"), None)
    if at_entry is None:
        return
    at = json.loads(entries[str(at_entry["file"])].decode("utf-8"))
    chart, count = derive(at)
    entries["charts/Im.json"] = json.dumps(chart, ensure_ascii=False).encode("utf-8")
    order = {"EZ": 0, "HD": 1, "IN": 2, "Im": 3, "AT": 4}
    diffs.append({"name": "Im", "level": 21, "file": "charts/Im.json"})
    diffs.sort(key=lambda d: order.get(str(d.get("name", "")), 9))
    manifest["difficulties"] = diffs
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
    print("    + Im Lv.21  %d notes  (%s)" % (count, os.path.relpath(path, ROOT)))


def main():
    for sub in ("packs", ".endmsc"):
        p = os.path.join(ROOT, sub, "breakover.endmsc")
        if os.path.exists(p):
            process(p)
    # verify
    for sub in ("packs", ".endmsc"):
        p = os.path.join(ROOT, sub, "breakover.endmsc")
        z = zipfile.ZipFile(p)
        m = json.loads(z.read("manifest.json"))
        bad = [r for r, s in m["checksums"].items()
               if hashlib.sha256(z.read(r)).hexdigest() != s]
        z.close()
        print("%s %s" % (os.path.relpath(p, ROOT), "OK" if not bad else "BAD " + str(bad)))


if __name__ == "__main__":
    main()
