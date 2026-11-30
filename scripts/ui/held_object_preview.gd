class_name HeldObjectPreview
extends PanelContainer

@onready var object_name_label: Label = $Margin/VBox/ObjectName
@onready var piece_count_label: Label = $Margin/VBox/PieceCount
@onready var preview_container: SubViewportContainer = $Margin/VBox/Preview
@onready var preview_viewport: SubViewport = $Margin/VBox/Preview/Viewport

var preview_root: Node3D
var model_root: Node3D
var preview_camera: Camera3D
var source_signature := ""


func _ready() -> void:
	piece_count_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_viewport.world_3d = World3D.new()
	preview_root = Node3D.new()
	preview_root.name = "PreviewRoot"
	preview_viewport.add_child(preview_root)
	model_root = Node3D.new()
	model_root.name = "Model"
	preview_root.add_child(model_root)

	preview_camera = Camera3D.new()
	preview_camera.name = "Camera"
	preview_camera.fov = 30.0
	preview_viewport.add_child(preview_camera)
	preview_camera.current = true

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-48, -34, 0)
	key_light.light_energy = 1.25
	key_light.shadow_enabled = false
	preview_viewport.add_child(key_light)
	var fill_light := DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(38, 145, 0)
	fill_light.light_color = Color(0.48, 0.62, 0.8)
	fill_light.light_energy = 0.65
	fill_light.shadow_enabled = false
	preview_viewport.add_child(fill_light)

	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 0, 0)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.74, 0.78)
	environment.ambient_light_energy = 0.8
	environment_node.environment = environment
	preview_viewport.add_child(environment_node)
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	clear()


func _process(delta: float) -> void:
	if not visible or not preview_root:
		return
	var menu := get_tree().get_first_node_in_group("session_menu")
	var value: Variant = menu.get("settings") if menu else null
	var settings: Dictionary = value if value is Dictionary else {}
	if not bool(settings.get("reduced_motion", false)):
		preview_root.rotate_y(delta * 0.62)
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func present(body: RigidBody3D, identity: String, piece_count: int) -> void:
	if not is_instance_valid(body):
		clear()
		return
	visible = true
	object_name_label.text = identity.to_upper()
	piece_count_label.text = "%d %s" % [piece_count, "PIECE" if piece_count == 1 else "PIECES"]
	if body.has_method("next_part_descriptor"):
		# Parts release from the back; their mesh indices preserve that order.
		for node in body.find_children("*", "MeshInstance3D", true, false):
			var mesh := node as MeshInstance3D
			if mesh.visible and not mesh.is_queued_for_deletion() and int(mesh.get_meta("part_index", -1)) == piece_count - 1:
				piece_count_label.text += "\nNEXT: %s" % str(mesh.name).capitalize()
				break
	else:
		piece_count_label.text += "\nTHROW: Whole object"
	var signature := _visual_signature(body, piece_count)
	if signature == source_signature:
		return
	source_signature = signature
	_rebuild(body)


func clear() -> void:
	visible = false
	source_signature = ""
	if model_root:
		for child in model_root.get_children():
			child.free()


func preview_mesh_count() -> int:
	return model_root.get_child_count() if model_root else 0


func _apply_responsive_layout() -> void:
	var narrow := get_viewport_rect().size.x < 720.0
	if narrow:
		offset_left = -172.0
		offset_top = -218.0
		offset_right = -12.0
		offset_bottom = -78.0
		preview_container.custom_minimum_size = Vector2(136, 82)
	else:
		offset_left = -244.0
		offset_top = -254.0
		offset_right = -20.0
		offset_bottom = -82.0
		preview_container.custom_minimum_size = Vector2(200, 112)


func _visual_signature(body: RigidBody3D, piece_count: int) -> String:
	var values := PackedStringArray([str(body.get_instance_id()), str(piece_count)])
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance and mesh_instance.visible and not mesh_instance.is_queued_for_deletion() and mesh_instance.mesh:
			values.append("%s:%s" % [mesh_instance.get_instance_id(), mesh_instance.mesh.get_rid().get_id()])
	return "|".join(values)


func _rebuild(body: RigidBody3D) -> void:
	for child in model_root.get_children():
		child.free()
	preview_root.rotation = Vector3(0, -0.55, 0)
	var inverse_source := body.global_transform.affine_inverse()
	var bounds_min := Vector3(INF, INF, INF)
	var bounds_max := Vector3(-INF, -INF, -INF)
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var source := node as MeshInstance3D
		if not source or not source.visible or source.is_queued_for_deletion() or not source.mesh:
			continue
		var copy := MeshInstance3D.new()
		copy.name = source.name
		copy.mesh = source.mesh
		copy.transform = inverse_source * source.global_transform
		copy.material_override = source.material_override
		copy.material_overlay = source.material_overlay
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model_root.add_child(copy)
		var local_bounds := source.get_aabb()
		for corner in range(8):
			var point := copy.transform * local_bounds.get_endpoint(corner)
			bounds_min = bounds_min.min(point)
			bounds_max = bounds_max.max(point)
	if model_root.get_child_count() == 0:
		return
	var center := (bounds_min + bounds_max) * 0.5
	var size := bounds_max - bounds_min
	model_root.position = -center
	var radius := maxf(0.25, size.length() * 0.5)
	var distance := radius / tan(deg_to_rad(preview_camera.fov * 0.5)) * 1.15
	preview_camera.position = Vector3(1.0, 0.68, 1.0).normalized() * distance
	preview_camera.look_at(Vector3.ZERO, Vector3.UP)
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
