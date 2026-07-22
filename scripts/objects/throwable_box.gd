@tool
extends RigidBody3D

@export var size := Vector3.ONE:
	set(value):
		size = value
		_rebuild_if_ready()
@export var material: Material:
	set(value):
		material = value
		_rebuild_if_ready()
@export var starts_frozen := true
@export var mass_multiplier := 0.35


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return

	add_to_group("pickupable")
	mass = maxf(0.4, size.x * size.y * size.z * mass_multiplier)
	linear_damp = 0.15
	angular_damp = 0.15
	freeze = starts_frozen


func _rebuild_if_ready() -> void:
	if is_inside_tree():
		_rebuild()


func _rebuild() -> void:
	for child in get_children():
		if child.is_in_group("generated_box"):
			child.queue_free()

	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = material
	mesh_instance.name = "Mesh"
	mesh_instance.mesh = box_mesh
	mesh_instance.add_to_group("generated_box")
	add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.name = "Collision"
	collision.shape = shape
	collision.add_to_group("generated_box")
	add_child(collision)
