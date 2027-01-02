class_name LineRenderer
extends Node2D
## Renders main and transient judgment lines with a flowing shader and trails.

const LINE_LENGTH := 1000.0

var tracks: Array[LineTrack] = []
var transient: Array[LineTrack] = []
var now_ms := 0.0
var line_texture: Texture2D = null
var shader_mat: ShaderMaterial
## v3.0: hit flashes that travel along the line at the struck position.
var _hits: Array[Dictionary] = []  # {pos, born, color}
# --- per-song fx: judgment line tint (white = stock) ---
var line_col := Color(1, 1, 1)
var _glow_col := Color(0.15, 0.65, 1.0)
# Line style: 0 = stock bar (white core / line texture), 1 = row of note
# capsules (uses the pack's line_note art via set_note_texture).
var line_style := 0
var _note_tex: Texture2D = null

func apply_fx(fx: Dictionary) -> void:
	line_col = fx.get("line", Color(1, 1, 1))
	line_style = int(fx.get("line_style", 0))
	# Stock white line keeps the cyan aura; a tinted line shifts the aura too.
	if line_col.is_equal_approx(Color(1, 1, 1)):
		_glow_col = Color(0.15, 0.65, 1.0)
	else:
		_glow_col = Color(0.15, 0.65, 1.0).lerp(line_col, 0.75)

## Texture used when line_style == 1 (pack "line_note" art). Without it the
## line falls back to the stock bar.
func set_note_texture(tex: Texture2D) -> void:
	_note_tex = tex

## Trigger a bright, expanding notch at the given world position on the line.
func pulse(pos: Vector2, color: Color) -> void:
	_hits.append({"pos": pos, "born": now_ms, "color": color})
	if _hits.size() > 24:
		_hits.remove_at(0)

func setup(p_tracks: Array[LineTrack], p_texture: Texture2D) -> void:
	tracks = p_tracks
	line_texture = p_texture
	var shader := load("res://game/shaders/line_glow.gdshader") as Shader
	if shader:
		shader_mat = ShaderMaterial.new()
		shader_mat.shader = shader
		material = shader_mat

func add_transient(track: LineTrack) -> void:
	transient.append(track)

func set_time(t: float) -> void:
	now_ms = t
	if shader_mat:
		shader_mat.set_shader_parameter("flow", t * 0.001)
	# Drop expired hit flashes.
	var alive: Array[Dictionary] = []
	for h in _hits:
		if now_ms - float(h["born"]) < 340.0:
			alive.append(h)
	_hits = alive
	queue_redraw()

func _draw() -> void:
	var _pu0 := Time.get_ticks_usec()
	_draw_hits()
	for tr in tracks:
		_draw_track(tr)
	var expired: Array[int] = []
	for i in range(transient.size()):
		var tr: LineTrack = transient[i]
		if tr.end_time < now_ms - 300.0:
			expired.append(i)
			continue
		_draw_track(tr)
	for i in range(expired.size() - 1, -1, -1):
		transient.remove_at(expired[i])
	perf_draw_us += float(Time.get_ticks_usec() - _pu0)
	perf_draw_calls += 1

## Diagnostics: CPU time spent in _draw since last read.
var perf_draw_us := 0.0
var perf_draw_calls := 0

## Expanding bright notch along the main line at each hit location.
func _draw_hits() -> void:
	for h in _hits:
		var age := now_ms - float(h["born"])
		var f := clampf(age / 340.0, 0.0, 1.0)
		var col: Color = h["color"]
		var a := (1.0 - f) * (1.0 - f) * 0.9
		var p: Vector2 = h["pos"]
		# Vertical light spike through the line + horizontal streak.
		var hh := 8.0 + f * 46.0
		draw_line(p + Vector2(0, -hh), p + Vector2(0, hh),
				Color(col.r, col.g, col.b, a), 4.0 * (1.0 - f) + 1.0, true)
		var ww := 26.0 + f * 120.0
		draw_line(p + Vector2(-ww, 0), p + Vector2(ww, 0),
				Color(1, 1, 1, a * 0.8), 3.0 * (1.0 - f) + 0.8, true)

func _draw_track(tr: LineTrack) -> void:
	if not tr.is_active(now_ms):
		return
	var st: LineTrack.State = tr.sample(now_ms)
	if st.alpha <= 0.01:
		return
	draw_set_transform(st.pos, st.rot, st.scale)
	_draw_bar(st.alpha, Color(1, 1, 1))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_bar(alpha: float, mod: Color) -> void:
	# Phigros judgment lines span 250% of the screen width.
	var line_len := get_viewport_rect().size.x * 2.5
	var t := now_ms * 0.001

	# Soft aura underneath the line core (per-song glow color).
	for k in range(4):
		var hh := 10.0 + float(k) * 9.0
		var a := 0.042 * (1.0 - float(k) * 0.2) * alpha
		draw_rect(Rect2(-line_len * 0.5, -hh, line_len, hh * 2.0),
				Color(_glow_col.r, _glow_col.g, _glow_col.b, a))

	# Energy pulses travelling along the line (rects: draw_circle is slow).
	var slot := line_len / 9.0
	var pulse_col := Color(0.55, 0.92, 1.0).lerp(line_col, 0.6)
	for i in range(9):
		var x := fmod(t * 420.0 + float(i) * slot, line_len) - line_len * 0.5
		var a2 := (0.22 + 0.24 * sin(t * 4.0 + float(i))) * alpha
		draw_rect(Rect2(x - 4.0, -4.0, 8.0, 8.0),
				Color(pulse_col.r, pulse_col.g, pulse_col.b, a2))

	# Note-capsule style: the line is a row of DISCRETE note sprites with
	# clear gaps between them, drifting slowly along the line.
	if line_style == 1 and _note_tex != null:
		var th := _note_tex.get_height()
		var tw := _note_tex.get_width()
		var h := 28.0
		var s := h / maxf(float(th), 1.0)
		var w := float(tw) * s
		var gap := w * 0.55          # clear space between individual notes
		var pitch := w + gap
		var n := int(ceil(line_len / maxf(pitch, 1.0))) + 2
		var col := Color(line_col.r * mod.r, line_col.g * mod.g,
				line_col.b * mod.b, alpha)
		var x0 := -line_len * 0.5 + fmod(t * 60.0, pitch) - pitch
		for i in range(n):
			draw_texture_rect(_note_tex,
					Rect2(x0 + float(i) * pitch, -h * 0.5, w, h), false, col)
		return

	# Single-note style: the line is just ONE note at the center, gently
	# pulsing; no bar is drawn at all.
	if line_style == 2 and _note_tex != null:
		var th2 := _note_tex.get_height()
		var tw2 := _note_tex.get_width()
		var h2 := 32.0
		var s2 := h2 / maxf(float(th2), 1.0)
		var w2 := float(tw2) * s2
		var beat := 1.6 + 0.25 * sin(t * 3.4)
		var col2 := Color(line_col.r * mod.r, line_col.g * mod.g,
				line_col.b * mod.b, alpha * clampf(beat, 0.0, 1.0))
		draw_texture_rect(_note_tex,
				Rect2(-w2 * 0.5 * beat, -h2 * 0.5 * beat,
						w2 * beat, h2 * beat), false, col2)
		return

	if line_texture != null:
		draw_texture_rect(line_texture, Rect2(-line_len * 0.5, -12.0, line_len, 24.0), false,
				Color(line_col.r * mod.r, line_col.g * mod.g, line_col.b * mod.b, alpha))
	else:
		draw_rect(Rect2(-line_len * 0.5, -2.0, line_len, 4.0),
				Color(line_col.r, line_col.g, line_col.b, alpha))
		draw_rect(Rect2(-line_len * 0.5, -7.0, line_len, 14.0),
				Color(line_col.r, line_col.g, line_col.b, alpha * 0.12))
