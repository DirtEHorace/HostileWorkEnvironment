extends SceneTree
## Render a catalog proof sheet: godot --path . --script tools/office_gallery.gd -- /path/to/output.png
const Catalog = preload("res://remake/weapon_catalog.gd")

func _initialize() -> void:
	render.call_deferred()

func render() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(1400, 1000)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 10.0
	camera.position.z = 10
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("343b3b")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.75
	camera.environment = environment
	view.add_child(camera)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, -32, 0)
	view.add_child(light)
	var i := 0
	for kind in Catalog.kinds():
		var ids := Catalog.component_ids(kind)
		var model := Catalog.make_model(kind)
		var pos := Vector3((i%5-2)*2.77, 4.16-(i/5)*2.0, 0)
		var bounds := Catalog.assembly_bounds(kind, ids)
		model.rotation_degrees = Vector3(-23, 151, 0)
		var projected: AABB = model.transform * bounds
		var zoom := minf(2.47/projected.size.x, 1.55/projected.size.y)
		model.scale = Vector3.ONE * zoom
		model.position = pos - model.basis*bounds.get_center()
		view.add_child(model)
		var label := Label.new()
		label.text = kind.replace("_", " ").to_upper()
		label.position = Vector2((i%5)*277+17, (i/5)*200+165)
		view.add_child(label)
		i += 1
	await process_frame
	await RenderingServer.frame_post_draw
	var args := OS.get_cmdline_user_args()
	var dest := args[0] if args.size() else "/tmp/opencode/office-gallery.png"
	quit(view.get_texture().get_image().save_png(dest))
