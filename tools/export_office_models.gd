extends SceneTree
## Export the playable models for Blender or another DCC, preserving part roots.
const Catalog = preload("res://remake/weapon_catalog.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_absolute_path():
		printerr("Pass an absolute output directory after --")
		quit(1)
		return
	var error := DirAccess.make_dir_recursive_absolute(args[0])
	for kind in Catalog.kinds():
		if error != OK:
			break
		var model := Catalog.make_model(kind)
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		error = doc.append_from_scene(model, state)
		if error == OK:
			error = doc.write_to_filesystem(state, args[0].path_join(kind + ".glb"))
		model.free()
	if error != OK:
		printerr(error_string(error))
	quit(error)
