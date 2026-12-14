extends Node

func _ready() -> void:
	var lines: Array[String] = []
	# Case 1: all perfect -> 1000000
	var j := EndJudge.new(100)
	for i in range(100):
		j.register(EndJudge.Grade.PERFECT)
	lines.append("all_perfect score=%d combo=%d" % [j.score(), j.max_combo])

	# Case 2: 50 notes judged, combo breaks in middle (max 25) all perfect hits
	var j2 := EndJudge.new(100)
	for i in range(25):
		j2.register(EndJudge.Grade.PERFECT)
	j2.register(EndJudge.Grade.MISS)
	for i in range(24):
		j2.register(EndJudge.Grade.PERFECT)
	# remaining 50 notes unjudged (missed silently? judge them as miss to finish)
	lines.append("mid_break score=%d acc=%.2f max_combo=%d" % [j2.score(), j2.accuracy(), j2.max_combo])

	# Case 3: all good
	var j3 := EndJudge.new(100)
	for i in range(100):
		j3.register(EndJudge.Grade.GOOD)
	lines.append("all_good score=%d acc=%.2f" % [j3.score(), j3.accuracy()])

	var f := FileAccess.open("res://tools/_shots/score_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()
