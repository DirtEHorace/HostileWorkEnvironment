extends CharacterBody3D
## Server-simulated pilotable paper plane carrying a single grenade.

var owner_id := 0
var remaining := 20.0
var simulation_enabled := false
var pilot_camera: Camera3D
var aim_yaw := 0.0
var aim_pitch := 0.0
var impact_actor_id := 0


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 | 2
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.16
	shape.shape = sphere
	add_child(shape)
	_build_model()
	pilot_camera = Camera3D.new()
	pilot_camera.position = Vector3(0, 0.11, 0.22)
	pilot_camera.near = 0.025
	pilot_camera.fov = 84.0
	add_child(pilot_camera)
	if owner_id == multiplayer.get_unique_id():
		pilot_camera.make_current()


func _build_model() -> void:
	var paper := StandardMaterial3D.new()
	paper.albedo_color = Color("f4ecd9")
	paper.roughness = 0.9
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color("173c43")
	for piece: Dictionary in [
		{"size": Vector3(0.055, 0.025, 0.38), "at": Vector3(0, 0, -0.08), "material": paper},
		{"size": Vector3(0.38, 0.014, 0.20), "at": Vector3(0, 0.015, 0.02), "material": paper},
		{"size": Vector3(0.16, 0.012, 0.11), "at": Vector3(0, 0.03, 0.12), "material": ink},
		{"size": Vector3(0.10, 0.055, 0.08), "at": Vector3(0, -0.045, -0.30), "material": ink}
	]:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = piece.size
		mesh.mesh = box
		mesh.position = piece.at
		mesh.material_override = piece.material
		add_child(mesh)


func set_pilot_aim(yaw: float, pitch: float) -> void:
	aim_yaw = fposmod(yaw, TAU)
	aim_pitch = clampf(pitch, -1.1, 1.1)
	rotation.y = aim_yaw
	pilot_camera.rotation.x = aim_pitch


func simulate(delta: float, move: Vector2, yaw: float, pitch: float) -> bool:
	if not simulation_enabled:
		return false
	set_pilot_aim(yaw - move.x * delta * 0.8, pitch + move.y * delta * 0.5)
	var direction := (Basis(Vector3.UP, aim_yaw) * Basis(Vector3.RIGHT, aim_pitch) * Vector3.FORWARD).normalized()
	velocity = direction * 13.0
	var collision := move_and_collide(velocity * delta)
	if collision:
		var collider := collision.get_collider()
		if is_instance_valid(collider):
			impact_actor_id = int(collider.get_meta("actor_id", 0))
	remaining = maxf(0.0, remaining - delta)
	return collision != null or remaining <= 0.0


func apply_network_state(state: Dictionary) -> void:
	global_transform = state.get("transform", global_transform)
	remaining = float(state.get("remaining", remaining))
	set_pilot_aim(float(state.get("yaw", aim_yaw)), float(state.get("pitch", aim_pitch)))
