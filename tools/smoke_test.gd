extends Node
## Headless smoke test: boots a chart directly and quits after a few seconds.
## Env vars: SMOKE_PACK (res:// path), SMOKE_DIFF (difficulty name).

func _ready() -> void:
	var pack_path := OS.get_environment("SMOKE_PACK")
	if pack_path == "":
		pack_path = "res://packs/demo.endmsc"
	var diff := OS.get_environment("SMOKE_DIFF")
	if diff == "":
		diff = "AT"
	var pack := {"path": pack_path, "title": "SMOKE"}
	var screen := GameplayScreen.new()
	screen.setup(pack, diff)
	add_child(screen)
	await get_tree().create_timer(6.0).timeout
	print("SMOKE pack=", pack_path.get_file(), " diff=", diff,
		" notes=", screen.chart.note_count(), " judged=", screen.judge.judged,
		" score=", screen.judge.score(), " time=", screen.song_time)
	get_tree().quit()
