extends Node
## Temp tool: render the redesigned result screen and save a screenshot.

func _ready() -> void:
	await get_tree().process_frame
	var r := ResultScreen.new()
	r.setup({
		"rank": "S", "score": 873421, "accuracy": 0.9421,
		"max_combo": 1180, "total": 1217,
		"perfect": 1100, "good": 80, "bad": 12, "miss": 5,
		"early": 42, "late": 38, "new_best": true, "prev_best": 860000,
	}, {"title": "GRRRLS"}, "Im")
	add_child(r)
	r.size = get_viewport().get_visible_rect().size
	await get_tree().create_timer(1.8).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/result.png")
	get_tree().quit()
