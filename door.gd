@tool
extends RigidBody3D

@export var size := Vector3(1.35, 2.45, 0.12):
	set(value):
		size = value
		_rebuild_geometry_if_ready()
@export var hinge_side := -1.0:
	set(value):
		hinge_side = -1.0 if value < 0.0 else 1.0
		_rebuild_geometry_if_ready()
@export var starts_attached := true
@export var door_material: Material:
	set(value):
		door_material = value
		_rebuild_geometry_if_ready()

var hinge_joint: HingeJoint3D
var hinge_anchor: StaticBody3D


func _ready() -> void:
	_rebuild_geometry()
	if Engine.is_editor_hint():
		return

	add_to_group("pickupable")
	mass = 5.0
	linear_damp = 0.35
	angular_damp = 0.45
	can_sleep = true
	if starts_attached:
		call_deferred("_attach_default_hinge")


func attach_hinge(anchor: StaticBody3D) -> void:
	if hinge_joint:
		hinge_joint.queue_free()
	hinge_anchor = anchor
	hinge_joint = HingeJoint3D.new()
	hinge_joint.name = "%sHinge" % name
	hinge_joint.node_a = hinge_anchor.get_path()
	hinge_joint.node_b = get_path()
	hinge_joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	hinge_joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-110.0))
	hinge_joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(110.0))
	get_parent().add_child(hinge_joint)
	hinge_joint.global_position = _hinge_global_position()
	hinge_joint.global_rotation = Vector3.ZERO


func detach_from_hinge() -> void:
	if hinge_joint:
		hinge_joint.queue_free()
		hinge_joint = null
	if hinge_anchor:
		hinge_anchor.queue_free()
		hinge_anchor = null


func _attach_default_hinge() -> void:
	if not is_inside_tree() or hinge_anchor or not get_parent():
		return

	var anchor := StaticBody3D.new()
	anchor.name = "%sHingeAnchor" % name
	get_parent().add_child(anchor)
	anchor.global_position = _hinge_global_position()
	attach_hinge(anchor)


func _rebuild_geometry_if_ready() -> void:
	if is_inside_tree():
		_rebuild_geometry()


func _rebuild_geometry() -> void:
	for child in get_children():
		if child.is_in_group("door_generated"):
			child.queue_free()

	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = door_material
	mesh.name = "DoorPanel"
	mesh.mesh = box_mesh
	mesh.add_to_group("door_generated")
	add_child(mesh)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.add_to_group("door_generated")
	add_child(collision)

	var handle_offset := Vector3(-hinge_side * (size.x * 0.38), 0.08, -size.z * 0.65)
	_add_handle("FrontHandle", handle_offset)
	_add_handle("BackHandle", Vector3(handle_offset.x, handle_offset.y, -handle_offset.z))


func _add_handle(handle_name: String, handle_position: Vector3) -> void:
	var handle := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.08, 0.16, 0.08)
	handle.name = handle_name
	handle.position = handle_position
	handle.mesh = mesh
	handle.add_to_group("door_generated")
	add_child(handle)


func _hinge_global_position() -> Vector3:
	return global_position + global_basis.x * (hinge_side * size.x * 0.5)
