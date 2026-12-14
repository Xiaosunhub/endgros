extends Node2D
## Screen router. Screens are plain Control scripts so no .tscn per screen is needed.

var current: Control = null

func _ready() -> void:
	randomize()
	show_title()

func swap_screen(next: Control) -> void:
	# Quick fade-out of the outgoing screen, then swap and fade-in the new
	# one — cheap (modulate only) but makes navigation feel finished.
	if current != null and is_instance_valid(current):
		var old := current
		var tw := create_tween()
		tw.tween_property(old, "modulate:a", 0.0, 0.10)
		tw.tween_callback(old.queue_free)
	current = next
	add_child(next)
	# Screens are Controls parented to a Node2D: anchors alone won't size them
	# (a 0x0 rect blocks GUI hit-testing for every child button). Size them
	# explicitly to the logical viewport. Stretch mode "canvas_items" keeps
	# this rect constant on resize, so a one-time set is safe.
	next.position = Vector2.ZERO
	next.size = get_viewport_rect().size
	next.modulate.a = 0.0
	var tin := create_tween()
	tin.tween_property(next, "modulate:a", 1.0, 0.22)

func show_title() -> void:
	swap_screen(TitleScreen.new())

func show_select() -> void:
	swap_screen(SongSelectScreen.new())

func show_tutorial() -> void:
	var screen := TutorialScreen.new()
	screen.finished.connect(show_title)
	swap_screen(screen)

func show_settings() -> void:
	var screen := SettingsScreen.new()
	screen.finished.connect(show_title)
	screen.calibrate_requested.connect(show_calibration)
	swap_screen(screen)

func show_calibration() -> void:
	var screen := CalibrationScreen.new()
	screen.finished.connect(show_settings)
	swap_screen(screen)

func show_editor() -> void:
	var screen := ChartEditorScreen.new()
	screen.back_requested.connect(show_title)
	swap_screen(screen)

func start_game(pack: Dictionary, diff: String) -> void:
	# Loading interstitial first: it performs the pack load, shows tips in
	# the bottom-left corner, then hands the loaded pack to gameplay.
	var loading := LoadingScreen.new()
	loading.setup(pack, diff)
	loading.load_failed.connect(show_select)
	swap_screen(loading)
	loading.ready_to_play.connect(func(res: Dictionary) -> void:
		var gp := GameplayScreen.new()
		gp.setup(pack, diff, res)
		gp.finished.connect(_on_game_finished)
		swap_screen(gp))

func _on_game_finished(summary: Dictionary, pack: Dictionary, diff: String) -> void:
	# Persist best result; this drives the IN/Im unlock gating.
	var song_id := String(pack.get("id", ""))
	var prev_best: int = GameConfig.get_best_score(song_id, diff)
	var this_score: int = int(summary.get("score", 0))
	summary["new_best"] = prev_best < 0 or this_score > prev_best
	summary["prev_best"] = maxi(prev_best, 0)
	GameConfig.record_result(song_id, diff,
			String(summary.get("rank", "F")), this_score)
	show_result(summary, pack, diff)

func show_result(summary: Dictionary, pack: Dictionary, diff: String) -> void:
	var screen := ResultScreen.new()
	screen.setup(summary, pack, diff)
	screen.retry_requested.connect(func() -> void: start_game(pack, diff))
	screen.select_requested.connect(show_select)
	swap_screen(screen)
