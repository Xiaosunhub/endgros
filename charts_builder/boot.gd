extends Node

## Standalone entry point for the Endergros Charts Builder.
## Boots straight into the chart editor; BACK exits the app.

const EditorScreen := preload("res://game/screens/ChartEditorScreen.gd")

func _ready() -> void:
	DisplayServer.window_set_title("Endergros_charts_build")
	var editor: Control = EditorScreen.new()
	editor.set_anchors_preset(Control.PRESET_FULL_RECT)
	editor.back_requested.connect(func() -> void: get_tree().quit())
	add_child(editor)
