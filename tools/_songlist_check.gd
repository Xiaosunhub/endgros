extends Node
func _ready() -> void:
	await get_tree().process_frame
	var logf := FileAccess.open("res://tools/_shots/songlist_result.txt", FileAccess.WRITE)
	var songs := SongLibrary.all_songs()
	logf.store_line("total=%d" % songs.size())
	for s in songs:
		logf.store_line("%s | %s | %s" % [s.get("id"), s.get("title"), s.get("artist")])
	var found := false
	for s in songs:
		if String(s.get("id")) == "djtiton":
			found = true
			var diffs: Array = s.get("difficulties", [])
			for d in diffs:
				logf.store_line("  diff %s L%s" % [d.get("name"), d.get("level")])
	logf.store_line("djtiton_present=%s" % str(found))
	logf.close()
	get_tree().quit()
