extends Node
## Verify the new "import audio -> create song" path of ChartEditorScreen:
## feed real audio bytes, place notes at FREE x, export, and inspect the pack.

func _ready() -> void:
	await get_tree().process_frame
	var logf := FileAccess.open("res://tools/_shots/editor_import_result.txt", FileAccess.WRITE)
	var scr := load("res://game/screens/ChartEditorScreen.gd")
	var ed: Control = scr.new()
	ed.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ed)
	await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout

	# Simulate importing a local audio file (use the already-converted ogg).
	var src := "res://tools/_pack_tmp_djtiton/audio.ogg"
	var f: FileAccess = FileAccess.open(src, FileAccess.READ)
	var ok := f != null
	logf.store_line("audio_open=%s" % str(ok))
	if ok:
		var n: int = f.get_length()
		ed.imported_audio_bytes = f.get_buffer(n)
		f.close()
		ed.imported_audio_ext = "ogg"
		ed.imported_audio_path = "user://_editor_imported_audio.ogg"
		var tmp: FileAccess = FileAccess.open(ed.imported_audio_path, FileAccess.WRITE)
		tmp.store_buffer(ed.imported_audio_bytes)
		tmp.close()
		var stream := ChartLoader.load_audio(ed.imported_audio_path)
		ed.audio_player.stream = stream
		ed.audio_len_ms = stream.get_length() * 1000.0
		logf.store_line("audio_ms=%.0f" % ed.audio_len_ms)
		logf.store_line("decode_ok=%s" % str(stream != null))

	# Free-x notes: three different x in the same time bucket, arbitrary (not
	# snapped to the old 400/486/573 lane centres).
	ed.song_id_edit.text = "_editor_import_tmp"
	ed.title_edit.text = "DJ Titon Import Test"
	ed.artist_edit.text = "Imported"
	ed.bpm_edit.text = "100.3"
	ed.level_edit.text = "14"
	ed.diff_notes["IN"] = [
		{"t": 1000, "lane": 0, "type": 0, "x": 412.3, "y": 700.0, "line": 0, "size": 170},
		{"t": 1000, "lane": 4, "type": 0, "x": 761.8, "y": 700.0, "line": 0, "size": 170},
		{"t": 1200, "lane": 9, "type": 2, "x": 1173.5, "y": 700.0, "line": 0, "size": 170},
	]
	ed._on_export()
	await get_tree().create_timer(0.3).timeout
	logf.store_line("status=%s" % ed.status_label.text.replace("\n", " | "))

	var out := SongLibrary.LOCAL_DIR + "_editor_import_tmp.endmsc"
	logf.store_line("export_exists=%s" % str(FileAccess.file_exists(out)))
	if FileAccess.file_exists(out):
		var rd := ZIPReader.new()
		if rd.open(out) == OK:
			var files := rd.get_files()
			logf.store_line("has_audio=%s" % str(files.has("audio.ogg")))
			var m: Dictionary = JSON.parse_string(rd.read_file("manifest.json").get_string_from_utf8())
			logf.store_line("manifest_audio=%s" % str(m.get("audio", "")))
			logf.store_line("id=%s" % str(m.get("id", "")))
			var chart: Dictionary = JSON.parse_string(rd.read_file("charts/IN.json").get_string_from_utf8())
			var xs := []
			for n in chart.get("notes", []):
				xs.append(float(n.get("x", -1)))
			logf.store_line("note_xs=%s" % str(xs))
			rd.close()
		var check := ChartLoader.describe_pack(out)
		logf.store_line("pack_ok=%s" % str(check.get("ok", false)))
		# v4.1.1: switching back to an installed pack must drop the imported
		# bytes and notes, otherwise EXPORT packs the wrong audio.
		ed._select_song(1)
		logf.store_line("source_switch_cleared_import=%s" % str(ed.imported_audio_bytes.is_empty()))
		logf.store_line("source_switch_cleared_notes=%s" % str(ed.diff_notes["IN"].is_empty()))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(out))
		logf.store_line("cleaned=true")
	logf.close()
	get_tree().quit()
