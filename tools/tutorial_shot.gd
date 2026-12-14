extends Node
## Screenshot the tutorial at its first TAP step for visual verification.

func _ready() -> void:
	await get_tree().process_frame
	var tut := TutorialScreen.new()
	add_child(tut)
	tut.finished.connect(func() -> void: print("TUT finished"))
	# advance past WELCOME
	var dn := InputEventKey.new()
	dn.physical_keycode = KEY_1
	dn.pressed = true
	Input.parse_input_event(dn)
	await get_tree().create_timer(0.9).timeout
	# move time close to the note so it is on screen
	tut.t = 1750.0
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tools/_shots/tutorial.png")
	get_tree().quit()
