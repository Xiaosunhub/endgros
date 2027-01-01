class_name Backdrop
extends Node2D
## Cinematic neon void: drifting nebulae, breathing grid, starfield,
## light streaks and beat-driven shockwaves. Pure _draw, no assets.
##
## Perf: the expensive layers are pre-baked to textures at startup
## (nebula sprites, background gradient) so _draw only submits a handful
## of cheap commands per frame instead of hundreds of large primitives.

var now_ms := 0.0
var pulse := 0.0
var _ripples: Array[float] = []
# --- starfield as typed arrays (no per-frame Dictionary lookups) ---
var _star_xy: PackedVector2Array = PackedVector2Array()  # normalized 0..1
var _star_size: PackedFloat32Array = PackedFloat32Array()
var _star_speed: PackedFloat32Array = PackedFloat32Array()
var _star_phase: PackedFloat32Array = PackedFloat32Array()
var _streaks: Array[Dictionary] = []
var _nebulae: Array[Dictionary] = []
var _nebula_tex: ImageTexture
var _grad_tex: GradientTexture2D
# --- per-song fx (all default to the stock visuals) ---
var grid_col := Color(0.25, 0.6, 1.0)
var star_mult := 1.0
var streak_mult := 1.0
var _fx_pending: Dictionary = {}

## Diagnostics: CPU time spent in _draw since last read.
var perf_draw_us := 0.0
var perf_draw_calls := 0
var perf_grad_nebula_us := 0.0
var perf_grid_us := 0.0
var perf_stars_us := 0.0
var perf_streaks_us := 0.0

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261208
	for i in range(90):
		_star_xy.append(Vector2(rng.randf(), rng.randf()))
		_star_size.append(rng.randf_range(0.7, 2.4))
		_star_speed.append(rng.randf_range(0.7, 2.6))
		_star_phase.append(rng.randf_range(0.0, TAU))
	for i in range(14):
		var palette := [Color(0.2, 0.8, 1.0), Color(1.0, 0.4, 0.75), Color(0.62, 0.42, 1.0)]
		_streaks.append({
			"x": rng.randf(), "y": rng.randf(),
			"len": rng.randf_range(80.0, 300.0),
			"speed": rng.randf_range(140.0, 420.0),
			"alpha": rng.randf_range(0.05, 0.17),
			"col": palette[i % palette.size()],
			"phase": rng.randf_range(0.0, TAU),
		})
	_nebulae = [
		{"x": 0.16, "y": 0.22, "r": 400.0, "col": Color(0.05, 0.42, 1.0), "speed": 0.055, "phase": 0.0},
		{"x": 0.86, "y": 0.68, "r": 460.0, "col": Color(0.72, 0.16, 0.95), "speed": 0.041, "phase": 2.1},
		{"x": 0.52, "y": 0.95, "r": 340.0, "col": Color(1.0, 0.22, 0.55), "speed": 0.033, "phase": 4.3},
	]
	_nebula_tex = _bake_nebula()
	_grad_tex = _bake_gradient()
	if not _fx_pending.is_empty():
		apply_fx(_fx_pending)

## Per-song fx spec (normalized by ChartLoader.normalize_fx). Call before or
## after _ready — a call before _ready is deferred until nebulae exist.
func apply_fx(fx: Dictionary) -> void:
	_fx_pending = fx
	var neb: Array = fx.get("nebula", [])
	for i in range(mini(neb.size(), _nebulae.size())):
		var c: Color = neb[i]
		_nebulae[i]["col"] = Color(c.r, c.g, c.b)
	grid_col = fx.get("grid", Color(0.25, 0.6, 1.0))
	star_mult = float(fx.get("stars", 1.0))
	streak_mult = float(fx.get("streaks", 1.0))

## Bake one white radial-gradient sprite (128x128); nebulae tint it via
## modulate. Replaces 5 stacked low-alpha discs per nebula per frame.
func _bake_nebula() -> ImageTexture:
	var N := 128
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var half := float(N) * 0.5
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) + 0.5 - half, float(y) + 0.5 - half) / half
			var r := d.length()
			var a := 0.0
			if r < 1.0:
				a = pow(1.0 - r, 2.1)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)

func _bake_gradient() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(0.010, 0.014, 0.042), Color(0.030, 0.052, 0.125)])
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 32
	tex.height = 256
	return tex

func _process(delta: float) -> void:
	now_ms += delta * 1000.0
	pulse = maxf(0.0, pulse - delta * 1.9)
	var t := now_ms * 0.001
	var alive: Array[float] = []
	for r in _ripples:
		if t - r < 0.85:
			alive.append(r)
	_ripples = alive
	queue_redraw()

func hit_pulse() -> void:
	pulse = 1.0
	_ripples.append(now_ms * 0.001)

func _draw() -> void:
	var _pu0 := Time.get_ticks_usec()
	var t := now_ms * 0.001
	var vs := get_viewport_rect().size
	var w := vs.x
	var h := vs.y

	# Deep vertical gradient (single textured quad).
	var _s0 := Time.get_ticks_usec()
	if _grad_tex != null:
		draw_texture_rect(_grad_tex, Rect2(0, 0, w, h), false)

	# Drifting nebulae — three baked radial-gradient sprites, smoothly
	# breathing. One quad each instead of five stacked discs.
	var scale := clampf(w / 1600.0, 0.7, 1.3)
	if _nebula_tex != null:
		for g in _nebulae:
			var gx := float(g["x"]) * w + sin(t * float(g["speed"]) + float(g["phase"])) * w * 0.05
			var gy := float(g["y"]) * h + cos(t * float(g["speed"]) * 0.8 + float(g["phase"])) * h * 0.04
			var c: Color = g["col"]
			var base := float(g["r"]) * scale
			var breathe := 0.9 + 0.1 * sin(t * 0.5 + float(g["phase"]))
			var rr := base * 1.55 * breathe
			var a := 0.21 * (1.0 + pulse * 0.6)
			draw_texture_rect(_nebula_tex, Rect2(gx - rr, gy - rr, rr * 2.0, rr * 2.0),
					false, Color(c.r, c.g, c.b, a))

	perf_grad_nebula_us += float(Time.get_ticks_usec() - _s0)
	var _s1 := Time.get_ticks_usec()
	# Breathing perspective grid.
	var breath := 0.5 + 0.5 * sin(t * 1.1)
	var gl := 0.028 + 0.018 * breath + pulse * 0.045
	for i in range(int(h / 56.0) + 3):
		var y := i * 56.0
		if y > h:
			break
		var a := gl * (0.7 + 0.3 * sin(t * 0.8 + i * 0.5))
		draw_line(Vector2(0, y), Vector2(w, y), Color(grid_col.r, grid_col.g, grid_col.b, a), 1.0)
	var grid_col2 := grid_col.lerp(Color(1, 1, 1), 0.3)
	for i in range(int(w / 72.0) + 2):
		var x := i * 72.0
		var a := gl * 0.8 * (0.7 + 0.3 * sin(t * 0.6 + i * 0.6))
		draw_line(Vector2(x, 0), Vector2(x, h), Color(grid_col2.r, grid_col2.g, grid_col2.b, a), 1.0)

	# Horizon glow band adds depth behind the play field.
	var hy := h * (0.62 + 0.015 * sin(t * 0.4))
	for k in range(7):
		var a := 0.016 * (1.0 - float(k) / 7.0)
		draw_rect(Rect2(0, hy - 60.0 + float(k) * 18.0, w, 18.0),
				Color(grid_col.r, grid_col.g, grid_col.b, a))

	perf_grid_us += float(Time.get_ticks_usec() - _s1)
	var _s2 := Time.get_ticks_usec()
	# Twinkling starfield (typed arrays — no dictionary lookups).
	# NOTE: draw_circle is VERY slow per call in Godot 4.7 (~28us each!),
	# so stars are tiny axis-aligned rects instead.
	var nstars := _star_xy.size()
	for i in range(nstars):
		var sxy := _star_xy[i]
		var sx := sxy.x * w
		var sy := fmod(sxy.y * h - t * _star_speed[i] * 8.0 + h * 4.0, h)
		var tw := (0.2 + 0.4 * (0.5 + 0.5 * sin(t * 2.2 + _star_phase[i]))) * star_mult
		var sr := _star_size[i]
		draw_rect(Rect2(sx - sr, sy - sr, sr * 2.0, sr * 2.0),
				Color(0.82, 0.92, 1.0, tw))

	perf_stars_us += float(Time.get_ticks_usec() - _s2)
	var _s3 := Time.get_ticks_usec()
	# Diagonal light streaks with a soft tail.
	for s in _streaks:
		var span := w + 500.0
		var raw := fmod(t * float(s["speed"]) + float(s["phase"]) * 200.0, span)
		var x := raw - 250.0
		var y := float(s["y"]) * h + sin(t * 0.6 + float(s["phase"])) * 24.0
		var len := float(s["len"])
		var dy := len * 0.28
		var c: Color = s["col"]
		var a := float(s["alpha"]) * (0.6 + 0.4 * sin(t * 1.4 + float(s["phase"]))) * streak_mult
		draw_line(Vector2(x - len, y + dy), Vector2(x, y), Color(c.r, c.g, c.b, a * 0.32), 4.5, true)
		draw_line(Vector2(x - len, y + dy), Vector2(x, y), Color(c.r, c.g, c.b, a), 1.4, true)

	# Beat shockwaves radiate from the centre on every hit.
	var center := Vector2(w * 0.5, h * 0.5)
	for r in _ripples:
		var age := t - r
		if age < 0.0:
			continue
		var f := clampf(age / 0.85, 0.0, 1.0)
		var rad := 40.0 + f * maxf(w, h) * 0.7
		var a := (1.0 - f) * (1.0 - f) * 0.20
		draw_arc(center, rad, 0.0, TAU, 64, Color(0.45, 0.85, 1.0, a), 3.0 * (1.0 - f) + 0.5)
		draw_arc(center, rad * 0.72, 0.0, TAU, 48, Color(1.0, 0.5, 0.85, a * 0.5), 1.5)

	if pulse > 0.001:
		draw_rect(Rect2(0, 0, w, h), Color(0.25, 0.5, 1.0, pulse * 0.035))
	perf_streaks_us += float(Time.get_ticks_usec() - _s3)
	perf_draw_us += float(Time.get_ticks_usec() - _pu0)
	perf_draw_calls += 1
