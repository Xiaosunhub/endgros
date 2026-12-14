#!/usr/bin/env python3
"""Push the local git HEAD to GitHub entirely through api.github.com.

Used because this machine can only reach api.github.com (github.com HTTPS is
blocked), so a normal `git push` over the git transport fails with 502.

Strategy: upload every tracked file as a blob, build one tree, one commit,
then create the main ref. Fully idempotent: if the ref exists, we create a new
commit on top of it instead.
"""
import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOKEN = os.environ.get("GH_TOKEN", "").strip()
if not TOKEN:
    token_file = os.path.join(ROOT, "tools", ".gh_token")
    if os.path.exists(token_file):
        with open(token_file, encoding="utf-8") as fh:
            TOKEN = fh.read().strip()
if not TOKEN:
    sys.exit("no token found: set GH_TOKEN or create tools/.gh_token")

OWNER, REPO = "Xiaosunhub", "endgros"
API = "https://api.github.com"
HDRS = {
    # Classic tokens (ghp_...) need the `token` scheme, not `Bearer`.
    "Authorization": f"token {TOKEN}",
    "Accept": "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": "endgros-api-push",
}


class ApiError(RuntimeError):
    def __init__(self, message, code):
        super().__init__(message)
        self.code = code


def api(method, path, payload=None, retries=4):
    url = API + path
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    for attempt in range(retries):
        req = urllib.request.Request(url, data=data, headers=HDRS, method=method)
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                body = resp.read().decode("utf-8")
                return json.loads(body) if body.strip() else {}
        except urllib.error.HTTPError as e:
            detail = e.read().decode("utf-8", "replace")[:400]
            # The local proxy sometimes returns an HTML 400 under load.
            # Retry those; a real GitHub API 400 is JSON and must fail fast.
            proxy_400 = e.code == 400 and detail.lstrip().startswith("<")
            if (e.code in (500, 502, 503, 429) or proxy_400) and attempt < retries - 1:
                time.sleep(2 * (attempt + 1))
                continue
            raise ApiError(f"{method} {path} -> HTTP {e.code}: {detail}", e.code)
        except Exception as e:
            if attempt < retries - 1:
                time.sleep(2 * (attempt + 1))
                continue
            raise


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def ensure_nonempty():
    """A brand-new GitHub repo rejects git/blob API calls until it has a
    commit. Seed a README via the contents API so the git database works."""
    try:
        api("GET", f"/repos/{OWNER}/{REPO}/contents/README.md")
        return  # already has content
    except ApiError as e:
        # Only a genuine 404 means "empty repo". Never swallow rate-limit /
        # auth errors here — doing so would create a bogus README commit that
        # hijacks main and hides the real source commit.
        if e.code != 404:
            raise
    readme = (
        "# Endgros\n\n"
        "Godot 4.7.2 rhythm game — full source, song charts and built-in chart editor.\n\n"
        "See `tips.txt` for controls. Open `project.godot` with Godot 4.7.2 to run.\n"
    )
    api("PUT", f"/repos/{OWNER}/{REPO}/contents/README.md", {
        "message": "Initialize repository",
        "content": base64.b64encode(readme.encode("utf-8")).decode("ascii"),
    })
    print("seeded initial README via contents API")


def main():
    ensure_nonempty()

    # All files tracked in the local commit, with their modes.
    ls = git("ls-tree", "-r", "HEAD").decode("utf-8").splitlines()
    entries = []
    for line in ls:
        meta, path = line.split("\t", 1)
        mode, _type, _sha = meta.split()
        entries.append((mode, path))
    print(f"tracked files: {len(entries)}")

    # Existing ref on the remote (empty repo -> none).
    parent = None
    try:
        ref = api("GET", f"/repos/{OWNER}/{REPO}/git/ref/heads/main")
        parent = ref["object"]["sha"]
        print(f"existing main ref: {parent[:10]}")
    except RuntimeError:
        print("no existing main ref; creating new one")

    from concurrent.futures import ThreadPoolExecutor, as_completed

    def upload_one(item):
        mode, path = item
        raw = git("show", f"HEAD:{path}")
        b64 = base64.b64encode(raw).decode("ascii")
        blob = api("POST", f"/repos/{OWNER}/{REPO}/git/blobs",
                   {"content": b64, "encoding": "base64"})
        return {"path": path, "mode": mode, "type": "blob", "sha": blob["sha"]}

    tree_items = []
    done = 0
    with ThreadPoolExecutor(max_workers=2) as pool:
        futures = [pool.submit(upload_one, e) for e in entries]
        for fut in as_completed(futures):
            tree_items.append(fut.result())
            done += 1
            if done % 25 == 0 or done == len(entries):
                print(f"  uploaded {done}/{len(entries)} blobs", flush=True)

    tree = api("POST", f"/repos/{OWNER}/{REPO}/git/trees",
               {"tree": tree_items})
    print(f"tree created: {tree['sha'][:10]}")

    commit_payload = {
        "message": os.environ.get("COMMIT_MSG",
            "Endgros v3.0 ECLIPSE - full source, charts and chart builder"),
        "tree": tree["sha"],
    }
    if parent:
        commit_payload["parents"] = [parent]
    commit = api("POST", f"/repos/{OWNER}/{REPO}/git/commits", commit_payload)
    print(f"commit created: {commit['sha'][:10]}")

    if parent:
        api("PATCH", f"/repos/{OWNER}/{REPO}/git/refs/heads/main",
            {"sha": commit["sha"], "force": False})
        print("main ref updated")
    else:
        api("POST", f"/repos/{OWNER}/{REPO}/git/refs",
            {"ref": "refs/heads/main", "sha": commit["sha"]})
        print("main ref created")

    print(f"DONE -> https://github.com/{OWNER}/{REPO}")


if __name__ == "__main__":
    main()
