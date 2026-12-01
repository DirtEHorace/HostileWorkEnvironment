extends RefCounted
## Metre-scaled exterior finishes for static batches and moving vehicle sections.
const LAWN := Color("68694d")
const CAST := Color("9a9283")
const FELT := Color("514d48")
const LEAVES := Color("575c42")
const BOARD := Color("6a6353")
const ENAMEL := Color("854e4e")
const ZINC := Color("878579")
const MARK := Color("c7bc9c")
const GLASS := Color("515e60")
const MAPS := {
	LAWN: preload("res://assets/office/grounds/lawn.png"),
	CAST: preload("res://assets/office/grounds/cast.png"),
	FELT: preload("res://assets/office/grounds/felt.png"),
	LEAVES: preload("res://assets/office/grounds/leaves.png"),
	BOARD: preload("res://assets/office/grounds/board.png"),
	ENAMEL: preload("res://assets/office/grounds/enamel.png"),
	ZINC: preload("res://assets/office/grounds/zinc.png"),
	MARK: preload("res://assets/office/grounds/mark.png"),
}
static var cache := {}

static func material(color: Color, world: bool = false) -> StandardMaterial3D:
	var key := [color, world]
	if not cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		if color in MAPS:
			mat.albedo_color = Color.WHITE
			mat.albedo_texture = MAPS[color]
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			mat.uv1_triplanar = true
			mat.uv1_world_triplanar = world
			mat.uv1_scale = Vector3.ONE * (0.4 if color in [LAWN, FELT] else 1.3)
		mat.roughness = 0.26 if color == GLASS else (0.48 if color in [ZINC, ENAMEL] else 0.93)
		mat.metallic = 0.28 if color == ZINC else 0.0
		cache[key] = mat
	return cache[key]
