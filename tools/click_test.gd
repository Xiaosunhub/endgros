extends Node
## Temp tool: simulate a click on the PLAY button and report to a file.

var logf: FileAccess

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func find_hit(node: Node, pos: Vector2, top: Node) -> Control:
	var kids := node.get_children()
	for i in range(kids.size() - 1, -1, -1):
		var c = kids[i]
		if c is Control and c.visible and c != top:
			var rect := Rect2(c.get_global_position(), c.get_size())
			if rect.has_point(pos) and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				var deeper = find_hit(c, pos, top)
				if deeper:
					return deeper
				if c.mouse_filter == Control.MOUSE_FILTER_STOP:
					return c
	return null

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/click_result.txt", FileAccess.WRITE)
	logln("start")
	await get_tree().process_frame
	var main = load("res://game/scenes/Main.gd").new()
	add_child(main)
	await get_tree().create_timer(0.8).timeout
	var cur = main.current
	logln("before click: %s" % (cur.get_script().get_global_name() if cur else "null"))
	logln("title size=%s gpos=%s anchors_ltrb=%s" % [str(cur.size), str(cur.get_global_position()), str([cur.anchor_left, cur.anchor_top, cur.anchor_right, cur.anchor_bottom])])
	# PLAY button center: pos (120,460) size (340,66)
	var pos := Vector2(290.0, 493.0)
	var cur_ts = main.current
	for c in cur_ts.get_children():
		if c is Control:
			logln("ctrl %s gpos=%s size=%s vis=%s mf=%s" % [c.get_class(), str(c.get_global_position()), str(c.get_size()), str(c.visible), str(c.mouse_filter)])
	var hit = find_hit(main, pos, null)
	if hit:
		logln("hit control at %s: %s visible=%s mouse_filter=%s script=%s"
				% [str(pos), hit.get_class(), str(hit.visible), str(hit.mouse_filter),
				(str(hit.get_script().resource_path) if hit.get_script() else "none")])
		# walk parents to find the blocker chain
		var p = hit.get_parent()
		while p and p is Control:
			logln("  parent: %s mf=%s" % [p.get_class(), str(p.mouse_filter)])
			p = p.get_parent()
	else:
		logln("no control hit at %s" % str(pos))
	if hit and hit is Button:
		hit.button_down.connect(func(): logln("BTN button_down"))
		hit.button_up.connect(func(): logln("BTN button_up"))
		hit.pressed.connect(func(): logln("BTN pressed fired"))
		hit.mouse_entered.connect(func(): logln("BTN mouse_entered"))
	var hov = main.get_viewport().gui_get_hovered_control()
	logln("hovered after motion: %s" % (hov.get_class() if hov else "null"))
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	main.get_viewport().push_input(mv)
	await get_tree().create_timer(0.2).timeout
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	main.get_viewport().push_input(ev)
	var ev2 := InputEventMouseButton.new()
	ev2.button_index = MOUSE_BUTTON_LEFT
	ev2.pressed = false
	ev2.position = pos
	ev2.global_position = pos
	main.get_viewport().push_input(ev2)
	await get_tree().create_timer(0.8).timeout
	var cur2 = main.current
	logln("after click: %s" % (cur2.get_script().get_global_name() if cur2 else "null"))
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("res://tools/_shots/after_click.png")
	logln("parent check: current.parent==main: %s, main has show_select: %s"
			% [str(main.current.get_parent() == main), str(main.has_method("show_select"))])
	main.show_select()
	await get_tree().create_timer(0.5).timeout
	var cur3 = main.current
	logln("after direct show_select(): %s" % (cur3.get_script().get_global_name() if cur3 else "null"))
	logln("done")
	get_tree().quit()
