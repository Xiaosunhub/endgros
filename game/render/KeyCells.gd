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

## Trackless: cells are laid out at FIXED design-space x positions (the same
## x the chart stores). They ride the line's pose but never depend on its
## visible span, so they stay glued to a note whose x is fixed by the chart.
static func note_span(_st: LineTrack.State) -> Dictionary:
	var start := LineTrack.x_to_offset(LineTrack.NOTE_X0 - LineTrack.NOTE_DX * 0.5)
	var end := LineTrack.x_to_offset(
			LineTrack.NOTE_X0 + LineTrack.NOTE_DX * (float(CELL_COUNT) - 0.5))
	return {"start": start, "end": end}

## Which cell does a point (world space) project onto, along the main line?
func cell_for_point(world_pos: Vector2, st: LineTrack.State) -> int:
	var s := (world_pos - st.pos).dot(st.direction)
	var x := LineTrack.offset_to_x(s)
	return LineTrack.cell_of_x(x)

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
