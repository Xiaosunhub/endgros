class_name GameplayScreen
extends Control
## Playable gameplay screen. Keyboard: keys 1-0 light up / hit the ten cells
## of the judgment line (D F J K still work as legacy lane keys).
## Mouse/touch: tap near a note.

signal finished(summary: Dictionary, pack: Dictionary, difficulty: String)

var pack_info: Dictionary = {}
var difficulty_name: String = ""
var chart: EndChart
var tracks: Array[LineTrack] = []
var judge: EndJudge
var loaded_pack: Dictionary = {}
## Per-song visual fx from manifest["fx"], normalized by ChartLoader.
var fx_spec: Dictionary = {}

var audio: AudioStreamPlayer
var notes_renderer: NotesRenderer
var line_renderer: LineRenderer
var key_cells: KeyCells
var judge_zones: JudgeZones
var effects: EffectLayer
var backdrop: Backdrop
var post_mat: ShaderMaterial
var _post_rect: ColorRect = null

var score_label: Label
var combo_label: Label
var acc_label: Label
var info_label: Label
var progress: ProgressBar
var pause_panel: Control
var fps_label: Label = null

var states: Array[int] = []
var song_time := 0.0
var elapsed_ms := 0.0
var end_ms := 0.0
var effect_cursor := 0
var started := false
var paused := false
var finished_flag := false
var offset_ms := 0.0
var _display_score := 0.0
var _display_combo := -1
var _combo_tween: Tween

# Four-key input model (Phigros semantics):
#   TAP  blue  - tap it
#   DRAG yellow - just catch it (held key / pointer nearby, no click needed)
#   FLICK pink  - must SWIPE. Pointer: travel >= threshold. Keyboard: press
#                 two adjacent number keys quickly (e.g. 1 then 2 = swipe
#                 from cell1 to cell2). A single key press does NOT judge it.
#   HOLD long blue - press and HOLD until the tail; early release = LOST
const FLICK_SWIPE_MIN := 24.0
const FLICK_KEY_SEQ_MS := 180.0  # max gap between the two adjacent key presses
## v4.0.1 new gameplay: CHORD — notes sharing a timestamp (the charts contain
## hundreds of these) hit together build a visible chain. Kept outside the
## Phigros score/accuracy path so judgment semantics stay untouched.
const CHORD_WINDOW_MS := 55.0
var pointer_down := false
var pointer_pos := Vector2.ZERO
var pointer_travel := 0.0
var active_holds: Array[Dictionary] = []  # {note:int, cell:int, tail:float}
var _flick_nagged: Dictionary = {}
var _last_key_cell := -1           # most recently pressed key cell
var _last_key_press_ms := -1e9     # song_time of that press (for flick sequences)
var _chord_bucket_t := -1e9        # time of the current simultaneous-hit bucket
var _chord_bucket_size := 0
var _chord_bucket_pos := Vector2.ZERO
var _chord_fx_pending := false     # emit one FX burst after the bucket closes

# --- Perf: notes are time-sorted; judgement scans use cursors / binary
# search windows instead of sweeping every note each frame. ---
var _nts: PackedFloat64Array = PackedFloat64Array()
var _ntypes: PackedInt32Array = PackedInt32Array()
var _nlanes: PackedInt32Array = PackedInt32Array()
var _nxs: PackedFloat32Array = PackedFloat32Array()  ## chart-authored FIXED design x
var _nlines: PackedInt32Array = PackedInt32Array()
var _miss_cursor := 0
var _drag_cursor := 0
var _last_song_time := -1.0e18
## Diagnostics: CPU time spent in the gameplay _process body.
var perf_process_us := 0.0
var perf_process_calls := 0

func setup(pack: Dictionary, diff: String, preloaded: Dictionary = {}) -> void:
	if is_inside_tree():
		LineTrack.set_viewport_size(get_viewport_rect().size)
	pack_info = pack
	difficulty_name = diff
	if preloaded.is_empty():
		loaded_pack = ChartLoader.load_pack(String(pack.get("path", "")))
	else:
		loaded_pack = preloaded
	if not bool(loaded_pack.get("ok", false)):
		push_error("Failed to load pack: %s" % String(loaded_pack.get("error", "")))
		return
	var mf: Dictionary = loaded_pack.get("manifest", {})
	fx_spec = ChartLoader.normalize_fx(mf.get("fx", {}))
	if is_inside_tree():
		_apply_fx()
	var data: Dictionary = loaded_pack["charts"].get(diff, {})
	chart = EndChart.from_dict(data)
	# Judgment-line motion: build keyframed tracks from chart.line_events;
	# fall back to one static main line when the chart has no events.
	tracks = LineTrack.from_chart(chart.line_events)
	var has_main := false
	for tr in tracks:
		if tr.line_id == 0:
			has_main = true
			break
	if not has_main:
		tracks.append(LineTrack.new([], 0, true))
	judge = EndJudge.new(chart.note_count(), 1.0)
	states.resize(chart.notes.size())
	states.fill(0)
	var ncount := chart.notes.size()
	_nts.resize(ncount)
	_ntypes.resize(ncount)
	_nlanes.resize(ncount)
	_nxs.resize(ncount)
	_nlines.resize(ncount)
	for i in range(ncount):
		var nd: Dictionary = chart.notes[i]
		_nts[i] = float(nd.get("t", 0.0))
		_ntypes[i] = int(nd.get("type", EndChart.TAP))
		_nlanes[i] = int(nd.get("lane", 0))
		_nxs[i] = float(nd.get("x", LineTrack.x_of_cell(_nlanes[i])))
		_nlines[i] = int(nd.get("line", 0))
	_miss_cursor = 0
	_drag_cursor = 0
	effect_cursor = 0
	_last_song_time = -1.0e18
	_chord_bucket_t = -1e9
	_chord_bucket_size = 0
	_chord_fx_pending = false
	end_ms = chart.duration_ms()
	offset_ms = float(GameConfig.get_value("judge_offset_ms", 0.0))
	_build_follow_windows()

## Phigros-style "line follows the hand": in passages dense with DRAG notes
## the main judgment line chases the pointer, so notes on it ride toward the
## finger. Windows are precomputed from drag density (>=5 drags in 2.6s).
var _follow_windows: Array[Vector2] = []  # (start_ms, end_ms) pairs

func _build_follow_windows() -> void:
	_follow_windows.clear()
	const WIN := 2200.0
	const NEED := 8
	var nn := _nts.size()
	var i := 0
	while i < nn:
		if _ntypes[i] != EndChart.DRAG:
			i += 1
			continue
		var t0 := _nts[i]
		var j := i
		var cnt := 0
		var last_t := t0
		while j < nn and _nts[j] <= t0 + WIN:
			if _ntypes[j] == EndChart.DRAG:
				cnt += 1
				last_t = _nts[j]
			j += 1
		if cnt >= NEED:
			var w := Vector2(maxf(t0 - 250.0, 0.0), last_t + 250.0)
			if not _follow_windows.is_empty() and w.x <= _follow_windows[-1].y:
				_follow_windows[-1] = Vector2(_follow_windows[-1].x,
						maxf(_follow_windows[-1].y, w.y))
			else:
				_follow_windows.append(w)
			i = j
		else:
			i += 1

func _update_line_follow(delta: float) -> void:
	var active := false
	for w in _follow_windows:
		if song_time >= w.x and song_time <= w.y:
			active = true
			break
	var target := Vector2.ZERO
	if active:
		var mouse := get_viewport().get_mouse_position()
		var st := _track_for(0).sample(song_time)
		var base := st.pos - LineTrack.follow_offset  # line pos without offset
		var want := mouse - base
		if want.length() > 300.0:
			want = want.normalized() * 300.0
		target = want
	LineTrack.follow_offset = LineTrack.follow_offset.lerp(target,
			clampf(delta * 6.0, 0.0, 1.0))

func _exit_tree() -> void:
	LineTrack.follow_offset = Vector2.ZERO

## Push the per-song fx spec into the renderers (backdrop palette, hit fx,
## judgment-line tint). Safe to call any time after the nodes exist.
func _apply_fx() -> void:
	if fx_spec.is_empty():
		return
	if backdrop != null:
		backdrop.apply_fx(fx_spec)
	if effects != null:
		effects.apply_fx(fx_spec)
	if line_renderer != null:
		line_renderer.apply_fx(fx_spec)

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	backdrop = Backdrop.new()
	backdrop.z_index = -30
	add_child(backdrop)

	# Draw order matters: the judgment line must sit BEHIND the notes.
	# Otherwise a rotating line sweeps across the play field and visually
	# covers/cuts notes (a drag note at its hit time looked sliced in half).
	line_renderer = LineRenderer.new()
	line_renderer.z_index = -20
	add_child(line_renderer)
	# Phigros-style golden judgment rings on every line / lane landing point.
	judge_zones = JudgeZones.new()
	judge_zones.z_index = -19
	add_child(judge_zones)
	# PC keyboard cells (keys 1-0): drawn above the line, below the notes.
	key_cells = KeyCells.new()
	key_cells.z_index = -18
	add_child(key_cells)
	var main_track: LineTrack = null
	for tr in tracks:
		if tr.line_id == 0:
			main_track = tr
			break
	if main_track == null and not tracks.is_empty():
		main_track = tracks[0]
	key_cells.setup(main_track)
	notes_renderer = NotesRenderer.new()
	notes_renderer.z_index = -10
	add_child(notes_renderer)
	effects = EffectLayer.new()
	effects.z_index = 0
	add_child(effects)
	_apply_fx()

	if chart == null:
		return

	var art_paths: Dictionary = loaded_pack.get("art", {})
	var textures: Dictionary = {}
	for slot in art_paths.keys():
		var tex := ChartLoader.load_texture(String(art_paths[slot]))
		if tex != null:
			textures[String(slot)] = tex
	notes_renderer.setup(chart, tracks, textures)
	notes_renderer.note_speed = float(GameConfig.get_value("note_speed", 1.0))
	line_renderer.setup(tracks, textures.get("judgment_line", null) as Texture2D)
	# Note-capsule judgment line style (fx line_style==1) uses the pack's art.
	line_renderer.set_note_texture(textures.get("line_note", null) as Texture2D)
	# Decorative fake judgment lines: intro / middle / outro sweeps. They live
	# only in the renderer's transient list, never in `tracks`, so judging,
	# key cells and judge rings are untouched.
	if _nts.size() > 0:
		for gtr in GhostLines.generate(String(pack_info.get("id", "song")),
				_nts[0], _nts[_nts.size() - 1], end_ms):
			line_renderer.add_transient(gtr)
	judge_zones.setup(tracks)

	_build_post_layer()
	_build_ui()

	audio = AudioStreamPlayer.new()
	add_child(audio)
	var stream := ChartLoader.load_audio(String(loaded_pack.get("audio_path", "")))
	if stream != null:
		audio.stream = stream
		audio.volume_db = linear_to_db(clampf(float(GameConfig.get_value("master_volume", 0.8)), 0.0, 1.0))
		audio.play()
	started = true

func _build_post_layer() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	# Always-on cosmetic overlay: vignette + scanlines WITHOUT a screen-texture
	# hint (no backbuffer copy — the old always-on post shader forced one
	# every frame and crippled integrated GPUs).
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ov_shader := load("res://game/shaders/post_overlay.gdshader") as Shader
	if ov_shader:
		var ov_mat := ShaderMaterial.new()
		ov_mat.shader = ov_shader
		overlay.material = ov_mat
	layer.add_child(overlay)
	# Transient hit post-processing (flash + aberration): the screen-copy
	# shader is only mounted WHILE a hit effect is alive.
	var rect := ColorRect.new()
	rect.color = Color(1, 1, 1, 0)  # fully transparent while unshaded!
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := load("res://game/shaders/post.gdshader") as Shader
	if shader:
		post_mat = ShaderMaterial.new()
		post_mat.shader = shader
	layer.add_child(rect)
	_post_rect = rect

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	# HUD corners: score top-right, title bottom-left, quit top-left,
	# difficulty bottom-right.
	var score_w := 460.0
	score_label = _corner_label(root, "0", Control.PRESET_TOP_RIGHT,
			-score_w - 36.0, 36.0, score_w, 48, Color(1, 1, 1),
			HORIZONTAL_ALIGNMENT_RIGHT)
	acc_label = _corner_label(root, "100.0000%", Control.PRESET_TOP_RIGHT,
			-score_w - 36.0, 88.0, score_w, 30, Color(1, 0.72, 0.9),
			HORIZONTAL_ALIGNMENT_RIGHT)
	combo_label = _corner_label(root, "", Control.PRESET_TOP_RIGHT,
			-score_w - 36.0, 126.0, score_w, 56, Color(0.55, 0.95, 1.0),
			HORIZONTAL_ALIGNMENT_RIGHT)

	var song_title := String(pack_info.get("title", "Unknown"))
	var artist := String(pack_info.get("artist", ""))
	info_label = _corner_label(root, song_title, Control.PRESET_BOTTOM_LEFT,
			36.0, -92.0, 900.0, 38, Color(1, 1, 1))
	if artist != "":
		_corner_label(root, artist, Control.PRESET_BOTTOM_LEFT,
				36.0, -50.0, 900.0, 24, Color(1, 0.7, 0.9))

	var level := "?"
	var diffs: Array = pack_info.get("difficulties", [])
	for d in diffs:
		if d is Dictionary and String(d.get("name", "")) == difficulty_name:
			var lv: Variant = d.get("level", "?")
			if typeof(lv) == TYPE_FLOAT or typeof(lv) == TYPE_INT:
				level = "%d" % int(lv) if float(lv) == floorf(float(lv)) else str(lv)
			else:
				level = str(lv)
			break
	var diff_label := _corner_label(root, "%s   Lv.%s" % [difficulty_name, level],
			Control.PRESET_BOTTOM_RIGHT, -520.0, -92.0, 484.0, 46,
			Color(0.65, 0.95, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
	diff_label.add_theme_font_size_override("font_size", 46)

	# Top-left controls: Phigros-style pause button + quit.
	var pause_btn := _hud_chip("II", 36.0, 96.0)
	pause_btn.pressed.connect(_toggle_pause)
	root.add_child(pause_btn)

	var quit := _hud_chip(I18n.t("✕  QUIT"), 108.0, 248.0)
	quit.pressed.connect(_on_quit)
	root.add_child(quit)

	_corner_label(root, I18n.t("KEYS  1 - 0   |   ESC pause"), Control.PRESET_CENTER_BOTTOM,
			-220.0, -54.0, 440.0, 20, Color(0.6, 0.7, 0.9),
			HORIZONTAL_ALIGNMENT_CENTER)

	if bool(GameConfig.get_value("show_fps", false)):
		fps_label = _corner_label(root, "FPS 0", Control.PRESET_TOP_RIGHT,
				-160.0, 40.0, 140.0, 30, Color(0.5, 0.9, 0.7),
				HORIZONTAL_ALIGNMENT_RIGHT)

	progress = ProgressBar.new()
	progress.set_anchors_preset(Control.PRESET_TOP_WIDE)
	progress.offset_top = 12
	progress.offset_bottom = 22
	progress.min_value = 0.0
	progress.max_value = 100.0
	progress.value = 0.0
	progress.show_percentage = false
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pg_bg := StyleBoxFlat.new()
	pg_bg.bg_color = Color(0.10, 0.15, 0.30, 0.55)
	progress.add_theme_stylebox_override("background", pg_bg)
	var pg_fill := StyleBoxFlat.new()
	pg_fill.bg_color = Color(0.12, 0.82, 1.0, 0.95)
	pg_fill.shadow_color = Color(0.12, 0.82, 1.0, 0.65)
	pg_fill.shadow_size = 6
	progress.add_theme_stylebox_override("fill", pg_fill)
	root.add_child(progress)

	pause_panel = Control.new()
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.09, 0.78)
	pause_panel.add_child(dim)
	var title := _label(pause_panel, I18n.t("PAUSED"), 0, 300, 64, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 300
	title.offset_bottom = 380
	_button(pause_panel, I18n.t("▶  Resume"), 790, 400, 340, 66, _on_resume)
	_button(pause_panel, I18n.t("↺  Restart"), 790, 478, 340, 66, _on_restart)
	_button(pause_panel, I18n.t("✕  Quit"), 790, 556, 340, 66, _on_quit)

## Small dark translucent HUD chip button (pause / quit), matching the
## overall style instead of Godot's default gray theme.
func _hud_chip(text: String, left: float, right: float) -> Button:
	var b := Button.new()
	b.text = text
	b.set_anchors_preset(Control.PRESET_TOP_LEFT)
	b.offset_left = left
	b.offset_top = 40.0
	b.offset_right = right
	b.offset_bottom = 84.0
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", Color(0.85, 0.93, 1.0))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color(0.3, 0.85, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.08, 0.18, 0.72)
	sb.border_width_left = 3
	sb.border_color = Color(0.3, 0.85, 1.0, 0.55)
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	var sbh := sb.duplicate()
	sbh.bg_color = Color(0.3, 0.85, 1.0, 0.16)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbh)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

func _label(parent: Control, text: String, x: float, y: float, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.position = Vector2(x, y)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _corner_label(parent: Control, text: String, preset: Control.LayoutPreset,
		x: float, y: float, w: float, h: float, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.set_anchors_preset(preset)
	l.offset_left = x
	l.offset_right = x + w
	l.offset_top = y
	l.offset_bottom = y + h
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", int(h) - 8)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(color.r, color.g, color.b, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 0)
	l.add_theme_constant_override("shadow_outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _button(parent: Control, text: String, x: float, y: float, w: float, h: float, cb: Callable) -> void:
	# UiKit-styled menu button (default gray theme buttons looked off-brand).
	var b := UiKit.menu_button(text, cb, 24)
	b.position = Vector2(x, y)
	b.size = Vector2(w, h)
	parent.add_child(b)

func _process(delta: float) -> void:
	LineTrack.set_viewport_size(get_viewport_rect().size)
	if not started or paused or finished_flag or chart == null:
		return
	var _pu0 := Time.get_ticks_usec()
	elapsed_ms += delta * 1000.0
	if audio != null and audio.stream != null and audio.playing:
		song_time = audio.get_playback_position() * 1000.0
	else:
		song_time = elapsed_ms
	song_time -= offset_ms

	notes_renderer.set_time(song_time)
	line_renderer.set_time(song_time)
	judge_zones.set_time(song_time)
	key_cells.set_time(song_time)
	backdrop.pulse = maxf(backdrop.pulse, 0.0)

	if post_mat != null and _post_rect != null:
		var active := effects.flash_amount > 0.005 or effects.aberration > 0.005
		# Mount the screen-copy shader only while a hit effect is alive.
		var want_mat: Material = post_mat if active else null
		if _post_rect.material != want_mat:
			_post_rect.material = want_mat
		if active:
			post_mat.set_shader_parameter("flash", effects.flash_amount)
			post_mat.set_shader_parameter("flash_color", effects.flash_color)
			post_mat.set_shader_parameter("aberration", effects.aberration)

	if _chord_fx_pending and song_time - _chord_bucket_t > CHORD_WINDOW_MS:
		_flush_chord_fx()
	_check_misses()
	_update_holds()
	_keyboard_catch_drags()
	_update_line_follow(delta)
	_process_chart_effects()
	_update_hud(delta)

	if song_time > end_ms:
		_finish()
	perf_process_us += float(Time.get_ticks_usec() - _pu0)
	perf_process_calls += 1

const KEY_CELL_KEYS: Array[int] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5,
		KEY_6, KEY_7, KEY_8, KEY_9, KEY_0]

func _cell_of_key(event: InputEventKey) -> int:
	var code: int = event.physical_keycode if event.physical_keycode != KEY_NONE \
			else event.keycode
	for k in range(KEY_CELL_KEYS.size()):
		if KEY_CELL_KEYS[k] == code:
			return k
	return -1

func _input(event: InputEvent) -> void:
	if not started or finished_flag:
		return
	if event.is_action_pressed("pause_game"):
		_toggle_pause()
		return
	if paused:
		return
	if event is InputEventKey and not event.is_echo():
		var cell := _cell_of_key(event)
		if cell >= 0:
			key_cells.set_pressed(cell, event.pressed)
			if event.pressed:
				# Two adjacent keys pressed back-to-back form a flick swipe.
				if not _try_key_flick(cell):
					_try_hit_cell(cell)
				_last_key_cell = cell
				_last_key_press_ms = song_time
			return
		for i in range(4):
			if event.is_action_pressed("lane_%d" % i):
				_try_hit(i, Vector2(-9999, -9999))
				return
	elif event is InputEventMouseButton:
		if event.pressed:
			pointer_down = true
			pointer_pos = event.position
			pointer_travel = 0.0
			_pointer_press(event.position)
		elif pointer_down:
			pointer_down = false
	elif event is InputEventMouseMotion and pointer_down:
		pointer_travel += event.relative.length()
		pointer_pos = event.position
		_pointer_catch_drag()
		_pointer_try_flick()
	elif event is InputEventScreenTouch:
		if event.pressed:
			pointer_down = true
			pointer_pos = event.position
			pointer_travel = 0.0
			_pointer_press(event.position)
		elif pointer_down:
			pointer_down = false
	elif event is InputEventScreenDrag and pointer_down:
		pointer_travel += event.relative.length()
		pointer_pos = event.position
		_pointer_catch_drag()
		_pointer_try_flick()

const HOLD_RELEASE_GRACE_MS := 200.0
# Phigros: a BRIEF release doesn't break a hold (approx. an eighth-note).

func _hit_window(type: int) -> float:
	# Phigros per-type judgement reach (ms around the note time):
	# tap P80/G180/B220; hold no Bad (G180); drag Perfect-only +/-100;
	# flick Perfect-only +/-140.
	match type:
		EndChart.DRAG:
			return 100.0
		EndChart.FLICK:
			return 140.0
		EndChart.HOLD:
			return 180.0
	return 220.0

func _grade_for_note(type: int, dt: float) -> int:
	# Drag/Flick have no Good/Bad in Phigros — inside their window it is
	# always PERFECT (callers only hit them inside the window anyway).
	if type == EndChart.DRAG or type == EndChart.FLICK:
		return EndJudge.Grade.PERFECT
	var g := judge.grade_for(dt)
	if type == EndChart.HOLD and g == EndJudge.Grade.BAD:
		return EndJudge.Grade.MISS  # holds can't take a Bad
	return g

func _window_lower_bound(t_min: float) -> int:
	# First index with _nts[i] >= t_min (notes are sorted by time).
	var lo := 0
	var hi := _nts.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if _nts[mid] < t_min:
			lo = mid + 1
		else:
			hi = mid
	return lo

func _pick_earliest(cands: Array[int]) -> int:
	# Phigros: one click judges exactly one Tap/Hold — the EARLIEST one
	# that can still be judged.
	var best := -1
	var best_t := INF
	for i in cands:
		if _nts[i] < best_t:
			best_t = _nts[i]
			best = i
	return best

func _try_key_flick(cell: int) -> bool:
	# Keyboard flick: two adjacent number keys pressed quickly (e.g. 1 then 2)
	# act as a swipe across the cells. Only the FLICK note type is judged here,
	# within the Phigros flick window (+/-140ms, Perfect only). Returns true if
	# a flick was consumed so the same key press isn't also treated as a tap.
	if chart == null or tracks.is_empty():
		return false
	if _last_key_cell < 0 or absi(cell - _last_key_cell) != 1:
		return false
	if song_time - _last_key_press_ms > FLICK_KEY_SEQ_MS:
		return false
	var from_cell := _last_key_cell
	var i := _window_lower_bound(song_time - 140.0)
	var t_max := song_time + 140.0
	var nn := _nts.size()
	var best := -1
	var best_dt := INF
	while i < nn and _nts[i] <= t_max:
		if states[i] == 0 and _ntypes[i] == EndChart.FLICK:
			# Trackless: the cell is decided by the chart's frozen x only.
			var note_cell := LineTrack.cell_of_x(_nxs[i])
			if note_cell == from_cell or note_cell == cell:
				var dt := absf(song_time - _nts[i])
				if dt < best_dt:
					best_dt = dt
					best = i
		i += 1
	if best < 0:
		return false
	# Consume the first press so it can't later pair into a second flick.
	_last_key_cell = -1
	_apply_hit(best, cell)
	return true

func _try_hit_cell(cell: int) -> void:
	# Keyboard cell hit: project each pending note onto the main judgment
	# line and only accept notes whose projection falls inside the cell.
	# FLICK is excluded (it needs a two-key swipe — see _try_key_flick); the
	# note shows a SWIPE! hint instead. Each candidate must ALSO be inside its
	# own type's judgement window (drag +/-100, hold +/-180, tap +/-220).
	if chart == null or tracks.is_empty():
		return
	var cands: Array[int] = []
	var nag := -1
	var nag_abs := INF
	var i := _window_lower_bound(song_time - 220.0)
	var t_max := song_time + 220.0
	var nn := _nts.size()
	while i < nn and _nts[i] <= t_max:
		# Trackless touch test: a key touches a note when the note's FIXED
		# chart x falls inside that key's cell. No line-pose projection.
		if states[i] == 0 and absf(song_time - _nts[i]) <= _hit_window(_ntypes[i]) \
				and LineTrack.cell_of_x(_nxs[i]) == cell:
			if _ntypes[i] != EndChart.FLICK:
				cands.append(i)
			elif absf(song_time - _nts[i]) < nag_abs:
				nag_abs = absf(song_time - _nts[i])
				nag = i
		i += 1
	var best := _pick_earliest(cands)
	if best >= 0:
		_apply_hit(best, cell)
		return
	if nag >= 0 and not _flick_nagged.has(nag):
		_flick_nagged[nag] = true
		effects.spawn_text(_note_pos_at(_nlines[nag], _nxs[nag]) + Vector2(0, -42),
				I18n.t("SWIPE!"), Color(1.0, 0.72, 0.9))

func _track_for(id: int) -> LineTrack:
	for tr in tracks:
		if tr.line_id == id:
			return tr
	return tracks[0] if not tracks.is_empty() else LineTrack.new()

func _note_pos(n: Dictionary) -> Vector2:
	# Sample the line pose at the current time; the note's horizontal offset
	# is its frozen chart x (never re-derived from the line's visible span).
	var line_id := int(n.get("line", 0))
	var x := float(n.get("x", LineTrack.x_of_cell(int(n.get("lane", 0)))))
	return _note_pos_at(line_id, x)

func _note_pos_at(line_id: int, x: float) -> Vector2:
	var st := _track_for(line_id).sample(song_time)
	return st.pos + st.direction * LineTrack.x_to_offset(x)

func _try_hit(lane: int, pos: Vector2) -> void:
	# Legacy DFJK lane keys. Pointer taps do NOT trigger flicks (they need
	# a swipe) and lane keys are keyboard presses, so they don't either.
	var cands: Array[int] = []
	var i := _window_lower_bound(song_time - 220.0)
	var t_max := song_time + 220.0
	var nn := _nts.size()
	while i < nn and _nts[i] <= t_max:
		if states[i] == 0 and _ntypes[i] != EndChart.FLICK \
				and absf(song_time - _nts[i]) <= _hit_window(_ntypes[i]):
			if lane >= 0:
				if LineTrack.cell_of_x(_nxs[i]) == lane:
					cands.append(i)
			elif pos.distance_to(_note_pos_at(_nlines[i], _nxs[i])) <= 130.0:
				cands.append(i)
		i += 1
	var best := _pick_earliest(cands)
	if best < 0:
		return
	if lane < 0:
		_apply_hit(best, -1)  # bind holds to the pointer
		return
	_apply_hit(best, -2)

func _pointer_press(pos: Vector2) -> void:
	var cands: Array[int] = []
	var nag := -1
	var nag_abs := INF
	var i := _window_lower_bound(song_time - 220.0)
	var t_max := song_time + 220.0
	var nn := _nts.size()
	while i < nn and _nts[i] <= t_max:
		if states[i] == 0:
			var dt := absf(song_time - _nts[i])
			var dist := pos.distance_to(_note_pos_at(_nlines[i], _nxs[i]))
			if dist <= 130.0 and _ntypes[i] != EndChart.FLICK \
					and dt <= _hit_window(_ntypes[i]):
				cands.append(i)
			elif _ntypes[i] == EndChart.FLICK and dist <= 150.0:
				# a plain tap doesn't trigger a flick — remember for the hint
				var ad := absf(song_time - _nts[i])
				if ad < nag_abs:
					nag_abs = ad
					nag = i
		i += 1
	var best := _pick_earliest(cands)
	if best >= 0:
		_apply_hit(best, -1)
		return
	if nag >= 0 and not _flick_nagged.has(nag):
		_flick_nagged[nag] = true
		effects.spawn_text(_note_pos_at(_nlines[nag], _nxs[nag]) + Vector2(0, -42),
				I18n.t("SWIPE!"), Color(1.0, 0.72, 0.9))

func _pointer_try_flick() -> void:
	# Flick = swipe in ANY direction: cumulative pointer travel near the note.
	# Phigros flick window: +/-140ms, Perfect only.
	if pointer_travel < FLICK_SWIPE_MIN:
		return
	var cands: Array[int] = []
	var i := _window_lower_bound(song_time - 140.0)
	var t_max := song_time + 140.0
	var nn := _nts.size()
	while i < nn and _nts[i] <= t_max:
		if states[i] == 0 and _ntypes[i] == EndChart.FLICK \
				and pointer_pos.distance_to(_note_pos_at(_nlines[i], _nxs[i])) <= 150.0:
			cands.append(i)
		i += 1
	var best := _pick_earliest(cands)
	if best >= 0:
		_apply_hit(best, -2)

func _pending_drags() -> Array[int]:
	# Unjudged drag notes inside the +/-100ms catch window. The cursor only
	# ever moves forward, so per-frame cost is bounded by the window size.
	while _drag_cursor < _nts.size() and (states[_drag_cursor] != 0
			or _nts[_drag_cursor] < song_time - 100.0):
		_drag_cursor += 1
	var out: Array[int] = []
	var i := _drag_cursor
	var t_max := song_time + 100.0
	while i < _nts.size() and _nts[i] <= t_max:
		if states[i] == 0 and _ntypes[i] == EndChart.DRAG:
			out.append(i)
		i += 1
	return out

func _pointer_catch_drag() -> void:
	# Drag = "catch it": pointer presence near the note is enough, no click.
	for i in _pending_drags():
		if pointer_pos.distance_to(_note_pos_at(_nlines[i], _nxs[i])) <= 130.0:
			_apply_hit(i, -2)

func _keyboard_catch_drags() -> void:
	# A held key catches drag notes that arrive inside its cell.
	if key_cells.pressed.is_empty():
		return
	# Trackless touch: use the note's frozen chart x directly. Projecting the
	# world position back through the live line pose can misplace DRAG notes
	# on rotating / hand-following lines.
	for i in _pending_drags():
		if key_cells.pressed.has(LineTrack.cell_of_x(_nxs[i])):
			_apply_hit(i, -2)

func _update_holds() -> void:
	# HOLD = press and hold until the tail. Phigros: a BRIEF release does
	# not break the hold, so a short grace window keeps it alive.
	for k in range(active_holds.size() - 1, -1, -1):
		var h: Dictionary = active_holds[k]
		var note := int(h["note"])
		var still := true
		match int(h["cell"]):
			-2:
				still = true  # untracked bind (legacy keys)
			-1:
				still = pointer_down
			_:
				still = key_cells.pressed.has(int(h["cell"]))
		if not still:
			var grace: float = float(h.get("grace_until", -1.0))
			if grace >= 0.0 and song_time < grace:
				continue  # inside the release grace — hold survives, body dimmed
			if grace < 0.0:
				h["grace_until"] = song_time + HOLD_RELEASE_GRACE_MS
				# Early release: the remaining body dims right away
				# (Phigros look). Re-pressing within the grace restores it.
				notes_renderer.mark(note, 3)
				continue  # first frame of release: start the grace window
			active_holds.remove_at(k)
			states[note] = 2
			notes_renderer.mark(note, 3)  # lost: body STAYS dim until tail passes
			# v4.0.1 bug fix: the head judgment was banked on press. Undo it
			# before registering MISS, otherwise one note counts twice and
			# accuracy never drops on a broken hold.
			judge.retract(int(h.get("grade", EndJudge.Grade.PERFECT)),
					float(h.get("dt", 0.0)))
			# v4.1.1: if the head hit created the combo peak and no later hit
			# beat it, roll that phantom peak back before banking the MISS.
			var head_combo := int(h.get("head_combo", judge.combo))
			if judge.max_combo <= head_combo:
				judge.max_combo = int(h.get("max_combo_before", 0))
			judge.register(EndJudge.Grade.MISS)
			judge.break_chord_chain()
			effects.spawn_text(_note_pos(chart.notes[note]) + Vector2(0, -30),
					I18n.t("LOST"), Color(1.0, 0.35, 0.45))
		else:
			if float(h.get("grace_until", -1.0)) >= 0.0:
				h["grace_until"] = -1.0
				notes_renderer.mark(note, 1)  # re-pressed in grace: undim
			if song_time >= float(h["tail"]):
				active_holds.remove_at(k)
				states[note] = 2  # held through the tail: done, stop drawing
				notes_renderer.mark(note, 2)

func _apply_hit(best: int, bind_cell: int = -2) -> void:
	# Defense in depth: no hit may land outside its own type's window.
	# Callers pre-filter, but a rejected late press must NOT judge (Phigros
	# would simply leave the note unjudged — it can still be missed later).
	var n2: Dictionary = chart.notes[best]
	var n_type := int(n2.get("type", 0))
	var dt2 := song_time - float(n2.get("t", 0.0))
	if absf(dt2) > _hit_window(n_type):
		return
	var grade := _grade_for_note(n_type, dt2)
	var hit_pos := _note_pos(n2)
	_spawn_line_note(n2, best, hit_pos)
	# v4.0.1 CHORD: notes sharing a timestamp and hit within a tight window
	# build a chain. Tracked separately so Phigros accuracy/score stay canonical.
	_register_chord_hit(hit_pos)

	# Phigros: Perfect/Gold fx, Good/Blue fx, Bad = dark red fading note.
	states[best] = 1 if (grade == EndJudge.Grade.PERFECT
			or grade == EndJudge.Grade.GOOD) else 2
	notes_renderer.mark(best, states[best])
	# v4.1.1: snapshot the combo state before banking this note. A broken
	# HOLD retracts its head grade later and must not leave a phantom max combo.
	var combo_before_head := judge.combo
	var max_combo_before_head := judge.max_combo
	judge.register(grade, dt2)
	var head_combo := judge.combo
	if grade == EndJudge.Grade.BAD:
		judge.break_chord_chain()
	if judge_zones != null:
		judge_zones.pulse(int(n2.get("line", 0)), int(n2.get("lane", 0)))
	if line_renderer != null and grade <= EndJudge.Grade.GOOD:
		var line_flash := Color(1.0, 0.85, 0.35) if grade == EndJudge.Grade.PERFECT \
				else Color(0.45, 0.78, 1.0)
		line_renderer.pulse(hit_pos, line_flash)
	# Hold: the input that hit the head must stay down until the tail.
	if int(n2.get("type", 0)) == EndChart.HOLD and states[best] == 1:
		active_holds.append({"note": best, "cell": bind_cell,
				"tail": float(n2.get("t", 0.0)) + float(n2.get("d", 0.0)),
				"grace_until": -1.0, "grade": grade, "dt": dt2,
				"max_combo_before": max_combo_before_head, "head_combo": head_combo,
				"combo_before": combo_before_head})
	if judge.combo > 0 and judge.combo % 50 == 0:
		effects.spawn_combo(judge.combo)
	# Judgement colours follow Phigros: Perfect gold, Good blue, Bad red.
	var grade_cols := [
		Color(1.0, 0.84, 0.25), Color(0.45, 0.78, 1.0),
		Color(0.85, 0.30, 0.32), Color(1.0, 0.42, 0.52),
	]
	effects.spawn_hit(hit_pos, grade, grade_cols[grade], judge.combo)
	effects.spawn_text(hit_pos + Vector2(0, -42), EndJudge.GRADE_NAMES[grade], grade_cols[grade])
	backdrop.hit_pulse()

func _register_chord_hit(pos: Vector2) -> void:
	# Group hits that land within CHORD_WINDOW_MS of each other. Each bucket
	# of >=2 notes is one CHORD; its size feeds the style stats and FX.
	if song_time - _chord_bucket_t > CHORD_WINDOW_MS or song_time < _chord_bucket_t:
		_flush_chord_fx()
		_chord_bucket_t = song_time
		_chord_bucket_size = 0
		_chord_bucket_pos = pos
	_chord_bucket_size += 1
	_chord_bucket_pos = pos
	if _chord_bucket_size >= 2:
		judge.register_chord(_chord_bucket_size)
		_chord_fx_pending = true

func _flush_chord_fx() -> void:
	if not _chord_fx_pending or _chord_bucket_size < 2:
		return
	_chord_fx_pending = false
	var size := _chord_bucket_size
	var chain := judge.chord_chain
	effects.spawn_text(_chord_bucket_pos + Vector2(0, -74),
			I18n.t("CHORD x%d") % size, Color(1.0, 0.9, 0.45))
	if chain >= 2:
		effects.spawn_text(_chord_bucket_pos + Vector2(0, -108),
				I18n.t("CHORD CHAIN %d") % chain, Color(1.0, 0.68, 0.35))
	if chain > 0 and chain % 10 == 0:
		effects.spawn_combo(chain)
	backdrop.hit_pulse()
	if line_renderer != null:
		line_renderer.pulse(_chord_bucket_pos, Color(1.0, 0.9, 0.4))

func _spawn_line_note(n: Dictionary, index: int, pos: Vector2) -> void:
	if int(n.get("type", 0)) != EndChart.LINE_NOTE:
		return
	# A line-note births a REAL judgment line: keyframes come from the chart
	# ("line_kfs"), the new line is added to the live track list, and notes
	# whose "line" equals the spawned id will ride it.
	var kfs_v: Variant = n.get("line_kfs", [])
	var new_id := int(n.get("spawn_line", 0))
	if new_id > 0 and kfs_v is Array and not (kfs_v as Array).is_empty():
		for tr in tracks:
			if tr.line_id == new_id:
				return  # already spawned
		var kfs: Array[Dictionary] = []
		for e in kfs_v:
			if e is Dictionary:
				kfs.append(e)
		tracks.append(LineTrack.new(kfs, new_id, true))
		return
	# Fallback: purely visual burst line at the hit position.
	var rot := float(n.get("line_rot", deg_to_rad(90.0)))
	var kfs2: Array[Dictionary] = [
		{"t": song_time, "x": pos.x, "y": pos.y, "rot": rot, "sx": 1.0, "sy": 1.0, "alpha": 1.0},
		{"t": song_time + 1400.0, "x": pos.x, "y": pos.y, "rot": rot, "sx": 1.25, "sy": 1.25, "alpha": 0.9},
		{"t": song_time + 2400.0, "x": pos.x, "y": pos.y, "rot": rot, "sx": 1.4, "sy": 1.4, "alpha": 0.0},
	]
	line_renderer.add_transient(LineTrack.new(kfs2, 1000 + index))

func _check_misses() -> void:
	# Cursor-based: notes are time-sorted, so everything fully past the
	# widest window (220ms) is resolved once and skipped forever after.
	if song_time < _last_song_time - 1.0:
		_miss_cursor = 0  # time rewound (restart/seek)
		_drag_cursor = 0
	_last_song_time = song_time
	var nn := _nts.size()
	while _miss_cursor < nn and song_time > _nts[_miss_cursor] + 220.0:
		if states[_miss_cursor] == 0:
			_miss_one(_miss_cursor)
		_miss_cursor += 1
	# Borderline band: notes at/past the line — check their OWN window
	# (tap 220 / hold 180 (no Bad) / drag 100 / flick 140).
	var i := _miss_cursor
	while i < nn and _nts[i] <= song_time:
		if states[i] == 0 and song_time > _nts[i] + _hit_window(_ntypes[i]):
			_miss_one(i)
		i += 1

func _miss_one(i: int) -> void:
	states[i] = 2
	notes_renderer.mark(i, 2)
	judge.register(EndJudge.Grade.MISS)
	judge.break_chord_chain()
	effects.spawn_text(_note_pos_at(_nlines[i], _nxs[i]) + Vector2(0, -30),
			I18n.t("MISS"), Color(1.0, 0.35, 0.45))

func _process_chart_effects() -> void:
	while effect_cursor < chart.effects.size():
		var e: Dictionary = chart.effects[effect_cursor]
		if float(e.get("t", 0.0)) > song_time:
			break
		match String(e.get("type", "")):
			"flash":
				effects.flash(Color(1, 1, 1), float(e.get("amount", 0.4)))
			"shake":
				effects.shake(float(e.get("amount", 10.0)))
		effect_cursor += 1

func _update_hud(delta: float) -> void:
	_display_score = lerpf(_display_score, float(judge.score()), clampf(delta * 9.0, 0.0, 1.0))
	score_label.text = "%07d" % int(round(_display_score))
	if judge.combo != _display_combo:
		_display_combo = judge.combo
		combo_label.text = (I18n.t("%d  COMBO") % judge.combo) if judge.combo > 1 else ""
		if judge.combo > 1:
			combo_label.pivot_offset = combo_label.size * 0.5
			combo_label.scale = Vector2(1.32, 1.32)
			if _combo_tween != null and _combo_tween.is_valid():
				_combo_tween.kill()
			_combo_tween = create_tween()
			_combo_tween.tween_property(combo_label, "scale", Vector2.ONE, 0.22) \
					.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	acc_label.text = "%.4f%%" % (judge.accuracy() * 100.0)
	progress.value = clampf(song_time / maxf(end_ms, 1.0) * 100.0, 0.0, 100.0)
	if fps_label != null:
		fps_label.text = "FPS %d" % Engine.get_frames_per_second()

func _toggle_pause() -> void:
	paused = not paused
	pause_panel.visible = paused
	if paused:
		key_cells.clear_all()
		active_holds.clear()  # forgiving: no hold penalty on pause
		pointer_down = false
	if audio != null and audio.stream != null:
		audio.stream_paused = paused

func _on_resume() -> void:
	_toggle_pause()

func _on_restart() -> void:
	if finished_flag:
		return
	finished_flag = true
	if audio != null:
		audio.stop()
	get_parent().start_game(pack_info, difficulty_name)

func _on_quit() -> void:
	if finished_flag:
		return
	finished_flag = true
	if audio != null:
		audio.stop()
	get_parent().show_select()

func _finish() -> void:
	if finished_flag:
		return
	_flush_chord_fx()
	finished_flag = true
	if audio != null:
		audio.stop()
	finished.emit(judge.summary(), pack_info, difficulty_name)
