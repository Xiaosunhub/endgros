class_name SongSelectScreen
extends Control
## Song select, two levels:
##   1. CHAPTERS  - horizontal chapter cards (CHAPTER 1-3 + FREE PLAY);
##      clicking a card enters it through a short loading interstitial.
##   2. LIST      - the classic song list filtered to the chosen chapter,
##      with audio preview when a song is selected.

const UiFxScene := preload("res://game/ui/UiFx.gd")
const ScanShader := preload("res://game/ui/scanlines.gdshader")
const UiKit := preload("res://game/ui/UiKit.gd")

## Modes
const MODE_CHAPTERS := 0
const MODE_LIST := 1

const CHAPTER_COLORS: Array[Color] = [
	Color(0.2, 0.8, 1.0),    # ch1 cyan
	Color(0.72, 0.5, 1.0),   # ch2 violet
	Color(1.0, 0.75, 0.35),  # ch3 sunrise gold
	Color(0.95, 0.45, 0.6),  # ch4 neon rose
	Color(0.45, 0.95, 0.6),  # ch5 green
	Color(0.35, 0.65, 1.0),  # ch6 blue
	Color(1.0, 0.55, 0.35),  # ch7 orange
	Color(0.6, 0.95, 0.95),  # ch8 ice
	Color(0.85, 0.5, 1.0),   # ch9 orchid
	Color(1.0, 0.9, 0.5),    # ch10 pale gold
	Color(1.0, 0.62, 0.84),  # free play pink
]

const CHAPTER_LOAD_MIN_MS := 1400
const PREVIEW_OFFSET_S := 30.0
const PREVIEW_DB := -7.0

## Chapter strip layout. Shared by _show_chapters() and _layout_cards().
const SEL_W := 260.0
const SEL_H := 440.0
const BAR_W := 120.0
const BAR_H := 330.0
const GAP := 14.0

## Break a short chapter title into one-glyph-per-line text for slim bars.
func _vertical_title(text: String) -> String:
	var lines: Array[String] = []
	for c in text:
		if c == " " or c == "·":
			lines.append("·")
		else:
			lines.append(c)
	return "\n".join(lines)

## Parallelogram chapter card, "flat" style: top/bottom edges horizontal,
## left/right edges slanted like /_____/ . Drawn background + drop shadow
## + border + accent strip in _draw().
class SkewCard extends Control:
	var accent := Color.WHITE
	var unlocked := true
	var skew_px := 24.0  # top edge shifted right vs bottom edge
	var hovered := false

	func _points() -> PackedVector2Array:
		var w := size.x
		var h := size.y
		var s := skew_px
		return PackedVector2Array([
			Vector2(s, 0), Vector2(w, 0), Vector2(w - s, h), Vector2(0, h)])

	func _draw() -> void:
		var pts := _points()
		var s := skew_px
		# Drop shadow (offset polygon behind).
		var shadow := PackedVector2Array()
		for p in pts:
			shadow.append(p + Vector2(5, 7))
		draw_colored_polygon(shadow, Color(0, 0, 0, 0.38))
		# Body.
		var bg := Color(0.035, 0.065, 0.15, 0.87) if unlocked \
				else Color(0.05, 0.06, 0.1, 0.72)
		if hovered:
			bg = bg.lightened(0.07)
		draw_colored_polygon(pts, bg)
		# Accent strip along the flat top edge.
		var sh := 9.0
		var strip := PackedVector2Array([
			Vector2(s, 0), Vector2(size.x, 0),
			Vector2(size.x, sh), Vector2(s, sh)])
		var a := 0.9 if unlocked else 0.3
		if hovered:
			a = 1.0
		draw_colored_polygon(strip, Color(accent.r, accent.g, accent.b, a))
		# Border.
		var closed := pts.duplicate()
		closed.append(pts[0])
		draw_polyline(closed, Color(accent.r, accent.g, accent.b,
				(0.55 if unlocked else 0.25) if not hovered else 0.9), 2.0, true)

	func _gui_input(ev: InputEvent) -> void:
		# Hit-test against the slanted parallelogram, not the bounding box.
		if ev is InputEventMouse:
			var p: Vector2 = ev.position
			var s := skew_px
			var h := size.y
			var left: float = s * (1.0 - p.y / h)
			var right: float = size.x - s * p.y / h
			hovered = p.y >= 0.0 and p.y <= h and p.x >= left and p.x <= right
			queue_redraw()

var mode := MODE_CHAPTERS
var chapter_idx := -1  # -1 = free play, >=0 = chapter index (list mode)

var item_list: ItemList
var diff_box: VBoxContainer
var title_label: Label
var artist_label: Label
var cover_rect: TextureRect
var list_root: Control
var chapter_root: Control
var cards_holder: Control
var chapter_scroll: HScrollBar
var scroll_margin := 40.0
var _chapter_cards: Array[Dictionary] = []
var _sel_card := 0

## Bilibili ad target: 末影EnderLord_ personal space (uid 2012293555).
const BILIBILI_UP_URL := "https://space.bilibili.com/2012293555"
var list_head_label: Label
var songs: Array[Dictionary] = []
var selected := -1
## Parallel to item_list rows: {"kind": "song", "song": Dictionary}
var rows: Array[Dictionary] = []

# --- preview playback ---
var _preview: AudioStreamPlayer = null
var _preview_sid := ""
var _preview_from := 0.0
var _preview_tween: Tween

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_chrome()
	_show_chapters()
	UiKit.fade_in(self, 0.3)

func _exit_tree() -> void:
	_stop_preview()

## Shared backdrop / cover / scanlines / heading, built once.
func _build_chrome() -> void:
	cover_rect = TextureRect.new()
	cover_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cover_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	cover_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_rect.modulate = Color(1, 1, 1, 0.14)
	add_child(cover_rect)

	var fx: Node2D = UiFxScene.new()
	add_child(fx)

	var head := UiKit.title_label(I18n.t("SONG  SELECT"), 56, Color(0.7, 0.95, 1.0))
	head.position = Vector2(90, 36)
	add_child(head)

	var bar := ColorRect.new()
	bar.position = Vector2(92, 112)
	bar.size = Vector2(240, 4)
	bar.color = Color(1.0, 0.45, 0.75, 0.9)
	add_child(bar)

	_add_scanlines()

func _add_scanlines() -> void:
	var cr := ColorRect.new()
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = ScanShader
	cr.material = mat
	add_child(cr)

# ============================================================
# MODE 1: horizontal chapter cards
# ============================================================

func _show_chapters() -> void:
	mode = MODE_CHAPTERS
	chapter_idx = -2
	_stop_preview()
	cover_rect.texture = null
	if chapter_root != null:
		chapter_root.queue_free()
	if list_root != null:
		list_root.queue_free()
	list_root = null
	chapter_root = Control.new()
	chapter_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	chapter_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(chapter_root)

	var vp := get_viewport_rect().size
	var cards: Array[Dictionary] = []
	for i in range(GameConfig.CHAPTERS.size()):
		cards.append({"kind": "chapter", "idx": i})
	cards.append({"kind": "free"})

	# One horizontal row: the SELECTED chapter is a big card, all others are
	# slim vertical parallelogram bars. Click a bar to select it; click the
	# big card again to enter the chapter.
	var n_cards := cards.size()

	var clip := Control.new()
	clip.position = Vector2.ZERO
	clip.size = vp
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chapter_root.add_child(clip)
	cards_holder = Control.new()
	cards_holder.position = Vector2(0, 0)
	cards_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(cards_holder)

	chapter_scroll = HScrollBar.new()
	chapter_scroll.position = Vector2(40.0, 588.0)
	chapter_scroll.size = Vector2(vp.x - 80.0, 14.0)
	chapter_scroll.min_value = 0.0
	chapter_scroll.page = vp.x
	chapter_scroll.value_changed.connect(func(v: float) -> void:
		if cards_holder != null:
			cards_holder.position.x = scroll_margin - v)
	chapter_root.add_child(chapter_scroll)

	var by_id := {}
	for s in SongLibrary.all_songs():
		by_id[String(s.get("id", ""))] = s

	_chapter_cards.clear()
	for k in range(n_cards):
		var card := cards[k]
		var ci := int(card.get("idx", -1))
		var is_free: bool = String(card.get("kind", "")) == "free"
		var col := CHAPTER_COLORS[10] if is_free else CHAPTER_COLORS[ci]
		var unlocked := true
		var hint := ""
		var is_empty := false
		if is_free:
			for sid in by_id.keys():
				if GameConfig.chapter_index_for_song(String(sid)) < 0:
					is_empty = false
					break
		else:
			unlocked = GameConfig.is_chapter_unlocked(ci)
			hint = "" if unlocked else GameConfig.chapter_unlock_hint(ci)
			is_empty = (GameConfig.CHAPTERS[ci].get("songs", []) as Array).is_empty()

		var panel := SkewCard.new()
		panel.accent = col
		panel.unlocked = unlocked
		panel.skew_px = 18.0
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		cards_holder.add_child(panel)

		# Big index (on the selected card).
		var big := UiKit.title_label(I18n.t("FREE") if is_free else "%02d" % (ci + 1),
				46, Color(col.r, col.g, col.b, 0.95 if unlocked else 0.35))
		big.position = Vector2(24, 28)
		panel.add_child(big)

		# Chapter name.
		var name_text := I18n.t("FREE PLAY") if is_free \
				else I18n.t(String(GameConfig.CHAPTERS[ci].get("name", "CHAPTER")))
		var name_l := Label.new()
		name_l.text = name_text
		name_l.position = Vector2(24, 142)
		name_l.size = Vector2(SEL_W - 48, 104)
		name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_l.add_theme_font_size_override("font_size", 20)
		name_l.add_theme_color_override("font_color",
				Color(0.92, 0.96, 1.0) if unlocked else Color(0.6, 0.64, 0.72))
		panel.add_child(name_l)

		# Status line.
		var status := Label.new()
		status.position = Vector2(24, 274)
		status.size = Vector2(SEL_W - 48, 140)
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.add_theme_font_size_override("font_size", 14)
		if is_empty and unlocked:
			status.text = I18n.t("◇  COMING SOON")
			status.add_theme_color_override("font_color", Color(0.55, 0.62, 0.72))
		elif unlocked:
			status.text = I18n.t("▶  TAP AGAIN TO ENTER")
			status.add_theme_color_override("font_color", col)
		else:
			status.text = I18n.t("🔒  LOCKED  —  %s") % hint
			status.add_theme_color_override("font_color", Color(0.62, 0.66, 0.75))
		panel.add_child(status)

		# Slim bar: chapter number on top + vertical chapter subtitle below.
		var bar_l := Label.new()
		bar_l.text = "FREE" if is_free else "%02d" % (ci + 1)
		bar_l.position = Vector2(0, 10)
		bar_l.size = Vector2(BAR_W, 44)
		bar_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bar_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bar_l.add_theme_font_size_override("font_size", 28)
		bar_l.add_theme_color_override("font_color",
				col if unlocked else Color(0.5, 0.55, 0.65))
		bar_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(bar_l)

		var parts := name_text.split("·")
		var short_title: String = I18n.t("FREE") if is_free else \
				String(parts[parts.size() - 1]).strip_edges()
		var bar_name := Label.new()
		bar_name.text = _vertical_title(short_title)
		bar_name.position = Vector2(0, 56)
		bar_name.size = Vector2(BAR_W, BAR_H - 64)
		bar_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bar_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bar_name.add_theme_font_size_override("font_size", 16)
		bar_name.add_theme_color_override("font_color",
				Color(0.84, 0.9, 1.0, 0.95) if unlocked else Color(0.5, 0.55, 0.65, 0.7))
		bar_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(bar_name)

		var target_idx := ci  # -1 for free play
		var enterable := unlocked and not (is_empty and not is_free)
		var ck := k  # capture by value for the lambda
		panel.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed \
					and ev.button_index == MOUSE_BUTTON_LEFT:
				if ck == _sel_card:
					if enterable:
						_enter_chapter(target_idx)
					else:
						_nudge_locked(panel, status, hint)
				else:
					_select_card(ck))

		_chapter_cards.append({
			"panel": panel, "big": big, "name": name_l, "status": status,
			"bar": bar_l, "bar_name": bar_name, "idx": ci, "hint": hint,
			"enterable": enterable})

	# Default selection: first chapter.
	_sel_card = 0
	_layout_cards(false)

	# Back to title.
	var bottom_y := vp.y - 100.0
	var back := UiKit.menu_button(I18n.t("◀   BACK"), func() -> void: get_parent().show_title())
	back.position = Vector2(90.0, bottom_y)
	back.size = Vector2(220.0, 56.0)
	chapter_root.add_child(back)

	var refresh := UiKit.menu_button(I18n.t("↻   REFRESH"), func() -> void:
		SongLibrary.rescan())
	refresh.position = Vector2(330.0, bottom_y)
	refresh.size = Vector2(220.0, 56.0)
	chapter_root.add_child(refresh)

	# Bottom-right ad banner: click opens 末影EnderLord_'s Bilibili space.
	var ad := SkewCard.new()
	var ad_w := 520.0
	var ad_h := 54.0
	ad.position = Vector2(vp.x - ad_w - 70.0, vp.y - 101.0)
	ad.size = Vector2(ad_w, ad_h)
	ad.accent = Color(1.0, 0.44, 0.6)  # bilibili pink
	ad.skew_px = 16.0
	ad.tooltip_text = "打开 Bilibili · 末影EnderLord_ 的主页"
	ad.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ad.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed \
				and ev.button_index == MOUSE_BUTTON_LEFT:
			OS.shell_open(BILIBILI_UP_URL))
	chapter_root.add_child(ad)

	var ad_l := Label.new()
	ad_l.text = "▶ Bilibili · 末影EnderLord_ 出版"
	ad_l.set_anchors_preset(Control.PRESET_FULL_RECT)
	ad_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ad_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ad_l.add_theme_font_size_override("font_size", 19)
	ad_l.add_theme_color_override("font_color", Color(0.98, 0.92, 0.96))
	ad_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ad.add_child(ad_l)

## Lay out the horizontal chapter strip: one enlarged selected card, all
## other chapters as slim vertical bars. Keeps the selected card in view.
func _layout_cards(animate: bool) -> void:
	if cards_holder == null or chapter_scroll == null:
		return
	var vp_y := get_viewport_rect().size.y
	var base_y: float = (vp_y - SEL_H) * 0.5 + 24.0
	var x := scroll_margin
	var sel_x := 0.0
	for k in range(_chapter_cards.size()):
		var d: Dictionary = _chapter_cards[k]
		var panel: Control = d["panel"]
		var sel: bool = k == _sel_card
		var target_pos := Vector2(x, base_y if sel \
				else base_y + (SEL_H - BAR_H) * 0.5)
		var target_size := Vector2(SEL_W, SEL_H) if sel else Vector2(BAR_W, BAR_H)
		if sel:
			sel_x = x
		if animate:
			var tw := create_tween()
			tw.tween_property(panel, "position", target_pos, 0.24) \
					.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
			tw.parallel().tween_property(panel, "size", target_size, 0.24) \
					.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		else:
			panel.position = target_pos
			panel.size = target_size
		var big: Control = d["big"]
		var name_l: Control = d["name"]
		var status: Control = d["status"]
		var bar_l: Control = d["bar"]
		var bar_name: Control = d.get("bar_name", null)
		big.visible = sel
		name_l.visible = sel
		status.visible = sel
		bar_l.visible = not sel
		if bar_name != null:
			bar_name.visible = not sel
		panel.queue_redraw()
		x += target_size.x + GAP

	var content_w := x + scroll_margin
	var vp_x := get_viewport_rect().size.x
	chapter_scroll.max_value = maxf(content_w, vp_x)
	chapter_scroll.visible = content_w > vp_x + 2.0
	var want := clampf(sel_x + SEL_W * 0.5 - vp_x * 0.5, 0.0,
			maxf(0.0, content_w - vp_x))
	if animate:
		create_tween().tween_property(chapter_scroll, "value", want, 0.24)
	else:
		chapter_scroll.value = want
	cards_holder.position.x = scroll_margin - chapter_scroll.value

func _select_card(k: int) -> void:
	if k < 0 or k >= _chapter_cards.size() or k == _sel_card:
		return
	_sel_card = k
	_layout_cards(true)

func _unhandled_input(event: InputEvent) -> void:
	# Wheel scrolls the chapter row horizontally.
	if mode != MODE_CHAPTERS or chapter_scroll == null:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			chapter_scroll.value = maxf(chapter_scroll.value - 120.0, 0.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			chapter_scroll.value = minf(chapter_scroll.value + 120.0,
					chapter_scroll.max_value)

func _nudge_locked(panel: Control, status: Label, hint: String) -> void:
	# Shake the card and flash the unlock hint.
	var tw := create_tween()
	var px := panel.position.x
	for amp in [10.0, -8.0, 5.0, -2.0, 0.0]:
		tw.tween_property(panel, "position:x", px + amp, 0.05)
	status.text = I18n.t("🔒  LOCKED\n%s") % hint
	status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.6))
	var tw2 := create_tween()
	tw2.tween_interval(0.9)
	tw2.tween_callback(func() -> void:
		status.add_theme_color_override("font_color", Color(0.62, 0.66, 0.75)))

# ============================================================
# Chapter loading interstitial
# ============================================================

func _enter_chapter(idx: int) -> void:
	_stop_preview()
	var load_root := Control.new()
	load_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(load_root)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.08, 0.94)
	load_root.add_child(dim)

	var col := CHAPTER_COLORS[3] if idx < 0 else CHAPTER_COLORS[idx]
	var name_text := I18n.t("FREE PLAY") if idx < 0 \
			else I18n.t(String(GameConfig.CHAPTERS[idx].get("name", "CHAPTER")))

	var head := UiKit.title_label(name_text, 54, col)
	head.position = Vector2(0, get_viewport_rect().size.y * 0.38)
	head.size = Vector2(get_viewport_rect().size.x, 70)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	load_root.add_child(head)

	var sub := Label.new()
	sub.text = I18n.t("LOADING  CHAPTER…")
	sub.position = Vector2(0, get_viewport_rect().size.y * 0.38 + 84.0)
	sub.size = Vector2(get_viewport_rect().size.x, 34)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(0.6, 0.72, 0.92))
	load_root.add_child(sub)

	# Animated judgment line, same language as the song loading screen.
	var lr := LineRenderer.new()
	lr.z_index = 20
	load_root.add_child(lr)
	var vp := get_viewport_rect().size
	var tr := LineTrack.new([
		{"t": 0.0, "x": vp.x * 0.5, "y": vp.y * 0.62, "rot": -0.3, "alpha": 0.0},
		{"t": 500.0, "x": vp.x * 0.5, "y": vp.y * 0.62, "rot": -0.3, "alpha": 0.8},
		{"t": 1900.0, "x": vp.x * 0.5, "y": vp.y * 0.58, "rot": 0.3, "alpha": 0.8},
		{"t": 2400.0, "x": vp.x * 0.5, "y": vp.y * 0.62, "rot": -0.3, "alpha": 0.0},
	], 0, true)
	lr.setup([tr], null)
	load_root.set_meta("t0", Time.get_ticks_msec())
	load_root.set_meta("el", 0.0)

	# Drive the line + enforce the minimum dwell, then swap to the list.
	var timer := Timer.new()
	timer.wait_time = 0.03
	timer.autostart = true
	load_root.add_child(timer)
	timer.timeout.connect(func() -> void:
		# NOTE: locals are captured by value in lambdas — keep the elapsed
		# counter in the node's meta so it survives across ticks.
		var e := float(load_root.get_meta("el", 0.0)) + timer.wait_time
		load_root.set_meta("el", e)
		lr.set_time(fmod(e * 1000.0, 2400.0))
		if Time.get_ticks_msec() - int(load_root.get_meta("t0")) >= CHAPTER_LOAD_MIN_MS:
			timer.stop()
			load_root.queue_free()
			_show_list(idx))

func _show_list(idx: int) -> void:
	mode = MODE_LIST
	chapter_idx = idx
	if chapter_root != null:
		chapter_root.queue_free()
		chapter_root = null
	if list_root != null:
		list_root.queue_free()
	list_root = Control.new()
	list_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	list_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(list_root)

	var chap_name := I18n.t("FREE PLAY") if idx < 0 \
			else I18n.t(String(GameConfig.CHAPTERS[idx].get("name", "CHAPTER")))
	list_head_label = UiKit.title_label(chap_name, 34,
			CHAPTER_COLORS[3] if idx < 0 else CHAPTER_COLORS[idx])
	list_head_label.position = Vector2(770, 92)
	list_head_label.size = Vector2(760, 44)
	list_root.add_child(list_head_label)

	item_list = ItemList.new()
	item_list.position = Vector2(90, 150)
	item_list.size = Vector2(620, 600)
	item_list.add_theme_font_size_override("font_size", 26)
	item_list.add_theme_constant_override("v_separation", 10)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.9, 0.95, 1.0, 0.04)
	sb.border_width_left = 4
	sb.border_color = Color(0.04, 0.74, 0.97, 0.6)
	sb.content_margin_left = 14.0
	item_list.add_theme_stylebox_override("panel", sb)
	var sb_sel := StyleBoxFlat.new()
	sb_sel.bg_color = Color(0.04, 0.74, 0.97, 0.22)
	sb_sel.border_width_left = 6
	sb_sel.border_color = Color(0.04, 0.74, 0.97)
	sb_sel.content_margin_left = 12.0
	item_list.add_theme_stylebox_override("selected", sb_sel)
	item_list.add_theme_stylebox_override("selected_focus", sb_sel)
	var sb_hov := StyleBoxFlat.new()
	sb_hov.bg_color = Color(1.0, 1.0, 1.0, 0.08)
	item_list.add_theme_stylebox_override("hovered", sb_hov)
	item_list.add_theme_color_override("font_color", Color(0.8, 0.88, 1.0))
	item_list.add_theme_color_override("font_selected_color", Color.WHITE)
	item_list.add_theme_color_override("font_hovered_color", Color.WHITE)
	item_list.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	item_list.item_selected.connect(_on_item_selected)
	list_root.add_child(item_list)

	title_label = UiKit.title_label("", 56, Color(0.92, 0.97, 1.0))
	title_label.position = Vector2(770, 150)
	title_label.size = Vector2(760, 80)
	title_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	list_root.add_child(title_label)

	artist_label = UiKit.title_label("", 26, Color(1.0, 0.45, 0.75), false)
	artist_label.position = Vector2(772, 232)
	artist_label.size = Vector2(760, 40)
	list_root.add_child(artist_label)

	var diff_head := UiKit.title_label(I18n.t("DIFFICULTY"), 22, Color(0.55, 0.7, 0.9), false)
	diff_head.position = Vector2(772, 300)
	list_root.add_child(diff_head)

	diff_box = VBoxContainer.new()
	diff_box.position = Vector2(760, 340)
	diff_box.size = Vector2(800, 440)
	diff_box.add_theme_constant_override("separation", 18)
	list_root.add_child(diff_box)

	# On wider aspect ratios the extra width goes to the right of the design
	# frame; keep the detail panel glued to the right edge.
	var dx := maxf(0.0, get_viewport_rect().size.x - 1600.0)
	for c in [title_label, artist_label, diff_head, diff_box, list_head_label]:
		c.position.x += dx

	var bottom_y := get_viewport_rect().size.y - 100.0
	var back := UiKit.menu_button(I18n.t("◀   CHAPTERS"), func() -> void: _show_chapters())
	back.position = Vector2(90.0, bottom_y)
	back.size = Vector2(220.0, 56.0)
	list_root.add_child(back)

	var refresh := UiKit.menu_button(I18n.t("↻   REFRESH"), func() -> void: SongLibrary.rescan())
	refresh.position = Vector2(330.0, bottom_y)
	refresh.size = Vector2(220.0, 56.0)
	list_root.add_child(refresh)

	if not SongLibrary.packs_changed.is_connected(_on_packs_changed):
		SongLibrary.packs_changed.connect(_on_packs_changed)
	refresh_list()

func _on_packs_changed() -> void:
	if mode == MODE_LIST:
		refresh_list()

func refresh_list() -> void:
	songs = SongLibrary.all_songs()
	item_list.clear()
	rows.clear()

	# Only the songs belonging to the current chapter / free play.
	var listed: Array[Dictionary] = []
	if chapter_idx < 0:
		for s in songs:
			var sid := String(s.get("id", ""))
			# Clear-reward songs (e.g. Level! after Beethoven) never appear in
			# FREE PLAY — they belong to their chapter and stay hidden there.
			if GameConfig.chapter_index_for_song(sid) < 0 and GameConfig.is_song_visible(sid):
				listed.append(s)
	else:
		var ids: Array = GameConfig.CHAPTERS[chapter_idx].get("songs", [])
		for s in songs:
			var sid := String(s.get("id", ""))
			# Hidden clear-reward songs only show once their gate is cleared.
			if sid in ids and GameConfig.is_song_visible(sid):
				listed.append(s)

	for s in listed:
		_add_song_row(s)

	# select the first playable row
	for r in range(rows.size()):
		if String(rows[r].get("kind", "")) == "song":
			item_list.select(r)
			_on_item_selected(r)
			return
	title_label.text = I18n.t("NO PACKS")
	artist_label.text = ""
	var hint := Label.new()
	hint.text = I18n.t("No packs found.\nUse SONG LIBRARY on the title screen.")
	hint.add_theme_font_size_override("font_size", 26)
	hint.add_theme_color_override("font_color", Color(0.6, 0.7, 0.9))
	diff_box.add_child(hint)

func _add_song_row(s: Dictionary) -> void:
	var label := "%s      %s" % [String(s.get("title", "?")), String(s.get("artist", "?"))]
	item_list.add_item(label)
	rows.append({"kind": "song", "song": s})

func _on_item_selected(index: int) -> void:
	selected = index
	if index < 0 or index >= rows.size():
		return
	var row: Dictionary = rows[index]
	if String(row.get("kind", "")) != "song":
		return
	var s: Dictionary = row["song"]
	var song_id := String(s.get("id", ""))
	title_label.text = String(s.get("title", "?"))
	artist_label.text = String(s.get("artist", "?"))
	cover_rect.texture = null
	var full := ChartLoader.load_pack(String(s.get("path", "")))
	if bool(full.get("ok", false)):
		var art_slots: Dictionary = full.get("art", {})
		if (art_slots as Dictionary).has("cover"):
			var tex := ChartLoader.load_texture(String((art_slots as Dictionary).get("cover", "")))
			if tex != null:
				cover_rect.texture = tex
		_start_preview(song_id, full)
	_clear_box(diff_box)
	var diffs: Array = s.get("difficulties", [])
	if diffs.is_empty():
		var hint := Label.new()
		hint.text = I18n.t("No difficulties in this pack.")
		hint.add_theme_font_size_override("font_size", 24)
		diff_box.add_child(hint)
		return
	for d in diffs:
		if not d is Dictionary:
			continue
		var name := String(d.get("name", "IN"))
		var lv: Variant = d.get("level", "?")
		var level: String
		if typeof(lv) == TYPE_FLOAT or typeof(lv) == TYPE_INT:
			level = "%d" % int(lv) if float(lv) == floorf(float(lv)) else str(lv)
		else:
			level = str(lv)
		var capture := name
		if GameConfig.is_diff_unlocked(song_id, name):
			var best := GameConfig.get_best_rank(song_id, name)
			var best_score := GameConfig.get_best_score(song_id, name)
			var b := UiKit.diff_button(name, level, func() -> void:
				_stop_preview()
				get_parent().start_game(s, capture), 720.0,
				false, "", best, best_score)
			diff_box.add_child(b)
		else:
			var lb := UiKit.diff_button(name, level, func() -> void: pass, 720.0,
					true, GameConfig.unlock_hint_for(name))
			diff_box.add_child(lb)

	# Cascading card entrance.
	var idx := 0
	for c in diff_box.get_children():
		if c is Control:
			var ctrl := c as Control
			ctrl.pivot_offset = ctrl.size * 0.5
			ctrl.scale = Vector2(0.90, 0.90)
			var tw := create_tween()
			tw.tween_interval(0.045 * float(idx))
			tw.tween_property(ctrl, "scale", Vector2.ONE, 0.32) \
					.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
			idx += 1
	title_label.modulate.a = 0.0
	artist_label.modulate.a = 0.0
	var tw2 := create_tween()
	tw2.tween_property(title_label, "modulate:a", 1.0, 0.3)
	tw2.parallel().tween_property(artist_label, "modulate:a", 1.0, 0.4)

func _clear_box(box: Node) -> void:
	for c in box.get_children():
		c.queue_free()

# ============================================================
# Audio preview
# ============================================================

func _start_preview(song_id: String, full: Dictionary) -> void:
	if _preview_sid == song_id:
		return
	_stop_preview()
	var stream := ChartLoader.load_audio(String(full.get("audio_path", "")))
	if stream == null:
		return
	_ensure_preview()
	_preview_sid = song_id
	var length := maxf(stream.get_length(), 1.0)
	# Start a quarter in (or at 30s for long songs), loop the section.
	_preview_from = clampf(minf(PREVIEW_OFFSET_S, length * 0.25), 0.0, length * 0.6)
	_preview.stream = stream
	_preview.volume_db = -40.0
	_preview.play(_preview_from)
	if _preview_tween != null and _preview_tween.is_valid():
		_preview_tween.kill()
	_preview_tween = create_tween()
	_preview_tween.tween_property(_preview, "volume_db", PREVIEW_DB, 0.5)

func _stop_preview() -> void:
	_preview_sid = ""
	if _preview == null:
		return
	if _preview_tween != null and _preview_tween.is_valid():
		_preview_tween.kill()
	if _preview.playing:
		_preview_tween = create_tween()
		_preview_tween.tween_property(_preview, "volume_db", -50.0, 0.25)
		_preview_tween.tween_callback(_preview.stop)

func _ensure_preview() -> void:
	if _preview == null:
		_preview = AudioStreamPlayer.new()
		add_child(_preview)
		_preview.finished.connect(func() -> void:
			# loop the preview section while the song stays selected
			if _preview_sid != "" and _preview.stream != null:
				_preview.play(_preview_from))
