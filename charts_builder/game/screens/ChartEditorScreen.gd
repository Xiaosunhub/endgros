class_name ChartEditorScreen
extends Control
## Endergros_charts_build — in-game chart editor.
##
## Pick a song (audio + art borrowed from an installed pack), place notes on
## a 10-lane playfield (keys 1-0) against the beat grid, then export a playable .endmsc
## into the local library (user://endgros_packs).

signal back_requested

const PX_PER_MS := 0.22
const TYPE_NAMES := {0: "Tap", 1: "Hold", 2: "Flick", 3: "Drag"}
const TYPE_COLORS := {
	0: Color(0.04, 0.74, 0.97),
	1: Color(1.0, 0.62, 0.25),
	2: Color(1.0, 0.42, 0.65),
	3: Color(1.0, 0.85, 0.25),
}
const DIFFS := ["EZ", "HD", "IN", "Im", "AT"]
const LANE_COUNT := 10
const NOTE_X0 := 400.0
const NOTE_DX := 86.6667

## Local x<->cell helpers (self-contained so the standalone builder needs no
## LineTrack class). Mirrors LineTrack so exported charts match gameplay.
func _cell_of_x(x: float) -> int:
	return clampi(int(round((x - NOTE_X0) / NOTE_DX)), 0, LANE_COUNT - 1)

func _x_of_cell(cell: int) -> float:
	return NOTE_X0 + float(clampi(cell, 0, LANE_COUNT - 1)) * NOTE_DX

var songs: Array[Dictionary] = []
var song_idx := -1
var audio_player: AudioStreamPlayer
var audio_len_ms := 0.0
var playing := false
var now_ms := 0.0

## Imported-audio mode: build a brand-new song from a local audio file instead
## of only re-charting installed packs. `import_bytes` is packed on export.
var imported_audio_path := ""      # user:// path the decoder plays from
var imported_audio_name := ""      # display name in the audio-source label
var imported_audio_bytes := PackedByteArray()
var imported_audio_ext := "ogg"
var import_file_dialog: FileDialog

var bpm := 120.0
var snap_div := 4
var note_type := 0
var hold_beats := 1.0

var diff_notes := {}          # "EZ" -> Array[Dictionary]
var current_diff := "EZ"
var undo_stack: Array[Dictionary] = []
## Per-song visual fx (normalized ChartLoader fx dict). Loaded from the source
## pack manifest when a song is selected; edited in the FX panel; written to
## manifest["fx"] on export.
var fx_spec: Dictionary = ChartLoader.normalize_fx({})
var fx_panel: Control = null
var fx_slider_labels := {}    # key -> Label showing the current value
var fx_pickers := {}          # key ("n0","n1","n2","line","hit","grid") -> ColorPickerButton

var song_id_edit: LineEdit
var title_edit: LineEdit
var artist_edit: LineEdit
var bpm_edit: LineEdit
var level_edit: LineEdit
var status_label: Label
var count_label: Label
var type_buttons: Array[Button] = []

# playfield geometry, recomputed every frame in _draw
var field_left := 0.0
var field_w := 0.0
var y_line := 0.0
var view_h := 0.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	songs = SongLibrary.all_songs()
	diff_notes = {}
	for d in DIFFS:
		diff_notes[d] = []
	audio_player = AudioStreamPlayer.new()
	add_child(audio_player)
	_build_ui()
	if not songs.is_empty():
		_select_song(0)

func _build_ui() -> void:
	var vw := get_viewport_rect().size.x

	var title := Label.new()
	title.text = "Endergros_charts_build"
	title.position = Vector2(16, 8)
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.7, 0.95, 1.0))
	add_child(title)

	var back := Button.new()
	back.text = "◀ BACK"
	back.position = Vector2(vw - 130, 8)
	back.size = Vector2(114, 34)
	back.pressed.connect(func() -> void: back_requested.emit())
	add_child(back)

	# ---- left rail: song source + metadata
	var rail_x := 16.0
	var y := 56.0
	_add_label(Vector2(rail_x, y), "AUDIO SOURCE", 14); y += 24
	var prev := Button.new(); prev.text = "◀"
	prev.position = Vector2(rail_x, y); prev.size = Vector2(36, 30)
	prev.pressed.connect(func() -> void: _select_song(-1))
	add_child(prev)
	var next := Button.new(); next.text = "▶"
	next.position = Vector2(rail_x + 40, y); next.size = Vector2(36, 30)
	next.pressed.connect(func() -> void: _select_song(1))
	add_child(next)
	var song_label := Label.new()
	song_label.name = "SongLabel"
	song_label.position = Vector2(rail_x + 86, y + 4)
	song_label.add_theme_font_size_override("font_size", 15)
	add_child(song_label)
	y += 34
	# Import a local audio file to create a NEW song (not just re-chart packs).
	var imp := Button.new()
	imp.text = "IMPORT AUDIO  (new song)"
	imp.position = Vector2(rail_x, y)
	imp.size = Vector2(240, 30)
	imp.pressed.connect(_on_import_audio)
	add_child(imp)
	import_file_dialog = FileDialog.new()
	import_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	import_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	import_file_dialog.filters = ["*.mp3;MP3", "*.ogg;OGG", "*.wav;WAV"]
	import_file_dialog.use_native_dialog = true
	import_file_dialog.file_selected.connect(_on_audio_file_selected)
	add_child(import_file_dialog)
	y += 42

	song_id_edit = _meta_row("Song ID", rail_x, y, "my_song"); y += 34
	title_edit = _meta_row("Title", rail_x, y, "My Song"); y += 34
	artist_edit = _meta_row("Artist", rail_x, y, "Unknown"); y += 34
	bpm_edit = _meta_row("BPM", rail_x, y, "120.0"); y += 34
	level_edit = _meta_row("Level", rail_x, y, "10"); y += 34

	# ---- difficulty tabs
	_add_label(Vector2(rail_x, y), "DIFFICULTY", 14); y += 24
	for i in range(DIFFS.size()):
		var db := Button.new()
		db.text = DIFFS[i]
		db.position = Vector2(rail_x + i * 62, y)
		db.size = Vector2(58, 30)
		db.pressed.connect(_on_diff_pressed.bind(DIFFS[i]))
		db.name = "Diff_" + DIFFS[i]
		add_child(db)
	y += 40

	# ---- note type
	_add_label(Vector2(rail_x, y), "NOTE TYPE  (keys 1-4)", 14); y += 24
	var type_names := ["Tap", "Hold", "Flick", "Drag"]
	for i in range(4):
		var tb := Button.new()
		tb.text = type_names[i]
		tb.position = Vector2(rail_x + (i % 2) * 92, y + (i / 2) * 34)
		tb.size = Vector2(88, 30)
		tb.pressed.connect(_on_type_pressed.bind(i))
		add_child(tb)
		type_buttons.append(tb)
	y += 78

	# ---- hold length
	_add_label(Vector2(rail_x, y), "HOLD LENGTH", 14); y += 24
	for i in range(4):
		var bl: float = [0.5, 1.0, 2.0, 4.0][i]
		var hb := Button.new()
		hb.text = str(bl) + (" beats" if bl > 1.0 else " beat")
		hb.position = Vector2(rail_x + i * 74, y)
		hb.size = Vector2(70, 28)
		hb.pressed.connect(func() -> void: hold_beats = bl)
		add_child(hb)
	y += 40

	# ---- snap grid
	_add_label(Vector2(rail_x, y), "SNAP (1/n beat)", 14); y += 24
	for i in range(6):
		var dv: int = [1, 2, 3, 4, 6, 8][i]
		var sb := Button.new()
		sb.text = "1/%d" % dv
		sb.position = Vector2(rail_x + i * 52, y)
		sb.size = Vector2(48, 28)
		sb.pressed.connect(_on_snap_pressed.bind(dv))
		add_child(sb)
	y += 40

	# ---- export
	var export_btn := Button.new()
	export_btn.text = "EXPORT .endmsc"
	export_btn.position = Vector2(rail_x, y)
	export_btn.size = Vector2(240, 40)
	export_btn.pressed.connect(_on_export)
	add_child(export_btn)
	y += 52

	status_label = Label.new()
	status_label.position = Vector2(rail_x, y)
	status_label.size = Vector2(360, 60)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 14)
	add_child(status_label)

	# ---- FX editor toggle + panel (overlays the left rail when open)
	var fx_btn := Button.new()
	fx_btn.text = "FX  ✦"
	fx_btn.position = Vector2(vw - 252, 8)
	fx_btn.size = Vector2(112, 34)
	fx_btn.pressed.connect(_toggle_fx_panel)
	add_child(fx_btn)
	_build_fx_panel(vw)

	# ---- bottom transport
	var bar_y := get_viewport_rect().size.y - 46.0
	var rew := Button.new(); rew.text = "|<"
	rew.position = Vector2(vw * 0.5 - 130, bar_y); rew.size = Vector2(56, 36)
	rew.pressed.connect(func() -> void: _seek(0.0))
	add_child(rew)
	var play := Button.new(); play.text = "PLAY / PAUSE (Space)"
	play.position = Vector2(vw * 0.5 - 90, bar_y); play.size = Vector2(180, 36)
	play.pressed.connect(_toggle_play)
	add_child(play)

	count_label = Label.new()
	count_label.position = Vector2(vw * 0.5 + 120, bar_y + 8)
	count_label.add_theme_font_size_override("font_size", 16)
	add_child(count_label)
	_refresh_labels()

func _meta_row(label: String, x: float, y: float, def: String) -> LineEdit:
	_add_label(Vector2(x, y), label, 13)
	var e := LineEdit.new()
	e.text = def
	e.position = Vector2(x + 90, y - 2)
	e.size = Vector2(210, 28)
	add_child(e)
	return e

## ---------------- FX editor panel -------------------------------------------
## Overlays the left rail while open. Edits the per-song fx dict that is
## written to manifest["fx"] on export and consumed by the game renderers.

func _toggle_fx_panel() -> void:
	if fx_panel != null:
		fx_panel.visible = not fx_panel.visible

func _build_fx_panel(vw: float) -> void:
	var vh := get_viewport_rect().size.y
	fx_panel = Control.new()
	fx_panel.visible = false
	add_child(fx_panel)

	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.08, 0.94)
	bg.position = Vector2(8, 52)
	bg.size = Vector2(372, vh - 104)
	fx_panel.add_child(bg)

	var title := Label.new()
	title.text = "SONG FX"
	title.position = Vector2(24, 62)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 0.95, 1.0))
	fx_panel.add_child(title)

	var y := 96.0
	_add_label(Vector2(24, y), "BACKGROUND NEBULAE", 12); y += 20
	for i in range(3):
		var cb := ColorPickerButton.new()
		cb.custom_minimum_size = Vector2(88, 26)
		cb.position = Vector2(24 + i * 108, y)
		cb.color = fx_spec["nebula"][i]
		cb.color_changed.connect(_on_fx_color.bind("n%d" % i))
		fx_panel.add_child(cb)
		fx_pickers["n%d" % i] = cb
	y += 40

	for spec in [["line", "JUDGMENT LINE"], ["hit", "HIT FX TINT"], ["grid", "GRID"]]:
		_add_label(Vector2(24, y), spec[1], 12); y += 20
		var cb := ColorPickerButton.new()
		cb.custom_minimum_size = Vector2(88, 26)
		cb.position = Vector2(24, y)
		cb.color = fx_spec[spec[0]]
		cb.color_changed.connect(_on_fx_color.bind(spec[0]))
		fx_panel.add_child(cb)
		fx_pickers[spec[0]] = cb
		y += 36

	# Judgment line style: stock bar vs row of note capsules.
	_add_label(Vector2(24, y), "LINE STYLE", 12); y += 20
	var ls_btn := Button.new()
	ls_btn.name = "FxLineStyle"
	ls_btn.custom_minimum_size = Vector2(200, 26)
	ls_btn.position = Vector2(24, y)
	ls_btn.pressed.connect(_toggle_line_style)
	fx_panel.add_child(ls_btn)
	y += 34

	for spec in [["flash", "FLASH"], ["shake", "SHAKE"], ["stars", "STARS"], ["streaks", "STREAKS"]]:
		_add_label(Vector2(24, y), spec[1], 12)
		var vl := Label.new()
		vl.position = Vector2(110, y)
		vl.add_theme_font_size_override("font_size", 12)
		vl.text = "%.2fx" % float(fx_spec[spec[0]])
		fx_panel.add_child(vl)
		fx_slider_labels[spec[0]] = vl
		y += 18
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 2.0
		sl.step = 0.05
		sl.value = float(fx_spec[spec[0]])
		sl.position = Vector2(24, y)
		sl.size = Vector2(330, 16)
		sl.value_changed.connect(_on_fx_slider.bind(spec[0]))
		fx_panel.add_child(sl)
		y += 26

	y += 10
	var reset := Button.new()
	reset.text = "RESET DEFAULT"
	reset.position = Vector2(24, y)
	reset.size = Vector2(160, 30)
	reset.pressed.connect(_on_fx_reset)
	fx_panel.add_child(reset)

func _on_fx_color(key: String, col: Color) -> void:
	if key.begins_with("n"):
		var idx := int(key.substr(1))
		var neb: Array = fx_spec["nebula"]
		neb[idx] = col
	else:
		fx_spec[key] = col

func _on_fx_slider(key: String, v: float) -> void:
	fx_spec[key] = v
	var vl: Label = fx_slider_labels.get(key, null)
	if vl != null:
		vl.text = "%.2fx" % v

func _toggle_line_style() -> void:
	fx_spec["line_style"] = (int(fx_spec.get("line_style", 0)) + 1) % 3
	_sync_fx_controls()

func _on_fx_reset() -> void:
	fx_spec = ChartLoader.normalize_fx({})
	_sync_fx_controls()

func _sync_fx_controls() -> void:
	for i in range(3):
		var cb: ColorPickerButton = fx_pickers.get("n%d" % i, null)
		if cb != null:
			cb.color = fx_spec["nebula"][i]
	for k in ["line", "hit", "grid"]:
		var cb2: ColorPickerButton = fx_pickers.get(k, null)
		if cb2 != null:
			cb2.color = fx_spec[k]
	for k in ["flash", "shake", "stars", "streaks"]:
		var vl: Label = fx_slider_labels.get(k, null)
		if vl != null:
			vl.text = "%.2fx" % float(fx_spec[k])
	var ls_btn := fx_panel.find_child("FxLineStyle", true, false) as Button
	if ls_btn != null:
		match int(fx_spec.get("line_style", 0)):
			1: ls_btn.text = "LINE: NOTES AS LINE"
			2: ls_btn.text = "LINE: SINGLE NOTE"
			_: ls_btn.text = "LINE: STOCK BAR"

## Live FX preview: a mini backdrop (nebulae + grid + judgment line) drawn in
## the lower part of the FX panel, so color choices read as they will in-game.
func _draw_fx_preview(panel_rect: Rect2) -> void:
	var pr := Rect2(panel_rect.position.x + 16.0, panel_rect.end.y - 190.0,
			panel_rect.size.x - 32.0, 170.0)
	draw_rect(pr, Color(0.008, 0.014, 0.042))
	var prev := Color(0.7, 0.8, 1.0, 0.6)
	draw_string(get_theme_default_font(),
			Vector2(pr.position.x + 6.0, pr.position.y + 14.0),
			"PREVIEW", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, prev)
	# nebulae
	var positions := [Vector2(0.22, 0.32), Vector2(0.78, 0.62), Vector2(0.5, 0.95)]
	for i in range(3):
		var c: Color = fx_spec["nebula"][i]
		var pc := Vector2(pr.position.x + positions[i].x * pr.size.x,
				pr.position.y + positions[i].y * pr.size.y)
		for k in range(4):
			var rr := (30.0 + float(k) * 22.0) * (pr.size.x / 340.0)
			draw_circle(pc, rr, Color(c.r, c.g, c.b, 0.05))
	# grid
	var gcol: Color = fx_spec["grid"]
	for gy in range(6):
		var yy := pr.position.y + 20.0 + float(gy) * 26.0
		if yy > pr.end.y:
			break
		draw_line(Vector2(pr.position.x, yy), Vector2(pr.end.x, yy),
				Color(gcol.r, gcol.g, gcol.b, 0.07), 1.0)
	for gx in range(9):
		var xx := pr.position.x + float(gx) * pr.size.x / 8.0
		draw_line(Vector2(xx, pr.position.y), Vector2(xx, pr.end.y),
				Color(gcol.r, gcol.g, gcol.b, 0.05), 1.0)
	# judgment line
	var lcol: Color = fx_spec["line"]
	var ly := pr.position.y + pr.size.y * 0.72
	draw_rect(Rect2(pr.position.x, ly - 9.0, pr.size.x, 18.0),
			Color(lcol.r, lcol.g, lcol.b, 0.10))
	if int(fx_spec.get("line_style", 0)) == 1:
		# discrete note capsules standing in for the bar
		var cw := 34.0
		var i2 := 0
		var xx2 := pr.position.x + 4.0
		while xx2 < pr.end.x - 4.0:
			var cap_a := 0.85 if i2 % 2 == 0 else 0.55
			draw_rect(Rect2(xx2, ly - 6.0, cw - 6.0, 12.0),
					Color(lcol.r, lcol.g, lcol.b, cap_a))
			draw_rect(Rect2(xx2 - 3.0, ly - 7.0, 3.0, 14.0),
					Color(lcol.r, lcol.g, lcol.b, cap_a * 0.8))
			xx2 += cw
			i2 += 1
	elif int(fx_spec.get("line_style", 0)) == 2:
		# a single note at the center of the line
		var cx2 := (pr.position.x + pr.end.x) * 0.5
		draw_rect(Rect2(cx2 - 17.0, ly - 7.0, 34.0, 14.0),
				Color(lcol.r, lcol.g, lcol.b, 0.9))
		draw_rect(Rect2(cx2 - 20.0, ly - 8.0, 3.0, 16.0),
				Color(lcol.r, lcol.g, lcol.b, 0.7))
	else:
		draw_rect(Rect2(pr.position.x, ly - 1.5, pr.size.x, 3.0), lcol)

func _add_label(pos: Vector2, text: String, size: int) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.75, 0.82, 0.95))
	add_child(l)

## A chart is authored against one audio source. Switching audio resets the
## note lanes/undo history so notes from a different song can't leak into it.
func _reset_notes() -> void:
	for d in DIFFS:
		diff_notes[d] = []
	undo_stack.clear()
	_refresh_count()

func _on_import_audio() -> void:
	import_file_dialog.popup_centered(Vector2(720, 480))

func _on_audio_file_selected(path: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		status_label.text = "cannot read audio: " + path
		return
	var nbytes: int = f.get_length()
	var bytes: PackedByteArray = f.get_buffer(nbytes)
	f.close()
	if bytes.is_empty():
		status_label.text = "audio file is empty"
		return
	var ext := path.get_extension().to_lower()
	if ext != "mp3" and ext != "ogg" and ext != "wav":
		status_label.text = "unsupported audio type: ." + ext
		return
	var staged := "user://_editor_imported_audio." + ext
	var tmp := FileAccess.open(staged, FileAccess.WRITE)
	if tmp == null:
		status_label.text = "cannot stage imported audio"
		return
	tmp.store_buffer(bytes)
	tmp.close()
	var stream := ChartLoader.load_audio(staged)
	if stream == null:
		status_label.text = "audio decode failed (.%s)" % ext
		return
	# Only commit the new source after it decodes; a failed import must not
	# leave stale bytes that would be exported with a broken chart.
	imported_audio_bytes = bytes
	imported_audio_path = staged
	imported_audio_ext = ext
	imported_audio_name = path.get_file()
	song_idx = -1
	_reset_notes()
	fx_spec = ChartLoader.normalize_fx({})
	_sync_fx_controls()
	audio_player.stop()
	playing = false
	audio_player.stream = stream
	audio_len_ms = stream.get_length() * 1000.0
	now_ms = 0.0
	# Seed metadata from the filename so a fresh song is one click from export.
	var base := path.get_file().get_basename()
	title_edit.text = base
	artist_edit.text = "Imported"
	song_id_edit.text = "custom_" + _sanitize_id(base)
	status_label.text = "imported %s (%.1f s)\nplace notes, then EXPORT" % [
			path.get_file(), audio_len_ms / 1000.0]
	_refresh_labels()

func _select_song(step: int) -> void:
	if songs.is_empty():
		return
	# Leaving imported-audio mode must clear its bytes, otherwise EXPORT would
	# silently pack the old imported song under the newly selected metadata.
	imported_audio_bytes = PackedByteArray()
	imported_audio_path = ""
	imported_audio_name = ""
	_reset_notes()
	song_idx = (song_idx + step + songs.size()) % songs.size() if song_idx >= 0 else 0
	var s := songs[song_idx]
	_load_audio_for(s)
	var m := _pack_manifest(s)
	bpm_edit.text = "%.1f" % float(m.get("bpm", 120.0))
	title_edit.text = String(m.get("title", "")) + " (edit)"
	artist_edit.text = String(m.get("artist", ""))
	song_id_edit.text = String(m.get("id", "song")) + "_edit"
	bpm = float(m.get("bpm", 120.0))
	fx_spec = ChartLoader.normalize_fx(m.get("fx", {}))
	_sync_fx_controls()
	_refresh_labels()

func _pack_manifest(s: Dictionary) -> Dictionary:
	var rd := ZIPReader.new()
	if rd.open(String(s.get("path", ""))) != OK:
		return {}
	var m: Variant = JSON.parse_string(rd.read_file("manifest.json").get_string_from_utf8())
	rd.close()
	return m if m is Dictionary else {}

func _load_audio_for(s: Dictionary) -> void:
	var rd := ZIPReader.new()
	if rd.open(String(s.get("path", ""))) != OK:
		status_label.text = "cannot open pack"
		return
	var m := _pack_manifest(s)
	var audio_rel := String(m.get("audio", ""))
	if audio_rel == "" or not rd.get_files().has(audio_rel):
		rd.close()
		status_label.text = "pack has no audio"
		return
	var bytes := rd.read_file(audio_rel)
	rd.close()
	var ext := audio_rel.get_extension().to_lower()
	var tmp := "user://_editor_audio." + ext
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var stream := ChartLoader.load_audio(tmp)
	if stream == null:
		status_label.text = "audio decode failed"
		return
	audio_player.stop()
	playing = false
	audio_player.stream = stream
	audio_len_ms = stream.get_length() * 1000.0
	now_ms = 0.0

func _on_diff_pressed(d: String) -> void:
	current_diff = d
	_refresh_labels()

func _on_type_pressed(t: int) -> void:
	note_type = t
	_refresh_labels()

func _on_snap_pressed(dv: int) -> void:
	snap_div = dv

func _toggle_play() -> void:
	if audio_player.stream == null:
		return
	if playing:
		audio_player.stop()
		playing = false
	else:
		audio_player.play(now_ms / 1000.0)
		playing = true

func _seek(t_ms: float) -> void:
	now_ms = clampf(t_ms, 0.0, maxf(audio_len_ms, 1.0))
	if playing:
		audio_player.play(now_ms / 1000.0)

func _process(_delta: float) -> void:
	if playing and audio_player.playing:
		now_ms = audio_player.get_playback_position() * 1000.0
		if now_ms >= audio_len_ms:
			playing = false
	queue_redraw()
	_refresh_count()

func _beat_ms() -> float:
	return 60000.0 / maxf(bpm, 1.0)

func _grid_ms() -> float:
	return _beat_ms() / float(snap_div)

func _snap_ms(t_ms: float) -> float:
	var g := _grid_ms()
	return maxf(0.0, roundf(t_ms / g) * g)

func _field_rect() -> Rect2:
	var vp := get_viewport_rect().size
	var w := clampf(vp.x - 380.0, 420.0, 900.0)
	var left := vp.x - w - 16.0
	return Rect2(left, 0.0, w, vp.y)

func _time_from_y(my: float) -> float:
	return now_ms + (y_line - my) / PX_PER_MS

## Screen x -> FREE design-space chart x (trackless: no lane snapping).
## The field spans the same design x range the 10 touched cells cover.
func _design_x_from_mx(mx: float) -> float:
	var fr := _field_rect()
	var t := (mx - fr.position.x) / maxf(fr.size.x, 1.0)
	var x0 := NOTE_X0 - NOTE_DX * 0.5
	var x1 := NOTE_X0 + NOTE_DX * (float(LANE_COUNT) - 0.5)
	return clampf(roundf((x0 + t * (x1 - x0)) * 10.0) / 10.0, x0, x1)

func _mx_from_design_x(x: float) -> float:
	var fr := _field_rect()
	var x0 := NOTE_X0 - NOTE_DX * 0.5
	var x1 := NOTE_X0 + NOTE_DX * (float(LANE_COUNT) - 0.5)
	return fr.position.x + (x - x0) / maxf(x1 - x0, 0.001) * fr.size.x

func _lane_from_x(mx: float) -> int:
	return _cell_of_x(_design_x_from_mx(mx))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_place_note(_snap_ms(_time_from_y(mb.position.y)), _design_x_from_mx(mb.position.x))
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_delete_note(mb.position)
	elif event is InputEventMouseMotion:
		pass

func _unhandled_key_input(event: InputEvent) -> void:
	var ke := event as InputEventKey
	if ke == null or not ke.pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is SpinBox:
		return
	if ke.keycode == KEY_SPACE:
		_toggle_play()
	elif ke.keycode == KEY_LEFT:
		_seek(now_ms - 2000.0)
	elif ke.keycode == KEY_RIGHT:
		_seek(now_ms + 2000.0)
	elif ke.keycode == KEY_Z and (ke.ctrl_pressed or ke.command_pressed):
		_undo()
	elif ke.keycode >= KEY_1 and ke.keycode <= KEY_4:
		_on_type_pressed(int(ke.keycode) - int(KEY_1))
	elif ke.keycode == KEY_DELETE:
		var arr: Array = diff_notes[current_diff]
		if not arr.is_empty():
			var n: Dictionary = arr[arr.size() - 1]
			arr.erase(n)
			undo_stack.append({"diff": current_diff, "action": "del", "note": n})

func _note_y(t_ms: float) -> float:
	return y_line - (t_ms - now_ms) * PX_PER_MS

func _place_note(t_ms: float, design_x: float) -> void:
	# Trackless: store the exact authored x; `lane` is only a hint (which key
	# touches it) and is derived from x, never the other way round.
	var lane := _cell_of_x(design_x)
	var n := {"t": roundf(t_ms), "lane": lane, "type": note_type,
			"x": design_x, "y": 700.0, "line": 0, "size": 170}
	if note_type == 1:
		n["d"] = roundf(hold_beats * _beat_ms())
	var arr: Array = diff_notes[current_diff]
	arr.append(n)
	arr.sort_custom(func(a, b) -> bool: return float(a["t"]) < float(b["t"]))
	undo_stack.append({"diff": current_diff, "action": "add", "note": n})

func _delete_note(pos: Vector2) -> void:
	var dx := _design_x_from_mx(pos.x)
	var t_at := _time_from_y(pos.y)
	var arr: Array = diff_notes[current_diff]
	var best: Dictionary = {}
	var best_d := INF
	for n in arr:
		var t_mid := float(n.get("t", 0.0))
		if int(n.get("type", 0)) == 1:
			t_mid += float(n.get("d", 0.0)) * 0.5
		var dt := absf(t_mid - t_at)
		var ddt := absf(float(n.get("x", NOTE_X0)) - dx)
		# time error dominates; x within one cell (~NOTE_DX) is a match
		var score := dt + ddt * PX_PER_MS
		if ddt <= NOTE_DX and score < best_d:
			best_d = score
			best = n
	if not best.is_empty():
		arr.erase(best)
		undo_stack.append({"diff": current_diff, "action": "del", "note": best})

func _undo() -> void:
	if undo_stack.is_empty():
		return
	var op: Dictionary = undo_stack.pop_back()
	var arr: Array = diff_notes[String(op["diff"])]
	if String(op["action"]) == "add":
		arr.erase(op["note"])
	else:
		arr.append(op["note"])
		arr.sort_custom(func(a, b) -> bool: return float(a["t"]) < float(b["t"]))

func _draw() -> void:
	var vp := get_viewport_rect().size
	var fr := _field_rect()
	field_left = fr.position.x
	field_w = fr.size.x
	y_line = vp.y - 150.0
	view_h = vp.y
	# TRACKLESS: no vertical lane strips. Only faint touch-cell ticks along the
	# judgment line and the ten key labels at the bottom (which key touches a
	# note is decided by its fixed x, not by a fixed falling track).
	var font := get_theme_default_font()
	var x0 := NOTE_X0 - NOTE_DX * 0.5
	var x1 := NOTE_X0 + NOTE_DX * (float(LANE_COUNT) - 0.5)
	for i in range(LANE_COUNT):
		var cx := _mx_from_design_x(NOTE_X0 + i * NOTE_DX)
		draw_string(font, Vector2(cx - 5.0, vp.y - 8.0), str((i + 1) % LANE_COUNT),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.65, 0.85, 1.0, 0.55))
	# subtle touch-cell separators on the judgment line only
	for k in range(LANE_COUNT + 1):
		var sx := _mx_from_design_x(x0 + float(k) * NOTE_DX)
		draw_line(Vector2(sx, y_line - 7), Vector2(sx, y_line + 7),
				Color(0.62, 0.9, 1.0, 0.20), 1.5)
	# beat grid lines
	var g := _grid_ms()
	var strong := _beat_ms()
	var t0 := _snap_ms(_time_from_y(0.0))
	var t := t0
	while t <= _time_from_y(vp.y) and t < audio_len_ms + strong:
		var y := _note_y(t)
		if y > 0.0:
			var is_beat := absf(fmod(t, strong)) < 1.0 or absf(fmod(t, strong) - strong) < 1.0
			draw_line(Vector2(fr.position.x, y), Vector2(fr.position.x + fr.size.x, y),
					Color(1, 1, 1, 0.16) if is_beat else Color(1, 1, 1, 0.07), 1.0)
		t += g
	# judgment line
	draw_line(Vector2(fr.position.x - 30, y_line), Vector2(fr.position.x + fr.size.x + 30, y_line),
			Color(1, 1, 1, 0.95), 3.0)
	# notes of the current difficulty
	for n in diff_notes[current_diff]:
		_draw_note(n, fr)
	# playhead time
	draw_string(font, Vector2(fr.position.x, 24), "%6.2f s" % (now_ms / 1000.0),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.8))
	# snap indicator on judgment line
	draw_string(font, Vector2(fr.position.x, y_line - 8),
			"SNAP 1/%d   %s" % [snap_div, TYPE_NAMES[note_type]],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, TYPE_COLORS[note_type])
	# FX panel live preview
	if fx_panel != null and fx_panel.visible:
		_draw_fx_preview(Rect2(8, 52, 364, vp.y - 104))

func _draw_note(n: Dictionary, fr: Rect2) -> void:
	var design_x := float(n.get("x", _x_of_cell(int(n.get("lane", 0)))))
	var cx := _mx_from_design_x(design_x)
	var w := clampf(NOTE_DX / (NOTE_DX * float(LANE_COUNT)) * fr.size.x - 10.0, 24.0, 120.0)
	var x := cx - w * 0.5
	var col: Color = TYPE_COLORS.get(int(n.get("type", 0)), Color.WHITE)
	var y_head := _note_y(float(n.get("t", 0.0)))
	if y_head < -40.0 or y_head > view_h + 40.0:
		return
	if int(n.get("type", 0)) == 1:
		var y_tail := _note_y(float(n.get("t", 0.0)) + float(n.get("d", 0.0)))
		var y0 := minf(y_head, y_tail)
		var y1 := maxf(y_head, y_tail)
		draw_rect(Rect2(x + w * 0.18, y0, w * 0.64, y1 - y0), Color(col.r, col.g, col.b, 0.4))
		draw_rect(Rect2(x, y_head - 8, w, 16), col)
	else:
		draw_rect(Rect2(x, y_head - 8, w, 16), col)

func _refresh_labels() -> void:
	var song_label := find_child("SongLabel", true, false) as Label
	if song_label != null:
		if imported_audio_path != "":
			song_label.text = "IMPORTED: " + imported_audio_name
		elif song_idx >= 0 and song_idx < songs.size():
			var s := songs[song_idx]
			song_label.text = "%d/%d  %s" % [song_idx + 1, songs.size(), String(s.get("title", "?"))]
	for i in range(type_buttons.size()):
		type_buttons[i].modulate = Color(1.25, 1.25, 1.25) if i == note_type else Color(0.7, 0.7, 0.7)
	for d in DIFFS:
		var db := find_child("Diff_" + d, true, false) as Button
		if db != null:
			db.modulate = Color(1.3, 1.3, 1.3) if d == current_diff else Color(0.65, 0.65, 0.65)
	_refresh_count()

func _refresh_count() -> void:
	if count_label == null:
		return
	count_label.text = "%s: %d notes" % [current_diff, diff_notes[current_diff].size()]

## ---------------- export ----------------------------------------------------

func _on_export() -> void:
	bpm = clampf(float(bpm_edit.text.to_float()), 20.0, 400.0)
	var song_id := _sanitize_id(song_id_edit.text)
	if song_id == "":
		status_label.text = "song id cannot be empty"
		return
	var files := {}
	var audio_rel := ""
	var art: Dictionary = {}

	if not imported_audio_bytes.is_empty():
		# Brand-new song from an imported local file.
		audio_rel = "audio." + imported_audio_ext
		files[audio_rel] = imported_audio_bytes
		art = _default_art_map()
		_borrow_art(files, art)
	else:
		if songs.is_empty() or song_idx < 0:
			status_label.text = "no audio source — IMPORT AUDIO first"
			return
		var src_path := String(songs[song_idx].get("path", ""))
		var rd := ZIPReader.new()
		if rd.open(src_path) != OK:
			status_label.text = "cannot reopen source pack"
			return
		var src_files := rd.get_files()
		var src_manifest := _pack_manifest(songs[song_idx])
		audio_rel = String(src_manifest.get("audio", "audio.ogg"))
		art = src_manifest.get("art", {})
		if art.is_empty():
			art = _default_art_map()
		files[audio_rel] = rd.read_file(audio_rel)
		for slot in art.keys():
			var rel := String(art[slot])
			if src_files.has(rel):
				files[rel] = rd.read_file(rel)
		rd.close()
		_borrow_art(files, art)

	var diffs := []
	for d in DIFFS:
		var arr: Array = diff_notes[d]
		if arr.is_empty():
			continue
		var notes := []
		var nid := 0
		for n in arr:
			var copy := {}
			for k in n.keys():
				copy[k] = n[k]
			copy["id"] = nid
			nid += 1
			notes.append(copy)
		var chart := {
			"meta": {"title": title_edit.text, "artist": artist_edit.text,
					"bpm": bpm, "level": int(level_edit.text.to_float())},
			"notes": notes,
			"line_events": [{"t": 0.0, "x": 800.0, "y": 700.0, "rot": 0.0,
					"sx": 1.0, "sy": 1.0, "alpha": 1.0, "ease": "smooth"}],
			"effects": [],
		}
		var rel := "charts/%s.json" % d
		files[rel] = JSON.stringify(chart).to_utf8_buffer()
		diffs.append({"name": d, "level": int(level_edit.text.to_float()), "file": rel})

	if diffs.is_empty():
		status_label.text = "no notes placed — nothing to export"
		return

	var manifest := {
		"format": "endmsc", "version": 1,
		"id": song_id, "title": title_edit.text, "artist": artist_edit.text,
		"bpm": bpm, "audio": audio_rel, "preview": int(_beat_ms() * 32.0),
		"art": art, "difficulties": diffs,
		"fx": ChartLoader.fx_to_json(fx_spec),
	}
	var checksums := {}
	for rel in files.keys():
		checksums[rel] = ChartLoader.sha256(files[rel])
	manifest["checksums"] = checksums

	var out_path := SongLibrary.LOCAL_DIR + song_id + ".endmsc"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SongLibrary.LOCAL_DIR))
	var zp := ZIPPacker.new()
	if zp.open(ProjectSettings.globalize_path(out_path)) != OK:
		status_label.text = "cannot write " + out_path
		return
	zp.start_file("manifest.json")
	zp.write_file(JSON.stringify(manifest, "  ").to_utf8_buffer())
	zp.close_file()
	for rel in files.keys():
		zp.start_file(rel)
		zp.write_file(files[rel])
		zp.close_file()
	zp.close()

	var check := ChartLoader.describe_pack(out_path)
	if bool(check.get("ok", false)):
		var n_total := 0
		for d in DIFFS:
			n_total += diff_notes[d].size()
		status_label.text = "exported %s\n(%d difficulties, %d notes) — restart song list to see it" % [
				out_path, diffs.size(), n_total]
		SongLibrary.rescan()
	else:
		status_label.text = "export verify FAILED: " + String(check.get("error", "?"))

func _default_art_map() -> Dictionary:
	return {"tap": "art/tap.png", "hold": "art/hold.png", "hold_body": "art/hold_body.png",
			"flick": "art/flick.png", "drag": "art/drag.png", "line_note": "art/line_note.png",
			"judgment_line": "art/judgment_line.png", "hit": "art/hit.png"}

## Fill any art slot missing from `files` by borrowing from an installed pack,
## so an imported song still renders with the standard note artwork.
func _borrow_art(files: Dictionary, art: Dictionary) -> void:
	var missing: Array[String] = []
	for slot in art.keys():
		var rel := String(art[slot])
		if not files.has(rel):
			missing.append(rel)
	if missing.is_empty():
		return
	for song in songs:
		var rd := ZIPReader.new()
		if rd.open(String(song.get("path", ""))) != OK:
			continue
		var have := rd.get_files()
		for rel in missing:
			if not files.has(rel) and have.has(rel):
				files[rel] = rd.read_file(rel)
		rd.close()
		var still_missing := false
		for rel in missing:
			if not files.has(rel):
				still_missing = true
		if not still_missing:
			break

func _sanitize_id(s: String) -> String:
	var out := ""
	for c in s.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_":
			out += c
	return out.substr(0, 40)
