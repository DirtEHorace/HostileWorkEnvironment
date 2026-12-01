extends Control
## An orthographic ink drawing of the actual prop. Project each submesh separately
## so open legs/frames remain open. Cache outlines, never rasterize during play.
const Catalog = preload("res://remake/weapon_catalog.gd")
static var outlines := {}
var kind := ""
var remaining := PackedStringArray()

func update_parts(value: String, ids: PackedStringArray) -> void:
	if value == kind and remaining == ids:
		return
	kind = value
	remaining = ids.duplicate()
	if not kind.is_empty() and not outlines.has(kind):
		outlines[kind] = _project(kind)
	queue_redraw()

func _project(value: String) -> Dictionary:
	var model := Catalog.make_model(value)
	var lines := {}
	var bounds := Rect2()
	var first := true
	for part: Node3D in model.get_children():
		var shapes := []
		for piece: MeshInstance3D in part.get_children():
			var vertices: PackedVector3Array = piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var points := PackedVector2Array()
			for vertex in vertices:
				var p := piece.transform * vertex
				var xy := Vector2(p.x*0.86+p.z*0.5, -p.y+p.z*0.28-p.x*0.16)
				points.append(xy)
				bounds = Rect2(xy, Vector2.ZERO) if first else bounds.expand(xy)
				first = false
			var hull := Geometry2D.convex_hull(points)
			if hull.size() >= 4:
				hull.resize(hull.size()-1)
				shapes.append(hull)
		lines[str(part.name)] = shapes
	model.free()
	return {"lines": lines, "bounds": bounds}

func _draw() -> void:
	if kind.is_empty() or remaining.is_empty():
		return
	var data: Dictionary = outlines[kind]
	var bounds: Rect2 = data.bounds
	var zoom := minf((size.x-6)/bounds.size.x, (size.y-6)/bounds.size.y)
	draw_set_transform(size*0.5-bounds.get_center()*zoom, 0, Vector2.ONE*zoom)
	for i in range(remaining.size()-1, -1, -1):
		for polygon: PackedVector2Array in data.lines.get(remaining[i], []):
			draw_colored_polygon(polygon, Color("e3a482") if i == 0 else Color("e7dfcb"))
