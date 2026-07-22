@tool
extends RigidBody3D

@export var body_material: Material:
	set(value):
		body_material = value
		_rebuild_if_ready()
@export var metal_material: Material:
	set(value):
		metal_material = value
		_rebuild_if_ready()
@export var starts_frozen := true


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return

	add_to_group("pickupable")
	mass = 0.45
	linear_damp = 0.12
	angular_damp = 0.12
	freeze = starts_frozen


func _rebuild_if_ready() -> void:
	if is_inside_tree():
		_rebuild()


func _rebuild() -> void:
	for child in get_children():
		if child.is_in_group("stapler_generated"):
			child.queue_free()

	_add_box_part("Base", Vector3(0, 0.04, 0), Vector3(0.28, 0.08, 0.95), body_material)
	_add_box_part("TopArm", Vector3(0, 0.17, -0.02), Vector3(0.24, 0.12, 0.82), body_material)
	_add_box_part("RearHinge", Vector3(0, 0.13, 0.39), Vector3(0.3, 0.18, 0.12), metal_material)
	_add_box_part("FrontJaw", Vector3(0, 0.09, -0.43), Vector3(0.22, 0.06, 0.12), metal_material)
	_add_box_part("Anvil", Vector3(0, 0.105, -0.39), Vector3(0.16, 0.05, 0.1), metal_material)


func _add_box_part(part_name: String, part_position: Vector3, part_size: Vector3, material: Material) -> void:
	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = part_size
	box_mesh.material = material
	mesh_instance.name = part_name
	mesh_instance.position = part_position
	mesh_instance.mesh = box_mesh
	mesh_instance.add_to_group("stapler_generated")
	add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = part_size
	collision.name = "%sCollision" % part_name
	collision.position = part_position
	collision.shape = shape
	collision.add_to_group("stapler_generated")
	add_child(collision)
