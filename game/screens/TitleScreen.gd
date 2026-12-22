class_name TitleScreen
extends Control
## Title screen plus GitHub library setup panel.

const UiFxScene := preload("res://game/ui/UiFx.gd")
const ScanShader := preload("res://game/ui/scanlines.gdshader")
const UiKit := preload("res://game/ui/UiKit.gd")
## Pre-filled so a fresh install can fetch the song library without typing.
const DEFAULT_REPO_URL := "https://api.github.com/repos/Xiaosunhub/endgros-songs/contents"

var lib_panel: Control
var status_label: Label
var url_edit: LineEdit
var title_label: Label
var debug_panel: Control
var dbg_info: Label
var dbg_status: Label
## Debug entry: tap the ENDGROS title 10 times within the window below.
## No visible button on purpose — the debug window stays hidden in normal play.
var _tap_state: Array = [0, 0]  # [tap_count, last_tap_ms]
const TITLE_TAP_WINDOW_MS := 2500
const TITLE_TAP_NEEDED := 10
var _glitch_cd := 2.0
var _glitch_flash := 0.0
var _t := 0.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var fx: Node2D = UiFxScene.new()
	add_child(fx)
	# v3.0 ambience: rotating judgment rings behind the logo.
	add_child(TitleFx.new())

	title_label = UiKit.title_label("E N D G R O S", 132, Color(0.7, 0.95, 1.0))
	title_label.position = Vector2(110, 170)
	title_label.pivot_offset = title_label.size * 0.5
	add_child(title_label)

	var tag := UiKit.title_label(I18n.t("— R H Y T H M  O F  T H E  E N D —"), 22, Color(1.0, 0.45, 0.75), false)
	tag.position = Vector2(118, 330)
	add_child(tag)

	# Edition badge (tilted neon chip). Version + codename come from GameConfig.
	var badge := Panel.new()
	badge.position = Vector2(get_viewport_rect().size.x - 330.0, 96.0)
	badge.size = Vector2(230.0, 56.0)
	badge.rotation = -0.09
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(1.0, 0.42, 0.72, 0.16)
	bsb.set_border_width_all(2)
	bsb.border_color = Color(1.0, 0.55, 0.8, 0.85)
	bsb.set_corner_radius_all(10)
	badge.add_theme_stylebox_override("panel", bsb)
	var blabel := Label.new()
	blabel.text = "✦  v%s  %s" % [GameConfig.VERSION, GameConfig.CODENAME]
	blabel.set_anchors_preset(Control.PRESET_FULL_RECT)
	blabel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blabel.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	blabel.add_theme_font_size_override("font_size", 24)
	blabel.add_theme_color_override("font_color", Color(1.0, 0.72, 0.88))
	blabel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(blabel)
	add_child(badge)

	var sub := UiKit.title_label(I18n.t("TEN KEYS 1-0  /  MOVING JUDGMENT LINE  /  NO MERCY"), 24, Color(0.55, 0.72, 0.95), false)
	sub.position = Vector2(118, 372)
	add_child(sub)

	var play := UiKit.menu_button(I18n.t("▶   PLAY"), _on_play)
	play.position = Vector2(120, 400)
	play.size = Vector2(340, 66)
	add_child(play)

	var lib := UiKit.menu_button(I18n.t("≡   SONG LIBRARY"), _on_library)
	lib.position = Vector2(120, 474)
	lib.size = Vector2(340, 66)
	add_child(lib)

	var tut := UiKit.menu_button(I18n.t("?   TUTORIAL"), _on_tutorial)
	tut.position = Vector2(120, 548)
	tut.size = Vector2(340, 66)
	add_child(tut)

	# Chart building is NOT part of Endgros. It ships as a separate helper
	# program (endgros_charts_builder.exe); no in-game entry point.
	var settings := UiKit.menu_button(I18n.t("⚙   SETTINGS"), _on_settings)
	settings.position = Vector2(120, 622)
	settings.size = Vector2(340, 66)
	add_child(settings)

	var quit := UiKit.menu_button(I18n.t("✕   QUIT"), _on_quit)
	quit.position = Vector2(120, 696)
	quit.size = Vector2(340, 66)
	add_child(quit)

	var hint := Label.new()
	hint.text = I18n.t("KEYBOARD  1 2 3 4 5 6 7 8 9 0      TAP / DRAG / FLICK ON THE LINE")
	hint.position = Vector2(36.0, get_viewport_rect().size.y - 40.0)
	hint.add_theme_font_size_override("font_size", 18)
	hint.add_theme_color_override("font_color", Color(0.45, 0.55, 0.75))
	add_child(hint)

	var ver := Label.new()
	ver.text = I18n.t("Endgros  v%s  ·  TEN KEYS 1-0") % GameConfig.VERSION
	ver.position = Vector2(get_viewport_rect().size.x - 300.0,
			get_viewport_rect().size.y - 40.0)
	ver.add_theme_font_size_override("font_size", 18)
	ver.add_theme_color_override("font_color", Color(0.45, 0.55, 0.75))
	add_child(ver)

	# Debug window is opened by tapping the title 10 times (see _on_title_tap).
	# Make the title itself receive mouse/touch input for that gesture.
	title_label.mouse_filter = Control.MOUSE_FILTER_STOP
	title_label.gui_input.connect(_on_title_gui_input)

	_build_library_panel()
	_build_debug_panel()
	_add_scanlines()
	UiKit.fade_in(self, 0.4)

func _process(delta: float) -> void:
	if title_label == null:
		return
	_t += delta
	var breathe := 1.0 + 0.012 * sin(_t * 1.5)
	title_label.scale = Vector2(breathe, breathe)
	_glitch_cd -= delta
	if _glitch_cd <= 0.0:
		_glitch_cd = randf_range(1.2, 3.5)
		_glitch_flash = 0.12
		title_label.position.x = 110.0 + randf_range(-4.0, 4.0)
	if _glitch_flash > 0.0:
		_glitch_flash -= delta
		var c := Color(1.0, 0.3, 0.6) if randf() > 0.5 else Color(0.3, 0.8, 1.0)
		title_label.modulate = Color(c.r, c.g, c.b, randf_range(0.55, 1.0))
		if _glitch_flash <= 0.0:
			title_label.position.x = 110.0
			title_label.modulate = Color.WHITE

func _add_scanlines() -> void:
	var cr := ColorRect.new()
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = ScanShader
	cr.material = mat
	add_child(cr)

func _button(text: String, x: float, y: float, w: float, h: float, cb: Callable, parent: Control = self) -> Button:
	var b := Button.new()
	b.text = text
	b.position = Vector2(x, y)
	b.size = Vector2(w, h)
	b.add_theme_font_size_override("font_size", 26)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _build_library_panel() -> void:
	lib_panel = Control.new()
	lib_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	lib_panel.visible = false
	add_child(lib_panel)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.02, 0.06, 0.96)
	lib_panel.add_child(dim)

	var fx: Node2D = UiFxScene.new()
	fx.modulate = Color(0.5, 0.5, 0.6, 0.5)
	lib_panel.add_child(fx)

	var head := UiKit.title_label(I18n.t("GITHUB  SONG  LIBRARY"), 46, Color(0.7, 0.95, 1.0))
	head.position = Vector2(130, 110)
	lib_panel.add_child(head)

	var info := Label.new()
	info.text = I18n.t("Default song library is ready. Click Fetch index, then Download all.\nPaste another repo's api.github.com/.../contents URL to switch sources.")
	info.position = Vector2(132, 190)
	info.add_theme_font_size_override("font_size", 20)
	info.add_theme_color_override("font_color", Color(0.6, 0.7, 0.9))
	lib_panel.add_child(info)

	url_edit = LineEdit.new()
	url_edit.position = Vector2(132, 285)
	url_edit.size = Vector2(1000, 56)
	url_edit.placeholder_text = I18n.t("Base URL ending with /")
	var saved_url := String(GameConfig.get_value("repo_url", ""))
	url_edit.text = saved_url if saved_url != "" else DEFAULT_REPO_URL
	url_edit.add_theme_font_size_override("font_size", 22)
	lib_panel.add_child(url_edit)

	var b_save := UiKit.menu_button(I18n.t("Save"), _on_save, 24)
	b_save.position = Vector2(132, 372)
	b_save.size = Vector2(200, 54)
	lib_panel.add_child(b_save)
	var b_fetch := UiKit.menu_button(I18n.t("Fetch index"), _on_fetch, 24)
	b_fetch.position = Vector2(352, 372)
	b_fetch.size = Vector2(200, 54)
	lib_panel.add_child(b_fetch)
	var b_dl := UiKit.menu_button(I18n.t("Download all"), _on_download, 24)
	b_dl.position = Vector2(572, 372)
	b_dl.size = Vector2(220, 54)
	lib_panel.add_child(b_dl)
	var b_back := UiKit.menu_button(I18n.t("◀  Back"), _on_library_back, 24)
	b_back.position = Vector2(132, 446)
	b_back.size = Vector2(200, 54)
	lib_panel.add_child(b_back)

	status_label = Label.new()
	status_label.position = Vector2(132, 545)
	status_label.size = Vector2(1100, 240)
	status_label.add_theme_font_size_override("font_size", 22)
	status_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.75))
	lib_panel.add_child(status_label)

func _build_debug_panel() -> void:
	debug_panel = Control.new()
	debug_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	debug_panel.visible = false
	add_child(debug_panel)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.05, 0.0, 0.02, 0.96)
	debug_panel.add_child(dim)

	var head := UiKit.title_label(I18n.t("DEBUG  MODE"), 46, Color(1.0, 0.8, 0.35))
	head.position = Vector2(130, 110)
	debug_panel.add_child(head)

	var info := Label.new()
	info.text = I18n.t("Development tools. UNLOCK writes rank A records for every song and difficulty,\nwhich opens all chapters, hidden songs and locked difficulties. CLEAR restores the locks.")
	info.position = Vector2(132, 190)
	info.add_theme_font_size_override("font_size", 20)
	info.add_theme_color_override("font_color", Color(0.75, 0.65, 0.45))
	debug_panel.add_child(info)

	dbg_info = Label.new()
	dbg_info.position = Vector2(132, 268)
	dbg_info.add_theme_font_size_override("font_size", 22)
	dbg_info.add_theme_color_override("font_color", Color(0.6, 0.7, 0.9))
	debug_panel.add_child(dbg_info)

	var b_unlock := UiKit.menu_button(I18n.t("UNLOCK  EVERYTHING"), _on_unlock_all, 24)
	b_unlock.position = Vector2(132, 340)
	b_unlock.size = Vector2(420, 58)
	debug_panel.add_child(b_unlock)

	var b_clear := UiKit.menu_button(I18n.t("CLEAR  ALL  RECORDS"), _on_clear_records, 24)
	b_clear.position = Vector2(132, 414)
	b_clear.size = Vector2(420, 58)
	debug_panel.add_child(b_clear)

	var b_back := UiKit.menu_button(I18n.t("◀  Back"), _on_debug_back, 24)
	b_back.position = Vector2(132, 488)
	b_back.size = Vector2(200, 54)
	debug_panel.add_child(b_back)

	dbg_status = Label.new()
	dbg_status.position = Vector2(132, 570)
	dbg_status.size = Vector2(1100, 120)
	dbg_status.add_theme_font_size_override("font_size", 22)
	dbg_status.add_theme_color_override("font_color", Color(0.55, 1.0, 0.75))
	debug_panel.add_child(dbg_status)

## Pure tap-step logic, kept static so headless tests can call it directly.
## state = [tap_count, last_tap_ms]; returns true exactly when the threshold
## is reached (and resets the counter).
static func title_tap_step(state: Array, now_ms: int) -> bool:
	if now_ms - int(state[1]) > TITLE_TAP_WINDOW_MS:
		state[0] = 0
	state[1] = now_ms
	state[0] = int(state[0]) + 1
	if int(state[0]) >= TITLE_TAP_NEEDED:
		state[0] = 0
		return true
	return false

func _on_title_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) and not (event is InputEventScreenTouch):
		return
	var pressed := false
	if event is InputEventMouseButton:
		pressed = event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	else:
		pressed = event.pressed
	if not pressed:
		return
	if title_tap_step(_tap_state, Time.get_ticks_msec()):
		_on_debug()

func _on_debug() -> void:
	SongLibrary.rescan()
	_refresh_debug_info()
	dbg_status.text = ""
	debug_panel.visible = true
	UiKit.fade_in(debug_panel, 0.25)

func _on_debug_back() -> void:
	debug_panel.visible = false

func _count_rank_records() -> int:
	var rec := 0
	for k in GameConfig.settings.keys():
		var ks := String(k)
		if ks.begins_with("best_") and not ks.ends_with("_score"):
			rec += 1
	return rec

func _refresh_debug_info() -> void:
	var songs := SongLibrary.all_songs().size()
	dbg_info.text = I18n.t("Songs: %d      Rank records: %d") % [songs, _count_rank_records()]

func _on_unlock_all() -> void:
	SongLibrary.rescan()
	var songs := SongLibrary.all_songs()
	var n := 0
	for s in songs:
		var sid := String(s.get("id", ""))
		if sid == "":
			continue
		for d in ["EZ", "HD", "IN", "IM", "AT"]:
			GameConfig.record_result(sid, d, "A", 900000)
			n += 1
	_refresh_debug_info()
	dbg_status.text = I18n.t("UNLOCKED: %d records over %d songs. All chapters, hidden songs and difficulties are open.") % [n, songs.size()]

func _on_clear_records() -> void:
	var keys := []
	for k in GameConfig.settings.keys():
		if String(k).begins_with("best_"):
			keys.append(k)
	for k in keys:
		GameConfig.settings.erase(k)
	GameConfig.save_settings()
	_refresh_debug_info()
	dbg_status.text = I18n.t("CLEARED: %d records removed. Chapters and hidden songs are locked again.") % keys.size()

func _on_play() -> void:
	get_parent().show_select()

func _on_library() -> void:
	lib_panel.visible = true
	UiKit.fade_in(lib_panel, 0.25)

func _on_library_back() -> void:
	lib_panel.visible = false

func _on_save() -> void:
	GameConfig.set_value("repo_url", url_edit.text.strip_edges())
	status_label.text = I18n.t("Saved.")

func _base_url() -> String:
	var u := url_edit.text.strip_edges()
	if u == "":
		u = String(GameConfig.get_value("repo_url", ""))
	if u == "":
		u = DEFAULT_REPO_URL
	return u

func _on_fetch() -> void:
	var base := _base_url()
	if base == "":
		status_label.text = I18n.t("Enter a base URL first.")
		return
	status_label.text = I18n.t("Fetching library.json...")
	var res: Dictionary = await SongLibrary.fetch_library(base.trim_suffix("/") + "/library.json")
	if bool(res.get("ok", false)):
		GameConfig.set_value("repo_url", base)
		status_label.text = I18n.t("Found %d songs. Click Download all.") % int(res.get("count", 0))
	else:
		status_label.text = I18n.t("Error: ") + String(res.get("error", "unknown"))

func _on_download() -> void:
	var base := _base_url()
	if base == "":
		status_label.text = I18n.t("Enter a base URL first.")
		return
	status_label.text = I18n.t("Downloading...")
	SongLibrary.download_progress.connect(_on_progress)
	var res: Dictionary = await SongLibrary.download_all(base)
	SongLibrary.download_progress.disconnect(_on_progress)
	if bool(res.get("ok", false)):
		status_label.text = I18n.t("Downloaded %d packs. Ready to play.") % int(res.get("downloaded", 0))
	else:
		status_label.text = I18n.t("Downloaded %d. Errors: %s") % [int(res.get("downloaded", 0)), str(res.get("errors", []))]

func _on_progress(current: int, total: int, label: String) -> void:
	status_label.text = I18n.t("[%d/%d] %s") % [current, total, label]

func _on_tutorial() -> void:
	var main := get_parent()
	if main != null and main.has_method("show_tutorial"):
		main.show_tutorial()

func _on_settings() -> void:
	var main := get_parent()
	if main != null and main.has_method("show_settings"):
		main.show_settings()

func _on_quit() -> void:
	get_tree().quit()
