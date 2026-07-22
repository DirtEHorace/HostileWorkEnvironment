class_name BlockVisuals
extends RefCounted

static var _mesh_cache: Dictionary = {}


static func box_mesh(size: Vector3, bevel := -1.0) -> Mesh:
	var shortest := minf(size.x, minf(size.y, size.z))
	var resolved_bevel := bevel
	if resolved_bevel < 0.0:
		resolved_bevel = clampf(shortest * 0.12, 0.006, 0.045)
	resolved_bevel = minf(resolved_bevel, shortest * 0.24)
	if resolved_bevel <= 0.001:
		var plain := BoxMesh.new()
		plain.size = size
		return plain
	var key := "%.4f:%.4f:%.4f:%.4f" % [size.x, size.y, size.z, resolved_bevel]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var mesh := _build_chamfered_box(size, resolved_bevel)
	_mesh_cache[key] = mesh
	return mesh


static func material(color: Color, roughness := 0.68, metallic := 0.0, emission := Color.TRANSPARENT, emission_energy := 0.0) -> StandardMaterial3D:
	var value := StandardMaterial3D.new()
	value.albedo_color = color
	value.roughness = roughness
	value.metallic = metallic
	if color.a < 1.0:
		value.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission_energy > 0.0:
		value.emission_enabled = true
		value.emission = emission
		value.emission_energy_multiplier = emission_energy
	return value


static func _build_chamfered_box(size: Vector3, bevel: float) -> ArrayMesh:
	var half := size * 0.5
	var inner := half - Vector3.ONE * bevel
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Six broad faces retain the strong block silhouette.
	_add_quad(surface, Vector3(half.x, -inner.y, -inner.z), Vector3(half.x, inner.y, -inner.z), Vector3(half.x, inner.y, inner.z), Vector3(half.x, -inner.y, inner.z), Vector3.RIGHT)
	_add_quad(surface, Vector3(-half.x, -inner.y, inner.z), Vector3(-half.x, inner.y, inner.z), Vector3(-half.x, inner.y, -inner.z), Vector3(-half.x, -inner.y, -inner.z), Vector3.LEFT)
	_add_quad(surface, Vector3(-inner.x, half.y, -inner.z), Vector3(inner.x, half.y, -inner.z), Vector3(inner.x, half.y, inner.z), Vector3(-inner.x, half.y, inner.z), Vector3.UP)
	_add_quad(surface, Vector3(-inner.x, -half.y, inner.z), Vector3(inner.x, -half.y, inner.z), Vector3(inner.x, -half.y, -inner.z), Vector3(-inner.x, -half.y, -inner.z), Vector3.DOWN)
	_add_quad(surface, Vector3(-inner.x, -inner.y, half.z), Vector3(-inner.x, inner.y, half.z), Vector3(inner.x, inner.y, half.z), Vector3(inner.x, -inner.y, half.z), Vector3.BACK)
	_add_quad(surface, Vector3(inner.x, -inner.y, -half.z), Vector3(inner.x, inner.y, -half.z), Vector3(-inner.x, inner.y, -half.z), Vector3(-inner.x, -inner.y, -half.z), Vector3.FORWARD)

	# Twelve flat chamfer strips catch light without making the form rounded.
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_add_quad(surface,
				Vector3(sx * half.x, sy * inner.y, -inner.z), Vector3(sx * half.x, sy * inner.y, inner.z),
				Vector3(sx * inner.x, sy * half.y, inner.z), Vector3(sx * inner.x, sy * half.y, -inner.z),
				Vector3(sx, sy, 0.0).normalized())
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_quad(surface,
				Vector3(sx * half.x, -inner.y, sz * inner.z), Vector3(sx * half.x, inner.y, sz * inner.z),
				Vector3(sx * inner.x, inner.y, sz * half.z), Vector3(sx * inner.x, -inner.y, sz * half.z),
				Vector3(sx, 0.0, sz).normalized())
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_quad(surface,
				Vector3(-inner.x, sy * half.y, sz * inner.z), Vector3(inner.x, sy * half.y, sz * inner.z),
				Vector3(inner.x, sy * inner.y, sz * half.z), Vector3(-inner.x, sy * inner.y, sz * half.z),
				Vector3(0.0, sy, sz).normalized())

	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_add_triangle(surface,
					Vector3(sx * half.x, sy * inner.y, sz * inner.z),
					Vector3(sx * inner.x, sy * half.y, sz * inner.z),
					Vector3(sx * inner.x, sy * inner.y, sz * half.z),
					Vector3(sx, sy, sz).normalized())
	return surface.commit()


static func _add_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	if (b - a).cross(c - a).dot(normal) < 0.0:
		var swap := b
		b = d
		d = swap
	_add_vertex(surface, a, normal)
	_add_vertex(surface, b, normal)
	_add_vertex(surface, c, normal)
	_add_vertex(surface, a, normal)
	_add_vertex(surface, c, normal)
	_add_vertex(surface, d, normal)


static func _add_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	if (b - a).cross(c - a).dot(normal) < 0.0:
		var swap := b
		b = c
		c = swap
	_add_vertex(surface, a, normal)
	_add_vertex(surface, b, normal)
	_add_vertex(surface, c, normal)


static func _add_vertex(surface: SurfaceTool, vertex: Vector3, normal: Vector3) -> void:
	surface.set_normal(normal)
	surface.add_vertex(vertex)
