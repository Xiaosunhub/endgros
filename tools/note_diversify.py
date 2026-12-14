# -*- coding: utf-8 -*-
"""Convert a share of TAP notes into FLICK / DRAG / HOLD so charts mix note
types instead of being walls of taps. Shared by all pack builders.

Rules:
- Walk taps in time order (notes must be sorted by t).
- Every flick_mod-th tap -> FLICK, unless it sits inside a fast run
  (prev gap < min_flick_gap). Chord partners (prev gap == 0) are fine:
  swipe one note while tapping the other.
- Every drag_mod-th tap -> DRAG (drags are cheap, allowed anywhere).
- Every hold_mod-th tap with room before the next note -> HOLD lasting
  ~55% of that gap. hold_min_factor scales the required room (in beats).
- Bouncy taps stay taps (bounce is a tap flavor).
"""


def diversify(notes, flick_mod=8, drag_mod=4, hold_mod=10, period=0.5,
              min_flick_gap=0.12, hold_min_factor=1.4):
    taps = 0
    prev_t = -999.0
    for i, note in enumerate(notes):
        if note.get("type", 0) != 0:
            continue
        if float(note.get("bounce", 0.0)) > 0.0:
            continue
        taps += 1
        gap_prev = note["t"] / 1000.0 - prev_t
        gap_next = 999.0
        if i + 1 < len(notes):
            gap_next = notes[i + 1]["t"] / 1000.0 - note["t"] / 1000.0
        in_chord = gap_prev <= 0.001
        if taps % hold_mod == 0 and gap_next >= period * hold_min_factor:
            note["type"] = 1
            note["d"] = round(gap_next * 0.55 * 1000.0, 1)
        elif taps % flick_mod == 0 and (in_chord or gap_prev >= min_flick_gap):
            note["type"] = 2
        elif taps % drag_mod == 0:
            note["type"] = 3
        prev_t = note["t"]
    return notes


def type_counts(notes):
    c = {}
    for n in notes:
        t = int(n.get("type", 0))
        c[t] = c.get(t, 0) + 1
    return c
