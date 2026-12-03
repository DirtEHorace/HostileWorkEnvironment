class_name WeaponCatalog
extends RefCounted
## Metres, assembly-local, facing -Z. Recipe order is removal order.
## Descriptors are read-only. Models share cached meshes/materials; do not edit resources.

const KINDS := ["chair", "keyboard", "monitor", "cushion", "extinguisher", "copier",
	"toilet", "desk", "table", "cabinet", "couch", "plant", "bin", "lamp", "whiteboard",
	"water_cooler", "coffee_machine", "microwave", "fridge", "sink", "dispenser", "phone", "server_rack",
	"shrub", "fence_board", "garden_rock", "helicopter_key", "cuck_chair", "helicopter_wreck", "rpg", "chainsaw", "felled_tree", "leaf_blower",
	"bookcase", "cubicle_panel", "cubicle_return", "accounts_panel", "stall_partition", "stall_door", "reception_counter", "cafe_counter", "washstand", "mirror",
	"poster", "chart", "locker", "bench", "strip_light", "outlet", "ceiling_light", "apple", "sandwich", "rotten_banana", "smoke_grenade", "explosive_grenade"]
const DESK_GRENADES := ["smoke_grenade", "explosive_grenade"]
const DESK_GRENADE_FUSE := 0.9
const MOUNTED := ["mirror", "poster", "chart", "strip_light", "outlet", "ceiling_light"]
const FULL_CHARGE_SECONDS := 0.5
const OBJECTIVE_ITEMS := ["helicopter_key", "cuck_chair"]
const FOOD := {
	"apple": {"heal": 20.0, "damage": 20.0, "respawn": 20.0, "throw_life": 30.0},
	"sandwich": {"heal": 75.0, "damage": 10.0, "respawn": 45.0, "throw_life": 10.0},
	"rotten_banana": {"heal": 0.0, "damage": 10.0, "respawn": 15.0, "throw_life": 15.0},
}
const OBJECTIVE_GLOW := Color.WHITE
const OBJECTIVE_GLOW_ENERGY := 3.5
## Right first-person fist in camera space: the carried prop's nearest surface
## sits here so the visible hand grips it instead of it floating at the hip.
const HOLD_PALM := Vector3(0.21, -0.278, -0.667)
const DARK := Color("323330")
const STEEL := Color("7e9294")
const PAPER := Color("dad6c9")
const AMBER := Color("be9459")
const GLASS := Color("425154")
const OfficeArt = preload("res://remake/office_art.gd")
static var _recipes: Dictionary = {}
static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}
static var _collisions: Dictionary = {}


## Safe to query without a scene/physics world. Returned arrays and dictionaries are
## read-only; cached Shape3D resources are shared and MUST NOT be mutated.
## Transforms are assembly-local metres, with scale baked into convex points/sizes.
## Rebase origins by physics_center() when attaching to a COM-centered body.
static func physics_shapes(kind: String, ids: PackedStringArray) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in component_ids(kind):
		if id not in ids:
			continue
		var key := kind + "/" + id
		if not _collisions.has(key):
			_collisions[key] = _physics_component(kind, id)
		result.append_array(_collisions[key])
	result.make_read_only()
	return result


## Kilograms. Empty/unknown selections have zero mass and no collision shapes.
static func physics_mass(kind: String, ids: PackedStringArray) -> float:
	var mass := 0.0
	for id in component_ids(kind):
		if id in ids:
			mass += float(component(kind, id).mass)
	return mass


## Carried weight: heavier assemblies slow the holder more. Light props are
## effectively free; a full server rack sits near the movement floor.
static func carry_speed_scale(kind: String, ids: PackedStringArray) -> float:
	return clampf(1.0 - physics_mass(kind, ids) / 70.0, 0.45, 1.0)


## Heavy holds cannot sprint, matching how a real desk or cabinet pins you down.
static func is_heavy_hold(kind: String, ids: PackedStringArray) -> bool:
	return physics_mass(kind, ids) >= 25.0


## "Really large" holds shrug off a direct rocket hit instead of being destroyed.
static func is_large_hold(kind: String, ids: PackedStringArray) -> bool:
	if physics_mass(kind, ids) >= 35.0:
		return true
	var size := assembly_bounds(kind, ids).size
	return maxf(size.x, maxf(size.y, size.z)) >= 1.8


## Approximation: authored mass weighted by each full visual bounds centroid.
static func physics_center(kind: String, ids: PackedStringArray) -> Vector3:
	var center := Vector3.ZERO
	var mass := 0.0
	for id in component_ids(kind):
		if id in ids:
			var data := component(kind, id)
			center += data.bounds.get_center() * float(data.mass)
			mass += float(data.mass)
	return center / mass if mass > 0.0 else Vector3.ZERO


## Fresh, caller-owned material; mixed assemblies use mass-weighted coefficients.
static func physics_material(kind: String, ids: PackedStringArray) -> PhysicsMaterial:
	var result := PhysicsMaterial.new()
	var coefficients := Vector2.ZERO
	var mass := physics_mass(kind, ids)
	for id in component_ids(kind):
		if id in ids:
			var data := component(kind, id)
			var values: Vector2 = {"wood": Vector2(0.7, 0.15), "ceramic": Vector2(0.5, 0.2),
				"metal": Vector2(0.6, 0.2), "fabric": Vector2(0.9, 0.1)}.get(data.material, Vector2(0.6, 0.3))
			coefficients += values * float(data.mass)
	coefficients = coefficients / mass if mass > 0.0 else Vector2(0.6, 0.2)
	result.friction = coefficients.x
	result.bounce = coefficients.y
	return result


## Optional joint metadata. Anchor/axis are assembly-local; limits are radians
## for hinges and metres for sliders, relative to the visible rest pose (identity).
## Caller configures joint frames and parent collision exceptions.
static func joint_spec(kind: String, id: String) -> Dictionary:
	var anchor := Vector3.ZERO
	var axis := Vector3.RIGHT
	var limits := Vector2(0.0, PI / 2.0)
	var type := "hinge"
	match kind + "/" + id:
		"desk/drawer_0":
			type = "slider"
			anchor = Vector3(0.48, 0.43, -0.04)
			axis = Vector3.FORWARD
			limits = Vector2(0.0, 0.20)
		"chair/base":
			anchor = Vector3(0, 0.47, 0)
			axis = Vector3.UP
			limits = Vector2(-PI, PI)
		"toilet/seat_lid":
			anchor = Vector3(0, 0.455, 0.09)
			limits = Vector2(-PI / 2.0, 0.0)
		"copier/scanner_lid":
			anchor = Vector3(-0.04, 0.86, 0.33)
		"fridge/door_0", "fridge/door_1":
			anchor = Vector3(-0.36, 0.4375 if id == "door_0" else 1.3125, -0.36)
			axis = Vector3.UP
			limits.y = deg_to_rad(110.0)
		"cabinet/door_0", "cabinet/door_1":
			anchor = Vector3(-0.395 if id == "door_0" else 0.395, 0.95, -0.325)
			axis = Vector3.UP if id == "door_0" else Vector3.DOWN
			limits.y = deg_to_rad(110.0)
		_:
			return {}
	var result := {"type": type, "anchor": anchor, "axis": axis,
		"limits": limits, "rest_component_transform": Transform3D.IDENTITY}
	result.make_read_only()
	return result


static func _physics_component(kind: String, id: String) -> Array[Dictionary]:
	var geometry: Array = _get_recipe(kind).components[id].geometry
	var selected: Array = []
	var ignored := ["BackSeam", "StatusLED", "CorporateTower", "CorporateUnderline", "PowerButton",
		"CoolingVent", "CareLabel", "Tuft", "GaugeNeedle", "InstructionLabel", "LabelLine",
		"FeederSheet", "OutputSheet", "PanelDisplay", "StartButton", "OutputSlot", "ControlPanel",
		"DarkInterior", "Water", "DriveBay", "ActivityLED", "EdgeBand", "Piping", "Soil",
		"ShadeInterior", "Switch", "Bullet", "ActionItem", "TapRecess", "Vent", "WaterLevel",
		"Window", "Timer", "Button", "Interior", "Drain", "Label", "CrossHorizontal", "CrossVertical",
		"MessageLED", "CordCoil", "DrawerRunner"]
	for descriptor in geometry:
		if kind in ["leaf_blower", "chainsaw"] and descriptor.name in ["HoseRib", "Vent", "Stripe", "Tooth", "Bolt", "Lead", "Cap", "Badge"]:
			continue
		if descriptor.name in ignored:
			continue
		if kind == "copier" and id == "chassis" and descriptor.name in ["Top", "Bottom"]:
			continue # Scanner bed is the top; retain all four actual feet.
		if kind == "toilet" and id == "bowl" and descriptor.name == "BowlLip":
			continue # CurvedBowl shell reaches the lip without filling the opening.
		selected.append(descriptor)
	var result: Array[Dictionary] = []
	# Compact solid pieces can share one hull; never bridge furniture support gaps.
	var compact := id.begins_with("key_row_") or (kind == "phone" and id in ["keypad", "handset"])
	compact = compact or id in ["seat", "back", "scanner_lid", "stand", "door", "gauge", "handle"] and kind != "whiteboard"
	compact = compact or id.begins_with("door_") or id.begins_with("drawer_") or id.begins_with("paper_drawer_")
	if compact:
		var points := PackedVector3Array()
		for descriptor in selected:
			for point in descriptor.mesh.get_faces():
				points.append(descriptor.transform * point)
		var hull := ConvexPolygonShape3D.new()
		hull.points = points
		result.append({"shape": hull, "transform": Transform3D.IDENTITY, "component_id": id})
	else:
		for descriptor in selected:
			var mesh: Mesh = descriptor.mesh
			var placement: Transform3D = descriptor.transform
			var shape: Shape3D
			if kind == "chair" and id == "base" and descriptor.name == "Caster":
				continue
			if kind == "bin" and id == "basket" and descriptor.name == "Slat":
				continue
			if mesh is TorusMesh or (kind == "toilet" and descriptor.name == "CurvedBowl"):
				var bounds: AABB = mesh.get_aabb()
				if kind == "bin" and id == "basket":
					bounds.position.y = (0.035 - placement.origin.y) / placement.basis.get_scale().y
					bounds.size.y = 0.50 / placement.basis.get_scale().y
				# Four rectangular shell walls, with an unobstructed center.
				for side in range(4):
					var size := bounds.size
					var center := bounds.get_center()
					var axis := 0 if side < 2 else 2
					size[axis] *= 0.16
					center[axis] += (bounds.size[axis] - size[axis]) * (-0.5 if side % 2 == 0 else 0.5)
					var box := BoxShape3D.new()
					box.size = size * placement.basis.get_scale()
					result.append({"shape": box, "transform": Transform3D(placement.basis.orthonormalized(), placement * center), "component_id": id})
				continue
			if mesh is BoxMesh:
				var box := BoxShape3D.new()
				box.size = mesh.size
				shape = box
			elif mesh is CylinderMesh and is_equal_approx(mesh.top_radius, mesh.bottom_radius):
				var cylinder := CylinderShape3D.new()
				cylinder.radius = mesh.bottom_radius
				cylinder.height = mesh.height
				shape = cylinder
			else:
				# Bake nonuniform ellipsoid scale, and sample tapered cylinder rings.
				var points := PackedVector3Array()
				if mesh is SphereMesh:
					for latitude in range(9):
						var angle := PI * latitude / 8.0
						for longitude in range(16):
							var azimuth := TAU * longitude / 16.0
							points.append(placement.basis * Vector3(sin(angle) * cos(azimuth) * mesh.radius, cos(angle) * mesh.height / 2.0, sin(angle) * sin(azimuth) * mesh.radius))
				elif mesh is CylinderMesh:
					for end in [-1.0, 1.0]:
						var radius: float = mesh.bottom_radius if end < 0 else mesh.top_radius
						for i in range(16):
							points.append(placement.basis * Vector3(cos(TAU * i / 16.0) * radius, end * mesh.height / 2.0, sin(TAU * i / 16.0) * radius))
				else:
					assert(false, "Unsupported physics mesh")
				var hull := ConvexPolygonShape3D.new()
				hull.points = points
				shape = hull
				placement.basis = Basis.IDENTITY
			if kind == "chair" and id == "base" and descriptor.name == "Spoke":
				# Include its caster in the spoke hull, retaining five separate supports.
				var points := PackedVector3Array()
				var index := geometry.find(descriptor)
				for source in [descriptor, geometry[index + 1]]:
					for point in source.mesh.get_faces():
						points.append(source.transform * point)
				var hull := ConvexPolygonShape3D.new()
				hull.points = points
				shape = hull
				placement = Transform3D.IDENTITY
			result.append({"shape": shape, "transform": placement, "component_id": id})
	for descriptor in result:
		descriptor.shape.margin = 0.001
		descriptor.make_read_only()
	result.make_read_only()
	return result


static func kinds() -> PackedStringArray:
	return PackedStringArray(KINDS)


static func spec(kind: String) -> Dictionary:
	return _get_recipe(kind).get("spec", {})


static func component_ids(kind: String) -> PackedStringArray:
	return _get_recipe(kind).get("ids", PackedStringArray()).duplicate()


static func component(kind: String, id: String) -> Dictionary:
	return _get_recipe(kind).get("components", {}).get(id, {}).get("spec", {})


static func assembly_bounds(kind: String, remaining: PackedStringArray) -> AABB:
	var result := AABB()
	var first := true
	for id in remaining:
		var data := component(kind, id)
		if data.is_empty():
			continue
		var bounds: AABB = data.bounds
		result = bounds if first else result.merge(bounds)
		first = false
	return result


## What a hit does to a held assembly. `hit_class` is "bullet", "impact",
## "rocket", or "blast". `penetration` is the fraction of damage that still
## reaches the holder. Exposed here so catalog tests can validate the weights.
static func shield_absorb(kind: String, ids: PackedStringArray, hit_mass: float, speed: float, hit_class: String) -> Dictionary:
	var held_mass := maxf(0.01, physics_mass(kind, ids))
	var count := ids.size()
	var result := {"block": true, "parts": 0, "destroy": false, "penetration": 0.0}
	match hit_class:
		"bullet":
			# Light office clutter does not stop rifle rounds; it just loses a piece.
			result.block = held_mass >= 2.0
			result.parts = 0 if result.block else 1
		"rocket":
			result.destroy = not is_large_hold(kind, ids)
			result.parts = count if result.destroy else maxi(0, count - 1)
			result.penetration = clampf(0.55 - held_mass / 120.0, 0.15, 0.55)
			if not result.destroy:
				result.penetration *= 0.7
		"blast":
			result.parts = 1 if count > 1 else 0
			result.penetration = clampf(1.0 - held_mass / 40.0, 0.35, 1.0)
		_:
			var momentum := hit_mass * speed
			var ratio := hit_mass / held_mass
			var want := 0
			if momentum >= 45.0 and ratio >= 0.10:
				want = 1 if ratio < 0.45 else (2 if ratio < 1.0 else 3)
			result.parts = mini(want, count)
			result.destroy = want >= count
			result.penetration = clampf((ratio - 1.0) * 0.2, 0.0, 0.35)
	return result


## Off-hand carry: the assembly sits low and to the right of the aim ray so the
## reticle stays clear, while still reading as a real object held at hand
## distance. `lift` raises it toward the lower-right view during a throw wind-up.
static func hold_pose(kind: String, ids: PackedStringArray, anchor: Vector3, yaw: float, pitch: float, lift: float = 0.0) -> Transform3D:
	var bounds := assembly_bounds(kind, ids)
	var facing := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	if kind == "rpg":
		# The rocket nose is authored along -Z, the aim direction.
		var rocket_reach := clampf(bounds.size.z * 0.5 + 0.9, 1.0, 1.9)
		var rocket_center := anchor - facing.z * rocket_reach + facing.x * 0.3
		return Transform3D(facing, rocket_center - facing * bounds.get_center())
	var carry := Basis(Vector3.UP, yaw)
	# Wide items turn end-on so they do not span the view; tall items lean their
	# top away from the eye line instead of growing into it.
	var turn := PI - 0.3
	if bounds.size.x > bounds.size.z * 1.2:
		turn = PI / 2.0
	var lean := clampf((bounds.size.y - 1.1) * 0.55, 0.0, 0.6)
	if kind == "chart":
		lean = 0.0 # Grip the thin board edge-on without leaning its face across the reticle.
	var basis := carry * Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, -lean - lift * 0.12)
	# Half extents along the yaw axes (rows of the carry-frame rotation), so the
	# inner face keeps a fixed margin from the aim ray at every yaw.
	var local := carry.inverse() * basis
	var h := bounds.size * 0.5
	var half := Vector3(
		absf(local.x.x) * h.x + absf(local.y.x) * h.y + absf(local.z.x) * h.z,
		absf(local.x.y) * h.x + absf(local.y.y) * h.y + absf(local.z.y) * h.z,
		absf(local.x.z) * h.x + absf(local.y.z) * h.y + absf(local.z.z) * h.z)
	# Hang the prop from the right fist: the nearest surface sits in the palm,
	# so the visible hand grips it while the bulk stays low and right. The wind-up
	# raises the grip itself toward the lower-right view instead of detaching it.
	var palm := anchor + Vector3.UP * (0.33 + lift * 0.20) + facing * HOLD_PALM - carry.z * lift * 0.06
	var hang := minf(half.y, 0.55)
	var center := palm - Vector3.UP * hang + carry.x * (half.x + 0.02) - carry.z * (half.z + 0.03)
	var origin := center - basis * bounds.get_center()
	# Snap the assembly's nearest surface onto the palm: a rotated box's closest
	# point is not always on the nominal near face, so this keeps real contact.
	var local_palm := basis.inverse() * (palm - origin)
	var nearest := Vector3(
		clampf(local_palm.x, bounds.position.x, bounds.end.x),
		clampf(local_palm.y, bounds.position.y, bounds.end.y),
		clampf(local_palm.z, bounds.position.z, bounds.end.z))
	origin += palm - (origin + basis * nearest)
	return Transform3D(basis, origin)


static func pickup_size(kind: String) -> Vector3:
	return _get_recipe(kind).get("bounds", AABB()).size


static func make_pickup_shape(kind: String, remaining: Variant = null) -> CollisionShape3D:
	var ids := component_ids(kind) if remaining == null else PackedStringArray(remaining)
	var bounds := assembly_bounds(kind, ids)
	var collision := CollisionShape3D.new()
	collision.name = "PickupBounds"
	collision.position = bounds.get_center()
	if bounds.has_volume():
		var box := BoxShape3D.new()
		box.size = bounds.size
		collision.shape = box
	else:
		# Empty is depleted, not a full pickup or a phantom collider.
		collision.disabled = true
	return collision


static func make_model(kind: String, remaining: Variant = null) -> Node3D:
	var root := Node3D.new()
	root.name = kind.to_pascal_case() + "Model"
	var ids := component_ids(kind) if remaining == null else PackedStringArray(remaining)
	for id in component_ids(kind):
		if id in ids:
			root.add_child(make_component_model(kind, id, false))
	return root


static func make_component_model(kind: String, id: String, centered: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = id
	root.set_meta("component_id", id)
	var entry: Dictionary = _get_recipe(kind).get("components", {}).get(id, {})
	if entry.is_empty():
		return root
	var data: Dictionary = entry.spec
	var center: Vector3 = data.bounds.get_center() if centered else Vector3.ZERO
	for index in entry.geometry.size():
		var descriptor: Dictionary = entry.geometry[index]
		var art := descriptor if FOOD.has(kind) or descriptor.material.emission_enabled else OfficeArt.finish(kind, id, data.material, descriptor, index)
		var mesh := MeshInstance3D.new()
		mesh.name = descriptor.name
		mesh.mesh = art.mesh
		mesh.material_override = art.material
		var placement: Transform3D = descriptor.transform
		placement.origin -= center
		mesh.transform = placement
		root.add_child(mesh)
	return root


static func _get_recipe(kind: String) -> Dictionary:
	if not _recipes.has(kind):
		if kind not in KINDS:
			push_error("Unknown weapon kind: %s" % kind)
			return {}
		_recipes[kind] = _build_recipe(kind)
	return _recipes[kind]


static func _part(id: String, title: String, material: String, mass: float, geometry: Array, special: String = "") -> Dictionary:
	return {"id": id, "title": title, "material": material, "mass": mass,
		"geometry": geometry, "special": special}


static func _build_recipe(kind: String) -> Dictionary:
	var title := ""
	var paint := PAPER
	var material := "plastic"
	var parts: Array = []
	match kind:
		"smoke_grenade", "explosive_grenade":
			var smoke := kind == "smoke_grenade"
			title = "Smoke Grenade" if smoke else "Explosive Grenade"
			paint = Color("738d93") if smoke else Color("cf7838")
			material = "metal"
			parts.append(_part("grenade", title, material, 0.35, [
				_c("Canister", Vector3(0, 0.068, 0), 0.056 if smoke else 0.066, 0.136, paint),
				_b("Cap", Vector3(0, 0.137, 0), Vector3(0.069, 0.028, 0.062), DARK),
				_b("Handle", Vector3(0.045, 0.117, 0), Vector3(0.012, 0.07, 0.034), PAPER)]))
		"apple":
			title = "Apple"
			paint = Color("aa252c")
			material = "food"
			parts.append(_part(kind, title, material, 0.18, [
				_s("Body", Vector3(0, 0.061, 0), Vector3(0.124, 0.124, 0.119), paint),
				_s("Shoulder", Vector3(-0.021, 0.085, 0.012), Vector3(0.073, 0.071, 0.084), Color("bd3234")),
				_rod("Stem", Vector3(0, 0.112, 0), Vector3(0.014, 0.15, -0.005), 0.005, Color("583a23"))]))
		"sandwich":
			title = "Sandwich"
			paint = Color("c08346")
			material = "food"
			var layers := []
			for level in 3:
				var y := 0.012 + level * 0.048
				layers.append(_b("ToastCrust", Vector3(0, y, 0), Vector3(0.208, 0.024, 0.176), paint))
				layers.append(_b("Toast", Vector3(0, y + 0.009, 0), Vector3(0.191, 0.009, 0.161), Color("e5bd80")))
				if level == 2:
					for stripe in range(-2, 3):
						layers.append(_b("GrillMark", Vector3(stripe * 0.032, y + 0.014, 0), Vector3(0.005, 0.002, 0.148), Color("9b6230")))
				else:
					layers.append(_b("Cheese", Vector3(0, y + 0.017, 0), Vector3(0.194, 0.005, 0.159), Color("f5b947"), Vector3(0, 0.15, 0)))
					layers.append(_b("Lettuce", Vector3(0, y + 0.025, 0), Vector3(0.217, 0.009, 0.166), Color("62943a"), Vector3(0, -0.08, 0)))
					for side in [-1, 1]:
						layers.append(_c("Tomato", Vector3(side * 0.046, y + 0.034, 0.026), 0.046, 0.011, Color("ba3a2c")))
			parts.append(_part(kind, title, material, 0.32, layers))
		"rotten_banana":
			title = "Rotten Banana"
			paint = Color("85813a")
			material = "food"
			var curve := []
			for i in 9:
				var t := (float(i) - 4.0) / 4.0
				var at := Vector3(t * 0.108, 0.024 + t * t * 0.054, 0)
				var width := lerpf(0.056, 0.023, absf(t))
				curve.append(_s("Peel", at, Vector3(0.049, width, width), paint.darkened(0.14 * (i % 3))))
				curve.append(_s("Bruise", at + Vector3(0, 0, width * 0.41), Vector3(0.019, 0.014, 0.009), Color("443d25")))
			curve.append(_rod("Stem", Vector3(-0.106, 0.074, 0), Vector3(-0.13, 0.104, 0), 0.009, Color("52492b")))
			parts.append(_part(kind, title, material, 0.16, curve))
		"poster", "chart", "locker", "bench", "strip_light", "outlet", "ceiling_light":
			var size: Vector3 = {"poster":Vector3(2.6,1.75,0.08), "chart":Vector3(3.4,1.8,0.045),
				"locker":Vector3(0.5,2,1.2), "bench":Vector3(2,0.44,0.65),
				"strip_light":Vector3(0.42,0.06,3), "outlet":Vector3(0.28,0.17,0.035), "ceiling_light":Vector3(2.7,0.1,0.65)}[kind]
			title = kind.capitalize()
			material = "wood" if kind == "bench" else "metal"
			paint = {"locker":Color("66767a"),"bench":Color("74583d"),"strip_light":PAPER,"outlet":PAPER}.get(kind,DARK)
			parts.append(_part("body", title, material, maxf(0.3, size.length()*2), [
				_b("Body", Vector3.UP*size.y/2, size, paint)]))
		"bookcase":
			title = "Archive Bookcase"
			material = "wood"
			paint = Color("71533e")
			var frame := [_b("Back", Vector3(0,1,-0.19), Vector3(1.4,2,0.04), paint)]
			for side in [-0.68, 0.68]:
				frame.append(_b("Side", Vector3(side,1,0), Vector3(0.04,2,0.44), paint))
			for tier in 6:
				frame.append(_b("Shelf", Vector3(0,0.025+tier*0.39,0), Vector3(1.32,0.05,0.44), paint))
			parts.append(_part("frame", title, material, 21, frame))
			var jackets := [Color("354953"), Color("827765"), Color("61554b"), Color("565f61"), Color("673e37")]
			for tier in 5:
				for j in 8:
					if (tier+j)%5 == 0:
						continue
					var h := 0.23 + ((j+2*tier)%4)*0.022
					var foot := Vector3(-0.54+j*0.15, 0.05+tier*0.39, 0.08)
					parts.append(_part("book_%d_%d" % [tier,j], "Archive Book", "paper", 0.65, [
						_b("Cover", foot+Vector3.UP*h/2, Vector3(0.115,h,0.26), jackets[(tier+j)%5]),
						_b("Label", foot+Vector3(0,h*0.72,0.131), Vector3(0.08,0.023,0.004), PAPER)]))
		"cubicle_panel", "cubicle_return", "accounts_panel", "stall_partition", "stall_door", "mirror":
			var dimensions: Vector3 = {"cubicle_panel": Vector3(3.5,1.4,0.12), "cubicle_return": Vector3(1.4,1.4,0.12),
				"accounts_panel": Vector3(3.15,1.24,0.10), "stall_partition": Vector3(3.74,2.2,0.16),
				"stall_door": Vector3(1.15,1.9,0.09), "mirror": Vector3(4,1.3,0.06)}[kind]
			title = kind.capitalize()
			material = "fabric" if kind in ["cubicle_panel","cubicle_return","accounts_panel"] else "metal"
			paint = Color("777d72") if material == "fabric" else Color("94aaa7")
			var panel := [_b("Panel", Vector3.UP*dimensions.y/2, dimensions, paint),
				_b("Trim", Vector3.UP*dimensions.y, Vector3(dimensions.x,0.04,dimensions.z+0.02), DARK)]
			if kind == "stall_door":
				panel.append(_b("Latch", Vector3(0.46,1,0.06), Vector3(0.12,0.04,0.04), STEEL))
			if kind == "stall_partition":
				panel.append(_b("PaperDispenser", Vector3(-0.4,0.74,0.15), Vector3(0.28,0.30,0.14), STEEL))
			parts.append(_part("panel", title, material, dimensions.x*4.5, panel))
		"reception_counter", "cafe_counter", "washstand":
			title = kind.capitalize()
			material = "wood"
			paint = Color("74583d")
			var size: Vector3 = {"reception_counter":Vector3(5.4,1.22,1.35), "cafe_counter":Vector3(3.0,1.1,1.1), "washstand":Vector3(0.68,1.1,0.62)}[kind]
			parts.append(_part("counter",title,material,8*size.x,[
				_b("Cabinet",Vector3.UP*(size.y-0.08)/2, size-Vector3(0.1,0.08,0.08),paint),
				_b("Worktop",Vector3.UP*(size.y-0.04),Vector3(size.x,0.08,size.z),AMBER)]))
		"helicopter_key":
			title = "Helicopter Key"
			paint = OBJECTIVE_GLOW
			material = "metal"
			parts.append(_part("key", title, material, 0.24, [
				_torus("Bow", Vector3(-0.30, 0.06, 0), Vector3(0.425, 0.106, 0.425), paint),
				_b("Blade", Vector3(0.1125, 0.06, 0), Vector3(0.55, 0.105, 0.145), paint),
				_b("Tooth", Vector3(0.3, 0.06, 0.105), Vector3(0.14, 0.103, 0.138), paint),
				_b("Notch", Vector3(0.045, 0.06, 0.0925), Vector3(0.078, 0.10, 0.108), paint)]))
		"cuck_chair":
			title = "Cuck Chair"
			paint = Color("79543d")
			material = "wood"
			var frame := _legs(0.54, 0.55, 0.42, 0.075, paint)
			frame.append_array([
				_b("Seat", Vector3(0, 0.43, 0), Vector3(0.60, 0.11, 0.62), OBJECTIVE_GLOW),
				_b("Backrest", Vector3(0, 0.75, 0.28), Vector3(0.58, 0.55, 0.11), OBJECTIVE_GLOW),
				_b("BackCushion", Vector3(0, 0.77, 0.21), Vector3(0.48, 0.38, 0.08), Color("924a58"))])
			parts.append(_part("whole_chair", title, material, 6.0, frame))
		"leaf_blower":
			title = "Leaf Blower: Forced Relocation"
			paint = Color("ff681a")
			material = "plastic"
			var pack := [
				_b("Skid", Vector3(0, 0.033, -0.18), Vector3(0.37, 0.065, 0.44), DARK),
				_b("FuelTank", Vector3(0.018, 0.14, -0.20), Vector3(0.36, 0.18, 0.42), Color("efe9dc")),
				_c("Cap", Vector3(0, 0.215, -0.417), 0.055, 0.048, DARK, -1, Vector3(-0.8,0,0)),
				_s("FanScroll", Vector3(-0.02, 0.39, -0.14), Vector3(0.36, 0.46, 0.55), paint),
				_b("EngineCover", Vector3(0.11, 0.39, -0.235), Vector3(0.22, 0.31, 0.35), paint),
				_b("BackPad", Vector3(-0.199, 0.33, -0.21), Vector3(0.055, 0.52, 0.39), DARK),
				_b("Starter", Vector3(0.222, 0.34, -0.30), Vector3(0.035, 0.14, 0.13), DARK),
				_b("Grip", Vector3(0, 0.694, -0.19), Vector3(0.075, 0.055, 0.25), DARK),
				_rod("GripMount", Vector3(0,0.54,-0.34), Vector3(0,0.69,-0.29), 0.034, DARK),
				_rod("GripMount", Vector3(0,0.57,-0.04), Vector3(0,0.69,-0.09), 0.034, DARK)]
			var elbow := Vector3(0.065, 0.19, 0.17)
			var hose := Vector3(0.18, 0.13, 0.28)
			var wand := Vector3(0.22, 0.15, 0.66)
			pack.append(_rod("OrangeOutlet", Vector3(0,0.34,0.05), elbow, 0.088, paint))
			pack.append(_rod("Elbow", elbow, hose, 0.075, DARK))
			pack.append(_rod("FlexHose", hose, wand, 0.058, DARK))
			for i in 12:
				var p := hose.lerp(wand, i / 12.0)
				pack.append(_rod("HoseRib", p, p + (wand-hose).normalized()*0.012, 0.069, Color("45474a")))
			pack.append(_c("Nozzle", Vector3(0.22,0.15,0.88), 0.059, 0.47, DARK, 0.043, Vector3(PI/2,0,0)))
			pack.append(_rod("Throttle", Vector3(0.22,0.13,0.72), Vector3(0.22,0.29,0.68), 0.03, DARK))
			pack.append(_b("Switch", Vector3(0.22,0.275,0.706), Vector3(0.035,0.031,0.016), paint))
			for i in 6:
				pack.append(_b("Vent", Vector3(0.224,0.44,-0.30+i*0.038), Vector3(0.008,0.07,0.014), DARK))
			pack.append(_b("Badge", Vector3(0.202,0.133,-0.23), Vector3(0.006,0.057,0.105), DARK))
			pack.append(_b("Switch", Vector3(0.22,0.271,0.648), Vector3(0.034,0.04,0.025), Color("ab391d")))
			pack.append(_rod("Lead", Vector3(0.13,0.17,0.20), Vector3(0.24,0.064,0.70), 0.006, DARK))
			pack.append(_rod("Lead", Vector3(0.24,0.064,0.70), Vector3(0.22,0.24,0.69), 0.006, DARK))
			for z: float in [-0.36,-0.24]:
				pack.append(_s("Bolt", Vector3(0.239,0.389,z), Vector3(0.009,0.014,0.014), STEEL))
			parts.append(_part("turbine", "Hold attack to blow", material, 3.1, pack))
		"chainsaw":
			title = "Groundskeeping Chainsaw"
			paint = Color("df6329")
			material = "metal"
			var saw := [
				_b("Engine", Vector3(0, 0.18, -0.19), Vector3(0.27, 0.27, 0.36), paint),
				_b("Chain", Vector3(0, 0.17, 0.32), Vector3(0.055, 0.15, 0.74), DARK),
				_b("GuideBar", Vector3(0, 0.17, 0.34), Vector3(0.061, 0.124, 0.72), Color("dcdfd8")),
				_s("ChainNose", Vector3(0,0.17,0.68), Vector3(0.054,0.15,0.15), DARK),
				_s("BarNose", Vector3(0,0.17,0.68), Vector3(0.062,0.124,0.12), Color("dcdfd8")),
				_s("ClutchCover", Vector3(0.1,0.17,-0.20), Vector3(0.16,0.26,0.40), paint),
				_rod("TopHandle", Vector3(0,0.37,-0.35), Vector3(0,0.416,-0.052), 0.035, DARK),
				_b("HandGuard", Vector3(0,0.374,0.012), Vector3(0.23,0.18,0.033), DARK, Vector3(-0.20,0,0)),
				_b("GuardLabel", Vector3(0,0.403,0.033), Vector3(0.106,0.048,0.008), AMBER),
				_rod("WrapHandle", Vector3(0.157,0.13,-0.33), Vector3(0.157,0.32,-0.32), 0.024, DARK),
				_rod("WrapHandle", Vector3(0.157,0.32,-0.32), Vector3(0,0.382,-0.34), 0.024, DARK)]
			for i in 5:
				saw.append(_b("Vent", Vector3(0.154,0.23,-0.31+i*0.026), Vector3(0.025,0.043,0.012), DARK, Vector3(-0.32,0,0)))
			for side in [-1.0,1.0]:
				saw.append(_b("Stripe", Vector3(0.031*side,0.17,0.53), Vector3(0.003,0.109,0.054), paint, Vector3(-0.38,0,0)))
				saw.append(_b("Badge", Vector3(0.18*side,0.173,-0.20), Vector3(0.008,0.052,0.10), DARK))
				for z: float in [-0.065,-0.012]:
					saw.append(_s("Bolt", Vector3(0.137*side,0.18,z), Vector3(0.018,0.026,0.026), STEEL))
			for z: float in [-0.32, -0.06]:
				saw.append(_b("Mount", Vector3(0, 0.33, z), Vector3(0.06, 0.10, 0.055), DARK))
			for i in 19:
				saw.append(_b("Tooth", Vector3(0, 0.17, 0.025 + i * 0.036), Vector3(0.054, 0.158, 0.013), DARK, Vector3(-0.1, 0, 0)))
			parts.append(_part("motor_saw", "Hold attack to saw", material, 4.8, saw))
		"felled_tree":
			title = "Branch Manager"
			paint = Color("806345")
			material = "wood"
			parts.append(_part("whole_tree", "Entire Landscaping Tree", material, 32.0, [
				_c("Trunk", Vector3.ZERO, 0.27, 3.1, paint, 0.16, Vector3(PI/2, 0, 0)),
				_c("CutEnd", Vector3(0, 0, -1.55), 0.264, 0.014, Color("c8a76c"), -1, Vector3(PI/2, 0, 0)),
				_s("Foliage", Vector3(-0.41, 0.07, 1.27), Vector3(1.77, 1.85, 1.62), Color("607b4b")),
				_s("Foliage", Vector3(0.5, 0, 1.6), Vector3(1.71, 1.8, 1.75), Color("708f53")),
				_s("Foliage", Vector3(0, 0, 2.18), Vector3(1.75, 1.65, 1.8), Color("789559"))]))
		"shrub":
			title = "Boxwood Shrub"
			paint = Color("638242")
			material = "wood"
			parts.append(_part("shrub", title, material, 4.2, [
				_s("Crown", Vector3(0, 0.48, 0), Vector3(0.78, 0.75, 0.68), paint),
				_s("Leaves", Vector3(0.24, 0.43, 0.03), Vector3(0.45, 0.53, 0.52), Color("78994e")),
				_c("RootBall", Vector3(0, 0.12, 0), 0.25, 0.24, Color("735845"))]))
		"fence_board":
			title = "Loose Fence Board"
			paint = Color("a6875d")
			material = "wood"
			parts.append(_part("board", title, material, 2.4, [
				_b("Slat", Vector3(0, 0.055, 0), Vector3(0.24, 0.11, 1.18), paint)]))
		"garden_rock":
			title = "Landscaping Stone"
			paint = Color("899389")
			material = "stone"
			parts.append(_part("stone", title, material, 4.8, [
				_s("Stone", Vector3(0, 0.25, 0), Vector3(0.65, 0.5, 0.52), paint)]))
		"helicopter_wreck":
			title = "Helicopter Wreckage"
			paint = Color("854e4e")
			material = "metal"
			parts.append(_part("rotor_blade", "Rotor Blade", material, 8.0, [
				_b("Blade", Vector3(0, 0, -0.19), Vector3(0.22, 0.09, 1.65), DARK),
				_b("Mount", Vector3(0, 0, 0.67), Vector3(0.30, 0.12, 0.24), STEEL)]))
			parts.append(_part("landing_skid", "Landing Skid", material, 6.0, [
				_b("Runner", Vector3(0, -0.12, 0), Vector3(0.16, 0.16, 1.54), DARK),
				_b("Strut", Vector3(0, 0.106, 0.40), Vector3(0.13, 0.41, 0.15), STEEL),
				_b("BentTip", Vector3(0, -0.03, -0.75), Vector3(0.15, 0.28, 0.18), DARK, Vector3(-0.46, 0, 0))]))
			parts.append(_part("cowling", "Cowling Panel", material, 11.0, [
				_b("Panel", Vector3.ZERO, Vector3(0.88, 0.14, 0.76), paint),
				_b("Seam", Vector3(0.29, 0.06, 0), Vector3(0.10, 0.07, 0.71), DARK)]))
		"chair":
			title = "Executive Chair"
			paint = Color("596575")
			material = "metal"
			for side in [-1.0, 1.0]:
				parts.append(_part("left_arm" if side < 0 else "right_arm", "Chair Arm", "metal", 1.2, [
					_b("ArmSupport", Vector3(side * 0.30, 0.59, 0.06), Vector3(0.035, 0.25, 0.035), STEEL),
					_b("ArmPad", Vector3(side * 0.30, 0.72, 0), Vector3(0.08, 0.05, 0.32), DARK)]))
			var back := [_b("BackSpine", Vector3(0, 0.74, 0.24), Vector3(0.08, 0.53, 0.06), STEEL),
				_b("Backrest", Vector3(0, 0.86, 0.235), Vector3(0.49, 0.36, 0.075), paint)]
			back.append(_b("BackSeam", Vector3(0, 0.86, 0.275), Vector3(0.44, 0.31, 0.009), Color("525969")))
			parts.append(_part("back", "Upholstered Back", "fabric", 3.0, back))
			var base := [_c("GasLift", Vector3(0, 0.28, 0), 0.045, 0.38, STEEL)]
			for i in range(5):
				var angle := TAU * float(i) / 5.0
				var direction := Vector3(sin(angle), 0, cos(angle))
				base.append(_b("Spoke", direction * 0.17 + Vector3(0, 0.12, 0), Vector3(0.055, 0.045, 0.34), STEEL, Vector3(0, angle, 0)))
				base.append(_c("Caster", direction * 0.32 + Vector3(0, 0.065, 0), 0.065, 0.075, DARK, -1, Vector3(0, 0, PI / 2)))
			parts.append(_part("base", "Five-Spoke Base", "metal", 5.0, base))
			parts.append(_part("seat", "Seat and Pan", "fabric", 3.2, [
				_b("SeatPan", Vector3(0, 0.47, 0), Vector3(0.55, 0.08, 0.51), DARK),
				_b("UpholsteredSeat", Vector3(0, 0.53, -0.015), Vector3(0.53, 0.09, 0.48), paint)]))
		"keyboard":
			title = "Deadline Keyboard"
			paint = Color("aca99b")
			for row in range(4):
				var keys: Array = []
				for column in range(14):
					keys.append(_b("Key", Vector3(-0.273 + column * 0.042, 0.074, -0.087 + row * 0.039), Vector3(0.034, 0.024, 0.030), AMBER if column == 0 and row == 0 else PAPER))
				parts.append(_part("key_row_%d" % row, "Key Row %d" % (row + 1), "plastic", 0.10, keys))
			parts.append(_part("spacebar", "Space Bar", "plastic", 0.06, [_b("SpaceBar", Vector3(-0.035, 0.074, 0.078), Vector3(0.25, 0.024, 0.028), PAPER)]))
			var body := [_b("Case", Vector3(0, 0.027, 0), Vector3(0.64, 0.054, 0.25), paint),
				_b("KeyWell", Vector3(0, 0.056, -0.012), Vector3(0.60, 0.012, 0.205), DARK)]
			for i in range(3):
				body.append(_b("StatusLED", Vector3(0.22 + i * 0.025, 0.058, 0.10), Vector3(0.009, 0.008, 0.008), AMBER))
			parts.append(_part("case", "Keyboard Case", "plastic", 0.7, body))
		"monitor":
			title = "Compliance CRT"
			paint = Color("a5a294")
			material = "glass"
			parts.append(_part("stand", "Swivel Stand", "metal", 2.0, [
				_b("Foot", Vector3(0, 0.035, 0.02), Vector3(0.37, 0.07, 0.32), DARK),
				_c("Swivel", Vector3(0, 0.10, 0.025), 0.09, 0.10, STEEL)]))
			var screen := [_b("ScreenRecess", Vector3(0, 0.41, -0.239), Vector3(0.53, 0.37, 0.012), DARK),
				_b("Glass", Vector3(0, 0.41, -0.248), Vector3(0.50, 0.35, 0.006), GLASS)]
			parts.append(_part("screen", "CRT Glass", "glass", 5.0, screen))
			parts.append(_part("bezel", "Control Bezel", "plastic", 1.5, [
				_b("TopRail", Vector3(0, 0.6125, -0.205), Vector3(0.62, 0.055, 0.12), paint),
				_b("BottomRail", Vector3(0, 0.1775, -0.205), Vector3(0.62, 0.115, 0.12), paint),
				_b("LeftRail", Vector3(-0.285, 0.41, -0.205), Vector3(0.05, 0.35, 0.12), paint),
				_b("RightRail", Vector3(0.285, 0.41, -0.205), Vector3(0.05, 0.35, 0.12), paint),
				_b("PowerButton", Vector3(0.245, 0.175, -0.270), Vector3(0.035, 0.022, 0.012), AMBER)]))
			var body := [_b("RearTube", Vector3(0, 0.375, 0.065), Vector3(0.50, 0.43, 0.43), paint)]
			for i in range(6):
				body.append(_b("CoolingVent", Vector3(0.253, 0.29 + i * 0.037, 0.09), Vector3(0.006, 0.012, 0.20), DARK))
			parts.append(_part("tube", "CRT Tube Housing", "glass", 9.0, body))
		"cushion":
			title = "Mandatory Comfort"
			paint = Color("7d6765")
			material = "fabric"
			var piping: Array = []
			for side in [-1.0, 1.0]:
				piping.append(_b("PipingX", Vector3(0, 0.105, side * 0.23), Vector3(0.55, 0.014, 0.012), paint.darkened(0.24)))
				piping.append(_b("PipingZ", Vector3(side * 0.27, 0.105, 0), Vector3(0.012, 0.014, 0.46), paint.darkened(0.24)))
			piping.append(_b("CareLabel", Vector3(0.275, 0.11, 0.12), Vector3(0.04, 0.012, 0.075), PAPER))
			parts.append(_part("piping", "Piped Seam", "fabric", 0.12, piping))
			var upper := [_b("UpperLoft", Vector3(0, 0.155, 0), Vector3(0.54, 0.13, 0.46), paint)]
			for x in [-0.13, 0.13]:
				for z in [-0.11, 0.11]:
					upper.append(_c("Tuft", Vector3(x, 0.22, z), 0.018, 0.004, AMBER))
			parts.append(_part("upper_loft", "Tufted Upper Loft", "fabric", 0.4, upper))
			parts.append(_part("lower_loft", "Lower Cushion", "fabric", 0.5, [_b("LowerLoft", Vector3(0, 0.055, 0), Vector3(0.54, 0.11, 0.46), paint)]))
		"rpg":
			title = "RPG: Rapid Performance Grader"
			paint = Color("899046")
			material = "metal"
			var steel := Color("3d4040")
			var rim := Color("62635b")
			var walnut := Color("ad6744")
			parts.append(_part("memo", "Urgent Memo", material, 1.8, [
				_rpg_band("NoseCap", -0.74, -0.72, 0.009, 0.015, rim),
				_rpg_band("OliveNose", -0.72, -0.57, 0.015, 0.077, paint),
				_rpg_band("OliveBody", -0.57, -0.47, 0.077, 0.075, paint),
				_rpg_band("OliveShoulder", -0.47, -0.41, 0.075, 0.037, paint),
				_rpg_band("OliveNeck", -0.41, -0.35, 0.037, 0.034, paint)]))
			var tube := [
				_rpg_band("Barrel", -0.35, 0.41, 0.041, 0.041, steel),
				_rpg_band("MuzzleRim", -0.35, -0.325, 0.049, 0.049, rim),
				_rpg_band("WalnutSleeve", -0.042, 0.32, 0.058, 0.051, walnut),
				_rpg_band("RearBell", 0.39, 0.53, 0.042, 0.077, steel),
				_rpg_band("BellLip", 0.53, 0.54, 0.079, 0.079, rim),
				_rpg_band("DarkRecess", 0.54, 0.541, 0.068, 0.068, Color("141617"))]
			for z: float in [-0.042, 0.205, 0.314]:
				var radius := lerpf(0.061, 0.054, inverse_lerp(-0.042, 0.314, z))
				tube.append(_rpg_band("SleeveBand", z, z + 0.012, radius, radius, rim))
			for z: float in [-0.245, -0.103]:
				tube.append(_b("WalnutGrip", Vector3(0, 0.132, z), Vector3(0.034, 0.147, 0.05), walnut, Vector3(-0.22, 0, 0)))
				tube.append(_b("GripCollar", Vector3(0, 0.188, z - 0.012), Vector3(0.045, 0.034, 0.062), steel))
			for z: float in [-0.31, -0.077]:
				tube.append(_b("Sight", Vector3(0, 0.292, z), Vector3(0.012, 0.064, 0.017), rim))
			parts.append(_part("tube", "Issue Resolved (empty tube)", material, 3.2, tube))
		"extinguisher":
			title = "Incident Response"
			paint = Color("943f36")
			material = "metal"
			var hose: Array = []
			var points := [Vector3(0, 0.67, 0.03), Vector3(0.15, 0.64, 0.03), Vector3(0.20, 0.49, 0.03), Vector3(0.20, 0.23, 0.03), Vector3(0.15, 0.19, 0.03)]
			for i in range(points.size() - 1):
				hose.append(_rod("Hose", points[i], points[i + 1], 0.018, DARK))
			hose.append(_rod("Nozzle", Vector3(0.15, 0.19, 0.03), Vector3(0.135, 0.35, 0.03), 0.033, STEEL))
			parts.append(_part("hose", "Hose and Nozzle", "plastic", 0.5, hose))
			parts.append(_part("handle", "Squeeze Handle", "metal", 0.4, [
				_b("LowerHandle", Vector3(0.005, 0.707, 0), Vector3(0.22, 0.025, 0.045), DARK),
				_b("SqueezeLever", Vector3(0.005, 0.756, 0), Vector3(0.22, 0.023, 0.045), STEEL, Vector3(0, 0, -0.12))]))
			parts.append(_part("gauge", "Pressure Gauge", "glass", 0.2, [
				_c("Gauge", Vector3(-0.045, 0.66, -0.056), 0.042, 0.024, PAPER, -1, Vector3(PI / 2, 0, 0)),
				_b("GaugeNeedle", Vector3(-0.035, 0.668, -0.070), Vector3(0.025, 0.007, 0.004), DARK)]))
			parts.append(_part("boot", "Rubber Boot", "plastic", 0.4, [_c("RubberBoot", Vector3(-0.045, 0.04, 0), 0.14, 0.08, DARK)]))
			var tank := [_c("PressureTank", Vector3(-0.045, 0.31, 0), 0.13, 0.51, paint),
				_c("Shoulder", Vector3(-0.045, 0.585, 0), 0.13, 0.08, paint, 0.065),
				_c("Valve", Vector3(-0.045, 0.66, 0), 0.035, 0.09, STEEL),
				_b("InstructionLabel", Vector3(-0.045, 0.33, -0.128), Vector3(0.14, 0.22, 0.012), PAPER)]
			for i in range(3):
				tank.append(_b("LabelLine", Vector3(-0.045, 0.28 + i * 0.04, -0.136), Vector3(0.10, 0.012, 0.004), paint))
			parts.append(_part("tank", "Pressurized Tank", "metal", 6.0, tank, "rocket"))
		"copier":
			title = "Bureaucracy XL"
			paint = Color("a8a597")
			var lid := [_b("ScannerLid", Vector3(-0.04, 0.89, 0.02), Vector3(0.68, 0.06, 0.62), PAPER),
				_b("Feeder", Vector3(-0.08, 0.955, 0.10), Vector3(0.43, 0.07, 0.32), paint)]
			for i in range(4):
				lid.append(_b("FeederSheet", Vector3(-0.08, 0.994 + i * 0.006, 0.10), Vector3(0.34, 0.004, 0.25), PAPER))
			parts.append(_part("scanner_lid", "Scanner Lid and Feeder", "plastic", 3.0, lid))
			var tray := [_b("OutputTray", Vector3(0.365, 0.655, 0.04), Vector3(0.21, 0.025, 0.42), DARK)]
			for i in range(5):
				tray.append(_b("OutputSheet", Vector3(0.34 + (i % 2) * 0.012, 0.675 + i * 0.007, 0.03), Vector3(0.21, 0.005, 0.30), PAPER))
			parts.append(_part("output_tray", "Output Tray", "plastic", 0.5, tray))
			for i in range(3):
				parts.append(_part("paper_drawer_%d" % i, "Paper Drawer", "plastic", 1.5, [
					_b("PaperDrawer", Vector3(-0.04, 0.19 + i * 0.20, -0.20), Vector3(0.58, 0.18, 0.25), PAPER),
					_b("DrawerPull", Vector3(-0.04, 0.24 + i * 0.20, -0.343), Vector3(0.18, 0.025, 0.03), DARK)]))
			var body := _shell(Vector3(-0.04, 0.43, 0), Vector3(0.64, 0.74, 0.62), paint)
			body.append_array([
				_b("ScannerBed", Vector3(-0.04, 0.83, 0), Vector3(0.70, 0.06, 0.66), DARK),
				_b("ControlPanel", Vector3(0.13, 0.865, -0.29), Vector3(0.27, 0.065, 0.12), DARK),
				_b("PanelDisplay", Vector3(0.085, 0.900, -0.29), Vector3(0.11, 0.005, 0.07), Color("58b6ad")),
				_c("StartButton", Vector3(0.22, 0.901, -0.29), 0.021, 0.007, AMBER),
				_b("OutputSlot", Vector3(0.284, 0.72, 0.04), Vector3(0.012, 0.10, 0.37), DARK)])
			body.append_array(_legs(0.48, 0.48, 0.08, 0.10, DARK))
			parts.append(_part("chassis", "Copier Chassis", "metal", 28.0, body))
		"toilet":
			title = "Executive Throne"
			material = "ceramic"
			parts.append(_part("tank_lid", "Tank Lid", "ceramic", 3.0, [_b("TankLid", Vector3(0, 0.88, 0.235), Vector3(0.51, 0.05, 0.25), PAPER)]))
			parts.append(_part("seat_lid", "Raised Seat Lid", "plastic", 0.9, [
				_s("SeatLid", Vector3(0, 0.65, 0.095), Vector3(0.39, 0.40, 0.045), PAPER),
				_c("Hinge", Vector3(0, 0.455, 0.09), 0.025, 0.30, STEEL, -1, Vector3(0, 0, PI / 2))]))
			parts.append(_part("seat_ring", "Open Seat Ring", "plastic", 0.8, [_torus("SeatRing", Vector3(0, 0.453, -0.16), Vector3(0.43, 0.04, 0.53), PAPER)]))
			parts.append(_part("flush", "Flush Lever", "metal", 0.2, [
				_c("FlushPivot", Vector3(-0.20, 0.78, 0.10), 0.025, 0.025, STEEL, -1, Vector3(PI / 2, 0, 0)),
				_b("FlushLever", Vector3(-0.15, 0.78, 0.075), Vector3(0.12, 0.025, 0.025), STEEL)]))
			parts.append(_part("tank", "Cistern", "ceramic", 9.0, _shell(Vector3(0, 0.665, 0.235), Vector3(0.47, 0.38, 0.21), PAPER, true)))
			parts.append(_part("bowl", "Bowl and Pedestal", "ceramic", 18.0, [
				_s("Foot", Vector3(0, 0.045, -0.025), Vector3(0.35, 0.09, 0.49), PAPER),
				_s("Pedestal", Vector3(0, 0.19, 0), Vector3(0.25, 0.34, 0.30), PAPER),
				_s("CurvedBowl", Vector3(0, 0.32, -0.13), Vector3(0.43, 0.24, 0.54), PAPER),
				_s("DarkInterior", Vector3(0, 0.439, -0.16), Vector3(0.31, 0.025, 0.40), DARK),
				_s("Water", Vector3(0, 0.452, -0.16), Vector3(0.18, 0.008, 0.25), GLASS),
				_torus("BowlLip", Vector3(0, 0.425, -0.16), Vector3(0.44, 0.055, 0.54), PAPER)]))
		"desk", "table":
			var desk := kind == "desk"
			title = "Deadline Desk" if desk else "Consensus Table"
			paint = Color("864a32") if desk else Color("74503b")
			material = "wood"
			var width := 1.50 if desk else 2.10
			var depth := 0.75 if desk else 1.0
			if desk:
				for i in range(2):
					parts.append(_part("drawer_%d" % i, "Desk Drawer", "wood", 2.0, [
						_b("Drawer", Vector3(0.48, 0.43 + i * 0.19, -0.04), Vector3(0.40, 0.16, 0.58), paint),
						_b("Pull", Vector3(0.48, 0.43 + i * 0.19, -0.35), Vector3(0.14, 0.025, 0.04), Color("a48b62"))]))
				var carcass := [_b("Panel", Vector3(0, 0.47, 0.29), Vector3(1.30, 0.40, 0.035), paint)]
				for dx in [0.252, 0.708]:
					carcass.append(_b("PedestalSide", Vector3(dx, 0.39, -0.035), Vector3(0.030, 0.66, 0.63), paint.darkened(0.16)))
					for h in [0.38, 0.57]:
						carcass.append(_b("DrawerRunner", Vector3(dx+signf(0.48-dx)*0.019,h,-0.035),Vector3(0.009,0.018,0.53), STEEL))
				carcass.append(_b("PedestalFloor", Vector3(0.48, 0.08, -0.035), Vector3(0.45, 0.04, 0.63), paint.darkened(0.28)))
				parts.append(_part("modesty_panel", "Desk Carcass", "wood", 4.0, carcass))
			var supports := _legs(width - 0.18, depth - 0.18, 0.71, 0.055, STEEL)
			for side in [-1.0, 1.0]:
				supports.append(_b("Apron", Vector3(0, 0.66, side * (depth - 0.18) / 2), Vector3(width - 0.18, 0.08, 0.035), STEEL))
			parts.append(_part("supports", "Legs and Apron", "metal", 8.0, supports))
			parts.append(_part("top", "Desktop" if desk else "Tabletop", "wood", 12.0 if desk else 19.0, [
				_b("Top", Vector3(0, 0.745, 0), Vector3(width, 0.07, depth), paint),
				_b("EdgeBand", Vector3(0, 0.737, -depth / 2 - 0.003), Vector3(width, 0.035, 0.006), DARK)]))
		"cabinet", "fridge", "server_rack":
			var fridge := kind == "fridge"
			var server := kind == "server_rack"
			title = "Office Cold Storage" if fridge else ("Uptime Liability" if server else "Records Cabinet")
			paint = Color("bebbaa") if fridge else (DARK if server else Color("838578"))
			material = "metal"
			var width := 0.72 if fridge else 0.80
			var depth := 0.72 if fridge else 0.65
			var height := 1.75 if fridge else 1.90
			if server:
				for i in range(5):
					var y := 0.28 + i * 0.30
					var unit := [_b("Server", Vector3(0, y, -0.03), Vector3(0.68, 0.22, 0.55), STEEL)]
					for j in range(6):
						unit.append(_b("DriveBay", Vector3(-0.26 + j * 0.10, y, -0.31), Vector3(0.07, 0.13, 0.014), DARK))
						unit.append(_b("ActivityLED", Vector3(-0.26 + j * 0.10, y + 0.045, -0.32), Vector3(0.012, 0.008, 0.006), AMBER))
					parts.append(_part("server_%d" % i, "Rack Server %d" % (i + 1), "metal", 7.0, unit))
			else:
				for i in range(2):
					var size := Vector3(width, height * 0.5 - 0.03, 0.05) if fridge else Vector3(width * 0.5 - 0.01, height - 0.08, 0.035)
					var pos := Vector3(0, height * (0.25 + 0.5 * i), -depth / 2) if fridge else Vector3((i - 0.5) * width / 2, height / 2, -depth / 2)
					parts.append(_part("door_%d" % i, "Freezer Door" if fridge and i == 1 else "Door", "metal", 4.0, [
						_b("DoorPanel", pos, size, paint),
						_b("Handle", pos + Vector3(size.x * 0.30, 0, -0.055), Vector3(0.025, 0.23, 0.065), STEEL)]))
				for i in range(3):
					parts.append(_part("shelf_%d" % i, "Storage Shelf", "glass" if fridge else "metal", 1.5, [
						_b("Shelf", Vector3(0, 0.35 + i * 0.44, 0), Vector3(width - 0.08, 0.025, depth - 0.10), GLASS if fridge else STEEL)]))
			parts.append(_part("body", "Rack Frame" if server else "Storage Body", "metal", 25.0, _shell(Vector3(0, height / 2, 0), Vector3(width, height, depth), paint)))
		"couch":
			title = "Performance Lounge"
			paint = Color("695761")
			material = "fabric"
			for i in range(3):
				parts.append(_part("cushion_%d" % i, "Seat Cushion", "fabric", 1.8, [
					_b("Cushion", Vector3((i - 1) * 0.52, 0.43, -0.04), Vector3(0.50, 0.18, 0.57), paint),
					_b("Piping", Vector3((i - 1) * 0.52, 0.43, -0.331), Vector3(0.49, 0.018, 0.012), paint.darkened(0.2))]))
			for side in [-1.0, 1.0]:
				parts.append(_part("left_arm" if side < 0 else "right_arm", "Sofa Arm", "fabric", 4.0, [_b("Arm", Vector3(side * 0.88, 0.47, 0), Vector3(0.22, 0.46, 0.80), paint)]))
			parts.append(_part("back", "Sofa Back", "fabric", 9.0, [_b("Back", Vector3(0, 0.65, 0.32), Vector3(1.55, 0.52, 0.20), paint)]))
			var body := [_b("Frame", Vector3(0, 0.245, 0), Vector3(1.80, 0.19, 0.73), DARK)]
			body.append_array(_legs(1.60, 0.57, 0.15, 0.09, STEEL))
			parts.append(_part("frame", "Sofa Frame and Feet", "wood", 16.0, body))
		"plant":
			title = "Growth Initiative"
			paint = Color("616e4f")
			material = "wood"
			for i in range(3):
				var angle := i * TAU / 3.0
				var end := Vector3(sin(angle) * 0.28, 0.85 + i * 0.11, cos(angle) * 0.28)
				parts.append(_part("branch_%d" % i, "Leafy Branch", "wood", 0.4, [
					_rod("Stem", Vector3(0, 0.30, 0), end, 0.014, Color("866747")),
					_s("LeafCluster", end, Vector3(0.35, 0.20, 0.28), paint),
					_s("LeafTip", end + Vector3(0, 0.12, 0), Vector3(0.15, 0.22, 0.15), paint)]))
			parts.append(_part("pot", "Planter and Soil", "ceramic", 6.0, [
				_c("Pot", Vector3(0, 0.16, 0), 0.15, 0.32, Color("b57856"), 0.21),
				_c("Soil", Vector3(0, 0.322, 0), 0.18, 0.015, DARK),
				_torus("PotRim", Vector3(0, 0.32, 0), Vector3(0.44, 0.055, 0.44), Color("b57856"))]))
		"bin":
			title = "Suggestion Box"
			paint = Color("72766a")
			material = "metal"
			parts.append(_part("lid", "Bin Lid", "metal", 1.0, [
				_c("Lid", Vector3(0, 0.57, 0), 0.235, 0.035, paint),
				_b("Handle", Vector3(0, 0.605, 0), Vector3(0.14, 0.045, 0.045), DARK)]))
			parts.append(_part("liner", "Waste Bag", "fabric", 1.2, [_s("Bag", Vector3(0, 0.34, 0), Vector3(0.36, 0.39, 0.36), DARK)]))
			var body := [_c("Bottom", Vector3(0, 0.025, 0), 0.22, 0.05, paint),
				_torus("Rim", Vector3(0, 0.535, 0), Vector3(0.46, 0.035, 0.46), paint)]
			for i in range(12):
				var angle := i * TAU / 12
				body.append(_b("Slat", Vector3(sin(angle) * 0.211, 0.285, cos(angle) * 0.211), Vector3(0.105, 0.50, 0.025), paint, Vector3(0, angle, 0)))
			parts.append(_part("basket", "Waste Basket", "metal", 2.5, body))
		"lamp":
			title = "Overtime Light"
			paint = Color("b2a386")
			material = "metal"
			parts.append(_part("shade", "Lamp Shade", "metal", 0.7, [
				_c("Shade", Vector3(0, 1.35, 0), 0.28, 0.30, paint, 0.12),
				_c("ShadeInterior", Vector3(0, 1.196, 0), 0.245, 0.008, PAPER)]))
			parts.append(_part("bulb", "Light Bulb", "glass", 0.12, [_s("Bulb", Vector3(0, 1.185, 0), Vector3(0.075, 0.105, 0.075), AMBER)]))
			parts.append(_part("stem", "Lamp Stem", "metal", 1.0, [
				_c("Stem", Vector3(0, 0.64, 0), 0.022, 1.16, STEEL),
				_b("Switch", Vector3(0.028, 1.05, 0), Vector3(0.035, 0.045, 0.03), DARK)]))
			parts.append(_part("base", "Weighted Lamp Base", "metal", 5.0, [_c("Base", Vector3(0, 0.035, 0), 0.24, 0.07, DARK)]))
		"whiteboard":
			title = "Action Items"
			material = "metal"
			parts.append(_part("tray", "Marker Tray", "metal", 0.5, [
				_b("Tray", Vector3(0, 0.68, -0.10), Vector3(1.15, 0.025, 0.14), STEEL),
				_b("Eraser", Vector3(0.32, 0.715, -0.11), Vector3(0.13, 0.045, 0.055), DARK),
				_rod("Marker", Vector3(-0.30, 0.705, -0.11), Vector3(-0.13, 0.705, -0.11), 0.009, Color("b93e39"))]))
			var supports: Array = []
			for x in [-0.57, 0.57]:
				supports.append(_b("Upright", Vector3(x, 0.57, 0.025), Vector3(0.035, 1.08, 0.035), STEEL))
				supports.append(_b("Foot", Vector3(x, 0.04, 0), Vector3(0.07, 0.08, 0.65), DARK))
			parts.append(_part("stand", "Board Stand", "metal", 6.0, supports))
			var board := [_b("Board", Vector3(0, 1.20, 0), Vector3(1.36, 0.96, 0.035), PAPER)]
			for y in [0.70, 1.70]:
				board.append(_b("FrameRail", Vector3(0, y, 0), Vector3(1.44, 0.04, 0.06), STEEL))
			for x in [-0.70, 0.70]:
				board.append(_b("FrameSide", Vector3(x, 1.20, 0), Vector3(0.04, 0.96, 0.06), STEEL))
			for i in range(3):
				board.append(_b("Bullet", Vector3(-0.48, 1.44 - i * 0.19, -0.021), Vector3(0.025, 0.025, 0.006), GLASS))
				board.append(_b("ActionItem", Vector3(-0.05, 1.44 - i * 0.19, -0.021), Vector3(0.65 - i * 0.12, 0.012, 0.006), GLASS))
			parts.append(_part("board", "Framed Whiteboard", "metal", 8.0, board))
		"water_cooler":
			title = "Office Gossip"
			paint = Color("bbbba9")
			parts.append(_part("bottle", "Water Bottle", "plastic", 10.0, [
				_c("Bottle", Vector3(0, 1.18, 0), 0.20, 0.39, Color("647c91")),
				_c("Shoulder", Vector3(0, 0.955, 0), 0.065, 0.06, Color("647c91"), 0.20),
				_c("Neck", Vector3(0, 0.90, 0), 0.065, 0.05, GLASS)]))
			for i in range(2):
				parts.append(_part("tap_%d" % i, "Water Tap", "plastic", 0.15, [
					_b("Tap", Vector3(-0.10 + i * 0.20, 0.70, -0.265), Vector3(0.045, 0.07, 0.10), Color("b93e39") if i == 0 else Color("58a5aa"))]))
			parts.append(_part("drip_tray", "Drip Tray", "plastic", 0.3, [_b("Tray", Vector3(0, 0.51, -0.27), Vector3(0.33, 0.035, 0.18), DARK)]))
			parts.append(_part("body", "Cooler Body", "plastic", 12.0, [
				_b("Body", Vector3(0, 0.45, 0), Vector3(0.44, 0.90, 0.43), paint),
				_b("TapRecess", Vector3(0, 0.67, -0.22), Vector3(0.34, 0.29, 0.012), DARK),
				_b("Vent", Vector3(0, 0.22, -0.22), Vector3(0.30, 0.16, 0.012), STEEL)]))
		"coffee_machine":
			title = "Productivity Drip"
			paint = Color("6b5347")
			parts.append(_part("carafe", "Coffee Carafe", "glass", 1.0, [
				_c("Coffee", Vector3(-0.04, 0.17, -0.045), 0.10, 0.18, GLASS),
				_c("Lid", Vector3(-0.04, 0.275, -0.045), 0.105, 0.03, DARK),
				_torus("Handle", Vector3(0.08, 0.18, -0.045), Vector3(0.15, 0.03, 0.16), DARK, Vector3(PI / 2, 0, 0))]))
			parts.append(_part("filter", "Filter Basket", "plastic", 0.3, [_c("Filter", Vector3(-0.04, 0.35, -0.045), 0.105, 0.11, DARK, 0.13)]))
			parts.append(_part("reservoir", "Water Reservoir", "plastic", 0.7, [
				_b("Reservoir", Vector3(0, 0.29, 0.15), Vector3(0.26, 0.37, 0.14), paint),
				_b("WaterLevel", Vector3(0.135, 0.29, 0.15), Vector3(0.008, 0.25, 0.035), GLASS)]))
			parts.append(_part("body", "Brewer and Hotplate", "metal", 2.8, [
				_b("Base", Vector3(0, 0.035, 0), Vector3(0.34, 0.07, 0.44), DARK),
				_b("Spine", Vector3(-0.14, 0.24, 0.03), Vector3(0.04, 0.41, 0.31), paint),
				_b("Top", Vector3(0, 0.445, 0), Vector3(0.34, 0.06, 0.44), paint),
				_c("Hotplate", Vector3(-0.04, 0.075, -0.045), 0.115, 0.015, STEEL),
				_b("Switch", Vector3(0.13, 0.04, -0.224), Vector3(0.025, 0.025, 0.008), AMBER)]))
		"microwave":
			title = "Reheated Ambition"
			paint = Color("bbbba9")
			material = "metal"
			parts.append(_part("door", "Microwave Door", "glass", 2.0, [
				_b("Door", Vector3(-0.05, 0.18, -0.228), Vector3(0.42, 0.31, 0.035), DARK),
				_b("Window", Vector3(-0.08, 0.18, -0.248), Vector3(0.29, 0.21, 0.008), GLASS),
				_b("Handle", Vector3(0.12, 0.18, -0.28), Vector3(0.025, 0.22, 0.055), STEEL)]))
			parts.append(_part("turntable", "Glass Turntable", "glass", 0.7, [_c("Plate", Vector3(-0.04, 0.065, 0), 0.17, 0.012, GLASS)]))
			var body := _shell(Vector3(0, 0.18, 0), Vector3(0.56, 0.36, 0.44), paint)
			body.append(_b("Controls", Vector3(0.22, 0.18, -0.225), Vector3(0.09, 0.31, 0.025), DARK))
			body.append(_b("Timer", Vector3(0.22, 0.27, -0.241), Vector3(0.065, 0.04, 0.007), Color("58b6ad")))
			for i in range(3):
				body.append(_b("Button", Vector3(0.22, 0.10 + i * 0.043, -0.242), Vector3(0.045, 0.02, 0.008), PAPER))
			parts.append(_part("body", "Microwave Chassis", "metal", 10.0, body))
		"sink":
			title = "Wash Your Hands"
			material = "ceramic"
			parts.append(_part("faucet", "Gooseneck Faucet", "metal", 1.0, [
				_rod("Riser", Vector3(0, 0.86, 0.20), Vector3(0, 1.12, 0.20), 0.025, STEEL),
				_rod("Spout", Vector3(0, 1.12, 0.20), Vector3(0, 1.12, -0.03), 0.025, STEEL),
				_c("Outlet", Vector3(0, 1.095, -0.03), 0.03, 0.05, STEEL)]))
			for side in [-1.0, 1.0]:
				parts.append(_part("hot_tap" if side < 0 else "cold_tap", "Tap Handle", "metal", 0.3, [
					_c("Tap", Vector3(side * 0.18, 0.895, 0.20), 0.035, 0.07, STEEL),
					_b("Handle", Vector3(side * 0.18, 0.935, 0.20), Vector3(0.11, 0.025, 0.035), STEEL)]))
			parts.append(_part("pedestal", "Sink Pedestal and Trap", "ceramic", 9.0, [
				_s("Pedestal", Vector3(0, 0.38, 0.12), Vector3(0.25, 0.76, 0.26), PAPER),
				_rod("DrainPipe", Vector3(0, 0.77, 0), Vector3(0, 0.52, 0), 0.035, STEEL),
				_rod("Trap", Vector3(0, 0.52, 0), Vector3(0, 0.52, 0.20), 0.035, STEEL)]))
			parts.append(_part("basin", "Ceramic Basin", "ceramic", 12.0, [
				_s("Basin", Vector3(0, 0.79, 0), Vector3(0.64, 0.19, 0.48), PAPER),
				_s("Interior", Vector3(0, 0.886, -0.035), Vector3(0.49, 0.022, 0.32), GLASS),
				_torus("Rim", Vector3(0, 0.89, -0.02), Vector3(0.64, 0.045, 0.46), PAPER),
				_c("Drain", Vector3(0, 0.900, -0.035), 0.026, 0.008, STEEL),
				_b("TapDeck", Vector3(0, 0.845, 0.20), Vector3(0.58, 0.06, 0.13), PAPER)]))
		"dispenser":
			title = "Hygiene Compliance"
			paint = Color("bbbba9")
			parts.append(_part("pump", "Soap Pump", "plastic", 0.15, [
				_c("PumpStem", Vector3(0, 0.33, 0), 0.022, 0.07, DARK),
				_b("Spout", Vector3(0, 0.375, -0.045), Vector3(0.06, 0.025, 0.16), DARK),
				_c("Nozzle", Vector3(0, 0.355, -0.115), 0.013, 0.03, DARK)]))
			parts.append(_part("bottle", "Soap Bottle", "plastic", 0.7, [
				_b("Bottle", Vector3(0, 0.145, 0), Vector3(0.18, 0.29, 0.14), paint),
				_b("Label", Vector3(0, 0.15, -0.074), Vector3(0.13, 0.15, 0.008), PAPER),
				_b("CrossHorizontal", Vector3(0, 0.17, -0.080), Vector3(0.08, 0.022, 0.004), Color("367c80")),
				_b("CrossVertical", Vector3(0, 0.17, -0.080), Vector3(0.022, 0.08, 0.004), Color("367c80"))]))
		"phone":
			title = "Unscheduled Call"
			paint = Color("aba79b")
			parts.append(_part("handset", "Telephone Handset", "plastic", 0.4, [
				_b("Grip", Vector3(0, 0.155, 0.055), Vector3(0.27, 0.045, 0.055), DARK),
				_b("Earpiece", Vector3(-0.14, 0.135, 0.055), Vector3(0.075, 0.065, 0.095), DARK),
				_b("Mouthpiece", Vector3(0.14, 0.135, 0.055), Vector3(0.075, 0.065, 0.095), DARK)]))
			var keypad := [_b("KeypadPlate", Vector3(0.015, 0.092, -0.06), Vector3(0.13, 0.015, 0.13), DARK)]
			for row in range(4):
				for column in range(3):
					keypad.append(_b("Key", Vector3(-0.025 + column * 0.04, 0.107, -0.107 + row * 0.03), Vector3(0.03, 0.016, 0.02), PAPER))
			parts.append(_part("keypad", "Dial Keypad", "plastic", 0.12, keypad))
			var body := [_b("Base", Vector3(0, 0.04, 0), Vector3(0.33, 0.08, 0.29), paint),
				_b("Cradle", Vector3(0, 0.10, 0.08), Vector3(0.25, 0.04, 0.075), paint),
				_b("MessageLED", Vector3(-0.12, 0.085, -0.09), Vector3(0.016, 0.01, 0.025), AMBER)]
			for i in range(9):
				body.append(_torus("CordCoil", Vector3(-0.19, 0.025 + i * 0.011, 0.035), Vector3(0.033, 0.008, 0.033), DARK))
			parts.append(_part("base", "Phone Base and Cord", "plastic", 0.8, body))
	return _finish(title, paint, material, parts)


static func _finish(title: String, color: Color, material: String, parts: Array) -> Dictionary:
	var ids := PackedStringArray()
	var components: Dictionary = {}
	var full := AABB()
	for part in parts:
		var bounds := AABB()
		var first := true
		for descriptor in part.geometry:
			var box: AABB = descriptor.transform * descriptor.mesh.get_aabb()
			bounds = box if first else bounds.merge(box)
			first = false
		var extent := bounds.size[bounds.size.max_axis_index()]
		var mass: float = part.mass
		var soft: bool = part.material == "fabric"
		var data := {"id": part.id, "title": part.title, "bounds": bounds,
			"damage": clampf(16.0 + sqrt(mass) * 8.0 - (5.0 if soft else 0.0), 12.0, 65.0),
			"speed": clampf(72.0 / (1.0 + sqrt(mass) * 0.19), 24.0, 72.0),
			"knockback": clampf(3.0 + sqrt(mass) * 2.3, 3.0, 17.0),
			"recovery": clampf(0.14 + sqrt(mass) * 0.085, 0.16, 0.65),
			"material": part.material, "throw_scale": 1.0,
			"heavy": mass >= 5.0 or extent >= 0.85, "special": part.special, "mass": mass}
		if part.id == "memo":
			data.speed = 48.0
		elif title == "Helicopter Key":
			data.damage = 50.0
		elif title == "Cuck Chair":
			data.damage = 99.0
			data.speed = 29.0
		elif FOOD.has(part.id):
			data.damage = FOOD[part.id].damage
			data.speed = 24.0
			data.knockback = 1.0
		data.make_read_only()
		part.geometry.make_read_only()
		var entry := {"spec": data, "geometry": part.geometry}
		entry.make_read_only()
		components[part.id] = entry
		full = bounds if ids.is_empty() else full.merge(bounds)
		ids.append(part.id)
	var first_spec: Dictionary = components[ids[0]].spec
	var info := {"title": title, "color": color, "material": material,
		"ammo": ids.size(), "component_count": ids.size(), "damage": first_spec.damage,
		"speed": first_spec.speed, "knockback": first_spec.knockback, "recovery": first_spec.recovery}
	info.make_read_only()
	components.make_read_only()
	var recipe := {"spec": info, "ids": ids, "components": components, "bounds": full}
	recipe.make_read_only()
	return recipe


static func _b(label: String, position: Vector3, size: Vector3, color: Color, rotation: Vector3 = Vector3.ZERO) -> Dictionary:
	return _geometry("box", label, position, size, color, rotation)


## Lathed sections of the RPG silhouette, ordered from the nose (-Z) to the rear.
static func _rpg_band(label: String, front: float, rear: float, front_radius: float, rear_radius: float, color: Color) -> Dictionary:
	return _c(label, Vector3(0, 0.23, (front + rear) * 0.5), front_radius, rear - front, color, rear_radius, Vector3(PI / 2, 0, 0))


static func _c(label: String, position: Vector3, radius: float, height: float, color: Color, top: float = -1.0, rotation: Vector3 = Vector3.ZERO) -> Dictionary:
	return _geometry("cylinder", label, position, Vector3(radius, height, radius if top < 0 else top), color, rotation)


static func _s(label: String, position: Vector3, size: Vector3, color: Color) -> Dictionary:
	return _geometry("sphere", label, position, size, color)


static func _torus(label: String, position: Vector3, size: Vector3, color: Color, rotation: Vector3 = Vector3.ZERO) -> Dictionary:
	return _geometry("torus", label, position, size, color, rotation)


static func _rod(label: String, start: Vector3, end: Vector3, radius: float, color: Color) -> Dictionary:
	var direction := end - start
	return _c(label, (start + end) / 2, radius, direction.length(), color, -1,
		Basis(Quaternion(Vector3.UP, direction.normalized())).get_euler())


static func _legs(width: float, depth: float, height: float, thickness: float, color: Color) -> Array:
	var geometry: Array = []
	for x in [-width / 2, width / 2]:
		for z in [-depth / 2, depth / 2]:
			geometry.append(_b("Leg", Vector3(x, height / 2, z), Vector3(thickness, height, thickness), color))
	return geometry


static func _shell(center: Vector3, size: Vector3, color: Color, open_top: bool = false) -> Array:
	# Actual walls, not a solid cube behind removable doors/drawers.
	var t := 0.035
	var walls := [
		_b("Bottom", center + Vector3(0, -(size.y - t) / 2, 0), Vector3(size.x, t, size.z), color),
		_b("Back", center + Vector3(0, 0, (size.z - t) / 2), Vector3(size.x, size.y, t), color)]
	for side in [-1.0, 1.0]:
		walls.append(_b("Side", center + Vector3(side * (size.x - t) / 2, 0, 0), Vector3(t, size.y, size.z), color))
	if open_top:
		walls.append(_b("Front", center + Vector3(0, 0, -(size.z - t) / 2), Vector3(size.x, size.y, t), color))
	else:
		walls.append(_b("Top", center + Vector3(0, (size.y - t) / 2, 0), Vector3(size.x, t, size.z), color))
	return walls


static func _geometry(type: String, label: String, position: Vector3, size: Vector3, color: Color, rotation: Vector3 = Vector3.ZERO) -> Dictionary:
	# Spheres/rings are unit meshes with descriptor-local scaling.
	var key := [type, Vector3.ONE if type in ["sphere", "torus"] else size]
	if not _meshes.has(key):
		var mesh: PrimitiveMesh
		match type:
			"box":
				var box := BoxMesh.new()
				box.size = size
				mesh = box
			"cylinder":
				var cylinder := CylinderMesh.new()
				cylinder.bottom_radius = size.x
				cylinder.height = size.y
				cylinder.top_radius = size.z
				cylinder.radial_segments = 12
				cylinder.rings = 1
				mesh = cylinder
			"sphere":
				var sphere := SphereMesh.new()
				sphere.radius = 0.5
				sphere.height = 1.0
				sphere.radial_segments = 20
				sphere.rings = 11 # Include the equator used by the convex hull.
				mesh = sphere
			"torus":
				var torus := TorusMesh.new()
				torus.inner_radius = 0.34
				torus.outer_radius = 0.5
				torus.rings = 24
				torus.ring_segments = 10
				mesh = torus
		_meshes[key] = mesh
	if not _materials.has(color):
		var surface := StandardMaterial3D.new()
		surface.albedo_color = color
		surface.metallic = 0.65 if color == STEEL else 0.0
		surface.roughness = 0.38 if color == STEEL else 0.78
		if color == OBJECTIVE_GLOW:
			surface.emission_enabled = true
			surface.emission = OBJECTIVE_GLOW
			surface.emission_energy_multiplier = OBJECTIVE_GLOW_ENERGY
		_materials[color] = surface
	var basis := Basis.from_euler(rotation)
	if type == "sphere":
		basis = basis.scaled_local(size)
	elif type == "torus":
		basis = basis.scaled_local(Vector3(size.x, size.y / 0.16, size.z))
	var descriptor := {"name": label, "mesh": _meshes[key], "material": _materials[color],
		"transform": Transform3D(basis, position)}
	descriptor.make_read_only()
	return descriptor


static func validate_recipes() -> bool:
	var valid := true
	for kind in kinds():
		var ids := component_ids(kind)
		var seen: Dictionary = {}
		if ids.is_empty() or spec(kind).ammo != ids.size():
			push_error("Invalid component count: " + kind)
			valid = false
		for id in ids:
			var data := component(kind, id)
			var bounds: AABB = data.bounds
			var extent := bounds.size[bounds.size.max_axis_index()]
			if seen.has(id) or id.is_empty() or id.validate_node_name() != id or not bounds.has_volume():
				push_error("Invalid component identity/bounds: %s/%s" % [kind, id])
				valid = false
			seen[id] = true
			if data.title.is_empty() or data.material.is_empty() or data.damage <= 0 or data.speed <= 0 or data.knockback <= 0 or data.recovery <= 0:
				push_error("Invalid component stats: %s/%s" % [kind, id])
				valid = false
			if data.throw_scale != 1.0:
				push_error("Invalid throw scale: %s/%s" % [kind, id])
				valid = false
			if data.heavy != (data.mass >= 5.0 or extent >= 0.85):
				push_error("Invalid physical weight class: %s/%s" % [kind, id])
				valid = false
			if data.special != ("rocket" if kind == "extinguisher" and id == "tank" else ""):
				push_error("Invalid special: %s/%s" % [kind, id])
				valid = false
		if assembly_bounds(kind, ids) != _get_recipe(kind).bounds or assembly_bounds(kind, PackedStringArray()) != AABB():
			push_error("Invalid aggregate: " + kind)
			valid = false
	return valid
