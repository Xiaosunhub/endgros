extends Node2D

func _ready() -> void:
	await get_tree().process_frame
	var f := FileAccess.open("res://tools/_shots/vp_probe.txt", FileAccess.WRITE)
	f.store_string("window=%s viewport_rect=%s viewport_size=%s" % [
		str(DisplayServer.window_get_size()),
		str(get_viewport_rect().size), str(get_viewport().size)])
	f.close()
	get_tree().quit()
