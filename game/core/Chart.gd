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
	chart.notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	chart.line_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	return chart

func duration_ms() -> float:
	var last := 0.0
	for n in notes:
		last = maxf(last, float(n.get("t", 0.0)) + float(n.get("d", 0.0)))
	return last + 2500.0

func note_count() -> int:
	return notes.size()
