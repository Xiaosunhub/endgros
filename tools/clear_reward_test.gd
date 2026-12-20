extends Node
## Regression for the Chapter 2 clear-reward song (Level!):
## - hidden until Beethoven's Blessing has any recorded clear
## - never leaks into FREE PLAY
## - Chapter 2 boss stays Beethoven (so Chapter 3 unlock is unchanged)
## - the level pack loads with EZ6/HD9/IN15/Im17

var logf: FileAccess
var failures := 0

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func check(ok: bool, label: String) -> void:
	logln("%s  %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		failures += 1

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/clear_reward_result.txt", FileAccess.WRITE)
	await get_tree().process_frame

	# Snapshot the affected settings so we restore them at the end.
	var saved: Dictionary = {}
	for d in ["EZ", "HD", "IN", "IM", "AT"]:
		var k := "best_beethoven_%s" % d
		saved[k] = GameConfig.settings.get(k, null)
		saved[k + "_score"] = GameConfig.settings.get(k + "_score", null)

	# --- chapter wiring ---
	check(GameConfig.chapter_index_for_song("level") == 1, "level is in chapter 2")
	check(GameConfig.chapter_boss_id(1) == "beethoven", "ch2 boss stays beethoven (not level)")
	check(GameConfig.CLEAR_REWARD_SONGS.has("level"), "level is a clear-reward song")
	check(String(GameConfig.CLEAR_REWARD_SONGS["level"]) == "beethoven", "level gated by beethoven")

	# --- reset any beethoven clears, then check hidden ---
	for d in ["EZ", "HD", "IN", "IM", "AT"]:
		GameConfig.settings.erase("best_beethoven_%s" % d)
		GameConfig.settings.erase("best_beethoven_%s_score" % d)
	check(not GameConfig.is_song_visible("level"), "level hidden before beethoven cleared")
	check(GameConfig.is_song_visible("beethoven"), "beethoven itself always visible")
	check(GameConfig.is_song_visible("grrrls"), "normal song always visible")
	check(GameConfig.is_song_visible("djtiton"), "free-play song always visible")

	# A clear on ANY difficulty reveals it.
	GameConfig.record_result("beethoven", "EZ", "C", 700000)
	check(GameConfig.is_song_visible("level"), "level shown after beethoven EZ clear")

	# Restore saved settings.
	for k in saved.keys():
		if saved[k] == null:
			GameConfig.settings.erase(k)
		else:
			GameConfig.settings[k] = saved[k]
	GameConfig.save_settings()

	# --- pack integrity / difficulties ---
	SongLibrary.rescan()
	var found := false
	for s in SongLibrary.all_songs():
		if String(s.get("id", "")) == "level":
			found = true
			var diffs: Array = s.get("difficulties", [])
			var names := []
			var levels := []
			for d in diffs:
				names.append(String(d.get("name", "")))
				levels.append(int(d.get("level", -1)))
			logln("diffs=%s levels=%s title=%s artist=%s" % [
				str(names), str(levels), String(s.get("title", "?")), String(s.get("artist", "?"))])
			check(names == ["EZ", "HD", "IN", "Im"], "level difficulties EZ/HD/IN/Im")
			check(levels == [6, 9, 15, 17], "level values 6/9/15/17")
			break
	check(found, "level pack discovered by SongLibrary")

	logln("clear_reward_test failures=%d" % failures)
	get_tree().quit()
