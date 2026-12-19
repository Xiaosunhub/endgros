class_name LoadingScreen
extends Control
## Song-loading interstitial: the pack loads while an animated judgment line
## plays and gameplay tips show in the bottom-left corner.

signal ready_to_play(loaded: Dictionary)
signal load_failed

const UiKit := preload("res://game/ui/UiKit.gd")

const TIP_ROTATE_S := 5.0
const MIN_SHOW_MS := 5900  # extra dwell time so tips get read (user request)

var _pack: Dictionary = {}
var _diff := ""
var _t0 := 0
var _status_label: Label
var _tip_label: Label
var _bar: ColorRect
var _line_renderer: LineRenderer
var _tips: Array[String] = []
var _tip_idx := 0
var _tip_clock := 0.0
var _elapsed := 0.0
var _done := false

func setup(pack: Dictionary, diff: String) -> void:
	_pack = pack
	_diff = diff
	_t0 = Time.get_ticks_msec()

func _ready() -> void:
	var vp := get_viewport_rect().size

	var bg := Backdrop.new()
	bg.z_index = -30
	add_child(bg)

	# Looping decorative judgment line, same visual language as gameplay.
	_line_renderer = LineRenderer.new()
	_line_renderer.z_index = -20
	add_child(_line_renderer)
	var tr := LineTrack.new([
		{"t": 0.0, "x": 800.0, "y": 600.0, "rot": -0.35, "alpha": 0.0},
		{"t": 900.0, "x": 800.0, "y": 600.0, "rot": -0.35, "alpha": 0.8},
		{"t": 2700.0, "x": 800.0, "y": 560.0, "rot": 0.3, "alpha": 0.8},
		{"t": 3600.0, "x": 800.0, "y": 600.0, "rot": -0.35, "alpha": 0.0},
	], 0, true)
	_line_renderer.setup([tr], null)

	var head := UiKit.title_label(I18n.t("LOADING"), 58, Color(0.85, 0.95, 1.0))
	head.position = Vector2(0, vp.y * 0.14)
	head.size = Vector2(vp.x, 70)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(head)

	var title := String(_pack.get("title", "UNKNOWN"))
	var artist := String(_pack.get("artist", ""))
	var t_label := Label.new()
	t_label.text = title
	t_label.position = Vector2(0, vp.y * 0.32)
	t_label.size = Vector2(vp.x, 56)
	t_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t_label.add_theme_font_size_override("font_size", 42)
	t_label.add_theme_color_override("font_color", Color(1, 1, 1))
	add_child(t_label)

	if artist != "":
		var a_label := Label.new()
		a_label.text = artist
		a_label.position = Vector2(0, vp.y * 0.32 + 62.0)
		a_label.size = Vector2(vp.x, 34)
		a_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		a_label.add_theme_font_size_override("font_size", 22)
		a_label.add_theme_color_override("font_color", Color(0.7, 0.78, 0.92))
		add_child(a_label)

	var d_color := UiKit.diff_color(_diff)
	var d_label := Label.new()
	d_label.text = I18n.t("DIFFICULTY  %s") % _diff
	d_label.position = Vector2(0, vp.y * 0.32 + 108.0)
	d_label.size = Vector2(vp.x, 34)
	d_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d_label.add_theme_font_size_override("font_size", 24)
	d_label.add_theme_color_override("font_color", d_color)
	add_child(d_label)

	# Pulsing progress shimmer (pure modulate animation, no real progress
	# granularity available from a synchronous pack load).
	_bar = ColorRect.new()
	_bar.color = Color(0.2, 0.75, 1.0, 0.9)
	_bar.position = Vector2(vp.x * 0.5 - 210.0, vp.y * 0.62)
	_bar.size = Vector2(420.0, 5.0)
	add_child(_bar)

	_status_label = Label.new()
	_status_label.text = I18n.t("NOW LOADING…")
	_status_label.position = Vector2(0, vp.y * 0.62 + 18.0)
	_status_label.size = Vector2(vp.x, 30)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", Color(0.55, 0.68, 0.85))
	add_child(_status_label)

	# Tips: bottom-left corner. Source file is user-editable (tips.txt).
	_tips = _load_tips()
	if not _tips.is_empty():
		_tip_idx = randi() % _tips.size()
		var tip_head := Label.new()
		tip_head.text = I18n.t("TIP")
		tip_head.position = Vector2(48.0, vp.y - 152.0)
		tip_head.size = Vector2(620.0, 26.0)
		tip_head.add_theme_font_size_override("font_size", 18)
		tip_head.add_theme_color_override("font_color", Color(0.2, 0.8, 1.0))
		add_child(tip_head)
		_tip_label = Label.new()
		_tip_label.text = String(_tips[_tip_idx])
		_tip_label.position = Vector2(48.0, vp.y - 122.0)
		_tip_label.size = Vector2(640.0, 100.0)
		_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_tip_label.add_theme_font_size_override("font_size", 20)
		_tip_label.add_theme_color_override("font_color", Color(0.82, 0.88, 1.0, 0.95))
		add_child(_tip_label)

	UiKit.fade_in(self, 0.3)
	_begin.call_deferred()

func _process(delta: float) -> void:
	if _line_renderer != null:
		_line_renderer.set_time(fmod(_elapsed * 1000.0, 3600.0))
	_elapsed += delta
	if _bar != null and not _done:
		var k := 0.55 + 0.45 * sin(_elapsed * 4.0)
		_bar.color.a = 0.45 + 0.45 * k
		_bar.size.x = 420.0 * (0.7 + 0.3 * k)
		_bar.position.x = get_viewport_rect().size.x * 0.5 - _bar.size.x * 0.5
	if _tip_label != null and _tips.size() > 1:
		_tip_clock += delta
		if _tip_clock >= TIP_ROTATE_S:
			_tip_clock = 0.0
			_tip_idx = (_tip_idx + 1) % _tips.size()
			_tip_label.text = String(_tips[_tip_idx])
			_tip_label.modulate.a = 0.0
			var tw := create_tween()
			tw.tween_property(_tip_label, "modulate:a", 1.0, 0.4)

func _begin() -> void:
	# Let the interstitial paint a couple of frames before the synchronous
	# (potentially heavy) pack load blocks the main thread.
	await get_tree().process_frame
	await get_tree().process_frame
	var res := ChartLoader.load_pack(String(_pack.get("path", "")))
	var shown := float(Time.get_ticks_msec() - _t0)
	if shown < float(MIN_SHOW_MS):
		await get_tree().create_timer((float(MIN_SHOW_MS) - shown) / 1000.0).timeout
	if _done:
		return
	if not bool(res.get("ok", false)):
		_status_label.text = I18n.t("LOAD FAILED — %s") % String(res.get("error", "?"))
		_status_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.5))
		var back := UiKit.menu_button(I18n.t("◀  BACK"), func() -> void: load_failed.emit(), 22)
		back.position = Vector2(get_viewport_rect().size.x * 0.5 - 170.0,
				get_viewport_rect().size.y * 0.72)
		back.size = Vector2(340, 60)
		add_child(back)
		return
	_done = true
	ready_to_play.emit(res)

## Tips source, first hit wins:
##  1. tips.txt next to the game exe (portable: drop it beside endgros.exe)
##  2. tips.txt in the user data dir (AppData/Roaming/Godot/app_userdata/Endgros)
##  3. tips.txt bundled with the game (res://)
## One tip per line; lines starting with "#" are comments.
func _load_tips() -> Array[String]:
	var candidates := [
		OS.get_executable_path().get_base_dir().path_join("tips.txt"),
		OS.get_user_data_dir().path_join("tips.txt"),
		"res://tips.txt",
	]
	for p in candidates:
		if not FileAccess.file_exists(p):
			continue
		var tips := _read_tip_file(p)
		if not tips.is_empty():
			return tips
	return [
		I18n.t("Tap: click the bar as it crosses the line."),
		I18n.t("Drag: just catch it, no click needed."),
		I18n.t("Flick: swipe in any direction."),
		I18n.t("Hold: keep the key down until the tail."),
	]

func _read_tip_file(path: String) -> Array[String]:
	var out: Array[String] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		out.append(line)
	f.close()
	return out
