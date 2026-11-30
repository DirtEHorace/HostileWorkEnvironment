extends Node3D

const OfficePropScript = preload("res://scripts/objects/office_prop.gd")
const WALL_HEIGHT := 3.61
const WALL_THICKNESS := 0.18
const SECOND_FLOOR_Y := 3.6
const ROOF_Y := 6.95
const UPPER_WALL_HEIGHT := ROOF_Y - SECOND_FLOOR_Y + 0.01

var wall_material: StandardMaterial3D
var floor_material: StandardMaterial3D
var bathroom_floor_material: StandardMaterial3D
var break_floor_material: StandardMaterial3D
var glass_material: StandardMaterial3D
var ceiling_material: StandardMaterial3D
var stair_material: StandardMaterial3D
var prop_serial := 0
var blackout_active := false
var sprinklers_active := false


func _ready() -> void:
	_build_map()
	if "--smoke-map-layout" in OS.get_cmdline_user_args():
		call_deferred("_smoke_break_room_routes")


func reset_map() -> void:
	for child in get_children():
		child.free()
	prop_serial = 0
	_build_map()


func set_blackout(active: bool) -> void:
	blackout_active = active
	for child in get_children():
		var fixture := child as OfficeProp
		if fixture and fixture.kind == OfficeProp.Kind.FLUORESCENT_FIXTURE:
			if active:
				if not fixture.has_meta("pre_blackout_powered"):
					fixture.set_meta("pre_blackout_powered", fixture.powered)
				fixture.apply_network_state({"powered": false})
			elif fixture.has_meta("pre_blackout_powered"):
				var restore_power := bool(fixture.get_meta("pre_blackout_powered")) and fixture.remaining_parts() == 3 and fixture.freeze and fixture.collision_layer != 0
				fixture.apply_network_state({"powered": restore_power})
				fixture.remove_meta("pre_blackout_powered")
		# Fixed stairwell lights stay on independently of office power.
		elif child is WorldEnvironment:
			var settings := (child as WorldEnvironment).environment
			if settings:
				settings.ambient_light_energy = 0.035 if active else 0.45
				settings.background_color = Color(0.015, 0.018, 0.025) if active else Color(0.16, 0.17, 0.18)


func set_sprinklers(active: bool) -> void:
	sprinklers_active = active
	var existing := get_node_or_null("ChaosSprinklers")
	if existing:
		existing.free()
	if not active:
		return
	var root := Node3D.new()
	root.name = "ChaosSprinklers"
	add_child(root)
	for floor_y in [0.0, SECOND_FLOOR_Y]:
		for x in [-18.0, -6.0, 6.0, 18.0]:
			for z in [-13.0, -5.0, 4.0, 13.0]:
				var rain := GPUParticles3D.new()
				rain.amount = 28
				rain.lifetime = 1.0
				rain.visibility_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
				var process := ParticleProcessMaterial.new()
				process.direction = Vector3.DOWN
				process.spread = 18.0
				process.initial_velocity_min = 4.0
				process.initial_velocity_max = 7.0
				process.gravity = Vector3(0, -3, 0)
				process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
				process.emission_box_extents = Vector3(3.0, 0.05, 3.0)
				rain.process_material = process
				var mesh := BoxMesh.new()
				mesh.size = Vector3(0.018, 0.16, 0.018)
				mesh.material = _material(Color(0.3, 0.72, 1.0, 0.72), 0.1)
				rain.draw_pass_1 = mesh
				rain.position = Vector3(x, floor_y + 3.05, z)
				root.add_child(rain)


func _build_map() -> void:
	_create_materials()
	_create_shell()
	_create_rooms()
	_create_reception()
	_create_cubicles()
	_create_conference_rooms()
	_create_private_offices()
	_create_break_room()
	_create_bathrooms()
	_create_copy_and_server_rooms()
	_create_staircases()
	_create_second_floor()
	_create_spawns()
	_create_lighting()


func _create_materials() -> void:
	wall_material = _material(Color(0.72, 0.7, 0.64), 0.85)
	floor_material = _material(Color(0.22, 0.24, 0.27), 0.95)
	bathroom_floor_material = _material(Color(0.34, 0.42, 0.44), 0.75)
	break_floor_material = _material(Color(0.36, 0.29, 0.2), 0.9)
	glass_material = _material(Color(0.28, 0.55, 0.65, 0.38), 0.12)
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ceiling_material = _material(Color(0.76, 0.77, 0.74), 0.9)
	stair_material = _material(Color(0.28, 0.3, 0.33), 0.85)


func _create_shell() -> void:
	_add_static_box("MainFloor", Vector3(0, -0.08, 0), Vector3(50, 0.16, 36), floor_material)
	_add_static_box("BathroomFloor", Vector3(19, 0.01, 12.5), Vector3(12, 0.04, 11), bathroom_floor_material, false)
	_add_static_box("BreakRoomFloor", Vector3(-19, 0.01, 12), Vector3(12, 0.04, 12), break_floor_material, false)
	# The inter-floor slab is segmented around both stair openings.
	_add_static_box("SecondFloorNorthSlab", Vector3(0, SECOND_FLOOR_Y, -4.8), Vector3(50, 0.18, 26.4), ceiling_material)
	_add_static_box("SecondFloorSouthSlab", Vector3(0, SECOND_FLOOR_Y, 17.2), Vector3(50, 0.18, 1.6), ceiling_material)
	_add_static_box("SecondFloorStairBandWest", Vector3(-18.75, SECOND_FLOOR_Y, 12.4), Vector3(12.5, 0.18, 8.8), ceiling_material)
	_add_static_box("SecondFloorStairBandCenter", Vector3(0, SECOND_FLOOR_Y, 12.4), Vector3(19, 0.18, 8.8), ceiling_material)
	_add_static_box("SecondFloorStairBandEast", Vector3(18.75, SECOND_FLOOR_Y, 12.4), Vector3(12.5, 0.18, 8.8), ceiling_material)
	_add_static_box("Roof", Vector3(0, ROOF_Y, 0), Vector3(50.4, 0.22, 36.4), ceiling_material)
	_wall_x("NorthOuter", -25, 25, -18)
	_wall_x("SouthOuter", -25, 25, 18)
	_wall_z("WestOuter", -18, 18, -25)
	_wall_z("EastOuter", -18, 18, 25)


func _create_rooms() -> void:
	# South service rooms and reception entrances.
	_wall_x("SouthBandLeftA", -25, -20.5, 7)
	_wall_x("SouthBandLeftB", -17.5, -5, 7)
	_wall_x("SouthBandRightA", 5, 17.25, 7)
	_wall_x("SouthBandRightB", 20.75, 25, 7)
	# The southeast exit opens behind the foot of the stairs, not under the ramp.
	_wall_z("BreakDivider", 7, 15.4, -13)
	_wall_z("BathroomDivider", 7, 18, 13)

	# Conference rooms on both sides, with broad door gaps to prevent dead ends.
	_wall_z("WestConferenceA", -7, -2, -13)
	_wall_z("WestConferenceB", 1, 7, -13)
	_wall_z("EastConferenceA", -7, -2, 13)
	_wall_z("EastConferenceB", 1, 7, 13)
	_wall_x("WestConferenceNorth", -25, -13, -7)
	_wall_x("EastConferenceNorth", 13, 25, -7)

	# Four private offices along the north wall.
	_create_office_fronts("OfficeFront", 0.0, WALL_HEIGHT)
	for x in [-12.4, 0.0, 12.4]:
		_wall_z("OfficeDivider", -18, -10, x)

	# Copy and server rooms create cover between offices and cubicles.
	_wall_x("UtilityFrontLeftA", -12.4, -8.8, -4)
	_wall_x("UtilityFrontLeftB", -6.4, -3.2, -4)
	_wall_z("UtilitySideLeft", -10, -4, -3.2)
	_wall_x("UtilityFrontRightA", 3.2, 6.4, -4)
	_wall_x("UtilityFrontRightB", 8.8, 12.4, -4)
	_wall_z("UtilitySideRight", -10, -4, 3.2)

	_add_label("RECEPTION", Vector3(0, 2.65, 7.12), Color(0.9, 0.72, 0.24))
	_add_label("BREAK ROOM", Vector3(-19, 2.55, 7.12), Color(0.95, 0.88, 0.72))
	_add_label("RESTROOMS", Vector3(19, 2.55, 7.12), Color(0.72, 0.9, 0.95))


func _create_reception() -> void:
	_add_prop(OfficeProp.Kind.RECEPTION_DESK, Vector3(0, 0, 12), 0.0, "Reception Desk", Color(0.36, 0.17, 0.08))
	_add_prop(OfficeProp.Kind.MONITOR, Vector3(0, 0.9, 11.8), 0.0, "Reception Monitor")
	_add_prop(OfficeProp.Kind.KEYBOARD, Vector3(0, 0.9, 12.25), 0.0, "Reception Keyboard")
	_add_prop(OfficeProp.Kind.CHAIR, Vector3(0, 0, 10.4), PI, "Reception Chair")
	for x in [-6.2, 6.2]:
		_add_prop(OfficeProp.Kind.COUCH, Vector3(x, 0, 14.5), 0.0, "Lobby Couch", Color(0.24, 0.38, 0.46))
	_add_prop(OfficeProp.Kind.PLANT, Vector3(-1.8, 0, 16.5), 0.0, "Lobby Plant", Color(0.42, 0.2, 0.1))
	_add_prop(OfficeProp.Kind.PLANT, Vector3(1.8, 0, 16.5), 0.0, "Lobby Plant", Color(0.42, 0.2, 0.1))


func _create_cubicles() -> void:
	for row in range(2):
		for column in range(4):
			var x := -8.4 + column * 5.6
			var z := -0.5 + row * 4.7
			_add_prop(OfficeProp.Kind.DESK, Vector3(x, 0, z), 0.0, "Cubicle Desk", Color(0.3, 0.2, 0.12))
			_add_prop(OfficeProp.Kind.CHAIR, Vector3(x, 0, z + 1.25), 0.0, "Office Chair")
			_add_prop(OfficeProp.Kind.MONITOR, Vector3(x, 0.9, z - 0.15), 0.0, "Monitor")
			_add_prop(OfficeProp.Kind.KEYBOARD, Vector3(x, 0.9, z + 0.3), 0.0, "Keyboard")
			_add_prop(OfficeProp.Kind.STAPLER, Vector3(x + 0.82, 0.91, z + 0.18), 0.0, "Stapler", Color(0.72, 0.08, 0.05))
			_add_prop(OfficeProp.Kind.CUBICLE_DIVIDER, Vector3(x, 0, z - 1.0), 0.0, "Cubicle Wall", Color(0.18, 0.34, 0.4))
			if column == 0 or column == 3:
				_add_prop(OfficeProp.Kind.TRASH_BIN, Vector3(x + 1.55, 0, z + 0.8), 0.0, "Trash Bin")


func _create_conference_rooms() -> void:
	for x in [-19.0, 19.0]:
		_add_prop(OfficeProp.Kind.CONFERENCE_TABLE, Vector3(x, 0, 0), 0.0, "Conference Table", Color(0.3, 0.14, 0.06))
		for offset in [-1.65, 0.0, 1.65]:
			_add_prop(OfficeProp.Kind.CHAIR, Vector3(x + offset, 0, -1.45), 0.0, "Conference Chair", Color(0.12, 0.22, 0.32))
			_add_prop(OfficeProp.Kind.CHAIR, Vector3(x + offset, 0, 1.45), PI, "Conference Chair", Color(0.12, 0.22, 0.32))
		_add_prop(OfficeProp.Kind.WHITEBOARD, Vector3(x, 0.75, -6.75), 0.0, "Whiteboard")
		_add_prop(OfficeProp.Kind.PLANT, Vector3(x + (4.5 if x < 0 else -4.5), 0, 5.4), 0.0, "Conference Plant")


func _create_private_offices() -> void:
	var centers := [-18.5, -6.2, 6.2, 18.5]
	for index in centers.size():
		var x: float = centers[index]
		_add_prop(OfficeProp.Kind.DESK, Vector3(x, 0, -15.3), PI, "Executive Desk", Color(0.33, 0.16, 0.07))
		_add_prop(OfficeProp.Kind.CHAIR, Vector3(x, 0, -16.5), 0.0, "Executive Chair", Color(0.26, 0.08, 0.06))
		_add_prop(OfficeProp.Kind.MONITOR, Vector3(x, 0.9, -15.2), PI, "Office Monitor")
		_add_prop(OfficeProp.Kind.CABINET, Vector3(x - 4.4, 0, -17.1), 0.0, "Filing Cabinet", Color(0.22, 0.28, 0.31))
		_add_prop(OfficeProp.Kind.PLANT, Vector3(x + 4.4, 0, -16.9), 0.0, "Office Plant")


func _create_break_room() -> void:
	_add_prop(OfficeProp.Kind.FRIDGE, Vector3(-23.7, 0, 9), 0.0, "Break Room Fridge")
	_add_prop(OfficeProp.Kind.COPY_MACHINE, Vector3(-21.8, 0, 8.2), 0.0, "Vending Machine", Color(0.08, 0.22, 0.48))
	_add_prop(OfficeProp.Kind.WATER_COOLER, Vector3(-14.2, 0, 9), 0.0, "Water Cooler", Color(0.78, 0.8, 0.82))
	_add_prop(OfficeProp.Kind.COFFEE_MACHINE, Vector3(-17, 0.85, 17.1), PI, "Coffee Machine", Color(0.36, 0.08, 0.04))
	_add_prop(OfficeProp.Kind.MICROWAVE, Vector3(-19, 0.85, 17.05), PI, "Microwave")
	_add_prop(OfficeProp.Kind.DESK, Vector3(-18.8, 0, 13), 0.0, "Break Table", Color(0.5, 0.38, 0.18))
	for offset in [-2.0, 2.0]:
		_add_prop(OfficeProp.Kind.CHAIR, Vector3(-18.8 + offset, 0, 14.2), PI, "Break Chair", Color(0.5, 0.18, 0.08))
	_add_prop(OfficeProp.Kind.TRASH_BIN, Vector3(-15.5, 0, 16.8), 0.0, "Break Room Bin")


func _smoke_break_room_routes() -> void:
	await get_tree().physics_frame
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.7
	# Sweep player clearance through each doorway and its furnished approaches.
	var routes := [
		[Vector3(-19, 0.9, 5.5), Vector3(-19, 0.9, 10.5)],
		[Vector3(-14.2, 0.9, 14.5), Vector3(-14.2, 0.9, 17), Vector3(-9, 0.9, 17)],
	]
	for route_index in routes.size():
		var route: Array = routes[route_index]
		for index in range(route.size() - 1):
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = capsule
			query.collision_mask = 5
			query.transform = Transform3D(Basis.IDENTITY, route[index])
			query.motion = route[index + 1] - route[index]
			var space := get_world_3d().direct_space_state
			if not space.intersect_shape(query, 1).is_empty() or space.cast_motion(query)[0] < 1.0:
				push_error("Map layout smoke found break-room route %d blocked" % route_index)
				get_tree().quit(1)
				return
	print("Map layout smoke validated two player-sized break-room routes")
	set_blackout(true)
	var fixed_light_count := 0
	for child in get_children():
		if child is OmniLight3D and child.visible and child.light_energy > 0.0:
			fixed_light_count += 1
	set_blackout(false)
	if fixed_light_count != 4:
		push_error("Map layout smoke expected four fixed stair lights during blackout")
		get_tree().quit(1)
		return
	print("Map layout smoke preserved four fixed stair lights during blackout")


func _create_bathrooms() -> void:
	# Four oversized stalls remain readable and navigable during combat.
	for x in [16.0, 19.0, 22.0]:
		_wall_z("StallDivider", 13.4, 18, x, 2.25)
	for x in [14.5, 17.5, 20.5, 23.5]:
		_add_prop(OfficeProp.Kind.TOILET, Vector3(x, 0, 16.65), 0.0, "Office Toilet")
	for x in [15.82, 18.82, 21.82, 24.82]:
		_add_prop(OfficeProp.Kind.STALL_DOOR, Vector3(x, 0, 13.95), PI * 0.5, "Stall Door", Color(0.2, 0.39, 0.43))
	_add_prop(OfficeProp.Kind.SINK_COUNTER, Vector3(23.0, 0, 7.65), PI, "Sink Counter", Color(0.28, 0.34, 0.36))
	for x in [22.1, 23.9]:
		_add_prop(OfficeProp.Kind.MIRROR, Vector3(x, 0.95, 7.18), PI, "Bathroom Mirror", Color(0.58, 0.76, 0.8))
	for x in [21.25, 24.65]:
		_add_prop(OfficeProp.Kind.DISPENSER, Vector3(x, 1.0, 7.2), PI, "Soap Dispenser", Color(0.84, 0.86, 0.82))
	_add_prop(OfficeProp.Kind.TRASH_BIN, Vector3(13.75, 0, 9.0), 0.0, "Bathroom Bin")
	_add_prop(OfficeProp.Kind.TRASH_BIN, Vector3(24.15, 0, 11.9), 0.0, "Bathroom Bin")
	_add_prop(OfficeProp.Kind.FIRE_EXTINGUISHER, Vector3(13.5, 0, 8.2), 0.0, "Fire Extinguisher")


func _create_copy_and_server_rooms() -> void:
	_add_prop(OfficeProp.Kind.COPY_MACHINE, Vector3(-9.3, 0, -7.0), PI * 0.5, "Copy Machine")
	_add_prop(OfficeProp.Kind.CABINET, Vector3(-5.0, 0, -9.2), 0.0, "Supply Cabinet")
	_add_prop(OfficeProp.Kind.TRASH_BIN, Vector3(-5.0, 0, -5.0), 0.0, "Paper Bin")
	for x in [5.0, 7.5, 10.0]:
		_add_prop(OfficeProp.Kind.SERVER_RACK, Vector3(x, 0, -9.0), 0.0, "Server Rack", Color(0.04, 0.06, 0.08))
	_add_prop(OfficeProp.Kind.FIRE_EXTINGUISHER, Vector3(11.8, 0, -5.0), 0.0, "Fire Extinguisher")


func _create_staircases() -> void:
	for x in [-11.0, 11.0]:
		var side := "West" if x < 0.0 else "East"
		for step in range(18):
			var step_height := (step + 1) * 0.2
			var step_z := 15.8 - step * 0.4
			_add_static_box("%sStairStep%02d" % [side, step], Vector3(x, step_height * 0.5, step_z), Vector3(2.7, step_height, 0.42), stair_material, false)
		_add_stair_ramp("%sStairRamp" % side, x)
		_add_sloped_stair_rails(side, x)
		# Rails also guard the second-floor openings without blocking either landing.
		for rail_x in [x - 1.48, x + 1.48]:
			_add_static_box("%sStairRail" % side, Vector3(rail_x, SECOND_FLOOR_Y + 0.52, 12.4), Vector3(0.1, 1.04, 8.0), stair_material)
		_add_static_box("%sStairOpeningRail" % side, Vector3(x, SECOND_FLOOR_Y + 0.52, 16.35), Vector3(3.05, 1.04, 0.1), stair_material)
	_add_label("UP", Vector3(-11, 2.7, 16.45), Color(0.84, 0.86, 0.88))
	_add_label("UP", Vector3(11, 2.7, 16.45), Color(0.84, 0.86, 0.88))


func _create_second_floor() -> void:
	_create_second_floor_walls()
	_create_second_floor_props()


func _create_second_floor_walls() -> void:
	_wall_x("UpperNorthOuter", -25, 25, -18, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	_wall_x("UpperSouthOuter", -25, 25, 18, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	_wall_z("UpperWestOuter", -18, 18, -25, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	_wall_z("UpperEastOuter", -18, 18, 25, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)

	# A central east-west hall links both stair landings and every room group.
	for segment in [[-25.0, -20.5], [-18.0, -13.5], [-11.0, -6.0], [-3.5, 3.5], [6.0, 11.0], [13.5, 18.0], [20.5, 25.0]]:
		_wall_x("UpperHallNorth", segment[0], segment[1], -2.0, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
		_wall_x("UpperHallSouth", segment[0], segment[1], 2.0, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)

	# Four north-side offices with doors opening directly into the hall.
	_create_office_fronts("UpperOfficeFront", SECOND_FLOOR_Y, UPPER_WALL_HEIGHT)
	for x in [-12.4, 0.0, 12.4]:
		_wall_z("UpperOfficeDivider", -18, -10, x, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)

	# Side meeting rooms frame an open-plan workspace and the two stair approaches.
	_wall_z("UpperWestMeetingA", 2, 5.0, -13, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	_wall_z("UpperWestMeetingB", 7.4, 16.4, -13, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	_wall_z("UpperEastMeetingA", 2, 5.0, 13, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	_wall_z("UpperEastMeetingB", 7.4, 16.4, 13, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	# Deliberate overlap closes the two perpendicular meeting-room seams.
	_wall_x("UpperWestMeetingBack", -25, -12.75, 8.2, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)
	_wall_x("UpperEastMeetingBack", 12.75, 25, 8.2, UPPER_WALL_HEIGHT, SECOND_FLOOR_Y)

	_add_label("SECOND FLOOR", Vector3(0, SECOND_FLOOR_Y + 2.58, 2.12), Color(0.88, 0.7, 0.28))
	_add_label("OFFICES", Vector3(0, SECOND_FLOOR_Y + 2.58, -9.88), Color(0.82, 0.84, 0.86))


func _create_second_floor_props() -> void:
	# North private offices.
	for x in [-18.5, -6.2, 6.2, 18.5]:
		_add_prop(OfficeProp.Kind.DESK, Vector3(x, SECOND_FLOOR_Y + 0.1, -15.2), PI, "Upper Office Desk", Color(0.27, 0.15, 0.08))
		_add_prop(OfficeProp.Kind.CHAIR, Vector3(x, SECOND_FLOOR_Y + 0.1, -16.35), 0.0, "Upper Office Chair", Color(0.16, 0.2, 0.28))
		_add_prop(OfficeProp.Kind.MONITOR, Vector3(x, SECOND_FLOOR_Y + 1.0, -15.1), PI, "Upper Monitor")
		_add_prop(OfficeProp.Kind.CABINET, Vector3(x - 4.3, SECOND_FLOOR_Y + 0.1, -17.0), 0.0, "Upper Filing Cabinet")

	# Open office between the hall and stair landings.
	for row in range(2):
		for column in range(4):
			var x := -7.5 + column * 5.0
			var z := 4.0 + row * 3.0
			_add_prop(OfficeProp.Kind.DESK, Vector3(x, SECOND_FLOOR_Y + 0.1, z), 0.0, "Upper Cubicle Desk", Color(0.28, 0.19, 0.12))
			_add_prop(OfficeProp.Kind.CHAIR, Vector3(x, SECOND_FLOOR_Y + 0.1, z + 1.05), 0.0, "Upper Office Chair")
			_add_prop(OfficeProp.Kind.MONITOR, Vector3(x, SECOND_FLOOR_Y + 1.0, z - 0.12), 0.0, "Upper Monitor")
			_add_prop(OfficeProp.Kind.CUBICLE_DIVIDER, Vector3(x, SECOND_FLOOR_Y + 0.1, z - 0.9), 0.0, "Upper Cubicle Wall", Color(0.24, 0.34, 0.38))

	# Meeting rooms and south lounge areas remain clear of the stair apertures.
	for x in [-19.0, 19.0]:
		_add_prop(OfficeProp.Kind.CONFERENCE_TABLE, Vector3(x, SECOND_FLOOR_Y + 0.1, 5.0), 0.0, "Upper Meeting Table", Color(0.31, 0.17, 0.08))
		for chair_x in [-1.6, 0.0, 1.6]:
			_add_prop(OfficeProp.Kind.CHAIR, Vector3(x + chair_x, SECOND_FLOOR_Y + 0.1, 3.75), 0.0, "Meeting Chair")
			_add_prop(OfficeProp.Kind.CHAIR, Vector3(x + chair_x, SECOND_FLOOR_Y + 0.1, 6.25), PI, "Meeting Chair")
		_add_prop(OfficeProp.Kind.WHITEBOARD, Vector3(x, SECOND_FLOOR_Y + 0.85, 7.9), 0.0, "Upper Whiteboard")

	_add_prop(OfficeProp.Kind.COUCH, Vector3(0, SECOND_FLOOR_Y + 0.1, 13.4), 0.0, "Upper Lounge Couch", Color(0.2, 0.32, 0.4))
	_add_prop(OfficeProp.Kind.WATER_COOLER, Vector3(-7.4, SECOND_FLOOR_Y + 0.1, 15.7), 0.0, "Upper Water Cooler")
	_add_prop(OfficeProp.Kind.COPY_MACHINE, Vector3(7.4, SECOND_FLOOR_Y + 0.1, 15.5), 0.0, "Upper Copy Machine")
	_add_prop(OfficeProp.Kind.PLANT, Vector3(-23.4, SECOND_FLOOR_Y + 0.1, 16.4), 0.0, "Upper Plant")
	_add_prop(OfficeProp.Kind.PLANT, Vector3(23.4, SECOND_FLOOR_Y + 0.1, 16.4), 0.0, "Upper Plant")


func _create_spawns() -> void:
	var positions := [
		Vector3(-5, 0.9, 9), Vector3(5, 0.9, 9),
		Vector3(-18, 0.9, -12), Vector3(18, 0.9, -12),
		Vector3(-20, SECOND_FLOOR_Y + 0.95, 12), Vector3(20, SECOND_FLOOR_Y + 0.95, 12),
		Vector3(-18, SECOND_FLOOR_Y + 0.95, -12), Vector3(18, SECOND_FLOOR_Y + 0.95, -12),
	]
	for index in positions.size():
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % (index + 1)
		marker.position = positions[index]
		marker.add_to_group("player_spawn")
		add_child(marker)


func _create_lighting() -> void:
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color(0.16, 0.17, 0.18)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color(0.72, 0.7, 0.64)
	settings.ambient_light_energy = 0.45
	environment.environment = settings
	add_child(environment)
	for floor_y in [0.0, SECOND_FLOOR_Y]:
		for x in [-18.0, -6.0, 6.0, 18.0]:
			for z in [-13.0, -5.0, 4.0, 13.0]:
				_add_ceiling_light(Vector3(x, floor_y + 3.15, z))
	# Stairwell lights bridge the two floor grids and prevent dark landings.
	for x in [-11.0, 11.0]:
		for y in [1.75, SECOND_FLOOR_Y + 1.75]:
			var stair_light := OmniLight3D.new()
			stair_light.name = "StairwellLight"
			stair_light.position = Vector3(x, y, 12.3)
			stair_light.light_color = Color(1.0, 0.9, 0.72)
			stair_light.light_energy = 1.2
			stair_light.omni_range = 5.2
			stair_light.shadow_enabled = false
			add_child(stair_light)


func _add_prop(prop_kind: OfficeProp.Kind, prop_position: Vector3, yaw := 0.0, prop_name := "Office Prop", color := Color(0.12, 0.16, 0.22)) -> OfficeProp:
	prop_serial += 1
	var prop := OfficePropScript.new() as OfficeProp
	prop.name = "Prop%03d_%s" % [prop_serial, prop_name.replace(" ", "")]
	prop.kind = prop_kind
	prop.display_name = prop_name
	prop.accent_color = color
	prop.position = prop_position
	prop.rotation.y = yaw
	add_child(prop)
	return prop


func _wall_x(wall_name: String, x1: float, x2: float, z: float, height := WALL_HEIGHT, base_y := 0.0) -> void:
	_add_static_box(wall_name, Vector3((x1 + x2) * 0.5, base_y + height * 0.5, z), Vector3(absf(x2 - x1), height, WALL_THICKNESS), wall_material)


func _wall_z(wall_name: String, z1: float, z2: float, x: float, height := WALL_HEIGHT, base_y := 0.0) -> void:
	_add_static_box(wall_name, Vector3(x, base_y + height * 0.5, (z1 + z2) * 0.5), Vector3(WALL_THICKNESS, height, absf(z2 - z1)), wall_material)


func _create_office_fronts(prefix: String, base_y: float, height: float) -> void:
	var centers := [-18.5, -6.2, 6.2, 18.5]
	var boundaries := [-25.0, -12.4, 0.0, 12.4, 25.0]
	for index in centers.size():
		var center: float = centers[index]
		_wall_x("%sL" % prefix, boundaries[index], center - 1.1, -10, height, base_y)
		_wall_x("%sR" % prefix, center + 1.1, boundaries[index + 1], -10, height, base_y)


func _add_stair_ramp(ramp_name: String, x: float) -> void:
	var run := 7.2
	var rise := SECOND_FLOOR_Y
	var angle := atan(rise / run)
	var body := StaticBody3D.new()
	body.name = ramp_name
	body.position = Vector3(x, rise * 0.5 + 0.02, 12.4)
	body.rotation.x = angle
	body.add_to_group("stair_ramp")
	body.set_meta("audio_surface", "stairs")
	add_child(body)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.62, 0.16, sqrt(run * run + rise * rise))
	collision.shape = shape
	body.add_child(collision)


func _add_sloped_stair_rails(side: String, x: float) -> void:
	var run := 7.2
	var rise := SECOND_FLOOR_Y
	var angle := atan(rise / run)
	for rail_x in [x - 1.45, x + 1.45]:
		var rail := StaticBody3D.new()
		rail.name = "%sSlopedRail" % side
		rail.position = Vector3(rail_x, rise * 0.5 + 0.9, 12.4)
		rail.rotation.x = angle
		add_child(rail)
		var mesh_instance := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.1, 0.12, sqrt(run * run + rise * rise))
		mesh.material = stair_material
		mesh_instance.mesh = mesh
		rail.add_child(mesh_instance)
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = mesh.size
		collision.shape = shape
		rail.add_child(collision)


func _add_ceiling_light(light_position: Vector3) -> void:
	_add_prop(OfficeProp.Kind.FLUORESCENT_FIXTURE, light_position, 0.0, "Fluorescent Fixture", Color(0.42, 0.44, 0.46))


func _add_static_box(box_name: String, box_position: Vector3, box_size: Vector3, material: Material, collide := true) -> Node3D:
	var body: Node3D = StaticBody3D.new() if collide else Node3D.new()
	body.name = box_name
	body.position = box_position
	if box_name == "BathroomFloor":
		body.set_meta("audio_surface", "tile")
	elif box_name == "BreakRoomFloor":
		body.set_meta("audio_surface", "wood")
	elif box_name.contains("Floor") or box_name.contains("Slab"):
		body.set_meta("audio_surface", "carpet")
	add_child(body)
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh.material = material
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance)
	if collide:
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box_size
		collision.shape = shape
		body.add_child(collision)
	return body


func _add_label(text: String, label_position: Vector3, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = label_position
	label.modulate = color
	label.font_size = 48
	label.outline_size = 8
	add_child(label)


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var value := StandardMaterial3D.new()
	value.albedo_color = color
	value.roughness = roughness
	return value
