extends Node
## Global, persisted settings. Kept deliberately small and JSON-backed so it
## works identically on Windows and iOS (no platform-specific plist code).

const SETTINGS_PATH := "user://settings_endgros.json"

## Single source of truth for the on-screen edition strings. Bump VERSION on
## every release; change CODENAME only on a MAJOR version (v4->v5->v6...).
const VERSION := "4.1.2"
const CODENAME := "AURORA"

const DEFAULT_SETTINGS := {
	"repo_url": "",
	"judge_offset_ms": 0.0,
	"note_speed": 1.0,
	"effects_enabled": true,
	"show_fps": false,
	"master_volume": 0.8,
	"lane_keys": ["D", "F", "J", "K"],
}

var settings: Dictionary = {}

signal settings_changed

func _ready() -> void:
	_apply_round_font()
	load_settings()

## Global rounded typeface (Quicksand) for every control, with a system
## CJK fallback so Chinese hint strings still render.
func _apply_round_font() -> void:
	var f := load("res://assets/fonts/quicksand_medium.ttf")
	if f == null or not (f is FontFile):
		return
	var cjk := SystemFont.new()
	cjk.font_names = PackedStringArray([
		"Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "PingFang SC"])
	(f as FontFile).fallbacks = [cjk]
	var th := Theme.new()
	th.default_font = f
	get_window().theme = th

func load_settings() -> void:
	settings = DEFAULT_SETTINGS.duplicate(true)
	if FileAccess.file_exists(SETTINGS_PATH):
		var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				for k in parsed.keys():
					settings[k] = parsed[k]
	settings_changed.emit()

func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings, "  "))
		f.close()
	settings_changed.emit()

func get_value(key: String, fallback: Variant = null) -> Variant:
	return settings.get(key, fallback)

func set_value(key: String, value: Variant) -> void:
	settings[key] = value
	save_settings()

# ---------------- Progression / unlock gating ----------------

const RANK_ORDER := ["F", "C", "B", "A", "S", "V", "φ"]

func _best_key(song_id: String, diff: String) -> String:
	return "best_%s_%s" % [song_id, diff]

func get_best_rank(song_id: String, diff: String) -> String:
	return String(settings.get(_best_key(song_id, diff), ""))

func get_best_score(song_id: String, diff: String) -> int:
	return int(settings.get(_best_key(song_id, diff) + "_score", -1))

## Keep the best result per song+diff (rank first, then score as tiebreak).
func record_result(song_id: String, diff: String, rank: String, score: int) -> void:
	if song_id == "" or diff == "":
		return
	var key := _best_key(song_id, diff)
	var old_rank := get_best_rank(song_id, diff)
	var old_score := get_best_score(song_id, diff)
	var better := false
	if old_rank == "":
		better = true
	else:
		var ri := RANK_ORDER.find(rank)
		var oi := RANK_ORDER.find(old_rank)
		if ri > oi:
			better = true
		elif ri == oi and score > old_score:
			better = true
	if better:
		settings[key] = rank
		settings[key + "_score"] = score
		save_settings()

func rank_at_least(song_id: String, diff: String, min_rank: String) -> bool:
	var r := get_best_rank(song_id, diff)
	if r == "":
		return false
	return RANK_ORDER.find(r) >= RANK_ORDER.find(min_rank)

## Unlock rule: EZ/HD always open; IN opens when HD reaches A; Im opens when
## IN reaches A. Unknown difficulty names stay open.
func is_diff_unlocked(song_id: String, diff_name: String) -> bool:
	var d := diff_name.to_upper()
	if d == "IN":
		return rank_at_least(song_id, "HD", "A")
	if d == "IM":
		return rank_at_least(song_id, "IN", "A")
	return true

# ---------------- Chapter progression ----------------
## Story chapters. A chapter opens when the LAST song ("boss") of the
## previous chapter has been cleared with rank A or better on ANY difficulty.
## Songs installed locally but not listed in any chapter show up under
## FREE PLAY (always unlocked).

## Ten chapters (user). Chapters without songs yet are "coming soon":
## they stay locked until the nearest previous chapter WITH a boss song
## is cleared, so the chain never skips ahead.
const CHAPTERS := [
	{"id": "ch1", "name": "CHAPTER 1 · FIRST LIGHT", "songs": ["grrrls", "breakover"]},
	{"id": "ch2", "name": "CHAPTER 2 · NIGHTFALL", "songs": ["beethoven", "level"]},
	{"id": "ch3", "name": "CHAPTER 3 · AFTER DAWN", "songs": ["afterdawn", "rush_e"]},
	{"id": "ch4", "name": "CHAPTER 4 · NEON STORM", "songs": ["neon_overdrive"]},
	{"id": "ch5", "name": "CHAPTER 5 · CROSSFIRE", "songs": []},
	{"id": "ch6", "name": "CHAPTER 6 · DEEP ECHO", "songs": []},
	{"id": "ch7", "name": "CHAPTER 7 · SILVER WING", "songs": []},
	{"id": "ch8", "name": "CHAPTER 8 · MIDNIGHT LAB", "songs": []},
	{"id": "ch9", "name": "CHAPTER 9 · STARFALL", "songs": []},
	{"id": "ch10", "name": "CHAPTER 10 · FINALE", "songs": []},
]

## Clear-reward songs: listed inside a chapter but hidden from the song list
## until their prerequisite song has been cleared (any difficulty, any recorded
## result = "打完"). Key = reward song id, value = prerequisite song id.
const CLEAR_REWARD_SONGS := {
	"level": "beethoven",
}

## Nearest previous chapter (<= idx-1) that actually contains a boss song.
func _prev_boss_chapter(idx: int) -> int:
	var j := idx - 1
	while j >= 0 and chapter_boss_id(j) == "":
		j -= 1
	return j

func chapter_index_for_song(song_id: String) -> int:
	for i in range(CHAPTERS.size()):
		if song_id in CHAPTERS[i]["songs"]:
			return i
	return -1

func chapter_boss_id(chapter_idx: int) -> String:
	if chapter_idx < 0 or chapter_idx >= CHAPTERS.size():
		return ""
	var list: Array = CHAPTERS[chapter_idx]["songs"]
	# Clear-reward songs (e.g. Level!) are bonuses, never the chapter gate —
	# walk back to the last normal song so progression still keys on Beethoven.
	for i in range(list.size() - 1, -1, -1):
		var sid := String(list[i])
		if not CLEAR_REWARD_SONGS.has(sid):
			return sid
	return ""

func is_chapter_unlocked(idx: int) -> bool:
	if idx <= 0 or idx >= CHAPTERS.size():
		return true
	var j := _prev_boss_chapter(idx)
	if j < 0:
		return true
	var boss := chapter_boss_id(j)
	if not SongLibrary.has_song(boss):
		return true  # cannot gate on absent content
	for d in ["EZ", "HD", "IN", "IM"]:
		if rank_at_least(boss, d, "A"):
			return true
	return false

## Whether a song may appear in song select. Clear-reward songs stay invisible
## until the gate song has at least one recorded clear result.
func is_song_visible(song_id: String) -> bool:
	if not CLEAR_REWARD_SONGS.has(song_id):
		return true
	var gate: String = CLEAR_REWARD_SONGS[song_id]
	for d in ["EZ", "HD", "IN", "IM", "AT"]:
		if get_best_rank(gate, d) != "":
			return true
	return false

func chapter_unlock_hint(chapter_idx: int) -> String:
	var j := _prev_boss_chapter(chapter_idx)
	if j < 0:
		return ""
	var boss := chapter_boss_id(j)
	var boss_title := boss
	if SongLibrary.has_song(boss):
		for s in SongLibrary.all_songs():
			if String(s.get("id", "")) == boss:
				boss_title = String(s.get("title", boss))
				break
	return I18n.t("Clear %s with A or better (any difficulty) to unlock") % boss_title

## Human-readable unlock requirement for the locked button subtitle.
func unlock_hint_for(diff_name: String) -> String:
	var d := diff_name.to_upper()
	if d == "IN":
		return I18n.t("HD 达到 A 解锁")
	if d == "IM":
		return I18n.t("IN 达到 A 解锁")
	return ""
