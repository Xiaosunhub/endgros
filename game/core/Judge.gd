class_name EndJudge
extends RefCounted
## Timing windows follow Phigros: Perfect +/-80ms, Good +/-80..180ms,
## Bad +/-180..220ms (Tap only — Hold has no Bad; Drag/Flick only Perfect).
## Good contributes 65% accuracy, Bad 0%.

enum Grade { PERFECT, GOOD, BAD, MISS }

const GRADE_NAMES := ["PERFECT", "GOOD", "BAD", "MISS"]
const WEIGHTS := [1.0, 0.65, 0.0, 0.0]

var windows: Dictionary = {
	"perfect": 80.0,
	"good": 180.0,
	"bad": 220.0,
	"miss": 220.0,
}

var counts: Array[int] = [0, 0, 0, 0]
var combo: int = 0
var max_combo: int = 0
var total_notes: int = 0
var judged: int = 0
var accuracy_sum: float = 0.0
## Phigros result screen: how many hits landed early / late (delta sign).
var early_count: int = 0
var late_count: int = 0

func _init(note_count: int = 0, strictness: float = 1.0) -> void:
	total_notes = maxi(note_count, 1)
	strictness = clampf(strictness, 0.5, 2.0)
	for k in windows.keys():
		windows[k] = float(windows[k]) / strictness

func grade_for(delta_ms: float) -> int:
	var d := absf(delta_ms)
	if d <= float(windows["perfect"]):
		return Grade.PERFECT
	if d <= float(windows["good"]):
		return Grade.GOOD
	if d <= float(windows["bad"]):
		return Grade.BAD
	return Grade.MISS

func register(grade: int, delta_ms: float = 0.0) -> void:
	counts[grade] += 1
	judged += 1
	accuracy_sum += WEIGHTS[grade]
	# Phigros: EARLY = hit before the note time (delta negative), LATE = after.
	# Only actual hits (not MISS) contribute to the early/late tally.
	if grade != Grade.MISS and absf(delta_ms) > 0.001:
		if delta_ms < 0.0:
			early_count += 1
		else:
			late_count += 1
	if grade == Grade.MISS or grade == Grade.BAD:
		combo = 0
	else:
		combo += 1
		max_combo = maxi(max_combo, combo)

func accuracy() -> float:
	return clampf(accuracy_sum / float(total_notes), 0.0, 1.0)

func score() -> int:
	# Phigros-style scoring: 90% accuracy + 10% max-combo ratio.
	var combo_ratio := clampf(float(max_combo) / float(total_notes), 0.0, 1.0)
	return int(round(900000.0 * accuracy() + 100000.0 * combo_ratio))

func rank() -> String:
	var acc := accuracy()
	if acc >= 0.999995:
		return "φ"
	if judged >= total_notes and combo == total_notes:
		return "V"
	if acc >= 0.96:
		return "V"
	if acc >= 0.92:
		return "S"
	if acc >= 0.88:
		return "A"
	if acc >= 0.82:
		return "B"
	if acc >= 0.70:
		return "C"
	return "F"

func summary() -> Dictionary:
	return {
		"score": score(),
		"accuracy": accuracy(),
		"rank": rank(),
		"max_combo": max_combo,
		"perfect": counts[Grade.PERFECT],
		"good": counts[Grade.GOOD],
		"bad": counts[Grade.BAD],
		"miss": counts[Grade.MISS],
		"early": early_count,
		"late": late_count,
		"total": total_notes,
	}
