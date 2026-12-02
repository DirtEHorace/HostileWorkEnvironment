extends Node3D

const HOME := Vector3(3.65, 0.02, 11.8)
const DECK_HEIGHT := 0.22
var rider := 0
var touching := {}


func _ready() -> void:
	position = HOME
	var rubber := Color("#24262a")
	var enamel := Color("#864555")
	_box(Vector3(0, 0.15, 0), Vector3(0.7, 0.14, 0.51), enamel)
	_box(Vector3(0, 0.22, 0), Vector3(0.62, 0.025, 0.44), rubber)
	_box(Vector3(0, 0.72, -0.22), Vector3(0.065, 1.05, 0.065), Color("#b9c2bd"))
	_box(Vector3(0, 1.24, -0.22), Vector3(0.63, 0.075, 0.08), rubber)
	for side in [-1, 1]:
		var tire := CylinderMesh.new()
		tire.top_radius = 0.22
		tire.bottom_radius = 0.22
		tire.height = 0.13
		var wheel := _part(tire, Vector3(side * 0.39, 0.22, 0), rubber)
		wheel.rotation.z = PI / 2
		_box(Vector3(side * 0.46, 0.22, 0), Vector3(0.02, 0.13, 0.13), enamel)


func _box(at: Vector3, size: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_part(mesh, at, color)


func _part(mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	part.mesh = mesh
	part.material_override = material
	part.position = at
	add_child(part)
	return part


func can_board(actor: RumbleActor) -> bool:
	if rider != 0 or actor.piloting or actor.health <= 0 or actor.grapple_holder or actor.grapple_target or actor.weapon_kind == "helicopter_key":
		return false
	var eye := actor.grapple_eye()
	var handle := to_global(Vector3(0, 1.24, -0.22))
	var offset := handle - eye
	if offset.length() > 2.5 or offset.normalized().dot(actor.get_aim_direction()) < 0.86:
		return false
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, handle, 1)).is_empty()


func follow(actor: RumbleActor) -> void:
	position = actor.position - Vector3.UP * DECK_HEIGHT
	rotation.y = actor.aim_yaw


func park(actors: Dictionary, home := false) -> void:
	if actors.has(rider):
		actors[rider].riding = false
	rider = 0
	touching.clear()
	if not home:
		var ray := PhysicsRayQueryParameters3D.create(position + Vector3.UP * 0.5, position + Vector3.DOWN * 8, 1)
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not floor_hit.is_empty():
			position.y = floor_hit.position.y
			return
	position = HOME
	rotation.y = 0


func step(game) -> void:
	if not game.actors.has(rider):
		return
	var actor: RumbleActor = game.actors[rider]
	follow(actor)
	var motion := Vector3(actor.velocity.x, 0, actor.velocity.z)
	var speed := motion.length()
	for target: RumbleActor in game.actors.values():
		var offset := target.position - actor.position
		if offset.length() > 1.4:
			touching.erase(target.actor_id)
			continue
		if touching.has(target.actor_id) or absf(offset.y) > 0.8 or speed < 1.2 or not game._can_damage(target, rider) or game.arena.in_break_room(actor.position):
			continue
		offset.y = 0
		if offset.length() > 1.05 or motion.normalized().dot(offset.normalized()) < 0.55 or not game._line_clear(actor.position + Vector3.UP, target.position + Vector3.UP):
			continue
		touching[target.actor_id] = true
		if speed < 4.0:
			target.apply_impulse(motion.normalized() * 24)
		else:
			game._damage(target, rider, minf(42, speed * 3.5), motion * 1.3, "segway")
			actor.velocity *= 0.45
			break
