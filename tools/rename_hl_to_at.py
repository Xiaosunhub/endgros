# -*- coding: utf-8 -*-
"""One-shot migration: rename the top difficulty HL -> AT in every pack.

Keeps chart contents byte-identical; only the zip entry name, the manifest
difficulty record and the checksums are updated. Safe to re-run.
"""
import glob, hashlib, json, os, shutil, sys, tempfile, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
USER_PACKS = os.path.join(os.environ.get("APPDATA", ""), "Godot",
                          "app_userdata", "Endgros", "endgros_packs")


def migrate(pack):
    zin = zipfile.ZipFile(pack)
    entries = {}
    for info in zin.infolist():
        entries[info.filename] = zin.read(info.filename)
    zin.close()

    if "charts/HL.json" not in entries:
        return False

    manifest = json.loads(entries["manifest.json"])
    for d in manifest.get("difficulties", []):
        if str(d.get("name", "")) == "HL":
            d["name"] = "AT"
        if str(d.get("file", "")) == "charts/HL.json":
            d["file"] = "charts/AT.json"

    checksums = manifest.get("checksums", {})
    if "charts/HL.json" in checksums:
        checksums["charts/AT.json"] = checksums.pop("charts/HL.json")

    entries["charts/AT.json"] = entries.pop("charts/HL.json")
    manifest["checksums"] = {
        rel: hashlib.sha256(data).hexdigest()
        for rel, data in entries.items() if rel != "manifest.json"
    }
    entries["manifest.json"] = json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8")

    fd, tmp = tempfile.mkstemp(suffix=".endmsc", dir=os.path.dirname(pack))
    os.close(fd)
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for rel, data in entries.items():
            zout.writestr(rel, data)
    shutil.move(tmp, pack)
    return True


def main():
    packs = sorted(glob.glob(os.path.join(ROOT, "packs", "*.endmsc"))) \
          + sorted(glob.glob(os.path.join(ROOT, ".endmsc", "*.endmsc"))) \
          + sorted(glob.glob(os.path.join(USER_PACKS, "*.endmsc")))
    if not packs:
        print("no packs found"); sys.exit(1)

    migrated = []
    for p in packs:
        if migrate(p):
            migrated.append(p)
            print("%-42s HL -> AT" % os.path.relpath(p, ROOT))

    print("--- verify ---")
    ok = True
    for p in packs:
        z = zipfile.ZipFile(p)
        m = json.loads(z.read("manifest.json"))
        names = [str(d.get("name", "")) for d in m.get("difficulties", [])]
        if "HL" in names or "charts/HL.json" in m.get("checksums", {}):
            print("STALE NAME", p); ok = False
        for rel, sha in m["checksums"].items():
            if hashlib.sha256(z.read(rel)).hexdigest() != sha:
                print("BAD", p, rel); ok = False
        z.close()
    print("ALL OK (%d packs migrated)" % len(migrated) if ok else "FAILURES PRESENT")
    if not ok:
        sys.exit(1)


if __name__ == "__main__":
    main()
