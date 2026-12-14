extends Node
func _ready() -> void:
	await get_tree().process_frame
	var c = load("res://game/screens/CalibrationScreen.gd").new()
	c.position=Vector2.ZERO
	c.size=get_viewport().get_visible_rect().size
	add_child(c)
	await get_tree().create_timer(1.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/calibration.png")
	get_tree().quit()
