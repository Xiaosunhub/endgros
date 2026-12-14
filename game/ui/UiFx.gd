class_name UiFx
extends Node2D
## Animated menu background: vertical gradient, sliding diagonal slashes,
## floating note shards and pulsing glow orbs. Pure _draw, no assets.

var w := 1600.0
var h := 900.0

var _slashes: Array = []
var _shards: Array = []
var _t := 0.0

const C_CYAN := Color(0.04, 0.74, 0.97)
const C_PINK := Color(1.0, 0.45, 0.75)
const C_VIOLET := Color(0.62, 0.38, 1.0)


func _ready() -> void:
	var vs := get_viewport_rect().size
	w = vs.x
	h = vs.y
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	for i in range(7):
		_slashes.append({
			"y": rng.randf_range(0.05, 0.95) * h,
			"speed": rng.randf_range(60.0, 190.0) * (1 if rng.randf() > 0.35 else -1),
			"len": rng.randf_range(240.0, 620.0),
			"alpha": rng.randf_range(0.05, 0.16),
			"width": rng.randf_range(1.5, 3.5),
			"col": [C_CYAN, C_PINK, C_VIOLET, Color.WHITE][rng.randi() % 4],
			"phase": rng.randf_range(0.0, TAU),
		})
	for i in range(46):
		_shards.append({
			"x": rng.randf_range(0.0, w),
			"y": rng.randf_range(0.0, h),
			"speed": rng.randf_range(14.0, 55.0),
			"size": rng.randf_range(5.0, 16.0),
			"rot": rng.randf_range(0.0, TAU),
			"spin": rng.randf_range(-1.2, 1.2),
			"phase": rng.randf_range(0.0, TAU),
			"col": [C_CYAN, C_PINK, Color.WHITE, C_VIOLET][rng.randi() % 4],
		})

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	# Track live viewport size so resizing reflows the whole background.
	var vs := get_viewport_rect().size
	w = vs.x
	h = vs.y
	# vertical gradient base
	var rows := 48
	var top := Color(0.012, 0.016, 0.055)
	var mid := Color(0.035, 0.05, 0.14)
	var bot := Color(0.05, 0.09, 0.22)
	for i in range(rows):
		var f0 := float(i) / rows
		var col: Color
		if f0 < 0.55:
			col = top.lerp(mid, f0 / 0.55)
		else:
			col = mid.lerp(bot, (f0 - 0.55) / 0.45)
		draw_rect(Rect2(0, f0 * h, w, h / rows + 1.0), col)

	# pulsing glow orbs (layered low-alpha circles)
	for g in [[w * 0.82, h * 0.24, C_CYAN, 0.55], [w * 0.15, h * 0.8, C_PINK, 0.4]]:
		var gx: float = g[0]
		var gy: float = g[1]
		var gc: Color = g[2]
		var pulse := 0.75 + 0.25 * sin(_t * 0.9 + gx)
		for k in range(3):
			var r: float = (170.0 + float(k) * 120.0) * pulse * g[3]
			var a: float = 0.045 / (k + 1.0)
			draw_circle(Vector2(gx, gy), r, Color(gc.r, gc.g, gc.b, a))

	# diagonal slashes sliding across
	for s in _slashes:
		var slen: float = s["len"]
		var span: float = w + slen * 1.5
		var raw := fmod(_t * float(s["speed"]), span * 2.0)
		var x := (raw if raw >= 0.0 else raw + span * 2.0) - slen * 1.25
		var y: float = float(s["y"]) + sin(_t * 0.7 + float(s["phase"])) * 18.0
		var dy: float = slen * 0.30
		var a: float = float(s["alpha"]) * (0.6 + 0.4 * sin(_t * 1.3 + float(s["phase"])))
		var scol: Color = s["col"]
		draw_line(Vector2(x - slen, y + dy), Vector2(x + slen, y - dy),
				Color(scol.r, scol.g, scol.b, a), float(s["width"]))

	# floating note shards
	for p in _shards:
		var py: float = fmod(p["y"] - _t * p["speed"], h + 40.0)
		if py < -30.0:
			py += h + 40.0
		var px: float = p["x"] + sin(_t * 0.5 + p["phase"]) * 26.0
		var a := 0.12 + 0.12 * sin(_t * 1.6 + p["phase"] * 3.0)
		var sz: float = p["size"] * (0.7 + 0.3 * sin(_t + p["phase"]))
		draw_set_transform(Vector2(px, py), p["rot"] + _t * p["spin"], Vector2.ONE)
		# capsule-ish shard: thin rect + brighter core
		draw_rect(Rect2(-sz, -sz * 0.28, sz * 2.0, sz * 0.56),
				Color(p["col"].r, p["col"].g, p["col"].b, a))
		draw_rect(Rect2(-sz * 0.55, -sz * 0.12, sz * 1.1, sz * 0.24),
				Color(1, 1, 1, a * 0.7))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# scanline shimmer band sweeping down
	var band_y := fmod(_t * 55.0, h + 300.0) - 150.0
	for k in range(9):
		var a2 := 0.028 * (1.0 - float(k) / 9.0)
		draw_rect(Rect2(0, band_y + float(k) * 3.0, w, 2.0), Color(0.7, 0.9, 1.0, a2))
