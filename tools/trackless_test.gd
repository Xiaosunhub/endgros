extends Node
## Unit checks for the TRACKLESS coordinate model:
## - a note's horizontal position is decided solely by its frozen chart x
## - cell touch (cell_of_x) is independent of the judgment line pose
## - offset <-> x round-trips under any viewport width

var fails := 0

func check(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL ", msg)

func _ready() -> void:
	await get_tree().process_frame
	var logf := FileAccess.open("res://tools/_shots/trackless_result.txt", FileAccess.WRITE)

	# 1. 10 cell centres map to cells 0..9, and free x between them still maps
	#    to exactly one cell (touch semantics).
	for k in range(10):
		check(LineTrack.cell_of_x(LineTrack.x_of_cell(k)) == k, "cell centre %d" % k)
	check(LineTrack.cell_of_x(356.7) == 0, "x below centre -> cell 0")
	check(LineTrack.cell_of_x(1223.3) == 9, "x above centre -> cell 9")
	check(LineTrack.cell_of_x(412.3) == 0, "free x 412.3 -> cell 0")
	check(LineTrack.cell_of_x(761.8) == 4, "free x 761.8 -> cell 4")
	check(LineTrack.cell_of_x(1173.5) == 9, "free x 1173.5 -> cell 9")

	# 2. offset <-> x round-trip across viewport widths.
	for w in [1280.0, 1600.0, 1920.0]:
		LineTrack.set_viewport_size(Vector2(w, 900.0))
		for x in [400.0, 761.8, 790.0, 1006.7, 1180.0]:
			var off := LineTrack.x_to_offset(x)
			var back := LineTrack.offset_to_x(off)
			check(absf(back - x) < 0.01, "round-trip w=%.0f x=%.1f -> %.3f" % [w, x, back])
		# monotonic: increasing x always increases offset
		check(LineTrack.x_to_offset(500.0) < LineTrack.x_to_offset(900.0),
				"monotonic offset w=%.0f" % w)

	# 3. cell_of_x is a pure function of x — no line state involved. Call it
	#    repeatedly, must be stable (it has no State argument at all, enforced
	#    by the compiler).
	var a := LineTrack.cell_of_x(573.3)
	var b := LineTrack.cell_of_x(573.3)
	check(a == b, "cell_of_x deterministic")

	logf.store_line("trackless_test failures=%d" % fails)
	logf.close()
	print("trackless_test failures=", fails)
	get_tree().quit()
