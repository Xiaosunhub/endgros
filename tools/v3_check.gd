extends Node
## v3.0 verification: demo (ch4 boss) now exposes a full difficulty ladder,
## and best-score badges render on the difficulty buttons after a saved result.

const SongSelectScript := preload("res://game/screens/SongSelectScreen.gd")

var lines: Array[String] = []
func logln(s: String) -> void:
	lines.append(s)
	print(s)

func _ready() -> void:
	# Seed a fake best result so the badge path is exercised.
	GameConfig.record_result("neon_overdrive", "EZ", "S", 912345)

	var sel = SongSelectScript.new()
	add_child(sel)
	sel._show_list(3)  # chapter 4 = NEON STORM, contains neon_overdrive/demo
	await get_tree().process_frame
	logln("ch4 rows=%d (want 1: neon_overdrive)" % sel.item_list.item_count)
	if sel.item_list.item_count > 0:
		sel._on_item_selected(0)
		await get_tree().process_frame
		var names: Array[String] = []
		for c in sel.diff_box.get_children():
			if c is Button:
				names.append(c.text)
		logln("diff buttons=%d (want 5)" % names.size())
		for t in names:
			logln("  " + t.replace("\n", " "))
		var joined := " ".join(names)
		for d in ["EZ", "HD", "IN", "Im", "AT"]:
			logln("has %s=%s" % [d, str(joined.contains(d))])
		# Badge is a child Label of the EZ button, not part of button.text.
		var badge_text := ""
		for c in sel.diff_box.get_children():
			if c is Button and c.text.begins_with("EZ"):
				for ch in c.get_children():
					if ch is Label:
						badge_text = ch.text
		logln("EZ badge label='%s' (want contains 912345)" % badge_text)
		logln("badge shows score=%s" % str(badge_text.contains("912345")))
	var f := FileAccess.open("res://tools/_shots/v3_check.txt", FileAccess.WRITE)
	for l in lines:
		f.store_line(l)
	f.close()
	get_tree().quit()
