class_name OfficeProp
extends DestructibleProp

enum Kind {
	CHAIR, DESK, MONITOR, CABINET, CONFERENCE_TABLE, CUBICLE_DIVIDER,
	STAPLER, TOILET, SINK, COUCH, PLANT, WATER_COOLER, COFFEE_MACHINE,
	TRASH_BIN, LAMP, COPY_MACHINE, FRIDGE, MICROWAVE, WHITEBOARD,
	RECEPTION_DESK, SERVER_RACK, FIRE_EXTINGUISHER, KEYBOARD,
	STALL_DOOR, SINK_COUNTER, MIRROR, DISPENSER,
	FLUORESCENT_FIXTURE,
}

@export var kind := Kind.CHAIR
@export var accent_color := Color(0.12, 0.16, 0.22)

var primary: StandardMaterial3D
var secondary: StandardMaterial3D
var dark: StandardMaterial3D
var light: StandardMaterial3D
var powered := true
var illumination: OmniLight3D


func _build_parts() -> void:
	audio_material = _audio_material_for_kind()
	primary = _material(accent_color, 0.65)
	secondary = _material(Color(0.42, 0.44, 0.46), 0.45)
	dark = _material(Color(0.025, 0.035, 0.05), 0.3)
	light = _material(Color(0.82, 0.84, 0.8), 0.7)
	match kind:
		Kind.CHAIR: _chair()
		Kind.DESK: _desk(false)
		Kind.RECEPTION_DESK: _desk(true)
		Kind.MONITOR: _monitor()
		Kind.CABINET: _cabinet()
		Kind.CONFERENCE_TABLE: _conference_table()
		Kind.CUBICLE_DIVIDER: _divider()
		Kind.STAPLER: _stapler()
		Kind.TOILET: _toilet()
		Kind.SINK: _sink()
		Kind.COUCH: _couch()
		Kind.PLANT: _plant()
		Kind.WATER_COOLER: _water_cooler()
		Kind.COFFEE_MACHINE: _coffee_machine()
		Kind.TRASH_BIN: _trash_bin()
		Kind.LAMP: _lamp()
		Kind.COPY_MACHINE: _copy_machine()
		Kind.FRIDGE: _fridge()
		Kind.MICROWAVE: _microwave()
		Kind.WHITEBOARD: _whiteboard()
		Kind.SERVER_RACK: _server_rack()
		Kind.FIRE_EXTINGUISHER: _fire_extinguisher()
		Kind.KEYBOARD: _keyboard()
		Kind.STALL_DOOR: _stall_door()
		Kind.SINK_COUNTER: _sink_counter()
		Kind.MIRROR: _mirror()
		Kind.DISPENSER: _dispenser()
		Kind.FLUORESCENT_FIXTURE: _fluorescent_fixture()


func _audio_material_for_kind() -> String:
	match kind:
		Kind.DESK, Kind.RECEPTION_DESK, Kind.CONFERENCE_TABLE, Kind.WHITEBOARD: return "wood"
		Kind.CHAIR, Kind.COUCH, Kind.CUBICLE_DIVIDER: return "soft"
		Kind.CABINET, Kind.STAPLER, Kind.SERVER_RACK, Kind.FIRE_EXTINGUISHER, Kind.STALL_DOOR, Kind.FLUORESCENT_FIXTURE: return "metal"
		Kind.TOILET, Kind.SINK, Kind.SINK_COUNTER: return "ceramic"
		Kind.MIRROR, Kind.WATER_COOLER: return "glass"
		Kind.PLANT: return "plant"
		_: return "plastic"


func _part_audio_material(part_name: String) -> String:
	var lower := part_name.to_lower()
	if lower.contains("screen") or lower.contains("mirror") or lower.contains("jug") or lower.contains("carafe") or lower.contains("tube"):
		return "glass"
	if lower.contains("faucet") or lower.contains("hinge") or lower.contains("rail") or lower.contains("frame") or lower.contains("valve") or lower.contains("pole"):
		return "metal"
	if lower.contains("cushion") or lower.contains("seat") or lower.contains("backrest"):
		return "soft"
	if lower.contains("basin") or lower.contains("bowl") or lower.contains("pedestal") or lower.contains("tanklid"):
		return "ceramic" if kind in [Kind.TOILET, Kind.SINK, Kind.SINK_COUNTER] else audio_material
	return audio_material


func _chair() -> void:
	add_box_part("Seat", Vector3(0, 0.52, 0), Vector3(0.85, 0.16, 0.8), primary, 1.1)
	add_box_part("Backrest", Vector3(0, 1.03, 0.34), Vector3(0.9, 0.85, 0.12), primary, 1.2)
	add_box_part("LeftArm", Vector3(-0.5, 0.76, 0), Vector3(0.1, 0.12, 0.7), secondary, 1.4)
	add_box_part("RightArm", Vector3(0.5, 0.76, 0), Vector3(0.1, 0.12, 0.7), secondary, 1.4)
	for x in [-0.32, 0.32]:
		for z in [-0.28, 0.28]:
			add_box_part("Leg", Vector3(x, 0.25, z), Vector3(0.1, 0.5, 0.1), secondary, 1.8)


func _desk(reception: bool) -> void:
	var width := 3.6 if reception else 2.3
	add_box_part("Desktop", Vector3(0, 0.82, 0), Vector3(width, 0.16, 1.0), primary, 1.2)
	add_box_part("LeftPedestal", Vector3(-width * 0.38, 0.4, 0), Vector3(0.38, 0.8, 0.78), secondary)
	add_box_part("RightPedestal", Vector3(width * 0.38, 0.4, 0), Vector3(0.38, 0.8, 0.78), secondary)
	add_box_part("ModestyPanel", Vector3(0, 0.48, 0.42), Vector3(width * 0.72, 0.55, 0.1), primary, 1.1)
	if reception:
		add_box_part("Counter", Vector3(0, 1.28, 0.35), Vector3(width, 0.16, 0.48), primary, 1.3)


func _monitor() -> void:
	add_box_part("Screen", Vector3(0, 0.72, 0), Vector3(0.9, 0.58, 0.1), dark, 1.25)
	add_box_part("Stand", Vector3(0, 0.34, 0.02), Vector3(0.12, 0.42, 0.12), secondary, 1.7)
	add_box_part("Base", Vector3(0, 0.1, 0.02), Vector3(0.48, 0.08, 0.32), secondary, 1.5)


func _cabinet() -> void:
	add_box_part("Case", Vector3(0, 0.8, 0), Vector3(0.85, 1.6, 0.75), secondary)
	for y in [0.3, 0.75, 1.2]:
		add_box_part("Drawer", Vector3(0, y, -0.41), Vector3(0.72, 0.34, 0.12), primary, 1.3)


func _conference_table() -> void:
	add_box_part("Tabletop", Vector3(0, 0.78, 0), Vector3(4.4, 0.18, 1.6), primary, 1.1)
	for x in [-1.55, 1.55]:
		add_box_part("TableLeg", Vector3(x, 0.39, 0), Vector3(0.18, 0.78, 1.0), secondary, 1.4)


func _divider() -> void:
	add_box_part("Panel", Vector3(0, 0.78, 0), Vector3(2.3, 1.45, 0.1), primary, 0.9)
	add_box_part("TopRail", Vector3(0, 1.52, 0), Vector3(2.4, 0.08, 0.14), secondary, 1.5)
	add_box_part("LeftPost", Vector3(-1.16, 0.76, 0), Vector3(0.08, 1.52, 0.14), secondary, 1.5)
	add_box_part("RightPost", Vector3(1.16, 0.76, 0), Vector3(0.08, 1.52, 0.14), secondary, 1.5)


func _stapler() -> void:
	add_box_part("Base", Vector3(0, 0.05, 0), Vector3(0.28, 0.1, 0.9), primary, 2.0)
	add_box_part("Top", Vector3(0, 0.2, -0.02), Vector3(0.24, 0.13, 0.78), primary, 2.2)
	add_box_part("Hinge", Vector3(0, 0.15, 0.38), Vector3(0.3, 0.2, 0.13), secondary, 2.4)


func _toilet() -> void:
	add_box_part("Pedestal", Vector3(0, 0.32, 0.08), Vector3(0.55, 0.64, 0.58), light)
	add_box_part("Bowl", Vector3(0, 0.7, -0.08), Vector3(0.86, 0.34, 0.95), light, 1.4)
	add_box_part("Seat", Vector3(0, 0.93, -0.08), Vector3(0.8, 0.1, 0.85), dark, 1.5)
	add_box_part("Tank", Vector3(0, 1.2, 0.48), Vector3(0.9, 0.7, 0.3), light, 1.3)
	add_box_part("TankLid", Vector3(0, 1.58, 0.48), Vector3(0.98, 0.09, 0.36), light, 2.0)


func _sink() -> void:
	add_box_part("Basin", Vector3(0, 0.9, 0), Vector3(1.05, 0.22, 0.62), light, 1.4)
	add_box_part("Pedestal", Vector3(0, 0.43, 0.12), Vector3(0.32, 0.86, 0.34), light)
	add_box_part("Faucet", Vector3(0, 1.15, 0.18), Vector3(0.12, 0.42, 0.12), secondary, 2.2)


func _couch() -> void:
	add_box_part("Base", Vector3(0, 0.35, 0), Vector3(2.4, 0.38, 0.85), dark)
	add_box_part("Back", Vector3(0, 0.92, 0.34), Vector3(2.4, 0.82, 0.22), primary)
	add_box_part("LeftCushion", Vector3(-0.58, 0.62, -0.06), Vector3(1.06, 0.18, 0.68), primary, 0.8)
	add_box_part("RightCushion", Vector3(0.58, 0.62, -0.06), Vector3(1.06, 0.18, 0.68), primary, 0.8)
	add_box_part("LeftArm", Vector3(-1.27, 0.66, 0), Vector3(0.18, 0.62, 0.9), primary, 1.2)
	add_box_part("RightArm", Vector3(1.27, 0.66, 0), Vector3(0.18, 0.62, 0.9), primary, 1.2)


func _plant() -> void:
	add_box_part("Pot", Vector3(0, 0.28, 0), Vector3(0.58, 0.56, 0.58), primary, 1.5)
	add_box_part("Stem", Vector3(0, 0.9, 0), Vector3(0.12, 0.75, 0.12), secondary, 1.5)
	for offset in [Vector3(-0.28, 1.15, 0), Vector3(0.28, 1.32, 0.08), Vector3(0, 1.5, -0.18)]:
		add_box_part("Leaves", offset, Vector3(0.5, 0.42, 0.16), _material(Color(0.12, 0.38, 0.18), 0.8), 0.8)


func _water_cooler() -> void:
	add_box_part("Cooler", Vector3(0, 0.65, 0), Vector3(0.68, 1.3, 0.65), light)
	add_box_part("WaterJug", Vector3(0, 1.55, 0), Vector3(0.58, 0.68, 0.58), _material(Color(0.32, 0.68, 0.9, 0.65), 0.15), 1.1)
	add_box_part("Tap", Vector3(0, 0.82, -0.38), Vector3(0.24, 0.16, 0.18), primary, 2.0)


func _coffee_machine() -> void:
	add_box_part("Machine", Vector3(0, 0.35, 0), Vector3(0.58, 0.7, 0.48), dark, 1.5)
	add_box_part("Carafe", Vector3(0, 0.25, -0.34), Vector3(0.42, 0.46, 0.32), secondary, 1.7)
	add_box_part("Lid", Vector3(0, 0.73, 0), Vector3(0.52, 0.08, 0.42), primary, 2.0)


func _trash_bin() -> void:
	add_box_part("Bin", Vector3(0, 0.38, 0), Vector3(0.62, 0.76, 0.62), secondary, 1.1)
	add_box_part("Lid", Vector3(0, 0.8, 0), Vector3(0.68, 0.1, 0.68), dark, 1.5)


func _lamp() -> void:
	add_box_part("Base", Vector3(0, 0.06, 0), Vector3(0.48, 0.12, 0.48), secondary, 1.7)
	add_box_part("Pole", Vector3(0, 0.72, 0), Vector3(0.09, 1.35, 0.09), secondary, 2.0)
	add_box_part("Shade", Vector3(0, 1.42, 0), Vector3(0.65, 0.42, 0.65), primary, 1.0)


func _copy_machine() -> void:
	add_box_part("LowerCabinet", Vector3(0, 0.48, 0), Vector3(0.9, 0.96, 0.72), light)
	add_box_part("Printer", Vector3(0, 1.08, 0), Vector3(1.05, 0.42, 0.82), secondary, 1.2)
	add_box_part("ScannerLid", Vector3(0, 1.34, 0), Vector3(1.0, 0.09, 0.76), dark, 1.6)
	add_box_part("PaperTray", Vector3(0, 0.7, -0.48), Vector3(0.7, 0.12, 0.42), primary, 1.4)


func _fridge() -> void:
	add_box_part("Body", Vector3(0, 0.9, 0), Vector3(0.95, 1.8, 0.82), light)
	add_box_part("UpperDoor", Vector3(0, 1.3, -0.46), Vector3(0.84, 0.72, 0.12), secondary, 1.4)
	add_box_part("LowerDoor", Vector3(0, 0.48, -0.46), Vector3(0.84, 0.78, 0.12), secondary, 1.4)
	add_box_part("Handle", Vector3(-0.32, 1.05, -0.56), Vector3(0.08, 0.72, 0.08), dark, 2.0)


func _microwave() -> void:
	add_box_part("Body", Vector3(0, 0.3, 0), Vector3(0.86, 0.6, 0.62), secondary, 1.3)
	add_box_part("Door", Vector3(-0.12, 0.3, -0.36), Vector3(0.58, 0.48, 0.1), dark, 1.7)
	add_box_part("Controls", Vector3(0.34, 0.3, -0.36), Vector3(0.14, 0.48, 0.1), primary, 2.0)


func _whiteboard() -> void:
	add_box_part("Board", Vector3(0, 0.75, 0), Vector3(2.5, 1.4, 0.08), light, 1.0)
	add_box_part("TopFrame", Vector3(0, 1.48, 0), Vector3(2.62, 0.08, 0.12), secondary, 1.8)
	add_box_part("BottomFrame", Vector3(0, 0.02, 0), Vector3(2.62, 0.08, 0.12), secondary, 1.8)


func _server_rack() -> void:
	add_box_part("Rack", Vector3(0, 1.0, 0), Vector3(0.85, 2.0, 0.9), dark)
	for y in [0.35, 0.75, 1.15, 1.55]:
		add_box_part("Server", Vector3(0, y, -0.5), Vector3(0.72, 0.25, 0.18), secondary, 1.8)


func _fire_extinguisher() -> void:
	add_box_part("Tank", Vector3(0, 0.42, 0), Vector3(0.36, 0.84, 0.36), _material(Color(0.75, 0.04, 0.03), 0.4), 2.0)
	add_box_part("Valve", Vector3(0, 0.9, 0), Vector3(0.22, 0.16, 0.22), secondary, 2.2)
	add_box_part("Handle", Vector3(0.16, 1.02, 0), Vector3(0.3, 0.08, 0.08), dark, 2.4)


func _keyboard() -> void:
	add_box_part("Keyboard", Vector3(0, 0.05, 0), Vector3(0.72, 0.1, 0.26), dark, 2.0)
	add_box_part("KeyStrip", Vector3(0, 0.12, -0.04), Vector3(0.62, 0.05, 0.12), light, 2.2)


func _stall_door() -> void:
	add_box_part("Panel", Vector3(0, 1.05, 0), Vector3(0.92, 2.1, 0.08), primary, 1.0)
	add_box_part("TopHinge", Vector3(-0.43, 1.72, 0), Vector3(0.08, 0.18, 0.13), secondary, 2.0)
	add_box_part("BottomHinge", Vector3(-0.43, 0.38, 0), Vector3(0.08, 0.18, 0.13), secondary, 2.0)
	add_box_part("Latch", Vector3(0.34, 1.05, -0.08), Vector3(0.14, 0.18, 0.1), dark, 2.2)


func _sink_counter() -> void:
	add_box_part("LeftCabinet", Vector3(-0.82, 0.42, 0), Vector3(1.45, 0.84, 0.58), primary, 1.0)
	add_box_part("RightCabinet", Vector3(0.82, 0.42, 0), Vector3(1.45, 0.84, 0.58), primary, 1.0)
	add_box_part("Countertop", Vector3(0, 0.9, -0.02), Vector3(3.35, 0.13, 0.7), secondary, 1.25)
	for x in [-0.82, 0.82]:
		add_box_part("Basin", Vector3(x, 0.99, -0.08), Vector3(0.78, 0.12, 0.46), light, 1.4)
		add_box_part("Faucet", Vector3(x, 1.17, 0.18), Vector3(0.1, 0.38, 0.1), secondary, 2.2)


func _mirror() -> void:
	var mirror_material := _material(Color(0.58, 0.76, 0.8), 0.08)
	mirror_material.metallic = 0.72
	add_box_part("Mirror", Vector3(0, 0.62, 0), Vector3(1.35, 1.2, 0.06), mirror_material, 1.0)
	add_box_part("TopFrame", Vector3(0, 1.26, -0.01), Vector3(1.48, 0.08, 0.1), secondary, 1.5)
	add_box_part("BottomFrame", Vector3(0, -0.02, -0.01), Vector3(1.48, 0.08, 0.1), secondary, 1.5)
	add_box_part("LeftFrame", Vector3(-0.7, 0.62, -0.01), Vector3(0.08, 1.2, 0.1), secondary, 1.5)
	add_box_part("RightFrame", Vector3(0.7, 0.62, -0.01), Vector3(0.08, 1.2, 0.1), secondary, 1.5)


func _dispenser() -> void:
	add_box_part("Reservoir", Vector3(0, 0.3, 0), Vector3(0.28, 0.56, 0.2), light, 1.4)
	add_box_part("Pump", Vector3(0, 0.62, -0.04), Vector3(0.18, 0.12, 0.22), dark, 2.1)


func _fluorescent_fixture() -> void:
	powered = true
	var tube_material := _material(Color(1.0, 0.9, 0.68), 0.22)
	tube_material.emission_enabled = true
	tube_material.emission = Color(1.0, 0.82, 0.52)
	tube_material.emission_energy_multiplier = 2.4
	add_box_part("Housing", Vector3.ZERO, Vector3(2.4, 0.08, 0.55), secondary, 1.4)
	add_box_part("LeftTube", Vector3(0, -0.07, -0.15), Vector3(2.1, 0.06, 0.1), tube_material, 1.8)
	add_box_part("RightTube", Vector3(0, -0.07, 0.15), Vector3(2.1, 0.06, 0.1), tube_material, 1.8)
	illumination = OmniLight3D.new()
	illumination.name = "Illumination"
	illumination.position = Vector3(0, -0.22, 0)
	illumination.light_color = Color(1.0, 0.91, 0.76)
	illumination.light_energy = 1.65
	illumination.omni_range = 8.2
	illumination.shadow_enabled = false
	add_child(illumination)


func begin_hold() -> void:
	super.begin_hold()
	if kind == Kind.FLUORESCENT_FIXTURE:
		_set_fixture_powered(false)


func _on_part_released(_part_name: String, _piece: RigidBody3D, _size: Vector3) -> void:
	if kind == Kind.FLUORESCENT_FIXTURE:
		_set_fixture_powered(false)


func _on_part_removed(_part_name: String) -> void:
	if kind == Kind.FLUORESCENT_FIXTURE:
		_set_fixture_powered(false)


func knock_loose() -> void:
	if kind != Kind.FLUORESCENT_FIXTURE or not powered:
		return
	_set_fixture_powered(false)
	if multiplayer.is_server():
		var game := get_tree().current_scene
		if game.has_method("broadcast_prop_state"):
			game.broadcast_prop_state(self)


func network_state() -> Dictionary:
	return {"powered": powered} if kind == Kind.FLUORESCENT_FIXTURE else {}


func apply_network_state(state: Dictionary) -> void:
	if kind == Kind.FLUORESCENT_FIXTURE and state.has("powered"):
		_set_fixture_powered(bool(state["powered"]))


func _set_fixture_powered(value: bool) -> void:
	powered = value
	if illumination:
		illumination.visible = powered


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var value := StandardMaterial3D.new()
	value.albedo_color = color
	value.roughness = roughness
	if color.a < 1.0:
		value.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return value
