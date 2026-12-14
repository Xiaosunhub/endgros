extends Node
## Temp tool: start gameplay on GRRRLS AT, hold two keyboard cells down and
## screenshot the key-cell overlay (labels, 5px higatight) plus the new
## yellow hold / red flick textures.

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
	g.setup(pack, "AT")
	add_child(g)
	# wait until the first notes are on screen (first note ~5245ms)
	while g.song_time < 4800.0:
		await get_tree().process_frame
	# find which cells the upcoming notes live in and hold those keys
	var st := g.tracks[0].sample(g.song_time)
	var cells := {}
	for i in range(g.chart.notes.size()):
		var n: Dictionary = g.chart.notes[i]
		if float(n.get("t", 0.0)) < g.song_time + 1400.0 \
				and float(n.get("t", 0.0)) > g.song_time:
			cells[g.key_cells.cell_for_point(g._note_pos(n), st)] = true
	print("DBG pressing cells: ", cells.keys())
	for c in cells.keys():
		g.key_cells.set_pressed(int(c), true)
	await get_tree().create_timer(0.45).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/at_cells.png")
	# release, keep playing into a denser moment for texture coverage
	for c in cells.keys():
		g.key_cells.set_pressed(int(c), false)
	while g.song_time < 6900.0:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/at_textures.png")
	get_tree().quit()
