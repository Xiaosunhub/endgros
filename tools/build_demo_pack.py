"""Build a self-contained demo .endmsc pack with original audio and placeholder art.

No third-party dependencies. Replace the generated art/*.png files with your own
drawings and rebuild; the game reads them from the pack's manifest.
"""
import hashlib
import json
import math
import os
import struct
import wave
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "packs", "demo.endmsc")
SR = 32000
DURATION = 34.0
BPM = 150.0
BEAT = 60.0 / BPM


def make_audio(path):
    n = int(SR * DURATION)
    frames = bytearray()
    scale = [0, 3, 5, 7, 10, 12, 15, 17]
    rng_state = 12345

    def noise():
        nonlocal rng_state
        rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
        return (rng_state / 0x7FFFFFFF) * 2.0 - 1.0

    for i in range(n):
        t = i / SR
        beat_pos = t / BEAT
        beat_idx = int(beat_pos)
        in_beat = (beat_pos - beat_idx) * BEAT
        kick = math.exp(-in_beat * 16.0) * math.sin(2.0 * math.pi * (45.0 + 75.0 * math.exp(-in_beat * 22.0)) * t)
        hat_pos = t % (BEAT / 2.0)
        hat = noise() * math.exp(-hat_pos * 90.0) * 0.18
        bass_note = scale[beat_idx % len(scale)]
        bass_freq = 110.0 * (2.0 ** (bass_note / 12.0))
        bass = math.sin(2.0 * math.pi * bass_freq * t) * 0.16 * (0.5 + 0.5 * math.exp(-in_beat * 4.0))
        arp_pos = (t % (BEAT / 4.0)) / (BEAT / 4.0)
        arp_note = scale[(beat_idx * 3 + int(arp_pos * 4)) % len(scale)]
        arp_freq = 440.0 * (2.0 ** (arp_note / 12.0))
        arp = math.sin(2.0 * math.pi * arp_freq * t) * math.exp(-arp_pos * 3.0) * 0.10
        pad = math.sin(2.0 * math.pi * 220.0 * t) * 0.035
        fade = min(1.0, t / 0.4, (DURATION - t) / 0.8)
        value = max(-1.0, min(1.0, (kick * 0.42 + hat + bass + arp + pad) * max(0.0, fade)))
        frames.extend(struct.pack("<h", int(value * 26000)))

    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(bytes(frames))


def write_png(path, width, height, pixel_fn):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows.extend(pixel_fn(x / width, y / height, width, height))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def rgba(r, g, b, a):
    return bytes((max(0, min(255, int(r))), max(0, min(255, int(g))), max(0, min(255, int(b))), max(0, min(255, int(a)))))


def make_art(folder):
    os.makedirs(folder, exist_ok=True)

    def circle(color, bg_alpha=0):
        def fn(u, v, w, h):
            dx, dy = u - 0.5, v - 0.5
            d = math.sqrt(dx * dx + dy * dy)
            if d < 0.38:
                return rgba(*color, 255)
            if d < 0.46:
                return rgba(255, 255, 255, 220)
            return rgba(0, 0, 0, bg_alpha)
        return fn

    write_png(os.path.join(folder, "tap.png"), 128, 128, circle((90, 230, 255)))
    write_png(os.path.join(folder, "hold.png"), 96, 160, lambda u, v, w, h: rgba(150, 200, 255, 235) if 0.12 < u < 0.88 else rgba(255, 255, 255, 90))

    def triangle(u, v, w, h):
        if v < 0.15 or v > 0.9:
            return rgba(0, 0, 0, 0)
        half = (v - 0.15) * 0.62
        if abs(u - 0.5) < half:
            return rgba(255, 140, 220, 255)
        return rgba(0, 0, 0, 0)
    write_png(os.path.join(folder, "flick.png"), 128, 128, triangle)

    def diamond(u, v, w, h):
        d = abs(u - 0.5) + abs(v - 0.5)
        if d < 0.42:
            return rgba(255, 210, 120, 255)
        if d < 0.5:
            return rgba(255, 255, 255, 200)
        return rgba(0, 0, 0, 0)
    write_png(os.path.join(folder, "drag.png"), 128, 128, diamond)

    def hexagon(u, v, w, h):
        dx, dy = abs(u - 0.5), abs(v - 0.5)
        if dy < 0.42 and dx * 0.86 + dy * 0.5 < 0.42:
            return rgba(255, 240, 90, 255)
        return rgba(0, 0, 0, 0)
    write_png(os.path.join(folder, "line_note.png"), 128, 128, hexagon)

    def line(u, v, w, h):
        edge = min(1.0, v / 0.18, (1.0 - v) / 0.18)
        wave = 0.5 + 0.5 * math.sin(u * 14.0)
        r = int(90 + 165 * wave)
        g = int(230 - 60 * wave)
        b = int(255 - 40 * wave)
        return rgba(r, g, b, int(255 * edge))
    write_png(os.path.join(folder, "judgment_line.png"), 1024, 64, line)

    def hit(u, v, w, h):
        d = math.sqrt((u - 0.5) ** 2 + (v - 0.5) ** 2)
        if 0.36 < d < 0.44:
            return rgba(255, 255, 255, 230)
        return rgba(0, 0, 0, 0)
    write_png(os.path.join(folder, "hit.png"), 128, 128, hit)


def make_chart():
    notes = []
    line_events = []
    effects = []
    note_id = 0

    for b in range(6, 82):
        t = b * BEAT * 1000.0
        phase = b % 8
        lanes = [0, 2, 1, 3, 2, 0, 3, 1][phase]
        notes.append({"id": note_id, "t": round(t, 1), "lane": lanes, "type": 0,
                      "x": 400 + lanes * 260, "y": 700, "line": 0, "size": 170})
        note_id += 1
        if phase % 2 == 0:
            other = (lanes + 2) % 4
            notes.append({"id": note_id, "t": round(t, 1), "lane": other, "type": 0,
                          "x": 400 + other * 260, "y": 700, "line": 0, "size": 170})
            note_id += 1
        if phase == 3:
            notes.append({"id": note_id, "t": round(t + BEAT * 0.5 * 1000, 1), "lane": 1,
                          "type": 1, "d": BEAT * 1.5 * 1000, "x": 660, "y": 700, "line": 0, "size": 170})
            note_id += 1
        if phase == 5:
            notes.append({"id": note_id, "t": round(t + BEAT * 0.5 * 1000, 1), "lane": 3,
                          "type": 2, "x": 1180, "y": 700, "line": 0, "size": 170})
            note_id += 1
        if phase == 6:
            notes.append({"id": note_id, "t": round(t + BEAT * 0.5 * 1000, 1), "lane": 2,
                          "type": 3, "x": 920, "y": 700, "line": 0, "size": 170})
            note_id += 1
        if phase == 7 and b % 16 == 15:
            notes.append({"id": note_id, "t": round(t, 1), "lane": 1, "type": 4,
                          "x": 660, "y": 430, "line": 0, "size": 170,
                          "line_rot": math.radians(90)})
            note_id += 1

    angles = [0, 22, -18, 34, -28, 12, -40, 0]
    for i, b in enumerate(range(0, 84, 4)):
        t = b * BEAT * 1000.0
        ang = math.radians(angles[i % len(angles)])
        x = 800 + 140 * math.sin(i * 0.9)
        y = 690 + 70 * math.cos(i * 0.7)
        line_events.append({"t": round(t, 1), "x": round(x, 1), "y": round(y, 1),
                            "rot": round(ang, 4), "sx": 1.0, "sy": 1.0, "alpha": 1.0,
                            "ease": "smooth", "line": 0})
        if i % 4 == 0:
            effects.append({"t": round(t, 1), "type": "flash", "amount": 0.12})

    return {
        "meta": {"title": "NEON OVERDRIVE", "artist": "ENDGROS SYSTEM", "bpm": BPM, "level": 13},
        "notes": notes,
        "line_events": line_events,
        "effects": effects,
    }


def main():
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    tmp = os.path.join(ROOT, "tools", "_pack_tmp")
    os.makedirs(tmp, exist_ok=True)
    art_dir = os.path.join(tmp, "art")
    chart_dir = os.path.join(tmp, "charts")
    os.makedirs(chart_dir, exist_ok=True)

    make_audio(os.path.join(tmp, "audio.wav"))
    # NOTE: art is NOT generated here anymore. Edit the PNGs in
    # tools/_pack_tmp/art/ (e.g. via tools/gen_art.py) and they are packed
    # as-is, so custom drawings like the user's tap.png are preserved.
    with open(os.path.join(chart_dir, "at.json"), "w", encoding="utf-8") as f:
        json.dump(make_chart(), f, separators=(",", ":"))

    art_slots = {
        "tap": "art/tap.png", "hold": "art/hold.png", "hold_body": "art/hold_body.png",
        "flick": "art/flick.png", "drag": "art/drag.png", "line_note": "art/line_note.png",
        "judgment_line": "art/judgment_line.png", "hit": "art/hit.png",
    }
    manifest = {
        "format": "endmsc",
        "version": 1,
        "id": "neon_overdrive",
        "title": "NEON OVERDRIVE",
        "artist": "ENDGROS SYSTEM",
        "bpm": BPM,
        "audio": "audio.wav",
        "preview": 0,
        "art": art_slots,
        "difficulties": [{"name": "AT", "level": 13, "file": "charts/at.json"}],
    }

    files = {}
    for rel in ["audio.wav"] + [v for v in art_slots.values()] + ["charts/at.json"]:
        with open(os.path.join(tmp, rel.replace("/", os.sep)), "rb") as f:
            files[rel] = f.read()
    manifest["checksums"] = {rel: hashlib.sha256(data).hexdigest() for rel, data in files.items()}

    with zipfile_open(OUT) as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2))
        for rel, data in files.items():
            z.writestr(rel, data)

    print("built", OUT, os.path.getsize(OUT), "bytes", "notes:", len(make_chart()["notes"]))


class zipfile_open:
    def __init__(self, path):
        import zipfile
        self.z = zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED)

    def __enter__(self):
        return self.z

    def __exit__(self, *args):
        self.z.close()


if __name__ == "__main__":
    main()
