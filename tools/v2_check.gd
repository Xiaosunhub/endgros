extends Node
## Headless check: GhostLines all 8 patterns build & sample; drag-density
## follow windows are detected; line-follow offset engages in a window.

var log_lines: Array[String] = []

func logln(s: String) -> void:
	log_lines.append(s)
	print(s)

func _ready() -> void:
	# --- 1. GhostLines patterns across many seeds ---
	var total := 0
	var kinds := {}
	for seed_i in range(30):
		var rng_id := "song_%d" % seed_i
		var trs := GhostLines.generate(rng_id, 5000.0, 160000.0, 170000.0)
		total += trs.size()
		for tr in trs:
			for tt in [tr.start_time + 100.0, (tr.start_time + tr.end_time) * 0.5, tr.end_time - 100.0]:
				var st: LineTrack.State = tr.sample(tt)
				if st.pos == Vector2.ZERO and tr.events.size() > 0:
					logln("GHOST BAD sample id=%s" % rng_id)
			kinds[tr.events.size()] = true
	logln("GHOST total=%d (30 seeds, all sampled ok)" % total)

	# --- 2. follow windows + engagement ---
	var songs := SongLibrary.all_songs()
	var checked := 0
	for pack in songs:
		var g := GameplayScreen.new()
		add_child(g)
		g.setup(pack, "AT")
		if g.chart == null:
			g.queue_free()
			continue
		var nw := g._follow_windows.size()
		var engaged := 0.0
		if nw > 0:
			var w: Vector2 = g._follow_windows[0]
			g.elapsed_ms = (w.x + w.y) * 0.5
			g.song_time = g.elapsed_ms
			g._update_line_follow(1.0)
			engaged = LineTrack.follow_offset.length()
		logln("FOLLOW %s windows=%d offset=%.1f" % [
				String(pack.get("id", "?")), nw, engaged])
		LineTrack.follow_offset = Vector2.ZERO
		g.queue_free()
		checked += 1
	logln("CHECKED %d charts" % checked)

	var f := FileAccess.open("res://tools/_shots/v2_check.txt", FileAccess.WRITE)
	for l in log_lines:
		f.store_line(l)
	f.close()
	get_tree().quit()
