extends RefCounted
## Render-only model generator. Coordinates remain descriptor-local so a part can
## move between a furnishing and a projectile without changing its UVs or pivot.

const SURFACES := preload("res://assets/office/surfaces.png")
const KEYS := preload("res://assets/office/keys.png")
const TILES := ["plastic", "wood", "cloth", "brushed", "glaze", "screen", "rubber",
	"service", "crt", "inventory", "records", "fridge", "coffee", "soap", "fire",
	"cooler", "phone", "wash", "tag", "terminal", "lcd", "mesh", "speaker",
	"louvers", "weave", "leaf", "planner", "drawer", "socket", "rings", "dial", "power", "shade",
	"powder", "twill", "porcelain", "desk_edge", "chair_plate", "cast", "board", "leaves", "enamel", "endgrain"]
static var _pieces := {}
static var _surfaces := {}


static func _stock(kind: String, name: String, material: String, color: Color) -> String:
	match kind:
		"felled_tree": return "leaves" if name == "Foliage" else "wood"
		"rpg":
			if name.begins_with("Walnut"):
				return "wood"
			return "powder" if name.begins_with("Olive") else "brushed"
		"garden_rock": return "cast"
		"fence_board": return "board"
		"shrub": return "leaves" if name != "RootBall" else "wood"
		"helicopter_wreck": return "enamel" if name == "Panel" else "brushed"
		"cuck_chair": return "twill" if name in ["Seat", "BackCushion"] else "wood"
	if kind in ["couch", "cushion"] and material == "fabric":
		return "twill"
	if material == "ceramic" and kind in ["sink", "toilet"]:
		return "porcelain"
	if kind in ["cabinet", "bin", "copier", "extinguisher", "microwave", "fridge"] and name in [
		"Back", "Side", "Bottom", "Top", "DoorPanel", "PressureTank", "Shoulder", "Rim", "Slat", "Lid"]:
		return "powder"
	if name.begins_with("Pedestal") and kind == "desk":
		return "wood"
	if name in ["Backrest", "UpholsteredSeat", "UpperLoft", "LowerLoft", "Cushion", "Piping", "Arm"] or kind == "couch" and name == "Back":
		return "cloth"
	if name in ["LeafCluster", "LeafTip"]:
		return "leaf"
	if name in ["Bag", "RubberBoot", "Caster", "ArmPad", "Hose", "EdgeBand"]:
		return "rubber"
	if material == "wood" and kind in ["desk", "table", "couch"] and name != "Pull":
		return "wood"
	if color == Color("7e9294") or kind in ["cabinet", "server_rack", "bin"]:
		return "brushed"
	if material == "ceramic" or kind == "fridge":
		return "glaze"
	return "plastic"


## Face artwork belongs to the named submesh, never to the assembled object.
## Directions: up=top, down=underside, front=-Z, back=+Z.
const INLAYS := {
	"fence_board/Slat": ["front", "endgrain"],
	"chair/SeatPan": ["down", "chair_plate"], "chair/Backrest": ["back", "weave"],
	"chair/UpholsteredSeat": ["up", "weave"], "chair/ArmPad": ["down", "socket"],
	"keyboard/KeyWell": ["up", "socket"],
	"monitor/Glass": ["front", "terminal"],
	"monitor/RearTube": ["front", "socket"], "monitor/PowerButton": ["front", "power"],
	"cushion/CareLabel": ["up", "tag"], "cushion/LowerLoft": ["down", "weave"],
	"extinguisher/InstructionLabel": ["front", "fire"],
	"copier/PanelDisplay": ["up", "lcd"], "copier/PaperDrawer": ["front", "drawer"],
	"copier/ScannerLid": ["down", "socket"], "toilet/TankLid": ["down", "wash"],
	"desk/EdgeBand": ["front", "desk_edge"],
	"cabinet/DoorPanel": ["front", "records"],
	"couch/Frame": ["up", "weave"], "couch/Cushion": ["down", "tag"],
	"bin/Slat": ["front", "mesh"], "whiteboard/Board": ["front", "planner"],
	"water_cooler/Vent": ["front", "louvers"], "microwave/Window": ["front", "mesh"],
	"microwave/Timer": ["front", "lcd"],
	"sink/TapDeck": ["down", "wash"], "dispenser/Label": ["front", "soap"],
	"phone/Earpiece": ["down", "speaker"],
	"phone/Mouthpiece": ["down", "speaker"], "server_rack/DriveBay": ["front", "louvers"],
}


static func finish(kind: String, id: String, material: String, d: Dictionary, index: int) -> Dictionary:
	var source: Mesh = d.mesh
	var color: Color = d.material.albedo_color
	var name: String = d.name
	var stock := _stock(kind, name, material, color)
	var face: Array = INLAYS.get(kind + "/" + name, [])
	var key_pos := Vector2i(-1, -1)
	if name == "Key":
		key_pos = Vector2i(index, id.trim_prefix("key_row_").to_int()) if kind == "keyboard" else Vector2i(index - 1, 4)
	if kind == "water_cooler" and name == "Bottle":
		stock = "rings"
	elif kind == "lamp" and name == "Shade":
		stock = "shade"
	elif kind == "extinguisher" and name == "Gauge":
		stock = "dial"
	var hollow := name in ["Drawer", "PaperDrawer"]
	var key := [source, stock, face, key_pos, color, name == "RearTube", hollow]
	if _pieces.has(key):
		return _pieces[key]
	# Tone down synthetic primaries and warm the neutral injection-moulded housings.
	var tint := Color.from_hsv(color.h, color.s * 0.73, color.v * 0.94)
	if key_pos.x >= 0 or name in ["Glass", "Timer", "PanelDisplay"] or stock in ["cast", "board", "leaves", "enamel"]:
		tint = Color.WHITE
	var mat_key := [stock, tint, key_pos.x >= 0]
	if not _surfaces.has(mat_key):
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = KEYS if key_pos.x >= 0 else SURFACES
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mat.albedo_color = tint
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.45 if stock in ["glaze", "brushed", "porcelain"] else 0.91
		mat.metallic = 0.32 if stock == "brushed" else 0.0
		_surfaces[mat_key] = mat
	var mesh: ArrayMesh
	if hollow:
		mesh = _drawer(source.size, stock, face)
	elif name in ["LeafCluster", "LeafTip"]:
		mesh = _leaf_spray(source.get_aabb().size)
	elif source is BoxMesh:
		mesh = _case_mesh(source.size, stock, face, key_pos, name == "RearTube")
	else:
		var arrays := source.surface_get_arrays(0)
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var rect := _region(stock)
		for i in uv.size():
			uv[i] = rect.position + uv[i].clamp(Vector2.ZERO, Vector2.ONE) * rect.size
		arrays[Mesh.ARRAY_TEX_UV] = uv
		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_pieces[key] = {"mesh": mesh, "material": _surfaces[mat_key]}
	return _pieces[key]


static func _region(tile: String) -> Rect2:
	var i := TILES.find(tile)
	assert(i >= 0)
	return Rect2((Vector2(i % 8, i / 8) * 100.0 + Vector2.ONE * 2.5) / 800.0, Vector2.ONE * 95.0 / 800.0)


## Folded, closed lancet leaves: attractive from above as a plant and from
## below as a detached branch. The eight tips span the original unit envelope.
static func _leaf_spray(size: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rect := _region("leaf")
	for i in 8:
		var a := TAU * i / 8
		var axis := Vector3(cos(a), 0, sin(a))
		var across := Vector3(-axis.z, 0, axis.x) * 0.12
		var mid := axis * 0.28 + Vector3.UP * (0.12 if i%2 else 0.31)
		var leaf := PackedVector3Array([Vector3.DOWN*0.5, mid-across, axis*0.5 + Vector3.UP*(0.5 if i%2 else 0.05),
			mid+across, mid+Vector3.UP*0.055, mid-Vector3.UP*0.024])
		var uv := PackedVector2Array([Vector2(.5,1), Vector2(0,.45), Vector2(.5,0), Vector2(1,.45), Vector2(.5,.45), Vector2(.5,.45)])
		for j in 4:
			for cap in [4,5]:
				var order := [cap,j,(j+1)%4] if cap == 4 else [cap,(j+1)%4,j]
				var n := (leaf[order[2]]-leaf[order[0]]).cross(leaf[order[1]]-leaf[order[0]]).normalized()
				for k in order:
					st.set_normal(n)
					st.set_uv(rect.position + uv[k]*rect.size)
					st.add_vertex(leaf[k] * size)
	st.index()
	return st.commit()


static func _drawer(size: Vector3, stock: String, face: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wall := 0.013
	var panels := [[Vector3(0, (wall-size.y)/2, 0), Vector3(size.x, wall, size.z)]]
	for sign_y in [-1, 1]:
		panels.append([Vector3(0, 0, sign_y*(size.z-wall)/2), Vector3(size.x, size.y, wall)])
		panels.append([Vector3(sign_y*(size.x-wall)/2, 0, 0), Vector3(wall, size.y, size.z-2*wall)])
	for panel in panels:
		var side := _case_mesh(panel[1], stock, face if panel[0].z < 0 else [], Vector2i(-1,-1), false)
		st.append_from(side, 0, Transform3D(Basis.IDENTITY, panel[0]))
	return st.commit()


## Octagonal cross-section, inset end caps and bevel bands. Faces are explicitly
## capped even at mount points. CRT housing narrows toward its rear ventilation end.
static func _case_mesh(size: Vector3, stock: String, inlay: Array, key_pos: Vector2i, tube: bool) -> ArrayMesh:
	var h := size * 0.5
	var soft := stock in ["cloth", "twill"]
	var bevel := minf(h[h.min_axis_index()] * (0.46 if soft else 0.22), 0.055 if soft else 0.018)
	var corner := minf(minf(h.x, h.z) * 0.32, bevel * 2.8)
	var rings: Array = []
	for level in 4:
		var cap := level == 0 or level == 3
		var x := h.x - (bevel if cap else 0.0)
		var z := h.z - (bevel if cap else 0.0)
		var y: float = [-h.y, -h.y + bevel, h.y - bevel, h.y][level]
		var ring := PackedVector3Array()
		var outline := [Vector2(-x+corner,-z), Vector2(x-corner,-z), Vector2(x,-z+corner),
			Vector2(x,z-corner), Vector2(x-corner,z), Vector2(-x+corner,z), Vector2(-x,z-corner), Vector2(-x,-z+corner)]
		if tube:
			outline.insert(7, Vector2(-x, z*0.62))
			outline.insert(3, Vector2(x, z*0.62))
		for p: Vector2 in outline:
			var taper := lerpf(1.0, 0.70, smoothstep(0.81, 1.0, (p.y+h.z)/size.z)) if tube else 1.0
			ring.append(Vector3(p.x*taper, y*taper, p.y))
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for level in 3:
		var sides: Array = ["front","edge","right","edge","back","edge","left","edge"]
		if tube:
			sides = ["front","edge","right","right","edge","back","edge","left","left","edge"]
		for i in sides.size():
			var j := (i+1)%sides.size()
			var points := PackedVector3Array([rings[level][i], rings[level][j], rings[level+1][j], rings[level+1][i]])
			var side: String = sides[i]
			_face(st, points, side, size, stock, inlay, key_pos, level == 1)
	for level in [0,3]:
		_face(st, rings[level], "down" if level == 0 else "up", size, stock, inlay, key_pos, true)
	st.index()
	return st.commit()


static func _face(st: SurfaceTool, points: PackedVector3Array, side: String, size: Vector3,
		stock: String, inlay: Array, key_pos: Vector2i, main: bool) -> void:
	# Keep the asset plates small and readable on tall appliance doors. Split
	# the front face itself: the plate cannot z-fight or float off in flight.
	if main and points.size() == 4 and side == "front" and inlay.size() and inlay[0] == side and inlay[1] in ["fridge", "records", "crt"]:
		var width := minf(0.16, size.x*0.7)
		var du := width / size.x
		var dv := minf(width / size.y, 0.89)
		var u := [0.0, 0.08, 0.08+du, 1.0]
		var v := [0.0, 0.95-dv, 0.95, 1.0]
		for y in 3:
			for x in 3:
				var quad := PackedVector3Array()
				for ij: Vector2i in [Vector2i(x,y), Vector2i(x+1,y), Vector2i(x+1,y+1), Vector2i(x,y+1)]:
					quad.append(points[0].lerp(points[1], u[ij.x]).lerp(points[3].lerp(points[2], u[ij.x]), v[ij.y]))
				if x == 1 and y == 1:
					var rect := _region(inlay[1])
					for k in [0,1,2,0,2,3]:
						var tex: Vector2 = [Vector2(1,1), Vector2(0,1), Vector2(0,0), Vector2(1,0)][k]
						st.set_normal(Vector3.FORWARD)
						st.set_color(Color.WHITE)
						st.set_uv(rect.position + tex*rect.size)
						st.add_vertex(quad[k])
				else:
					_face(st, quad, side, size, stock, [], key_pos, main)
		return
	var n := (points[1]-points[0]).cross(points[2]-points[0]).normalized()
	var reverse := n.dot(points[0]) > 0.0
	if not reverse:
		n = -n
	var rect := _region(inlay[1] if main and not inlay.is_empty() and inlay[0] == side else stock)
	var crown := side == "up" and main
	if key_pos.x >= 0:
		rect = Rect2((Vector2(key_pos)*32.0+Vector2.ONE*2.0)/Vector2(512,160), Vector2(28,28)/Vector2(512,160)) if crown else Rect2(0,0,0,0)
	for i in range(1, points.size()-1):
		for idx in ([0,i+1,i] if reverse else [0,i,i+1]):
			var p := points[idx] / size
			var uv := Vector2(p.x, -p.y)
			if side in ["up","down"]:
				uv = Vector2(-p.x, -p.z)
			elif side in ["left","right"]:
				uv.x = p.z
			elif side == "front":
				uv.x = -p.x
			st.set_normal(n)
			st.set_color(Color.WHITE if main else Color(0.89,0.88,0.85))
			st.set_uv(rect.position + (uv + Vector2.ONE*0.5) * rect.size)
			st.add_vertex(points[idx])
