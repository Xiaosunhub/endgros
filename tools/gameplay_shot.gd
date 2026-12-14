extends Node
## Temp tool: start gameplay on GRRRLS Im and screenshot key line-motion
## moments: a snap-90 phase (~17.5 s), the return to flat, and a tilt phase.

func _ready() -> void:
	await get_tree().process_frame
	var songs := SongLibrary.all_songs()
	var pack := {}
	for s in songs:
		if String(s.get("id", "")) == "grrrls":
			pack = s
			break
	if pack.is_empty():
		pack = songs[0] if songs.size() > 0 else {}
	var g := GameplayScreen.new()
	g.setup(pack, "Im")
	add_child(g)
	await get_tree().create_timer(1.0).timeout
	print("DBG chart_notes=", g.chart.notes.size() if g.chart != null else -1,
			" tracks=", g.tracks.size(), " first_note_t=",
			g.chart.notes[0].get("t") if g.chart != null and g.chart.notes.size() > 0 else -1)
	# Im snap windows: 15.7-19.8 s (vertical), tilt ~36-40 s (song_time is ms)
	for shot in [[17500.0, "gp_snap90.png"], [20500.0, "gp_flat.png"], [38500.0, "gp_tilt.png"]]:
		while g.song_time < float(shot[0]):
			await get_tree().process_frame
		var st := g.tracks[0].sample(g.song_time)
		print("DBG shot %s at song_time=%.0f rot=%.1f deg visible_notes_check" % [shot[1], g.song_time, st.rot * 57.29578])
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://tools/_shots/" + String(shot[1]))
	get_tree().quit()
