extends Node
## Drives the tutorial through every step with synthetic keyboard AND mouse
## input, including the fail->retry path, and writes results to a file
## (stdout buffering loses lines in headless runs).

const OUT := "res://tools/_tutorial_test.txt"
var failures := 0

func _log(line: String) -> void:
	var f := FileAccess.open(OUT, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(OUT, FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line(line)
		f.close()

func _check(cond: bool, label: String) -> void:
	if not cond:
		failures += 1
	_log(("PASS " if cond else "FAIL ") + label)

func _key(code: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _mouse(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = pos
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _swipe(pos: Vector2) -> void:
	_mouse(pos, true)
	await get_tree().process_frame
	for i in range(4):
		var mv := InputEventMouseMotion.new()
		mv.position = pos + Vector2(30.0 * float(i + 1), 4.0)
		mv.relative = Vector2(30.0, 4.0)
		Input.parse_input_event(mv)
		await get_tree().process_frame
	_mouse(pos + Vector2(120, 16), false)

func _until_in_window(tut: Node) -> bool:
	var g := 0
	while g < 900:
		if tut.step_done:
			return false
		if absf(tut.t - tut.NOTE_T) <= tut.WINDOW:
			return true
		await get_tree().process_frame
		g += 1
	return false

func _spin_until_done(tut: Node, frames: int) -> void:
	var g := 0
	while not tut.step_done and g < frames:
		await get_tree().process_frame
		g += 1

func _ready() -> void:
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	if f != null:
		f.close()
	await get_tree().process_frame

	# ---------------- Phase A: keyboard + fail/retry ----------------
	var tut := TutorialScreen.new()
	add_child(tut)
	var fin_a := [0]
	tut.finished.connect(func() -> void: fin_a[0] += 1)
	await get_tree().create_timer(0.1).timeout
	_check(tut.step == 0, "A0 welcome step")
	_key(KEY_1, true)
	await get_tree().process_frame
	_key(KEY_1, false)
	await get_tree().create_timer(0.7).timeout
	_check(tut.step == 1, "A1 tap step entered")

	# deliberate miss: wait past the window, no input
	var g := 0
	while not tut.step_done and g < 900:
		await get_tree().process_frame
		g += 1
	_check(tut.step_done and tut._failed, "A2 miss triggers fail")
	await get_tree().create_timer(1.0).timeout
	_check(tut.step == 1 and not tut.step_done, "A3 miss retries SAME step")

	if await _until_in_window(tut):
		_key(KEY_3, true)
		await get_tree().process_frame
		_key(KEY_3, false)
	await get_tree().create_timer(0.1).timeout
	_check(tut.step_done and not tut._failed, "A4 tap success on retry")
	await get_tree().create_timer(1.4).timeout
	_check(tut.step == 2, "A5 drag step entered")

	# DRAG keyboard: hold key down through the window
	if await _until_in_window(tut):
		_key(KEY_3, true)
	await _spin_until_done(tut, 300)
	_key(KEY_3, false)
	_check(tut.step_done and not tut._failed, "A6 drag keyboard success")
	await get_tree().create_timer(1.4).timeout
	_check(tut.step == 3, "A7 flick step entered")

	# FLICK keyboard: a key press must NOT pass the step anymore — it only
	# shows a hint. The step advances via a real pointer swipe instead.
	if await _until_in_window(tut):
		_key(KEY_3, true)
		await get_tree().process_frame
		_key(KEY_3, false)
	await get_tree().create_timer(0.1).timeout
	_check(not tut.step_done, "A8 flick key press does NOT pass (swipe required)")
	# Advance with a mouse swipe; retry across windows (the key press above
	# may consume the first one and the step may miss -> auto retry).
	var sw_tries := 0
	while not tut.step_done and sw_tries < 4:
		if await _until_in_window(tut):
			await _swipe(Vector2(640, 700))
		sw_tries += 1
		await get_tree().create_timer(0.05).timeout
	await get_tree().create_timer(0.1).timeout
	_check(tut.step_done and not tut._failed, "A8b flick swipe passes")
	await get_tree().create_timer(1.4).timeout
	_check(tut.step == 4, "A9 hold step entered")

	# HOLD keyboard: press and KEEP held until success, release after
	if await _until_in_window(tut):
		_log("A10 press at t=%.0f" % tut.t)
		_key(KEY_3, true)
	await _spin_until_done(tut, 600)
	_log("A10 state: done=%s failed=%s hold_start=%.0f t=%.0f step=%d" % [
		str(tut.step_done), str(tut._failed), tut.hold_start, tut.t, tut.step])
	_check(tut.step_done and not tut._failed, "A10 hold keyboard success")
	_key(KEY_3, false)
	await get_tree().create_timer(0.2).timeout
	_check(tut.step == 4, "A11 no false LOST after success")
	await get_tree().create_timer(1.4).timeout
	_check(tut.step == 5, "A11b chord step entered")
	if await _until_in_window(tut):
		_key(KEY_3, true)
		_key(KEY_6, true)
		await get_tree().process_frame
		_key(KEY_3, false)
		_key(KEY_6, false)
	await get_tree().create_timer(0.15).timeout
	_check(tut.step_done and not tut._failed, "A11c chord via two keys")
	await get_tree().create_timer(1.4).timeout
	_check(fin_a[0] == 1, "A12 tutorial finished emitted once")
	tut.queue_free()
	await get_tree().process_frame

	# ---------------- Phase B: mouse/touch only ----------------
	var t2 := TutorialScreen.new()
	add_child(t2)
	var fin_b := [0]
	t2.finished.connect(func() -> void: fin_b[0] += 1)
	await get_tree().create_timer(0.1).timeout
	_mouse(Vector2(300, 300), true)
	await get_tree().process_frame
	_mouse(Vector2(300, 300), false)
	await get_tree().create_timer(0.7).timeout
	_check(t2.step == 1, "B1 welcome via mouse")

	if await _until_in_window(t2):
		_mouse(Vector2(640, 700), true)
		await get_tree().process_frame
		_mouse(Vector2(640, 700), false)
	await get_tree().create_timer(0.1).timeout
	_check(t2.step_done and not t2._failed, "B2 tap via mouse")
	await get_tree().create_timer(1.4).timeout
	_check(t2.step == 2, "B3 drag step (mouse)")

	# DRAG mouse: hold button down through the window
	if await _until_in_window(t2):
		_mouse(Vector2(640, 700), true)
	await _spin_until_done(t2, 300)
	_mouse(Vector2(640, 700), false)
	_check(t2.step_done and not t2._failed, "B4 drag via mouse hold")
	await get_tree().create_timer(1.4).timeout
	_check(t2.step == 3, "B5 flick step (mouse)")

	# FLICK mouse swipe
	if await _until_in_window(t2):
		await _swipe(Vector2(640, 700))
	await get_tree().create_timer(0.1).timeout
	_check(t2.step_done and not t2._failed, "B6 flick via swipe")
	await get_tree().create_timer(1.4).timeout
	_check(t2.step == 4, "B7 hold step (mouse)")

	# HOLD mouse: press and keep down until success
	if await _until_in_window(t2):
		_mouse(Vector2(640, 700), true)
	await _spin_until_done(t2, 600)
	_check(t2.step_done and not t2._failed, "B8 hold via mouse")
	_mouse(Vector2(640, 700), false)
	await get_tree().create_timer(0.2).timeout
	_check(t2.step == 4, "B9 no false LOST after mouse hold success")
	await get_tree().create_timer(1.4).timeout
	_check(t2.step == 5, "B9b chord step entered (mouse run)")
	# CHORD is keyboard-only by design; drive two keys here.
	if await _until_in_window(t2):
		_key(KEY_2, true)
		_key(KEY_7, true)
		await get_tree().process_frame
		_key(KEY_2, false)
		_key(KEY_7, false)
	await get_tree().create_timer(0.15).timeout
	_check(t2.step_done and not t2._failed, "B9c chord via two keys")
	await get_tree().create_timer(1.4).timeout
	_check(fin_b[0] == 1, "B10 tutorial finished emitted once")
	t2.queue_free()
	await get_tree().process_frame

	_log("SUMMARY failures=%d" % failures)
	get_tree().quit()
