class_name RumbleArena
extends Node3D
## Standalone office. Public positions are world-space feet/support positions.
## Instantiate at identity before actors; pickups belong to the main scene.

const SECOND_FLOOR_Y: float = 3.6
const ROOF_Y := 7.16
const WORKSTATION_AIR := AABB(Vector3(-12.8, 0.04, -5.8), Vector3(25.6, 3.24, 12.6))
const OFFICE_AIR := AABB(Vector3(-24.85, 0.04, -17.85), Vector3(49.7, 7.02, 35.7))
const HELIPAD_CENTER := Vector3(-19, ROOF_Y, 2)
const ROOF_TILE := Vector3(5, 0.18, 6)
var roof_panels: Array[StaticBody3D] = []
const GROUNDS_Y := -2.7
const SAW_SITE := Vector3(7, GROUNDS_Y + 0.20, 32)
const BLOWER_SITE := Vector3(5.2, GROUNDS_Y + 0.2, 32)
var yard_trees: Array[StaticBody3D] = []
var felled_mask := 0
const GROUNDS_LIMIT := Vector2(42, 43)
const STAIRWELL_ENTRY := Vector3(-20.4, GROUNDS_Y + 0.06, -22.5)
const STAIRWELL_RETURN := Vector3(-22.83, GROUNDS_Y + 1.1, -22.5)
const CHAIR_SITES := [Vector3(-34, GROUNDS_Y, -11), Vector3(-35, GROUNDS_Y, 11),
	Vector3(-31, GROUNDS_Y, 21), Vector3(-29, GROUNDS_Y, -25)]
const ACTOR_HEIGHT: float = 1.7
const ACTOR_RADIUS: float = 0.35
const CREAM: Color = Color("d8d0bd")
const PETROL: Color = Color("444940")
const ORANGE: Color = Color("ae9163")
const INK: Color = Color("302e2a")
const WOOD: Color = Color("#6a3e27")
const MINT: Color = Color("969786")
const FLOOR: Color = Color("ddd6c4")
const TILE_FLOOR: Color = Color("92938a")
const TILE_WALL: Color = Color("bdbbb0")
const CEILING := Color("b9b5a9")
const DISCO_TILE := Color("21152e")
const HELIPAD_LIGHT := Color("ffce7a")
const Catalog = preload("res://remake/weapon_catalog.gd")
const Yard = preload("res://remake/grounds_finishes.gd")
const DiscoShader = preload("res://remake/disco_tiles.gdshader")
# Unique batch keys for the finishes in the ground-floor Accounts bay.
const BAY_CARPET := Color("#756969")
const BAY_PAPER := Color("#704248")
const BAY_WOOL := Color("#716d56")
const BAY_WOOD := WOOD
const BAY_FINISHES := {
	BAY_CARPET: preload("res://assets/office/carpet.png"),
	BAY_PAPER: preload("res://assets/office/paper.png"),
	BAY_WOOL: preload("res://assets/office/partition.png"),
	BAY_WOOD: preload("res://assets/office/walnut.png"),
}

var spawn_points: Array[Vector3] = []
var workstation_chairs: Array[Vector3] = []
var workstation_desks: Array[int] = []
var workstation_monitors: Array[int] = []
var workstation_keyboards: Array[int] = []
var pickup_spawns: Array[Dictionary] = []
var navigation_ready: bool = false
var _graph: AStar3D = AStar3D.new()
var _grid: Dictionary[Vector3i, int] = {}
var _stairs: Array[PackedInt64Array] = []
var _materials: Dictionary[Color, StandardMaterial3D] = {}
var _batches: Dictionary[Color, Array] = {}
var _disco_material: ShaderMaterial
var _workstation_environment: Environment
var _workstation_fog: FogVolume
var _office_fire: MultiMeshInstance3D
var _fire_material: ShaderMaterial
var _capsule: CapsuleShape3D = CapsuleShape3D.new()
var _excluded: Array[RID] = []
var _contact_shadows: Array[Transform3D] = []
var _tile_overlays: Array[AABB] = []
var _furnishing_bounds: Array[AABB] = []
var _navigation_bounds: Array[AABB] = []
var _map_boxes: Array[Dictionary] = []
var _tracked_pickups: Dictionary[int, WeakRef] = {}
var roof_door_sites: Array[Dictionary] = []
var key_sites: PackedVector3Array = []
var exterior_panels: Array[StaticBody3D] = []
var map_id := "office"
var annex_layout: Variant = null
var annex_structure: Variant = null
const ANNEX_HALF_SIZE := Vector2i(22, 17)
const ANNEX_ATRIUM := Vector2(20, 18)
const ANNEX_ROOM_WALL := 14.0
const ANNEX_END_WALL := 13.0
const ANNEX_SKYLIGHT := Vector2(27.8, 33.8)
const ANNEX_HEIGHT := 10.4
const ANNEX_STAIRS := [
	[Vector2(-12, 10), Vector2(-12, 2)], [Vector2(8, -11), Vector2(0, -11)],
	[Vector2(12, -10), Vector2(12, -2)], [Vector2(-8, 11), Vector2(0, 11)],
]
const ANNEX_LEGACY_STAIRS := [
	[Vector2(-11, -14), Vector2(-11, -6)], [Vector2(-11, 14), Vector2(-11, 6)],
	[Vector2(11, -14), Vector2(11, -6)], [Vector2(11, 14), Vector2(11, 6)],
]
const ANNEX_STAIR_WIDTH := 2.6
const ANNEX_PARAPET_HEIGHT := 0.84
const ANNEX_STEEL := Color("36494e")
const ANNEX_STONE := Color("dae3df")
const ANNEX_WEST_ROOMS := ["Executive Suite", "Operations", "Production", "Conference"]
const ANNEX_EAST_ROOMS := ["Director's Office", "Client Services", "Accounts", "Boardroom"]
const ANNEX_NORTH_ROOMS := ["Records", "Project Room", "Copy Center"]
const ANNEX_SOUTH_ROOMS := ["Staff Kitchen", "Meeting Room", "File Room"]
const ANNEX_WEST_DOORS := [-12.5, -4.5, 1.25, 12.5]
const ANNEX_EAST_DOORS := [-12.5, -1.25, 4.5, 12.5]
const ANNEX_NORTH_DOORS := [-8.0, -3.5, 12.0]
const ANNEX_SOUTH_DOORS := [-12.0, 3.5, 8.0]
const ANNEX_LEGACY_DOORS := [-12.5, -4.5, 4.5, 12.5]


func _ready() -> void:
	_capsule.radius = ACTOR_RADIUS
	_capsule.height = ACTOR_HEIGHT
	if map_id == "annex":
		_build_annex()
	else:
		_build_shell()
		for floor_index in range(2):
			_build_department_floor(float(floor_index) * SECOND_FLOOR_Y, floor_index)
		_build_stairs()
		_build_grounds()
		_build_roof_stairwell()
		_build_helipad()
		_build_objective_sites()
		# Four additional combat starts for larger lobbies.
		for y in [0.0, SECOND_FLOOR_Y]:
			for p in [Vector3(-5, y, 9), Vector3(5, y, 9), Vector3(-18, y, -12), Vector3(18, y, -12),
					Vector3(-7, y, -8), Vector3(7, y, -8)]:
				spawn_points.append(to_global(p))
	_build_lighting()
	if DisplayServer.get_name() != "headless":
		_build_office_fire()
	_flush_art()
	# Physics servers must see all collision shapes before clearance queries.
	get_tree().physics_frame.connect(_wait_for_navigation, CONNECT_ONE_SHOT)


func _wait_for_navigation() -> void:
	get_tree().physics_frame.connect(_finish_navigation, CONNECT_ONE_SHOT)


func _finish_navigation() -> void:
	_build_navigation()
	if "--validate-rumble-arena" in OS.get_cmdline_user_args():
		var valid: bool = validate_navigation()
		print("RumbleArena: navigation=%s nodes=%d pickups=%d spawns=%d" % [valid, _graph.get_point_count(), pickup_spawns.size(), spawn_points.size()])
		get_tree().quit(0 if valid else 1)


static func annex_defaults() -> Array:
	var layout: Array = []
	# Start with the saved west-side desk rows and partitions. The southern
	# corner desks move into Accounts to make room for the two meeting rooms.
	for z: float in [-14.5, -10.5, -7.5, -4.5, -1.5, 1.5, 7.0]:
		_annex_fixture(layout, "workstation", -20.5, z, -PI / 2 if z != 7.0 else 0.0)
	for z: float in [-15.5, -3.0, 4.2, 7.0]:
		_annex_fixture(layout, "workstation", -15.5, z, PI / 2)
	for x: float in [-20.5, -15.5]:
		for z: float in ([-6.0, -3.0, 3.0, 5.5] if x < -18 else [3.0, 5.5]):
			_annex_fixture(layout, "cubicle_panel", x, z)
	for z: float in [-14.5, -10.5, -7.0, -4.5, 1.0, 4.5, 7.0]:
		_annex_fixture(layout, "workstation", 19.75, z, PI / 2)
	for z: float in [-6.5, -3.2, 4.5, 7.0]:
		_annex_fixture(layout, "workstation", 15.5, z, -PI / 2)
	for z: float in [-5.8, -3.2, 2.8, 5.8]:
		_annex_fixture(layout, "cubicle_panel", 20.35, z)
	for z: float in [-4.9, 5.8]:
		_annex_fixture(layout, "cubicle_panel", 15.5, z)
	_annex_fixture(layout, "cubicle_panel", -17.5, -15, PI / 2)
	_annex_fixture(layout, "couch", -15.5, -9.6)
	_annex_fixture(layout, "copier", -15, -7.5)
	_annex_fixture(layout, "water_cooler", -18, 4)
	_annex_fixture(layout, "copier", 21.1, -2, PI / 2)
	_annex_fixture(layout, "water_cooler", 21.1, 2)
	_annex_fixture(layout, "plant", 18, -4.5)
	_annex_fixture(layout, "cabinet", -21.1, -16.2)
	_annex_fixture(layout, "couch", 20, -16)
	_annex_fixture(layout, "lamp", 21, -13)

	# Boardroom and conference furniture are loose, including the paired tables.
	for side: float in [-1.0, 1.0]:
		var x := side * 18.0
		for offset: float in ([-1.05, 1.05] if side > 0.0 else [0.0]):
			_annex_fixture(layout, "table", x + offset, 13.5)
			for z: float in [12.3, 14.7]:
				_annex_fixture(layout, "chair", x + offset, z, PI if z < 13.5 else 0.0)
		_annex_fixture(layout, "whiteboard", x, 16.3, PI)
		_annex_fixture(layout, "cabinet", side * 21.1, 10.0, side * PI / 2)

	# Compact north/south rooms, with furniture against the back and side walls.
	for side: float in [-1.0, 1.0]:
		var z := side * 15.4
		_annex_fixture(layout, "table", 0, z)
		for x: float in [-1.6, 1.6]:
			_annex_fixture(layout, "chair", x, z, -signf(x) * PI / 2)
		_annex_fixture(layout, "whiteboard", 3.5, side * 16.4)
		_annex_fixture(layout, "cabinet", -side * 10.7, side * 16.1)
		_annex_fixture(layout, "cabinet", -side * 8.6, side * 16.1)
		_annex_fixture(layout, "plant", -side * 6.1, side * 14.1)
		_annex_fixture(layout, "bin", side * 5.8, side * 14.1)
	_annex_fixture(layout, "copier", 8.5, -16)
	_annex_fixture(layout, "cabinet", 10, -16)
	_annex_fixture(layout, "fridge", -11, 16)
	_annex_fixture(layout, "water_cooler", -8, 16)
	_annex_fixture(layout, "table", -7.2, 15)

	# Reception in the north, paired lounge islands in the middle, and a
	# southern touch-down table. Keep the perimeter and cross-aisles clear.
	_annex_fixture(layout, "workstation", -2.7, -6.5, PI)
	_annex_fixture(layout, "plant", -4.3, -6.5)
	_annex_fixture(layout, "table", 3.5, 6.5)
	_annex_fixture(layout, "whiteboard", 5, 7.0, PI / 2)
	for side: float in [-1.0, 1.0]:
		_annex_fixture(layout, "couch", side * 3.4, 0, side * PI / 2)
		_annex_fixture(layout, "table", side * 5.25, side * 0.4, PI / 2)
		_annex_fixture(layout, "chair", side * 5.25, side * 2.1)
		_annex_fixture(layout, "chair", side * 3.5, 6.5, PI / 2)
		_annex_fixture(layout, "bin", side * 8.2, side * 2.5)
		for z: float in [-8.0, 3.5, 8.0]:
			_annex_fixture(layout, "plant", side * 6.65, z)
		_annex_fixture(layout, "plant", side * 12.95, side * 12.15, 0, SECOND_FLOOR_Y)
		_annex_fixture(layout, "table", side * 12.8, side * 7, PI / 2, SECOND_FLOOR_Y)
		_annex_fixture(layout, "table", side * 5, side * 12.1, 0, SECOND_FLOOR_Y)
		_annex_fixture(layout, "combat_spawn", side * 11, side * 4, 0, SECOND_FLOOR_Y)
	for spawn: Vector2 in [
		Vector2(-6, -11), Vector2(5, -7), Vector2(-5, 2), Vector2(5, -4),
		Vector2(-5, 7), Vector2(5, 10), Vector2(-17, -10.5), Vector2(-17.8, 11),
		Vector2(18, -10.5), Vector2(18, 10),
	]:
		_annex_fixture(layout, "combat_spawn", spawn.x, spawn.y)
	return layout


static func _annex_fixture(layout: Array, kind: String, x: float, z: float, yaw := 0.0, y := 0.0) -> void:
	layout.append({"kind": kind, "position": Vector3(x, y, z), "yaw": yaw})


static func _annex_box(kind: String, at: Vector3, size: Vector3) -> Dictionary:
	return {"kind": kind, "position": at, "size": size}


static func _annex_wall(a: Vector3, b: Vector3, height: float, kind := "wall") -> Dictionary:
	var span := (b - a).abs()
	return _annex_box(kind, (a + b) * 0.5 + Vector3.UP * height * 0.5,
		Vector3(maxf(span.x, 0.18), height, maxf(span.z, 0.18)))


static func annex_architecture() -> Array[Dictionary]:
	var pieces: Array[Dictionary] = []
	for side: float in [-1.0, 1.0]:
		pieces.append(_annex_wall(Vector3(-22, 0, side * 17), Vector3(22, 0, side * 17), ANNEX_HEIGHT))
		pieces.append(_annex_wall(Vector3(side * 22, 0, -17), Vector3(side * 22, 0, 17), 3.6))
		pieces.append(_annex_box("office roof", Vector3(side * 18, 3.38, 0), Vector3(8, 0.2, 34)))
		pieces.append(_annex_box("office roof", Vector3(0, 3.38, side * 15), Vector3(28, 0.2, 4)))
		_annex_front(pieces, true, side * ANNEX_ROOM_WALL, -17, 17,
			ANNEX_WEST_DOORS if side < 0.0 else ANNEX_EAST_DOORS)
		_annex_front(pieces, false, side * ANNEX_END_WALL, -14, 14,
			ANNEX_NORTH_DOORS if side < 0.0 else ANNEX_SOUTH_DOORS)
		for z: float in [-8.5, 0.0, 8.5]:
			# Retain the saved through-doors between rooms on the long sides.
			pieces.append(_annex_wall(Vector3(side * 14, 0, z), Vector3(side * 17, 0, z), 3.28))
			pieces.append(_annex_wall(Vector3(side * 19.5, 0, z), Vector3(side * 22, 0, z), 3.28))
			pieces.append(_annex_box("door", Vector3(side * 18.25, 0, z), Vector3(2.5, 0.03, 0.55)))
		for x: float in [-5.0, 5.0]:
			pieces.append(_annex_wall(Vector3(x, 0, side * 13), Vector3(x, 0, side * 17), 3.28))

		# Two slabs meet flush at the bend. Stairs join the short end faces;
		# the two long segments overlooking the void never need a gap.
		pieces.append(_annex_box("gallery", Vector3(side * 12, 3.48, side * 5.5), Vector3(4, 0.24, 15)))
		pieces.append(_annex_box("gallery", Vector3(side * 5, 3.48, side * 11), Vector3(10, 0.24, 4)))
		_annex_parapet(pieces, Vector2(side * 10, -side * 2), Vector2(side * 10, side * 9))
		_annex_parapet(pieces, Vector2(side * 10, side * 9), Vector2(0, side * 9))
		var shoulder := ANNEX_STAIR_WIDTH * 0.5
		for end: float in [-1.0, 1.0]:
			_annex_parapet(pieces, Vector2(side * 12 + end * shoulder, -side * 2), Vector2(side * 12 + end * 2, -side * 2))
			_annex_parapet(pieces, Vector2(0, side * 11 + end * shoulder), Vector2(0, side * 11 + end * 2))
	# Divide the northwest suite into a private office and a staffed entry.
	pieces.append(_annex_wall(Vector3(-18.65, 0, -17), Vector3(-18.65, 0, -13.65), 3.28))
	pieces.append(_annex_wall(Vector3(-18.65, 0, -11.35), Vector3(-18.65, 0, -9.75), 3.28))
	return pieces


static func _annex_front(pieces: Array[Dictionary], along_z: bool, line: float, first: float, last: float, doors: Array) -> void:
	var start := first
	for center: float in doors:
		var a := center - 1.25
		var b := center + 1.25
		pieces.append(_annex_wall(_annex_at_line(along_z, line, start), _annex_at_line(along_z, line, a), ANNEX_HEIGHT))
		pieces.append(_annex_wall(_annex_at_line(along_z, line, a, 2.65), _annex_at_line(along_z, line, b, 2.65), ANNEX_HEIGHT - 2.65))
		var threshold := Vector3(0.55, 0.03, 2.5) if along_z else Vector3(2.5, 0.03, 0.55)
		pieces.append(_annex_box("door", _annex_at_line(along_z, line, center), threshold))
		start = b
	pieces.append(_annex_wall(_annex_at_line(along_z, line, start), _annex_at_line(along_z, line, last), ANNEX_HEIGHT))


static func _annex_at_line(along_z: bool, line: float, at: float, y := 0.0) -> Vector3:
	return Vector3(line, y, at) if along_z else Vector3(at, y, line)


static func _annex_parapet(pieces: Array[Dictionary], a: Vector2, b: Vector2) -> void:
	pieces.append(_annex_wall(Vector3(a.x, SECOND_FLOOR_Y, a.y), Vector3(b.x, SECOND_FLOOR_Y, b.y), ANNEX_PARAPET_HEIGHT, "parapet"))


static func annex_stairs(structure: Array) -> Array:
	# Gallery slabs were never editable; their footprint identifies older saves.
	for piece: Dictionary in structure:
		if piece.kind == "gallery" and is_equal_approx(piece.size.x, 5.5):
			return ANNEX_LEGACY_STAIRS
	return ANNEX_STAIRS


static func annex_on_gallery(at: Vector2, structure: Array) -> bool:
	for piece: Dictionary in structure:
		if piece.kind != "gallery":
			continue
		var half := Vector2(piece.size.x, piece.size.z) * 0.5
		var delta := (at - Vector2(piece.position.x, piece.position.z)).abs()
		if delta.x <= half.x and delta.y <= half.y:
			return true
	return false


static func annex_legacy_architecture() -> Array[Dictionary]:
	var pieces: Array[Dictionary] = []
	var outer_x := float(ANNEX_HALF_SIZE.x)
	var outer_z := float(ANNEX_HALF_SIZE.y)
	var stair_x := 11.0
	for side: float in [-1.0, 1.0]:
		pieces.append(_annex_wall(Vector3(-outer_x, 0, side * outer_z), Vector3(outer_x, 0, side * outer_z), ANNEX_HEIGHT))
		pieces.append(_annex_wall(Vector3(side * outer_x, 0, -outer_z), Vector3(side * outer_x, 0, outer_z), 3.6))
		pieces.append(_annex_box("gallery", Vector3(side * 11.25, 3.48, 0), Vector3(5.5, 0.24, 12)))
		var roof_width := outer_x - ANNEX_ROOM_WALL
		pieces.append(_annex_box("office roof", Vector3(side * (outer_x - roof_width * 0.5), 3.38, 0),
			Vector3(roof_width, 0.20, outer_z * 2.0)))
		var last := -outer_z
		var x := side * ANNEX_ROOM_WALL
		for z: float in [-12.5, -4.5, 4.5, 12.5]:
			pieces.append(_annex_wall(Vector3(x, 0, last), Vector3(x, 0, z - 1.25), ANNEX_HEIGHT))
			pieces.append(_annex_wall(Vector3(x, 2.65, z - 1.25), Vector3(x, 2.65, z + 1.25), ANNEX_HEIGHT - 2.65))
			pieces.append(_annex_box("door", Vector3(x, 0, z), Vector3(0.55, 0.03, 2.5)))
			# An offset privacy screen faces the opening without cutting either route.
			pieces.append(_annex_wall(Vector3(side * 16.35, 0, z - 1.8), Vector3(side * 16.35, 0, z + 1.8), 3.28))
			last = z + 1.25
		pieces.append(_annex_wall(Vector3(x, 0, last), Vector3(x, 0, outer_z), ANNEX_HEIGHT))
		for z: float in [-8.5, 0, 8.5]:
			pieces.append(_annex_wall(Vector3(x, 0, z), Vector3(side * 17.0, 0, z), 3.28))
			pieces.append(_annex_wall(Vector3(side * 19.5, 0, z), Vector3(side * outer_x, 0, z), 3.28))
			pieces.append(_annex_box("door", Vector3(side * 18.25, 0, z), Vector3(2.5, 0.03, 0.55)))
		for z: float in [-4.8, 0, 4.8]:
			pieces.append(_annex_wall(Vector3(side * 8.52, SECOND_FLOOR_Y, z - 0.95),
				Vector3(side * 8.52, SECOND_FLOOR_Y, z + 0.95), 0.95, "rail"))
		for direction: float in [-1.0, 1.0]:
			# Screen off the ends except at the two stair openings.
			var z := direction * 6.0
			pieces.append(_annex_wall(Vector3(side * 8.5, SECOND_FLOOR_Y, z),
				Vector3(side * (stair_x - 1.39), SECOND_FLOOR_Y, z), 2.5))
			pieces.append(_annex_wall(Vector3(side * (stair_x + 1.39), SECOND_FLOOR_Y, z),
				Vector3(x, SECOND_FLOOR_Y, z), 2.5))
	return pieces


func _build_annex() -> void:
	_box(Vector3(0, -0.12, 0), Vector3(ANNEX_HALF_SIZE.x * 2, 0.24, ANNEX_HALF_SIZE.y * 2), FLOOR, true)
	_box(Vector3(0, 0.008, 0), Vector3(ANNEX_ATRIUM.x, 0.012, ANNEX_ATRIUM.y), ANNEX_STONE)
	_build_annex_skylight()
	var structure: Array = annex_architecture() if annex_structure == null else annex_structure
	var stairs := annex_stairs(structure)
	var legacy := stairs == ANNEX_LEGACY_STAIRS
	for piece: Dictionary in structure:
		match piece.kind:
			"door":
				_box(piece.position + Vector3.UP * 0.01, piece.size, ANNEX_STEEL)
			"rail":
				_box(piece.position, piece.size, ANNEX_STEEL, true)
			"wall", "parapet":
				_box(piece.position, piece.size, ANNEX_STONE, true)
				if piece.kind == "parapet":
					_box(piece.position + Vector3.UP * (piece.size.y * 0.5 - 0.025),
						Vector3(piece.size.x + 0.03, 0.05, piece.size.z + 0.03), ANNEX_STEEL)
			_:
				_box(piece.position, piece.size, FLOOR, true)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side * 9.9, 0.018, 0), Vector3(0.055, 0.009, 18.0), ANNEX_STEEL)
		_box(Vector3(0, 0.018, side * 8.9), Vector3(19.8, 0.009, 0.055), ANNEX_STEEL)
		var end_wall := 16.88 if legacy else 12.89
		_label("THE ATRIUM", Vector3(-side * 4, 5.3, side * end_wall), 83, ANNEX_STEEL, PI if side > 0 else 0.0)
		_box(Vector3(side * 18.01, 0.012, 0), Vector3(7.8, 0.012, 33.8), BAY_CARPET)
		var side_rooms := ANNEX_WEST_ROOMS if side < 0 else ANNEX_EAST_ROOMS
		var side_doors := ANNEX_WEST_DOORS if side < 0 else ANNEX_EAST_DOORS
		if legacy:
			side_doors = ANNEX_LEGACY_DOORS
		for i in side_doors.size():
			_label(side_rooms[i].to_upper() if not legacy else "OFFICE / %02d" % (i + 1),
				Vector3(side * 13.89, 2.90, side_doors[i]), 30, ANNEX_STEEL, -side * PI / 2)
		if not legacy:
			var end_rooms := ANNEX_NORTH_ROOMS if side < 0 else ANNEX_SOUTH_ROOMS
			var end_doors := ANNEX_NORTH_DOORS if side < 0 else ANNEX_SOUTH_DOORS
			_box(Vector3(0, 0.012, side * 15), Vector3(27.8, 0.012, 3.8), BAY_CARPET)
			for i in end_doors.size():
				_label(end_rooms[i].to_upper(), Vector3(end_doors[i], 2.90, side * 12.89),
					30, ANNEX_STEEL, PI if side > 0 else 0.0)
	for stair: Array in stairs:
		_build_annex_stair(stair[0], stair[1], legacy)
	var fixtures: Array = annex_defaults() if annex_layout == null else annex_layout
	for entry: Dictionary in fixtures:
		var at: Vector3 = entry.position
		var yaw: float = entry.yaw
		match entry.kind:
			"workstation":
				_desk(at, yaw, true)
			"combat_spawn":
				spawn_points.append(to_global(at))
			"filing_wall":
				var edge := Vector3.BACK.rotated(Vector3.UP, yaw) * 1.25
				_wall(at - edge, at + edge)
			_:
				_pickup(entry.kind, at, yaw)


func _build_annex_skylight() -> void:
	var size := Vector3(ANNEX_SKYLIGHT.x, 0.12, ANNEX_SKYLIGHT.y)
	var at := Vector3.UP * ANNEX_HEIGHT
	_box(at, size, Color.TRANSPARENT, true)
	var panes := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	panes.mesh = mesh
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_color = Color(0.59, 0.81, 0.87, 0.18)
	panes.material_override = glass
	panes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panes.position = at
	add_child(panes)
	for x: float in [-13.9, -9.0, -4.5, 0, 4.5, 9.0, 13.9]:
		_box(Vector3(x, ANNEX_HEIGHT - 0.13, 0), Vector3(0.14, 0.28, ANNEX_SKYLIGHT.y), ANNEX_STEEL)
	for z: float in [-16.9, -12, -8, -4, 0, 4, 8, 12, 16.9]:
		_box(Vector3(0, ANNEX_HEIGHT - 0.13, z), Vector3(ANNEX_SKYLIGHT.x, 0.28, 0.14), ANNEX_STEEL)


func _build_annex_stair(bottom: Vector2, top: Vector2, legacy: bool) -> void:
	var start := Vector3(bottom.x, 0, bottom.y)
	var finish := Vector3(top.x, SECOND_FLOOR_Y, top.y)
	var run := bottom.distance_to(top)
	var yaw := atan2(top.x - bottom.x, top.y - bottom.y)
	var across := Vector3.RIGHT.rotated(Vector3.UP, yaw)
	var points := PackedVector3Array()
	for dx: float in [-ANNEX_STAIR_WIDTH * 0.5, ANNEX_STAIR_WIDTH * 0.5]:
		var offset := across * dx
		points.append(start + offset + Vector3.DOWN * 0.14)
		points.append(Vector3(finish.x, -0.14, finish.z) + offset)
		points.append(finish + offset)
		points.append(start + offset)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	var forward := Vector3.BACK.rotated(Vector3.UP, yaw)
	var tread := run / 20.0
	for i in range(20):
		var at := start.lerp(finish, (float(i) + 0.5) / 20.0)
		var rise := float(i + 1) * SECOND_FLOOR_Y / 20.0
		_box(Vector3(at.x, rise * 0.5 - 0.02, at.z), Vector3(ANNEX_STAIR_WIDTH, rise, tread), PETROL, false, 0.0, yaw)
		_box(Vector3(at.x, rise - 0.014, at.z) - forward * (tread * 0.36),
			Vector3(ANNEX_STAIR_WIDTH, 0.02, 0.05), ORANGE, false, 0.0, yaw)
	var pitch := -atan2(SECOND_FLOOR_Y, run)
	for dx: float in [-1.39, 1.39]:
		var offset := across * dx
		var rail_height := 0.88 if legacy else ANNEX_PARAPET_HEIGHT
		_box(start.lerp(finish, 0.5) + offset + Vector3.UP * rail_height,
			Vector3(0.11, 0.075, start.distance_to(finish)), ANNEX_STEEL, true, pitch, yaw)
		for post in range(1, 8):
			_box(start.lerp(finish, float(post) / 8.0) + offset + Vector3.UP * rail_height * 0.5,
				Vector3(0.075, rail_height, 0.075), ANNEX_STEEL, true)


func power_tool_site(kind: String) -> Vector3:
	if map_id == "annex":
		return to_global(Vector3(-3.6, 0.12, 3.9) if kind == "chainsaw" else Vector3(3.6, 0.12, -3.9))
	return to_global(SAW_SITE if kind == "chainsaw" else BLOWER_SITE)


var _fixture_art: Node3D
var _fixture_faces: Dictionary = {}
var _fixture_materials: Dictionary = {}

# Capture the existing lettering and trim in arena coordinates, then attach
# them to the authored rigid body once the game instantiates its supplies.
func _fixture(kind: String, feet: Vector3, yaw := 0.0) -> int:
	var id := _pickup(kind, feet, yaw)
	_fixture_art = Node3D.new()
	add_child(_fixture_art)
	_fixture_faces[id] = _fixture_art
	return id


func _box(at: Vector3, size: Vector3, color: Color, solid: bool = false, tilt: float = 0.0, yaw: float = 0.0) -> void:
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tilt)
	if _fixture_art:
		var detail := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		detail.mesh = mesh
		if not _fixture_materials.has(color):
			var mat := StandardMaterial3D.new()
			mat.albedo_color = color
			_fixture_materials[color] = mat
		detail.material_override = _fixture_materials[color]
		detail.position = at
		_fixture_art.add_child(detail)
		return
	if color == TILE_FLOOR and not solid and size.y < 0.05:
		_tile_overlays.append(AABB(at - size * 0.5, size).grow(0.06))
	if color.a > 0.0:
		if not _batches.has(color):
			_batches[color] = []
		_batches[color].append(Transform3D(basis * Basis.from_scale(size), at))
	if solid:
		var map_size := size if is_zero_approx(sin(yaw)) else Vector3(size.z, size.y, size.x)
		_map_boxes.append({"position": at, "size": map_size})
		var bottom: float = at.y - size.y * 0.5
		if tilt == 0.0 and size.y >= 0.5 and size.y < 2.4 and (absf(bottom) < 0.01 or absf(bottom - SECOND_FLOOR_Y) < 0.01):
			_contact_shadows.append(Transform3D(Basis.IDENTITY.scaled(Vector3(size.x + 0.6, 1, size.z + 0.6)), Vector3(at.x, bottom + 0.041, at.z)))
		var body: StaticBody3D = StaticBody3D.new()
		if color in [FLOOR, CEILING, BAY_CARPET]:
			body.set_meta("impact_surface", "slab")
		elif color in [TILE_FLOOR, TILE_WALL]:
			body.set_meta("impact_surface", "ceramic")
		elif color == WOOD:
			body.set_meta("impact_surface", "wood")
		body.collision_layer = 1
		body.collision_mask = 0
		body.transform = Transform3D(basis, at)
		var collision: CollisionShape3D = CollisionShape3D.new()
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		body.add_child(collision)
		add_child(body)


func impact_surface(collider: Object, at: Vector3, normal: Vector3) -> String:
	var surface := str(collider.get_meta("impact_surface", "hard"))
	if surface != "slab":
		return surface
	if normal.y < 0.8:
		return "hard"
	for overlay in _tile_overlays:
		if overlay.has_point(to_local(at)):
			return "ceramic"
	return "carpet"


func _flush_art() -> void:
	for color: Color in _batches:
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.85
		if color == Color("fff9e5") or color == HELIPAD_LIGHT:
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = 1.6 if color == HELIPAD_LIGHT else 0.55
		_materials[color] = material
		var mesh: BoxMesh = BoxMesh.new()
		mesh.size = Vector3.ONE
		mesh.material = material
		if color == DISCO_TILE:
			_disco_material = ShaderMaterial.new()
			_disco_material.shader = DiscoShader
			mesh.material = _disco_material
		if color in Yard.MAPS:
			mesh.material = Yard.material(color, true)
		if color in BAY_FINISHES:
			# World-space UVs keep fibres and wallpaper at the same scale on
			# differently sized instances in this MultiMesh batch.
			material.albedo_color = Color.WHITE
			material.albedo_texture = BAY_FINISHES[color]
			material.uv1_triplanar = true
			material.uv1_world_triplanar = true
			material.uv1_scale = Vector3.ONE * (0.9 if color == BAY_CARPET else 1.8)
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if color in [FLOOR, TILE_FLOOR, TILE_WALL, CEILING]:
			# Derivative-filtered grout has no coplanar geometry and disappears
			# before it becomes a distant subpixel grid in either renderer.
			var floor_shader: Shader = Shader.new()
			floor_shader.code = """
shader_type spatial;
uniform vec4 tile_color : source_color = vec4(0.867, 0.839, 0.769, 1.0);
uniform vec2 tile_size = vec2(4.0);
uniform float grout_width = 0.012;
uniform float grout_contrast = 0.075;
uniform bool wall_tiles = false;
uniform bool office_slab = false;
uniform sampler2D carpet : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 world_position;
varying vec3 world_normal;
void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment() {
	vec2 surface = world_position.xz;
	if (wall_tiles) {
		surface = abs(world_normal.x) > 0.5 ? world_position.zy : world_position.xy;
	}
	vec2 cell = surface / tile_size;
	vec2 edge = abs(fract(cell + 0.5) - 0.5) * tile_size;
	vec2 aa = max(fwidth(surface), vec2(0.001));
	vec2 line = (vec2(1.0) - smoothstep(vec2(grout_width), vec2(grout_width) + aa, edge));
	line *= vec2(1.0) - smoothstep(tile_size * 0.12, tile_size * 0.4, aa);
	float fade = 1.0 - smoothstep(6.0, 18.0, distance(CAMERA_POSITION_WORLD, world_position));
	float grout = max(line.x, line.y) * fade * (wall_tiles ? 1.0 : step(0.9, abs(world_normal.y)));
	ALBEDO = tile_color.rgb * (1.0 - grout * grout_contrast);
	if (office_slab && world_normal.y > 0.9) {
		ALBEDO = texture(carpet, surface * 0.9).rgb;
	}
	if (office_slab && world_normal.y < -0.9) {
		ALBEDO *= 0.89 + texture(carpet, surface * 1.8).r * 0.45;
	}
	ROUGHNESS = wall_tiles ? 0.55 : 0.95;
	SPECULAR = 0.2;
}
"""
			var floor_material: ShaderMaterial = ShaderMaterial.new()
			floor_material.shader = floor_shader
			floor_material.set_shader_parameter("tile_color", color)
			if color in [FLOOR, CEILING]:
				floor_material.set_shader_parameter("office_slab", true)
				floor_material.set_shader_parameter("carpet", BAY_FINISHES[BAY_CARPET])
				floor_material.set_shader_parameter("tile_size", Vector2(1.2, 0.6))
				floor_material.set_shader_parameter("grout_width", 0.007)
				floor_material.set_shader_parameter("grout_contrast", 0.36)
			else:
				floor_material.set_shader_parameter("tile_size", Vector2(0.3, 0.15) if color == TILE_WALL else Vector2(0.6, 0.6))
				floor_material.set_shader_parameter("grout_width", 0.003)
				floor_material.set_shader_parameter("grout_contrast", 0.22)
				floor_material.set_shader_parameter("wall_tiles", color == TILE_WALL)
			mesh.material = floor_material
		var multimesh: MultiMesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		multimesh.instance_count = _batches[color].size()
		for i in range(multimesh.instance_count):
			multimesh.set_instance_transform(i, _batches[color][i])
		var instance: MultiMeshInstance3D = MultiMeshInstance3D.new()
		instance.multimesh = multimesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)
	_batches.clear()
	# A single transparent batch supplies soft grounding without shadow maps.
	# All planes sit above the highest carpet (0.029), never write depth, and
	# feather to zero rather than exposing hard overlapping polygon edges.
	var shadow_shader: Shader = Shader.new()
	shadow_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
void fragment() {
	vec2 edge = abs(UV * 2.0 - 1.0);
	float falloff = (1.0 - smoothstep(0.45, 1.0, edge.x)) * (1.0 - smoothstep(0.45, 1.0, edge.y));
	ALBEDO = vec3(0.055, 0.075, 0.075);
	ALPHA = falloff * 0.2;
}
"""
	var shadow_material: ShaderMaterial = ShaderMaterial.new()
	shadow_material.shader = shadow_shader
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2.ONE
	plane.material = shadow_material
	var shadows: MultiMesh = MultiMesh.new()
	shadows.transform_format = MultiMesh.TRANSFORM_3D
	shadows.mesh = plane
	shadows.instance_count = _contact_shadows.size()
	for i in range(_contact_shadows.size()):
		shadows.set_instance_transform(i, _contact_shadows[i])
	var shadow_instance: MultiMeshInstance3D = MultiMeshInstance3D.new()
	shadow_instance.name = "CoverContactShadows"
	shadow_instance.multimesh = shadows
	shadow_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow_instance)
	_contact_shadows.clear()


func _label(text: String, at: Vector3, size: int = 40, color: Color = CREAM, yaw: float = 0.0) -> void:
	var label: Label3D = Label3D.new()
	label.text = text
	label.position = at
	label.rotation.y = yaw
	label.font_size = size
	label.pixel_size = 0.008
	label.modulate = color
	label.outline_size = 0
	label.no_depth_test = false
	(_fixture_art if _fixture_art else self).add_child(label)


func _wall(a: Vector3, b: Vector3, height: float = 3.35) -> void:
	var delta: Vector3 = (b - a).abs()
	var at: Vector3 = (a + b) * 0.5
	var size: Vector3 = Vector3(maxf(delta.x, 0.18), height, maxf(delta.z, 0.18))
	var across := Vector3.BACK if delta.x > delta.z else Vector3.RIGHT
	_box(at + Vector3.UP * height * 0.5, size, BAY_PAPER if height >= 3 else TILE_WALL, true)
	_box(at + Vector3.UP * 0.52, Vector3(size.x, 1.04, size.z) + across * 0.025, BAY_WOOD if height >= 3 else TILE_WALL)
	_box(at + Vector3.UP * 1.07, Vector3(size.x, 0.055, size.z) + across * 0.04, WOOD)
	_box(at + Vector3.UP * 0.065, Vector3(size.x, 0.13, size.z) + across * 0.05, INK)


func _door(x: float, y: float, z: float, title: String) -> void:
	# Permanently open 2.4m portal: no swinging door can invalidate routes.
	for side in [-1.0, 1.0]:
		_box(Vector3(x + side * 1.22, y + 1.3, z), Vector3(0.12, 2.6, 0.3), ORANGE)
	_box(Vector3(x, y + 2.9, z), Vector3(2.5, 0.9, 0.2), PETROL, true)
	_label(title, Vector3(x, y + 2.88, z + 0.12), 30)
	_label(title, Vector3(x, y + 2.88, z - 0.12), 30, CREAM, PI)
	_box(Vector3(x, y + 0.012, z), Vector3(2.4, 0.016, 0.4), ORANGE)


func _poster(at: Vector3, heading: String, subline: String, accent: Color = ORANGE, yaw: float = 0.0) -> void:
	var facing: Basis = Basis(Vector3.UP, yaw)
	_fixture("poster", at - Vector3.UP*0.875, yaw)
	_box(at + facing * Vector3(0, 0, 0.05), Vector3(2.45, 1.6, 0.025), CREAM)
	_box(at + facing * Vector3(-1.08, 0, 0.075), Vector3(0.15, 1.6, 0.02), accent)
	_label(heading, at + facing * Vector3(0.08, 0.32, 0.09), 36, PETROL, yaw)
	_label(subline, at + facing * Vector3(0.08, -0.34, 0.09), 19, INK, yaw)
	_fixture_art = null


func _build_shell() -> void:
	_box(Vector3(0, -0.12, 0), Vector3(50, 0.24, 36), FLOOR, true)
	# Slab tops, ramp top and public upper feet all agree exactly at 3.6.
	_box(Vector3(0, 3.48, -5), Vector3(50, 0.24, 26), FLOOR, true)
	_box(Vector3(0, 3.48, 17.25), Vector3(50, 0.24, 1.5), FLOOR, true)
	for segment in [Vector3(-18.75, 12.5, 0), Vector3(0, 19, 0), Vector3(18.75, 12.5, 0)]:
		_box(Vector3(segment.x, 3.48, 12.25), Vector3(segment.y, 0.24, 8.5), FLOOR, true)
	for y in [0.0, SECOND_FLOOR_Y]:
		_facade(Vector3(-25, y, -18), Vector3(25, y, -18))
		if y == 0.0:
			_facade(Vector3(-25, y, 18), Vector3(6.5, y, 18))
			_facade(Vector3(9.7, y, 18), Vector3(25, y, 18))
			_box(Vector3(8.1, 3.16, 18), Vector3(3.2, 0.88, 0.18), PETROL, true)
		else:
			_facade(Vector3(-25, y, 18), Vector3(25, y, 18))
		_facade(Vector3(-25, y, -18), Vector3(-25, y, 18))
		_facade(Vector3(25, y, -18), Vector3(25, y, 18))
		_box(Vector3(0, y + 0.012, -8), Vector3(49, 0.012, 1.8), BAY_CARPET)
		_box(Vector3(0, y + 0.02, -7.2), Vector3(49, 0.012, 0.1), ORANGE)
		_box(Vector3(0, y + 0.012, 5.9), Vector3(24, 0.012, 1.1), BAY_CARPET)
	# Append after the facade so existing wall IDs remain stable in snapshots.
	for z in 6:
		for x in 10:
			var panel := StaticBody3D.new()
			panel.position = Vector3(-22.5 + 5*x, ROOF_Y - 0.09, -15 + 6*z)
			panel.collision_mask = 0
			panel.set_meta("exterior_panel", exterior_panels.size())
			panel.set_meta("impact_surface", "slab")
			add_child(panel)
			exterior_panels.append(panel)
			roof_panels.append(panel)
			var collision := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = ROOF_TILE
			collision.shape = shape
			panel.add_child(collision)
			_facade_trim(panel, Vector3.ZERO, ROOF_TILE, CEILING)
			_facade_trim(panel, Vector3.UP*0.094, Vector3(5,0.008,6), Yard.FELT)


func _plain_material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.85
		_materials[color] = material
	return _materials[color]


func _facade(a: Vector3, b: Vector3) -> void:
	var count := ceili(a.distance_to(b) / 5.0)
	var segment := (b - a) / float(count)
	var size := Vector3(maxf(segment.x, 0.18), 3.6, maxf(segment.z, 0.18))
	for i in count:
		var panel := StaticBody3D.new()
		panel.position = a + segment * (float(i) + 0.5)
		panel.collision_mask = 0
		panel.set_meta("exterior_panel", exterior_panels.size())
		add_child(panel)
		exterior_panels.append(panel)
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		collision.position.y = 1.8
		panel.add_child(collision)
		var across := Vector3.BACK if size.x > size.z else Vector3.RIGHT
		for section in [[1.8, size, BAY_PAPER], [0.52, Vector3(size.x, 1.04, size.z) + across * 0.02, BAY_WOOD],
				[1.07, Vector3(size.x, 0.06, size.z) + across * 0.035, WOOD]]:
			var part := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = section[1]
			mesh.material = _plain_material(section[2])
			if section[2] in BAY_FINISHES:
				mesh.material.albedo_color = Color.WHITE
				mesh.material.albedo_texture = BAY_FINISHES[section[2]]
				mesh.material.uv1_triplanar = true
				mesh.material.uv1_world_triplanar = true
				mesh.material.uv1_scale = Vector3.ONE * 1.8
			part.mesh = mesh
			part.position.y = section[0]
			panel.add_child(part)
		# Exterior skin is owned by this breachable panel, not the static batch.
		var outward := Vector3(signf(a.x),0,0) if size.x < size.z else Vector3(0,0,signf(a.z))
		var run := Vector3(outward.z,0,outward.x).abs()
		var span := maxf(size.x, size.z)
		_facade_trim(panel, outward*0.12+Vector3.UP*1.8, run*(span-0.035)+outward.abs()*0.035+Vector3.UP*3.55, Yard.CAST)
		_facade_trim(panel, outward*0.15+Vector3.UP*2.17, run*(span*0.81)+outward.abs()*0.04+Vector3.UP*1.34, INK)
		for side in [-1,1]:
			_facade_trim(panel, outward*0.18+run*span*0.194*side+Vector3.UP*2.19, run*(span*0.37)+outward.abs()*0.018+Vector3.UP*1.18, Yard.GLASS)


func _facade_trim(panel: Node3D, at: Vector3, size: Vector3, finish: Color) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	shape.material = Yard.material(finish, true)
	var art := MeshInstance3D.new()
	art.mesh = shape
	art.position = at
	panel.add_child(art)


func set_breaches(breached: PackedInt32Array) -> void:
	for panel in exterior_panels:
		var intact: bool = int(panel.get_meta("exterior_panel")) not in breached
		if panel.visible != intact:
			panel.visible = intact
			panel.collision_layer = 1 if intact else 0


func _build_grounds() -> void:
	var y := GROUNDS_Y
	# Set the distant buildings on soil below the playable turf. Otherwise
	# their bases silhouette against the sky underneath the perimeter rail.
	_box(Vector3(0,y-0.56,0),Vector3(350,0.12,350),Color("737667"))
	_box(Vector3(0, y - 0.2, 0), Vector3(86, 0.4, 88), Yard.LAWN, true)
	for slab in range(6):
		_box(Vector3(10.25, y+0.009, 30.9+slab*1.8), Vector3(3.88,0.018,1.77), Yard.CAST)
	for slab in range(4):
		_box(Vector3(8.1-slab*1.7, y+0.009, 32.65), Vector3(1.67,0.018,1.65), Yard.CAST)
	# Distant office park silhouettes are visual only.
	for side in [-1,1]:
		for i in range(8):
			var x := -118.0+i*32
			var h: float = 6.5+((i*7+side+8)%13)
			var z: float = side*(93.0+(i%3)*10)
			var width := 15.0+(i%4)*2
			_box(Vector3(x,y+h/2,z),Vector3(width,h,12),Color("82847c"))
			for floor_index in range(1,int(h/3.0)):
				_box(Vector3(x,y+floor_index*3,z-side*6.03),Vector3(width-1.3,0.77,0.06),Color("666f6c"))
			_box(Vector3(z,y+h/2,x),Vector3(12,h,width),Color("929087"))
	# End the foundation inside the slab, below the visible doorway thresholds.
	var foundation_top := -0.12
	var foundation_mid := (y + foundation_top) * 0.5
	for side in [-1.0, 1.0]:
		_box(Vector3(25 * side, foundation_mid, 0), Vector3(0.24, foundation_top - y, 36), INK, true)
		_box(Vector3(0, foundation_mid, 18 * side), Vector3(50, foundation_top - y, 0.24), INK, true)
		_box(Vector3(GROUNDS_LIMIT.x * side, 10, 0), Vector3(0.22, 26, 86), Color.TRANSPARENT, true)
		_box(Vector3(0, 10, GROUNDS_LIMIT.y * side), Vector3(84, 26, 0.22), Color.TRANSPARENT, true)
		for height in [0.23, 1.12]:
			_box(Vector3(GROUNDS_LIMIT.x * side, y + height, 0), Vector3(0.23, 0.13, 86), Yard.BOARD)
			_box(Vector3(0, y + height, GROUNDS_LIMIT.y * side), Vector3(84, 0.13, 0.23), Yard.BOARD)
		for at in range(-40, 41, 4):
			_box(Vector3(GROUNDS_LIMIT.x * side, y + 0.72, at), Vector3(0.24, 1.48, 0.22), PETROL)
			_box(Vector3(at, y + 0.72, GROUNDS_LIMIT.y * side), Vector3(0.22, 1.48, 0.24), PETROL)
	for site: Vector3 in CHAIR_SITES:
		var tree := site + Vector3(-1.9, 0, 0.8)
		_box(tree + Vector3.UP * 0.14, Vector3(0.5, 0.28, 0.5), Yard.BOARD, true)
		var trunk := StaticBody3D.new()
		trunk.set_meta("tree_index", yard_trees.size())
		trunk.set_meta("impact_surface", "wood")
		trunk.transform = Transform3D(Basis(Vector3.RIGHT, -PI/2), tree + Vector3.UP * 1.84)
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.52, 0.52, 3.1)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		trunk.add_child(collision)
		trunk.add_child(Catalog.make_model("felled_tree"))
		add_child(trunk)
		yard_trees.append(trunk)
	for at: Vector3 in [Vector3(-34, y, 1), Vector3(31, y, 8), Vector3(19, y, 33)]:
		_pickup("shrub", at)
	for at: Vector3 in [Vector3(-38, y, 7), Vector3(37, y, 20)]:
		_pickup("fence_board", at)
	for at: Vector3 in [Vector3(-0.9, y, 34), Vector3(5.8, y, 35.7), Vector3(-32, y, -5)]:
		_pickup("garden_rock", at)
	var fountain := Vector3(2.2, y, 34.5)
	_landscape_cylinder(fountain + Vector3.UP * 0.28, 2.35, 0.56, Yard.CAST, 24, true)
	_landscape_cylinder(fountain + Vector3.UP * 0.57, 2.16, 0.03, Color("465b59"), 32)
	for r in [0.81,1.07,1.49]:
		var ripple := TorusMesh.new()
		ripple.inner_radius = r
		ripple.outer_radius = r+0.026
		ripple.rings = 40
		ripple.ring_segments = 4
		ripple.material = Yard.material(Color("718581"))
		var art := MeshInstance3D.new()
		art.mesh = ripple
		art.position = fountain+Vector3.UP*0.59
		art.scale.y = 0.24
		add_child(art)
	_landscape_cylinder(fountain + Vector3.UP * 0.77, 0.3, 0.42, CREAM, 12)
	_landscape_cylinder(fountain + Vector3.UP * 1.06, 0.63, 0.16, CREAM, 12)
	_landscape_cylinder(fountain + Vector3.UP * 1.29, 0.045, 0.42, Color("99aba5"), 8)
	_build_main_entrance()


func _landscape_cylinder(at: Vector3, radius: float, height: float, color: Color, sides: int, solid := false) -> void:
	var mesh := CylinderMesh.new()
	mesh.height = height
	mesh.top_radius = radius * (0.78 if sides == 6 else 1.0)
	mesh.bottom_radius = radius
	mesh.radial_segments = sides
	mesh.material = Yard.material(color)
	var art := MeshInstance3D.new()
	art.mesh = mesh
	art.position = at
	add_child(art)
	if solid:
		var body := StaticBody3D.new()
		body.position = at
		var collision := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = height
		collision.shape = shape
		body.add_child(collision)
		add_child(body)


func _build_main_entrance() -> void:
	var y := GROUNDS_Y
	_box(Vector3(10.25, y + 0.018, 25), Vector3(10, 0.03, 14), TILE_FLOOR)
	_box(Vector3(10.25, 3.14, 24), Vector3(10, 0.22, 12), CREAM, true)
	for x in [5.25, 15.25]:
		_wall(Vector3(x, y, 18), Vector3(x, y, 30), 5.75)
	_wall(Vector3(5.25, y, 30), Vector3(8.3, y, 30), 5.75)
	_wall(Vector3(12.2, y, 30), Vector3(15.25, y, 30), 5.75)
	_box(Vector3(10.25, 1.82, 30), Vector3(3.9, 2.46, 0.25), Yard.ENAMEL, true)
	_box(Vector3(10.25, 1.16, 30.62), Vector3(5.2, 0.12, 1.35), Yard.ZINC)
	for x in [8.22,12.28]:
		_box(Vector3(x,y+1.58,30.16),Vector3(0.12,3.16,0.15),INK)
	for x in [6.77,13.73]:
		_box(Vector3(x,0.17,30.14),Vector3(3.01,5.66,0.05), Yard.CAST)
		_box(Vector3(x,-0.52,30.19),Vector3(2.35,1.66,0.07), INK)
		for dx in [-0.57,0.57]:
			_box(Vector3(x+dx,-0.48,30.235),Vector3(1.07,1.44,0.03), Yard.GLASS)
	for x in [5.12,15.38]:
		_box(Vector3(x,0.17,24),Vector3(0.05,5.66,12.2),Yard.CAST)
		for z in [20,24,28]:
			_box(Vector3(x+signf(x-10.25)*0.03,-0.52,z),Vector3(0.05,1.62,3.1),Yard.GLASS)
	_label("MAIN ENTRANCE", Vector3(10.25, 1.8, 30.16), 54, CREAM)
	_label("RECEPTION  /  L1 ↑", Vector3(10.25, 1.2, 29.84), 32, CREAM, PI)
	_pickup("cafe_counter", Vector3(12.9, y, 25.2))
	_box(Vector3(8.1, -0.12, 18.4), Vector3(3.2, 0.24, 0.8), FLOOR, true)
	_stair_flight(Vector3(8.1, y, 25.8), Vector3(8.1, 0, 18.8), 3.2)


func _stair_flight(start: Vector3, end: Vector3, width: float, tread_finish: Color = Yard.CAST) -> void:
	var along := Vector3(end.x - start.x, 0, end.z - start.z)
	var across := along.normalized().cross(Vector3.UP) * width * 0.5
	var body := StaticBody3D.new()
	body.collision_mask = 0
	var points := PackedVector3Array()
	for side in [-1.0, 1.0]:
		for at: Vector3 in [start, end, start - Vector3.UP * 0.2, Vector3(end.x, start.y - 0.2, end.z)]:
			points.append(at + across * side)
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	var steps := ceili((end.y - start.y) / 0.18)
	var size := Vector3(width, 0.18, along.length() / steps)
	if absf(along.x) > absf(along.z):
		size = Vector3(size.z, size.y, size.x)
	for index in steps:
		var at := start.lerp(end, (float(index) + 0.5) / float(steps))
		_box(at - Vector3.UP * 0.11, size, tread_finish)
		var edge := size
		edge.y = 0.016
		edge.x = 0.035 if absf(along.x) > 0 else size.x*0.98
		edge.z = 0.035 if absf(along.z) > 0 else size.z*0.98
		_box(at-Vector3.UP*0.018-along.normalized()*along.length()/steps*0.42, edge, Yard.MARK)


func _build_roof_stairwell() -> void:
	var z := STAIRWELL_ENTRY.z
	var x := -23.0
	var y := GROUNDS_Y + 0.02 # Keep the entry landing above the lawn and flush with the first flight.
	_box(Vector3(-20.7, y - 0.1, z), Vector3(4.6, 0.2, 3.6), DISCO_TILE, true)
	for flight in 3:
		var start := Vector3(x + 4.6, y, z)
		var end := Vector3(start.x + 8.0, lerpf(GROUNDS_Y, ROOF_Y, float(flight + 1) / 3.0), z)
		_stair_flight(start, end, 3.6, DISCO_TILE)
		for side in [-1,1]:
			# Handrail follows the continuous flight; its mounts remain visual.
			var rail := BoxMesh.new()
			rail.size = Vector3(start.distance_to(end),0.045,0.045)
			rail.material = Yard.material(Yard.ZINC)
			var art := MeshInstance3D.new()
			art.mesh = rail
			art.position = (start+end)*0.5+Vector3(0,0.9,1.67*side)
			art.rotation.z = atan2(end.y-start.y,end.x-start.x)
			add_child(art)
		_box(end + Vector3(2.3, -0.1, 0), Vector3(4.6, 0.2, 3.6), DISCO_TILE, true)
		for side in [-1.0, 1.0]:
			var wall_height := end.y - start.y + 3.3
			_box(Vector3(start.x + 4, start.y + wall_height * 0.5 - 0.15, z + side * 1.8), Vector3(8, wall_height, 0.18), DISCO_TILE, true)
			if flight != 2 or side == -1.0:
				_box(end + Vector3(2.3, 1.5, side * 1.8), Vector3(4.6, 3, 0.18), DISCO_TILE, true)
		x += 12.6
		y = end.y
	for side in [-1.0, 1.0]:
		_box(Vector3(-20.7, GROUNDS_Y + 1.5, z + side * 1.8), Vector3(4.6, 3, 0.18), DISCO_TILE, true)
	_box(Vector3(-23, GROUNDS_Y + 1.5, z), Vector3(0.18, 3, 3.6), DISCO_TILE, true)
	_box(Vector3(19.4, ROOF_Y + 0.65, z), Vector3(0.18, 1.3, 3.6), DISCO_TILE, true)
	_box(Vector3(17.1, ROOF_Y - 0.1, -19), Vector3(4.6, 0.2, 3.6), DISCO_TILE, true)
	for x_edge in [14.8, 19.4]:
		_box(Vector3(x_edge, ROOF_Y + 0.6, -19), Vector3(0.12, 1.2, 3.6), DISCO_TILE, true)


func set_disco_animation(active: bool) -> void:
	if _disco_material:
		_disco_material.set_shader_parameter("animate_tiles", active)


func _build_helipad() -> void:
	var center := HELIPAD_CENTER
	var paint := center + Vector3.UP * 0.05
	_pad_trim(center + Vector3.UP * 0.02, Vector3(11.6, 0.036, 21), Yard.CAST)
	_pad_trim(center + Vector3.UP * 0.038, Vector3(11.24, 0.018, 20.64), Color("3b4144"))
	_pad_trim(paint, Vector3(4.94, 0.008, 0.48), Yard.MARK)
	for side in [-1.0, 1.0]:
		_pad_trim(paint + Vector3(side * 2.72, 0, 0), Vector3(0.50, 0.008, 6.8), Yard.MARK)
		_pad_trim(paint + Vector3(side * 5.25, 0, 0), Vector3(0.15, 0.008, 19.6), Yard.MARK)
		_pad_trim(paint + Vector3(0, 0, side * 9.8), Vector3(10.5, 0.008, 0.15), Yard.MARK)
		for z in [-9.54, -4.78, 0.0, 4.78, 9.54]:
			_pad_trim(paint + Vector3(side * 5.45, 0.036, z), Vector3(0.18, 0.08, 0.28), HELIPAD_LIGHT)


func _pad_trim(at: Vector3, size: Vector3, color: Color) -> void:
	# Paint and lights must vanish with their supporting tile, even across seams.
	var bounds := AABB(at - size/2, size)
	for panel in roof_panels:
		var volume := AABB(panel.position - Vector3(2.5,1,3), Vector3(5,2,6))
		var clip := bounds.intersection(volume)
		if clip.has_volume():
			_facade_trim(panel, clip.get_center() - panel.position, clip.size, color)
			if color == HELIPAD_LIGHT:
				var art := panel.get_child(-1) as MeshInstance3D
				var mat: StandardMaterial3D = art.mesh.material.duplicate()
				mat.emission_enabled = true
				mat.emission = color
				mat.emission_energy_multiplier = 1.6
				art.material_override = mat


func _build_objective_sites() -> void:
	for y in [0.0, SECOND_FLOOR_Y]:
		for x in [-15.5, -4.2, 4.2, 15.5]:
			_roof_site("floor", Vector3(x, y + 0.075, -8.55), Basis(Vector3.RIGHT, -PI / 2), Vector3(x, y, -7.05))
		for x in [-22.0, -9.0, 2.7, 10.0, 22.0]:
			_roof_site("hallway", Vector3(x, y + 1.2, -9.87), Basis.IDENTITY, Vector3(x, y, -8.35))
		for x in [-8.4, -2.8, 2.8, 8.4]:
			_roof_site("cubicle", Vector3(x, y + 0.74, -2.46), Basis(Vector3.UP, PI), Vector3(x, y, -3.95), 0.55)
		for side in [-1.0, 1.0]:
			for z in [-8.0, 7.65]:
				_roof_site("wall", Vector3(side * 24.85, y + 1.2, z), Basis(Vector3.UP, -side * PI / 2), Vector3(side * 23.25, y, z))
		for at: Vector3 in [Vector3(-3.2, y, 7.6), Vector3(14.5, y, -8.05), Vector3(2.5, y, -13.8),
				Vector3(-14.5, y, -8.05), Vector3(-21.5, y, 9.5), Vector3(4.4, y, -7.7), Vector3(22.0, y, -7.8)]:
			key_sites.append(at)
	for height in [3.36, ROOF_Y - 0.18]:
		var floor_y := 0.0 if height < SECOND_FLOOR_Y else SECOND_FLOOR_Y
		for x in [-15.5, -3.25, 3.25, 15.5]:
			_roof_site("ceiling", Vector3(x, height - 0.075, -8.65), Basis(Vector3.RIGHT, PI / 2), Vector3(x, floor_y, -7.55))
	for x in [-11.0, 11.0]:
		for z in [11.6, 12.75, 13.6]:
			var approach_z: float = z + 1.65
			_roof_site("stairs", Vector3(x, (16.0 - z) * 0.45 + 0.0675, z),
				Basis(Vector3.RIGHT, -atan(1.0 / 0.45)), Vector3(x, (16.0 - approach_z) * 0.45, approach_z), 0.87)


func _roof_site(surface: String, at: Vector3, facing: Basis, approach: Vector3, scale_factor := 1.0) -> void:
	roof_door_sites.append({"surface": surface, "pose": Transform3D(facing, at), "approach": approach, "scale": scale_factor})


func _chart(at: Vector3, title: String, variant: int) -> void:
	_fixture("chart", at - Vector3.UP*0.9)
	_box(at + Vector3(0, 0, 0.03), Vector3(3.3, 1.7, 0.015), CREAM)
	_label(title, at + Vector3(0, 0.61, 0.047), 24, PETROL)
	_box(at + Vector3(0, 0.4, 0.045), Vector3(2.9, 0.015, 0.008), MINT)
	match variant % 4:
		0:
			_box(at + Vector3(0, -0.13, 0.05), Vector3(2.5, 0.025, 0.008), PETROL)
			for i in range(3):
				var dx: float = -1.05 + i * 1.05
				_box(at + Vector3(dx, -0.13, 0.055), Vector3(0.65, 0.35, 0.008), MINT if i < 2 else ORANGE)
				_label(["BRIEF", "REVIEW", "REPEAT"][i], at + Vector3(dx, -0.13, 0.065), 15, INK)
			_label("01 / DEFINE     02 / ALIGN     03 / DELIVER", at + Vector3(0, -0.58, 0.05), 14, INK)
		1:
			for i in range(6):
				var dx: float = -1.05 + (i % 3) * 1.05
				var h: float = 0.08 - floorf(i / 3.0) * 0.46
				_box(at + Vector3(dx, h, 0.05), Vector3(0.73, 0.27, 0.009), [PETROL, MINT, ORANGE, WOOD, INK, Color("8bb9c3")][i])
			_label("MATERIAL / COLOUR / TONE", at + Vector3(0, -0.68, 0.05), 14, INK)
		2:
			_box(at + Vector3(0, -0.59, 0.05), Vector3(2.65, 0.02, 0.008), INK)
			for i in range(5):
				var h: float = 0.2 + i * 0.13
				_box(at + Vector3(-1.05 + i * 0.52, -0.58 + h * 0.5, 0.05), Vector3(0.28, h, 0.01), PETROL if i < 4 else ORANGE)
				_box(at + Vector3(-1.1 + i * 0.55, 0.22, 0.055), Vector3(0.3, 0.013, 0.008), ORANGE)
			_label("Q1       Q2       Q3       Q4      TARGET", at + Vector3(0, -0.72, 0.05), 13, INK)
		3:
			_box(at + Vector3(0, -0.12, 0.05), Vector3(2.2, 0.025, 0.008), PETROL)
			_box(at + Vector3(0, 0.06, 0.05), Vector3(0.025, 0.35, 0.008), PETROL)
			_box(at + Vector3(0, 0.2, 0.055), Vector3(0.8, 0.24, 0.01), ORANGE)
			for dx in [-1.1, 0.0, 1.1]:
				_box(at + Vector3(dx, -0.29, 0.05), Vector3(0.025, 0.35, 0.008), PETROL)
				_box(at + Vector3(dx, -0.49, 0.055), Vector3(0.7, 0.24, 0.01), MINT)
			_label("ONE VISION / THREE APPROVALS", at + Vector3(0, -0.73, 0.05), 14, INK)
	_fixture_art = null


func _desk(at: Vector3, yaw: float = 0.0, workstation := false) -> int:
	var desk_id: int = _pickup("desk", at, yaw + PI)
	var facing: Basis = Basis(Vector3.UP, yaw)
	var monitor := _pickup("monitor", at + facing * Vector3(-0.08, 0, -0.17), yaw + PI, desk_id)
	if workstation:
		workstation_desks.append(desk_id)
		workstation_monitors.append(monitor)
		workstation_chairs.append(to_global(at + facing * Vector3(0, 0, 0.95)))
	var keyboard := _pickup("keyboard", at + facing * Vector3(0, 0, 0.25), yaw, desk_id)
	if workstation:
		workstation_keyboards.append(keyboard)
	_pickup("chair", at + facing * Vector3(0, 0, 0.95), yaw)
	return desk_id


func set_felled_mask(mask: int) -> void:
	if mask == felled_mask:
		return
	felled_mask = mask
	for i in yard_trees.size():
		var standing := (mask & (1 << i)) == 0
		yard_trees[i].visible = standing
		yard_trees[i].collision_layer = 1 if standing else 0


func _pickup(kind: String, at: Vector3, yaw: float = 0.0, support_id: int = -1) -> int:
	var id: int = pickup_spawns.size()
	var world_yaw: float = yaw + global_rotation.y
	var feet: Vector3 = to_global(at)
	var local_bounds: AABB = Catalog.assembly_bounds(kind, Catalog.component_ids(kind))
	feet.y -= local_bounds.position.y
	if support_id >= 0:
		feet.y = _furnishing_bounds[support_id].end.y - local_bounds.position.y
	pickup_spawns.append({"kind": kind, "position": feet, "yaw": world_yaw, "support_id": support_id})
	var shape_node: CollisionShape3D = Catalog.make_pickup_shape(kind)
	var size: Vector3 = (shape_node.shape as BoxShape3D).size
	var bounds: AABB = Transform3D(Basis(Vector3.UP, world_yaw), feet) * shape_node.transform * AABB(-size * 0.5, size)
	shape_node.free()
	_furnishing_bounds.append(bounds)
	if Catalog.FOOD.has(kind):
		return id
	# Reserve authored envelopes, not duplicate bodies. Include small chairs and
	# appliances so initial routes are valid with every actual prop instantiated.
	_navigation_bounds.append(AABB(bounds.position - Vector3(ACTOR_RADIUS, ACTOR_HEIGHT, ACTOR_RADIUS), bounds.size + Vector3(ACTOR_RADIUS * 2, ACTOR_HEIGHT, ACTOR_RADIUS * 2)))
	return id


func _accounts_bay(x: float) -> void:
	# The slab shader already supplies carpet here. A second surface 2 mm
	# above it shimmers at grazing angles.
	_box(Vector3(x, 1.69, -17.86), Vector3(12.15, 3.38, 0.04), BAY_PAPER)
	for side in [-1, 1]:
		_box(Vector3(x + side*6.07, 1.69, -14), Vector3(0.04, 3.38, 7.77), BAY_PAPER)
	_box(Vector3(x, 0.085, -17.82), Vector3(12.15, 0.17, 0.05), BAY_WOOD)
	_archive_cases(x-0.9, 0.0, 3)
	_pickup("accounts_panel", Vector3(x, 0, -15.74))


func _archive_cases(first_x: float, y: float, count: int) -> void:
	for unit in range(count):
		_pickup("bookcase", Vector3(first_x + 1.48*unit, y, -17.53))


func _build_department_floor(y: float, level: int) -> void:
	var centers: Array[float] = [-18.5, -6.2, 6.2, 18.5]
	var bounds: Array[float] = [-25, -12.4, 0, 12.4, 25]
	var departments: PackedStringArray = PackedStringArray(["01 / PEOPLE", "02 / ACCOUNTS", "03 / LEGAL", "04 / DIRECTOR"] if level == 0 else ["05 / STRATEGY", "06 / DESIGN", "07 / SALES", "08 / SYNERGY"])
	for i in range(4):
		var x: float = centers[i]
		_wall(Vector3(bounds[i], y, -10), Vector3(x - 1.2, y, -10))
		_wall(Vector3(x + 1.2, y, -10), Vector3(bounds[i + 1], y, -10))
		_door(x, y, -10, departments[i])
		if i > 0:
			_wall(Vector3(bounds[i], y, -18), Vector3(bounds[i], y, -10))
		var accounts := level == 0 and i == 1
		var desk_id: int = _desk(Vector3(x, y, -15), 0.0 if accounts else PI)
		if accounts:
			_accounts_bay(x)
		else:
			_archive_cases(x+2.25, y, 1)
		_pickup("phone", Vector3(x + (0.5 if accounts else -0.5), y, -14.85), PI, desk_id)
		_pickup("apple", Vector3(x + (-0.52 if accounts else 0.52), y, -14.99), 0.0, desk_id)
		_pickup("plant", Vector3(x + 4.3, y, -16.8))
		_pickup("cabinet", Vector3(x - 4, y, -16.8))
		if i == 0:
			_pickup("couch", Vector3(x - 3.5, y, -12.2), PI * 0.5)
		elif i == 1:
			_pickup("cabinet", Vector3(x - 2.5, y, -16.8))
			_pickup("bin", Vector3(x + 2.4, y, -15.2))
		elif i == 2:
			_pickup("whiteboard", Vector3(x + 3.7, y, -13.5), PI * 0.5)
		else:
			_pickup("chair", Vector3(x - 0.8, y, -13.3))
			_pickup("chair", Vector3(x + 0.8, y, -13.3))
			_pickup("lamp", Vector3(x + 3.5, y, -12))
		if level == 0 and not accounts:
			_poster(Vector3(x, y + 2.05, -17.85), ["TEAMWORK", "GROWTH", "COMPLIANCE", "LEADERSHIP"][i], ["BLAME IS BETTER SHARED", "DO MORE. WITH LESS.", "FUN REQUIRES APPROVAL", "TAKE ALL THE CREDIT"][i])
		elif level != 0:
			_chart(Vector3(x, y + 2.1, -17.84), ["STRATEGY / ROADMAP", "DESIGN / MATERIAL STUDY", "SALES / QUARTERLY TARGETS", "SYNERGY / REPORTING LINES"][i], i)
	# Central islands leave a generous east-west cross aisle and perimeter lanes.
	for row in range(2):
		for column in range(4):
			var x: float = -8.4 + float(column) * 5.6
			var z: float = -1.5 + float(row) * 4.6
			_desk(Vector3(x, y, z), 0.0, level == 0)
			_pickup("cubicle_panel", Vector3(x, y, z - 0.85))
			_pickup("cubicle_return", Vector3(x - 1.7, y, z - 0.07), PI/2)
	if level == 0:
		for x in [-10.5, 10.5]:
			for z in [-7.0, 5.3]:
				_desk(Vector3(x, y, z), PI if z < 0 else 0.0, true)
	# Meeting rooms west/east; door gaps face the central work floor.
	for x in [-19.0, 19.0]:
		var side: float = -13.0 if x < 0 else 13.0
		_wall(Vector3(x - 6, y, -6), Vector3(x + 6, y, -6))
		_wall(Vector3(side, y, -6), Vector3(side, y, -1.8))
		_wall(Vector3(side, y, 1.8), Vector3(side, y, 7))
		var table_spacing: float = Catalog.assembly_bounds("table", Catalog.component_ids("table")).size.x + 0.1
		var table_id: int = _pickup("table", Vector3(x - table_spacing * 0.5, y, 0))
		_pickup("table", Vector3(x + table_spacing * 0.5, y, 0))
		_pickup("phone", Vector3(x - table_spacing * 0.5, y, 0), 0, table_id)
		_pickup("whiteboard", Vector3(x, y, -4.5), PI)
		_poster(Vector3(x, y + 2, -5.87), "BRAINSTORM" if x < 0 else "THE BOARD", "NO IDEA TOO BILLABLE" if x < 0 else "THIS COULD BE AN EMAIL", MINT)
		_chart(Vector3(x - 3.6, y + 2.05, -5.86), "PROJECT / DECISION FLOW" if x < 0 else "PERFORMANCE / FORECAST", 0 if x < 0 else 2)
		for dx in [-3.4, -1.8, 1.8, 3.4]:
			_pickup("strip_light", Vector3(x + dx, y + 3.28, 0))
		for dx in [-3.6, 3.6]:
			_fixture("outlet", Vector3(x + dx, y + 0.255, -5.865))
			for socket in [-0.07, 0.07]:
				for slot in [-0.018, 0.018]:
					_box(Vector3(x + dx + socket + slot, y + 0.35, -5.841), Vector3(0.012, 0.04, 0.008), INK)
			_fixture_art = null
		for dx in [-1.65, -0.55, 0.55, 1.65]:
			for seating_side in [-1.0, 1.0]:
				_pickup("chair", Vector3(x + dx, y, seating_side * 1.15), 0 if seating_side > 0 else PI)
		for end in [-1.0, 1.0]:
			_pickup("chair", Vector3(x + end * (table_spacing + 0.55), y, 0), end * PI * 0.5)
		_pickup("plant", Vector3(x + 4, y, 5))
	# South service band: broad portals at +/-19, open reception at center.
	for side in [-1.0, 1.0]:
		var x: float = side * 19
		_wall(Vector3(x - 6, y, 7), Vector3(x - 1.2, y, 7))
		_wall(Vector3(x + 1.2, y, 7), Vector3(x + 6, y, 7))
		_door(x, y, 7, ("FUEL / CAFE" if side < 0 else "REFRESH / WC") if level == 0 else ("IDEA LAB" if side < 0 else "QUIET QUITTING"))
		_wall(Vector3(side * 13, y, 7), Vector3(side * 13, y, 15))
	_box(Vector3(-19, y + 0.01, 12.5), Vector3(11.6, 0.012, 10.4), TILE_FLOOR if level == 0 else BAY_CARPET)
	for table_x in [-21.0, -17.0]:
		_pickup("table", Vector3(table_x, y, 12))
		for dx in [-0.65, 0.65]:
			_pickup("chair", Vector3(table_x + dx, y, 10.85), PI)
			_pickup("chair", Vector3(table_x + dx, y, 13.15))
	for bay in 3:
		var at := Vector3(-22 + bay*3, y, 17)
		var base := _pickup("cafe_counter", at)
		_pickup(["coffee_machine","microwave","dispenser"][bay], at, 0, base)
	_pickup("fridge", Vector3(-24, y, 17))
	_pickup("sink", Vector3(-24, y, 14.3), -PI * 0.5)
	_pickup("bin", Vector3(-14.3, y, 15.5))
	_pickup("water_cooler", Vector3(-14.3, y, 9))
	if level == 1:
		_pickup("whiteboard", Vector3(-23.8, y, 11.5), -PI * 0.5)
	_poster(Vector3(-19, y + 2.4, 17.82), "FUEL STATION", "COFFEE COUNTS AS A BREAK", ORANGE, PI)
	_box(Vector3(19, y + 0.01, 12.5), Vector3(11.6, 0.012, 10.4), TILE_FLOOR)
	_box(Vector3(24.88, y + 0.57, 12.5), Vector3(0.018, 0.86, 10.7), TILE_WALL)
	_box(Vector3(19, y + 0.57, 17.88), Vector3(11.6, 0.86, 0.018), TILE_WALL)
	for x in [16.0, 19.0, 22.0]:
		_pickup("stall_partition", Vector3(x, y, 15.9), PI/2)
		_pickup("stall_door", Vector3(x+0.68, y, 13.95))
		_pickup("toilet", Vector3(x + 1.4, y, 16.7))
		_label("WC / %02d" % int((x - 13) / 3), Vector3(x + 1.4, y + 1.65, 17.8), 24, INK, PI)
	for z in [9.0, 11.5]:
		_pickup("sink", Vector3(24, y, z), PI * 0.5)
	var stand := _pickup("washstand", Vector3(24, y, 12.8))
	_pickup("dispenser", Vector3(24, y, 12.8), 0, stand)
	if level == 0:
		_pickup("rotten_banana", Vector3(24.0, y, 12.55), 0.0, stand)
	_pickup("bin", Vector3(14.3, y, 13))
	_pickup("mirror", Vector3(24.83, y + 1.24, 10), -PI/2)
	_label("WASH / REPEAT", Vector3(24.8, y + 2.75, 10), 24, CREAM, -PI * 0.5)
	# Crafted lobby desk, striped front, waiting benches and wall identity.
	_box(Vector3(0, y + 0.012, 12.3), Vector3(16, 0.014, 7.7), BAY_CARPET)
	if level == 0:
		var base := _pickup("reception_counter", Vector3(0, y, 11.8))
		_pickup("monitor", Vector3(0, y, 11.6), PI, base)
		_pickup("keyboard", Vector3(0, y, 12.15), 0, base)
		_pickup("phone", Vector3(1.1, y, 11.8), 0, base)
		_pickup("sandwich", Vector3(-1.1, y, 11.8), 0, base)
		_pickup("chair", Vector3(0, y, 13))
	else:
		var lounge_table: int = _pickup("table", Vector3(0, y, 13))
		_pickup("phone", Vector3(0, y, 13), 0, lounge_table)
		_pickup("couch", Vector3(0, y, 15.3))
		_pickup("chair", Vector3(-0.65, y, 11.85), PI)
		_pickup("chair", Vector3(0.65, y, 11.85), PI)
		_pickup("lamp", Vector3(3.2, y, 15.7))
	_label("R / HUMAN RESOURCES" if level == 0 else "OFF THE CLOCK", Vector3(0, y + 2.45, 17.8), 64, CREAM, PI)
	_label("WE PUT THE 'WORK' IN WORKPLACE." if level == 0 else "UNWIND. YOUR TARGETS WON'T.", Vector3(0, y + 1.8, 17.79), 28, CREAM, PI)
	for x in [-6.0, 6.0]:
		_pickup("couch", Vector3(x if level == 0 else signf(x) * 3.8, y, 14.3), 0 if level == 0 else signf(x) * PI * 0.5)
		_pickup("plant", Vector3(x, y, 16.7))
	_pickup("cushion", Vector3(-4.1, y, 14.1) if level == 0 else Vector3(-2.7, y, 14.7))
	_pickup("extinguisher", Vector3(14, y, 8.4))
	_pickup("copier", Vector3(-10, y, -5.4), PI * 0.5)
	_pickup("cabinet", Vector3(-8.2, y, -5.4))
	_pickup("bin", Vector3(-6.8, y, -5.4))
	_pickup("server_rack", Vector3(10.8, y, -5.2))
	_pickup("cabinet", Vector3(9.3, y, -5.4))
	_pickup("copier", Vector3(7.5, y, -5.4))


func _build_stairs() -> void:
	for x in [-11.0, 11.0]:
		# A convex wedge has an exact continuous walking plane y=(16-z)*.45.
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "WestStair" if x < 0 else "EastStair"
		body.collision_layer = 1
		body.collision_mask = 0
		var shape: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		var points: PackedVector3Array = []
		for dx in [-1.4, 1.4]:
			points.append(Vector3(x + dx, -0.15, 16))
			points.append(Vector3(x + dx, -0.15, 8))
			points.append(Vector3(x + dx, SECOND_FLOOR_Y, 8))
			points.append(Vector3(x + dx, 0, 16))
		shape.points = points
		var collision: CollisionShape3D = CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		add_child(body)
		# The floor is the landing; a tread at step zero would overlap it.
		for step in range(1, 20):
			var h: float = float(step) * 0.18
			_box(Vector3(x, h * 0.5 - 0.02, 15.8 - float(step) * 0.4), Vector3(2.8, h, 0.4), PETROL)
			_box(Vector3(x, h - 0.014, 15.64 - float(step) * 0.4), Vector3(2.8, 0.02, 0.055), ORANGE)
		for dx in [-1.46, 1.46]:
			_box(Vector3(x + dx, 4.15, 12.25), Vector3(0.08, 1.1, 8.5), PETROL, true)
			_box(Vector3(x + dx, 2.7, 12), Vector3(0.09, 0.1, sqrt(76.96)), WOOD, true, atan(0.45))
			for step in range(5):
				var z: float = 15.7 - float(step) * 1.8
				_box(Vector3(x + dx, (16 - z) * 0.45 + 0.45, z), Vector3(0.07, 0.9, 0.07), PETROL)
		_box(Vector3(x, 4.15, 16.48), Vector3(3, 1.1, 0.08), PETROL, true)
		_label("UP / PROMOTION", Vector3(x, 2.55, 17.8), 28, CREAM)


func _build_lighting() -> void:
	var world: WorldEnvironment = WorldEnvironment.new()
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var haze := ProceduralSkyMaterial.new()
	haze.sky_top_color = Color("75858e")
	haze.sky_horizon_color = Color("c6bfb0")
	haze.ground_horizon_color = haze.sky_horizon_color
	haze.ground_bottom_color = Color("88877f")
	haze.sun_angle_max = 0
	sky.sky_material = haze
	environment.sky = sky
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("f3eee2")
	environment.ambient_light_energy = 0.38
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		environment.glow_enabled = true
		environment.glow_hdr_threshold = 2.0
		environment.ssao_enabled = true
		environment.ssao_radius = 0.65
		environment.ssao_intensity = 1.8
		environment.ssao_power = 1.3
		environment.ssao_detail = 0.5
		environment.ssao_light_affect = 0.4
	world.environment = environment
	_workstation_environment = environment
	add_child(world)
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		var fog := FogMaterial.new()
		fog.albedo = Color("c9d0cc")
		fog.density = 1.0
		fog.edge_fade = 0.07
		_workstation_fog = FogVolume.new()
		_workstation_fog.size = WORKSTATION_AIR.size
		_workstation_fog.position = WORKSTATION_AIR.get_center()
		_workstation_fog.material = fog
		_workstation_fog.hide()
		environment.volumetric_fog_density = 0.0
		add_child(_workstation_fog)
	else:
		environment.fog_light_color = Color("c9d0cc")
		environment.fog_density = 0.6
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_color = Color("e5eff6")
	sun.light_energy = 0.35
	sun.shadow_enabled = false
	add_child(sun)
	if map_id == "annex":
		environment.ambient_light_energy = 0.55
		for x: float in [-19.5, -5.0, 5.0, 19.5]:
			for z: float in [-12.5, -4.5, 4.5, 12.5]:
				var light := OmniLight3D.new()
				var in_office := absf(x) > ANNEX_ROOM_WALL
				light.position = Vector3(x, 3.05 if in_office else 7.8, z)
				light.light_color = Color("fff5df") if in_office else Color("d8ecf4")
				light.light_energy = 1.4
				light.omni_range = 8.5 if in_office else 13.0
				add_child(light)
				if in_office:
					_fixture("ceiling_light", Vector3(x, 3.16, z))
					_box(Vector3(x, 3.15, z), Vector3(1.8, 0.035, 0.36), Color("fff9e5"))
					_fixture_art = null
		if annex_structure == null or annex_stairs(annex_structure) == ANNEX_STAIRS:
			for z: float in [-15.0, 15.0]:
				for x: float in [-9.5, 0.0, 9.5]:
					var light := OmniLight3D.new()
					light.position = Vector3(x, 3.05, z)
					light.light_color = Color("fff5df")
					light.light_energy = 1.3
					light.omni_range = 7.0
					add_child(light)
					_fixture("ceiling_light", Vector3(x, 3.16, z))
					_box(Vector3(x, 3.15, z), Vector3(1.8, 0.035, 0.36), Color("fff9e5"))
					_fixture_art = null
		return
	for y in [0.0, SECOND_FLOOR_Y]:
		for x in [-18.0, -6.0, 6.0, 18.0]:
			for z in [-14.0, 0.0, 12.0]:
				_fixture("ceiling_light", Vector3(x, y + 3.13, z))
				_box(Vector3(x, y + 3.12, z), Vector3(2.5, 0.035, 0.45), Color("fff9e5"))
				_fixture_art = null
		# Shorter-range lights reach the work islands instead of only side rooms.
		# No shadow-map passes; Forward+ supplies SSAO, Compatibility uses meshes.
		for x in [-19.0, -6.0, 6.0, 19.0]:
			for z in [-12.0, 0.0, 12.0]:
				var light: OmniLight3D = OmniLight3D.new()
				light.position = Vector3(x, y + 2.8, z)
				light.light_color = Color("e4dcd4")
				light.light_energy = 1.25
				light.omni_range = 10
				light.omni_attenuation = 1.2
				light.shadow_enabled = false
				add_child(light)


func set_workstation_smoke(active: bool, viewer: Vector3, whole_office := false) -> void:
	var air := OFFICE_AIR if whole_office else WORKSTATION_AIR
	if _workstation_fog:
		if active and _workstation_fog.size != air.size:
			_workstation_fog.position = air.get_center()
			_workstation_fog.size = air.size
			var fog := _workstation_fog.material as FogMaterial
			fog.density = 0.34 if whole_office else 1.0
		if active != _workstation_fog.visible:
			_workstation_environment.volumetric_fog_enabled = active
			_workstation_fog.visible = active
	else:
		var inside := active and air.has_point(to_local(viewer))
		if _workstation_environment.fog_enabled != inside:
			_workstation_environment.fog_enabled = inside
		var density := 0.25 if whole_office else 0.6
		if inside and _workstation_environment.fog_density != density:
			_workstation_environment.fog_density = density


func _build_office_fire() -> void:
	_fire_material = ShaderMaterial.new()
	_fire_material.shader = preload("res://remake/office_fire.gdshader")
	_fire_material.set_shader_parameter("animate", true)
	var flame := QuadMesh.new()
	flame.size = Vector2(1.5, 1.45)
	flame.material = _fire_material
	var flames := MultiMesh.new()
	flames.transform_format = MultiMesh.TRANSFORM_3D
	flames.mesh = flame
	var sites := PackedVector3Array()
	for y in [0.0, SECOND_FLOOR_Y]:
		for x in range(-23, 24, 4):
			for z in range(-16, 17, 4):
				sites.append(Vector3(x + sin(z + x) * 0.48, y + 0.73, z + cos(x - z) * 0.48))
	flames.instance_count = sites.size()
	for i in sites.size():
		flames.set_instance_transform(i, Transform3D(Basis.IDENTITY, sites[i]))
	_office_fire = MultiMeshInstance3D.new()
	_office_fire.multimesh = flames
	_office_fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_office_fire)
	_office_fire.hide()


func set_office_fire(active: bool, reduce_animation := false) -> void:
	if not _office_fire:
		return
	_office_fire.visible = active
	if active:
		_fire_material.set_shader_parameter("animate", not reduce_animation)


func _supported(at: Vector3) -> bool:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.12, at - Vector3.UP * 0.15, 1, _excluded)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and absf((hit["position"] as Vector3).y - at.y) < 0.08


func track_pickup(prop: RumblePickup) -> void:
	# Dynamic drops have no authored reservation. Re-registering an original ID
	# replaces its weak reference without retaining a previous scene instance.
	if prop.pickup_id >= 0 and prop.pickup_id < pickup_spawns.size():
		_tracked_pickups[prop.pickup_id] = weakref(prop)
		if _fixture_faces.has(prop.pickup_id):
			var details: Node3D = _fixture_faces[prop.pickup_id]
			details.reparent(prop)
			_fixture_faces.erase(prop.pickup_id)


func minimap_obstacles(floor_y: float) -> Array[Dictionary]:
	var obstacles: Array[Dictionary] = []
	for box: Dictionary in _map_boxes:
		var center: Vector3 = box.position
		var size: Vector3 = box.size
		if center.y + size.y * 0.5 > floor_y + 0.12 and center.y - size.y * 0.5 < floor_y + ACTOR_HEIGHT:
			obstacles.append({"position": to_global(center), "size": size})
	for id in pickup_spawns.size():
		var spawn: Dictionary = pickup_spawns[id]
		if int(spawn.support_id) >= 0 or absf(float(spawn.position.y) - floor_y) > 0.2:
			continue
		var bounds: AABB = Catalog.assembly_bounds(spawn.kind, Catalog.component_ids(spawn.kind))
		if maxf(bounds.size.x, bounds.size.z) < 0.9 or bounds.size.x * bounds.size.z < 0.8:
			continue
		var world_bounds := Transform3D(Basis(Vector3.UP, float(spawn.yaw)), spawn.position) * bounds
		obstacles.append({"position": world_bounds.get_center(), "size": world_bounds.size})
	return obstacles


func _clear(a: Vector3, b: Vector3) -> bool:
	for id in range(_navigation_bounds.size()):
		var clearance: AABB = _navigation_bounds[id]
		if not clearance.has_point(a + Vector3.UP * 0.06) and clearance.intersects_segment(a + Vector3.UP * 0.06, b + Vector3.UP * 0.06) == null:
			continue
		# Check live state only for intersected reservations. Partial assemblies
		# at home keep cached conservative bounds; moved obstacles use bot steering.
		if _tracked_pickups.has(id):
			var prop: RumblePickup = _tracked_pickups[id].get_ref() as RumblePickup
			if prop == null or not prop.available or prop.holder_id > 0 or prop.remaining_parts.is_empty():
				continue
			if prop.global_position.distance_to(pickup_spawns[id]["position"]) > 0.08 or not prop.global_basis.is_equal_approx(Basis(Vector3.UP, pickup_spawns[id]["yaw"])):
				continue
		return false
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = _capsule
	query.collision_mask = 1
	query.exclude = _excluded
	# Small ground tolerance clears the capsule's rounded sole on the .45 slope.
	query.transform.origin = a + Vector3.UP * (ACTOR_HEIGHT * 0.5 + 0.06)
	query.motion = b - a
	query.margin = 0.002
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty():
		return false
	if space.cast_motion(query)[0] < 0.999:
		return false
	var samples: int = maxi(1, ceili(a.distance_to(b) / 0.35))
	for i in range(samples + 1):
		if not _supported(a.lerp(b, float(i) / float(samples))):
			return false
	return true


func _build_navigation() -> void:
	navigation_ready = false
	_graph.clear()
	_grid.clear()
	_stairs.clear()
	_excluded.clear()
	# Main may already have spawned actors/loose props. Only fixed arena geometry
	# belongs in this graph, even if external bodies also use collision layer 1.
	for node: Node in get_tree().root.find_children("*", "CollisionObject3D", true, false):
		if not is_ancestor_of(node):
			_excluded.append((node as CollisionObject3D).get_rid())
	var annex := map_id == "annex"
	var structure: Array = []
	if annex:
		structure = annex_architecture() if annex_structure == null else annex_structure
	var edge := ANNEX_HALF_SIZE - Vector2i.ONE if annex else Vector2i(24, 17)
	for floor_index in range(2):
		for x in range(-edge.x, edge.x + 1):
			for z in range(-edge.y, edge.y + 1):
				if not annex and absf(absf(float(x)) - 11.0) < 1.8 and z >= 8 and z <= 16:
					continue
				if annex and floor_index == 1 and not annex_on_gallery(Vector2(x, z), structure):
					continue
				var p: Vector3 = to_global(Vector3(x, float(floor_index) * SECOND_FLOOR_Y, z))
				if _clear(p, p):
					var id: int = _graph.get_available_point_id()
					_graph.add_point(id, p)
					_grid[Vector3i(x, floor_index, z)] = id
	for key: Vector3i in _grid:
		for offset in [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(1, 0, -1)]:
			if _grid.has(key + offset):
				var a: int = _grid[key]
				var b: int = _grid[key + offset]
				if _clear(_graph.get_point_position(a), _graph.get_point_position(b)):
					_graph.connect_points(a, b)
	if annex:
		_connect_annex_stairs(annex_stairs(structure))
		navigation_ready = true
		return
	for x in [-11, 11]:
		var chain: PackedInt64Array = []
		chain.append(_grid.get(Vector3i(x, 0, 17), -1))
		for step in range(17):
			var z: float = 16.0 - float(step) * 0.5
			var p: Vector3 = to_global(Vector3(x, (16.0 - z) * 0.45, z))
			var id: int = _graph.get_available_point_id()
			_graph.add_point(id, p)
			chain.append(id)
		chain.append(_grid.get(Vector3i(x, 1, 7), -1))
		for i in range(chain.size() - 1):
			if chain[i] >= 0 and chain[i + 1] >= 0 and _clear(_graph.get_point_position(chain[i]), _graph.get_point_position(chain[i + 1])):
				_graph.connect_points(chain[i], chain[i + 1])
		_stairs.append(chain)
	_build_grounds_navigation()
	navigation_ready = true


func _connect_annex_stairs(stairs: Array) -> void:
	for stair: Array in stairs:
		var bottom: Vector2 = stair[0]
		var top: Vector2 = stair[1]
		var chain := PackedInt64Array([_grid.get(Vector3i(int(bottom.x), 0, int(bottom.y)), -1)])
		for step in range(1, 16):
			var fraction := float(step) / 16.0
			var at := bottom.lerp(top, fraction)
			var p := to_global(Vector3(at.x, SECOND_FLOOR_Y * fraction, at.y))
			var id := _graph.get_available_point_id()
			_graph.add_point(id, p)
			chain.append(id)
		chain.append(_grid.get(Vector3i(int(top.x), 1, int(top.y)), -1))
		for i in range(chain.size() - 1):
			if chain[i] >= 0 and chain[i + 1] >= 0 and _clear(_graph.get_point_position(chain[i]), _graph.get_point_position(chain[i + 1])):
				_graph.connect_points(chain[i], chain[i + 1])
		_stairs.append(chain)


func _build_grounds_navigation() -> void:
	var entrance := _grid.get(Vector3i(8, 0, 17), -1) as int
	if entrance < 0:
		return
	var walk: PackedVector3Array = [Vector3(8.1, 0, 18.8)]
	for step in range(1, 9):
		walk.append(walk[0].lerp(Vector3(8.1, GROUNDS_Y, 25.8), float(step) / 8.0))
	walk.append_array(PackedVector3Array([Vector3(8.1, GROUNDS_Y, 27.5),
		Vector3(10.25, GROUNDS_Y, 29.2), Vector3(10.25, GROUNDS_Y, 31.5)]))
	var previous := entrance
	for at in walk:
		if not _clear(_graph.get_point_position(previous), at):
			push_error("Grounds navigation blocked at the lobby: %s" % at)
			return
		var id := _graph.get_available_point_id()
		_graph.add_point(id, at)
		_graph.connect_points(previous, id)
		previous = id
	var exterior: Dictionary[Vector2i, int] = {}
	var entry := walk[walk.size() - 1]
	for x in range(-40, 41, 4):
		for z in range(-40, 41, 4):
			if (absi(x) < 26 and absi(z) < 19) or (x > 5 and x < 15 and z > 18 and z < 30):
				continue
			var at := Vector3(x, GROUNDS_Y, z)
			if not _clear(at, at):
				continue
			var id := _graph.get_available_point_id()
			_graph.add_point(id, at)
			exterior[Vector2i(x, z)] = id
			if at.distance_squared_to(entry) < 25.0 and _clear(entry, at):
				_graph.connect_points(previous, id)
	for cell: Vector2i in exterior:
		var id := exterior[cell]
		for offset: Vector2i in [Vector2i(4, 0), Vector2i(0, 4), Vector2i(4, 4), Vector2i(4, -4)]:
			var neighbor := exterior.get(cell + offset, -1) as int
			if neighbor >= 0 and _clear(_graph.get_point_position(id), _graph.get_point_position(neighbor)):
				_graph.connect_points(id, neighbor)
	# Omit isolated spots under exterior structures.
	for id: int in exterior.values():
		if _graph.get_id_path(previous, id).is_empty():
			_graph.remove_point(id)


func _nearest(at: Vector3) -> int:
	var best: int = -1
	var distance: float = INF
	for id in _graph.get_point_ids():
		if _graph.is_point_disabled(id):
			continue
		var p: Vector3 = _graph.get_point_position(id)
		# A point directly overhead is never a valid substitute for this floor.
		if absf(p.y - at.y) > 0.65:
			continue
		var d: float = p.distance_squared_to(at)
		if d < distance and d < 16.0 and _clear(at, p):
			distance = d
			best = id
	return best


func get_route(from: Vector3, to: Vector3) -> PackedVector3Array:
	if not navigation_ready:
		return PackedVector3Array()
	# Refresh query exclusions, not graph topology: drops and ragdoll limbs can
	# be created after navigation was built and must never become architecture.
	_excluded.clear()
	for node: Node in get_tree().root.find_children("*", "CollisionObject3D", true, false):
		if not is_ancestor_of(node):
			_excluded.append((node as CollisionObject3D).get_rid())
	# Physical feet follow the pelvis spring, not an exact support plane. Project
	# only nearby architecture so a stair hole cannot snap to the floor below.
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for endpoint in range(2):
		var feet: Vector3 = from if endpoint == 0 else to
		var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.3, feet + Vector3.DOWN * 0.4, 1, _excluded)
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty() and (hit.normal as Vector3).y > 0.7:
			if endpoint == 0:
				from = hit.position
			else:
				to = hit.position
	var start: int = _nearest(from)
	if start < 0:
		# Spring feet may be slightly below support, or on top of a loose prop.
		# Find a nearby walk-floor exit with a clear horizontal body corridor.
		var best: float = INF
		for id in _graph.get_point_ids():
			if _graph.is_point_disabled(id):
				continue
			var p: Vector3 = _graph.get_point_position(id)
			var drop: float = from.y - p.y
			var d: float = from.distance_squared_to(p)
			if drop < -0.3 or drop > 2.5 or d >= 16.0 or d >= best or not _clear(p, p):
				continue
			# An exit directly beneath elevated feet produces zero motor input.
			if drop >= 1.0 and Vector2(p.x - from.x, p.z - from.z).length() < 0.7:
				continue
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = _capsule
			query.collision_mask = 1
			query.exclude = _excluded
			query.transform.origin = Vector3(from.x, maxf(from.y, p.y), from.z) + Vector3.UP * (ACTOR_HEIGHT * 0.5 + 0.06)
			query.motion = Vector3(p.x - from.x, 0, p.z - from.z)
			if space.intersect_shape(query, 1).is_empty() and space.cast_motion(query)[0] >= 0.999:
				start = id
				best = d
	var finish: int = _nearest(to)
	var target: Vector3 = to
	if finish < 0:
		# Occupied desk/pickup targets get a reachable approach, never a waypoint
		# inside cover. Keep the requested floor and search only a local radius.
		var best: float = INF
		for id in _graph.get_point_ids():
			var p: Vector3 = _graph.get_point_position(id)
			var d: float = p.distance_squared_to(to)
			if absf(p.y - to.y) < 1.1 and d < 9.0 and d < best and start >= 0:
				if not _graph.get_id_path(start, id).is_empty():
					best = d
					finish = id
					target = p
	if start < 0 or finish < 0:
		return PackedVector3Array()
	var route: PackedVector3Array = _graph.get_point_path(start, finish)
	if route.is_empty():
		return route
	# Greedy string pulling also uses floor support, so it cannot cut stair holes.
	var result: PackedVector3Array = [from]
	var index: int = 0
	while index < route.size():
		var next: int = index
		for candidate in range(index + 1, route.size()):
			if _clear(result[result.size() - 1], route[candidate]):
				next = candidate
			else:
				break
		if result[result.size() - 1].distance_to(route[next]) > 0.01:
			result.append(route[next])
		index = next + 1
	if result[result.size() - 1].distance_to(target) > 0.01 and _clear(result[result.size() - 1], target):
		result.append(target)
	return result


func room_name(at: Vector3) -> String:
	var p: Vector3 = to_local(at)
	if map_id == "annex":
		if p.y > 2.7:
			return "Northwest Mezzanine" if p.x + p.z < 0 else "Southeast Mezzanine"
		if absf(p.x) >= ANNEX_ROOM_WALL:
			var rooms := ANNEX_WEST_ROOMS if p.x < 0 else ANNEX_EAST_ROOMS
			return rooms[clampi(floori((p.z + 17.0) / 8.5), 0, 3)]
		if absf(p.z) >= ANNEX_END_WALL:
			var rooms := ANNEX_NORTH_ROOMS if p.z < 0 else ANNEX_SOUTH_ROOMS
			return rooms[0 if p.x < -5.0 else (2 if p.x > 5.0 else 1)]
		return "Atrium"
	if p.z < -20.7 and p.z > -24.35 and p.x > -23 and p.x < 19.4:
		return "Roof stairwell"
	if p.y >= ROOF_Y - 0.15:
		return "Roof"
	if p.z > 18 and p.z < 30 and p.x > 5.25 and p.x < 15.25:
		return "Main entrance / Lobby"
	if absf(p.x) > 25 or absf(p.z) > 18:
		return "Grounds"
	var upper: bool = p.y >= SECOND_FLOOR_Y - 0.3
	var prefix: String = "L2 / " if upper else "L1 / "
	if absf(absf(p.x) - 11) < 1.6 and p.z >= 8 and p.z <= 16.5:
		return "West Stair" if p.x < 0 else "East Stair"
	if p.z < -10:
		var index: int = clampi(int(floor((p.x + 25) / 12.5)), 0, 3)
		var names: PackedStringArray = PackedStringArray(["Strategy", "Design", "Sales", "Synergy"] if upper else ["People", "Accounts", "Legal", "Director"])
		return prefix + names[index]
	if p.z > 7:
		if p.x < -13:
			return prefix + ("Idea Lab" if upper else "Staff Cafe")
		if p.x > 13:
			return prefix + ("Wellness" if upper else "Restrooms")
		return prefix + ("Management Lounge" if upper else "Reception")
	if absf(p.x) > 13 and p.z > -6:
		return prefix + ("Brainstorm" if p.x < 0 else "Boardroom")
	return prefix + ("Office Hall" if p.z < -6 else "Open Plan")


func validate_navigation() -> bool:
	if map_id == "annex":
		if not navigation_ready or spawn_points.size() < 12 or workstation_chairs.size() < 12:
			return false
		for ramp_index in _stairs.size():
			var chain := _stairs[ramp_index]
			for i in range(chain.size() - 1):
				if chain[i] < 0 or chain[i + 1] < 0 or not _graph.are_points_connected(chain[i], chain[i + 1]):
					push_error("Atrium stair %d is blocked at segment %d (%s, %s)" % [ramp_index, i, chain[i], chain[i + 1]])
					return false
		var spawn_nodes: Array[int] = []
		for from: Vector3 in spawn_points:
			var id := _nearest(from)
			if id < 0 or not _clear(from, from):
				push_error("Atrium combat spawn is blocked at %s" % from)
				return false
			spawn_nodes.append(id)
		for id in spawn_nodes:
			if id != spawn_nodes[0] and _graph.get_id_path(spawn_nodes[0], id).is_empty():
				push_error("No Atrium route to %s" % _graph.get_point_position(id))
				return false
		return true
	if not navigation_ready or _graph.get_point_count() == 0 or _stairs.size() != 2:
		return false
	var furnishings_valid: bool = validate_furnishings()
	# Flood the entire graph, not just spawn points: isolated pockets are bugs.
	var visited: Dictionary[int, bool] = {}
	var queue: Array[int] = [_graph.get_point_ids()[0]]
	visited[queue[0]] = true
	var cursor: int = 0
	while cursor < queue.size():
		for neighbor in _graph.get_point_connections(queue[cursor]):
			if not visited.has(neighbor):
				visited[neighbor] = true
				queue.append(neighbor)
		cursor += 1
	if visited.size() != _graph.get_point_count():
		push_error("Arena graph disconnected: %d / %d" % [visited.size(), _graph.get_point_count()])
		for id in _graph.get_point_ids():
			if not visited.has(id):
				push_error("Unreachable authored clearance pocket at %s" % _graph.get_point_position(id))
		return false
	for chain: PackedInt64Array in _stairs:
		for i in range(chain.size() - 1):
			if chain[i] < 0 or chain[i + 1] < 0 or not _graph.are_points_connected(chain[i], chain[i + 1]):
				push_error("Arena stair edge blocked at %d" % i)
				return false
		# Disable the opposite stair to prove this staircase works independently.
		var other: PackedInt64Array = _stairs[1] if chain == _stairs[0] else _stairs[0]
		_graph.set_point_disabled(other[8], true)
		var forward: PackedVector3Array = get_route(_graph.get_point_position(chain[0]), _graph.get_point_position(chain[chain.size() - 1]))
		var backward: PackedVector3Array = get_route(_graph.get_point_position(chain[chain.size() - 1]), _graph.get_point_position(chain[0]))
		_graph.set_point_disabled(other[8], false)
		if forward.is_empty() or backward.is_empty():
			return false
	for a: Vector3 in spawn_points:
		if not _clear(a, a):
			return false
		for b: Vector3 in spawn_points:
			var route: PackedVector3Array = get_route(a, b)
			if route.is_empty() or route[route.size() - 1].distance_to(b) > 0.05:
				return false
			for i in range(route.size() - 1):
				if not _clear(route[i], route[i + 1]):
					return false
	return furnishings_valid


func validate_furnishings() -> bool:
	# Use the catalog's actual pickup collision shapes, not guessed model sizes.
	# Ignore live actors/props: this checks the complete authored arrangement,
	# including furniture that has since been grabbed or moved in a match.
	var valid: bool = not pickup_spawns.is_empty()
	var counts: Dictionary = {}
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for i in range(pickup_spawns.size()):
		var entry: Dictionary = pickup_spawns[i]
		var kind: String = entry["kind"]
		counts[kind] = int(counts.get(kind, 0)) + 1
		var bounds: AABB = _furnishing_bounds[i]
		var shape_node: CollisionShape3D = Catalog.make_pickup_shape(kind)
		var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
		query.shape = shape_node.shape
		query.transform = Transform3D(Basis(Vector3.UP, entry["yaw"]), entry["position"]) * shape_node.transform
		# Inset the envelope slightly so touching floors/support tops are legal.
		query.transform.basis = query.transform.basis.scaled(Vector3.ONE * 0.98)
		query.collision_mask = 1
		query.exclude = _excluded
		shape_node.free()
		if not space.intersect_shape(query, 1).is_empty():
			push_error("Furniture %d %s intersects installed geometry at %s" % [i, kind, entry["position"]])
			valid = false
		var support_id: int = entry.get("support_id", -1)
		if support_id >= 0:
			if support_id >= i:
				push_error("Furniture %d has invalid support %d" % [i, support_id])
				valid = false
			else:
				var support: AABB = _furnishing_bounds[support_id]
				# A CRT housing can overhang a desk; its stand cannot. Validate
				# the catalog components touching the support plane, not the bezel.
				var contact: AABB = AABB()
				var first: bool = true
				var placement: Transform3D = Transform3D(Basis(Vector3.UP, entry["yaw"]), entry["position"])
				for part_id in Catalog.component_ids(kind):
					var part_bounds: AABB = placement * (Catalog.component(kind, part_id)["bounds"] as AABB)
					if absf(part_bounds.position.y - bounds.position.y) < 0.01:
						contact = part_bounds if first else contact.merge(part_bounds)
						first = false
				if first or absf(bounds.position.y - support.end.y) > 0.02 or contact.position.x < support.position.x - 0.01 or contact.end.x > support.end.x + 0.01 or contact.position.z < support.position.z - 0.01 or contact.end.z > support.end.z + 0.01:
					push_error("Furniture %d does not fit support %d" % [i, support_id])
					valid = false
		else:
			var feet: Vector3 = entry["position"]
			if not _supported(feet) and kind not in Catalog.MOUNTED:
				push_error("Furniture %d %s has no floor/counter support" % [i, kind])
				valid = false
		for j in range(i):
			if bounds.grow(-0.015).intersects(_furnishing_bounds[j].grow(-0.015)):
				push_error("Furniture overlap: %d %s / %d %s" % [i, kind, j, pickup_spawns[j]["kind"]])
				valid = false
		var accessible: bool = false
		var floor_y: float = SECOND_FLOOR_Y if bounds.position.y >= SECOND_FLOOR_Y - 0.1 else 0.0
		if bounds.position.y < -1.0:
			floor_y = GROUNDS_Y
		for id in _graph.get_point_ids():
			var approach: Vector3 = _graph.get_point_position(id)
			var eye := approach + Vector3.UP * 1.3
			var nearest := eye.clamp(bounds.position, bounds.end)
			if absf(approach.y - floor_y) > 0.1 or eye.distance_to(nearest) > 3.4:
				continue
			var actor_bounds: AABB = AABB(approach + Vector3(-ACTOR_RADIUS, 0.06, -ACTOR_RADIUS), Vector3(ACTOR_RADIUS * 2, ACTOR_HEIGHT, ACTOR_RADIUS * 2))
			var blocked: bool = false
			for obstacle: AABB in _furnishing_bounds:
				if actor_bounds.intersects(obstacle):
					blocked = true
					break
			if not blocked:
				var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, nearest, 1, _excluded)
				if space.intersect_ray(ray).is_empty():
					accessible = true
					break
		if not accessible:
			push_error("Furniture %d %s has no clear reachable approach" % [i, kind])
			valid = false
	for spawn: Vector3 in spawn_points:
		var actor_bounds: AABB = AABB(spawn + Vector3(-ACTOR_RADIUS, 0.06, -ACTOR_RADIUS), Vector3(ACTOR_RADIUS * 2, ACTOR_HEIGHT, ACTOR_RADIUS * 2))
		for bounds: AABB in _furnishing_bounds:
			if actor_bounds.intersects(bounds):
				push_error("Furniture blocks player spawn %s" % spawn)
				valid = false
	print("RumbleArena furnishings: valid=%s total=%d kinds=%s" % [valid, pickup_spawns.size(), counts])
	return valid
