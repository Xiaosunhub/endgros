extends Node
## Temp tool: screenshot the loading interstitial (tips bottom-left).

func _ready() -> void:
	await get_tree().process_frame
	var songs := SongLibrary.all_songs()
	var pack := {}
	for s in songs:
		if String(s.get("id", "")) == "grrrls":
			pack = s
			break
	if pack.is_empty():
		pack = songs[0] if songs.size() > 0 else {}
	var ls := LoadingScreen.new()
	ls.setup(pack, "AT")
	add_child(ls)
	# capture mid-animation, before ready_to_play fires (~900ms)
	await get_tree().create_timer(0.55).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/loading.png")
	get_tree().quit()
