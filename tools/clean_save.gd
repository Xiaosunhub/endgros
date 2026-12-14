extends Node
func _ready() -> void:
	GameConfig.settings.erase("best_neon_overdrive_EZ")
	GameConfig.settings.erase("best_neon_overdrive_EZ_score")
	GameConfig.save_settings()
	print("cleaned fake v3 test result")
	get_tree().quit()
