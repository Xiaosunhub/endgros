#!/usr/bin/env python3
"""Remap all chart notes from the old 4-lane layout (x=400/660/920/1180)
to a 10-lane layout (keys 1..0) spread evenly across the judgment line.

Lane assignment: notes sorted by (time, id) are handed lanes in a rotating
but key-spread order so that notes never cluster on keys 1/4/7/0 and same-time
chords land on distinct keys. Deterministic and idempotent on lane/x fields.

Also rewrites the `x` field to match the new lane (for tools / compatibility);
the runtime renderer uses `lane` via LineTrack, not `x`.
"""
import json
import os
import shutil
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACKS = ["afterdawn", "beethoven", "breakover", "demo", "grrrls", "rushe"]
LANES = 10
X0 = 400.0
DX = 86.6667  # keep the old 4-lane total width (780px) across 9 gaps

# Rotating order that visits all 10 keys before repeating, but jumps around so
# successive notes don't sit on adjacent keys (better reading than 0,1,2,...).
ORDER = [0, 4, 7, 2, 9, 5, 1, 8, 3, 6]


def checksums_from_manifest(z, manifest):
    return manifest.get("checksums", {})


def remap(pack):
    rel = f"packs/{pack}.endmsc"
    dot = f".endmsc/{pack}.endmsc"
    path = os.path.join(ROOT, rel)
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        blobs = {n: z.read(n) for n in names}
    manifest = json.loads(blobs["manifest.json"])
    total = 0
    for diff in manifest["difficulties"]:
        fn = diff["file"]
        chart = json.loads(blobs[fn])
        notes = chart.get("notes", [])
        # group by time so simultaneous notes get distinct keys
        order_by_time = sorted(range(len(notes)),
                               key=lambda i: (float(notes[i].get("t", 0)), int(notes[i].get("id", i))))
        counter = 0
        for i in order_by_time:
            lane = ORDER[counter % LANES]
            notes[i]["lane"] = lane
            notes[i]["x"] = round(X0 + lane * DX, 1)
            counter += 1
        # restore original array order (notes are already time-sorted in file)
        chart["notes"] = notes
        blobs[fn] = json.dumps(chart, ensure_ascii=False).encode("utf-8")
        total += len(notes)
    # recompute checksums for every file that has one
    sums = checksums_from_manifest(None, manifest)
    if isinstance(sums, dict):
        for name, old in list(sums.items()):
            if name in blobs:
                import hashlib
                sums[name] = hashlib.sha256(blobs[name]).hexdigest()
        manifest["checksums"] = sums
    blobs["manifest.json"] = json.dumps(manifest, ensure_ascii=False).encode("utf-8")

    # write packs/ copy
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for n in names:
            z.writestr(n, blobs[n])
    # mirror to .endmsc/
    dotpath = os.path.join(ROOT, dot)
    if os.path.exists(dotpath):
        shutil.copyfile(path, dotpath)
    print(f"{pack}: remapped {total} notes across {LANES} lanes")


if __name__ == "__main__":
    for p in PACKS:
        remap(p)
    print("done")
