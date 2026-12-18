class_name NotesRenderer
extends Node2D
## Draws every visible note in one batch. Notes approach along the normal of
## the judgment line they belong to, which keeps rotation-heavy charts readable.

const APPROACH_MS := 1750.0
const TRAVEL := 760.0
# Vertical center of the hittable bar inside flick.png (256x96 canvas).
const FLICK_BAR_CENTER := 68.0

var chart: EndChart
var tracks: Array[LineTrack] = []
var textures: Dictionary = {}
var note_speed := 1.0
var now_ms := 0.0
var states: Array[int] = []
var hit_times: Array[float] = []
var shader_mat: ShaderMaterial
var _sample_cache: Dictionary = {}
## Indices of chord notes (>=2 notes sharing line+time) -> green outer glow.
var _chord_flags: PackedByteArray = PackedByteArray()  ## 1 = chord note (replaces Dictionary lookup in _draw)

# --- Perf: notes are time-sorted, so draw only the visible window and keep
# note fields in typed arrays (no per-frame Dictionary lookups). ---
var _nts: PackedFloat64Array = PackedFloat64Array()
var _nds: PackedFloat32Array = PackedFloat32Array()
var _ntypes: PackedInt32Array = PackedInt32Array()
var _nlanes: PackedInt32Array = PackedInt32Array()
var _nxs: PackedFloat32Array = PackedFloat32Array()  ## chart-authored FIXED design x
var _nlines: PackedInt32Array = PackedInt32Array()
var _nsizes: PackedFloat32Array = PackedFloat32Array()
var _nbamps: PackedFloat32Array = PackedFloat32Array()
var _draw_start := 0      # first note that can still be visible
var _last_now := -1.0e18
## Diagnostics: accumulated _draw microseconds / call count since last read.
var perf_draw_us := 0.0
var perf_draw_calls := 0
# Baked white radial glow sprite — one quad per chord note replaces six big
# translucent draw_circle calls (slow CPU path + heavy fill rate).
var _glow_tex: ImageTexture
## Cached note textures by type index (TAP/HOLD/FLICK/DRAG/LINE_NOTE) — avoids
## a Dictionary.match + dictionary lookup per visible note each frame.
var _tex_by_type: Array = []

func setup(p_chart: EndChart, p_tracks: Array[LineTrack], p_textures: Dictionary) -> void:
	chart = p_chart
	tracks = p_tracks
	textures = p_textures
	states.resize(chart.notes.size())
	hit_times.resize(chart.notes.size())
	var n := chart.notes.size()
	_nts.resize(n)
	_nds.resize(n)
	_ntypes.resize(n)
	_nlanes.resize(n)
	_nxs.resize(n)
	_nlines.resize(n)
	_nsizes.resize(n)
	_nbamps.resize(n)
	for i in range(n):
		var nd: Dictionary = chart.notes[i]
		states[i] = 0
		hit_times[i] = -1.0
		_nts[i] = float(nd.get("t", 0.0))
		_nds[i] = float(nd.get("d", 0.0))
		_ntypes[i] = int(nd.get("type", EndChart.TAP))
		_nlanes[i] = int(nd.get("lane", 0))
		# Fixed authored x. Older charts without x fall back to lane centre so
		# they keep looking identical; new charts use exactly the stored x.
		_nxs[i] = float(nd.get("x", LineTrack.x_of_cell(_nlanes[i])))
		_nlines[i] = int(nd.get("line", 0))
		_nsizes[i] = float(nd.get("size", 170.0))
		_nbamps[i] = float(nd.get("bounce", 0.0))
	_draw_start = 0
	_last_now = -1.0e18
	_glow_tex = _bake_glow()
	_tex_by_type = [
		textures.get("tap", null), textures.get("hold", null),
		textures.get("flick", null), textures.get("drag", null),
		textures.get("line_note", null),
	]
	_detect_chords()

func _bake_glow() -> ImageTexture:
	var N := 128
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var half := float(N) * 0.5
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) + 0.5 - half, float(y) + 0.5 - half) / half
			var a := 0.0
			if d.length() < 1.0:
				a = pow(1.0 - d.length(), 2.6)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)
	var shader := load("res://game/shaders/note_glow.gdshader") as Shader
	if shader:
		shader_mat = ShaderMaterial.new()
		shader_mat.shader = shader
		material = shader_mat

func _detect_chords() -> void:
	# Notes are time-sorted, so notes within one chord time-bucket are
	# contiguous. One linear sweep replaces the old Dictionary-of-arrays
	# grouping (which cost 84-224ms and had int-overflow collision risk).
	var n := _nts.size()
	_chord_flags.resize(n)
	_chord_flags.fill(0)
	var i := 0
	while i < n:
		var j := i + 1
		var line0 := _nlines[i]
		while j < n and absf(_nts[j] - _nts[i]) <= 1.0 and _nlines[j] == line0:
			j += 1
		if j - i >= 2:
			for k in range(i, j):
				_chord_flags[k] = 1
		i = j

func set_time(t: float) -> void:
	if t < _last_now - 0.5:
		_draw_start = 0  # time rewound (restart/seek): rebuild the window
	_last_now = t
	now_ms = t
	if shader_mat:
		shader_mat.set_shader_parameter("pulse", t * 0.001)
	queue_redraw()

func mark(i: int, state: int) -> void:
	if i >= 0 and i < states.size():
		states[i] = state
		hit_times[i] = now_ms
		queue_redraw()

func track_for(id: int) -> LineTrack:
	for tr in tracks:
		if tr.line_id == id:
			return tr
	return tracks[0] if not tracks.is_empty() else LineTrack.new()

func _sample_cached(line_id: int, at_ms: float) -> LineTrack.State:
	# All notes on a line share one sample per frame; key on the sampled time.
	var key := line_id * 1000000007 + int(at_ms)
	if _sample_cache.has(key):
		return _sample_cache[key]
	var st := track_for(line_id).sample(at_ms)
	_sample_cache[key] = st
	return st

func _draw() -> void:
	if chart == null:
		return
	var t0 := Time.get_ticks_usec()
	_sample_cache.clear()
	var approach := APPROACH_MS / maxf(note_speed, 0.2)
	var now := now_ms
	var n := _nts.size()
	# Advance the window start past notes that are fully invisible
	# (expired past their hold tail + fade margin). Monotonic + cheap.
	while _draw_start < n and _nts[_draw_start] + _nds[_draw_start] + 250.0 < now:
		_draw_start += 1
	var i := _draw_start
	var t_end := now + approach
	while i < n and _nts[i] <= t_end:
		if states[i] != 0:
			# A HOLD whose head was hit keeps its body strip alive on the
			# judgment line while the key is down (Phigros "consuming"
			# look): head gone, body shrinks toward the tail. state==3
			# (released early) keeps the remaining body but DIMMED gray
			# until it fully passes. states==2 (finished cleanly) vanishes.
			if (states[i] == 1 or states[i] == 3) and _ntypes[i] == EndChart.HOLD:
				var tail_rem := _nts[i] + _nds[i] - now
				if tail_rem > 0.0:
					var hst := _sample_cached(_nlines[i], now)
					var hoff := LineTrack.x_to_offset(_nxs[i])
					var hpos := hst.pos + hst.direction * hoff
					var tpos := hpos + hst.normal \
							* clampf(tail_rem / approach, 0.0, 1.2) * TRAVEL * note_speed
					_draw_hold_body(hpos, tpos, _nsizes[i], hst.alpha * 0.92,
							states[i] == 3)
				i += 1
				continue
		var hit_t := _nts[i]
		var remain := hit_t - now
		var note_d := _nds[i]
		if remain < -note_d - 220.0:
			i += 1
			continue
		var note_type := _ntypes[i]
		var lane := _nlanes[i]
		# Sample the line at the CURRENT frame so notes ride the line as it
		# moves/rotates (they stay glued to it at all times).
		var st := _sample_cached(_nlines[i], now)
		var p := clampf(1.0 - remain / approach, 0.0, 1.0)
		var alpha := clampf(p * 4.0, 0.0, 1.0) * st.alpha
		# Trackless: horizontal position comes from the chart's frozen x, not
		# from a lane index re-derived from the line's visible span each frame.
		var lane_off := LineTrack.x_to_offset(_nxs[i])
		var head_pos := st.pos + st.direction * lane_off + st.normal * remain / approach * TRAVEL * note_speed
		# Bouncy notes: huge hops along the travel axis while falling; the
		# bounce decays spatially so the block lands EXACTLY on the line.
		var bamp := _nbamps[i]
		if bamp > 0.0 and remain > 0.0:
			var boff := 105.0 * bamp * absf(sin(remain * 0.011))
			head_pos += st.normal * boff
		var size := _nsizes[i]

		# Hold tail: Phigros-style semi-transparent strip as wide as the note.
		if note_type == EndChart.HOLD:
			var tail_remain := hit_t + note_d - now
			var tail_pos := st.pos + st.direction * lane_off \
					+ st.normal * clampf(tail_remain / approach, -0.2, 1.2) * TRAVEL * note_speed
			_draw_hold_body(head_pos, tail_pos, size, alpha)

		# Chord notes (several falling together) get a green outer glow:
		# one baked-gradient quad instead of six big translucent circles.
		if _chord_flags[i] == 1 and _glow_tex != null:
			var gr := size * 1.75
			draw_texture_rect(_glow_tex,
					Rect2(head_pos.x - gr, head_pos.y - gr, gr * 2.0, gr * 2.0),
					false, Color(0.45, 1.0, 0.60, alpha * 0.30))

		var bsq := Vector2.ONE
		if bamp > 0.0 and remain > 0.0:
			var sq := 0.16 * bamp * absf(cos(remain * 0.011))
			bsq = Vector2(1.0 - sq * 0.5, 1.0 + sq)  # squash & stretch mid-hop
		draw_set_transform(head_pos, st.rot, bsq)
		# HOLD is ONE plain bar: no head capsule (its texture was the tap
		# image), the body strip below IS the whole note.
		if note_type != EndChart.HOLD:
			var tex: Texture2D = null
			if note_type >= 0 and note_type < _tex_by_type.size():
				tex = _tex_by_type[note_type]
			if tex != null:
				var s: Vector2 = tex.get_size()
				var scale := size / maxf(s.x, 1.0)
				# Anchor offset: keep the hittable bar centered on the note position
				# (flick's arrow extends the canvas upward, bar sits lower in it).
				var anchor := Vector2.ZERO
				if note_type == EndChart.FLICK:
					anchor = Vector2(0.0, -(FLICK_BAR_CENTER - s.y * 0.5) * scale)
				draw_texture_rect(tex, Rect2(-s.x * scale * 0.5 + anchor.x, -s.y * scale * 0.5 + anchor.y, s.x * scale, s.y * scale), false, Color(1, 1, 1, alpha))
			else:
				_draw_shape(note_type, size, _tint_for(note_type, lane), alpha, now)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		i += 1
	perf_draw_us += float(Time.get_ticks_usec() - t0)
	perf_draw_calls += 1

## Plain hold body strip between head and tail: one uniform translucent blue
## bar, no ticks / embedded capsules (user: hold is just a plain note).
## dim=true (released early / lost): the remaining body turns dark gray.
func _draw_hold_body(head_pos: Vector2, tail_pos: Vector2, size: float,
		alpha: float, dim: bool = false) -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var body_tex := textures.get("hold_body", null) as Texture2D
	var modulate := Color(1, 1, 1, alpha)
	var fallback := Color(0.55, 0.85, 1.0, alpha * 0.42)
	if dim:
		modulate = Color(0.42, 0.45, 0.52, alpha * 0.55)
		fallback = Color(0.42, 0.46, 0.54, alpha * 0.25)
	if body_tex != null:
		var seg := tail_pos - head_pos
		var seg_len := maxf(seg.length(), 2.0)
		var mid := (head_pos + tail_pos) * 0.5
		# Body is exactly as wide as a note bar (208/256 of size).
		var bw := size * 0.8125
		var bsize: Vector2 = body_tex.get_size()
		var bsc := bw / maxf(bsize.x, 1.0)
		draw_set_transform(mid, seg.angle() + PI * 0.5, Vector2(bsc, seg_len / maxf(bsize.y, 1.0)))
		draw_texture_rect(body_tex, Rect2(-bsize.x * 0.5, -bsize.y * 0.5, bsize.x, bsize.y), false, modulate)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		draw_line(head_pos, tail_pos, fallback, size * 0.88, true)

const LANE_COLORS: Array[Color] = [
	Color(0.35, 0.92, 1.0),
	Color(0.65, 0.72, 1.0),
	Color(1.0, 0.62, 0.88),
	Color(1.0, 0.82, 0.45),
]
const LINE_COLOR := Color(1.0, 0.95, 0.35)

func _tint_for(note_type: int, lane: int) -> Color:
	if note_type == EndChart.LINE_NOTE:
		return LINE_COLOR
	return LANE_COLORS[clampi(lane, 0, 3)]

func _texture_for(note_type: int, tex: Dictionary) -> Texture2D:
	var key := "tap"
	match note_type:
		EndChart.HOLD: key = "hold"
		EndChart.FLICK: key = "flick"
		EndChart.DRAG: key = "drag"
		EndChart.LINE_NOTE: key = "line_note"
	return tex.get(key, null) as Texture2D

func _draw_shape(note_type: int, size: float, _tint: Color, alpha: float, t: float) -> void:
	# Fallback shapes in the real-screenshot palette (azure/pink/yellow).
	var half_w := size * 0.406  # capsule bar width = 208/256 of size
	var half_h := size * 0.086  # bar height  = 44/256 of size
	var azure := Color(0.04, 0.73, 0.96, alpha)
	var pink := Color(0.99, 0.35, 0.55, alpha)
	var border := Color(1, 1, 1, alpha * 0.94)
	match note_type:
		EndChart.TAP, EndChart.HOLD:
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), azure)
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), border, false, 2.5)
		EndChart.FLICK:
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), pink)
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), border, false, 2.5)
			draw_line(Vector2(-half_w * 0.35, -half_h * 3.4), Vector2.ZERO, border, 3.0)
			draw_line(Vector2.ZERO, Vector2(half_w * 0.35, -half_h * 3.4), border, 3.0)
		EndChart.DRAG:
			# Same long capsule as tap, yellow glass + white diamond marker.
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0),
					Color(1.0, 0.82, 0.2, alpha))
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), border, false, 2.5)
			var dm := half_h * 0.9
			var pts := PackedVector2Array([Vector2(0, -dm), Vector2(dm * 1.4, 0),
					Vector2(0, dm), Vector2(-dm * 1.4, 0)])
			draw_colored_polygon(pts, Color(1, 1, 1, alpha))
		EndChart.LINE_NOTE:
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), Color(0.6, 0.9, 1.0, alpha))
			draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), border, false, 2.5)
