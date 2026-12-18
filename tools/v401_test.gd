extends Node
## v4.0.1 regression: (1) broken HOLD must count exactly once as MISS and
## actually lower accuracy; (2) CHORD stats track simultaneous hits; (3)
## version/codename constants are consistent. Runs headless, deterministic.

var logf: FileAccess
var failures := 0

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func check(ok: bool, label: String) -> void:
	logln("%s  %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		failures += 1

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/v401_result.txt", FileAccess.WRITE)
	await get_tree().process_frame

	check(GameConfig.VERSION == "4.1.1", "GameConfig.VERSION = 4.1.1")
	check(GameConfig.CODENAME == "ECLIPSE", "major-version codename kept")

	# --- Judge: hold double-judgment fix ---
	var j := EndJudge.new(2, 1.0)
	j.register(EndJudge.Grade.PERFECT, -20.0)
	logln("after head: acc=%.4f judged=%d" % [j.accuracy(), j.judged])
	j.retract(EndJudge.Grade.PERFECT, -20.0)
	j.register(EndJudge.Grade.MISS)
	check(j.counts[EndJudge.Grade.PERFECT] == 0, "retract removed head PERFECT")
	check(j.counts[EndJudge.Grade.MISS] == 1, "broken hold counted as exactly one MISS")
	check(j.judged == 1, "judged count is 1 (not 2)")
	check(is_equal_approx(j.accuracy(), 0.0), "accuracy dropped to 0")

	# v4.1.1: retracting a hit must also unwind the combo it contributed.
	var r := EndJudge.new(3, 1.0)
	r.register(EndJudge.Grade.PERFECT, 0.0)
	r.register(EndJudge.Grade.PERFECT, 0.0)
	r.retract(EndJudge.Grade.PERFECT, 0.0)
	check(r.combo == 1, "retract removes one combo step")

	# --- Judge: CHORD counting ---
	var c := EndJudge.new(6, 1.0)
	# Real flow: _register_chord_hit calls register_chord only once the bucket
	# reaches 2, then once more for each extra note.
	c.register_chord(2)  # bucket hits 2 -> back-count both notes
	check(c.chord_hits == 2, "2-note chord has 2 chord_hits")
	check(c.chord_groups == 1, "2-note chord is 1 group")
	check(c.max_chord == 2, "max_chord = 2")
	c.register_chord(3)  # third note joins the same bucket
	check(c.chord_hits == 3, "3-note chord adds exactly 1 more hit")
	check(c.chord_groups == 1, "a 3-note chord is still 1 group")
	check(c.max_chord == 3, "max_chord upgraded to 3")
	check(c.max_chord_chain == 1, "chord chain is 1")
	# A later, separate 2-note chord becomes group 2 / chain 2.
	c.register_chord(2)
	check(c.chord_groups == 2, "second chord -> 2 groups")
	check(c.max_chord_chain == 2, "chord chain reached 2")
	c.break_chord_chain()
	check(c.chord_chain == 0 and c.max_chord_chain == 2, "miss breaks chain, keeps record")

	# --- Gameplay: real HOLD head/broken path against a real chart ---
	var pack: Dictionary = {"id": "rushe", "path": "res://packs/rushe.endmsc"}
	var g := GameplayScreen.new()
	g.setup(pack, "HD")
	if g.chart == null:
		logln("FAIL  chart failed to load from res://packs/rushe.endmsc")
		failures += 1
		logln("failures=%d" % failures)
		get_tree().quit(failures)
		return
	add_child(g)
	await get_tree().create_timer(0.4).timeout
	if g.audio != null:
		g.audio.stop()
		g.audio.stream = null
	var hold_idx := -1
	for i in range(g.chart.notes.size()):
		if int(g.chart.notes[i].get("type", 0)) == EndChart.HOLD:
			hold_idx = i
			break
	if hold_idx >= 0:
		var n: Dictionary = g.chart.notes[hold_idx]
		g.elapsed_ms = float(n["t"]) - 80.0
		g.song_time = g.elapsed_ms
		g.states.fill(0)
		g.judge = EndJudge.new(g.chart.note_count(), 1.0)
		g.active_holds.clear()
		var st: LineTrack.State = g._track_for(0).sample(g.song_time)
		var cell := g.key_cells.cell_for_point(g._note_pos(n), st)
		g.key_cells.set_pressed(cell, true)
		g._apply_hit(hold_idx, cell)
		var acc_head := g.judge.accuracy()
		g.key_cells.set_pressed(cell, false)
		g._update_holds()  # start grace
		g.song_time += 300.0
		g.elapsed_ms = g.song_time
		g._update_holds()  # past grace -> LOST
		var acc_broken := g.judge.accuracy()
		logln("real hold: acc_head=%.6f acc_broken=%.6f miss=%d"
				% [acc_head, acc_broken, g.judge.counts[EndJudge.Grade.MISS]])
		check(acc_broken < acc_head, "broken HOLD lowers real accuracy")
		check(g.judge.counts[EndJudge.Grade.MISS] == 1, "real broken HOLD: one MISS")
		check(g.judge.max_combo == 0, "broken HOLD leaves no phantom max combo")
	else:
		logln("SKIP real hold: no HOLD note in chart")

	logln("failures=%d" % failures)
	get_tree().quit(failures)
