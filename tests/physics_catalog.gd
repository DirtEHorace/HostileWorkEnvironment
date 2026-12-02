extends SceneTree
## godot --headless --path . --script tests/physics_catalog.gd

const Catalog = preload("res://remake/weapon_catalog.gd")
var failures := 0


func _initialize() -> void:
	var singles := 0
	var components := 0
	for kind in Catalog.kinds():
		var ids := Catalog.component_ids(kind)
		var mass := 0.0
		var weighted := Vector3.ZERO
		var count := 0
		for id in ids:
			components += 1
			var data := Catalog.component(kind, id)
			var selection := PackedStringArray([id])
			var shapes := Catalog.physics_shapes(kind, selection)
			var label := kind + "/" + id
			var shape_budget := 24 if kind in ["rpg", "chainsaw", "leaf_blower"] else 8
			check(shapes.size() >= 1 and shapes.size() <= shape_budget, label + " shape budget")
			check(shapes.is_read_only(), label + " immutable array")
			if shapes.size() == 1:
				singles += 1
			count += shapes.size()
			mass += float(data.mass)
			weighted += data.bounds.get_center() * float(data.mass)
			check(Catalog.physics_mass(kind, selection) > 0.05, label + " positive authored mass")
			check(Catalog.physics_center(kind, selection).is_equal_approx(data.bounds.get_center()), label + " centroid")
			check(data.throw_scale == 1.0, label + " original scale")
			for descriptor in shapes:
				check(descriptor.is_read_only() and descriptor.component_id == id, label + " descriptor")
				check(descriptor.shape is BoxShape3D or descriptor.shape is CylinderShape3D or descriptor.shape is SphereShape3D or descriptor.shape is ConvexPolygonShape3D, label + " dynamic-safe shape")
				var placement: Transform3D = descriptor.transform
				check(placement.is_finite() and placement.basis.get_scale().is_equal_approx(Vector3.ONE), label + " rigid transform")
				var bounds: AABB = placement * descriptor.shape.get_debug_mesh().get_aabb()
				check(bounds.has_volume() and data.bounds.grow(0.003).encloses(bounds), label + " collision within visual bounds")
			check(Catalog.physics_shapes(kind, selection)[0].shape == shapes[0].shape, label + " shared cache")
		check(is_equal_approx(Catalog.physics_mass(kind, ids), mass), kind + " mass sum")
		var center := Catalog.physics_center(kind, ids)
		check(center.is_finite() and center.is_equal_approx(weighted / mass), kind + " weighted finite COM")
		check(Catalog.physics_shapes(kind, ids).size() == count, kind + " aggregate shapes")
		var material := Catalog.physics_material(kind, ids)
		check(material.friction >= 0.499 and material.friction <= 0.901 and material.bounce >= 0.099 and material.bounce <= 0.301, kind + " material range")
		var empty := PackedStringArray(["missing"])
		check(Catalog.physics_shapes(kind, empty).is_empty() and Catalog.physics_mass(kind, empty) == 0.0 and Catalog.physics_center(kind, empty) == Vector3.ZERO, kind + " unknown/empty selection")
		var duplicate := PackedStringArray([ids[0], ids[0]])
		check(is_equal_approx(Catalog.physics_mass(kind, duplicate), Catalog.component(kind, ids[0]).mass), kind + " set semantics")
		print("%s: %s m, %.2f kg, COM %s, %d shapes" % [kind, Catalog.pickup_size(kind), mass, center, count])
	check(singles > components / 2, "most components use one shape (%d/%d)" % [singles, components])
	for kind in ["cabinet", "fridge", "server_rack"]:
		check(Catalog.physics_shapes(kind, PackedStringArray(["body"])).size() == 5, kind + " five shell walls")
		for descriptor in Catalog.physics_shapes(kind, PackedStringArray(["body"])):
			var bounds: AABB = descriptor.transform * descriptor.shape.get_debug_mesh().get_aabb()
			check(not bounds.has_point(Vector3(0, 0.9, 0)), kind + " open interior")
	for id in ["bowl", "seat_ring"]:
		for descriptor in Catalog.physics_shapes("toilet", PackedStringArray([id])):
			var bounds: AABB = descriptor.transform * descriptor.shape.get_debug_mesh().get_aabb()
			check(not bounds.has_point(Vector3(0, 0.43 if id == "bowl" else 0.453, -0.16)), id + " open center")
	var foot: Dictionary = Catalog.physics_shapes("toilet", PackedStringArray(["bowl"]))[0]
	var foot_bounds := AABB(foot.shape.points[0], Vector3.ZERO)
	for point in foot.shape.points:
		foot_bounds = foot_bounds.expand(point)
	check(foot.shape is ConvexPolygonShape3D and foot_bounds.size.is_equal_approx(Vector3(0.35, 0.09, 0.49)), "ellipsoid scale baked exactly once")
	for kind in ["desk", "table"]:
		var shapes := Catalog.physics_shapes(kind, PackedStringArray(["supports"]))
		check(shapes.size() == 6, kind + " four legs and two aprons")
		for i in range(4):
			check(shapes[i].shape.size.x < 0.06 and shapes[i].shape.size.z < 0.06, kind + " actual leg footprint")
	for pair in [["toilet", "seat_lid"], ["copier", "scanner_lid"], ["fridge", "door_0"], ["cabinet", "door_0"], ["chair", "base"]]:
		var joint := Catalog.joint_spec(pair[0], pair[1])
		check(joint.type == "hinge" and joint.anchor.is_finite() and joint.axis.is_normalized() and joint.limits.x <= 0 and joint.limits.y >= 0 and joint.rest_component_transform == Transform3D.IDENTITY, "joint " + str(pair))
	check(Catalog.joint_spec("desk", "top").is_empty(), "nonjoint component")
	var drawer := Catalog.joint_spec("desk", "drawer_0")
	check(drawer.is_read_only() and drawer.type == "slider" and drawer.axis == Vector3.FORWARD and drawer.limits == Vector2(0, 0.20) and drawer.anchor == Vector3(0.48, 0.43, -0.04) and drawer.rest_component_transform == Transform3D.IDENTITY, "drawer front rail coordinates and travel")
	var swivel := Catalog.joint_spec("chair", "base")
	check(swivel.axis == Vector3.UP and swivel.anchor == Vector3(0, 0.47, 0) and swivel.limits == Vector2(-PI, PI), "chair gas lift swivel")
	var copier_joint := Catalog.joint_spec("copier", "scanner_lid")
	var front := Vector3(-0.04, 0.89, -0.29)
	var opened: Vector3 = copier_joint.anchor + Basis(copier_joint.axis, copier_joint.limits.y) * (front - copier_joint.anchor)
	check(opened.y > front.y, "copier opens upwards")
	print("PHYSICS CATALOG: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)
