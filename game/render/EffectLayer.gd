class_name EffectLayer
extends Node2D
## Hit rings, sparks, combo milestones, judgment popups and screen-shake state.

var effects: Array[Dictionary] = []
var flash_color: Color = Color.WHITE
var flash_amount: float = 0.0
var aberration: float = 0.0
var shake_amount: float = 0.0
var camera_offset: Vector2 = Vector2.ZERO
# --- per-song fx (defaults keep stock behaviour) ---
var flash_mult := 1.0
var shake_mult := 1.0
var hit_tint := Color(1, 1, 1)

func apply_fx(fx: Dictionary) -> void:
	flash_mult = float(fx.get("flash", 1.0))
	shake_mult = float(fx.get("shake", 1.0))
	hit_tint = fx.get("hit", Color(1, 1, 1))

func spawn_hit(pos: Vector2, grade: int, color: Color, combo: int = 0) -> void:
	# Per-song tint (hit fx color): white keeps the stock palette.
	if hit_tint.r != 1.0 or hit_tint.g != 1.0 or hit_tint.b != 1.0:
		color = Color(clampf(color.r * hit_tint.r, 0.0, 1.0),
				clampf(color.g * hit_tint.g, 0.0, 1.0),
				clampf(color.b * hit_tint.b, 0.0, 1.0))
	# v3.0 combo-tiered visuals: high combo tints the ring and adds an extra
	# counter-rotating outer ring, so a long chain visibly "levels up".
	var tier := 0
	if combo >= 100:
		tier = 2
	elif combo >= 50:
		tier = 1
	var ring_col := color
	if tier >= 1 and grade <= 1:
		ring_col = color.lerp(Color(1.0, 0.72, 0.32), 0.45 if tier == 1 else 0.75)
	effects.append({
		"kind": "ring", "pos": pos, "born": now(), "life": 0.52,
		"color": ring_col, "grade": grade, "tier": tier,
	})
	if tier >= 1 and grade <= 1:
		effects.append({
			"kind": "ring2", "pos": pos, "born": now(), "life": 0.62,
			"color": ring_col, "grade": grade, "tier": tier,
		})
	if grade <= 1:
		effects.append({
			"kind": "sparks", "pos": pos, "born": now(), "life": 0.55,
			"color": color, "grade": grade,
		})
		if grade == 0:
			effects.append({
				"kind": "burst", "pos": pos, "born": now(), "life": 0.34,
				"color": color, "grade": grade,
			})
			flash(color, 0.20)
			shake(4.5)
		else:
			flash(color, 0.10)
			shake(2.2)
	elif grade == 2:
		flash(color, 0.06)
		shake(1.2)

func spawn_text(pos: Vector2, text: String, color: Color, big := false) -> void:
	effects.append({
		"kind": "text", "pos": pos, "born": now(),
		"life": 1.0 if big else 0.72,
		"text": text, "color": color, "big": big,
	})

func spawn_combo(n: int) -> void:
	if n < 50 or n % 50 != 0:
		return
	var vs := get_viewport_rect().size
	var c := Color(0.55, 0.95, 1.0) if n < 200 else Color(1.0, 0.65, 0.95)
	effects.append({
		"kind": "shock", "pos": vs * 0.5, "born": now(), "life": 0.9,
		"color": c, "grade": 0,
	})
	spawn_text(vs * 0.5 + Vector2(0, -150), "%d  COMBO" % n, c, true)
	flash(c, 0.12)
	shake(6.0)

func flash(color: Color, amount: float) -> void:
	flash_color = color
	flash_amount = maxf(flash_amount, amount * flash_mult)
	aberration = maxf(aberration, amount * flash_mult * 3.0)

func shake(amount: float) -> void:
	shake_amount = maxf(shake_amount, amount * shake_mult)

func now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0

func _process(delta: float) -> void:
	flash_amount = maxf(0.0, flash_amount - delta * 1.6)
	aberration = maxf(0.0, aberration - delta * 5.5)
	shake_amount = maxf(0.0, shake_amount - delta * 26.0)
	camera_offset = Vector2(
		randf_range(-shake_amount, shake_amount),
		randf_range(-shake_amount, shake_amount)
	) if shake_amount > 0.01 else Vector2.ZERO
	var t := now()
	var alive: Array[Dictionary] = []
	for e in effects:
		if t - float(e["born"]) < float(e["life"]):
			alive.append(e)
	effects = alive
	queue_redraw()

func _draw_poly_ring(pos: Vector2, radius: float, sides: int, rot: float,
		col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in range(sides):
		var a := TAU * float(i) / float(sides) + rot
		pts.append(pos + Vector2.RIGHT.rotated(a) * radius)
	for i in range(sides):
		draw_line(pts[i], pts[(i + 1) % sides], col, width, true)

func _draw() -> void:
	var _pu0 := Time.get_ticks_usec()
	var t := now()
	for e in effects:
		var age := t - float(e["born"])
		var f := clampf(age / float(e["life"]), 0.0, 1.0)
		var col: Color = e["color"]
		col.a = 1.0 - f
		var pos: Vector2 = e["pos"]
		match String(e["kind"]):
			"ring":
				var radius := 16.0 + f * 122.0
				draw_arc(pos, radius, 0.0, TAU, 48, col, 5.0 * (1.0 - f) + 1.0)
				_draw_poly_ring(pos, radius * 0.82, 6, -f * 1.2,
						Color(col.r, col.g, col.b, col.a * 0.85), 2.0)
				_draw_poly_ring(pos, radius * 0.52, 4, f * 1.8,
						Color(col.r, col.g, col.b, col.a * 0.6), 1.6)
				draw_rect(Rect2(pos.x - 11.0 * (1.0 - f), pos.y - 11.0 * (1.0 - f),
						22.0 * (1.0 - f), 22.0 * (1.0 - f)),
						Color(1, 1, 1, col.a * 0.7))
			"ring2":
				# Counter-rotating outer halo for high-combo chains.
				var radius2 := 30.0 + f * 168.0
				var tier2 := int(e.get("tier", 1))
				draw_arc(pos, radius2, f * 2.0, f * 2.0 + PI * 1.3, 32,
						Color(col.r, col.g, col.b, col.a * 0.55),
						4.0 * (1.0 - f) + 1.0)
				_draw_poly_ring(pos, radius2 * 0.9, 3, -f * 2.4,
						Color(col.r, col.g, col.b, col.a * 0.4), 2.0)
				if tier2 >= 2:
					draw_arc(pos, radius2 * 1.16, -f * 1.6, -f * 1.6 + PI, 24,
							Color(1.0, 0.9, 0.55, col.a * 0.5), 3.0 * (1.0 - f) + 0.6)
			"sparks":
				var seed := int(e["grade"]) * 7
				var count := 18
				for i in range(count):
					var ang := TAU * float(i) / float(count) + float(seed) * 0.1 + f * 0.25
					var dir := Vector2.RIGHT.rotated(ang)
					var inner := 14.0 + f * 54.0
					var outer := inner + 62.0 * (1.0 - f)
					draw_line(pos + dir * inner, pos + dir * outer,
							Color(col.r, col.g, col.b, col.a * 0.32), 6.0 * (1.0 - f) + 1.0, true)
					draw_line(pos + dir * inner, pos + dir * outer, col,
							2.4 * (1.0 - f) + 0.4, true)
			"burst":
				var reach := 165.0 * (1.0 - f * 0.45)
				var bc := Color(col.r, col.g, col.b, col.a * 0.9)
				draw_line(pos + Vector2(-reach, 0), pos + Vector2(reach, 0),
						bc, 5.0 * (1.0 - f) + 0.5, true)
				draw_line(pos + Vector2(0, -reach * 0.62), pos + Vector2(0, reach * 0.62),
						bc, 5.0 * (1.0 - f) + 0.5, true)
				draw_circle(pos, 18.0 * (1.0 - f) + 2.0, Color(1, 1, 1, col.a * 0.85))
			"shock":
				var vs := get_viewport_rect().size
				var rad := 60.0 + f * maxf(vs.x, vs.y) * 0.8
				var a2 := (1.0 - f) * (1.0 - f) * 0.5
				draw_arc(pos, rad, 0.0, TAU, 64,
						Color(col.r, col.g, col.b, a2), 6.0 * (1.0 - f) + 1.0)
				_draw_poly_ring(pos, rad * 0.8, 6, f * 0.6,
						Color(col.r, col.g, col.b, a2 * 0.7), 2.0)
			"text":
				var big := bool(e.get("big", false))
				var drift := Vector2(0, -(70.0 if big else 46.0) * f)
				var font := ThemeDB.fallback_font
				if font:
					var width := 420.0 if big else 150.0
					var size := 42 if big else 30
					draw_string(font, pos + drift + Vector2(-width * 0.5, 0),
							String(e["text"]), HORIZONTAL_ALIGNMENT_CENTER, width, size, col)
	perf_draw_us += float(Time.get_ticks_usec() - _pu0)
	perf_draw_calls += 1

## Diagnostics: CPU time spent in _draw since last read.
var perf_draw_us := 0.0
var perf_draw_calls := 0
