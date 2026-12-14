extends Node
## Temp tool: verify the four-key input model on Rush E AT.
## Time is driven manually (audio stopped, elapsed_ms set directly), so the
## test is deterministic and fast. Results: res://tools/_shots/keys_result.txt

var logf: FileAccess
var g: GameplayScreen

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/keys_result.txt", FileAccess.WRITE)
	await get_tree().process_frame
	var songs := SongLibrary.all_songs()
	var pack := {}
	for s in songs:
		if String(s.get("id", "")) == "rushe" \
				or String(s.get("title", "")).to_upper().contains("RUSH"):
			pack = s
			break
	g = GameplayScreen.new()
	g.setup(pack, "HD")
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	# kill the audio so song_time follows elapsed_ms (fully manual timeline)
	if g.audio != null:
		g.audio.stop()
		g.audio.stream = null
	# the 0.5s warmup already missed some notes — reset all judgment state
	g.elapsed_ms = 0.0
	g.song_time = 0.0
	g.states.fill(0)
	for k in range(g.notes_renderer.states.size()):
		g.notes_renderer.states[k] = 0
		g.notes_renderer.hit_times[k] = -1.0
	g.judge = EndJudge.new(g.chart.note_count(), 1.0)
	var chart := g.chart
	logln("loaded %s: %d notes" % [String(pack.get("title", "?")), chart.notes.size()])

	var tap_i := _earliest_isolated(chart, EndChart.TAP)
	var flick_i := _earliest_isolated(chart, EndChart.FLICK)
	var drag_i := _earliest_isolated(chart, EndChart.DRAG)
	var drag2_i := _second_isolated(chart, EndChart.DRAG, drag_i)
	var flick2_i := _second_isolated(chart, EndChart.FLICK, flick_i)
	logln("isolated idx tap=%d flick=%d flick2=%d drag=%d drag2=%d"
			% [tap_i, flick_i, flick2_i, drag_i, drag2_i])

	# --- TAP: pointer press (no move) hits it ---
	if tap_i >= 0:
		var n: Dictionary = chart.notes[tap_i]
		await _goto(float(n["t"]) - 80.0)
		g.pointer_down = true
		g.pointer_pos = g._note_pos(n)
		g.pointer_travel = 0.0
		logln("TAP debug: song_time=%.1f note_t=%.1f offset=%.1f state_before=%d"
				% [g.song_time, float(n["t"]), g.offset_ms, g.states[tap_i]])
		g._pointer_press(g._note_pos(n))
		logln("TAP pointer press -> state=%d (want 1)" % g.states[tap_i])
		g.pointer_down = false

	# --- DRAG: pointer presence catches it (no click) ---
	if drag_i >= 0:
		var n2: Dictionary = chart.notes[drag_i]
		await _goto(float(n2["t"]) - 80.0)
		g.pointer_down = true
		g.pointer_pos = g._note_pos(n2)
		g._pointer_catch_drag()
		logln("DRAG pointer catch -> state=%d (want 1)" % g.states[drag_i])
		g.pointer_down = false

	# --- DRAG: held keyboard key catches it on arrival ---
	if drag2_i >= 0:
		var n3: Dictionary = chart.notes[drag2_i]
		await _goto(float(n3["t"]) - 80.0)
		var st0: LineTrack.State = g._track_for(0).sample(g.song_time)
		var cell := g.key_cells.cell_for_point(g._note_pos(n3), st0)
		g.key_cells.set_pressed(cell, true)
		g._keyboard_catch_drags()
		logln("DRAG key-catch (cell %d) -> state=%d (want 1)" % [cell, g.states[drag2_i]])
		g.key_cells.set_pressed(cell, false)

	# --- FLICK: a SINGLE key press must NOT judge it (needs a two-key swipe) ---
	if flick_i >= 0:
		var n4: Dictionary = chart.notes[flick_i]
		await _goto(float(n4["t"]) - 80.0)
		var st4: LineTrack.State = g._track_for(0).sample(g.song_time)
		var cell4 := g.key_cells.cell_for_point(g._note_pos(n4), st4)
		g._last_key_cell = -1  # ensure no leftover swipe sequence
		g.key_cells.set_pressed(cell4, true)
		g._try_hit_cell(cell4)
		logln("FLICK single key -> state=%d (want 0)" % g.states[flick_i])
		g.key_cells.set_pressed(cell4, false)
		# --- FLICK: two adjacent keys in quick succession = swipe ---
		await _goto(float(n4["t"]) - 60.0)
		var from := maxi(0, cell4 - 1) if cell4 > 0 else cell4 + 1
		g._last_key_cell = from
		g._last_key_press_ms = g.song_time - 60.0
		var judged := g._try_key_flick(cell4)
		logln("FLICK key swipe %d->%d -> judged=%s state=%d (want true/1)"
				% [from, cell4, str(judged), g.states[flick_i]])

	# --- FLICK: plain pointer tap must NOT hit, real swipe must ---
	if flick2_i >= 0:
		var n5: Dictionary = chart.notes[flick2_i]
		await _goto(float(n5["t"]) - 80.0)
		g.pointer_down = true
		g.pointer_pos = g._note_pos(n5)
		g.pointer_travel = 0.0
		g._pointer_press(g._note_pos(n5))
		logln("FLICK plain tap -> state=%d (want 0)" % g.states[flick2_i])
		g.pointer_travel = 30.0
		g._pointer_try_flick()
		logln("FLICK swipe -> state=%d (want 1)" % g.states[flick2_i])
		g.pointer_down = false

	# --- HOLD: brief release keeps it (grace), LONG release -> LOST ---
	# Phigros: a short release does not break a hold; past the grace it LOSTs.
	# Use the LATEST hold so its time is reachable.
	var hold_ids := _holds_all(chart)
	if hold_ids.size() >= 1:
		var hi: int = hold_ids[hold_ids.size() - 1]
		var n6: Dictionary = chart.notes[hi]
		await _goto(float(n6["t"]) - 80.0)
		var st6: LineTrack.State = g._track_for(0).sample(g.song_time)
		var cell6 := g.key_cells.cell_for_point(g._note_pos(n6), st6)
		g.key_cells.set_pressed(cell6, true)
		g._apply_hit(hi, cell6)
		var press_state: int = g.states[hi]
		var holds_now: int = g.active_holds.size()
		# brief release: inside the grace window the hold must survive
		g.key_cells.set_pressed(cell6, false)
		g._update_holds()
		var grace_holds: int = g.active_holds.size()
		# re-press inside the grace: hold continues
		g.key_cells.set_pressed(cell6, true)
		g._update_holds()
		var repress_holds: int = g.active_holds.size()
		# release again: start grace NOW (manual call, no frames), then
		# advance the timeline past the grace window -> LOST
		g.key_cells.set_pressed(cell6, false)
		g._update_holds()      # starts the 200ms grace at current song_time
		g.song_time += 300.0   # no frames in between: deterministic
		g.elapsed_ms = g.song_time
		g._update_holds()
		logln("HOLD release: press=%d holds=%d | brief release keeps=%d (want >=1) | re-press alive=%d (want >=1) | past grace state=%d (want 2) holds_left=%d (want 0)"
				% [press_state, holds_now, grace_holds, repress_holds,
				g.states[hi], g.active_holds.size()])

	# --- HOLD: hold THROUGH the tail -> stays hit, no LOST ---
	if hold_ids.size() >= 2:
		var h2: int = hold_ids[0]
		var n7: Dictionary = chart.notes[h2]
		var tail := float(n7.get("t", 0.0)) + float(n7.get("d", 0.0))
		await _goto(float(n7["t"]) - 80.0)
		var st7: LineTrack.State = g._track_for(0).sample(g.song_time)
		var cell7 := g.key_cells.cell_for_point(g._note_pos(n7), st7)
		g.key_cells.set_pressed(cell7, true)
		g._apply_hit(h2, cell7)
		await _goto(tail + 80.0)
		g._update_holds()
		logln("HOLD through tail: state=%d (want 2=finished) holds_left=%d (want 0)"
				% [g.states[h2], g.active_holds.size()])
		g.key_cells.set_pressed(cell7, false)

	logln("done")
	get_tree().quit()

func _goto(target: float) -> void:
	g.elapsed_ms = target
	await get_tree().process_frame
	await get_tree().process_frame

func _nearest_gap(chart: EndChart, idx: int) -> float:
	var t := float(chart.notes[idx].get("t", 0.0))
	var best := INF
	for j in range(chart.notes.size()):
		if j == idx:
			continue
		best = minf(best, absf(float(chart.notes[j].get("t", 0.0)) - t))
	return best

func _earliest_isolated(chart: EndChart, type: int) -> int:
	for i in range(chart.notes.size()):
		var n: Dictionary = chart.notes[i]
		if int(n.get("type", 0)) != type:
			continue
		if _nearest_gap(chart, i) >= 210.0:
			return i
	return -1

func _second_isolated(chart: EndChart, type: int, skip: int) -> int:
	for i in range(chart.notes.size()):
		if i == skip:
			continue
		var n: Dictionary = chart.notes[i]
		if int(n.get("type", 0)) != type:
			continue
		if _nearest_gap(chart, i) >= 210.0:
			return i
	return -1

func _holds_all(chart: EndChart) -> Array[int]:
	# all hold indices, earliest first
	var out: Array[int] = []
	for i in range(chart.notes.size()):
		if int(chart.notes[i].get("type", 0)) == EndChart.HOLD:
			out.append(i)
	return out
