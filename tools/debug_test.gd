extends Node
## Regression for the DEBUG window unlock logic:
## - unlock-all writes rank A for every song x difficulty, which opens every
##   chapter (boss chain), reveals clear-reward songs and unlocks IN/Im diffs
## - clear-records wipes best_* keys and restores the locked state
## Mirrors TitleScreen._on_unlock_all / _on_clear_records exactly.

var logf: FileAccess
var failures := 0

func logln(s: String) -> void:
	logf.store_line(s)
	logf.flush()

func check(ok: bool, label: String) -> void:
	logln("%s  %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		failures += 1

func snapshot_bests() -> Dictionary:
	var saved: Dictionary = {}
	for k in GameConfig.settings.keys():
		if String(k).begins_with("best_"):
			saved[k] = GameConfig.settings[k]
	return saved

func restore_bests(saved: Dictionary) -> void:
	for k in GameConfig.settings.keys():
		if String(k).begins_with("best_"):
			GameConfig.settings.erase(k)
	for k in saved.keys():
		GameConfig.settings[k] = saved[k]
	GameConfig.save_settings()

func clear_all_bests() -> int:
	var keys := []
	for k in GameConfig.settings.keys():
		if String(k).begins_with("best_"):
			keys.append(k)
	for k in keys:
		GameConfig.settings.erase(k)
	GameConfig.save_settings()
	return keys.size()

func unlock_everything() -> int:
	SongLibrary.rescan()
	var n := 0
	for s in SongLibrary.all_songs():
		var sid := String(s.get("id", ""))
		if sid == "":
			continue
		for d in ["EZ", "HD", "IN", "IM", "AT"]:
			GameConfig.record_result(sid, d, "A", 900000)
			n += 1
	return n

func all_chapters_open() -> bool:
	for i in range(GameConfig.CHAPTERS.size()):
		if not GameConfig.is_chapter_unlocked(i):
			return false
	return true

func all_songs_visible() -> bool:
	for s in SongLibrary.all_songs():
		if not GameConfig.is_song_visible(String(s.get("id", ""))):
			return false
	return true

func _ready() -> void:
	logf = FileAccess.open("res://tools/_shots/debug_result.txt", FileAccess.WRITE)
	await get_tree().process_frame
	SongLibrary.rescan()
	var song_count := SongLibrary.all_songs().size()
	check(song_count >= 9, "song library has content (%d songs)" % song_count)

	var saved := snapshot_bests()

	# --- locked baseline ---
	var wiped := clear_all_bests()
	check(wiped >= 0, "baseline: records wiped (%d)" % wiped)
	check(not GameConfig.is_song_visible("level"), "level hidden before unlock")
	check(not GameConfig.is_chapter_unlocked(1), "ch2 locked before unlock")
	check(not GameConfig.is_chapter_unlocked(2), "ch3 locked before unlock")
	check(not GameConfig.is_chapter_unlocked(3), "ch4 locked before unlock")
	check(not GameConfig.is_diff_unlocked("grrrls", "IN"), "IN locked before unlock")
	check(not GameConfig.is_diff_unlocked("grrrls", "IM"), "Im locked before unlock")

	# --- unlock everything (same logic as the DEBUG button) ---
	var n := unlock_everything()
	check(n == song_count * 5, "unlock wrote %d records (%d songs x 5)" % [n, song_count])
	check(all_chapters_open(), "all chapters unlocked")
	check(all_songs_visible(), "all songs visible (incl. clear-reward)")
	check(GameConfig.is_song_visible("level"), "level revealed after unlock")
	check(GameConfig.is_diff_unlocked("grrrls", "IN"), "IN unlocked after unlock")
	check(GameConfig.is_diff_unlocked("grrrls", "IM"), "Im unlocked after unlock")
	check(GameConfig.is_chapter_unlocked(3), "ch4 open via rush_e2 A")

	# --- clear records restores the locks ---
	var removed := clear_all_bests()
	check(removed == n * 2, "clear removed exactly the written keys (%d = rank+score x %d)" % [removed, n])
	check(not GameConfig.is_song_visible("level"), "level hidden again after clear")
	check(not GameConfig.is_chapter_unlocked(2), "ch3 locked again after clear")
	check(not GameConfig.is_diff_unlocked("grrrls", "IM"), "Im locked again after clear")

	restore_bests(saved)

	# --- title 10-tap debug entry logic ---
	var st: Array = [0, 0]
	var opened := false
	for i in range(9):
		if TitleScreen.title_tap_step(st, 1000 + i * 200):
			opened = true
	check(not opened, "debug not opened before 10 taps")
	check(int(st[0]) == 9, "9 taps counted")
	if TitleScreen.title_tap_step(st, 1000 + 9 * 200):
		opened = true
	check(opened, "debug opens on the 10th tap")
	check(int(st[0]) == 0, "tap counter resets after opening")

	# Tap timeout resets the counter.
	var st2: Array = [0, 0]
	for i in range(5):
		TitleScreen.title_tap_step(st2, 5000 + i * 100)
	check(int(st2[0]) == 5, "5 quick taps counted")
	TitleScreen.title_tap_step(st2, 5000 + 5 * 100 + 3000)  # > 2500ms gap
	check(int(st2[0]) == 1, "tap streak resets after timeout")

	logln("debug_test failures=%d" % failures)
	get_tree().quit()
