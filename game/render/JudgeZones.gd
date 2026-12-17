class_name JudgeZones
extends Node2D
## Phigros-style judgment zone decoration: a golden ring + square + slowly
## rotating diamond drawn at every lane landing point on each active line.
## Mirrors the reference video (Beethoven Blessing IN). Hits make it pulse.

var tracks: Array[LineTrack] = []
var now_ms := 0.0
var _pulse_until := -1.0e18
var _pulse_lane := -1
var _pulse_line := -1

func setup(p_tracks: Array[LineTrack]) -> void:
	tracks = p_tracks

func set_time(t: float) -> void:
	now_ms = t
	queue_redraw()

func pulse(line_id: int, lane: int) -> void:
	_pulse_line = line_id
	_pulse_lane = lane
	_pulse_until = now_ms + 130.0
	queue_redraw()

func _draw() -> void:
	var t := now_ms * 0.001
	var spin := t * 0.9
	var pulse_amt := clampf((_pulse_until - now_ms) / 130.0, 0.0, 1.0)
	for tr in tracks:
		if not tr.is_active(now_ms):
			continue
		var st: LineTrack.State = tr.sample(now_ms)
		if st.alpha <= 0.01:
			continue
		for lane in range(LineTrack.LANE_COUNT):
			# Trackless: landing rings sit at the fixed chart-x cell centres.
			var off := LineTrack.x_to_offset(LineTrack.x_of_cell(lane))
			var c := st.pos + st.direction * off
			var hot := pulse_amt if (pulse_amt > 0.0 and tr.line_id == _pulse_line and lane == _pulse_lane) else 0.0
			_draw_zone(c, spin + float(lane) * 0.35, st.alpha, hot)

func _draw_zone(c: Vector2, spin: float, alpha: float, hot: float) -> void:
	var a := alpha
	var warm := 1.0 + hot * 0.12
	var r := 46.0 * warm

	# Slowly rotating diamond outline (outer, faint).
	var d := r * 1.30
	var pts := PackedVector2Array([
		c + Vector2(0, -d), c + Vector2(d, 0),
		c + Vector2(0, d), c + Vector2(-d, 0),
	])
	for k in range(4):
		var p0 := _rot(pts[k], c, spin)
		var p1 := _rot(pts[(k + 1) % 4], c, spin)
		draw_line(p0, p1, Color(1.0, 0.86, 0.34, 0.30 * a), 2.5, true)

	# Square outline aligned to the line direction.
	var q := r * 0.82
	var sq := PackedVector2Array([
		c + Vector2(-q, -q), c + Vector2(q, -q),
		c + Vector2(q, q), c + Vector2(-q, q),
	])
	for k in range(4):
		draw_line(sq[k], sq[(k + 1) % 4], Color(1.0, 0.90, 0.42, 0.58 * a), 2.5, true)

	# Concentric partial golden arcs (the signature ring segments).
	_arc(c, r * 1.04, -2.55, -0.58, Color(1.0, 0.88, 0.30, 0.85 * a), 3.5)
	_arc(c, r * 1.04, 0.58, 2.55, Color(1.0, 0.88, 0.30, 0.85 * a), 3.5)
	_arc(c, r * 0.72, -2.35, -0.78, Color(1.0, 0.94, 0.52, 0.65 * a), 2.5)
	_arc(c, r * 0.72, 0.78, 2.35, Color(1.0, 0.94, 0.52, 0.65 * a), 2.5)

	# Inner ring + centre dot (brightens on a hit).
	_arc(c, r * 0.46, 0.0, TAU, Color(1.0, 0.92, 0.45, (0.48 + hot * 0.4) * a), 2.5)
	draw_rect(Rect2(c.x - 5.0, c.y - 5.0, 10.0, 10.0),
			Color(1.0, 0.88, 0.30, (0.85 + hot * 0.15) * a))

func _arc(c: Vector2, radius: float, a0: float, a1: float, col: Color, w: float) -> void:
	draw_arc(c, radius, a0, a1, maxi(8, int((a1 - a0) * radius * 0.06)), col, w, true)

func _rot(p: Vector2, c: Vector2, ang: float) -> Vector2:
	var v := p - c
	var ca := cos(ang)
	var sa := sin(ang)
	return c + Vector2(v.x * ca - v.y * sa, v.x * sa + v.y * ca)
