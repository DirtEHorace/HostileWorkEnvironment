extends SceneTree
## Isolated: godot --headless --path . --script tests/component_catalog.gd

const Catalog = preload("res://remake/weapon_catalog.gd")
var failures := 0


func _initialize() -> void:
	check(Catalog.validate_recipes(), "recipe validation")
	check(Catalog.kinds().size() == 32, "office, grounds, RPG and objective kinds")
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
		for mask in range(1 << ids.size()):
			var subset := PackedStringArray()
			for i in range(ids.size()):
				if mask & (1 << i):
					subset.append(ids[i])
			var partial := Catalog.make_model(kind, subset)
			check(partial.get_child_count() == subset.size(), kind + " arbitrary subset membership")
			check(model_bounds(partial).is_equal_approx(Catalog.assembly_bounds(kind, subset)), kind + " arbitrary subset bounds")
			partial.free()
		print("%s: %s m; %d components; %s" % [kind, Catalog.pickup_size(kind), ids.size(), ", ".join(ids)])
	print("COMPONENT CATALOG: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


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
