extends Node
## Temp tool: render Title + SongSelect screens, save screenshots, quit.
## Writes progress markers to a file because stdout loses lines when piped.

const MARK := "res://tools/_shots/_shot_marker.txt"

func _mark(line: String) -> void:
	var f := FileAccess.open(MARK, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(MARK, FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line(line)
		f.close()

func _ready() -> void:
	var f := FileAccess.open(MARK, FileAccess.WRITE)
	if f != null:
		f.close()
	await get_tree().process_frame
	_mark("phase: creating title")
	var t := TitleScreen.new()
	_mark("phase: title created")
	add_child(t)
	_mark("phase: title added")
	await get_tree().create_timer(1.0).timeout
	_mark("phase: title timer done")
	await RenderingServer.frame_post_draw
	_mark("phase: frame drawn")
	var img := get_viewport().get_texture().get_image()
	var out := ProjectSettings.globalize_path("res://tools/_shots/title.png")
	var err := img.save_png(out)
	_mark("title err=%d %s" % [err, out])
	t.queue_free()
	await get_tree().process_frame

	var s := SongSelectScreen.new()
	add_child(s)
	await get_tree().create_timer(1.2).timeout
	# select the GRRRLS entry so its four-difficulty list is visible
	for i in range(s.songs.size()):
		if String(s.songs[i].get("id", "")) == "grrrls":
			s.item_list.select(i)
			s._on_item_selected(i)
			break
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	img = get_viewport().get_texture().get_image()
	out = ProjectSettings.globalize_path("res://tools/_shots/select.png")
	err = img.save_png(out)
	_mark("select err=%d %s" % [err, out])
	get_tree().quit()
