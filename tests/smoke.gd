extends SceneTree
## Run from project folder after importing assets:
## godot --headless --path . --script res://tests/smoke.gd
## The separate test save never replaces the regular player save.
const MainScene = preload("res://scenes/main.tscn")
var game
var failures: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ",message)
	else:
		push_error("FAIL: " + message)
		failures += 1

func _run() -> void:
	game = MainScene.instantiate()
	game.save_path = "user://catapult_smoke_test.json"
	if FileAccess.file_exists(game.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(game.save_path))
	root.add_child(game)
	await process_frame
	game._toggle_mute()
	_check(game.screen == "title", "title loads")
	_check(game.cats.size() == 2, "both cat animation sets loaded")
	game._new_game()
	_check(game.screen == "story", "new game opens intro")
	game._advance_story()
	game._advance_story()
	game._advance_story()
	_check(game.screen == "hub", "intro leads to hub")
	_check(is_instance_valid(game.hub) and game.hub.has_node("Vendors/Workshop/House") and game.hub.has_node("HUD/Normal/Level1"), "editable hub and HUD are the live scene")
	var workshop := game.hub.get_node("Vendors/Workshop") as Node2D
	workshop.position.x += 50.0
	game.player_pos = game.hub_npcs[0].global_position
	await physics_frame
	await physics_frame
	_check(game.nearest_npc == 0, "moving a vendor also moves its interaction position")
	game._start_level(1)
	_check(game.screen == "hub", "level 2 locked before level 1")
	game._start_level(0)
	_check(game.screen == "level" and game.enemies_left == 2 and game.attempts == 4, "level 1 layout and HUD counters")
	_check(game.world.has_node("Wood1/CollisionShape2D") and game.world.has_node("Raccoon1") and game.world.has_node("HUD/Restart"), "level loads authored rigid bodies and HUD")
	_check(game.anchor_position == (game.world.get_node("Catapult") as Node2D).global_position, "aim origin follows authored catapult")
	await physics_frame
	game.pull = Vector2(134,-46)
	game._launch()
	_check(game.shot_active and game.attempts == 3, "launch consumes one attempt")
	# Let the actual projectile fly; verify force, mass and a real contact.
	for i in range(90):
		await physics_frame
	_check(game.enemies_left < 2, "real trajectory reaches a target in level 1")
	# Exercise state transitions independently of player aiming accuracy.
	for mob in game.mobs.duplicate():
		if is_instance_valid(mob): game._clear_mob(mob)
	for i in range(5): await physics_frame
	_check(game.screen == "result" and game.completed == 1 and game.cans == 7, "level 1 success and reward")
	game._enter_hub()
	game._buy_tension()
	game._buy_heavy()
	_check(game.tension == 1 and game.heavy_equipped and game.cans == 0, "both vendors purchase and equip")
	game._start_level(1)
	_check(game.enemies_left == 3 and game.attempts == 5, "level 2 layout and unlocked progression")
	game.shot_active = true
	for mob in game.mobs.duplicate():
		if is_instance_valid(mob): game._clear_mob(mob)
	for i in range(5): await physics_frame
	_check(game.screen == "story" and game.story_kind == "success" and game.completed == 2, "success ending")
	game._finish_story()
	game._start_level(0)
	game.attempts = 0
	game._finish_shot()
	await process_frame
	await process_frame
	_check(game.screen == "story" and game.story_kind == "failure", "failure ending")
	game._finish_story()
	game.cans = 0
	game.completed = 0
	game._load_save()
	_check(game.cans == 9 and game.completed == 2 and game.heavy_equipped and game.tension == 1, "save and reload progression")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.save_path))
	print("Smoke test finished with ", failures, " failure(s).")
	quit(0 if failures == 0 else 1)
