extends Node
## Real _draw() stress test with an in-memory huge chart, no audio.
## Compares frame time and NotesRenderer CPU draw cost.
## Result: res://tools/_shots/stress_render.txt

var logf: FileAccess
var g: GameplayScreen
var frames := 0
var wall_start := 0
var N := 30000

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

var chart_dur := 200000.0

func _make_chart(n: int) -> Dictionary:
	var notes: Array = []
	var dur := chart_dur
	for i in range(n):
		var t := float(i) / float(n) * dur
		var ntype := i % 5
		var d := 450.0 if ntype == EndChart.HOLD else 0.0
		notes.append({"t": t, "d": d, "type": ntype, "lane": i % 10,
				"x": 400.0 + float(i % 10) * 86.6667, "line": 0, "size": 170.0})
	return {"notes": notes, "line_events": [], "meta": {}, "effects": []}

func _run(label: String, n: int) -> void:
	var chart_dict := _make_chart(n)
	var preloaded := {"ok": true, "charts": {"AT": chart_dict}}
	g = GameplayScreen.new()
	var t0 := Time.get_ticks_usec()
	g.setup({"path": ""}, "AT", preloaded)
	var setup_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	add_child(g)
	if g.audio != null:
		g.audio.stop()
		g.audio.stream = null
	logln("%s: notes=%d setup=%.1fms" % [label, n, setup_ms])
	frames = 0
	wall_start = Time.get_ticks_usec()
	await get_tree().create_timer(4.0).timeout
	var elapsed_us := Time.get_ticks_usec() - wall_start
	var nr := g.notes_renderer
	var calls := maxf(float(nr.perf_draw_calls), 1.0)
	var avg_draw := nr.perf_draw_us / calls
	var avg_proc := g.perf_process_us / maxf(float(g.perf_process_calls), 1.0)
	logln("  avg_frame=%.2fms  notes_draw=%.1fus  gs_process=%.1fus  frames=%d" % [
			float(elapsed_us) / float(maxi(frames, 1)) / 1000.0, avg_draw, avg_proc, frames])
	g.queue_free()
	g = null

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/stress_render.txt", FileAccess.WRITE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await get_tree().process_frame
	await _run("small", 2265)
	await _run("huge-150nps", N)
	chart_dur = 60000.0  # extreme: 30000 notes in 60s = 500 notes/s
	await _run("extreme-500nps", N)
	logln("DONE")
	get_tree().quit()

func _process(_delta: float) -> void:
	if wall_start > 0:
		frames += 1
