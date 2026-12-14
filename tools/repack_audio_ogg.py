# -*- coding: utf-8 -*-
"""Convert a pack's audio.wav to audio.ogg in place (smaller downloads/exe).

Unzips the .endmsc, encodes the wav with ffmpeg (-q 6), updates the manifest
(audio path + checksums), and rewrites the zip. Syncs the .endmsc/ backup copy
if it exists.

Usage: python repack_audio_ogg.py packs/grrrls.endmsc
"""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile

def main():
    pack = sys.argv[1]
    tmp = pack + ".ogg_tmp"
    if os.path.exists(tmp):
        shutil.rmtree(tmp)
    os.makedirs(tmp)
    with zipfile.ZipFile(pack) as z:
        names = z.namelist()
        z.extractall(tmp)

    manifest = json.load(open(os.path.join(tmp, "manifest.json"), encoding="utf-8"))
    old_audio = manifest["audio"]
    if old_audio.endswith(".ogg"):
        print("already ogg:", pack)
        shutil.rmtree(tmp)
        return

    wav_path = os.path.join(tmp, old_audio)
    ogg_name = "audio.ogg"
    ogg_path = os.path.join(tmp, ogg_name)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", wav_path,
                    "-c:a", "libvorbis", "-q:a", "6", ogg_path], check=True)

    # Re-read every file to rebuild checksums (charts/art untouched on disk).
    files = {}
    for root, _, fns in os.walk(tmp):
        for fn in fns:
            rel = os.path.relpath(os.path.join(root, fn), tmp).replace(os.sep, "/")
            if fn.endswith(".ogg_tmp") or rel.startswith(".ogg_tmp"):
                continue
            with open(os.path.join(root, fn), "rb") as f:
                files[rel] = f.read()

    manifest["audio"] = ogg_name
    del files[old_audio]
    os.remove(wav_path)
    files.pop("manifest.json", None)  # written separately below
    manifest["checksums"] = {rel: hashlib.sha256(d).hexdigest()
                             for rel, d in files.items()}

    with zipfile.ZipFile(pack, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2))
        for rel, data in files.items():
            z.writestr(rel, data)

    # keep the .endmsc/ backup copy in sync
    backup_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".endmsc")
    backup = os.path.join(backup_dir, os.path.basename(pack))
    if os.path.exists(backup) and os.path.abspath(backup) != os.path.abspath(pack):
        shutil.copyfile(pack, backup)

    old_size = len(files.get(old_audio, b""))
    print("converted", pack, "audio %.1f MB -> pack %.1f MB" % (
        old_size / 1048576.0, os.path.getsize(pack) / 1048576.0))
    shutil.rmtree(tmp)

if __name__ == "__main__":
    main()
