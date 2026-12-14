#!/usr/bin/env python3
"""Reassign difficulty levels into the new bands the user specified:

    EZ 1-6, HD 7-10, IN 11-17, Im 18-22, AT 23-27

Songs are ordered easiest -> hardest (rushe, demo, afterdawn, beethoven,
breakover, grrrls) and each band is spread across that order so the classic
EZ < HD < IN < Im < AT ladder is preserved within every song.
"""
import json
import os
import shutil
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Easiest first. demo is a short tutorial-ish boss, rushe is the easiest.
ORDER = ["rushe", "demo", "afterdawn", "beethoven", "breakover", "grrrls"]

# level per song in ORDER, chosen inside each requested band
LEVELS = {
    "EZ": [1, 2, 3, 4, 5, 6],
    "HD": [7, 7, 8, 9, 9, 10],
    "IN": [11, 12, 13, 14, 16, 17],
    "Im": [18, 18, 19, 20, 21, 22],
    "AT": [23, 24, 24, 25, 26, 27],
}
BANDS = {"EZ": (1, 6), "HD": (7, 10), "IN": (11, 17),
         "Im": (18, 22), "AT": (23, 27)}


def main():
    for idx, pack in enumerate(ORDER):
        path = os.path.join(ROOT, "packs", pack + ".endmsc")
        with zipfile.ZipFile(path) as z:
            names = z.namelist()
            blobs = {n: z.read(n) for n in names}
        m = json.loads(blobs["manifest.json"])
        changes = []
        for d in m["difficulties"]:
            name = d["name"]
            if name in LEVELS and idx < len(LEVELS[name]):
                new = LEVELS[name][idx]
                lo, hi = BANDS[name]
                assert lo <= new <= hi, (pack, name, new)
                if d["level"] != new:
                    changes.append(f"{name} {d['level']}->{new}")
                d["level"] = new
        blobs["manifest.json"] = json.dumps(m, ensure_ascii=False).encode("utf-8")
        # checksums don't include manifest.json; chart bytes unchanged
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            for n in names:
                z.writestr(n, blobs[n])
        dot = os.path.join(ROOT, ".endmsc", pack + ".endmsc")
        if os.path.exists(dot):
            shutil.copyfile(path, dot)
        print(f"{pack:12} {', '.join(changes) or 'no change'}")


if __name__ == "__main__":
    main()
