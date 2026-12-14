# -*- coding: utf-8 -*-
"""Inject the V2 art set (tools/_pack_tmp/art) into every .endmsc pack.

Covers packs/, .endmsc/ backups and the shared user pack library
(%APPDATA%/Godot/app_userdata/Endgros/endgros_packs). Manifest checksums
are recomputed; every other entry passes through untouched.
"""
import glob, hashlib, json, os, shutil, sys, tempfile, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART_DIR = os.path.join(ROOT, "tools", "_pack_tmp", "art")
USER_PACKS = os.path.join(os.environ.get("APPDATA", ""), "Godot",
                          "app_userdata", "Endgros", "endgros_packs")

def repack(pack):
    zin = zipfile.ZipFile(pack)
    entries = {}
    for info in zin.infolist():
        entries[info.filename] = zin.read(info.filename)
    zin.close()

    manifest = json.loads(entries["manifest.json"])
    replaced = []
    for rel in list(entries.keys()):
        if not rel.startswith("art/") or not rel.endswith(".png"):
            continue
        name = os.path.basename(rel)
        src = os.path.join(ART_DIR, name)
        if not os.path.exists(src):
            continue
        entries[rel] = open(src, "rb").read()
        replaced.append(rel)
    if not replaced:
        return False

    manifest["checksums"] = {rel: hashlib.sha256(d).hexdigest()
                             for rel, d in entries.items() if rel != "manifest.json"}
    entries["manifest.json"] = json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8")

    fd, tmp = tempfile.mkstemp(suffix=".endmsc", dir=os.path.dirname(pack))
    os.close(fd)
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for rel, data in entries.items():
            zout.writestr(rel, data)
    shutil.move(tmp, pack)
    print("%-42s %d art files refreshed" % (os.path.relpath(pack, ROOT), len(replaced)))
    return True

def main():
    packs = sorted(glob.glob(os.path.join(ROOT, "packs", "*.endmsc"))) \
          + sorted(glob.glob(os.path.join(ROOT, ".endmsc", "*.endmsc"))) \
          + sorted(glob.glob(os.path.join(USER_PACKS, "*.endmsc")))
    if not packs:
        print("no packs found"); sys.exit(1)
    for p in packs:
        repack(p)
    # verify all
    print("--- verify ---")
    ok = True
    for p in packs:
        z = zipfile.ZipFile(p)
        m = json.loads(z.read("manifest.json"))
        for rel, sha in m["checksums"].items():
            if hashlib.sha256(z.read(rel)).hexdigest() != sha:
                print("BAD", p, rel); ok = False
        if "art/tap.png" in m["checksums"]:
            same = z.read("art/tap.png") == open(os.path.join(ART_DIR, "tap.png"), "rb").read()
            if not same:
                print("STALE ART", p); ok = False
    print("ALL OK" if ok else "FAILURES PRESENT")

if __name__ == "__main__":
    main()
