extends Node
## Temp check: restored ChartEditorScreen boots, UI builds, song select works,
## and a tiny export round-trip succeeds into a temp LOCAL_DIR override.

func _ready() -> void:
	await get_tree().process_frame
	var logf := FileAccess.open("res://tools/_shots/editor_check.txt", FileAccess.WRITE)
	var scr := load("res://game/screens/ChartEditorScreen.gd")
	if scr == null:
		logf.store_line("FAIL: script not loaded")
		logf.close()
		get_tree().quit()
		return
	var ed: Control = scr.new()
	ed.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ed)
	await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	var songs: Array = ed.songs
	logf.store_line("songs=%d" % songs.size())
	logf.store_line("song_idx=%d" % ed.song_idx)
	logf.store_line("audio_len_ms=%.0f" % ed.audio_len_ms)
	if ed.song_idx >= 0 and ed.audio_len_ms > 0.0:
		# place one tap + one hold on EZ, then export
		ed.diff_notes["EZ"] = [
			{"t": 1000, "lane": 0, "type": 0, "x": 400.0, "y": 700.0, "line": 0, "size": 170},
			{"t": 2000, "lane": 2, "type": 1, "d": 500, "x": 920.0, "y": 700.0, "line": 0, "size": 170},
		]
		ed.song_id_edit.text = "_editor_check_tmp"
		ed.title_edit.text = "Editor Check"
		ed._on_export()
		await get_tree().create_timer(0.2).timeout
		logf.store_line("status=%s" % ed.status_label.text.replace("\n", " | "))
		var out := SongLibrary.LOCAL_DIR + "_editor_check_tmp.endmsc"
		logf.store_line("export_exists=%s" % str(FileAccess.file_exists(out)))
		# cleanup temp pack
		if FileAccess.file_exists(out):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(out))
			logf.store_line("cleaned=true")
	logf.close()
	get_tree().quit()
