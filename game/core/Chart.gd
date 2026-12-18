class_name EndChart
extends RefCounted
## Parsed, immutable chart data. Times are milliseconds from song start.

const TAP := 0
const HOLD := 1
const FLICK := 2
const DRAG := 3
const LINE_NOTE := 4
const NOTE_TYPE_NAMES := ["TAP", "HOLD", "FLICK", "DRAG", "LINE"]

var meta: Dictionary = {}
var notes: Array[Dictionary] = []
var line_events: Array[Dictionary] = []
var effects: Array[Dictionary] = []

static func from_dict(data: Dictionary) -> EndChart:
	var chart := EndChart.new()
	var meta_v: Variant = data.get("meta", {})
	chart.meta = meta_v if meta_v is Dictionary else {}
	var notes_v: Variant = data.get("notes", [])
	if notes_v is Array:
		for n in notes_v:
			if n is Dictionary:
				chart.notes.append(n)
	var lines_v: Variant = data.get("line_events", [])
	if lines_v is Array:
		for e in lines_v:
			if e is Dictionary:
				chart.line_events.append(e)
	var fx_v: Variant = data.get("effects", [])
	if fx_v is Array:
		for e in fx_v:
			if e is Dictionary:
				chart.effects.append(e)
	# PERF: the chart builder always writes notes/line_events in time order.
	# A lambda sort_custom on tens of thousands of Dictionaries costs ~430ms;
	# verify sortedness in one cheap O(n) pass and skip the sort entirely when
	# already ordered (the common case, including all shipped charts).
	if not _is_time_sorted(chart.notes):
		chart.notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	if not _is_time_sorted(chart.line_events):
		chart.line_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	return chart

static func _is_time_sorted(arr: Array[Dictionary]) -> bool:
	var prev := -INF
	for e in arr:
		var t := float(e.get("t", 0.0))
		if t < prev:
			return false
		prev = t
	return true

func duration_ms() -> float:
	# PERF: notes are time-sorted by from_dict, so the tail of the last note
	# is the song end. Avoid a full O(n) sweep on huge charts.
	if notes.is_empty():
		return 2500.0
	var last_n: Dictionary = notes[notes.size() - 1]
	return float(last_n.get("t", 0.0)) + float(last_n.get("d", 0.0)) + 2500.0

func note_count() -> int:
	return notes.size()
