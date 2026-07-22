@tool
extends RigidBody3D

@export var ceramic_material: Material:
	set(value):
		ceramic_material = value
		_rebuild_if_ready()
@export var seat_material: Material:
	set(value):
		seat_material = value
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
	mass = 6.0
	linear_damp = 0.25
	angular_damp = 0.3
	freeze = starts_frozen


func _rebuild_if_ready() -> void:
	if is_inside_tree():
		_rebuild()


func _rebuild() -> void:
	for child in get_children():
		if child.is_in_group("toilet_generated"):
			child.queue_free()

	_add_box_part("Pedestal", Vector3(0, 0.3, 0.05), Vector3(0.52, 0.6, 0.55), ceramic_material)
	_add_box_part("Bowl", Vector3(0, 0.68, -0.05), Vector3(0.86, 0.34, 0.98), ceramic_material)
	_add_box_part("BowlOpening", Vector3(0, 0.88, -0.08), Vector3(0.54, 0.06, 0.58), seat_material)
	_add_box_part("Seat", Vector3(0, 0.96, -0.08), Vector3(0.82, 0.08, 0.88), seat_material)
	_add_box_part("Tank", Vector3(0, 1.18, 0.52), Vector3(0.95, 0.72, 0.28), ceramic_material)
	_add_box_part("TankLid", Vector3(0, 1.56, 0.52), Vector3(1.02, 0.08, 0.34), ceramic_material)
	_add_box_part("FlushHandle", Vector3(-0.42, 1.36, 0.35), Vector3(0.16, 0.06, 0.06), metal_material)


func _add_box_part(part_name: String, part_position: Vector3, part_size: Vector3, material: Material) -> void:
	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = part_size
	box_mesh.material = material
	mesh_instance.name = part_name
	mesh_instance.position = part_position
	mesh_instance.mesh = box_mesh
	mesh_instance.add_to_group("toilet_generated")
	add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = part_size
	collision.name = "%sCollision" % part_name
	collision.position = part_position
	collision.shape = shape
	collision.add_to_group("toilet_generated")
	add_child(collision)
