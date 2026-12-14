extends Node2D
## Game state, input, economy and screen flow. Actual level pieces are RigidBody2D nodes.
const Piece = preload("res://scripts/piece.gd")
const Levels = preload("res://scripts/levels.gd")
const Overlay = preload("res://scripts/overlay.gd")
const SAVE_PATH = "user://catapult_save.json"
const HUB_SCENE = preload("res://scenes/kitty_hq.tscn")
const TITLE_SCENE = preload("res://scenes/title.tscn")
const RESULT_SCENE = preload("res://scenes/result.tscn")
const CUTSCENE_SCENES = {
	"intro": preload("res://scenes/cutscenes/intro.tscn"),
	"success": preload("res://scenes/cutscenes/success.tscn"),
	"failure": preload("res://scenes/cutscenes/failure.tscn")
}
const LEVEL_SCENES = [preload("res://scenes/level_1.tscn"), preload("res://scenes/level_2.tscn")]
const VENDOR_PATHS = ["Vendors/Workshop/NPC", "Vendors/Garage/NPC", "Vendors/MissionControl/NPC"]
var anchor_position := Vector2(200, 494)
var floor_y: float = 610.0
const MAX_PULL = 142.0
const GRAVITY = 980.0
const BASE_MASS = 1.3
const INK = Color("223442")
const CREAM = Color("fff2d7")
const GOLD = Color("f8c66d")
const MUTED = Color("b6cbd1")
const GREEN = Color("62c6a4")
const RED = Color("f2a08c")
const WHITE = Color("fffaf0")
const NPCS = [
	["Ralph", "TENSION WORKSHOP", "orange"],
	["Tony", "FAT CAT GARAGE", "grey"],
	["Pacho", "MISSION CONTROL", "orange"]
]
const STORIES = {
	"intro": [
		["THE LAST VILLAGE", "The Raccoon Syndicate has seized the milk supply.\nKittyHQ is the last free village, and its pantry is running low."],
		["A VERY UNUSUAL PLAN", "Captain Paws has a catapult, a collection of helmets,\nand two brave volunteer cats. It is time to take back the milk!"],
		["WELCOME TO KITTYHQ", "Visit the vendors, collect canned food, and clear two outposts.\nEvery successful mission brings the village one step closer to safety."]
	],
	"success": [
		["THE FORTRESS FALLS", "The raccoons retreat. The stolen milk is free,\nand the delivery wagons are already heading home."],
		["THE MILK IS OURS!", "KittyHQ celebrates its heroes with a village-wide feast.\nThe resistance has won. Every cat has a place at the table."]
	],
	"failure": [
		["MISSION FAILED", "The raccoons secure the remaining milk stores.\nTheir plan threatens every village still standing."],
		["A SECOND CHANCE", "Captain Paws calls the team back to KittyHQ.\nRegroup, improve your equipment, and try the mission again."]
	]
}
var save_path: String = SAVE_PATH
var screen: String = "title"
var story_kind: String = "intro"
var story_page: int = 0
var story_age: float = 0.0
var clock: float = 0.0
var cans: int = 0
var tension: int = 0
var heavy_unlocked: bool = false
var heavy_equipped: bool = false
var completed: int = 0
var intro_seen: bool = false
var selected_level: int = 0
var has_save: bool = false
var mute: bool = false
var player_pos := Vector2(630, 570)
var player_moving: bool = false
var face_left: bool = false
var active_npc: int = -1
var nearest_npc: int = -1
var notice: String = ""
var notice_time: float = 0.0
var cats: Dictionary = {}
var effects: Dictionary = {}
var music: AudioStreamPlayer
var ui: Control
var overlay
var world: Node2D
var hub: Node2D
var hub_player: Node2D
var hub_cat: AnimatedSprite2D
var hub_npcs: Array[Node2D] = []
var hub_hud: Node2D
var level_hud: Node2D
var presentation: Node2D
var projectile: RigidBody2D
var mobs: Array = []
var blocks: Array = []
var enemies_total: int = 0
var enemies_left: int = 0
var attempts: int = 0
var shots: int = 0
var dragging: bool = false
var pull := Vector2.ZERO
var shot_age: float = 0.0
var settle_age: float = 0.0
var shot_active: bool = false
var finish_pending: bool = false
var impact_cooldown: float = 0.0
var particles: Array = []
var rng := RandomNumberGenerator.new()
var result_reward: int = 0
var font: Font = ThemeDB.fallback_font

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rng.seed = 4242
	cats["orange"] = preload("res://assets/animations/orange.tres")
	cats["grey"] = preload("res://assets/animations/grey.tres")
	for sound in ["launch", "impact", "clear", "buy", "win", "lose", "click"]:
		effects[sound] = load("res://assets/audio/%s.wav" % sound)
	music = AudioStreamPlayer.new()
	music.volume_db = -14
	add_child(music)
	music.finished.connect(_loop_music)
	overlay = Overlay.new()
	overlay.game = self
	overlay.z_index = 8
	add_child(overlay)
	var canvas := CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)
	ui = Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_load_save()
	_change_screen("title")

func _loop_music() -> void:
	if not mute and music.stream != null:
		music.play()

func _music_for_scene() -> void:
	var path: String = "res://assets/audio/level.wav" if screen == "level" else "res://assets/audio/hub.wav"
	var stream: AudioStream = load(path)
	if music.stream != stream:
		music.stream = stream
	if not mute and not music.playing:
		music.play()
	if mute:
		music.stop()

func _sound(name: String, pos: Vector2 = Vector2(-1,-1)) -> void:
	if mute or not effects.has(name):
		return
	if pos.x >= 0:
		var s := AudioStreamPlayer2D.new()
		s.stream = effects[name]
		s.position = pos
		s.max_distance = 1600.0
		s.attenuation = 1.1
		s.volume_db = -4.0
		add_child(s)
		s.finished.connect(s.queue_free)
		s.play()
	else:
		var s := AudioStreamPlayer.new()
		s.stream = effects[name]
		s.volume_db = -5.0
		add_child(s)
		s.finished.connect(s.queue_free)
		s.play()

func _load_save() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		return
	var value = JSON.parse_string(f.get_as_text())
	if not (value is Dictionary) or int(value.get("version", 0)) != 1:
		return
	cans = clampi(int(value.get("cans",0)), 0, 99999)
	tension = clampi(int(value.get("tension",0)),0,2)
	completed = clampi(int(value.get("completed",0)),0,2)
	heavy_unlocked = bool(value.get("heavy_unlocked",false))
	heavy_equipped = heavy_unlocked and bool(value.get("heavy_equipped",false))
	intro_seen = bool(value.get("intro_seen",false))
	has_save = true

func _save_game(show_notice: bool = false) -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		_toast("Could not save. Check the user data folder.")
		return
	f.store_string(JSON.stringify({"version":1,"cans":cans,"tension":tension,"completed":completed,"heavy_unlocked":heavy_unlocked,"heavy_equipped":heavy_equipped,"intro_seen":intro_seen},"\t"))
	f.close()
	has_save = true
	if show_notice:
		_toast("Progress saved locally.")

func _new_game() -> void:
	cans = 0
	tension = 0
	completed = 0
	heavy_unlocked = false
	heavy_equipped = false
	intro_seen = false
	selected_level = 0
	_save_game()
	_cutscene("intro")

func _continue_game() -> void:
	if not intro_seen:
		_cutscene("intro")
	else:
		_enter_hub()

func _cutscene(kind: String) -> void:
	story_kind = kind
	story_page = 0
	story_age = 0.0
	_change_screen("story")
	if kind == "success":
		_sound("win")
	elif kind == "failure":
		_sound("lose")

func _advance_story() -> void:
	if screen != "story":
		return
	story_page += 1
	story_age = 0.0
	if story_page >= _story_page_count():
		_finish_story()
	else:
		_sound("click")
		_rebuild_buttons()

func _finish_story() -> void:
	if story_kind == "intro":
		intro_seen = true
		_save_game()
	_enter_hub()

func _enter_hub() -> void:
	active_npc = -1
	nearest_npc = -1
	player_moving = false
	selected_level = mini(completed,1)
	_save_game()
	_change_screen("hub")

func _change_screen(next: String) -> void:
	if next != "hub" and is_instance_valid(hub):
		hub.hide()
		hub.queue_free()
		hub = null
		hub_player = null
		hub_cat = null
		hub_hud = null
		hub_npcs.clear()
	if next == "hub" and not is_instance_valid(hub):
		_load_hub_scene()
	if next != "level":
		_clear_world()
	screen = next
	_load_presentation()
	notice = ""
	notice_time = 0.0
	_rebuild_buttons()
	_music_for_scene()
	queue_redraw()

func _load_presentation() -> void:
	if is_instance_valid(presentation):
		presentation.hide()
		presentation.queue_free()
		presentation = null
	var packed: PackedScene
	match screen:
		"title", "confirm": packed = TITLE_SCENE
		"story": packed = CUTSCENE_SCENES[story_kind]
		"result": packed = RESULT_SCENE
	if packed == null: return
	presentation = packed.instantiate() as Node2D
	add_child(presentation)
	match screen:
		"title", "confirm":
			_wire_button(presentation, "Sound", _toggle_mute)
			_wire_button(presentation, "Buttons/Continue", _continue_game)
			_wire_button(presentation, "Buttons/NewGame", _new_game_button)
			_wire_button(presentation, "Buttons/Quit", func(): get_tree().quit())
		"story":
			_wire_button(presentation, "Buttons/Skip", _finish_story)
			_wire_button(presentation, "Buttons/Next", _advance_story)
			_wire_button(presentation, "Buttons/Sound", _toggle_mute)
		"result":
			_wire_button(presentation, "Buttons/ReturnToHQ", _enter_hub)
			_wire_button(presentation, "Buttons/Sound", _toggle_mute)
	_refresh_presentation()

func _story_page_count() -> int:
	if screen == "story" and is_instance_valid(presentation):
		return presentation.get_node("Pages").get_child_count()
	return STORIES[story_kind].size()

func _refresh_presentation() -> void:
	if not is_instance_valid(presentation): return
	match screen:
		"title", "confirm":
			var buttons := presentation.get_node("Buttons") as Node2D
			buttons.visible = screen == "title"
			var continue_button := buttons.get_node("Continue") as Button
			continue_button.disabled = not has_save
			var sound := presentation.get_node("Sound") as Button
			sound.text = "Sound: OFF" if mute else "Sound: ON"
		"story":
			var pages := presentation.get_node("Pages") as Node2D
			for i in range(pages.get_child_count()):
				var page := pages.get_child(i) as Node2D
				page.visible = story_page == i
			var next := presentation.get_node("Buttons/Next") as Button
			next.text = "Return to KittyHQ" if story_page >= _story_page_count()-1 else "Next  >"
			var sound := presentation.get_node("Buttons/Sound") as Button
			sound.text = "Sound: OFF" if mute else "Sound: ON"
		"result":
			_set_hud_text(presentation, "Reward", "+%d canned food" % result_reward)
			var sound := presentation.get_node("Buttons/Sound") as Button
			sound.text = "Sound: OFF" if mute else "Sound: ON"

func _update_presentation_animation() -> void:
	if not is_instance_valid(presentation): return
	if screen == "title" or screen == "confirm":
		var cat := presentation.get_node("Poster/FlyingCat") as AnimatedSprite2D
		var base: Vector2 = cat.get_meta("base_position", cat.position)
		cat.set_meta("base_position", base)
		cat.position = base + Vector2(0, sin(clock*3)*8)
	elif screen == "story":
		var pages := presentation.get_node("Pages") as Node2D
		if story_page >= pages.get_child_count(): return
		var page := pages.get_child(story_page) as Node2D
		var flying := page.get_node_or_null("Art/FlyGroup") as Node2D
		if flying != null:
			var base: Vector2 = flying.get_meta("base_position", flying.position)
			flying.set_meta("base_position", base)
			flying.position = base + Vector2(clampf(story_age*90,0,500), sin(clock*2)*12)
		var confetti := page.get_node_or_null("Art/Confetti") as Node2D
		if confetti != null:
			for i in range(confetti.get_child_count()):
				var paper := confetti.get_child(i) as Node2D
				var base: Vector2 = paper.get_meta("base_position", paper.position)
				paper.set_meta("base_position", base)
				paper.position = Vector2(base.x + sin(clock+i)*20, fposmod(base.y-90+clock*62,320)+90)

func _load_hub_scene() -> void:
	# These are actual nodes from kitty_hq.tscn, not coordinates in this script.
	hub = HUB_SCENE.instantiate()
	add_child(hub)
	hub_player = hub.get_node("Player") as Node2D
	hub_cat = hub_player.get_node("Cat") as AnimatedSprite2D
	player_pos = hub_player.position
	hub_npcs.clear()
	for path in VENDOR_PATHS:
		hub_npcs.append(hub.get_node(path) as Node2D)
	hub_hud = hub.get_node("HUD") as Node2D
	_wire_button(hub_hud, "Sound", _toggle_mute)
	_wire_button(hub_hud, "Normal/Level1", func(): _start_level(0))
	_wire_button(hub_hud, "Normal/Level2", func(): _start_level(1))
	_wire_button(hub_hud, "Normal/Save", func(): _save_game(true))
	_wire_button(hub_hud, "Normal/TitleButton", func(): _change_screen("title"))
	_wire_button(hub_hud, "Normal/Talk", _interact)
	_update_hub_visuals()

func _update_hub_visuals() -> void:
	if not is_instance_valid(hub): return
	hub_player.position = player_pos
	var frames: SpriteFrames = cats["grey" if heavy_equipped else "orange"]
	var motion: String = "fly" if player_moving else "idle"
	if hub_cat.sprite_frames != frames:
		hub_cat.sprite_frames = frames
	if hub_cat.animation != motion or not hub_cat.is_playing():
		hub_cat.play(motion)
	var width: float = 111.0 if player_moving else 83.0
	var tex: Texture2D = frames.get_frame_texture(motion, 0)
	hub_cat.scale = Vector2.ONE * width / tex.get_width()
	hub_cat.flip_h = face_left if player_moving else not face_left
	for i in range(hub_npcs.size()):
		var prompt := hub_npcs[i].get_node("TalkPrompt") as Node2D
		prompt.visible = nearest_npc == i

func _clear_world() -> void:
	if is_instance_valid(world):
		world.hide()
		world.queue_free()
		world = null
	level_hud = null
	projectile = null
	mobs.clear()
	blocks.clear()
	particles.clear()
	dragging = false
	shot_active = false
	finish_pending = false

func _toast(message: String) -> void:
	notice = message
	notice_time = 3.0

func _toggle_mute() -> void:
	mute = not mute
	_music_for_scene()
	_rebuild_buttons()

func _button(text: String, rect: Rect2, callback: Callable, primary: bool = false, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.disabled = disabled
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_color_override("font_color", INK if primary else WHITE)
	b.add_theme_color_override("font_hover_color", INK if primary else WHITE)
	b.add_theme_color_override("font_pressed_color", INK if primary else WHITE)
	b.add_theme_color_override("font_disabled_color", Color("91a3a9"))
	for state in ["normal","hover","pressed","disabled","focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = GOLD if primary else Color("344b59")
		if state == "hover": style.bg_color = style.bg_color.lightened(0.15)
		if state == "pressed": style.bg_color = style.bg_color.darkened(0.13)
		if state == "disabled": style.bg_color = Color("35434c")
		if state == "focus": style.bg_color = Color(0,0,0,0)
		style.border_color = WHITE if state == "focus" else Color("182d3a")
		style.set_border_width_all(2)
		style.set_corner_radius_all(9)
		b.add_theme_stylebox_override(state,style)
	b.pressed.connect(callback)
	ui.add_child(b)
	return b

func _rebuild_buttons() -> void:
	if not is_instance_valid(ui): return
	for child in ui.get_children():
		ui.remove_child(child)
		child.queue_free()
	match screen:
		"confirm":
			_button("Start over", Rect2(404,414,220,52), _new_game, true)
			_button("Cancel", Rect2(654,414,220,52), func(): _change_screen("title"))
		"hub":
			if active_npc >= 0:
				_button("Close  [E]", Rect2(914,530,170,46), _close_npc)
				if active_npc == 0:
					_button("Upgrade  /  %d cans" % _tension_cost() if tension < 2 else "Maximum level", Rect2(193,530,290,46), _buy_tension, true, tension >= 2 or cans < _tension_cost())
				elif active_npc == 1:
					_button(("Equip orange cat" if heavy_equipped else "Equip grey cat") if heavy_unlocked else "Unlock  /  4 cans", Rect2(193,530,290,46), _buy_heavy, true, not heavy_unlocked and cans < 4)
	_update_scene_hud()
	_refresh_presentation()

func _new_game_button() -> void:
	if has_save: _confirm_new()
	else: _new_game()

func _confirm_new() -> void:
	_change_screen("confirm")

func _tension_cost() -> int:
	return 3 + tension * 2

func _buy_tension() -> void:
	if tension < 2 and cans >= _tension_cost():
		cans -= _tension_cost()
		tension += 1
		_sound("buy")
		_save_game()
		_toast("Tension upgraded! More launch impulse.")
		_rebuild_buttons()

func _buy_heavy() -> void:
	if not heavy_unlocked:
		if cans < 4: return
		cans -= 4
		heavy_unlocked = true
		heavy_equipped = true
	else:
		heavy_equipped = not heavy_equipped
	_sound("buy")
	_save_game()
	_toast("Grey cat equipped." if heavy_equipped else "Orange cat equipped.")
	_rebuild_buttons()

func _interact() -> void:
	if screen != "hub": return
	if active_npc >= 0:
		_close_npc()
	elif nearest_npc >= 0:
		active_npc = nearest_npc
		player_moving = false
		_sound("click")
		_rebuild_buttons()

func _close_npc() -> void:
	active_npc = -1
	_rebuild_buttons()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if screen == "hub" and event.keycode == KEY_E:
			_interact()
			get_viewport().set_input_as_handled()
		elif screen == "story" and event.keycode == KEY_SPACE:
			_advance_story()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE:
			if screen == "hub" and active_npc >= 0: _close_npc()
			elif screen == "level": _enter_hub()
			elif screen == "story": _finish_story()
			elif screen == "confirm": _change_screen("title")
			get_viewport().set_input_as_handled()
	if screen != "level" or shot_active or finish_pending:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mouse := get_global_mouse_position()
		if event.pressed and mouse.distance_to(anchor_position) <= 115.0 and attempts > 0:
			dragging = true
			pull = (anchor_position - mouse).limit_length(MAX_PULL)
			get_viewport().set_input_as_handled()
		elif not event.pressed and dragging:
			pull = (anchor_position - mouse).limit_length(MAX_PULL)
			dragging = false
			if pull.length() >= 15.0:
				_launch()
			else:
				pull = Vector2.ZERO
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and dragging:
		pull = (anchor_position - get_global_mouse_position()).limit_length(MAX_PULL)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and dragging:
		dragging = false
		pull = Vector2.ZERO

func _start_level(index: int) -> void:
	if index > completed: return
	_clear_world()
	selected_level = index
	var data: Dictionary = Levels.DATA[index]
	attempts = int(data.attempts)
	shots = 0
	shot_age = 0.0
	settle_age = 0.0
	pull = Vector2.ZERO
	impact_cooldown = 0.0
	world = LEVEL_SCENES[index].instantiate() as Node2D
	world.name = "PhysicsWorld"
	add_child(world)
	var launcher := world.get_node("Catapult") as Node2D
	anchor_position = to_local(launcher.global_position)
	(launcher.get_node("LoadedCatPreview") as AnimatedSprite2D).hide()
	var floor_shape := world.get_node("Floor/CollisionShape2D") as CollisionShape2D
	var rect := floor_shape.shape as RectangleShape2D
	floor_y = to_local(floor_shape.global_position).y - rect.size.y * 0.5
	for p in world.get_children():
		if p.get_script() != Piece: continue
		p.impacted.connect(_on_impact)
		if p.kind == "mob": mobs.append(p)
		else: blocks.append(p)
	enemies_total = mobs.size()
	enemies_left = enemies_total
	level_hud = world.get_node("HUD") as Node2D
	_wire_button(level_hud, "Sound", _toggle_mute)
	_wire_button(level_hud, "Restart", func(): _start_level(selected_level))
	_wire_button(level_hud, "HQ", _enter_hub)
	_set_hud_text(level_hud, "Subtitle", str(data.subtitle))
	_set_hud_text(level_hud, "Mission", str(data.name))
	_set_hud_text(level_hud, "Brief", str(data.brief))
	_change_screen("level")

func _cat_mass() -> float:
	return 2.3 if heavy_equipped else BASE_MASS

func _impulse(v: Vector2) -> Vector2:
	# J = integral(F dt); tension increases force. For a given impulse, delta-v = J/m.
	return v * 8.5 * (1.0 + 0.18*tension) * sqrt(_cat_mass()*BASE_MASS)

func _launch() -> void:
	if shot_active or attempts <= 0 or not is_instance_valid(world): return
	var p = Piece.new()
	var dimensions := Vector2(90,44) if heavy_equipped else Vector2(78,40)
	p.configure("cat", dimensions, _cat_mass(), cats["grey" if heavy_equipped else "orange"])
	p.position = anchor_position - pull * 0.40
	p.z_index = 1
	p.impacted.connect(_on_impact)
	world.add_child(p)
	p.apply_central_impulse(_impulse(pull))
	projectile = p
	attempts -= 1
	shots += 1
	shot_active = true
	shot_age = 0.0
	settle_age = 0.0
	_sound("launch",anchor_position)
	_burst(anchor_position,GOLD,8)
	pull = Vector2.ZERO

func _on_impact(piece, other) -> void:
	if screen != "level" or finish_pending or not shot_active: return
	var speed: float = maxf(piece.linear_velocity.length(), piece.recent_speed)
	if other is RigidBody2D:
		speed = maxf(speed, other.linear_velocity.length())
		if other.get_script() == Piece:
			speed = maxf(speed, other.recent_speed)
	if speed > 100.0 and impact_cooldown <= 0.0:
		impact_cooldown = 0.12
		_sound("impact",piece.position)
		_burst(piece.position,Color("efd3a2"),5)
	if piece.kind == "mob" and speed > 145.0:
		_clear_mob(piece)
	if other.get_script() == Piece and other.kind == "mob" and speed > 145.0:
		_clear_mob(other)
	if piece.kind == "wood" and other.get_script() == Piece and other.kind == "cat" and speed > 460.0:
		piece.damage += speed * other.mass
		piece.queue_redraw()
		if piece.damage > 1100.0:
			_burst(piece.position,Color("d6a064"),12)
			blocks.erase(piece)
			piece.queue_free()

func _clear_mob(mob) -> void:
	if not is_instance_valid(mob) or mob.cleared: return
	mob.cleared = true
	enemies_left = maxi(0,enemies_left-1)
	_burst(mob.position,GREEN,15)
	_sound("clear",mob.position)
	mob.queue_free()

func _burst(pos: Vector2, color: Color, count: int) -> void:
	for i in range(count):
		particles.append({"pos":pos,"vel":Vector2(rng.randf_range(-145,145),rng.randf_range(-175,-30)),"life":rng.randf_range(0.35,0.7),"color":color})

func _finish_shot() -> void:
	if is_instance_valid(projectile): projectile.queue_free()
	projectile = null
	shot_active = false
	if attempts <= 0 and enemies_left > 0:
		finish_pending = true
		call_deferred("_lose_level")

func _lose_level() -> void:
	if screen == "level":
		_cutscene("failure")

func _win_level() -> void:
	if screen != "level": return
	result_reward = int(Levels.DATA[selected_level].reward)
	cans += result_reward
	completed = maxi(completed,selected_level+1)
	_save_game()
	if selected_level == 1:
		_cutscene("success")
	else:
		_change_screen("result")
		_sound("win")

func _physics_process(delta: float) -> void:
	if screen == "hub" and active_npc < 0:
		var move := Vector2(float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))-float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))-float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
		player_moving = move.length_squared() > 0
		if absf(move.x) > 0: face_left = move.x < 0
		player_pos += move.normalized()*250.0*delta
		player_pos = player_pos.clamp(Vector2(100,348),Vector2(1180,601))
		var new_nearest: int = -1
		var distance: float = 120.0
		for i in range(hub_npcs.size()):
			var d: float = player_pos.distance_to(to_local(hub_npcs[i].global_position))
			if d < distance:
				distance = d
				new_nearest = i
		if new_nearest != nearest_npc:
			nearest_npc = new_nearest
			_rebuild_buttons()
	if screen != "level" or finish_pending: return
	impact_cooldown = maxf(0.0,impact_cooldown-delta)
	if not shot_active: return
	shot_age += delta
	var debris_moving: bool = false
	for mob in mobs:
		if not is_instance_valid(mob) or mob.cleared: continue
		if mob.position.distance_to(mob.origin) > 38.0 or mob.position.y > 690.0 or absf(mob.rotation) > 0.9:
			_clear_mob(mob)
		elif mob.linear_velocity.length() > 35.0:
			debris_moving = true
	for block in blocks:
		if is_instance_valid(block) and block.linear_velocity.length() > 40.0 and block.position.y < 750.0:
			debris_moving = true
	if enemies_left == 0:
		finish_pending = true
		call_deferred("_win_level")
		return
	var cat_done: bool = not is_instance_valid(projectile)
	if not cat_done:
		cat_done = projectile.position.x > 1400 or projectile.position.x < -150 or projectile.position.y > 800 or (shot_age > 1.3 and projectile.linear_velocity.length() < 45.0)
	if shot_age > 1.4 and cat_done and not debris_moving:
		settle_age += delta
	else:
		settle_age = 0.0
	if settle_age > 0.6 or shot_age > 8.5:
		_finish_shot()

func _process(delta: float) -> void:
	clock += delta
	if screen == "hub": _update_hub_visuals()
	_update_scene_hud()
	if screen == "story": story_age += delta
	_update_presentation_animation()
	notice_time = maxf(0.0,notice_time-delta)
	for i in range(particles.size()-1,-1,-1):
		var p: Dictionary = particles[i]
		p.life -= delta
		var velocity: Vector2 = p.vel
		var location: Vector2 = p.pos
		velocity.y += 300*delta
		p.vel = velocity
		p.pos = location + velocity*delta
		if p.life <= 0: particles.remove_at(i)
	queue_redraw()
	overlay.queue_redraw()

# -----------------------------------------------------------------------------
# Art direction: hand-drawn geometric scenery, warm storybook colors, supplied
# pixel cats. UI is drawn separately from the physics world.
func _text(c: CanvasItem, at: Vector2, text: String, size: int = 22, color: Color = WHITE) -> void:
	c.draw_string(font,at,text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _center(c: CanvasItem, at: Vector2, text: String, size: int = 22, color: Color = WHITE) -> void:
	var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	_text(c,at-Vector2(width/2,0),text,size,color)

func _lines(c: CanvasItem, at: Vector2, text: String, size: int = 22, color: Color = WHITE, leading: int = 32) -> void:
	var y := at.y
	for line in text.split("\n"):
		_text(c,Vector2(at.x,y),line,size,color)
		y += leading

func _panel(c: CanvasItem, rect: Rect2, fill: Color = INK, border: Color = Color("4b6570"), radius: int = 12) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(radius)
	c.draw_style_box(s,rect)

func _poly(c: CanvasItem, pts: Array, color: Color) -> void:
	c.draw_colored_polygon(PackedVector2Array(pts),color)

func _cat(c: CanvasItem, pos: Vector2, kind: String, motion: String, width: float, flip: bool = false, phase: float = 0.0) -> void:
	var frames: SpriteFrames = cats[kind]
	var count := frames.get_frame_count(motion)
	var idx := int((clock+phase)*frames.get_animation_speed(motion)) % count
	var tex := frames.get_frame_texture(motion,idx)
	var h: float = width*tex.get_size().y/tex.get_size().x
	var rect := Rect2(pos-Vector2(width/2,h/2),Vector2(width,h))
	if flip:
		c.draw_set_transform(pos,0,Vector2(-1,1))
		c.draw_texture_rect(tex,Rect2(-width/2,-h/2,width,h),false)
		c.draw_set_transform(Vector2.ZERO)
	else:
		c.draw_texture_rect(tex,rect,false)

func _draw() -> void:
	if cats.is_empty(): return
	if screen == "level": _draw_level()

func _draw_catapult() -> void:
	if not shot_active:
		var pos: Vector2 = anchor_position-pull*.4 if dragging else anchor_position
		draw_line(anchor_position+Vector2(-28,4),pos,Color("68443d"),5,true)
		draw_line(anchor_position+Vector2(28,4),pos,Color("68443d"),5,true)
		_cat(self,pos,"grey" if heavy_equipped else "orange","idle",75)
		if not dragging:
			draw_arc(anchor_position,48,0,TAU,40,Color(1,0.97,0.78,0.7),2,true)
			_panel(self,Rect2(anchor_position+Vector2(-107,-117),Vector2(214,39)),INK,Color("52707a"),8)
			_center(self,anchor_position+Vector2(0,-90),"Drag the cat to aim",17,CREAM)

func _draw_level() -> void:
	# Clear dot trajectory, calculated from the same launch vector and mass as physics.
	if dragging and pull.length()>=15:
		var pos: Vector2 = anchor_position-pull*.4
		var v: Vector2 = _impulse(pull)/_cat_mass()
		for i in range(1,151):
			v.y += GRAVITY/60.0
			v *= 1.0-0.04/60.0
			pos += v/60.0
			if pos.y>floor_y-20 or pos.x>1300 or pos.x<0: break
			if i%6==0:
				draw_circle(pos,5.5,INK)
				draw_circle(pos,3.5,CREAM)
		draw_line(anchor_position,anchor_position+pull*.55,INK,3,true)
	_draw_catapult()
	for p in particles:
		var color: Color = p.color
		color.a = clampf(p.life*2,0,1)
		draw_circle(p.pos,3+3*p.life,color)

func _wire_button(hud: Node2D, path: String, action: Callable) -> void:
	var button := hud.get_node(path) as Button
	button.pressed.connect(action)

func _set_hud_text(hud: Node2D, path: String, value: String) -> void:
	var label := hud.get_node(path) as Label
	if label.text != value: label.text = value

func _update_scene_hud() -> void:
	if screen == "hub" and is_instance_valid(hub_hud):
		var normal := hub_hud.get_node("Normal") as Node2D
		normal.visible = active_npc < 0
		_set_hud_text(hub_hud, "Progress", "%d / 2 missions complete" % completed)
		_set_hud_text(hub_hud, "Currency", "%d cans" % cans)
		_set_hud_text(hub_hud, "Tension", "TENSION  %d/2" % tension)
		_set_hud_text(hub_hud, "Equipped", "GREY CAT" if heavy_equipped else "ORANGE CAT")
		_set_hud_text(hub_hud, "Normal/NextMission", "Both missions complete! Replay anytime." if completed == 2 else ("Next mission: Milk Fortress" if completed == 1 else "Next mission: Meadow Outpost"))
		var talk := hub_hud.get_node("Normal/Talk") as Button
		talk.disabled = nearest_npc < 0
		var level2 := hub_hud.get_node("Normal/Level2") as Button
		level2.disabled = completed < 1
		level2.text = "Level 2" if completed >= 1 else "Level 2  / LOCK"
		var sound := hub_hud.get_node("Sound") as Button
		sound.text = "Sound: OFF" if mute else "Sound: ON"
	elif screen == "level" and is_instance_valid(level_hud):
		_set_hud_text(level_hud, "EnemyCount", "%d / %d" % [enemies_left, enemies_total])
		_set_hud_text(level_hud, "Currency", "%d cans" % cans)
		var status: String = "Pull backward and down, then release. Dots show the predicted arc."
		if dragging: status = "Release to launch  •  Pull strength: %d%%" % int(pull.length()/MAX_PULL*100)
		elif shot_active: status = "Physics in motion... waiting for the tower to settle."
		_set_hud_text(level_hud, "Status", status)
		_set_hud_text(level_hud, "Stats", "Mass %.1f  •  Tension %d/2  •  %d shot%s used" % [_cat_mass(), tension, shots, "" if shots==1 else "s"])
		var dots := level_hud.get_node("AttemptDots") as Node2D
		var maximum: int = int(Levels.DATA[selected_level].attempts)
		for i in range(dots.get_child_count()):
			var dot := dots.get_child(i) as Polygon2D
			dot.visible = i < maximum
			dot.color = GOLD if i < attempts else Color("586870")
		var fill := level_hud.get_node("PowerFill") as Node2D
		fill.scale.x = maxf(0.00001, clampf(pull.length()/MAX_PULL,0,1))
		var sound := level_hud.get_node("Sound") as Button
		sound.text = "Sound: OFF" if mute else "Sound: ON"

func paint_hud(c: CanvasItem) -> void:
	if screen == "hub":
		if active_npc >= 0: _draw_shop(c)
	elif screen=="confirm":
		c.draw_rect(Rect2(0,0,1280,720),Color(0,0,0,0.67))
		_panel(c,Rect2(350,235,580,265),INK,Color("52707a"),16)
		_center(c,Vector2(640,300),"Start a new game?",33,GOLD)
		_center(c,Vector2(640,348),"Your existing saved progress will be replaced.",21,CREAM)
	if notice_time>0 and notice!="":
		_panel(c,Rect2(350,92 if screen=="hub" else 145,580,48),Color("263d48"),GREEN,8)
		_center(c,Vector2(640,123 if screen=="hub" else 176),notice,19,CREAM)

func _can(c: CanvasItem,pos: Vector2) -> void:
	c.draw_rect(Rect2(pos-Vector2(11,13),Vector2(22,26)),Color("aab9b8"))
	c.draw_rect(Rect2(pos-Vector2(10,8),Vector2(20,17)),Color("d48a61"))
	c.draw_line(pos+Vector2(-10,-12),pos+Vector2(10,-12),CREAM,3)
	c.draw_line(pos+Vector2(-10,12),pos+Vector2(10,12),Color("61727a"),3)
	c.draw_circle(pos,4,CREAM)

func _draw_shop(c: CanvasItem) -> void:
	c.draw_rect(Rect2(0,78,1280,642),Color(0.08,0.13,0.17,0.73))
	_panel(c,Rect2(165,163,950,440),INK,Color("52707a"),18)
	var n: Array = NPCS[active_npc]
	_cat(c,Vector2(930,340),n[2],"idle",205)
	_text(c,Vector2(193,210),n[1],18,GREEN)
	_text(c,Vector2(193,268),n[0],44,GOLD)
	match active_npc:
		0:
			_lines(c,Vector2(193,320),"A stronger spring makes each launch faster.\nEach tier adds 18% of the base launch impulse.\nLevel %d of 2  •  Your balance: %d cans" % [tension,cans],22,CREAM,36)
			_text(c,Vector2(193,465),"Buy once, use it on every future mission.",18,MUTED)
		1:
			_lines(c,Vector2(193,320),"The grey cat carries a heavier physics mass.\nMore momentum can help topple stronger supports.\nOrange: 1.3 units  •  Grey: 2.3 units",22,CREAM,36)
			_text(c,Vector2(193,465),"Unlocked: %s  •  Equipped: %s" % ["Yes" if heavy_unlocked else "No","Grey" if heavy_equipped else "Orange"],18,MUTED)
		2:
			_lines(c,Vector2(193,320),"The raccoons have taken our milk!\nClear Meadow Outpost to open Milk Fortress.\nIf a mission fails, return here and try again.",22,CREAM,36)
			_text(c,Vector2(193,465),"Tip: aim LOW!! The power from the catapult is very strong.",18,MUTED)
