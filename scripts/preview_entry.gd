extends Node2D
## F6 runs an isolated preview of this scene. F5 runs the full campaign normally.
## When instanced by main.gd, this script does nothing.
@export_enum("title", "hub", "level_1", "level_2", "intro", "success", "failure", "result") var preview_screen: String = "hub"

func _ready() -> void:
	if get_parent() == get_tree().root:
		call_deferred("_run_preview")

func _run_preview() -> void:
	var tree := get_tree()
	if tree.current_scene != self: return
	var mode: String = preview_screen
	# Dynamic load avoids a cyclic preload: main itself instances these scenes.
	var packed := load("res://scenes/main.tscn") as PackedScene
	var game = packed.instantiate()
	game.save_path = "user://catapult_editor_preview.json"
	# Remove the standalone scene before spawning its controlled counterpart.
	tree.current_scene = null
	tree.root.remove_child(self)
	tree.root.add_child(game)
	tree.current_scene = game
	match mode:
		"hub": game._enter_hub()
		"level_1": game._start_level(0)
		"level_2":
			game.completed = maxi(game.completed, 1)
			game._start_level(1)
		"intro", "success", "failure": game._cutscene(mode)
		"result":
			game.result_reward = 7
			game._change_screen("result")
	queue_free()
