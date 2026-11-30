class_name PlayerCorpse
extends DestructibleProp

var player_color := Color(0.18, 0.42, 0.82)
var skin_color := Color(0.72, 0.48, 0.34)
var victim_name := "Player"
var blood_material: StandardMaterial3D
var wound_caps: Dictionary = {}


func _ready() -> void:
	super._ready()
	add_to_group("corpse")


func setup(victim_name: String, color: Color) -> void:
	self.victim_name = victim_name
	display_name = "%s Body" % victim_name
	player_color = color
	starts_frozen = false
	throw_damage_multiplier = 1.35


func _build_parts() -> void:
	audio_material = "flesh"
	var clothing := _material(player_color, 0.68)
	var skin := _material(skin_color, 0.72)
	blood_material = _material(Color(0.34, 0.005, 0.008), 0.82)

	# Parts fire in reverse definition order: legs, arms, head, then torso.
	add_box_part("Torso", Vector3(0, 0.08, 0), Vector3(0.72, 0.9, 0.38), clothing, 1.55)
	add_box_part("Head", Vector3(0, 0.83, 0), Vector3(0.5, 0.5, 0.5), skin, 2.15)
	add_box_part("LeftArm", Vector3(-0.48, 0.08, 0), Vector3(0.22, 0.82, 0.24), clothing, 1.35)
	add_box_part("RightArm", Vector3(0.48, 0.08, 0), Vector3(0.22, 0.82, 0.24), clothing, 1.35)
	add_box_part("LeftLeg", Vector3(-0.2, -0.48, 0), Vector3(0.28, 0.72, 0.3), clothing, 1.45)
	add_box_part("RightLeg", Vector3(0.2, -0.48, 0), Vector3(0.28, 0.72, 0.3), clothing, 1.45)

	_add_wound_cap("Head", Vector3(0, 0.57, 0), Vector3(0.24, 0.07, 0.24))
	_add_wound_cap("LeftArm", Vector3(-0.37, 0.3, 0), Vector3(0.07, 0.24, 0.24))
	_add_wound_cap("RightArm", Vector3(0.37, 0.3, 0), Vector3(0.07, 0.24, 0.24))
	_add_wound_cap("LeftLeg", Vector3(-0.2, -0.15, 0), Vector3(0.22, 0.07, 0.24))
	_add_wound_cap("RightLeg", Vector3(0.2, -0.15, 0), Vector3(0.22, 0.07, 0.24))


func _on_part_released(part_name: String, piece: RigidBody3D, size: Vector3) -> void:
	var wound := wound_caps.get(part_name) as MeshInstance3D
	if wound:
		wound.visible = true
	var cap_position := Vector3.ZERO
	var cap_size := Vector3(size.x * 0.72, 0.06, size.z * 0.72)
	match part_name:
		"Head": cap_position.y = -size.y * 0.5
		"LeftArm", "RightArm", "LeftLeg", "RightLeg": cap_position.y = size.y * 0.5
		_:
			cap_position.y = 0.0
	_add_piece_cap(piece, cap_position, cap_size)
	_emit_blood(piece.global_position)


func _on_part_removed(part_name: String) -> void:
	var wound := wound_caps.get(part_name) as MeshInstance3D
	if wound:
		wound.visible = true


func _add_wound_cap(part_name: String, cap_position: Vector3, cap_size: Vector3) -> void:
	var cap := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = cap_size
	mesh.material = blood_material
	cap.name = "%sWound" % part_name
	cap.position = cap_position
	cap.mesh = mesh
	cap.visible = false
	add_child(cap)
	wound_caps[part_name] = cap


func _add_piece_cap(piece: Node3D, cap_position: Vector3, cap_size: Vector3) -> void:
	var cap := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = cap_size
	mesh.material = blood_material
	cap.name = "SeveredSurface"
	cap.position = cap_position
	cap.mesh = mesh
	piece.add_child(cap)


func _emit_blood(at: Vector3) -> void:
	if not get_parent():
		return
	var particles := CPUParticles3D.new()
	var particle_mesh := BoxMesh.new()
	particle_mesh.size = Vector3(0.045, 0.045, 0.045)
	particle_mesh.material = blood_material
	particles.name = "BloodBurst"
	particles.amount = 12
	particles.lifetime = 0.45
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.direction = Vector3.UP
	particles.spread = 180.0
	particles.initial_velocity_min = 1.0
	particles.initial_velocity_max = 3.2
	particles.gravity = Vector3(0, -6.0, 0)
	particles.mesh = particle_mesh
	get_parent().add_child(particles)
	particles.global_position = at
	particles.emitting = true
	particles.finished.connect(particles.queue_free)


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var value := StandardMaterial3D.new()
	value.albedo_color = color
	value.roughness = roughness
	return value
