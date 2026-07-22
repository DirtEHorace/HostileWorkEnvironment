@tool
extends RigidBody3D

@export var chair_material: Material:
	set(value):
		chair_material = value
		_rebuild_if_ready()
@export var leg_material: Material:
	set(value):
		leg_material = value
		_rebuild_if_ready()
@export var starts_frozen := true


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return

	add_to_group("pickupable")
	mass = 1.4
	linear_damp = 0.2
	angular_damp = 0.25
	freeze = starts_frozen


func _rebuild_if_ready() -> void:
	if is_inside_tree():
		_rebuild()


func _rebuild() -> void:
	for child in get_children():
		if child.is_in_group("chair_generated"):
			child.queue_free()

	_add_part("Seat", Vector3(0, 0.52, 0), Vector3(0.85, 0.16, 0.8), chair_material)
	_add_part("Backrest", Vector3(0, 1.04, 0.34), Vector3(0.9, 0.92, 0.12), chair_material)
	_add_part("LeftArm", Vector3(-0.52, 0.78, 0), Vector3(0.1, 0.12, 0.72), chair_material)
	_add_part("RightArm", Vector3(0.52, 0.78, 0), Vector3(0.1, 0.12, 0.72), chair_material)

	for x in [-0.32, 0.32]:
		for z in [-0.28, 0.28]:
			_add_part("ChairLeg", Vector3(x, 0.25, z), Vector3(0.1, 0.5, 0.1), leg_material)


func _add_part(part_name: String, part_position: Vector3, part_size: Vector3, material: Material) -> void:
	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = part_size
	box_mesh.material = material
	mesh_instance.name = part_name
	mesh_instance.position = part_position
	mesh_instance.mesh = box_mesh
	mesh_instance.add_to_group("chair_generated")
	add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = part_size
	collision.name = "%sCollision" % part_name
	collision.position = part_position
	collision.shape = shape
	collision.add_to_group("chair_generated")
	add_child(collision)
