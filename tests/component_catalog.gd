extends SceneTree
## Isolated: godot --headless --path . --script tests/component_catalog.gd

const Catalog = preload("res://remake/weapon_catalog.gd")
var failures := 0


func _initialize() -> void:
	check(Catalog.validate_recipes(), "recipe validation")
	check(Catalog.component_ids("bookcase").size() == 33, "frame and 32 separately grabbable books")
	for kind in Catalog.kinds():
		var ids := Catalog.component_ids(kind)
		check(Catalog.spec(kind).is_read_only(), kind + " immutable spec")
		var copied_ids := Catalog.component_ids(kind)
		copied_ids.clear()
		check(Catalog.component_ids(kind) == ids and ids.size() == Catalog.spec(kind).ammo, kind + " IDs cannot mutate cache")
		var full := Catalog.make_model(kind)
		check(full.get_child_count() == ids.size(), kind + " default is full")
		check(model_bounds(full).is_equal_approx(Catalog.assembly_bounds(kind, ids)), kind + " full geometry bounds")
		var full_shape := Catalog.make_pickup_shape(kind)
		check(full_shape.shape.size.is_equal_approx(Catalog.pickup_size(kind)), kind + " full pickup size")
		full_shape.free()
		for id in ids:
			var data := Catalog.component(kind, id)
			check(data.is_read_only(), kind + "/" + id + " immutable component")
			var assembled: Node3D = full.get_node(NodePath(id))
			check(str(assembled.name) == id and assembled.get_meta("component_id") == id, kind + "/" + id + " identity")
			check(model_bounds(assembled).is_equal_approx(data.bounds), kind + "/" + id + " assembly-local bounds")
			var thrown := Catalog.make_component_model(kind, id)
			var bounds := model_bounds(thrown)
			check(bounds.get_center().is_zero_approx(), kind + "/" + id + " centered throw")
			check(bounds.size.is_equal_approx(data.bounds.size * data.throw_scale), kind + "/" + id + " throw size")
			check(thrown.get_child_count() == assembled.get_child_count(), kind + "/" + id + " all decoration transfers")
			for i in range(thrown.get_child_count()):
				check(thrown.get_child(i).mesh == assembled.get_child(i).mesh, kind + "/" + id + " mesh reuse")
				check(thrown.get_child(i).material_override == assembled.get_child(i).material_override, kind + "/" + id + " material reuse")
				var expected: Transform3D = assembled.get_child(i).transform
				expected.origin -= data.bounds.get_center()
				expected = expected.scaled(Vector3.ONE * data.throw_scale)
				check(thrown.get_child(i).transform.is_equal_approx(expected), kind + "/" + id + " identical transferred geometry")
			thrown.free()
		full.free()
		var remaining := ids.duplicate()
		while true:
			var model := Catalog.make_model(kind, remaining)
			var shape := Catalog.make_pickup_shape(kind, remaining)
			var bounds := Catalog.assembly_bounds(kind, remaining)
			check(model.get_child_count() == remaining.size(), kind + " depletion membership")
			check(model_bounds(model).is_equal_approx(bounds), kind + " exact remaining bounds")
			if remaining.is_empty():
				check(shape.disabled and shape.shape == null, kind + " empty has no collider")
			else:
				check(shape.shape.size.is_equal_approx(bounds.size) and shape.position.is_equal_approx(bounds.get_center()), kind + " remaining collision")
			model.free()
			shape.free()
			if remaining.is_empty():
				break
			remaining.remove_at(0)
		# Exhaust small recipes; sample alternating tiers and the last book on large shelves.
		var masks = range(1 << ids.size()) if ids.size() <= 10 else [0, 1, 0x155555555, 0xaaaaaaaa, 1 << (ids.size()-1)]
		for mask: int in masks:
			var subset := PackedStringArray()
			for i in range(ids.size()):
				if mask & (1 << i):
					subset.append(ids[i])
			var partial := Catalog.make_model(kind, subset)
			check(partial.get_child_count() == subset.size(), kind + " arbitrary subset membership")
			check(model_bounds(partial).is_equal_approx(Catalog.assembly_bounds(kind, subset)), kind + " arbitrary subset bounds")
			partial.free()
		print("%s: %s m; %d components; %s" % [kind, Catalog.pickup_size(kind), ids.size(), ", ".join(ids)])
	check_carry_poses()
	check_carry_grip()
	check_carry_weight()
	check_shield_absorb()
	print("COMPONENT CATALOG: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


## Held assemblies must never cross the central reticle cone, at any aim angle.
func check_carry_poses() -> void:
	for kind in Catalog.kinds():
		var ids := Catalog.component_ids(kind)
		var bounds := Catalog.assembly_bounds(kind, ids)
		for yaw in [0.0, 0.9, -1.7, 2.6]:
			for pitch in [-1.2, 0.0, 1.2]:
				for lift in [0.0, 1.0]:
					var anchor := Vector3(0, 1.2, 0)
					var pose := Catalog.hold_pose(kind, ids, anchor, yaw, pitch, lift)
					var eye := anchor + Vector3.UP * 0.33
					var forward := Basis(Vector3.UP, yaw) * Vector3(0, 0, -1)
					var right := Basis(Vector3.UP, yaw) * Vector3.RIGHT
					var clear := true
					for ix in 3:
						for iy in 3:
							for iz in 3:
								var local := bounds.position + bounds.size * Vector3(ix, iy, iz) * 0.5
								var rel := (pose * local) - eye
								var depth := rel.dot(forward)
								if depth < 0.08 or depth > 2.4:
									continue
								if atan2(absf(rel.dot(right)), depth) < deg_to_rad(3.0) \
										and atan2(absf(rel.y), depth) < deg_to_rad(3.0):
									clear = false
					check(clear, "%s carry keeps the aim cone clear at yaw %.1f pitch %.1f lift %.1f" % [kind, yaw, pitch, lift])


## The carry pose must put the prop's near-top-inner face in the right fist, so
## it reads as held instead of floating beside the player.
func check_carry_grip() -> void:
	for kind in Catalog.kinds():
		if kind == "rpg":
			continue
		var ids := Catalog.component_ids(kind)
		var bounds := Catalog.assembly_bounds(kind, ids)
		for yaw in [0.0, 0.9, -1.7, 2.6]:
			for pitch in [-1.2, 0.0, 1.2]:
				var anchor := Vector3(0, 1.2, 0)
				var pose := Catalog.hold_pose(kind, ids, anchor, yaw, pitch, 0.0)
				var palm := anchor + Vector3.UP * 0.33 \
					+ Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Catalog.HOLD_PALM
				var local := pose.affine_inverse() * palm
				var nearest := Vector3(
					clampf(local.x, bounds.position.x, bounds.end.x),
					clampf(local.y, bounds.position.y, bounds.end.y),
					clampf(local.z, bounds.position.z, bounds.end.z))
				var touch := pose * nearest
				check(touch.distance_to(palm) <= 0.06,
					"%s carry touches the right fist at yaw %.1f pitch %.1f" % [kind, yaw, pitch])


func check_carry_weight() -> void:
	check(Catalog.carry_speed_scale("keyboard", Catalog.component_ids("keyboard")) > Catalog.carry_speed_scale("desk", Catalog.component_ids("desk")), "lighter props carry faster")
	check(Catalog.carry_speed_scale("server_rack", Catalog.component_ids("server_rack")) < Catalog.carry_speed_scale("cabinet", Catalog.component_ids("cabinet")), "heavier props carry slower")
	check(Catalog.is_heavy_hold("desk", Catalog.component_ids("desk")), "desk is a heavy hold")
	check(not Catalog.is_heavy_hold("chair", Catalog.component_ids("chair")), "chair is not a heavy hold")
	check(Catalog.is_large_hold("server_rack", Catalog.component_ids("server_rack")), "server rack shrugs off a rocket")
	check(Catalog.is_large_hold("felled_tree", Catalog.component_ids("felled_tree")), "felled tree shrugs off a rocket")
	check(not Catalog.is_large_hold("chair", Catalog.component_ids("chair")), "chair is not a large hold")


func check_shield_absorb() -> void:
	var chair := Catalog.component_ids("chair")
	var keyboard := Catalog.component_ids("keyboard")
	var rack := Catalog.component_ids("server_rack")
	check(Catalog.shield_absorb("chair", chair, 6.0, 30.0, "impact").parts >= 1, "comparable piece chips a chair")
	check(Catalog.shield_absorb("chair", chair, 0.2, 8.0, "impact").parts == 0, "tiny piece does not chip a chair")
	check(Catalog.shield_absorb("keyboard", keyboard, 0.0, 0.0, "bullet").block == false, "keyboard does not stop a bullet")
	check(Catalog.shield_absorb("chair", chair, 0.0, 0.0, "bullet").block, "chair stops a bullet")
	var rocket := Catalog.shield_absorb("chair", chair, 6.0, 30.0, "rocket")
	check(rocket.destroy and rocket.parts == chair.size(), "rocket destroys a chair")
	check(rocket.penetration > 0.15 and rocket.penetration < 0.55, "rocket penetration is bounded")
	var large := Catalog.shield_absorb("server_rack", rack, 6.0, 30.0, "rocket")
	check(not large.destroy and large.parts == rack.size() - 1, "server rack survives a rocket at one part")
	var blast := Catalog.shield_absorb("chair", chair, 0.0, 0.0, "blast")
	check(blast.penetration > 0.35 and blast.penetration < 1.0, "blast penetration scales with weight")


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func model_bounds(node: Node3D, parent_transform: Transform3D = Transform3D.IDENTITY) -> AABB:
	var placement := parent_transform * node.transform
	if node is MeshInstance3D:
		return placement * node.mesh.get_aabb()
	var result := AABB()
	var first := true
	for child in node.get_children():
		var bounds := model_bounds(child, placement)
		result = bounds if first else result.merge(bounds)
		first = false
	return result
