extends Node3D

const WALL_HEIGHT := 3.0
const WALL_THICKNESS := 0.18
const CEILING_HEIGHT := 3.1

var floor_material: StandardMaterial3D
var wall_material: StandardMaterial3D
var ceiling_material: StandardMaterial3D
var desk_material: StandardMaterial3D
var chair_material: StandardMaterial3D
var metal_material: StandardMaterial3D
var screen_material: StandardMaterial3D
var whiteboard_material: StandardMaterial3D


func _ready() -> void:
	_create_materials()
	_create_shell()
	_create_rooms()
	_create_props()
	_create_lights()


func _create_materials() -> void:
	floor_material = _material(Color(0.34, 0.35, 0.36), 0.9)
	wall_material = _material(Color(0.78, 0.75, 0.68), 0.75)
	ceiling_material = _material(Color(0.58, 0.6, 0.62), 0.8)
	desk_material = _material(Color(0.35, 0.22, 0.12), 0.55)
	chair_material = _material(Color(0.08, 0.09, 0.1), 0.6)
	metal_material = _material(Color(0.42, 0.44, 0.46), 0.45)
	screen_material = _material(Color(0.01, 0.03, 0.08), 0.2)
	whiteboard_material = _material(Color(0.92, 0.94, 0.92), 0.25)


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


func _create_shell() -> void:
	_add_box("OfficeFloor", Vector3(0, -0.04, 0), Vector3(38, 0.08, 30), floor_material)
	_add_box("Ceiling", Vector3(0, CEILING_HEIGHT, 0), Vector3(38, 0.12, 30), ceiling_material, false)

	_add_wall_x("NorthOuterWall", -19, 19, -15)
	_add_wall_x("SouthOuterWall", -19, 19, 15)
	_add_wall_z("WestOuterWall", -15, 15, -19)
	_add_wall_z("EastOuterWall", -15, 15, 19)


func _create_rooms() -> void:
	# Horizontal dividers with door gaps.
	_add_wall_x("NorthOfficeDividerLeft", -19, -2.2, -5)
	_add_wall_x("NorthOfficeDividerRight", 2.2, 19, -5)
	_add_wall_x("SouthOfficeDividerLeft", -19, -2.2, 5)
	_add_wall_x("SouthOfficeDividerRight", 2.2, 19, 5)

	# Vertical room dividers. Each row gets an offset gap to make the space readable.
	_add_wall_z("LeftNorthDividerA", -15, -9.2, -9)
	_add_wall_z("LeftNorthDividerB", -6.8, -5, -9)
	_add_wall_z("LeftSouthDividerA", 5, 10.2, -9)
	_add_wall_z("LeftSouthDividerB", 12.8, 15, -9)

	_add_wall_z("CenterNorthDividerA", -15, -11.2, 0)
	_add_wall_z("CenterNorthDividerB", -8.8, -5, 0)
	_add_wall_z("CenterSouthDividerA", 5, 8.6, 0)
	_add_wall_z("CenterSouthDividerB", 11.2, 15, 0)

	_add_wall_z("RightNorthDividerA", -15, -8.6, 9)
	_add_wall_z("RightNorthDividerB", -6.2, -5, 9)
	_add_wall_z("RightSouthDividerA", 5, 11.2, 9)
	_add_wall_z("RightSouthDividerB", 13.8, 15, 9)

	_add_whiteboard(Vector3(-14.5, 1.45, -5.11), Vector3(3.0, 1.2, 0.06))
	_add_whiteboard(Vector3(14.5, 1.45, 5.11), Vector3(3.0, 1.2, 0.06))


func _create_props() -> void:
	_add_desk_cluster(Vector3(-14, 0, -10), 0.0)
	_add_desk_cluster(Vector3(-5, 0, -10), PI)
	_add_desk_cluster(Vector3(5, 0, -10), 0.0)
	_add_desk_cluster(Vector3(14, 0, -10), PI)
	_add_desk_cluster(Vector3(-14, 0, 10), 0.0)
	_add_desk_cluster(Vector3(-5, 0, 10), PI)
	_add_desk_cluster(Vector3(5, 0, 10), 0.0)
	_add_desk_cluster(Vector3(14, 0, 10), PI)

	_add_conference_table(Vector3(0, 0, 10))
	_add_cubicles(Vector3(0, 0, -10))

	_add_cabinet(Vector3(-17, 0, -2), Vector3(0.8, 1.6, 1.8))
	_add_cabinet(Vector3(17, 0, 2), Vector3(0.8, 1.6, 1.8))
	_add_cabinet(Vector3(-17, 0, 12), Vector3(0.8, 1.6, 1.8))
	_add_cabinet(Vector3(17, 0, -12), Vector3(0.8, 1.6, 1.8))


func _create_lights() -> void:
	for x in [-12.0, 0.0, 12.0]:
		for z in [-10.0, 0.0, 10.0]:
			var light := OmniLight3D.new()
			light.name = "CeilingLight"
			light.position = Vector3(x, 2.8, z)
			light.light_energy = 1.2
			light.omni_range = 9.0
			light.shadow_enabled = true
			add_child(light)


func _add_wall_x(node_name: String, x1: float, x2: float, z: float) -> void:
	var length := absf(x2 - x1)
	var center_x := (x1 + x2) * 0.5
	_add_box(node_name, Vector3(center_x, WALL_HEIGHT * 0.5, z), Vector3(length, WALL_HEIGHT, WALL_THICKNESS), wall_material)


func _add_wall_z(node_name: String, z1: float, z2: float, x: float) -> void:
	var length := absf(z2 - z1)
	var center_z := (z1 + z2) * 0.5
	_add_box(node_name, Vector3(x, WALL_HEIGHT * 0.5, center_z), Vector3(WALL_THICKNESS, WALL_HEIGHT, length), wall_material)


func _add_desk_cluster(origin: Vector3, facing_angle: float) -> void:
	var basis := Basis(Vector3.UP, facing_angle)
	_add_box("Desk", origin + basis * Vector3(0, 0.45, 0), Vector3(2.4, 0.16, 1.0), desk_material, true, true)
	_add_box("DeskBackPanel", origin + basis * Vector3(0, 0.78, -0.43), Vector3(2.4, 0.5, 0.08), desk_material, true, true)
	_add_chair(origin + basis * Vector3(0, 0, 1.0), facing_angle)
	_add_box("Monitor", origin + basis * Vector3(0, 1.0, -0.16), Vector3(0.85, 0.55, 0.08), screen_material, true, true)
	_add_box("MonitorStand", origin + basis * Vector3(0, 0.7, -0.08), Vector3(0.12, 0.35, 0.12), metal_material, true, true)


func _add_conference_table(origin: Vector3) -> void:
	_add_box("ConferenceTable", origin + Vector3(0, 0.48, 0), Vector3(4.8, 0.16, 1.7), desk_material, true, true)
	for x in [-2.0, -0.7, 0.7, 2.0]:
		_add_chair(origin + Vector3(x, 0, -1.35), 0.0)
		_add_chair(origin + Vector3(x, 0, 1.35), PI)


func _add_cubicles(origin: Vector3) -> void:
	for x in [-3.2, 3.2]:
		_add_box("CubicleDesk", origin + Vector3(x, 0.45, 0), Vector3(2.4, 0.16, 1.0), desk_material, true, true)
		_add_box("CubicleDivider", origin + Vector3(x, 1.0, -0.8), Vector3(2.8, 1.25, 0.08), metal_material, true, true)
		_add_box("CubicleSideDivider", origin + Vector3(x - 1.4, 1.0, 0.1), Vector3(0.08, 1.25, 1.8), metal_material, true, true)
		_add_chair(origin + Vector3(x, 0, 1.0), 0.0)
		_add_box("CubicleMonitor", origin + Vector3(x, 1.0, -0.15), Vector3(0.75, 0.48, 0.08), screen_material, true, true)


func _add_cabinet(origin: Vector3, size: Vector3) -> void:
	_add_box("FilingCabinet", origin + Vector3(0, size.y * 0.5, 0), size, metal_material, true, true)


func _add_chair(origin: Vector3, facing_angle: float) -> void:
	var chair := RigidBody3D.new()
	chair.name = "ThrowableChair"
	chair.position = origin
	chair.rotation.y = facing_angle
	chair.mass = 1.4
	chair.linear_damp = 0.2
	chair.angular_damp = 0.25
	chair.freeze = true
	chair.add_to_group("pickupable")
	add_child(chair)

	_add_rigid_box_part(chair, "Seat", Vector3(0, 0.52, 0), Vector3(0.85, 0.16, 0.8), chair_material)
	_add_rigid_box_part(chair, "Backrest", Vector3(0, 1.04, 0.34), Vector3(0.9, 0.92, 0.12), chair_material)
	_add_rigid_box_part(chair, "LeftArm", Vector3(-0.52, 0.78, 0), Vector3(0.1, 0.12, 0.72), chair_material)
	_add_rigid_box_part(chair, "RightArm", Vector3(0.52, 0.78, 0), Vector3(0.1, 0.12, 0.72), chair_material)

	for x in [-0.32, 0.32]:
		for z in [-0.28, 0.28]:
			_add_rigid_box_part(chair, "ChairLeg", Vector3(x, 0.25, z), Vector3(0.1, 0.5, 0.1), metal_material)


func _add_rigid_box_part(parent: RigidBody3D, part_name: String, position: Vector3, size: Vector3, material: Material) -> void:
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = material
	mesh.name = part_name
	mesh.position = position
	mesh.mesh = box_mesh
	parent.add_child(mesh)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.position = position
	collision.shape = shape
	parent.add_child(collision)


func _add_whiteboard(position: Vector3, size: Vector3) -> void:
	_add_box("Whiteboard", position, size, whiteboard_material, false)


func _add_box(node_name: String, position: Vector3, size: Vector3, material: Material, collide := true, pickupable := false) -> Node3D:
	var body: Node3D
	if pickupable:
		var rigid_body := RigidBody3D.new()
		rigid_body.add_to_group("pickupable")
		rigid_body.mass = maxf(0.4, size.x * size.y * size.z * 0.35)
		rigid_body.linear_damp = 0.15
		rigid_body.angular_damp = 0.15
		rigid_body.freeze = true
		body = rigid_body
	elif collide:
		body = StaticBody3D.new()
	else:
		body = Node3D.new()
	body.name = node_name
	body.position = position
	add_child(body)

	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = material
	mesh.mesh = box_mesh
	body.add_child(mesh)

	if collide:
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		body.add_child(collision)

	return body
