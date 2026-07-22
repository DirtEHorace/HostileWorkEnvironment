@tool
extends StaticBody3D

@export var size := Vector3.ONE:
	set(value):
		size = value
		_rebuild_if_ready()
@export var material: Material:
	set(value):
		material = value
		_rebuild_if_ready()
@export var collide := true:
	set(value):
		collide = value
		_rebuild_if_ready()


func _ready() -> void:
	_rebuild()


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

	if not collide:
		return

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.name = "Collision"
	collision.shape = shape
	collision.add_to_group("generated_box")
	add_child(collision)
