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
## v4.0.1 CHORD (simultaneous hits) style stats. They are tracked separately
## from the Phigros judgment so accuracy / rank / 1,000,000-max stay intact.
var chord_hits: int = 0          # total notes that landed inside a chord
var chord_groups: int = 0        # number of distinct chord moments (>=2 notes)
var max_chord: int = 0           # biggest simultaneous group
var chord_chain: int = 0         # consecutive chord groups without a miss
var max_chord_chain: int = 0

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

## Undo a judgment registered earlier. Needed when a HOLD head is judged on
## press but the hold is later broken: without this the note would count BOTH
## a Perfect and a Miss, inflating accuracy (v4.0.1 bug fix).
func retract(grade: int, delta_ms: float = 0.0) -> void:
	if grade < 0 or grade >= counts.size() or counts[grade] <= 0:
		return
	counts[grade] -= 1
	judged = maxi(0, judged - 1)
	accuracy_sum = maxf(0.0, accuracy_sum - WEIGHTS[grade])
	if grade != Grade.MISS and absf(delta_ms) > 0.001:
		if delta_ms < 0.0:
			early_count = maxi(0, early_count - 1)
		else:
			late_count = maxi(0, late_count - 1)
	# v4.1.1: a retracted hit was part of the combo streak. Drop it so a
	# broken HOLD cannot leave an inflated combo behind before its MISS.
	if grade == Grade.PERFECT or grade == Grade.GOOD:
		combo = maxi(0, combo - 1)

func break_chord_chain() -> void:
	chord_chain = 0

func register_chord(group_size: int) -> void:
	if group_size < 2:
		return
	# Called once per hit in the bucket. The 2-note threshold is where the
	# first note is back-counted, so N notes yield exactly N chord hits.
	chord_hits += 2 if group_size == 2 else 1
	if group_size == 2:
		chord_groups += 1
		chord_chain += 1
		max_chord_chain = maxi(max_chord_chain, chord_chain)
	max_chord = maxi(max_chord, group_size)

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
		"chord_hits": chord_hits,
		"chord_groups": chord_groups,
		"max_chord": max_chord,
		"max_chord_chain": max_chord_chain,
		"total": total_notes,
	}
