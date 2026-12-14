extends Node
## Headless test for CalibrationScreen: inject taps at a known offset and
## verify the median offset is computed and applied to judge_offset_ms.

const CalibrationScreenScript := preload("res://game/screens/CalibrationScreen.gd")

var log_lines: Array[String] = []
func logln(s: String) -> void:
	log_lines.append(s)
	print(s)

func _ready() -> void:
	GameConfig.set_value("judge_offset_ms", 0.0)
	var c = CalibrationScreenScript.new()
	add_child(c)
	# Let _begin() start the metronome, then simulate taps at a fixed +37ms
	# after each beat by watching _beat_times grow.
	const TARGET := 37.0
	var samples := 0
	var last_beat_seen := 0
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline and samples < 8:
		await get_tree().process_frame
		var bt: Array = c._beat_times
		# Tap on each newly appended beat with a synthetic +TARGET ms error.
		while last_beat_seen < bt.size() and samples < 8:
			var idx := last_beat_seen
			last_beat_seen += 1
			if idx < c.LEAD_BEATS:
				continue
			# Simulate the tap by pushing an error directly (avoids timing the
			# real frame clock in headless mode).
			c._errors.append(TARGET)
			samples += 1
	c._finish()
	logln("suggested=%.1f (want ~%.1f)" % [c._suggested, TARGET])
	c._apply()
	logln("saved judge_offset_ms=%.1f (want ~%.1f)" % [
		float(GameConfig.get_value("judge_offset_ms", 0.0)), TARGET])
	var f := FileAccess.open("res://tools/_shots/calibration_result.txt", FileAccess.WRITE)
	for l in log_lines:
		f.store_line(l)
	f.close()
	get_tree().quit()
