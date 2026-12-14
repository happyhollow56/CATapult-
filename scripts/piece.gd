@tool
extends RigidBody2D
## A physical tower piece, raccoon, or launched cat. The engine solves contact impulses.
signal impacted(piece, other)
@export_enum("wood", "stone", "mob", "cat") var kind: String = "wood"
@export var dimensions: Vector2 = Vector2(40, 40)
var origin: Vector2 = Vector2.ZERO
var recent_speed: float = 0.0
var cleared: bool = false
var damage: float = 0.0
var anim: AnimatedSprite2D

func configure(p_kind: String, p_size: Vector2, p_mass: float, frames: SpriteFrames = null) -> void:
	kind = p_kind
	dimensions = p_size
	mass = p_mass
	linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	linear_damp = 0.04
	angular_damp = 0.8
	contact_monitor = true
	max_contacts_reported = 8
	continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	var material := PhysicsMaterial.new()
	material.friction = 0.8
	material.bounce = 0.08 if kind != "cat" else 0.18
	physics_material_override = material
	var collider := CollisionShape2D.new()
	collider.name = "CollisionShape2D"
	if kind == "cat":
		var capsule := CapsuleShape2D.new()
		capsule.radius = p_size.y * 0.5
		capsule.height = p_size.x
		collider.shape = capsule
		collider.rotation = PI / 2.0
	else:
		var rect := RectangleShape2D.new()
		rect.size = p_size
		collider.shape = rect
	add_child(collider)
	if kind == "cat" and frames != null:
		anim = AnimatedSprite2D.new()
		anim.sprite_frames = frames
		anim.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var tex_size: Vector2 = frames.get_frame_texture("fly", 0).get_size()
		anim.scale = Vector2.ONE * (p_size.x * 1.18 / tex_size.x)
		add_child(anim)
		anim.play("fly")

func _read_shape_size() -> void:
	# The CollisionShape2D is the source of truth for placed blocks.
	var collider := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider != null and collider.shape is RectangleShape2D:
		var rect := collider.shape as RectangleShape2D
		if dimensions != rect.size: dimensions = rect.size

func _ready() -> void:
	_read_shape_size()
	if Engine.is_editor_hint():
		queue_redraw()
		return
	origin = position
	body_entered.connect(_on_body_entered)

func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		_read_shape_size()
		queue_redraw()

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint(): return
	recent_speed = maxf(linear_velocity.length(), recent_speed - delta * 1800.0)

func _on_body_entered(other: Node) -> void:
	impacted.emit(self, other)

func _draw() -> void:
	if kind == "cat":
		return
	var rect := Rect2(-dimensions / 2.0, dimensions)
	if kind == "mob":
		draw_set_transform(Vector2.ZERO, 0.0, dimensions / Vector2(44, 44))
		_draw_raccoon()
		draw_set_transform(Vector2.ZERO)
		return
	var edge := Color("754c37") if kind == "wood" else Color("4d5969")
	var fill := Color("d6a064") if kind == "wood" else Color("9aa8b1")
	draw_rect(rect, edge)
	draw_rect(rect.grow(-3), fill)
	draw_rect(Rect2(rect.position + Vector2(4, 4), Vector2(dimensions.x - 8, 4)), fill.lightened(0.24))
	if dimensions.x > dimensions.y:
		draw_line(Vector2(rect.position.x+8, 3), Vector2(rect.end.x-8, 3), edge.lightened(0.15), 2)
	else:
		draw_line(Vector2(3, rect.position.y+8), Vector2(3, rect.end.y-8), edge.lightened(0.15), 2)
	for side in [-1, 1]:
		var pt := Vector2(side * maxf(0, dimensions.x/2-7), side * maxf(0, dimensions.y/2-7))
		draw_circle(pt, 2.5, edge)
	if damage > 0.0:
		draw_polyline(PackedVector2Array([Vector2(-7,-dimensions.y/2),Vector2(5,-4),Vector2(-5,4),Vector2(8,dimensions.y/2)]), edge, 2.5)

func _draw_raccoon() -> void:
	var outline := Color("35404a")
	var fur := Color("8b9da6")
	draw_circle(Vector2(0,10), 15, outline)
	draw_circle(Vector2(0,9), 12, fur)
	draw_circle(Vector2(-15,-15), 8, outline)
	draw_circle(Vector2(15,-15), 8, outline)
	draw_circle(Vector2(-15,-15), 4, Color("c0b3aa"))
	draw_circle(Vector2(15,-15), 4, Color("c0b3aa"))
	draw_circle(Vector2(0,-4), 19, outline)
	draw_circle(Vector2(0,-5), 16, fur)
	draw_colored_polygon(PackedVector2Array([Vector2(-15,-11),Vector2(0,-5),Vector2(15,-11),Vector2(14,1),Vector2(0,5),Vector2(-14,1)]),outline)
	draw_circle(Vector2(-7,-5),3,Color("fff1d5"))
	draw_circle(Vector2(7,-5),3,Color("fff1d5"))
	draw_circle(Vector2(0,7),5,Color("d9d7ce"))
	draw_circle(Vector2(0,4),2.5,outline)
	draw_rect(Rect2(-13,16,10,5),outline)
	draw_rect(Rect2(3,16,10,5),outline)
