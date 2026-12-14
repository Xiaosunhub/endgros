# -*- coding: utf-8 -*-
"""Generate note textures — V2 "neon glass" style.

Keeps the type color language (azure tap / pink flick / yellow drag /
ice-cyan line note) and every canvas size used by the renderer, but
redraws the surface treatment:

- tap / hold head: white base, deep-azure gradient fill, glossy top band,
  thin inner hairline ring, end parenthesis arcs kept but thinner
- hold body: cyan gradient strip with a bright center sheen column and
  hairline side borders (beat ticks still drawn by the renderer)
- flick: pink capsule with gloss + double chevron (stronger motion cue)
- drag: same long yellow glass capsule as tap, with white diamond +
  chevrons so the "catch" key stays recognizable at a glance
- judgment_line: pure white ~3px core (unchanged Phigros spec)
Pure-Python PNG writer (no Pillow needed).
"""
import os, struct, zlib, math

ART = os.path.join(os.path.dirname(__file__), "_pack_tmp", "art")


def write_png(path, w, h, px):
    def chunk(tag, payload):
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
    stride = w * 4
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(px[y * stride:(y + 1) * stride])
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def _in_capsule(fx, fy, x0, y0, x1, y1, r):
    """Stadium (capsule) shape: rect with fully-rounded short ends."""
    hw = (x1 - x0) / 2.0 - r
    hh = (y1 - y0) / 2.0 - r
    if hh < 0:
        return False
    if hw < 0:
        hw = 0
    dx = max(abs(fx - (x0 + x1) / 2.0) - hw, 0.0)
    dy = max(abs(fy - (y0 + y1) / 2.0) - hh, 0.0)
    return dx * dx + dy * dy <= r * r


def _in_rrect(fx, fy, x0, y0, x1, y1, r):
    return _in_capsule(fx, fy, x0, y0, x1, y1, r)


class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.px = bytearray(w * h * 4)

    def _blend(self, i, r, g, b, a):
        d = self.px
        sa = a / 255.0
        da = d[i + 3] / 255.0
        oa = sa + da * (1 - sa)
        if oa <= 0:
            return
        for c, sc, dc in ((0, r, d[i]), (1, g, d[i + 1]), (2, b, d[i + 2])):
            d[i + c] = int(round((sc * sa + dc * da * (1 - sa)) / oa))
        d[i + 3] = int(round(oa * 255))

    def capsule(self, x0, y0, x1, y1, top_col, bot_col, border=None, border_w=2.0, aa=3, fill_alpha=255.0):
        """Capsule with vertical gradient fill and optional border."""
        r = (y1 - y0) / 2.0
        for yy in range(self.h):
            for xx in range(self.w):
                cov_out = cov_in = 0
                for sy in range(aa):
                    fy = yy + (sy + 0.5) / aa
                    for sx in range(aa):
                        fx = xx + (sx + 0.5) / aa
                        if _in_capsule(fx, fy, x0, y0, x1, y1, r):
                            cov_out += 1
                        if border is None or _in_capsule(fx, fy, x0 + border_w, y0 + border_w, x1 - border_w, y1 - border_w, max(1.0, r - border_w)):
                            cov_in += 1
                if cov_out == 0:
                    continue
                i = (yy * self.w + xx) * 4
                t = min(1.0, max(0.0, (yy - y0) / max(y1 - y0, 1.0)))
                fr = top_col[0] + (bot_col[0] - top_col[0]) * t
                fg = top_col[1] + (bot_col[1] - top_col[1]) * t
                fb = top_col[2] + (bot_col[2] - top_col[2]) * t
                cov_border = cov_out - cov_in
                if cov_border > 0:
                    self._blend(i, border[0], border[1], border[2], (cov_border / (aa * aa)) * border[3])
                self._blend(i, fr, fg, fb, (cov_in / (aa * aa)) * fill_alpha)

    # keep old name for compatibility
    rrect = capsule

    def glow(self, cx, cy, radius, color, spread=8.0, peak=0.4, squash=1.0):
        for y in range(self.h):
            for x in range(self.w):
                dx = x - cx
                dy = (y - cy) * squash
                d = (dx * dx + dy * dy) ** 0.5
                if d <= radius or d > radius + spread:
                    continue
                a = peak * (1.0 - (d - radius) / spread) ** 2 * 255
                self._blend((y * self.w + x) * 4, color[0], color[1], color[2], a)

    def thick_line_stroke(self, ax, ay, bx, by, color, thick, aa=3):
        abx, aby = bx - ax, by - ay
        ab2 = abx * abx + aby * aby
        for yy in range(self.h):
            for xx in range(self.w):
                fx, fy = xx + 0.5, yy + 0.5
                t = 0.0 if ab2 == 0 else max(0.0, min(1.0, ((fx - ax) * abx + (fy - ay) * aby) / ab2))
                px_, py_ = ax + abx * t, ay + aby * t
                d = ((fx - px_) ** 2 + (fy - py_) ** 2) ** 0.5
                if d <= thick:
                    self._blend((yy * self.w + xx) * 4, color[0], color[1], color[2], color[3])

    def arc_stroke(self, cx, cy, radius, a0_deg, a1_deg, color, thick, aa=3):
        """Antialiased circular arc stroke between two angles (degrees)."""
        a0, a1 = math.radians(a0_deg), math.radians(a1_deg)
        for yy in range(self.h):
            for xx in range(self.w):
                fx, fy = xx + 0.5 - cx, yy + 0.5 - cy
                d = (fx * fx + fy * fy) ** 0.5
                if d < radius - thick or d > radius + thick:
                    continue
                ang = math.atan2(fy, fx)
                # normalize into [a0, a0+2pi)
                while ang < a0 - 0.0001:
                    ang += 2 * math.pi
                while ang >= a0 + 2 * math.pi:
                    ang -= 2 * math.pi
                if ang > a1:
                    continue
                edge = min(abs(d - (radius - thick)), abs(d - (radius + thick)))
                a = color[3] * (1.0 if d < radius + thick and d > radius - thick else 0.0)
                a *= min(1.0, edge / aa if edge < aa else 1.0)
                if a > 0:
                    self._blend((yy * self.w + xx) * 4, color[0], color[1], color[2], int(a))


# Colors sampled from real screenshots.
AZURE_TOP = (70, 205, 250)    # top of tap fill
AZURE_BOT = (0, 175, 235)     # bottom of tap fill  (~#0ABDF7 sampled)
PINK_TOP = (255, 145, 175)
PINK_BOT = (252, 84, 132)
LINE_NOTE_TOP = (235, 250, 255)
LINE_NOTE_BOT = (150, 226, 250)
YELLOW_TOP = (255, 226, 110)
YELLOW_BOT = (255, 196, 40)
BORDER = (255, 255, 255, 245)


def _gloss_band(c, x0, y0, x1, y1, inset, band_top, band_h, alpha):
    """White gloss band clipped to the capsule interior."""
    r_out = (y1 - y0) / 2.0
    r_in = max(1.0, r_out - inset)
    for yy in range(c.h):
        fy = yy + 0.5
        if not (y0 + band_top <= fy < y0 + band_top + band_h):
            continue
        for xx in range(c.w):
            fx = xx + 0.5
            if not _in_capsule(fx, fy, x0 + inset, y0 + inset, x1 - inset, y1 - inset, r_in):
                continue
            # soften band bottom edge
            edge = min(1.0, (y0 + band_top + band_h - fy) / max(band_h * 0.4, 1.0))
            c._blend((yy * c.w + xx) * 4, 255, 255, 255, int(alpha * edge))


def tap_bar(top=AZURE_TOP, bot=AZURE_BOT, glow=(120, 210, 250), end_arcs=True):
    """256x64 canvas — V2 neon glass capsule.

    White base -> deep gradient fill inset 8 -> gloss band -> hairline ring,
    end arcs kept but slimmer for a cleaner frame.
    """
    c = Canvas(256, 64)
    c.glow(128, 32, 26, glow, spread=13.0, peak=0.34, squash=2.6)
    # white base
    c.capsule(24, 10, 232, 54, (255, 255, 255), (255, 255, 255), fill_alpha=250.0)
    # gradient fill (leaves an 8px white frame)
    c.capsule(32, 18, 224, 46, top, bot)
    # gloss band across the upper third of the fill
    _gloss_band(c, 24, 10, 232, 54, inset=11, band_top=4, band_h=12, alpha=85)
    # hairline white ring just inside the fill edge
    _hairline_ring(c, 34, 20, 222, 44, 2.0, 120)
    if end_arcs:
        arc = (255, 255, 255, 220)
        c.arc_stroke(30, 32, 27, 115, 245, arc, 2.4)
        c.arc_stroke(226, 32, 27, -65, 65, arc, 2.4)
    return c


def _hairline_ring(c, x0, y0, x1, y1, w, alpha):
    """Thin capsule outline ring blended onto the canvas."""
    r_out = (y1 - y0) / 2.0
    r_in = max(1.0, r_out - w)
    for yy in range(c.h):
        for xx in range(c.w):
            fx, fy = xx + 0.5, yy + 0.5
            out = _in_capsule(fx, fy, x0, y0, x1, y1, r_out)
            inn = _in_capsule(fx, fy, x0 + w, y0 + w, x1 - w, y1 - w, r_in)
            if out and not inn:
                c._blend((yy * c.w + xx) * 4, 255, 255, 255, alpha)


def hold_body():
    """48x256 vertical strip — V2: translucent BLUE body (hold = long blue
    key), bright center sheen column, hairline side borders.
    Far end pale -> head vivid (renderer draws ticks).
    """
    c = Canvas(48, 256)
    for y in range(256):
        t = y / 255.0
        fr = 220 + (140 - 220) * t
        fg = 235 + (222 - 235) * t
        fb = 242 + (244 - 242) * t
        fa = 105 + (205 - 105) * t
        fade = min(1.0, y / 10.0, (256 - y) / 10.0)
        for x in range(48):
            i = (y * 48 + x) * 4
            if x < 4 or x >= 44:
                # slim hairline borders with a soft falloff
                edge_a = 225 if (2 <= x < 4 or 44 <= x < 46) else 255
                c._blend(i, 255, 255, 255, edge_a * fade)
                continue
            # center sheen column (x 18..30) brightens the body
            sheen = 1.0
            if 18 <= x < 30:
                sheen = 1.0 + 0.28 * (1.0 - abs(x - 24.0) / 6.0)
            c._blend(i, min(255, fr * sheen), min(255, fg * sheen),
                     min(255, fb * sheen), fa * fade)
    return c


def main():
    os.makedirs(ART, exist_ok=True)

    # tap / hold head: azure neon-glass capsule (hold = "long blue key",
    # same head styling as tap)
    write_png(os.path.join(ART, "tap.png"), 256, 64, tap_bar().px)
    write_png(os.path.join(ART, "hold.png"), 256, 64, tap_bar().px)
    write_png(os.path.join(ART, "hold_body.png"), 48, 256, hold_body().px)

    # flick: pink glass capsule with a white QUARTER REST (music notation
    # rest sign) — tall zigzag that OVERFLOWS the capsule above and below,
    # matching the real Phigros mark. Bar shifted up (y48..88, center 68)
    # to leave canvas room for the tail below; renderer anchors bar center.
    c = Canvas(256, 96)
    c.glow(128, 68, 26, (255, 150, 180), spread=13.0, peak=0.34, squash=2.6)
    c.capsule(24, 48, 232, 88, (255, 255, 255), (255, 255, 255), fill_alpha=250.0)
    c.capsule(32, 56, 224, 80, PINK_TOP, PINK_BOT)
    _gloss_band(c, 24, 48, 232, 88, inset=11, band_top=4, band_h=10, alpha=85)
    _hairline_ring(c, 34, 58, 222, 78, 2.0, 120)
    zig = (255, 255, 255, 245)
    # quarter-rest zigzag: 4 sharp segments, spanning y24..94 so it pokes
    # out of the capsule top AND bottom like the reference video
    pts = [(110, 22), (150, 38), (106, 62), (148, 78), (104, 94)]
    for k in range(len(pts) - 1):
        c.thick_line_stroke(pts[k][0], pts[k][1], pts[k + 1][0], pts[k + 1][1],
                            (255, 255, 255, 60), 9.0)
    for k in range(len(pts) - 1):
        c.thick_line_stroke(pts[k][0], pts[k][1], pts[k + 1][0], pts[k + 1][1],
                            (255, 255, 255, 130), 6.0)
    for k in range(len(pts) - 1):
        c.thick_line_stroke(pts[k][0], pts[k][1], pts[k + 1][0], pts[k + 1][1], zig, 4.0)
    write_png(os.path.join(ART, "flick.png"), 256, 96, c.px)

    # drag: SAME long capsule silhouette as tap/flick (256x64), yellow glass.
    # A white double-chevron + center diamond keeps the yellow "catch" key
    # instantly distinguishable from the blue tap at a glance.
    c = tap_bar(YELLOW_TOP, YELLOW_BOT, (255, 220, 90))
    # center white diamond (the drag signature, inspired by Phigros drag art)
    for yy in range(64):
        for xx in range(256):
            fx, fy = xx + 0.5, yy + 0.5
            if abs(fx - 128.0) / 13.0 + abs(fy - 32.0) / 9.0 <= 1.0:
                c._blend((yy * 256 + xx) * 4, 255, 255, 255, 255)
            elif abs(fx - 128.0) / 17.0 + abs(fy - 32.0) / 12.0 <= 1.0:
                c._blend((yy * 256 + xx) * 4, 255, 255, 255, 160)
    # two outward chevrons flanking the diamond -> "drag / catch" direction
    for sign in (-1, 1):
        cx = 128 + sign * 36
        c.thick_line_stroke(cx - sign * 8, 24, cx + sign * 4, 32,
                            (255, 255, 255, 225), 3.0)
        c.thick_line_stroke(cx - sign * 8, 40, cx + sign * 4, 32,
                            (255, 255, 255, 225), 3.0)
    write_png(os.path.join(ART, "drag.png"), 256, 64, c.px)

    # line_note (special note that becomes a line): ice-cyan glass capsule
    write_png(os.path.join(ART, "line_note.png"), 256, 64,
              tap_bar(LINE_NOTE_TOP, LINE_NOTE_BOT, (170, 230, 250)).px)

    # judgment line: THIN, PURE WHITE - 1024x24, ~3px core + faint white glow
    c = Canvas(1024, 24)
    core_top, core_bot = 10.5, 13.5
    for y in range(24):
        for x in range(1024):
            if core_top <= y + 0.5 < core_bot:
                a = 255
            else:
                d = min(abs(y + 0.5 - core_top), abs(y + 0.5 - (core_bot - 1))) + 0.5
                a = int(170 * (1.0 / d) ** 1.7)
                if a < 4:
                    continue
            i = (y * 1024 + x) * 4
            c.px[i] = 255
            c.px[i + 1] = 255
            c.px[i + 2] = 255
            c.px[i + 3] = a
    write_png(os.path.join(ART, "judgment_line.png"), 1024, 24, c.px)

    # hit ring: thin white circle + soft glow
    c = Canvas(128, 128)
    cx = cy = 64.0
    r0, r1 = 44.0, 50.0
    for yy in range(128):
        for xx in range(128):
            d = ((xx - cx) ** 2 + (yy - cy) ** 2) ** 0.5
            a = 0.0
            if r0 <= d < r1:
                a = 1.0
            elif r1 <= d < r1 + 10:
                a = 0.35 * (1.0 - (d - r1) / 10.0) ** 2
            elif r0 - 10 < d < r0:
                a = 0.35 * (1.0 - (r0 - d) / 10.0) ** 2
            if a > 0:
                c._blend((yy * 128 + xx) * 4, 255, 255, 255, int(a * 255))
    write_png(os.path.join(ART, "hit.png"), 128, 128, c.px)

    print("art generated in", ART)


if __name__ == "__main__":
    main()
