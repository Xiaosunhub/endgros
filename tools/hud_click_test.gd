extends Node

var quit_called := false

func _ready() -> void:
	var g := GameplayScreen.new()
	g.setup({"path": "res://packs/grrrls.endmsc", "title": "GRRRLS", "difficulties": []}, "EZ")
	add_child(g)
	await get_tree().process_frame
	await get_tree().process_frame
	var vp := get_viewport()
	var pos := Vector2(100.0, 62.0)
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	vp.push_input(mv)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.pressed = true
	ev.position = pos
	ev.global_position = pos
	vp.push_input(ev)
	var ev2 := InputEventMouseButton.new()
	ev2.button_index = MOUSE_BUTTON_LEFT
	ev2.pressed = false
	ev2.position = pos
	ev2.global_position = pos
	vp.push_input(ev2)
	await get_tree().process_frame
	await get_tree().process_frame
	var f := FileAccess.open("res://tools/_shots/hud_click_result.txt", FileAccess.WRITE)
	f.store_string("quit_called=%s gameplay_finished_flag=%s" % [str(quit_called), str(g.finished_flag)])
	f.close()
	get_tree().quit()

func show_select() -> void:
	quit_called = true
