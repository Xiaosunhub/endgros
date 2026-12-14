class_name TitleFx
extends Node2D
## v3.0 title ambience: concentric rotating energy arcs, a slowly spinning
## judgment-line crosshair behind the logo, and drifting motes. Pure _draw
## with cheap primitives (no draw_circle — that path is slow in Godot 4.7).

var _t := 0.0
var w := 1600.0
var h := 900.0
var _motes: PackedVector2Array = PackedVector2Array()
var _mote_phase: PackedFloat32Array = PackedFloat32Array()

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 38711
	var vs := get_viewport_rect().size
	w = vs.x
	h = vs.y
	for i in range(56):
		_motes.append(Vector2(rng.randf(), rng.randf()))
		_mote_phase.append(rng.randf_range(0.0, TAU))

func _process(delta: float) -> void:
	_t += delta
	var vs := get_viewport_rect().size
	if vs.x != w or vs.y != h:
		w = vs.x
		h = vs.y
	queue_redraw()

func _draw() -> void:
	var c := Vector2(w * 0.74, h * 0.5)
	var t := _t

	# Rotating concentric arcs — cyan / pink alternating, echoing the
	# judgment rings used in gameplay.
	for ring in range(4):
		var r := 150.0 + float(ring) * 78.0
		var spin: float = t * (0.10 + float(ring) * 0.035) * (1.0 if ring % 2 == 0 else -1.0)
		var col := Color(0.15, 0.72, 1.0) if ring % 2 == 0 else Color(1.0, 0.42, 0.78)
		var a := 0.10 - float(ring) * 0.017
		var seg := 5
		for k in range(seg):
			var a0 := spin + TAU * float(k) / float(seg)
			var a1 := a0 + TAU / float(seg) * 0.56
			draw_arc(c, r, a0, a1, 24, Color(col.r, col.g, col.b, a), 3.0, true)

	# Fan of thin light rays sweeping through the arcs.
	for i in range(12):
		var ang := t * 0.18 + TAU * float(i) / 12.0
		var dir := Vector2.RIGHT.rotated(ang)
		var a := 0.035 + 0.02 * sin(t * 1.4 + float(i))
		draw_line(c + dir * 120.0, c + dir * 470.0,
				Color(0.45, 0.8, 1.0, a), 2.0, true)

	# Faint crosshair (the judgment-line motif) behind the logo area.
	var lc := Vector2(w * 0.30, h * 0.55)
	var lr := 210.0
	draw_line(lc + Vector2(-lr, 0), lc + Vector2(lr, 0),
			Color(0.2, 0.7, 1.0, 0.05), 2.0, true)
	draw_line(lc + Vector2(0, -lr), lc + Vector2(0, lr),
			Color(1.0, 0.4, 0.75, 0.045), 2.0, true)
	for k in range(3):
		var rr := lr * (0.4 + float(k) * 0.3)
		draw_arc(lc, rr, 0.0, TAU, 48, Color(0.3, 0.8, 1.0, 0.035), 2.0, true)

	# Drifting motes (tiny rects, not circles).
	for i in range(_motes.size()):
		var m := _motes[i]
		var px := fmod(m.x * w + t * (8.0 + float(i % 5) * 3.0), w)
		var py := m.y * h + sin(t * 0.5 + _mote_phase[i]) * 18.0
		var a2 := 0.10 + 0.10 * sin(t * 1.7 + _mote_phase[i])
		draw_rect(Rect2(px - 1.5, py - 1.5, 3.0, 3.0),
				Color(0.8, 0.92, 1.0, a2))
