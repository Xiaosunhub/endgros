extends Node
func _ready() -> void:
	GameConfig.set_value("judge_offset_ms", 0.0)
	print("offset reset to 0")
	get_tree().quit()
