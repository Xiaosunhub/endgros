#!/usr/bin/env python3
"""Apply the handwritten level sheet (2026-12-16) to the existing 6 packs.

New bands:  EZ 1-7 / HD 8-13 / IN 14-18 / IM 19-22 / AT 23-27

The sheet explicitly names some bands for 4 songs; those are used verbatim
(user confirmed the numbers, other bands of those songs stay as-is).
afterdawn and demo are not on the sheet -> out-of-band levels are clamped
into the new bands while keeping EZ < HD < IN < Im < AT.

Sheet entries:
  grrrls    EZ 3, HD 9
  breakover EZ 4, HD 13, IN 15
  beethoven EZ 6, HD 12, IN 16
  rushe     EZ 6, HD 13, IN 17

manifest.json is NOT in checksums (chart bytes unchanged), so checksums stay valid.
"""
import json
import os
import shutil
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BANDS = {"EZ": (1, 7), "HD": (8, 13), "IN": (14, 18),
         "Im": (19, 22), "AT": (23, 27)}
LADDER = ["EZ", "HD", "IN", "Im", "AT"]
TABLE = {
    "grrrls": {"EZ": 3, "HD": 9},
    "breakover": {"EZ": 4, "HD": 13, "IN": 15},
    "beethoven": {"EZ": 6, "HD": 12, "IN": 16},
    "rushe": {"EZ": 6, "HD": 13, "IN": 17},
}


def clamp_into(name, value):
    lo, hi = BANDS[name]
    return max(lo, min(hi, value))


def fix_ladder(levels):
    """Keep strictly increasing EZ<HD<IN<Im<AT inside each band."""
    for i in range(1, len(LADDER)):
        prev, cur = LADDER[i - 1], LADDER[i]
        if levels[cur] <= levels[prev]:
            levels[cur] = clamp_into(cur, levels[prev] + 1)
    return levels


def main():
    for pack in sorted(TABLE.keys()) + ["afterdawn", "demo"]:
        path = os.path.join(ROOT, "packs", pack + ".endmsc")
        with zipfile.ZipFile(path) as z:
            names = z.namelist()
            blobs = {n: z.read(n) for n in names}
        m = json.loads(blobs["manifest.json"])
        explicit = TABLE.get(pack, {})
        changes = []
        levels = {}
        # Sheet songs: change ONLY the bands written on the sheet; every other
        # band stays at its current value ("keep the rest" — user choice).
        # Non-sheet songs (afterdawn/demo): re-layout ALL bands into new bands.
        relayout_all = pack not in TABLE
        for d in m["difficulties"]:
            name = d["name"]
            old = d["level"]
            if name in explicit:
                new = explicit[name]
            elif relayout_all and name in BANDS:
                new = clamp_into(name, old)
            else:
                continue
            levels[name] = new
            if old != new:
                changes.append(f"{name} {old}->{new}")
            d["level"] = new
        if relayout_all:
            fix_ladder(levels)
        for d in m["difficulties"]:
            if d["name"] in levels and d["level"] != levels[d["name"]]:
                changes.append(f"{d['name']} {d['level']}->{levels[d['name']]} (ladder)")
                d["level"] = levels[d["name"]]
        blobs["manifest.json"] = json.dumps(m, ensure_ascii=False).encode("utf-8")
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            for n in names:
                z.writestr(n, blobs[n])
        dot = os.path.join(ROOT, ".endmsc", pack + ".endmsc")
        if os.path.exists(dot):
            shutil.copyfile(path, dot)
        print(f"{pack:12} {', '.join(changes) or 'no change'}")


if __name__ == "__main__":
    main()
