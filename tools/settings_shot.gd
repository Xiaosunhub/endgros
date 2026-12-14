extends Node
## Screenshot the settings screen (off-screen window recommended).

func _ready() -> void:
	await get_tree().process_frame
	var s := SettingsScreen.new()
	s.finished.connect(func() -> void: print("SETTINGS finished"))
	add_child(s)
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(
			ProjectSettings.globalize_path("res://tools/_shots/settings.png"))
	get_tree().quit()
