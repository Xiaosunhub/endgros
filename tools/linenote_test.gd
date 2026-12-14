extends Node
## Temp tool: verify line-note spawns a real judgment line that notes ride.

var logf: FileAccess

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/linenote_result.txt", FileAccess.WRITE)
	logln("start")
	await get_tree().process_frame
	var songs := SongLibrary.all_songs()
	var pack := {}
	for s in songs:
		if String(s.get("id", "")) == "grrrls":
			pack = s
			break
	var g := GameplayScreen.new()
	g.setup(pack, "Im")
	add_child(g)
	await get_tree().process_frame

	# find the first LINE_NOTE in the chart
	var ln: Dictionary = {}
	for n in g.chart.notes:
		if int(n.get("type", 0)) == EndChart.LINE_NOTE:
			ln = n
			break
	logln("found line-note: t=%s spawn_line=%s kfs=%d"
			% [str(ln.get("t")), str(ln.get("spawn_line")), str((ln.get("line_kfs", []) as Array).size())])
	if ln.is_empty():
		logln("no line note found!")
		get_tree().quit()
		return
	var new_id := int(ln.get("spawn_line", 0))
	logln("track %d exists before hit: %s" % [new_id, str(g._track_for(new_id).line_id == new_id)])
	# simulate hitting it at exactly its time
	g.song_time = float(ln.get("t", 0.0))
	g._spawn_line_note(ln, 0, Vector2(800, 700))
	var tr := g._track_for(new_id)
	logln("track %d exists after hit: %s (events=%d span %.0f..%.0f ms)"
			% [new_id, str(tr.line_id == new_id), tr.events.size(), tr.start_time, tr.end_time])
	# check a phrase note routes to the new line
	var rode := 0
	for n in g.chart.notes:
		if int(n.get("line", 0)) == new_id:
			rode += 1
	var st := tr.sample(float(ln.get("t", 0.0)) + 3000.0)
	logln("notes riding line %d: %d; line state at +3s: pos=%s rot=%.2f alpha=%.2f"
			% [new_id, rode, str(st.pos), st.rot, st.alpha])
	logln("done")
	get_tree().quit()
