extends Node
## Select-screen v2 check: chapter cards render, entering a chapter shows
## the loading interstitial then the filtered list, selecting a song starts
## the preview, going back stops it. Screenshots for visual review.

var log_lines: Array[String] = []

func logln(s: String) -> void:
	log_lines.append(s)
	print(s)

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func _ready() -> void:
	var sel := SongSelectScreen.new()
	add_child(sel)
	await get_tree().create_timer(0.9).timeout
	logln("mode after open=%d (want 0=CHAPTERS)" % sel.mode)
	await _shot("res://tools/_shots/select_chapters.png")

	# Enter chapter 1 through the interstitial.
	sel._enter_chapter(0)
	await get_tree().create_timer(0.5).timeout
	logln("mid-load children alive=%s" % str(sel.get_child_count() > 5))
	await get_tree().create_timer(1.4).timeout
	logln("mode after load=%d (want 1=LIST) idx=%d (want 0)" % [sel.mode, sel.chapter_idx])
	logln("list rows=%d (want 2: grrrls+breakover)" % sel.item_list.item_count)
	await _shot("res://tools/_shots/select_list.png")

	# Select the second song -> preview must start.
	sel._on_item_selected(sel.item_list.item_count - 1)
	await get_tree().create_timer(0.8).timeout
	logln("preview sid=%s playing=%s pos=%.1f (want sid!=empty, playing=true)" % [
		sel._preview_sid, str(sel._preview.playing),
		sel._preview.get_playback_position()])

	# Back to chapters -> preview must stop.
	sel._show_chapters()
	await get_tree().create_timer(0.5).timeout
	logln("after back mode=%d (want 0) preview_playing=%s (want false)" % [
		sel.mode, str(sel._preview.playing)])

	var f := FileAccess.open("res://tools/_shots/select_check.txt", FileAccess.WRITE)
	for l in log_lines:
		f.store_line(l)
	f.close()
	get_tree().quit()
