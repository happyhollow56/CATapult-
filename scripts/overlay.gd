extends Node2D
var game
func _draw() -> void:
	if is_instance_valid(game):
		game.paint_hud(self)
