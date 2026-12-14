extends Node
## Temp: screenshot the title screen (6-button layout check).
func _ready() -> void:
	await get_tree().process_frame
	var ts: Control = load("res://game/screens/TitleScreen.gd").new()
	ts.position = Vector2.ZERO
	ts.size = get_viewport().get_visible_rect().size
	add_child(ts)
	await get_tree().create_timer(0.8).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/title.png")
	get_tree().quit()
