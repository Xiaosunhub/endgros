# -*- coding: utf-8 -*-
"""Chunk-upload all .endmsc packs to GitHub via the contents API.

Splits each pack into 950 KB chunks (the largest size verified stable on
throttled networks), uploads every chunk as its own file, then writes a
library.json that lists song metadata + chunk file names.

Usage: python upload_chunks.py
"""
import base64
import glob
import json
import os
import sys
import urllib.error
import urllib.request

def _load_token() -> str:
    """Read the GitHub token from a local, git-ignored file or env var.

    Never hard-code credentials in a public repository. Create tools/.gh_token
    locally (one line) or set the GH_TOKEN environment variable.
    """
    env = os.environ.get("GH_TOKEN", "").strip()
    if env:
        return env
    token_file = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".gh_token")
    if os.path.exists(token_file):
        with open(token_file, encoding="utf-8") as fh:
            return fh.read().strip()
    sys.exit("GitHub token missing: set GH_TOKEN or create tools/.gh_token")


TOKEN = _load_token()
REPO = "Xiaosunhub/endgros-songs"
API = "https://api.github.com"
SRC = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".endmsc")
CHUNK = 950 * 1024

HDR = {
    "Authorization": "token " + TOKEN,
    "Accept": "application/vnd.github+json",
    "Content-Type": "application/json",
    "User-Agent": "endgros-uploader",
}


def api(method, path, body=None, attempts=5):
    """GitHub API call with retry for throttled / flaky connections."""
    import time
    data = json.dumps(body).encode() if body else None
    last = None
    for n in range(1, attempts + 1):
        req = urllib.request.Request(API + path, data=data, headers=HDR, method=method)
        try:
            with urllib.request.urlopen(req, timeout=600) as r:
                return json.loads(r.read().decode())
        except urllib.error.HTTPError as e:
            detail = e.read().decode(errors="replace")
            last = e
            if e.code < 500 and e.code != 429:
                print("HTTP %d on %s %s -> %s" % (e.code, method, path, detail[:400]), flush=True)
                raise
            print("HTTP %d on %s %s (try %d/%d), retrying" % (
                e.code, method, path, n, attempts), flush=True)
        except Exception as e:  # URLError / IncompleteRead / TLS resets
            last = e
            print("net error on %s %s: %s (try %d/%d)" % (
                method, path, e, n, attempts), flush=True)
        if n < attempts:
            import random
            time.sleep(min(20, 2 ** n) + random.random())
    raise last


TREE_SHAS = {}


def load_tree():
    """Fetch every blob sha once via the trees API.

    A direct Contents API GET on a 950 KB chunk returns >1 MB of base64 JSON
    and gets truncated on throttled networks (IncompleteRead), which used to
    silently leave sha=None and make PUT fail with 422.
    """
    info = api("GET", "/repos/%s/git/trees/main?recursive=1" % REPO)
    for item in info.get("tree", []):
        if item.get("type") == "blob":
            TREE_SHAS[item["path"]] = item["sha"]
    print("tree loaded: %d files" % len(TREE_SHAS), flush=True)


def put_file(name, data, message):
    content = base64.b64encode(data).decode()
    body = {"message": message, "content": content, "branch": "main"}
    if name in TREE_SHAS:
        body["sha"] = TREE_SHAS[name]
    result = api("PUT", "/repos/%s/contents/%s" % (REPO, name), body)
    try:
        TREE_SHAS[name] = result["content"]["sha"]
    except Exception:
        pass


def main():
    load_tree()
    songs = []
    for pack in sorted(glob.glob(os.path.join(SRC, "*.endmsc"))):
        data = open(pack, "rb").read()
        zname = os.path.basename(pack)
        import zipfile
        m = json.loads(zipfile.ZipFile(pack).read("manifest.json"))
        sid = m.get("id") or zname.replace(".endmsc", "")
        total = len(data)
        n_chunks = (total + CHUNK - 1) // CHUNK
        chunks = []
        for i in range(n_chunks):
            cname = "%s.part%03d" % (sid, i + 1)
            piece = data[i * CHUNK:(i + 1) * CHUNK]
            put_file(cname, piece, "%s chunk %d/%d (%.0f KB)" % (sid, i + 1, n_chunks, len(piece) / 1024.0))
            chunks.append(cname)
            print("  chunk", cname, "%.0f KB" % (len(piece) / 1024.0), flush=True)
        songs.append({
            "id": sid,
            "title": m.get("title", sid),
            "artist": m.get("artist", "Unknown"),
            "bpm": m.get("bpm", 0),
            "preview": m.get("preview", 0),
            "endmsc": zname,
            "chunks": chunks,
            "size": total,
            "sha256": __import__("hashlib").sha256(data).hexdigest(),
            "url": "https://raw.githubusercontent.com/%s/main/%s" % (REPO, zname),
        })
        print("packed", zname, "->", n_chunks, "chunks", flush=True)

    lib = {"version": 2, "chunk_size": CHUNK, "songs": songs}
    put_file("library.json", json.dumps(lib, ensure_ascii=False, indent=2).encode(),
             "library.json v2 (chunked, %d songs)" % len(songs))
    print("library.json uploaded with", len(songs), "songs")
    print("ALL DONE")


if __name__ == "__main__":
    main()
