extends Node3D
## Cosmetic model. Its origin is the palm on the grip; forward is -Z.

func _ready() -> void:
	var steel := _finish(Color("454850"), 0.65)
	var polymer := _finish(Color("292b30"), 0.08)
	var edge := _finish(Color("565961"), 0.42)
	# Receiver and open carry handle.
	_box(Vector3(0, 0.089, -0.056), Vector3(0.061, 0.076, 0.245), steel)
	_tube(0.033, 0.246, 0.133, -0.056, steel)
	_box(Vector3(0, 0.21, -0.042), Vector3(0.035, 0.018, 0.185), steel)
	_box(Vector3(0, 0.18, -0.126), Vector3(0.038, 0.067, 0.023), steel, -0.21)
	_box(Vector3(0, 0.181, 0.038), Vector3(0.044, 0.07, 0.034), steel, 0.17)
	_box(Vector3(0.032, 0.126, -0.092), Vector3(0.008, 0.022, 0.085), edge)
	# Pistol grip, open trigger guard, and segmented swept magazine.
	_box(Vector3(0, 0.001, 0.016), Vector3(0.046, 0.127, 0.052), polymer, -0.27)
	_box(Vector3(0, 0.012, -0.049), Vector3(0.018, 0.013, 0.079), steel)
	_box(Vector3(0, 0.044, -0.048), Vector3(0.011, 0.035, 0.009), steel, -0.27)
	_box(Vector3(0, 0.006, -0.119), Vector3(0.047, 0.127, 0.083), steel, 0.12)
	_box(Vector3(0, -0.087, -0.14), Vector3(0.047, 0.08, 0.083), steel, 0.36)
	for side in [-1.0, 1.0]:
		for z in [-0.024, 0.0, 0.024]:
			_box(Vector3(side * 0.024, -0.003, -0.12 + z), Vector3(0.003, 0.094, 0.005), polymer, 0.12)
			_box(Vector3(side * 0.024, -0.088, -0.14 + z), Vector3(0.003, 0.071, 0.005), polymer, 0.36)
	# Ribbed fore-end, slim barrel, muzzle and triangular sight silhouette.
	_tube(0.041, 0.235, 0.13, -0.3, polymer)
	for i in 10:
		_tube(0.045, 0.012, 0.13, -0.193 - 0.024 * i, polymer)
	_tube(0.014, 0.22, 0.13, -0.519, steel)
	_tube(0.019, 0.045, 0.13, -0.622, polymer)
	_box(Vector3(0, 0.175, -0.428), Vector3(0.016, 0.09, 0.013), steel, -0.25)
	_box(Vector3(0, 0.176, -0.456), Vector3(0.016, 0.095, 0.013), steel, 0.37)
	# Stepped stock with a slanted heel.
	_tube(0.023, 0.21, 0.12, 0.167, steel)
	_tube(0.035, 0.154, 0.115, 0.253, polymer)
	_box(Vector3(0, 0.077, 0.272), Vector3(0.054, 0.05, 0.125), polymer)
	_box(Vector3(0, 0.05, 0.297), Vector3(0.052, 0.11, 0.06), polymer, -0.35)
	_box(Vector3(0, 0.059, 0.326), Vector3(0.064, 0.159, 0.021), polymer, -0.1)


func _finish(color: Color, metal: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metal
	material.roughness = 0.62
	return material


func _box(at: Vector3, size: Vector3, material: Material, angle := 0.0) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	_piece(shape, at, angle, material)


func _tube(radius: float, length: float, y: float, z: float, material: Material) -> void:
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = length
	shape.radial_segments = 12
	shape.rings = 0
	_piece(shape, Vector3(0, y, z), PI / 2.0, material)


func _piece(shape: PrimitiveMesh, at: Vector3, angle: float, material: Material) -> void:
	var piece := MeshInstance3D.new()
	piece.mesh = shape
	piece.material_override = material
	piece.position = at
	piece.rotation.x = angle
	add_child(piece)
