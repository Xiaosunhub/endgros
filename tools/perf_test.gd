extends Node
## Temp perf probe: run GRRRLS AT (densest chart) in a real window for ~10s
## and report average frame time + average NotesRenderer._draw time.
## Results: res://tools/_shots/perf_result.txt

var g: GameplayScreen
var logf: FileAccess
var frames := 0
var wall_start := 0
var run_ms := 10000.0

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/perf_result.txt", FileAccess.WRITE)
	# disable vsync so wall frame time reflects true render cost
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await get_tree().process_frame
	var songs := SongLibrary.all_songs()
	var pack := {}
	for s in songs:
		if String(s.get("id", "")) == "grrrls" \
				or String(s.get("title", "")).to_upper().contains("GRRRLS"):
			pack = s
			break
	if pack.is_empty():
		logln("no grrrls pack found")
		get_tree().quit()
		return
	g = GameplayScreen.new()
	g.setup(pack, "AT")
	add_child(g)
	# mute audio: song_time follows elapsed_ms, fully deterministic
	if g.audio != null:
		g.audio.stop()
		g.audio.stream = null
	logln("perf run: notes=%d" % g.chart.notes.size())
	await get_tree().create_timer(1.0).timeout
	wall_start = Time.get_ticks_usec()

func _process(_delta: float) -> void:
	if wall_start == 0:
		return
	frames += 1
	var elapsed_us := Time.get_ticks_usec() - wall_start
	if elapsed_us >= int(run_ms * 1000.0):
		wall_start = -1
		var nr := g.notes_renderer
		var bd := g.backdrop
		var lr := g.line_renderer
		var kc := g.key_cells
		var ef := g.effects
		logln("frames=%d avg_frame=%.2fms" % [frames, float(elapsed_us) / float(maxi(frames, 1)) / 1000.0])
		logln("  notes_draw  %.2fus  (%d calls)" % [nr.perf_draw_us / maxf(float(nr.perf_draw_calls), 1.0), nr.perf_draw_calls])
		logln("  backdrop    %.2fus  (%d calls)" % [bd.perf_draw_us / maxf(float(bd.perf_draw_calls), 1.0), bd.perf_draw_calls])
		logln("    grad+nebula %.2fus" % [bd.perf_grad_nebula_us / maxf(float(bd.perf_draw_calls), 1.0)])
		logln("    grid+horizon %.2fus" % [bd.perf_grid_us / maxf(float(bd.perf_draw_calls), 1.0)])
		logln("    stars %.2fus" % [bd.perf_stars_us / maxf(float(bd.perf_draw_calls), 1.0)])
		logln("    streaks+fx %.2fus" % [bd.perf_streaks_us / maxf(float(bd.perf_draw_calls), 1.0)])
		logln("  line_draw   %.2fus  (%d calls)" % [lr.perf_draw_us / maxf(float(lr.perf_draw_calls), 1.0), lr.perf_draw_calls])
		logln("  keycells    %.2fus  (%d calls)" % [kc.perf_draw_us / maxf(float(kc.perf_draw_calls), 1.0), kc.perf_draw_calls])
		logln("  effects     %.2fus  (%d calls)" % [ef.perf_draw_us / maxf(float(ef.perf_draw_calls), 1.0), ef.perf_draw_calls])
		logln("  gs_process  %.2fus  (%d calls)" % [g.perf_process_us / maxf(float(g.perf_process_calls), 1.0), g.perf_process_calls])
		logln("done")
		get_tree().quit()
