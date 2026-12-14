extends Node
## Unit test: progression unlock gating. Writes results to a file (headless
## stdout is unreliable when the process is killed).

var lines: Array[String] = []

func logln(s: String) -> void:
	lines.append(s)

func _ready() -> void:
	var song := "test_song"
	# fresh state: EZ/HD open, IN/Im locked
	logln("initial EZ unlocked=%s" % str(GameConfig.is_diff_unlocked(song, "EZ")))
	logln("initial HD unlocked=%s" % str(GameConfig.is_diff_unlocked(song, "HD")))
	logln("initial IN unlocked=%s" % str(GameConfig.is_diff_unlocked(song, "IN")))
	logln("initial IM unlocked=%s" % str(GameConfig.is_diff_unlocked(song, "IM")))
	# B on HD should NOT unlock IN
	GameConfig.record_result(song, "HD", "B", 820000)
	logln("after HD-B: IN unlocked=%s" % str(GameConfig.is_diff_unlocked(song, "IN")))
	# A on HD unlocks IN
	GameConfig.record_result(song, "HD", "A", 890000)
	logln("after HD-A: IN unlocked=%s best=%s score=%d"
			% [str(GameConfig.is_diff_unlocked(song, "IN")),
			GameConfig.get_best_rank(song, "HD"), GameConfig.get_best_score(song, "HD")])
	# IM still locked until IN reaches A
	logln("after HD-A: IM unlocked=%s" % str(GameConfig.is_diff_unlocked(song, "IM")))
	GameConfig.record_result(song, "IN", "S", 950000)
	logln("after IN-S: IM unlocked=%s best=%s"
			% [str(GameConfig.is_diff_unlocked(song, "IM")),
			GameConfig.get_best_rank(song, "IN")])
	# worse rank later must not overwrite the best
	GameConfig.record_result(song, "HD", "C", 700000)
	logln("after HD-C overwrite attempt: best=%s score=%d"
			% [GameConfig.get_best_rank(song, "HD"), GameConfig.get_best_score(song, "HD")])
	# persistence: reload from disk
	GameConfig.load_settings()
	logln("after reload: HD best=%s IN unlocked=%s"
			% [GameConfig.get_best_rank(song, "HD"),
			str(GameConfig.is_diff_unlocked(song, "IN"))])
	logln("done")
	var f := FileAccess.open("res://tools/_shots/unlock_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()
