extends Node
## Headless test: GitHub API-mode library fetch + real pack download.
## Writes results to tools/_lib_test_result.txt (stdout is unreliable headless).

const OUT := "res://tools/_lib_test_result.txt"
const API_BASE := "https://api.github.com/repos/Xiaosunhub/endgros-songs/contents"

func _ready() -> void:
	var lines: Array[String] = []
	var res: Dictionary = await SongLibrary.fetch_library(API_BASE + "/library.json")
	lines.append("fetch ok=%s count=%d err=%s" % [
			str(bool(res.get("ok", false))), int(res.get("count", -1)),
			String(res.get("error", "-"))])
	if bool(res.get("ok", false)):
		# Download astronomia — not installed locally, so the chunked path
		# gets exercised end to end.
		var keep: Array[Dictionary] = []
		for e in SongLibrary.remote_entries:
			if String(e.get("endmsc", "")) == "astronomia.endmsc":
				keep.append(e)
		SongLibrary.remote_entries = keep
		var dl: Dictionary = await SongLibrary.download_all(API_BASE)
		lines.append("download ok=%s n=%d errors=%s" % [
				str(bool(dl.get("ok", false))), int(dl.get("downloaded", -1)),
				str(dl.get("errors", []))])
		# Verify the pack landed and describes cleanly.
		var dest := SongLibrary.LOCAL_DIR + "astronomia.endmsc"
		var desc: Dictionary = ChartLoader.describe_pack(dest)
		var m: Dictionary = desc.get("manifest", {})
		var diff_names: Array = []
		for d in m.get("difficulties", []):
			if d is Dictionary:
				diff_names.append(String(d.get("name", "?")))
		lines.append("verify ok=%s title=%s artist=%s diffs=%s" % [
				str(bool(desc.get("ok", false))),
				String(m.get("title", "?")), String(m.get("artist", "?")),
				str(diff_names)])
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()
