class_name UiKit
extends RefCounted
## Shared styling helpers for menu screens.

const DIFF_COLORS := {
	"EZ": Color(0.38, 0.9, 0.32),
	"HD": Color(0.21, 0.77, 0.95),
	"IN": Color(1.0, 0.25, 0.37),
	"IM": Color(0.78, 0.38, 1.0),
	"AT": Color(1.0, 0.78, 0.22),
}

const C_CYAN := Color(0.04, 0.74, 0.97)
const C_PINK := Color(1.0, 0.45, 0.75)


static func diff_color(name: String) -> Color:
	return DIFF_COLORS.get(name.to_upper(), Color.WHITE)


static func _tween_shrink(b: Button) -> void:
	b.pivot_offset = b.size * 0.5

static func menu_button(text: String, cb: Callable, font_size := 30) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", Color(0.85, 0.93, 1.0))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", C_CYAN)
	b.add_theme_color_override("font_focus_color", Color.WHITE)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.9, 0.95, 1.0, 0.03)
	sb.border_width_left = 5
	sb.border_color = Color(C_CYAN.r, C_CYAN.g, C_CYAN.b, 0.75)
	sb.content_margin_left = 26.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	sb.shadow_color = Color(C_CYAN.r, C_CYAN.g, C_CYAN.b, 0.18)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2.ZERO

	var sbh := sb.duplicate()
	sbh.bg_color = Color(C_CYAN.r, C_CYAN.g, C_CYAN.b, 0.14)
	sbh.border_width_left = 12
	sbh.shadow_size = 16

	var sbp := sb.duplicate()
	sbp.bg_color = Color(C_PINK.r, C_PINK.g, C_PINK.b, 0.2)
	sbp.border_color = C_PINK

	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbp)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	b.mouse_entered.connect(func() -> void:
		_tween_shrink(b)
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2(1.04, 1.04), 0.09))
	b.mouse_exited.connect(func() -> void:
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE, 0.12))
	b.pressed.connect(cb)
	return b


static func diff_button(diff_name: String, level: String, cb: Callable, width: float, locked := false, hint := "", best_rank := "", best_score := -1) -> Button:
	var col := diff_color(diff_name)
	var b := Button.new()
	if locked:
		b.text = "🔒  %s      Lv.%s      %s" % [diff_name, level, hint]
	else:
		b.text = "%s      Lv.%s" % [diff_name, level]
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 34 if not locked else 26)
	b.add_theme_color_override("font_color", Color.WHITE if not locked else Color(0.62, 0.66, 0.78))
	b.add_theme_color_override("font_hover_color", Color.WHITE if not locked else Color(0.62, 0.66, 0.78))
	b.custom_minimum_size = Vector2(width, 88)
	# Personal best badge (v3.0): rank + 7-digit score, right-aligned inside
	# the button. A separate Label keeps the left difficulty text untouched.
	if not locked and best_rank != "":
		var badge := Label.new()
		badge.text = "%s   %07d" % [best_rank, maxi(best_score, 0)]
		badge.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
		badge.offset_left = -280.0
		badge.offset_right = -30.0
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.add_theme_font_size_override("font_size", 25)
		badge.add_theme_color_override("font_color", Color(
			0.55 + col.r * 0.45, 0.75 + col.g * 0.25, 0.95, 0.95))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(badge)

	var skew := Vector2(-0.28, 0.0)
	var sb := StyleBoxFlat.new()
	if locked:
		sb.bg_color = Color(0.5, 0.55, 0.7, 0.10)
		sb.border_color = Color(0.55, 0.6, 0.75, 0.5)
		sb.shadow_size = 0
	else:
		sb.bg_color = Color(col.r, col.g, col.b, 0.26 if diff_name.to_upper() == "IM" else 0.20)
		sb.border_color = col
		sb.shadow_color = Color(col.r, col.g, col.b, 0.25)
		sb.shadow_size = 10
	sb.border_width_left = 6
	sb.skew = skew
	sb.content_margin_left = 34.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0

	var sbh := sb.duplicate()
	sbh.bg_color = Color(col.r, col.g, col.b, 0.42)
	sbh.shadow_size = 20
	sbh.shadow_color = Color(col.r, col.g, col.b, 0.55)

	var sbp := sb.duplicate()
	sbp.bg_color = Color(col.r, col.g, col.b, 0.65)

	if locked:
		b.disabled = true
		b.add_theme_stylebox_override("disabled", sb)
		b.add_theme_color_override("font_disabled_color", Color(0.62, 0.66, 0.78))
		return b

	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbp)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	b.mouse_entered.connect(func() -> void:
		_tween_shrink(b)
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2(1.05, 1.05), 0.09))
	b.mouse_exited.connect(func() -> void:
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE, 0.12))
	b.pressed.connect(cb)

	if diff_name.to_upper() == "IM":
		# pulsing menace (subtle, keeps the violet readable)
		var tw := b.create_tween().set_loops()
		tw.tween_property(b, "modulate", Color(1.12, 0.98, 1.18), 0.7)
		tw.tween_property(b, "modulate", Color.WHITE, 0.7)
	return b


static func title_label(text: String, size: int, color: Color, glow := true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if glow:
		l.add_theme_color_override("font_shadow_color", Color(color.r, color.g, color.b, 0.55))
		l.add_theme_constant_override("shadow_offset_x", 0)
		l.add_theme_constant_override("shadow_offset_y", 0)
		l.add_theme_constant_override("shadow_outline_size", int(size * 0.28))
	return l


static func fade_in(node: CanvasItem, dur := 0.35) -> void:
	node.modulate = Color(1, 1, 1, 0)
	var tw := node.create_tween()
	tw.tween_property(node, "modulate", Color.WHITE, dur)
