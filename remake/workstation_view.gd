extends Node3D
## Client-only seated camera and pointer projection onto the physical CRT.

var ui: RumbleUI
var menu: SessionMenu
var actor: RumbleActor
var screen := MeshInstance3D.new()
var eye := Camera3D.new()
var chair_eye := Vector3.ZERO
var focused := false
var yaw := 0.0
var pitch := 0.0
var looking_ahead := true
const DeskSupplies = preload("res://remake/desk_supplies.gd")
var kit: DeskSupplies
var rise := 0.0
var reticle: Label
var straw_view: Node3D
var _view_kit: DeskSupplies
signal prop_action(action: String, index: int)


func _ready() -> void:
	reticle = ui._label(ui._root, "·", 18, Color.WHITE)
	reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reticle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ui._place(reticle, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Vector4(-8, -12, 8, 12))
	reticle.hide()
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	add_child(eye)
	eye.near = 0.025
	var quad := QuadMesh.new()
	quad.size = Vector2(0.50, 0.35)
	screen.mesh = quad
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = ui.crt.get_texture()
	screen.material_override = mat
	add_child(screen)
	screen.hide()


func start(employee: RumbleActor, chair: Vector3, monitor: RumblePickup) -> void:
	actor = employee
	chair_eye = chair + Vector3.UP * 1.30
	screen.reparent(monitor, false)
	# The authored CRT's glass faces local -Z. Keep its bezel and case visible.
	screen.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.41, -0.253))
	screen.show()
	looking_ahead = true
	rise = 0.0
	eye.global_position = chair_eye
	eye.look_at(screen.global_position)
	yaw = eye.rotation.y
	pitch = eye.rotation.x
	eye.make_current()
	set_focus(false)


func stop() -> void:
	if not is_instance_valid(actor):
		return
	ui.crt.gui_release_focus()
	focused = false
	screen.hide()
	screen.reparent(self, false)
	actor.camera.make_current()
	actor = null
	kit = null
	if is_instance_valid(straw_view):
		straw_view.free()
	_view_kit = null
	reticle.hide()


func set_focus(value: bool) -> void:
	focused = value
	if not menu.is_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if focused else Input.MOUSE_MODE_CAPTURED
	if focused:
		ui.focus_app()
	else:
		ui.crt.gui_release_focus()
	update_eye(0.0)


func update_eye(delta: float) -> void:
	if not is_instance_valid(actor):
		return
	if focused and not screen.is_visible_in_tree():
		set_focus(false)
		return
	rise = move_toward(rise, RumbleActor.PEEK_RISE if peeking() else 0.0, delta * 1.7)
	reticle.visible = not focused and not menu.is_open
	if focused:
		var face := screen.global_transform
		var aspect := get_viewport().get_visible_rect().size.aspect()
		eye.fov = 44.0
		var depth := maxf(0.35, 0.50 / aspect) / (1.58 * tan(deg_to_rad(eye.fov * 0.5)))
		eye.global_transform = Transform3D(face.basis.orthonormalized(), face.origin + face.basis.z.normalized() * depth)
	else:
		if not menu.is_open:
			for device in Input.get_connected_joypads():
				var look := Vector2(Input.get_joy_axis(device, JOY_AXIS_RIGHT_X), Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y))
				if look.length() > 0.18:
					looking_ahead = false
					yaw -= look.x * delta * 2.8
					pitch = clampf(pitch - look.y * delta * 2.3, -1.4, 1.4)
		eye.fov = actor.camera.fov
		eye.global_position = chair_eye + Vector3.UP * rise
		if peeking():
			looking_ahead = false
		if looking_ahead:
			eye.look_at(screen.global_position)
			yaw = eye.rotation.y
			pitch = eye.rotation.x
		else:
			eye.rotation = Vector3(pitch, yaw, 0)
	var forward := -eye.global_basis.z
	var aligned := screen.is_visible_in_tree() and forward.dot(eye.global_position.direction_to(screen.global_position)) > 0.95
	var hint := "%s   •   Hold to peek" % ui._binding("jump", "Space")
	_update_straw_view()
	if is_instance_valid(kit):
		var index := kit.target(eye.global_position, forward)
		if kit.modes.has(DeskSupplies.IN_HAND):
			var held: int = kit.modes.find(DeskSupplies.IN_HAND)
			if held == DeskSupplies.STRAW:
				hint += "     %s   •   Shoot spitball     %s   •   Put straw down" % [ui._binding("attack", "LMB"), ui._binding("interact", "E")]
			else:
				hint += "     %s   •   Toss %s" % [ui._binding("attack", "LMB"), DeskSupplies.NAMES[held]]
		elif index >= 0:
			hint += "     %s   •   Pick up %s" % [ui._binding("interact", "E"), DeskSupplies.NAMES[index]]
		elif aligned:
			hint += "     %s   •   Use computer" % ui._binding("interact", "E")
	ui.desk_hint.text = "Esc / B   •   Look around" if focused else hint


func _update_straw_view() -> void:
	var equipped := is_instance_valid(kit) and kit.modes[DeskSupplies.STRAW] == DeskSupplies.IN_HAND
	if equipped and (not is_instance_valid(straw_view) or _view_kit != kit):
		if is_instance_valid(straw_view):
			straw_view.free()
		straw_view = actor.make_desk_straw_hand()
		straw_view.add_child(kit.make_straw())
		eye.add_child(straw_view)
		straw_view.position = Vector3(0.055, -0.12, -0.13)
		_view_kit = kit
	if is_instance_valid(straw_view):
		straw_view.visible = equipped and not focused


func peeking() -> bool:
	return not focused and not menu.is_open and Input.is_action_pressed("jump")


func screen_pixel(mouse: Vector2) -> Vector2:
	var origin := screen.to_local(eye.project_ray_origin(mouse))
	var ray := screen.global_basis.inverse() * eye.project_ray_normal(mouse)
	if ray.z >= -0.0001:
		return Vector2(-1, -1)
	var hit := origin - ray * (origin.z / ray.z)
	return (Vector2(hit.x / 0.50, -hit.y / 0.35) + Vector2(0.5, 0.5)) * Vector2(ui.crt.size)


func _input(event: InputEvent) -> void:
	if not is_instance_valid(actor) or menu.is_open:
		return
	if not focused:
		if event is InputEventMouseMotion:
			if event.relative.is_zero_approx():
				return
			looking_ahead = false
			yaw -= event.relative.x * menu.mouse_sensitivity
			pitch = clampf(pitch - event.relative.y * menu.mouse_sensitivity, -1.4, 1.4)
			update_eye(0.0)
		elif event.is_action_pressed("attack") and kit and kit.modes.has(DeskSupplies.IN_HAND):
			prop_action.emit("desk_toss", -1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("interact") and not event.is_echo():
			var index := kit.target(eye.global_position, -eye.global_basis.z) if kit else -1
			if kit and kit.modes[DeskSupplies.STRAW] == DeskSupplies.IN_HAND:
				prop_action.emit("desk_grab", DeskSupplies.STRAW)
			elif index >= 0 and not kit.modes.has(DeskSupplies.IN_HAND):
				prop_action.emit("desk_grab", index)
			elif screen.is_visible_in_tree() and not (kit and kit.modes.has(DeskSupplies.IN_HAND)) and -eye.global_basis.z.dot(eye.global_position.direction_to(screen.global_position)) > 0.95:
				set_focus(true)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B):
		set_focus(false)
	elif event is InputEventMouse:
		var mapped := event.duplicate() as InputEventMouse
		mapped.position = screen_pixel(event.position)
		mapped.global_position = mapped.position
		if mapped is InputEventMouseMotion:
			mapped.relative = mapped.position - screen_pixel(event.position - event.relative)
		ui.crt.push_input(mapped, true)
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		ui.crt.push_input(event, true)
	else:
		return
	get_viewport().set_input_as_handled()
