extends Node
## Visual check: enter a drag-dense window, let the line chase the pointer
## (pinned to a corner), screenshot the shifted line + riding notes.

func _ready() -> void:
	await get_tree().process_frame
	var songs := SongLibrary.all_songs()
	var pack := {}
	for s in songs:
		if String(s.get("id", "")) == "breakover":
			pack = s
			break
	if pack.is_empty():
		pack = songs[0]
	var g := GameplayScreen.new()
	g.setup(pack, "AT")
	add_child(g)
	await get_tree().process_frame
	if g.audio != null:
		g.audio.stop()
	if g._follow_windows.is_empty():
		var f := FileAccess.open("res://tools/_shots/follow_result.txt", FileAccess.WRITE)
		f.store_line("no follow windows for %s" % String(pack.get("id", "?")))
		f.close()
		get_tree().quit()
		return
	var w: Vector2 = g._follow_windows[0]
	# Park the virtual pointer away from the default line center.
	Input.warp_mouse(Vector2(500, 200))
	g.elapsed_ms = w.x + 400.0
	g.song_time = g.elapsed_ms
	# Let the offset lerp converge (same call gameplay makes each frame).
	for k in range(30):
		g.song_time = g.elapsed_ms + float(k) * 16.0
		g._update_line_follow(0.05)
		await get_tree().process_frame
	g.elapsed_ms = w.x + 900.0
	g.song_time = g.elapsed_ms
	g.notes_renderer.set_time(g.song_time)
	g.line_renderer.set_time(g.song_time)
	g.judge_zones.set_time(g.song_time)
	g.key_cells.set_time(g.song_time)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/follow.png")
	var f2 := FileAccess.open("res://tools/_shots/follow_result.txt", FileAccess.WRITE)
	f2.store_line("song=%s window=(%.0f,%.0f) offset=%.1f" % [
		String(pack.get("id", "?")), w.x, w.y, LineTrack.follow_offset.length()])
	f2.close()
	if g.audio != null:
		g.audio.stop()
	get_tree().quit()
