class_name KeyCells
extends Node2D
## PC keyboard cells: the main judgment line is divided into 10 equal cells,
## keys 1..0 (zero = last cell) map to them. Pressing a key lights up its
## cell with a 5px highlight bar on the line; every cell carries its key
## label just below the line.

const CELL_COUNT := 10
const HIGHLIGHT_W := 5.0  # highlight bar thickness in px (spec: 5px)
const LABEL_OFFSET := 36.0

var track: LineTrack = null
var now_ms := 0.0
var pressed: Dictionary = {}  # cell index -> press time ms
var key_chars: Array[String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

func setup(p_track: LineTrack) -> void:
	track = p_track

func set_time(t: float) -> void:
	now_ms = t
	queue_redraw()

func set_pressed(cell: int, down: bool) -> void:
	if down:
		pressed[cell] = now_ms
	else:
		pressed.erase(cell)
	queue_redraw()

func clear_all() -> void:
	pressed.clear()
	queue_redraw()

## Span (in direction-units from the line origin) that the notes actually
## occupy: same math as LineTrack.lane_offset_for, but returning the full
## centered region covered by lanes 0..3.
static func note_span(st: LineTrack.State) -> Dictionary:
	var d := st.direction
	var c := st.pos
	var w := LineTrack.viewport_size.x
	var h := LineTrack.viewport_size.y
	var margin := 118.0
	var t_min := -INF
	var t_max := INF
	for axis in range(2):
		var dv := d.x if axis == 0 else d.y
		var cv := c.x if axis == 0 else c.y
		var lim := w if axis == 0 else h
		if absf(dv) > 0.0001:
			var t1 := (0.0 - cv) / dv
			var t2 := (lim - cv) / dv
			t_min = maxf(t_min, minf(t1, t2) + margin)
			t_max = minf(t_max, maxf(t1, t2) - margin)
	if t_max <= t_min:
		return {"start": -1.5 * LineTrack.BASE_LANE_SPACING * w / LineTrack.DESIGN_WIDTH,
				"end": 1.5 * LineTrack.BASE_LANE_SPACING * w / LineTrack.DESIGN_WIDTH}
	var base := LineTrack.BASE_LANE_SPACING * w / LineTrack.DESIGN_WIDTH
	var spacing := minf(base, (t_max - t_min) / 3.0)
	var center := (t_min + t_max) * 0.5
	return {"start": center - 1.5 * spacing, "end": center + 1.5 * spacing}

## Which cell does a point (world space) project onto, along the main line?
func cell_for_point(world_pos: Vector2, st: LineTrack.State) -> int:
	var span := note_span(st)
	var s := (world_pos - st.pos).dot(st.direction)
	var cell_w := (float(span["end"]) - float(span["start"])) / float(CELL_COUNT)
	if cell_w <= 0.0:
		return -1
	var idx := int(floor((s - float(span["start"])) / cell_w))
	return clampi(idx, 0, CELL_COUNT - 1)

func _draw() -> void:
	var _pu0 := Time.get_ticks_usec()
	if track == null:
		return
	var st := track.sample(now_ms)
	if st.alpha <= 0.01:
		return
	var span := note_span(st)
	var span_len := float(span["end"]) - float(span["start"])
	if span_len <= 0.0:
		return
	var cell_w := span_len / float(CELL_COUNT)
	var below := -st.normal  # opposite side of the falling notes

	# subtle boundary ticks between cells
	for k in range(CELL_COUNT + 1):
		var p := st.pos + st.direction * (float(span["start"]) + cell_w * float(k))
		draw_line(p - below * 7.0, p + below * 7.0,
				Color(0.62, 0.9, 1.0, 0.22 * st.alpha), 2.0)

	# key labels under each cell center
	var font := ThemeDB.fallback_font
	for k in range(CELL_COUNT):
		var center := st.pos + st.direction * (float(span["start"]) + cell_w * (float(k) + 0.5))
		var is_on: bool = pressed.has(k)
		var col := Color(1.0, 0.98, 0.75, 0.98 * st.alpha) if is_on \
				else Color(0.62, 0.86, 1.0, 0.62 * st.alpha)
		var txt := key_chars[k]
		var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
		var lp := center + below * LABEL_OFFSET - Vector2(ts.x * 0.5, -ts.y * 0.35)
		draw_string(font, lp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, col)
		if is_on:
			# pressed cells get a soft halo around the label too
			draw_circle(center + below * LABEL_OFFSET + Vector2(0, -2),
					17.0, Color(0.55, 0.95, 1.0, 0.13 * st.alpha))

	# highlight bars: 5px bright core + soft aura, one per held cell
	for cell_v in pressed.keys():
		var cell := int(cell_v)
		var p0 := st.pos + st.direction * (float(span["start"]) + cell_w * float(cell))
		var p1 := st.pos + st.direction * (float(span["start"]) + cell_w * float(cell + 1))
		var age := now_ms - float(pressed[cell_v])
		var flash := 1.0 + 0.35 * exp(-age * 0.012)  # extra pop right at press
		draw_line(p0, p1, Color(0.5, 0.95, 1.0, 0.22 * st.alpha), 16.0 * flash)
		draw_line(p0, p1, Color(0.75, 0.98, 1.0, 0.95 * st.alpha), HIGHLIGHT_W * flash)
	perf_draw_us += float(Time.get_ticks_usec() - _pu0)
	perf_draw_calls += 1

## Diagnostics: CPU time spent in _draw since last read.
var perf_draw_us := 0.0
var perf_draw_calls := 0
