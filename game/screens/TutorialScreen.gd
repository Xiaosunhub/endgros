class_name TutorialScreen
extends Control
## Interactive new-player tutorial. Reuses the real gameplay renderers (notes,
## judgment line, golden zones, ten key cells, hit FX) with a silent, scripted
## timeline so each note type can be practiced without a song pack playing.

signal finished

const NOTE_T := 2400.0
const HOLD_MS := 900.0
const WINDOW := 200.0

# type, name, color, headline, how-to
const STEPS := [
	{"type": -1, "name": "WELCOME", "color": Color(0.55, 0.9, 1.0),
	 "head": "WELCOME TO ENDGROS",
	 "how": "Ten keys 1-0 light up the cells on the judgment line.\nMouse / touch also works. Press any number key to begin."},
	{"type": EndChart.TAP, "name": "TAP", "color": Color(0.04, 0.74, 0.97),
	 "head": "BLUE BAR  /  TAP",
	 "how": "Press a number key (1-0) or click the bar\nwhen it lands on the golden ring. Perfect: +/-80ms."},
	{"type": EndChart.DRAG, "name": "DRAG", "color": Color(1.0, 0.82, 0.2),
	 "head": "YELLOW BAR  /  DRAG",
	 "how": "Just HOLD a key down (or HOLD the mouse button)\nas the bar passes. No tapping needed. Perfect: +/-100ms."},
	{"type": EndChart.FLICK, "name": "FLICK", "color": Color(1.0, 0.45, 0.75),
	 "head": "PINK BAR  /  FLICK",
	 "how": "SWIPE it as it lands: press two adjacent number keys quickly\n(e.g. 1 then 2), or drag the mouse in ANY direction.\nA single click / key press doesn't count. Perfect: +/-140ms."},
	{"type": EndChart.HOLD, "name": "HOLD", "color": Color(0.04, 0.74, 0.97),
	 "head": "LONG BLUE  /  HOLD",
	 "how": "Press and KEEP HOLDING until the tail clears the ring.\nLet go early and it is LOST. A brief slip is forgiven."},
	{"type": -2, "name": "CHORD", "color": Color(1.0, 0.86, 0.45),
	 "head": "GOLD FLASH  /  CHORD",
	 "how": "When TWO bars land at once, press BOTH number keys together.\nChain chords without missing to build CHORD CHAIN."},
]

var step := 0
var t := 0.0
var step_done := false
var _failed := false
var _finished_once := false
var _fading := false
var feedback_until := 0.0
var hold_start := -1.0
var hold_cell := -1
var any_key_down := false

var backdrop: Backdrop
var line_renderer: LineRenderer
var judge_zones: JudgeZones
var key_cells: KeyCells
var notes_renderer: NotesRenderer
var effects: EffectLayer
var chart: EndChart
var textures: Dictionary = {}

var title_label: Label
var how_label: Label
var feedback_label: Label
var progress: ProgressBar
var _pointer_down := false
var _pointer_pos := Vector2.ZERO
var _pointer_travel := 0.0
# Two adjacent number keys pressed quickly = a flick swipe.
var _last_flick_cell := -1
var _last_flick_t := -1e9
# CHORD step: two different keys pressed together.
var _chord_first_cell := -1
var _chord_first_t := -1e9

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	LineTrack.set_viewport_size(get_viewport_rect().size)

	backdrop = Backdrop.new()
	backdrop.z_index = -30
	add_child(backdrop)
	line_renderer = LineRenderer.new()
	line_renderer.z_index = -20
	add_child(line_renderer)
	judge_zones = JudgeZones.new()
	judge_zones.z_index = -19
	add_child(judge_zones)
	key_cells = KeyCells.new()
	key_cells.z_index = -18
	add_child(key_cells)
	notes_renderer = NotesRenderer.new()
	notes_renderer.z_index = -10
	add_child(notes_renderer)
	effects = EffectLayer.new()
	effects.z_index = 0
	add_child(effects)

	var vp := get_viewport_rect().size
	# Two keyframes far apart: LineTrack.is_active() gates on the keyframe
	# time range, so a single t=0 keyframe would make the line invisible
	# (and mute the golden zones) for every t > 0.
	var tr := LineTrack.new([
		{"t": 0.0, "x": vp.x * 0.5, "y": vp.y * 0.72,
			"rot": 0.0, "sx": 1.0, "sy": 1.0, "alpha": 1.0},
		{"t": 3600000.0, "x": vp.x * 0.5, "y": vp.y * 0.72,
			"rot": 0.0, "sx": 1.0, "sy": 1.0, "alpha": 1.0},
	], 0, false)
	var tracks: Array[LineTrack] = [tr]

	_load_art()
	line_renderer.setup(tracks, textures.get("judgment_line", null) as Texture2D)
	judge_zones.setup(tracks)
	key_cells.setup(tr)

	_build_ui()
	_start_step(0)

func _load_art() -> void:
	# All packs ship identical artwork, so borrow the first installed pack's
	# art via the normal loader (no duplicated files, works offline).
	var songs := SongLibrary.all_songs()
	if songs.is_empty():
		return
	var loaded := ChartLoader.load_pack(String(songs[0].get("path", "")))
	if not bool(loaded.get("ok", false)):
		return
	for slot in (loaded.get("art", {}) as Dictionary).keys():
		var tex := ChartLoader.load_texture(String((loaded["art"] as Dictionary)[slot]))
		if tex != null:
			textures[String(slot)] = tex

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	title_label = Label.new()
	title_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title_label.offset_top = 70
	title_label.offset_left = -700
	title_label.offset_right = 700
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 52)
	root.add_child(title_label)

	how_label = Label.new()
	how_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	how_label.offset_top = 150
	how_label.offset_left = -700
	how_label.offset_right = 700
	how_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	how_label.add_theme_font_size_override("font_size", 28)
	how_label.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	root.add_child(how_label)

	feedback_label = Label.new()
	feedback_label.set_anchors_preset(Control.PRESET_CENTER)
	feedback_label.offset_left = -500
	feedback_label.offset_right = 500
	feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	feedback_label.add_theme_font_size_override("font_size", 64)
	feedback_label.modulate.a = 0.0
	root.add_child(feedback_label)

	progress = ProgressBar.new()
	progress.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	progress.offset_top = -46
	progress.offset_bottom = -30
	progress.min_value = 0
	progress.max_value = STEPS.size()
	progress.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.1, 0.14, 0.24, 0.85)
	bg.corner_radius_top_left = 6
	bg.corner_radius_top_right = 6
	bg.corner_radius_bottom_left = 6
	bg.corner_radius_bottom_right = 6
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.04, 0.74, 0.97, 0.95)
	fill.corner_radius_top_left = 6
	fill.corner_radius_top_right = 6
	fill.corner_radius_bottom_left = 6
	fill.corner_radius_bottom_right = 6
	progress.add_theme_stylebox_override("background", bg)
	progress.add_theme_stylebox_override("fill", fill)
	root.add_child(progress)

	var back := UiKit.menu_button(I18n.t("◀  BACK"), func() -> void: finished.emit(), 22)
	back.position = Vector2(36, 36)
	back.size = Vector2(190, 54)
	root.add_child(back)

func _start_step(idx: int) -> void:
	step = idx
	t = 0.0
	step_done = false
	_failed = false
	_fading = false
	hold_start = -1.0
	hold_cell = -1
	any_key_down = false
	_pointer_travel = 0.0
	_pointer_down = false
	_chord_first_cell = -1
	_chord_first_t = -1e9
	key_cells.clear_all()
	var cfg: Dictionary = STEPS[idx]
	title_label.text = I18n.t("TUTORIAL  %d / %d     %s") % [idx + 1, STEPS.size(), I18n.t(String(cfg["name"]))]
	title_label.add_theme_color_override("font_color", cfg["color"])
	how_label.text = I18n.t(String(cfg["head"])) + "\n" + I18n.t(String(cfg["how"]))
	feedback_label.modulate.a = 0.0
	progress.value = idx

	var type := int(cfg["type"])
	if type < 0 and type != -2:
		chart = EndChart.from_dict({"notes": [], "line_events": [], "effects": []})
	elif type == -2:
		# CHORD: two simultaneous notes on lanes 3 and 6.
		chart = EndChart.from_dict({"notes": [
			{"t": NOTE_T, "lane": 3, "type": EndChart.TAP,
				"line": 0, "size": 170.0, "id": 0},
			{"t": NOTE_T, "lane": 6, "type": EndChart.TAP,
				"line": 0, "size": 170.0, "id": 1},
		], "line_events": [], "effects": []})
	else:
		var n: Dictionary = {"t": NOTE_T, "lane": 1, "type": type,
				"line": 0, "size": 170.0, "id": 0}
		if type == EndChart.HOLD:
			n["d"] = HOLD_MS
		chart = EndChart.from_dict({"notes": [n], "line_events": [], "effects": []})
	notes_renderer.setup(chart, [LineTrack.new([
		{"t": 0.0, "x": get_viewport_rect().size.x * 0.5,
			"y": get_viewport_rect().size.y * 0.72, "rot": 0.0, "sx": 1.0,
			"sy": 1.0, "alpha": 1.0},
		{"t": 3600000.0, "x": get_viewport_rect().size.x * 0.5,
			"y": get_viewport_rect().size.y * 0.72, "rot": 0.0, "sx": 1.0,
			"sy": 1.0, "alpha": 1.0},
	], 0, false)], textures)
	notes_renderer.note_speed = 1.0
	notes_renderer.set_time(0.0)

func _process(delta: float) -> void:
	t += delta * 1000.0
	LineTrack.set_viewport_size(get_viewport_rect().size)
	notes_renderer.set_time(t)
	line_renderer.set_time(t)
	judge_zones.set_time(t)
	key_cells.set_time(t)
	if feedback_label.modulate.a > 0.0 and t > feedback_until and not _fading:
		_fading = true
		var tw := create_tween()
		tw.tween_property(feedback_label, "modulate:a", 0.0, 0.25)

	var type := int(STEPS[step]["type"])
	if step_done:
		if t > feedback_until + 500.0 and not _finished_once:
			var next := step if _failed else step + 1
			if next >= STEPS.size():
				_finished_once = true
				finished.emit()
			else:
				_start_step(next)
		return
	if type == -2:
		if t > NOTE_T + WINDOW + 100.0:
			_fail(I18n.t("MISS — press two keys together"))
		return
	if type < 0:
		return
	if type == EndChart.DRAG and (any_key_down or _pointer_down) and absf(t - NOTE_T) <= WINDOW:
		_success()
	elif type == EndChart.HOLD:
		# A started hold must be allowed to run to completion: the note
		# window deadline must not kill an in-progress hold.
		if hold_start >= 0.0 and t - hold_start >= HOLD_MS * 0.75:
			_success()
		elif hold_start < 0.0 and t > NOTE_T + WINDOW + 100.0:
			_fail(I18n.t("MISS — try again"))
	elif t > NOTE_T + WINDOW + 100.0:
		_fail(I18n.t("MISS — try again"))

func _success() -> void:
	if step_done:
		return
	step_done = true
	feedback_label.text = "PERFECT!"
	feedback_label.modulate = Color(0.55, 1.0, 0.7, 1.0)
	feedback_until = t
	for ni in range(chart.notes.size()):
		notes_renderer.mark(ni, 1)
	var st := line_renderer.get_child_count() # keep reference alive; FX below
	effects.spawn_hit(Vector2(get_viewport_rect().size.x * 0.5,
			get_viewport_rect().size.y * 0.72), 0, Color(1, 0.9, 0.5))
	judge_zones.pulse(0, 1)
	var fx_text := "CHORD!" if int(STEPS[step]["type"]) == -2 else "PERFECT"
	effects.spawn_text(Vector2(get_viewport_rect().size.x * 0.5 - 130,
			get_viewport_rect().size.y * 0.6), fx_text, Color(1, 0.9, 0.5))

func _fail(msg: String) -> void:
	step_done = true
	_failed = true
	feedback_label.text = msg
	feedback_label.modulate = Color(1.0, 0.45, 0.55, 1.0)
	feedback_until = t

## Non-fatal nudge (e.g. flick step: press without swiping). Does not end
## the step and does not trigger the retry flow.
func _hint(msg: String) -> void:
	feedback_label.text = msg
	feedback_label.modulate = Color(1.0, 0.72, 0.9, 1.0)
	feedback_until = t

func _in_window() -> bool:
	return absf(t - NOTE_T) <= WINDOW

func _input(event: InputEvent) -> void:
	if step_done:
		return
	var type := int(STEPS[step]["type"])
	var is_num := false
	var cell := -1
	if event is InputEventKey and not event.is_echo():
		var codes: Array[int] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0]
		var code: int = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		for k in range(codes.size()):
			if codes[k] == code:
				cell = k
				break
		is_num = cell >= 0
		if is_num:
			key_cells.set_pressed(cell, event.pressed)
			any_key_down = event.pressed
			if not event.pressed and int(STEPS[step]["type"]) == EndChart.HOLD \
					and hold_start >= 0.0 and hold_cell == cell \
					and not step_done and t - hold_start < HOLD_MS * 0.75:
				notes_renderer.mark(0, 3)  # early release: body dims
				hold_start = -1.0
				_fail(I18n.t("LOST — keep holding"))
	elif event is InputEventMouseButton:
		if event.pressed:
			_pointer_down = true
			_pointer_pos = event.position
			_pointer_travel = 0.0
		else:
			_pointer_down = false
			# Releasing a pointer-hold early breaks the hold, even after the
			# hit window has passed (same rule as gameplay holds).
			if int(STEPS[step]["type"]) == EndChart.HOLD and hold_start >= 0.0 \
					and not step_done and t - hold_start < HOLD_MS * 0.75:
				notes_renderer.mark(0, 3)  # early release: body dims
				hold_start = -1.0
				_fail(I18n.t("LOST — keep holding"))
	elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and _pointer_down:
		_pointer_travel += event.relative.length()
		_pointer_pos = event.position

	if type == -2:
		# CHORD: two DIFFERENT number keys inside a short window.
		if is_num and event.pressed:
			if _chord_first_cell >= 0 and cell != _chord_first_cell \
					and t - _chord_first_t <= 0.28:
				_chord_first_cell = -1
				_success()
			else:
				_chord_first_cell = cell
				_chord_first_t = t
		return
	if type < 0:
		if (is_num and event.pressed) or (event is InputEventMouseButton and event.pressed):
			_success()
		return
	if not _in_window():
		return
	if is_num and event.pressed:
		# TAP / HOLD start with a key press. DRAG is handled in _process by
		# "key held"; FLICK needs a real pointer swipe — a key press only
		# earns a hint now.
		if type == EndChart.TAP:
			_success()
		elif type == EndChart.FLICK:
			# Two adjacent keys in quick succession = swipe (e.g. 1 then 2).
			if _last_flick_cell >= 0 and absi(cell - _last_flick_cell) == 1 \
					and t - _last_flick_t <= 0.25:
				_last_flick_cell = -1
				_success()
			else:
				_last_flick_cell = cell
				_last_flick_t = t
				_hint(I18n.t("SWIPE: press two adjacent keys fast (1 then 2), or drag the mouse"))
		elif type == EndChart.HOLD:
			hold_start = t
			hold_cell = cell
	elif event is InputEventMouseButton and event.pressed:
		if type == EndChart.TAP:
			_success()
		elif type == EndChart.FLICK:
			_pointer_travel = 0.0
		elif type == EndChart.HOLD:
			hold_start = t
			hold_cell = -1
	elif _pointer_travel >= 24.0 and type == EndChart.FLICK:
		_success()
