extends Node
## Temp tool: screenshot a decorative ghost (fake) judgment line in real
## gameplay. Waits until song_time reaches the middle of the first ghost
## window (intro), captures, then also tries a middle-of-song window.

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
	# Recompute the same deterministic ghost windows the gameplay screen got.
	var ghosts := GhostLines.generate("grrrls", g._nts[0],
			g._nts[g._nts.size() - 1], g.end_ms)
	var wins: Array[float] = []
	for tr in ghosts:
		var mids: Array[float] = []
		for e in tr.events:
			mids.append(float(e.get("t", 0.0)))
		if not mids.is_empty():
			wins.append(mids[mids.size() / 2])
	print("DBG ghost windows mid: ", wins)
	if wins.is_empty():
		get_tree().quit()
		return
	# shot 1: intro ghost
	var t1 := wins[0]
	while g.song_time < t1:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/ghost_intro.png")
	# shot 2: a mid-song ghost (if any)
	if wins.size() > 1:
		var t2 := wins[1]
		while g.song_time < t2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://tools/_shots/ghost_mid.png")
	g.audio.stop()
	get_tree().quit()
