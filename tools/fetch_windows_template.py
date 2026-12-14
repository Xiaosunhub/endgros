"""Fetch only the Windows export template from the 1.2 GB Godot template archive.

Uses HTTP Range requests against the official Godot CDN, so we download ~120 MB
instead of the full archive. No third-party dependencies.
"""
import io
import os
import struct
import sys
import urllib.request

URL = "https://downloads.godotengine.org/?version=4.7.2&flavor=stable&slug=export_templates.tpz&platform=templates"
DEST = os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "Godot", "export_templates", "4.7.2.stable")
WANTED = {
    "templates/windows_release_x86_64.exe",
    "templates/windows_debug_x86_64.exe",
    "templates/windows_release_x86_64_console.exe",
    "templates/windows_debug_x86_64_console.exe",
}


def fetch_range(start, end):
    req = urllib.request.Request(URL, headers={"Range": "bytes=%d-%d" % (start, end), "User-Agent": "endgros-builder/1.0"})
    with urllib.request.urlopen(req, timeout=90) as r:
        data = r.read()
    if len(data) != end - start + 1:
        raise RuntimeError("short range read: %d of %d" % (len(data), end - start + 1))
    return data


def main():
    os.makedirs(DEST, exist_ok=True)
    req = urllib.request.Request(URL, method="HEAD", headers={"User-Agent": "endgros-builder/1.0"})
    with urllib.request.urlopen(req, timeout=60) as r:
        total = int(r.headers["Content-Length"])
    print("archive size", total)

    tail = fetch_range(total - 262144, total - 1)
    eocd = tail.rfind(b"PK\x05\x06")
    if eocd < 0:
        raise RuntimeError("EOCD not found")
    _, _, _, _, entries, cd_size, cd_offset, _ = struct.unpack_from("<IHHHHIIH", tail, eocd)
    print("entries", entries, "cd offset", cd_offset, "cd size", cd_size)

    cd = fetch_range(cd_offset, cd_offset + cd_size - 1)
    pos = 0
    targets = {}
    for _ in range(entries):
        if cd[pos:pos + 4] != b"PK\x01\x02":
            raise RuntimeError("bad central directory entry at %d" % pos)
        fields = struct.unpack_from("<HHHHHHIIIHHHHHII", cd, pos + 4)
        method, comp_size, uncomp_size = fields[3], fields[7], fields[8]
        name_len, extra_len, comment_len = fields[9], fields[10], fields[11]
        local_offset = fields[15]
        name = cd[pos + 46:pos + 46 + name_len].decode("utf-8", "replace")
        print("entry:", name, comp_size)
        if name in WANTED:
            targets[name] = (local_offset, comp_size, uncomp_size, method)
        pos += 46 + name_len + extra_len + comment_len

    for name, (local_offset, comp_size, uncomp_size, method) in targets.items():
        print("extracting", name, comp_size, "compressed")
        head = fetch_range(local_offset, local_offset + 29)
        if head[:4] != b"PK\x03\x04":
            raise RuntimeError("bad local header")
        _, _, _, _, _, _, _, _, _, name_len, extra_len = struct.unpack_from("<IHHHHHIIIHH", head, 0)
        data_start = local_offset + 30 + name_len + extra_len
        blob = fetch_range(data_start, data_start + comp_size - 1)
        if method == 0:
            payload = blob
        elif method == 8:
            import zlib
            payload = zlib.decompress(blob, -15)
        else:
            raise RuntimeError("unsupported compression %d" % method)
        if len(payload) != uncomp_size:
            raise RuntimeError("size mismatch")
        out = os.path.join(DEST, os.path.basename(name))
        with open(out, "wb") as f:
            f.write(payload)
        print("wrote", out, len(payload))

    missing = WANTED - set(targets)
    if missing:
        print("missing entries:", missing)


if __name__ == "__main__":
    main()
