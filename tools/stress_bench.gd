extends Node
## Stress benchmark for huge charts (Rush E E2/E3: tens of thousands of notes).
## Measures each CPU stage in isolation so we can target the real bottleneck.
## Result: res://tools/_shots/stress_bench.txt

var logf: FileAccess

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/stress_bench.txt", FileAccess.WRITE)
	var N := 30000
	var DUR := 200000.0
	logln("N=%d DUR=%.0fms density=%.1f notes/s" % [N, DUR, float(N) / (DUR / 1000.0)])

	# Build raw note dicts, time-sorted, with heavy chords (clusters of 4).
	var notes: Array[Dictionary] = []
	for i in range(N):
		var t := float(i) / float(N) * DUR
		t = floorf(t / 30.0) * 30.0  # cluster into 30ms buckets -> ~4-note chords
		var ntype := i % 5
		var d := 0.0
		if ntype == EndChart.HOLD:
			d = 450.0
		notes.append({"t": t, "d": d, "type": ntype, "lane": i % 10,
				"x": 400.0 + float(i % 10) * 86.6667, "line": 0, "size": 170.0})
	logln("built %d note dicts" % notes.size())

	# --- JSON roundtrip (ChartLoader path) ---
	var data := {"notes": notes, "meta": {}, "line_events": [], "effects": []}
	var t0 := Time.get_ticks_usec()
	var js := JSON.stringify(data)
	var t1 := Time.get_ticks_usec()
	var parsed: Variant = JSON.parse_string(js)
	var t2 := Time.get_ticks_usec()
	logln("JSON stringify %.1fms  parse %.1fms  bytes=%d" % [
			float(t1 - t0) / 1000.0, float(t2 - t1) / 1000.0, js.length()])

	# --- EndChart.from_dict (sort_custom with lambda) ---
	t0 = Time.get_ticks_usec()
	var chart := EndChart.from_dict(parsed)
	t1 = Time.get_ticks_usec()
	logln("EndChart.from_dict %.1fms" % [float(t1 - t0) / 1000.0])

	# --- duration_ms (full sweep) ---
	t0 = Time.get_ticks_usec()
	var dm := chart.duration_ms()
	t1 = Time.get_ticks_usec()
	logln("duration_ms %.1fms (%.0f)" % [float(t1 - t0) / 1000.0, dm])

	# --- typed array fill (setup path) ---
	t0 = Time.get_ticks_usec()
	var nts := PackedFloat64Array()
	nts.resize(N)
	var nds := PackedFloat32Array()
	nds.resize(N)
	var ntsy := PackedInt32Array()
	ntsy.resize(N)
	for i in range(N):
		var nd: Dictionary = chart.notes[i]
		nts[i] = float(nd.get("t", 0.0))
		nds[i] = float(nd.get("d", 0.0))
		ntsy[i] = int(nd.get("type", 0))
	t1 = Time.get_ticks_usec()
	logln("typed-array fill %.1fms" % [float(t1 - t0) / 1000.0])

	# --- _build_follow_windows (suspected O(n^2)) ---
	var g := GameplayScreen.new()
	g._nts = nts
	g._ntypes = ntsy
	t0 = Time.get_ticks_usec()
	g._build_follow_windows()
	t1 = Time.get_ticks_usec()
	logln("_build_follow_windows %.1fms  windows=%d (ALL DRAG worst case)" % [
			float(t1 - t0) / 1000.0, g._follow_windows.size()])

	# --- _detect_chords (Dictionary grouping) ---
	var nr := NotesRenderer.new()
	nr.chart = chart
	t0 = Time.get_ticks_usec()
	nr._detect_chords()
	t1 = Time.get_ticks_usec()
	var chord_count := 0
	for k in range(nr._chord_flags.size()):
		if nr._chord_flags[k] == 1:
			chord_count += 1
	logln("_detect_chords %.1fms  chord_notes=%d" % [
			float(t1 - t0) / 1000.0, chord_count])

	# --- simulate REAL per-frame draw scan WITH the _draw_start cursor ---
	# Real frame step ~16ms, approach window 1750ms. Cursor advances past
	# expired notes, so per-frame scan is bounded by the visible window.
	t0 = Time.get_ticks_usec()
	var frames := 600  # 10s at 60fps
	var scanned := 0
	var approach := 1750.0
	var draw_start := 0
	var step := 16.0
	for f in range(frames):
		var now := float(f) * step
		while draw_start < N and nts[draw_start] + nds[draw_start] + 250.0 < now:
			draw_start += 1
		var i := draw_start
		while i < N and nts[i] <= now + approach:
			scanned += 1
			i += 1
	t1 = Time.get_ticks_usec()
	logln("draw-scan(cursor) %d frames: %.1fms total, avg %.1fus/frame, scanned %d" % [
			frames, float(t1 - t0) / 1000.0, float(t1 - t0) / float(frames), scanned])

	# --- worst case: one giant HOLD at index 0 (d=180s) pins the cursor ---
	nds[0] = 180000.0
	draw_start = 0
	scanned = 0
	t0 = Time.get_ticks_usec()
	for f in range(frames):
		var now := float(f) * step
		while draw_start < N and nts[draw_start] + nds[draw_start] + 250.0 < now:
			draw_start += 1
		var i := draw_start
		while i < N and nts[i] <= now + approach:
			scanned += 1
			i += 1
	t1 = Time.get_ticks_usec()
	logln("draw-scan(giantHOLD) %d frames: avg %.1fus/frame, scanned %d" % [
			frames, float(t1 - t0) / float(frames), scanned])

	# --- miss scan (real: cursor + borderline band) ---
	var miss_cursor := 0
	scanned = 0
	t0 = Time.get_ticks_usec()
	for f in range(frames):
		var now := float(f) * step
		while miss_cursor < N and now > nts[miss_cursor] + 220.0:
			miss_cursor += 1
		var i := miss_cursor
		while i < N and nts[i] <= now:
			scanned += 1
			i += 1
	t1 = Time.get_ticks_usec()
	logln("miss-scan(cursor) %d frames: avg %.1fus/frame, scanned %d" % [
			frames, float(t1 - t0) / float(frames), scanned])

	logln("DONE")
	get_tree().quit()
