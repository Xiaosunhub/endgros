class_name ResultScreen
extends Control
## Result screen: giant rank letter on the left (glow + ribbon), a glassy
## data card on the right with proportional judgment bars, buttons bottom.

signal retry_requested
signal select_requested

const UiFxScene := preload("res://game/ui/UiFx.gd")
const ScanShader := preload("res://game/ui/scanlines.gdshader")
const UiKit := preload("res://game/ui/UiKit.gd")

func setup(summary: Dictionary, pack: Dictionary, diff: String) -> void:
	_result = summary
	_pack = pack
	_diff = diff
	if is_inside_tree():
		_build()

var _result: Dictionary = {}
var _pack: Dictionary = {}
var _diff: String = ""
var _score_label: Label
var _target_score := 0.0
var _display_score := 0.0
var _bar_fills: Array[ColorRect] = []
var _rank_label: Label
var _rank_glow: Label
var _rank_col := Color(0.65, 0.95, 1.0)

func _ready() -> void:
	_build()

func _process(delta: float) -> void:
	if _score_label != null:
		_display_score = lerpf(_display_score, _target_score, clampf(delta * 7.0, 0.0, 1.0))
		_score_label.text = "%07d" % int(round(_display_score))
	# Judgment bars grow to their target proportion.
	for b in _bar_fills:
		var want: float = b.get_meta("want")
		b.size.x = lerpf(b.size.x, want, clampf(delta * 3.2, 0.0, 1.0))
	# Rank letter breathing glow.
	if _rank_glow != null:
		var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 700.0)
		_rank_glow.modulate.a = 0.18 + 0.14 * k

func _build() -> void:
	for c in get_children():
		c.queue_free()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var vp := get_viewport_rect().size

	# Animated menu backdrop, dimmed so the result text stays legible.
	var fx: Node2D = UiFxScene.new()
	fx.modulate = Color(0.75, 0.8, 1.0, 0.85)
	add_child(fx)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.08, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var rank_name := String(_result.get("rank", "D"))
	_rank_col = Color(0.65, 0.72, 0.88)
	match rank_name:
		"φ", "V": _rank_col = Color(0.55, 0.96, 1.0)
		"S": _rank_col = Color(1.0, 0.82, 0.35)
		"A", "B": _rank_col = Color(1.0, 0.52, 0.78)
		_: _rank_col = Color(0.65, 0.72, 0.88)

	# ---- Left half: song header + giant rank with fake glow ----
	var head := UiKit.title_label(String(_pack.get("title", "Unknown")), 40,
			Color(1.0, 0.78, 0.9))
	head.position = Vector2(90, 60)
	head.size = Vector2(560, 52)
	add_child(head)
	var sub := Label.new()
	sub.text = "%s      %.4f%%" % [_diff, float(_result.get("accuracy", 0.0)) * 100.0]
	sub.position = Vector2(90, 116)
	sub.size = Vector2(560, 36)
	sub.add_theme_font_size_override("font_size", 24)
	sub.add_theme_color_override("font_color", Color(0.6, 0.72, 0.92))
	add_child(sub)

	# Glow layers (larger, fainter copies of the letter behind it).
	_rank_glow = UiKit.title_label(rank_name, 340, _rank_col)
	_rank_glow.position = Vector2(70, 260)
	_rank_glow.modulate.a = 0.25
	add_child(_rank_glow)
	_rank_label = UiKit.title_label(rank_name, 300, _rank_col)
	_rank_label.position = Vector2(92, 292)
	_rank_label.pivot_offset = _rank_label.size * 0.5
	_rank_label.modulate.a = 0.0
	_rank_label.scale = Vector2(1.8, 1.8)
	add_child(_rank_label)
	var rank_tw := create_tween()
	rank_tw.tween_interval(0.06)
	rank_tw.tween_property(_rank_label, "modulate:a", 1.0, 0.30)
	rank_tw.parallel().tween_property(_rank_label, "scale", Vector2.ONE, 0.55) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	# NEW BEST ribbon under the rank letter.
	var ribbon: Control = null
	if bool(_result.get("new_best", false)):
		var prev: int = int(_result.get("prev_best", 0))
		var gain: int = int(_result.get("score", 0)) - prev
		ribbon = _ribbon(I18n.t("NEW BEST") + ("   +%d" % gain if prev > 0 else ""),
				Color(1.0, 0.85, 0.35))
		ribbon.position = Vector2(120, 660)
		ribbon.rotation_degrees = -6.0
		ribbon.modulate.a = 0.0
		add_child(ribbon)
		var rb_tw := create_tween()
		rb_tw.tween_interval(0.55)
		rb_tw.tween_property(ribbon, "modulate:a", 1.0, 0.35)

	# ---- Right: glassy data card with proportional judgment bars ----
	var card := Panel.new()
	card.position = Vector2(660, 120)
	card.size = Vector2(860, 600)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.065, 0.15, 0.82)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.35, 0.65, 1.0, 0.35)
	sb.set_corner_radius_all(20)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 16
	card.add_theme_stylebox_override("panel", sb)
	card.position.y += 16.0
	card.modulate.a = 0.0
	add_child(card)
	var card_tw := create_tween()
	card_tw.tween_interval(0.10)
	card_tw.tween_property(card, "modulate:a", 1.0, 0.30)
	card_tw.parallel().tween_property(card, "position:y", 120.0, 0.36) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)

	var rows: Array[Control] = []

	# SCORE: caption + huge rolling number.
	rows.append(_card_row(card, I18n.t("SCORE"), Vector2(48, 40), 20, Color(0.55, 0.66, 0.85)))
	_target_score = float(_result.get("score", 0))
	_display_score = 0.0
	_score_label = _card_row(card, "0000000", Vector2(48, 66), 72, Color(1, 1, 1))
	rows.append(_score_label)

	# ACCURACY right column.
	rows.append(_card_row(card, I18n.t("ACCURACY"), Vector2(560, 40), 20, Color(0.55, 0.66, 0.85)))
	rows.append(_card_row(card, "%.4f%%" % (float(_result.get("accuracy", 0.0)) * 100.0),
			Vector2(560, 66), 46, Color(0.65, 0.93, 1.0)))

	# Divider.
	var div := ColorRect.new()
	div.position = Vector2(48, 168)
	div.size = Vector2(764, 2)
	div.color = Color(0.35, 0.65, 1.0, 0.25)
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(div)
	rows.append(div)

	# Judgment rows: colored caption, right count, proportional bar.
	var total: int = maxi(int(_result.get("total", 1)), 1)
	var judge_specs := [
		["PERFECT", int(_result.get("perfect", 0)), Color(1.0, 0.84, 0.25)],
		["GOOD", int(_result.get("good", 0)), Color(0.45, 0.78, 1.0)],
		["BAD", int(_result.get("bad", 0)), Color(0.85, 0.30, 0.32)],
		["MISS", int(_result.get("miss", 0)), Color(0.62, 0.68, 0.80)],
	]
	var jy := 196.0
	for spec in judge_specs:
		var cnt: int = spec[1]
		rows.append(_card_row(card, str(spec[0]), Vector2(48, jy), 24, spec[2]))
		rows.append(_card_row(card, str(cnt), Vector2(680, jy - 2), 28,
				Color(0.92, 0.96, 1.0)))
		var track := ColorRect.new()
		track.position = Vector2(48, jy + 38)
		track.size = Vector2(764, 8)
		track.color = Color(1, 1, 1, 0.07)
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(track)
		var fill := ColorRect.new()
		fill.position = Vector2(48, jy + 38)
		fill.size = Vector2(0, 8)
		fill.color = Color(spec[2].r, spec[2].g, spec[2].b, 0.85)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fill.set_meta("want", 764.0 * float(cnt) / float(total))
		card.add_child(fill)
		_bar_fills.append(fill)
		jy += 80.0

	# MAX COMBO + FULL COMBO / ALL PERFECT badge.
	var mc: int = int(_result.get("max_combo", 0))
	rows.append(_card_row(card, I18n.t("MAX COMBO"), Vector2(48, jy + 4), 22,
			Color(0.55, 0.66, 0.85)))
	rows.append(_card_row(card, "%d / %d" % [mc, total], Vector2(220, jy - 2), 30,
			Color(0.9, 0.95, 1.0)))
	var fc := ""
	if mc >= total and int(_result.get("miss", 0)) == 0 and int(_result.get("bad", 0)) == 0:
		fc = "ALL PERFECT" if int(_result.get("good", 0)) == 0 else "FULL COMBO"
	if fc != "":
		rows.append(_badge(card, fc, Vector2(560, jy), _rank_col))

	# EARLY / LATE footer.
	rows.append(_card_row(card, I18n.t("EARLY  %d        LATE  %d") % [
		int(_result.get("early", 0)), int(_result.get("late", 0))],
		Vector2(48, jy + 48), 20, Color(0.68, 0.78, 0.95)))

	# v4.0.1 CHORD style stats (kept separate from the Phigros judgment).
	var cg := int(_result.get("chord_groups", 0))
	var mc2 := int(_result.get("max_chord", 0))
	var mcc := int(_result.get("max_chord_chain", 0))
	if cg > 0:
		rows.append(_card_row(card, I18n.t("CHORD  %d groups   MAX x%d   CHAIN %d") % [cg, mc2, mcc],
				Vector2(48, jy + 84), 20, Color(1.0, 0.86, 0.48)))

	# Stagger slide-in for card contents.
	for i in range(rows.size()):
		var l: Control = rows[i]
		var target_x := l.position.x
		l.position.x = target_x - 44.0
		l.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_interval(0.16 + 0.06 * float(i))
		tw.tween_property(l, "modulate:a", 1.0, 0.30)
		tw.parallel().tween_property(l, "position:x", target_x, 0.34) \
				.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)

	# ---- Bottom buttons, centered ----
	var retry := UiKit.menu_button(I18n.t("↻   RETRY"), func() -> void: retry_requested.emit(), 26)
	retry.position = Vector2(vp.x * 0.5 - 300.0, vp.y - 112.0)
	retry.size = Vector2(280.0, 62.0)
	add_child(retry)

	var select := UiKit.menu_button(I18n.t("◀   SONG SELECT"), func() -> void: select_requested.emit(), 26)
	select.position = Vector2(vp.x * 0.5 + 20.0, vp.y - 112.0)
	select.size = Vector2(320.0, 62.0)
	add_child(select)

	var cr := ColorRect.new()
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = ScanShader
	cr.material = mat
	add_child(cr)

## Label row inside the result card (positions are card-relative).
func _card_row(parent: Control, text: String, pos: Vector2, size: int, color: Color) -> Label:
	var l := UiKit.title_label(text, size, color, size >= 30)
	l.position = pos
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

## Rounded outline chip (FULL COMBO / ALL PERFECT).
func _badge(parent: Control, text: String, pos: Vector2, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", col)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r, col.g, col.b, 0.14)
	sb.set_border_width_all(2)
	sb.border_color = Color(col.r, col.g, col.b, 0.75)
	sb.set_corner_radius_all(18)
	sb.content_margin_left = 20.0
	sb.content_margin_right = 20.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	l.add_theme_stylebox_override("normal", sb)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

## Tilted ribbon label (NEW BEST) under the rank letter.
func _ribbon(text: String, col: Color) -> Control:
	var wrap := Panel.new()
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 26)
	l.add_theme_color_override("font_color", Color(0.08, 0.07, 0.02))
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 26.0
	sb.content_margin_right = 26.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	wrap.add_theme_stylebox_override("panel", sb)
	wrap.add_child(l)
	l.position = Vector2(30, 8)
	wrap.size = Vector2(l.get_minimum_size().x + 90.0, 48.0)
	wrap.pivot_offset = wrap.size * 0.5
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return wrap
