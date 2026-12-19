class_name SettingsScreen
extends Control
## Gameplay settings: judge offset, note speed, volume, FPS display.
## Values persist through GameConfig and take effect on the next run
## (volume also live-updates the AudioServer master bus).

const UiKit := preload("res://game/ui/UiKit.gd")

signal finished
signal calibrate_requested

var title_label: Label

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	LineTrack.set_viewport_size(get_viewport_rect().size)

	var backdrop := Backdrop.new()
	backdrop.z_index = -30
	add_child(backdrop)

	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	title_label = UiKit.title_label(I18n.t("S E T T I N G S"), 56, Color(0.7, 0.95, 1.0))
	title_label.position = Vector2(120, 90)
	root.add_child(title_label)

	var sub := UiKit.title_label(I18n.t("Changes apply immediately and are saved automatically"), 20,
			Color(0.55, 0.72, 0.95), false)
	sub.position = Vector2(124, 170)
	root.add_child(sub)

	var x := 200.0
	var w := 900.0
	_row_slider(root, I18n.t("MASTER VOLUME"), x, 260, w,
			0.0, 1.0, 0.05,
			float(GameConfig.get_value("master_volume", 0.8)),
			func(v: float) -> void:
				GameConfig.set_value("master_volume", v)
				AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"),
						linear_to_db(clampf(v, 0.05, 1.0))),
			func(v: float) -> String: return "%d%%" % int(round(v * 100.0)))
	_row_slider(root, I18n.t("JUDGE OFFSET"), x, 380, w,
			-300.0, 300.0, 5.0,
			float(GameConfig.get_value("judge_offset_ms", 0.0)),
			func(v: float) -> void: GameConfig.set_value("judge_offset_ms", v),
			func(v: float) -> String:
				return ("%+d ms" % int(v)) if absf(v) > 0.5 else "0 ms")
	_row_slider(root, I18n.t("NOTE SPEED"), x, 500, w,
			0.5, 2.0, 0.05,
			float(GameConfig.get_value("note_speed", 1.0)),
			func(v: float) -> void: GameConfig.set_value("note_speed", v),
			func(v: float) -> String: return "x%.2f" % v)

	var hint := Label.new()
	hint.text = I18n.t("JUDGE OFFSET: raise it if you tend to hit LATE, lower it if EARLY.\nNOTE SPEED: how fast notes travel toward the judgment line.")
	hint.position = Vector2(x, 585)
	hint.add_theme_font_size_override("font_size", 19)
	hint.add_theme_color_override("font_color", Color(0.45, 0.55, 0.75))
	root.add_child(hint)

	# Auto calibration: a metronome measures the player's average timing
	# error and writes it back to JUDGE OFFSET (v3.0).
	var cal := UiKit.menu_button(I18n.t("◎  AUTO CALIBRATE OFFSET"), func() -> void:
			calibrate_requested.emit(), 24)
	cal.position = Vector2(x, 630)
	cal.size = Vector2(560, 56)
	root.add_child(cal)

	_row_toggle(root, I18n.t("SHOW FPS"), x, 700, w,
			bool(GameConfig.get_value("show_fps", false)),
			func(v: bool) -> void: GameConfig.set_value("show_fps", v))

	# Language row: tap to cycle English / 简体中文. Switching rebuilds this
	# screen so every label immediately renders in the new language.
	var lang_name := Label.new()
	lang_name.text = I18n.t("LANGUAGE")
	lang_name.position = Vector2(x, 770)
	lang_name.add_theme_font_size_override("font_size", 26)
	lang_name.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	root.add_child(lang_name)

	var lang_btn := UiKit.menu_button(_current_lang_name(), _on_cycle_language, 24)
	lang_btn.position = Vector2(x + w - 320.0, 766)
	lang_btn.size = Vector2(320.0, 44.0)
	root.add_child(lang_btn)

	var back := UiKit.menu_button(I18n.t("◀  BACK"), func() -> void: finished.emit(), 26)
	back.position = Vector2(120, 830)
	back.size = Vector2(340, 60)
	root.add_child(back)

	UiKit.fade_in(self, 0.35)

func _current_lang_name() -> String:
	for entry in I18n.LANGUAGES:
		if String(entry["code"]) == I18n.language:
			return "◉  " + String(entry["name"])
	return "◉  English"

func _on_cycle_language() -> void:
	var codes: Array[String] = [I18n.LANG_EN, I18n.LANG_ZH]
	var idx := codes.find(I18n.language)
	var next_code := codes[(idx + 1) % codes.size()]
	I18n.set_language(next_code)
	# Rebuild this screen so every label switches immediately.
	var main := get_parent()
	if main != null and main.has_method("show_settings"):
		main.show_settings()

## One labeled slider row: name, track, live value readout.
func _row_slider(parent: Control, label_text: String, x: float, y: float,
		w: float, lo: float, hi: float, step: float, value: float,
		on_change: Callable, fmt: Callable) -> void:
	var name_label := Label.new()
	name_label.text = label_text
	name_label.position = Vector2(x, y)
	name_label.add_theme_font_size_override("font_size", 26)
	name_label.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	parent.add_child(name_label)

	var value_label := Label.new()
	value_label.position = Vector2(x + w - 160.0, y)
	value_label.size = Vector2(160.0, 34.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_font_size_override("font_size", 26)
	value_label.add_theme_color_override("font_color", Color(0.3, 0.85, 1.0))
	parent.add_child(value_label)

	var slider := HSlider.new()
	slider.position = Vector2(x, y + 44.0)
	slider.size = Vector2(w, 28.0)
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	# Match the cyan-on-dark look instead of the default gray theme.
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.10, 0.15, 0.30, 0.85)
	track.content_margin_top = 6.0
	track.content_margin_bottom = 6.0
	track.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.04, 0.72, 0.95, 0.9)
	fill.content_margin_top = 6.0
	fill.content_margin_bottom = 6.0
	fill.set_corner_radius_all(4)
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	parent.add_child(slider)
	value_label.text = String(fmt.call(value))
	slider.value_changed.connect(func(v: float) -> void:
		on_change.call(v)
		value_label.text = String(fmt.call(v)))

## Labeled check row: a styled ON/OFF chip instead of the default toggle.
func _row_toggle(parent: Control, label_text: String, x: float, y: float,
		w: float, value: bool, on_toggle: Callable) -> void:
	var name_label := Label.new()
	name_label.text = label_text
	name_label.position = Vector2(x, y)
	name_label.add_theme_font_size_override("font_size", 26)
	name_label.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	parent.add_child(name_label)

	var box := UiKit.menu_button("", func() -> void: pass, 22)
	box.position = Vector2(x + w - 170.0, y - 4.0)
	box.size = Vector2(170.0, 44.0)
	var set_text := func(v: bool) -> void:
		box.text = I18n.t("◉  ON") if v else I18n.t("○  OFF")
	set_text.call(value)
	box.pressed.connect(func() -> void:
		var v := not (box.text == I18n.t("◉  ON"))
		set_text.call(v)
		on_toggle.call(v))
	parent.add_child(box)
