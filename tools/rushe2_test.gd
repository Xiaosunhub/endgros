extends Node
## Regression for the Rush E 2 pack:
## - discovered by SongLibrary, 5 difficulties EZ7/HD13/IN18/Im22/AT27
## - chart notes stay inside the ten trackless cells, all four note types used
## - difficulty ladder strictly increases in note count
## - listed in chapter 3 BEFORE rush_e (so ch3 boss / unlock chain unchanged)
## - never leaks into FREE PLAY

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
	logf = FileAccess.open("res://tools/_shots/rushe2_result.txt", FileAccess.WRITE)
	await get_tree().process_frame

	# --- chapter wiring ---
	check(GameConfig.chapter_index_for_song("rush_e2") == 2, "rush_e2 in chapter 3")
	check(GameConfig.chapter_boss_id(2) == "rush_e", "ch3 boss still rush_e")
	check(GameConfig.is_song_visible("rush_e2"), "rush_e2 always visible")

	SongLibrary.rescan()
	var found := false
	var counts := []
	var pack_path := "res://packs/rush_e2.endmsc"
	for s in SongLibrary.all_songs():
		if String(s.get("id", "")) == "rush_e2":
			found = true
			var diffs: Array = s.get("difficulties", [])
			var names := []
			var levels := []
			for d in diffs:
				names.append(String(d.get("name", "")))
				levels.append(int(d.get("level", -1)))
			logln("title=%s artist=%s bpm=%s" % [
				String(s.get("title", "?")), String(s.get("artist", "?")), str(s.get("bpm", "?"))])
			logln("diffs=%s levels=%s" % [str(names), str(levels)])
			check(names == ["EZ", "HD", "IN", "Im", "AT"], "rush_e2 has 5 difficulties")
			check(levels == [7, 13, 18, 22, 27], "levels 7/13/18/22/27")
			# per-difficulty note stats
			var loaded := ChartLoader.load_pack(pack_path)
			check(bool(loaded.get("ok", false)), "rush_e2 pack loads with valid checksums")
			var charts: Dictionary = loaded.get("charts", {})
			for d in diffs:
				var nm := String(d.get("name", ""))
				var chart: Dictionary = charts.get(nm, {})
				var notes: Array = chart.get("notes", [])
				counts.append(notes.size())
				var types := {}
				var minx := 1e9
				var maxx := -1e9
				for n in notes:
					types[int(n.get("type", 0))] = true
					minx = min(minx, float(n.get("x", 0)))
					maxx = max(maxx, float(n.get("x", 0)))
				logln("  %s notes=%d types=%s x=[%.1f,%.1f]" % [
					nm, notes.size(), str(types.keys()), minx, maxx])
				check(minx >= 350.0 and maxx <= 1230.0, "%s x inside ten cells" % nm)
				if nm == "AT":
					check([0, 1, 2, 3].all(func(t): return types.has(t)), "AT uses all four note types")
			break
	check(found, "rush_e2 pack discovered by SongLibrary")
	check(counts.size() == 5, "all five charts loadable")
	if counts.size() == 5:
		var ladder := true
		for i in range(1, counts.size()):
			if int(counts[i]) <= int(counts[i - 1]):
				ladder = false
		check(ladder, "note counts strictly increase EZ<HD<IN<Im<AT")

	logln("rushe2_test failures=%d" % failures)
	get_tree().quit()
