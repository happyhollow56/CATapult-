extends Node2D
## Clouds retain editable starting positions in the background scene.
func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	for i in range(get_child_count()):
		var cloud := get_child(i) as Node2D
		cloud.position.x += delta * (3.0 + i)
		if cloud.position.x > 1400.0:
			cloud.position.x -= 1500.0
