extends Node
## Chapter system headless test. Writes results to tools/_chapter_test.txt.

const OUT := "res://tools/_chapter_test.txt"

func _ready() -> void:
	var lines: Array[String] = []
	# 1. baseline: chapter 1 unlocked, later chapters locked (no records)
	lines.append("ch0 unlocked=%s" % str(GameConfig.is_chapter_unlocked(0)))
	lines.append("ch1 unlocked=%s" % str(GameConfig.is_chapter_unlocked(1)))
	lines.append("ch2 unlocked=%s" % str(GameConfig.is_chapter_unlocked(2)))
	lines.append("ch1 hint=%s" % GameConfig.chapter_unlock_hint(1))
	# 2. boss gate: give breakover an A on HD (in-memory only, not saved)
	GameConfig.settings["best_breakover_HD"] = "A"
	GameConfig.settings["best_breakover_HD_score"] = 800000
	lines.append("after breakover A -> ch1 unlocked=%s" % str(GameConfig.is_chapter_unlocked(1)))
	lines.append("after breakover A -> ch2 unlocked=%s" % str(GameConfig.is_chapter_unlocked(2)))
	# downgrade to B: gate must close again
	GameConfig.settings["best_breakover_HD"] = "B"
	lines.append("breakover B -> ch1 unlocked=%s" % str(GameConfig.is_chapter_unlocked(1)))
	GameConfig.settings["best_breakover_HD"] = "A"
	# 3. chapter membership
	lines.append("grrrls chapter=%d" % GameConfig.chapter_index_for_song("grrrls"))
	lines.append("afterdawn chapter=%d" % GameConfig.chapter_index_for_song("afterdawn"))
	lines.append("demo chapter=%d" % GameConfig.chapter_index_for_song("neon_overdrive"))
	lines.append("boss of ch2=%s" % GameConfig.chapter_boss_id(1))
	# 4. song select builds chapter rows
	var sel: Control = load("res://game/screens/SongSelectScreen.gd").new()
	get_tree().root.add_child.call_deferred(sel)
	await get_tree().process_frame
	await get_tree().process_frame
	var kinds := {}
	for r in sel.rows:
		var k := String(r.get("kind", "?"))
		kinds[k] = int(kinds.get(k, 0)) + 1
	var texts: Array[String] = []
	if sel.item_list != null:
		for i in range(sel.item_list.item_count):
			var kind := "?"
			if i < sel.rows.size():
				kind = String(sel.rows[i].get("kind", "?"))
			texts.append("%d[%s] %s" % [i, kind, sel.item_list.get_item_text(i)])
	else:
		texts.append("(item_list not initialized in headless run)")
	lines.append("rows kinds=%s items=%d" % [str(kinds), sel.item_list.item_count if sel.item_list != null else -1])
	lines.append("list:\n  " + "\n  ".join(texts))
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()
