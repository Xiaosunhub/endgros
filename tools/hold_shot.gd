extends Node
## Temp tool: verify HOLD visuals through its whole lifecycle:
## pending (plain body strip) -> held (body consumed on line) ->
## released early (body STAYS, dimmed gray) until the tail passes.
## Audio is stopped and time is driven manually via elapsed_ms
## (like keys_test.gd) so screenshot I/O cannot skew the timeline.

func _ready() -> void:
	await get_tree().process_frame
	var songs := SongLibrary.all_songs()
	var pack := {}
	for s in songs:
		if String(s.get("id", "")) == "beethoven":
			pack = s
			break
	if pack.is_empty():
		pack = songs[0] if songs.size() > 0 else {}
	var g := GameplayScreen.new()
	g.setup(pack, "AT")
	add_child(g)
	# find the first HOLD long enough to see the consumed body
	var hold_i := -1
	for i in range(g.chart.notes.size()):
		var nd: Dictionary = g.chart.notes[i]
		if int(nd.get("type", 0)) == EndChart.HOLD and float(nd.get("d", 0.0)) > 900.0:
			hold_i = i
			break
	if hold_i < 0:
		get_tree().quit()
		return
	var nt: float = g._nts[hold_i]
	var tail: float = nt + float(g.chart.notes[hold_i].get("d", 0.0))
	# stop audio: song_time now follows elapsed_ms (fully manual timeline)
	if g.audio != null:
		g.audio.stop()
		g.audio.stream = null
	g.elapsed_ms = nt - 2000.0
	await get_tree().process_frame
	await get_tree().process_frame
	var st := g.tracks[0].sample(g.song_time)
	# pending shot: full body strip, no head capsule, no ticks
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/hold_pending.png")
	var cell := g.key_cells.cell_for_point(g._note_pos(g.chart.notes[hold_i]), st)
	var dbg := FileAccess.open("res://tools/_shots/hold_dbg.txt", FileAccess.WRITE)
	dbg.store_line("song_time=%.1f note_t=%.1f tail=%.1f cell=%d" % [g.song_time, nt, tail, cell])
	# press right before the head; earliest-note rule may let a tap in the
	# same cell eat this press — re-press a few times until the hold binds
	var tries := 0
	while g.active_holds.is_empty() and tries < 4:
		g.elapsed_ms = nt - 40.0
		await get_tree().process_frame
		g._try_hit_cell(cell)
		g.key_cells.set_pressed(cell, true)
		tries += 1
	dbg.store_line("tries=%d active_holds=%d states[%d]=%d" % [
		tries, g.active_holds.size(), hold_i, g.states[hold_i]])
	if g.active_holds.is_empty():
		get_tree().quit()
		return
	var held_note := int(g.active_holds[0]["note"])
	var hit_state: int = g.states[held_note]
	# mid-hold screenshot: body strip must be visible on the line
	g.elapsed_ms = nt + 100.0
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/hold_pressed.png")
	var mid_state: int = g.states[held_note]
	# release early -> 200ms grace expires -> LOST; the remaining body must
	# STAY on the line, DIMMED gray (renderer state 3), until the tail passes.
	# _process re-reads elapsed_ms each frame, so step it manually frame by
	# frame (real frame deltas would also accumulate — keep steps small).
	g.key_cells.set_pressed(cell, false)
	for k in range(1, 9):
		g.elapsed_ms = nt + 100.0 + float(k) * 60.0
		await get_tree().process_frame
		dbg.store_line("rel k=%d elapsed=%.1f song=%.1f grace=%.1f st=%d holds=%d" % [
			k, g.elapsed_ms, g.song_time,
			float(g.active_holds[0]["grace_until"]) if not g.active_holds.is_empty() else -1.0,
			g.states[held_note], g.active_holds.size()])
		if g.states[held_note] == 2:
			break
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/hold_released.png")
	var rel_state: int = g.states[held_note]
	var r_state: int = g.notes_renderer.states[held_note]
	var f := FileAccess.open("res://tools/_shots/hold_result.txt", FileAccess.WRITE)
	f.store_line("hit_state=%d (want 1)" % hit_state)
	f.store_line("mid_state=%d (want 1)" % mid_state)
	f.store_line("released_state=%d (want 2)" % rel_state)
	f.store_line("renderer_state=%d (want 3 = dimmed body)" % r_state)
	f.close()
	dbg.close()
	g.audio.stop()
	get_tree().quit()
