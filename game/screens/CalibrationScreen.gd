class_name CalibrationScreen
extends Control
## Judge-offset auto calibration. A metronome ticks at a steady 100 BPM;
## the player taps SPACE / clicks on each beat. We collect the timing error
## of several beats, take the MEDIAN (robust against a few fumbled taps) and
## offer to save it as judge_offset_ms.
##
## Sign convention matches gameplay: gameplay computes
##     song_time = audio_position - offset_ms
## so a player who consistently taps LATE (tap_us > beat_us) needs a POSITIVE
## offset. We therefore save offset = median(tap_us - beat_us).

signal finished

const UiKit := preload("res://game/ui/UiKit.gd")

const BEAT_MS := 600.0          # 100 BPM
const LEAD_BEATS := 3           # silent-ish warm-up beats, not sampled
const SAMPLE_BEATS := 8         # beats whose error is collected
const MAX_ERR_MS := BEAT_MS * 0.45  # ignore taps too far from any beat

var _player: AudioStreamPlayer
var _tick: AudioStreamWAV
var _start_us := 0
var _next_beat := 0
var _beat_times: Array[int] = []       # actual (us) tick trigger times per beat
var _errors: Array[float] = []         # sampled tap errors in ms
var _used_beats: Dictionary = {}       # beat index -> already sampled
var _running := false
var _done := false
var _suggested := 0.0
var _result_label: Label
var _progress_label: Label
var _apply_btn: Button
var _pulse := 0.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	LineTrack.set_viewport_size(get_viewport_rect().size)

	var fx: Node2D = preload("res://game/ui/UiFx.gd").new()
	# Child nodes draw over the parent's _draw(); push the backdrop behind so
	# the beat rings on this screen stay visible above it.
	fx.z_index = -1
	add_child(fx)

	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	var head := UiKit.title_label(I18n.t("JUDGE  CALIBRATION"), 54, Color(0.7, 0.95, 1.0))
	head.position = Vector2(0, 70)
	head.size = Vector2(get_viewport_rect().size.x, 70)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(head)

	var sub := UiKit.title_label(I18n.t("Tap SPACE / click exactly on the beat"), 24,
			Color(1.0, 0.6, 0.82), false)
	sub.position = Vector2(0, 150)
	sub.size = Vector2(get_viewport_rect().size.x, 40)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	_progress_label = Label.new()
	_progress_label.position = Vector2(0, 210)
	_progress_label.size = Vector2(get_viewport_rect().size.x, 36)
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress_label.add_theme_font_size_override("font_size", 26)
	_progress_label.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
	root.add_child(_progress_label)

	_result_label = Label.new()
	_result_label.position = Vector2(0, get_viewport_rect().size.y - 300)
	_result_label.size = Vector2(get_viewport_rect().size.x, 70)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.add_theme_font_size_override("font_size", 30)
	_result_label.add_theme_color_override("font_color", Color(1, 1, 1))
	root.add_child(_result_label)

	var hint := Label.new()
	hint.text = I18n.t("Median of 8 samples; wild taps are ignored. Result is saved to JUDGE OFFSET in SETTINGS.")
	hint.position = Vector2(0, get_viewport_rect().size.y - 232)
	hint.size = Vector2(get_viewport_rect().size.x, 34)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 18)
	hint.add_theme_color_override("font_color", Color(0.5, 0.62, 0.82))
	root.add_child(hint)

	_apply_btn = UiKit.menu_button(I18n.t("✓  APPLY & SAVE"), func() -> void: _apply(), 26)
	_apply_btn.position = Vector2(get_viewport_rect().size.x * 0.5 - 220.0,
			get_viewport_rect().size.y - 170.0)
	_apply_btn.size = Vector2(200.0, 60.0)
	_apply_btn.visible = false
	root.add_child(_apply_btn)

	var retry := UiKit.menu_button(I18n.t("↻  RETRY"), func() -> void: _begin(), 26)
	retry.position = Vector2(get_viewport_rect().size.x * 0.5 - 10.0,
			get_viewport_rect().size.y - 170.0)
	retry.size = Vector2(180.0, 60.0)
	root.add_child(retry)

	var back := UiKit.menu_button(I18n.t("◀  BACK"), func() -> void: finished.emit(), 26)
	back.position = Vector2(get_viewport_rect().size.x * 0.5 + 180.0,
			get_viewport_rect().size.y - 170.0)
	back.size = Vector2(180.0, 60.0)
	root.add_child(back)

	_player = AudioStreamPlayer.new()
	add_child(_player)
	_tick = _make_tick()
	_player.stream = _tick
	_player.volume_db = -6.0

	UiKit.fade_in(self, 0.3)
	_begin.call_deferred()

func _make_tick() -> AudioStreamWAV:
	var rate := 44100
	var dur := 0.07
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(rate)
		var env := exp(-t * 42.0)
		var wave := sin(TAU * 880.0 * t) * env
		var v := int(clampf(wave, -1.0, 1.0) * 24000.0)
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav

func _begin() -> void:
	_errors.clear()
	_beat_times.clear()
	_used_beats.clear()
	_suggested = 0.0
	_done = false
	_running = true
	_next_beat = 0
	_start_us = Time.get_ticks_usec()
	_apply_btn.visible = false
	_result_label.text = ""
	_progress_label.text = I18n.t("Ready… tap SPACE on the beat")

func _process(delta: float) -> void:
	_pulse = maxf(0.0, _pulse - delta * 3.2)
	queue_redraw()  # the shrinking beat ring / pulse must animate every frame
	if not _running:
		return
	var now := Time.get_ticks_usec()
	var total_beats := LEAD_BEATS + SAMPLE_BEATS
	while _next_beat < total_beats:
		var due := _start_us + int(float(_next_beat) * BEAT_MS * 1000.0)
		if now < due:
			break
		# Record the ACTUAL trigger time — that is what the player hears.
		_beat_times.append(now)
		_player.play()
		_pulse = 1.0
		_next_beat += 1
	var sampled := _errors.size()
	_progress_label.text = I18n.t("Beat %d / %d      Sampled %d / %d") % [
			mini(_next_beat, total_beats), total_beats, sampled, SAMPLE_BEATS]
	# Finish as soon as we have enough samples, OR after the last beat has
	# been and gone for a full beat (tolerates missed taps instead of hanging).
	if sampled >= SAMPLE_BEATS:
		_finish()
	elif _next_beat >= total_beats and now > _start_us \
			+ int(float(total_beats + 1) * BEAT_MS * 1000.0):
		_finish()

func _input(event: InputEvent) -> void:
	if not _running or _done:
		return
	var is_tap := false
	if event is InputEventKey and event.pressed and not event.is_echo():
		is_tap = event.keycode == KEY_SPACE or event.keycode == KEY_ENTER
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		is_tap = true
	elif event is InputEventScreenTouch and event.pressed:
		is_tap = true
	if is_tap:
		tap_now()

## Called by input and by automated tests. Registers a tap against the
## nearest already-triggered beat that has not been sampled yet.
func tap_now() -> void:
	if not _running or _beat_times.is_empty():
		return
	var tap_us := Time.get_ticks_usec()
	var best_i := -1
	var best_abs := INF
	for i in range(_beat_times.size()):
		if _used_beats.has(i):
			continue
		var d := absf(float(tap_us - _beat_times[i]) / 1000.0)
		if d < best_abs:
			best_abs = d
			best_i = i
	if best_i < 0 or best_abs > MAX_ERR_MS:
		return
	# Warm-up beats are not sampled; mark them used so they are not retried.
	_used_beats[best_i] = true
	if best_i < LEAD_BEATS:
		_result_label.text = I18n.t("warm-up beat…")
		return
	var err := float(tap_us - _beat_times[best_i]) / 1000.0
	_errors.append(err)
	_result_label.text = "✓  %+d ms" % int(err)

func _finish() -> void:
	_running = false
	_done = true
	if _errors.is_empty():
		_result_label.text = I18n.t("No valid taps captured, please retry")
		return
	var sorted := _errors.duplicate()
	sorted.sort()
	_suggested = sorted[sorted.size() / 2]  # median
	_result_label.text = I18n.t("Suggested JUDGE OFFSET = %+d ms") % int(_suggested)
	_apply_btn.visible = true

func _apply() -> void:
	GameConfig.set_value("judge_offset_ms", snappedf(_suggested, 1.0))
	_result_label.text = I18n.t("Saved: JUDGE OFFSET = %+d ms") % int(_suggested)
	_apply_btn.visible = false

func _draw() -> void:
	var c := get_viewport_rect().size * 0.5
	c.y -= 40.0
	# Target ring.
	draw_arc(c, 66.0, 0.0, TAU, 48, Color(1.0, 0.86, 0.35, 0.85), 4.0)
	draw_arc(c, 48.0, 0.0, TAU, 48, Color(1.0, 0.86, 0.35, 0.4), 2.0)
	# Meter that shrinks toward the ring: a beat arrives when it lands.
	if _running:
		var frac := fmod(float(Time.get_ticks_usec() - _start_us) / 1000.0, BEAT_MS) / BEAT_MS
		var r := lerpf(210.0, 66.0, frac)
		var a := 0.25 + 0.55 * frac
		draw_arc(c, r, 0.0, TAU, 48, Color(0.35, 0.9, 1.0, a), 3.0)
	if _pulse > 0.0:
		draw_arc(c, 66.0 + (1.0 - _pulse) * 90.0, 0.0, TAU, 48,
				Color(1.0, 0.6, 0.85, _pulse * 0.6), 6.0 * _pulse)
	# Center dot.
	draw_rect(Rect2(c.x - 5.0, c.y - 5.0, 10.0, 10.0), Color(1, 1, 1, 0.9))
