extends Node
## i18n regression: English passthrough, zh translation, placeholder
## preservation, language persistence, signal emission, and fallback.
## Restores the original language at the end so it does not pollute others.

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
	logf = FileAccess.open("res://tools/_shots/i18n_result.txt", FileAccess.WRITE)
	await get_tree().process_frame

	var original := I18n.language

	# English passthrough (key is returned verbatim).
	I18n.set_language(I18n.LANG_EN)
	check(I18n.t("PLAY") == "PLAY", "en passthrough: PLAY")
	check(I18n.t("NO SUCH KEY") == "NO SUCH KEY", "en fallback unknown key")

	# Chinese translation.
	I18n.set_language(I18n.LANG_ZH)
	check(I18n.t("▶   PLAY") == "▶   开始游戏", "zh: PLAY -> 开始游戏")
	check(I18n.t("S E T T I N G S") == "设 置", "zh: SETTINGS -> 设置")
	check(I18n.t("SONG  SELECT") == "选 曲", "zh: SONG SELECT -> 选曲")
	check(I18n.t("NEW BEST") == "新纪录", "zh: NEW BEST -> 新纪录")

	# Placeholder preservation: format after translation still works.
	var s1: String = I18n.t("Found %d songs. Click Download all.") % 7
	check(s1 == "找到 7 首歌曲，点击下载全部。", "zh placeholder %d: " + s1)
	var s2: String = I18n.t("CHORD x%d") % 3
	check(s2 == "同押 x3", "zh placeholder chord: " + s2)

	# Unknown key still falls back to the English source in zh mode.
	check(I18n.t("PERFECT") == "PERFECT", "zh fallback unknown key")

	# Persistence: setting file remembers the language.
	check(String(GameConfig.get_value("language", "")) == I18n.LANG_ZH,
			"language persisted to GameConfig")

	# Signal fires on change.
	var fired := [0]
	var cb := func() -> void: fired[0] += 1
	I18n.language_changed.connect(cb)
	I18n.set_language(I18n.LANG_EN)
	check(fired[0] == 1, "language_changed emitted once")
	I18n.language_changed.disconnect(cb)

	# Restore original language.
	I18n.set_language(original)
	logln("failures=%d" % failures)
	get_tree().quit()
