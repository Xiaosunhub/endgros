class_name GhostLines
extends RefCounted
## Decorative "fake" judgment lines: purely visual LineTracks that sweep
## through a song's intro / middle / outro. They never carry notes and are
## added only to the LineRenderer's transient list, so gameplay (hits, key
## cells, judge rings) ignores them completely. Deterministic per song id,
## so the same chart always gets the same ghost choreography.

const PEAK_ALPHA := 0.55

## Windows: intro (before the first note), 1-3 sweeps across the song body,
## and a farewell line after the last note.
static func generate(song_id: String, first_note_ms: float,
		last_note_ms: float, end_ms: float) -> Array[LineTrack]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(song_id)
	var out: Array[LineTrack] = []
	# --- intro: a line wakes up before the first note ---
	if first_note_ms > 2400.0:
		var tr := _segment(rng, 150.0, first_note_ms - 100.0, 0)
		if tr != null:
			out.append(tr)
	# --- middle: scatter sweeps across the song body ---
	var span := last_note_ms - first_note_ms
	if span > 30000.0:
		var count := clampi(int(span / 36000.0), 1, 4)
		var lo := first_note_ms + 6000.0
		var hi := last_note_ms - 9000.0
		if hi > lo:
			var slot := (hi - lo) / float(count)
			for k in range(count):
				var t0 := lo + slot * float(k) + rng.randf_range(0.0, slot * 0.4)
				var dur := rng.randf_range(2200.0, 3600.0)
				var tr2 := _segment(rng, t0, minf(t0 + dur, hi), k + 1)
				if tr2 != null:
					out.append(tr2)
	# --- outro: one last line after the final note ---
	if end_ms - last_note_ms > 2600.0:
		var tr3 := _segment(rng, last_note_ms + 300.0, end_ms - 150.0, 98)
		if tr3 != null:
			out.append(tr3)
	return out

## Build one fading-in/out ghost segment between t0 and t1 (song ms).
## Movement pattern is chosen deterministically by the caller's rng stream.
static func _segment(rng: RandomNumberGenerator, t0: float, t1: float,
		idx: int) -> LineTrack:
	var dur := t1 - t0
	if dur < 1200.0:
		return null
	var fade := minf(380.0, dur * 0.22)
	var evs: Array[Dictionary] = []
	var cx := 800.0
	var cy := 648.0
	match rng.randi_range(0, 7):
		0:
			# spin around the center
			var r0 := rng.randf_range(-PI, PI)
			evs = [
				{"t": t0, "x": cx, "y": cy, "rot": r0, "alpha": 0.0},
				{"t": t0 + fade, "x": cx, "y": cy, "rot": r0, "alpha": PEAK_ALPHA},
				{"t": t1 - fade, "x": cx + rng.randf_range(-160.0, 160.0),
					"y": cy + rng.randf_range(-60.0, 60.0),
					"rot": r0 + PI * 1.6, "alpha": PEAK_ALPHA},
				{"t": t1, "x": cx, "y": cy, "rot": r0 + PI * 1.8, "alpha": 0.0},
			]
		1:
			# horizontal sweep across the play field
			var y := rng.randf_range(420.0, 760.0)
			var tilt := rng.randf_range(-0.35, 0.35)
			var wobble := rng.randf_range(-40.0, 40.0)
			var from_left := rng.randf() < 0.5
			var x0 := -250.0 if from_left else 1850.0
			var x1 := 1850.0 if from_left else -250.0
			var steps := 4
			for k in range(steps + 1):
				var f := float(k) / float(steps)
				var a := 0.0 if (k == 0 or k == steps) else PEAK_ALPHA
				evs.append({"t": t0 + dur * f,
					"x": lerpf(x0, x1, f),
					"y": y + sin(f * PI) * wobble,
					"rot": tilt, "alpha": a})
		2:
			# rise / fall along one side of the field
			var x := rng.randf_range(350.0, 1250.0)
			var r := rng.randf_range(-0.5, 0.5)
			var y0 := rng.randf_range(780.0, 860.0)
			var y1 := rng.randf_range(260.0, 420.0)
			var steps2 := 4
			for k in range(steps2 + 1):
				var f2 := float(k) / float(steps2)
				var a2 := 0.0 if (k == 0 or k == steps2) else PEAK_ALPHA
				evs.append({"t": t0 + dur * f2,
					"x": x + sin(f2 * PI) * rng.randf_range(-60.0, 60.0),
					"y": lerpf(y0, y1, f2),
					"rot": r, "alpha": a2})
		3:
			# tilt flip in place
			var y2 := rng.randf_range(520.0, 700.0)
			var r0 := rng.randf_range(-0.4, 0.4)
			evs = [
				{"t": t0, "x": cx, "y": y2, "rot": r0, "alpha": 0.0},
				{"t": t0 + fade, "x": cx, "y": y2, "rot": r0, "alpha": PEAK_ALPHA},
				{"t": t0 + dur * 0.5, "x": cx, "y": y2,
					"rot": r0 + PI * 0.5, "alpha": PEAK_ALPHA},
				{"t": t1 - fade, "x": cx, "y": y2,
					"rot": r0 + PI, "alpha": PEAK_ALPHA},
				{"t": t1, "x": cx, "y": y2, "rot": r0 + PI, "alpha": 0.0},
			]
		4:
			# zigzag sweep: alternating up/down hops across the field
			var y4 := rng.randf_range(480.0, 720.0)
			var amp := rng.randf_range(60.0, 120.0)
			var tilt4 := rng.randf_range(-0.22, 0.22)
			var from_l4 := rng.randf() < 0.5
			var zig := 6
			for k in range(zig + 1):
				var f4 := float(k) / float(zig)
				var a4 := 0.0 if (k == 0 or k == zig) else PEAK_ALPHA
				var xf := lerpf(-220.0, 1820.0, f4) if from_l4 \
						else lerpf(1820.0, -220.0, f4)
				evs.append({"t": t0 + dur * f4, "x": xf,
					"y": y4 + (amp if k % 2 == 0 else -amp),
					"rot": tilt4 + (0.22 if k % 2 == 0 else -0.22), "alpha": a4})
		5:
			# orbit: the line circles around a pivot like a clock hand
			var piv := Vector2(rng.randf_range(520.0, 1080.0),
					rng.randf_range(430.0, 620.0))
			var rad := rng.randf_range(190.0, 330.0)
			var a0 := rng.randf_range(0.0, TAU)
			var dir5 := 1.0 if rng.randf() < 0.5 else -1.0
			var turns := rng.randf_range(0.8, 1.4)
			var steps5 := 10
			for k in range(steps5 + 1):
				var f5 := float(k) / float(steps5)
				var ang := a0 + dir5 * turns * TAU * f5
				var a5 := 0.0 if (k == 0 or k == steps5) else PEAK_ALPHA
				evs.append({"t": t0 + dur * f5,
					"x": piv.x + cos(ang) * rad,
					"y": piv.y + sin(ang) * rad * 0.55,
					"rot": ang + PI * 0.5, "alpha": a5})
		6:
			# fast diagonal slash: quick, bright, exits upward
			var from_l6 := rng.randf() < 0.5
			var x0 := -260.0 if from_l6 else 1860.0
			var x1 := 1860.0 if from_l6 else -260.0
			var r6 := (0.42 if from_l6 else -0.42) + rng.randf_range(-0.14, 0.14)
			var y6 := rng.randf_range(400.0, 560.0)
			evs = [
				{"t": t0, "x": x0, "y": y6 + 210.0, "rot": r6, "alpha": 0.0},
				{"t": t0 + dur * 0.18, "x": lerpf(x0, x1, 0.2),
					"y": y6 + 120.0, "rot": r6, "alpha": PEAK_ALPHA},
				{"t": t0 + dur * 0.55, "x": lerpf(x0, x1, 0.6),
					"y": y6 - 60.0, "rot": r6, "alpha": PEAK_ALPHA},
				{"t": t1, "x": x1, "y": y6 - 270.0, "rot": r6, "alpha": 0.0},
			]
		7:
			# heartbeat pulse: scale + tilt breathe in place
			var c7 := Vector2(rng.randf_range(620.0, 980.0),
					rng.randf_range(490.0, 660.0))
			var r7 := rng.randf_range(-0.45, 0.45)
			var beats := maxi(int(dur / 430.0), 4)
			for k in range(beats + 1):
				var f7 := float(k) / float(beats)
				var pulse := absf(sin(f7 * float(beats) * PI))
				var a7 := 0.0 if (k == 0 or k == beats) else PEAK_ALPHA * (0.45 + 0.55 * pulse)
				evs.append({"t": t0 + dur * f7, "x": c7.x, "y": c7.y,
					"rot": r7 + (pulse - 0.5) * 0.3,
					"sx": 0.92 + 0.18 * pulse, "sy": 0.92 + 0.18 * pulse,
					"alpha": a7})
	return LineTrack.new(evs, 100 + idx, true)
