class_name LineTrack
extends RefCounted
## A freely moving / rotating judgment line, driven by sparse keyframes.
## Keyframe fields: t, x, y, rot (radians), sx, sy, alpha, ease ("linear" | "smooth").

class State:
	var pos: Vector2 = Vector2.ZERO
	var rot: float = 0.0
	var scale: Vector2 = Vector2.ONE
	var alpha: float = 1.0
	var direction: Vector2 = Vector2.RIGHT
	var normal: Vector2 = Vector2.UP

const DESIGN_WIDTH := 1600.0
const DESIGN_HEIGHT := 900.0
const BASE_LANE_SPACING := 420.0
const LANE_COUNT := 10  ## keys 1..0; notes spread evenly across all ten cells

## ---- Trackless coordinate model (user: Endgros is a TRACKLESS falling game) ----
## A note's horizontal position is decided ONLY by its chart-authored `x`
## field and is frozen the moment the chart is saved. It is NEVER re-derived
## from the judgment line's live visible span, so rotating/resizing the line
## can no longer drift a note sideways. The ten keyboard cells share this
## exact x range, so a key "touches" a note whose x falls inside its cell.
const NOTE_X0 := 400.0          ## design-space x of cell 0 centre
const NOTE_DX := 86.6667        ## design-space width of one cell (10 cells)
const NOTE_X_CENTER := 790.0    ## NOTE_X0 + 4.5*NOTE_DX (middle of the 10 cells)

## Design-space x -> world offset along the line direction. Depends only on
## the (frozen) chart x and viewport width, NOT on the line's pose at time t.
static func x_to_offset(x: float) -> float:
	return (x - NOTE_X_CENTER) * (viewport_size.x / DESIGN_WIDTH)

## Inverse of x_to_offset: world offset along the line -> design-space x.
static func offset_to_x(off: float) -> float:
	return NOTE_X_CENTER + off / maxf(viewport_size.x / DESIGN_WIDTH, 0.0001)

## Which keyboard cell (0..9) a charted design-space x belongs to.
static func cell_of_x(x: float) -> int:
	return clampi(int(round((x - NOTE_X0) / NOTE_DX)), 0, LANE_COUNT - 1)

## Design-space x at the centre of keyboard cell k.
static func x_of_cell(cell: int) -> float:
	return NOTE_X0 + float(clampi(cell, 0, LANE_COUNT - 1)) * NOTE_DX

var events: Array[Dictionary] = []
var start_time: float = -INF
var end_time: float = INF
var line_id: int = 0
var color_shift: float = 0.0
## Chart keyframes are authored in the 1600x900 design space; remap them to
## the live viewport so the line stays centered and just above the bottom on
## any screen size (including live window resizes).
var viewport_space := false

## Current logical viewport size, refreshed by GameplayScreen every frame.
static var viewport_size := Vector2(DESIGN_WIDTH, DESIGN_HEIGHT)

## Hand-follow offset: during dense DRAG passages the main judgment line
## (line_id 0) chases the pointer. Applied inside sample() so notes, key
## cells and judge rings all ride along consistently. Ghost / transient
## lines use other ids and are never affected.
static var follow_offset := Vector2.ZERO

static func set_viewport_size(v: Vector2) -> void:
	viewport_size = v

static func design_offset() -> Vector2:
	return Vector2((viewport_size.x - DESIGN_WIDTH) * 0.5,
			viewport_size.y - DESIGN_HEIGHT)

## Visible span of the judgment line, in world units along st.direction.
## Shared by lane_offset_for and KeyCells.note_span so notes and the ten key
## cells land on exactly the same coordinates.
static func visible_span(st: State) -> Dictionary:
	var d := st.direction
	var c := st.pos
	var w := viewport_size.x
	var h := viewport_size.y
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
	var base := BASE_LANE_SPACING * w / DESIGN_WIDTH
	if t_max <= t_min:
		return {"start": -1.5 * base, "end": 1.5 * base}
	# Keep the same total on-screen width the old 4-lane layout used (3 spacings).
	var spacing := minf(base, (t_max - t_min) / 3.0)
	var center := (t_min + t_max) * 0.5
	return {"start": center - 1.5 * spacing, "end": center + 1.5 * spacing}

## Horizontal position of a lane along the line direction. Ten lanes (keys
## 1..0) are spread evenly across the visible span; lane N sits at the centre
## of cell N, matching KeyCells so keyboard cells and notes line up exactly.
static func lane_offset(lane: int, span: Dictionary) -> float:
	var start := float(span["start"])
	var cell_w := (float(span["end"]) - start) / float(LANE_COUNT)
	return start + (float(clampi(lane, 0, LANE_COUNT - 1)) + 0.5) * cell_w

## Lane offset fitted to the visible part of the judgment line. Ten lanes are
## distributed evenly across that span (one per keyboard cell).
static func lane_offset_for(lane: int, st: State) -> float:
	return lane_offset(lane, visible_span(st))


func _init(keyframes: Array[Dictionary] = [], id: int = 0,
		is_viewport_space: bool = false) -> void:
	events = keyframes.duplicate(true)
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	line_id = id
	viewport_space = is_viewport_space
	if not events.is_empty():
		start_time = float(events[0].get("t", 0.0))
		end_time = float(events[-1].get("t", INF))

func is_active(t: float) -> bool:
	return t >= start_time and t <= end_time

func _state_from_event(e: Dictionary) -> State:
	var s := State.new()
	s.pos = Vector2(float(e.get("x", 800.0)), float(e.get("y", 700.0)))
	if viewport_space:
		s.pos += design_offset()
	s.rot = float(e.get("rot", 0.0))
	s.scale = Vector2(float(e.get("sx", 1.0)), float(e.get("sy", 1.0)))
	s.alpha = clampf(float(e.get("alpha", 1.0)), 0.0, 1.0)
	s.direction = Vector2.RIGHT.rotated(s.rot)
	s.normal = Vector2.UP.rotated(s.rot)
	return s

func sample(t: float) -> State:
	var s := _sample_raw(t)
	if line_id == 0:
		s.pos += follow_offset
	return s

func _sample_raw(t: float) -> State:
	if events.is_empty():
		return _state_from_event({})
	if t <= float(events[0].get("t", 0.0)):
		return _state_from_event(events[0])
	if t >= float(events[-1].get("t", 0.0)):
		return _state_from_event(events[-1])
	var i := 0
	while i < events.size() - 1 and float(events[i + 1].get("t", 0.0)) < t:
		i += 1
	var a: Dictionary = events[i]
	var b: Dictionary = events[i + 1]
	var ta := float(a.get("t", 0.0))
	var tb := float(b.get("t", 0.0))
	var f := clampf((t - ta) / maxf(tb - ta, 0.001), 0.0, 1.0)
	var ease := String(b.get("ease", "smooth"))
	if ease == "instant":
		f = 1.0  # snap: hold the previous state until this keyframe hits
	elif ease == "smooth":
		f = f * f * (3.0 - 2.0 * f)
	var sa := _state_from_event(a)
	var sb := _state_from_event(b)
	var s := State.new()
	s.pos = sa.pos.lerp(sb.pos, f)
	s.rot = lerp_angle(sa.rot, sb.rot, f)
	s.scale = sa.scale.lerp(sb.scale, f)
	s.alpha = lerpf(sa.alpha, sb.alpha, f)
	s.direction = Vector2.RIGHT.rotated(s.rot)
	s.normal = Vector2.UP.rotated(s.rot)
	return s

static func from_chart(line_events: Array[Dictionary]) -> Array[LineTrack]:
	## Group keyframes by line id. id 0 is the main line.
	var by_id: Dictionary = {}
	for e in line_events:
		var id := int(e.get("line", 0))
		if not by_id.has(id):
			by_id[id] = [] as Array[Dictionary]
		var list: Array[Dictionary] = by_id[id]
		list.append(e)
		by_id[id] = list
	var tracks: Array[LineTrack] = []
	for id in by_id.keys():
		var kfs: Array[Dictionary] = by_id[id]
		tracks.append(LineTrack.new(kfs, int(id), true))
	return tracks
