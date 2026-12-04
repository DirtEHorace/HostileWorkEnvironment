extends Node3D
## One employee's setup-only props. No rigid bodies or damage to coworkers.
const Catalog = preload("res://remake/weapon_catalog.gd")
const Personnel = preload("res://remake/personnel.gd")
const NAMES := ["keyboard", "stapler", "blue pen", "red pen", "striped straw", "smoke grenade", "explosive grenade"]
const OFFSETS := [Vector3.ZERO, Vector3(-0.48, 0, -0.10), Vector3(0.40, 0, 0.04), Vector3(0.55, 0, -0.11),
	Vector3(0.58, 0, -0.44), Vector3(-0.48, 0, 0.16), Vector3(0.30, 0, -0.28)]
const STRAW := 4
const STRAW_LENGTH := 0.25
const STRAW_RADIUS := 0.008
const PELLET_RADIUS := 0.016
const PELLET_STICK_SECONDS := 5.0
const PELLET_FIRE_INTERVAL := 0.15
const STRAW_COLORS := [Color("cf263d"), Color("db4287"), Color("e888aa"), Color("e78624"),
	Color("91b83a"), Color("268354"), Color("199da6"), Color("245c8a"),
	Color("6545a1"), Color("654734"), Color("29292b")]
const SMOKE_GRENADE := 5
const EXPLOSIVE_GRENADE := 6
const GRENADE_DELAY := Catalog.DESK_GRENADE_FUSE
const RESET_SECONDS := 5.0
const SCATTER_SECONDS := 0.65
enum { ON_DESK, IN_HAND, IN_FLIGHT, SPENT, SCATTERED }

class StuckPellet extends MeshInstance3D:
	var surface: Node3D
	var local_point: Vector3
	var time_left := PELLET_STICK_SECONDS

	func surface_position(rendered := false) -> Vector3:
		if not is_instance_valid(surface):
			return global_position
		if rendered:
			return surface.get_global_transform_interpolated() * local_point
		return surface.to_global(local_point)

var items: Array[Node3D] = []
var modes: Array[int] = []
var speeds: Array[Vector3] = []
var ages: Array[float] = []
var keyboard: RumblePickup
var chair: Vector3
var rise := 0.0
var want_peek := false
var yaw := 0.0
var pitch := -0.12
var impacts := 0
var last_impact := Vector3.ZERO
var last_posture := Vector3.INF
var wreck_left := 0.0
var owner_actor: RumbleActor
var straw_color := 0
var _straw_material := ShaderMaterial.new()
var _straw_mesh: MeshInstance3D
var pellet: MeshInstance3D
var pellet_velocity := Vector3.ZERO
var pellet_left := 0.0
var _pellet_cooldown := 0.0
var _straw_rest: Transform3D
var _keyboard_home: Transform3D
var _stuck_pellets: Array[StuckPellet] = []
var _desk_trim: Node3D
var _finish: MeshInstance3D
var _plate: MeshInstance3D
var _plate_text: Label3D
var _accessories: Array[Node3D] = []
var _clock: Label3D
var _clock_seconds := -1
var _desk_choices := PackedByteArray()
signal thunk(at: Vector3)
signal grenade_pop(kind: int, at: Vector3)


func build(key: RumblePickup, seat: Vector3, employee: RumbleActor, color_index: int) -> void:
	keyboard = key
	chair = seat
	owner_actor = employee
	_keyboard_home = key.get_meta("home_pose", Transform3D(Basis.IDENTITY, key.home_position))
	yaw = _keyboard_home.basis.get_euler().y
	var keyboard_bottom := Catalog.assembly_bounds("keyboard", Catalog.component_ids("keyboard")).position.y
	_build_desk_trim(_keyboard_home.translated_local(Vector3.UP * keyboard_bottom))
	# The keyboard's authored base rests on the desktop. Center the straw
	# over the same surface, then back up to the mesh's open end.
	var straw_center: Vector3 = OFFSETS[STRAW] + Vector3.UP * (keyboard_bottom + STRAW_RADIUS)
	_straw_rest = _keyboard_home.translated_local(straw_center + Vector3.BACK * STRAW_LENGTH * 0.5)
	_straw_material.shader = preload("res://remake/paper_straw.gdshader")
	_set_straw_color(color_index)
	for i in NAMES.size():
		var prop := Node3D.new()
		add_child(prop)
		items.append(prop)
		modes.append(ON_DESK)
		speeds.append(Vector3.ZERO)
		ages.append(0.0)
		if i == 0:
			prop.add_child(Catalog.make_model("keyboard"))
		elif i == 1:
			_box(prop, Vector3(0.08, 0.018, 0.20), Vector3(0, 0.009, 0), Color("34353a"))
			_box(prop, Vector3(0.056, 0.028, 0.16), Vector3(0, 0.033, 0), Color.SILVER)
			_box(prop, Vector3(0.075, 0.035, 0.19), Vector3(0, 0.057, 0), Color("913d36")).rotation.x = 0.10
		elif i == STRAW:
			_straw_mesh = make_straw()
			prop.add_child(_straw_mesh)
		elif i >= SMOKE_GRENADE:
			prop.add_child(Catalog.make_model(Catalog.DESK_GRENADES[i - SMOKE_GRENADE]))
		else:
			var ink := Color("294e93") if i == 2 else Color("a33e43")
			_box(prop, Vector3(0.016, 0.016, 0.16), Vector3(0, 0.009, 0), ink)
			_box(prop, Vector3(0.020, 0.021, 0.05), Vector3(0, 0.012, 0.068), ink.darkened(0.35))
			_box(prop, Vector3(0.009, 0.010, 0.023), Vector3(0, 0.009, -0.088), Color.SILVER)
		_rest(i)
	pellet = MeshInstance3D.new()
	var paper := SphereMesh.new()
	paper.radius = PELLET_RADIUS
	paper.height = PELLET_RADIUS * 2.0
	paper.radial_segments = 8
	paper.rings = 4
	var finish := StandardMaterial3D.new()
	finish.albedo_color = Color("ddd8c7")
	finish.roughness = 1.0
	paper.material = finish
	pellet.mesh = paper
	add_child(pellet)
	pellet.hide()


func _build_desk_trim(surface: Transform3D) -> void:
	_desk_trim = Node3D.new()
	add_child(_desk_trim)
	_desk_trim.global_transform = surface
	_finish = _box(_desk_trim, Vector3(1.49, 0.002, 0.745), Vector3(0, 0.002, -0.25), Personnel.FINISHES[0])
	_plate = _box(_desk_trim, Vector3(0.20, 0.046, 0.045), Vector3(0.59, 0.025, 0.073), Color("af8856"))
	_plate_text = _desk_label(_plate, owner_actor.nickname.left(18), Vector3(0, 0, 0.024), 0.00135, Color.WHITE)
	var clock := _box(_desk_trim, Vector3(0.22, 0.112, 0.09), Vector3(-0.61, 0.056, 0.045), Color("333136"))
	_desk_label(clock, "MORNING BRIEF", Vector3(0, 0.035, 0.046), 0.00145, Color("ddcdb2"))
	_clock = _desk_label(clock, "00:45", Vector3(0, -0.010, 0.047), 0.0037, Color("ffb774"))
	for i in 2:
		var accessory := Node3D.new()
		_desk_trim.add_child(accessory)
		accessory.position = Vector3(-0.59, 0, -0.53)
		_accessories.append(accessory)
	_box(_accessories[0], Vector3(0.085, 0.07, 0.085), Vector3.UP * 0.035, Color("a8694f"))
	for side in [-1, 1]:
		var leaf := _box(_accessories[0], Vector3(0.034, 0.085, 0.025),
			Vector3(side * 0.023, 0.088, 0), Color("567854"))
		leaf.rotation.z = side * -0.43
	_box(_accessories[1], Vector3(0.067, 0.075, 0.067), Vector3.UP * 0.0375, Color("d1a278"))
	_box(_accessories[1], Vector3(0.030, 0.035, 0.018), Vector3(0.043, 0.044, 0), Color("d1a278"))
	update_desk(45.0, owner_actor.personnel)


func _desk_label(parent: Node3D, text: String, at: Vector3, pixel_size: float, tint: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.pixel_size = pixel_size
	label.font_size = 20
	label.outline_size = 0
	label.modulate = tint
	parent.add_child(label)
	label.position = at
	return label


func update_desk(remaining: float, choices: PackedByteArray) -> void:
	var seconds := maxi(0, ceili(remaining))
	if seconds != _clock_seconds:
		_clock_seconds = seconds
		_clock.text = "00:%02d" % seconds
	_desk_trim.visible = modes.is_empty() or modes[STRAW] != SCATTERED
	if choices == _desk_choices:
		return
	_desk_choices = choices
	_finish.visible = choices[9] != 0
	_finish.mesh.material.albedo_color = Personnel.FINISHES[choices[9]]
	_plate.visible = choices[10] != 0
	_plate.mesh.material.albedo_color = Color("956c3a") if choices[10] == 1 else Color("535c66")
	for i in _accessories.size():
		_accessories[i].visible = choices[11] == i + 1


func _box(parent: Node, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material = mat
	node.mesh = mesh
	parent.add_child(node)
	node.position = at
	return node


func _rest(i: int) -> void:
	modes[i] = ON_DESK
	ages[i] = 0.0
	items[i].show()
	if i == STRAW:
		items[i].global_transform = _straw_rest
		_straw_mesh.show()
	else:
		items[i].global_transform = _keyboard_home.translated_local(OFFSETS[i]) * Transform3D(Basis(Vector3.UP, 0.35 * i), Vector3.ZERO)
	if i == 0:
		items[i].hide()
		keyboard.visible = keyboard.available


func rest_position(index: int) -> Vector3:
	return _keyboard_home * OFFSETS[index]


func make_straw() -> MeshInstance3D:
	var tube := CylinderMesh.new()
	tube.top_radius = STRAW_RADIUS
	tube.bottom_radius = STRAW_RADIUS
	tube.height = STRAW_LENGTH
	tube.cap_top = false
	tube.cap_bottom = false
	tube.radial_segments = 20
	tube.material = _straw_material
	var art := MeshInstance3D.new()
	art.mesh = tube
	art.rotation.x = -PI / 2.0
	art.position.z = -STRAW_LENGTH * 0.5
	return art


func _set_straw_color(index: int) -> void:
	straw_color = index
	_straw_material.set_shader_parameter("stripe_color", STRAW_COLORS[index])


func _process(_delta: float) -> void:
	if not items.is_empty() and modes[STRAW] == IN_HAND and is_instance_valid(owner_actor):
		# Follow the rendered head, including interpolation on observers.
		items[STRAW].global_transform = owner_actor.desk_straw_pose(true)
	for stuck in _stuck_pellets:
		if is_instance_valid(stuck.surface):
			stuck.global_position = stuck.surface_position(true)


func _exit_tree() -> void:
	if is_instance_valid(keyboard):
		keyboard.visible = keyboard.available


func target(origin: Vector3, direction: Vector3) -> int:
	var result := -1
	var best := INF
	for i in items.size():
		if modes[i] != ON_DESK:
			continue
		var point := items[i].global_position + Vector3.UP * 0.035
		if i == STRAW:
			point = items[i].to_global(Vector3.FORWARD * STRAW_LENGTH * 0.5)
		var offset := point - origin
		var depth := offset.dot(direction)
		var miss := (offset - depth * direction).length()
		if depth > 0 and depth < 1.8 and miss < (0.19 if i == 0 else 0.10) and miss < best:
			result = i
			best = miss
	return result


func eye() -> Vector3:
	return chair + Vector3.UP * (1.30 + rise)


func aim() -> Basis:
	return Basis.from_euler(Vector3(pitch, yaw, 0), EULER_ORDER_YXZ)


func grab(i: int) -> void:
	if i == STRAW and modes[STRAW] == IN_HAND:
		_rest(STRAW)
		return
	if i < 0 or i >= items.size() or modes.has(IN_HAND) or modes[i] != ON_DESK:
		return
	if target(eye(), -aim().z) != i:
		return
	modes[i] = IN_HAND
	if i == 0:
		keyboard.hide()
	items[i].show()
	_hold(i)


func _hold(i: int) -> void:
	if i == STRAW:
		items[i].global_transform = owner_actor.desk_straw_pose()
		_straw_mesh.visible = not owner_actor.is_local
	else:
		items[i].global_transform = Transform3D(aim(), eye() + aim() * Vector3(0.18, -0.16, -0.36))


func toss(employees: Dictionary) -> void:
	var i := modes.find(IN_HAND)
	if i < 0:
		return
	if i == STRAW:
		_shoot_spitball(employees)
		return
	_hold(i)
	modes[i] = IN_FLIGHT
	ages[i] = 0.0
	speeds[i] = -aim().z * 10.0 + Vector3.UP * 2.0


func _shoot_spitball(employees: Dictionary) -> void:
	if pellet_left > 0.0 or _pellet_cooldown > 0.0:
		return
	_pellet_cooldown = PELLET_FIRE_INTERVAL
	owner_actor.desk_posture(rise, yaw, pitch, true)
	_hold(STRAW)
	var muzzle := items[STRAW].to_global(Vector3.FORWARD * STRAW_LENGTH)
	var hit := _flight_contact(items[STRAW].global_position, muzzle, employees, true)
	if not hit.is_empty():
		_stick_pellet(hit)
		return
	pellet.global_position = muzzle
	pellet_velocity = -aim().z * 24.0
	pellet_left = 0.8
	pellet.show()


func finish_grenades() -> void:
	for i in [SMOKE_GRENADE, EXPLOSIVE_GRENADE]:
		if modes[i] == IN_FLIGHT:
			_pop_grenade(i)


func _pop_grenade(i: int) -> void:
	modes[i] = SPENT
	ages[i] = 0.0
	items[i].hide()
	grenade_pop.emit(i, items[i].global_position)


func scatter(at: Vector3) -> void:
	wreck_left = RESET_SECONDS
	for i in items.size():
		if modes[i] not in [ON_DESK, IN_HAND]:
			continue
		var offset := items[i].global_position - at
		offset.y = 0.0
		speeds[i] = (offset + Vector3(OFFSETS[i].x, 0, 0.25)).normalized() * 4.0 + Vector3.UP * 2.6
		modes[i] = SCATTERED
		ages[i] = 0.0
		if i == STRAW:
			_straw_mesh.show()


func step(delta: float, employee: RumbleActor, employees: Dictionary) -> void:
	wreck_left = maxf(0.0, wreck_left - delta)
	rise = move_toward(rise, RumbleActor.PEEK_RISE if want_peek else 0.0, delta * 1.7)
	var posture := Vector3(rise, yaw, pitch)
	var straw_held := modes[STRAW] == IN_HAND
	if posture != last_posture or straw_held != employee.desk_straw_held:
		employee.desk_posture(rise, yaw, pitch, straw_held)
		last_posture = posture
	_step_pellet(delta, employees)
	for i in items.size():
		if modes[i] == SPENT:
			ages[i] += delta
			if ages[i] >= RESET_SECONDS and wreck_left <= 0.0:
				_rest(i)
		elif modes[i] == SCATTERED:
			ages[i] += delta
			if wreck_left <= 0.0:
				_rest(i)
			elif ages[i] < SCATTER_SECONDS:
				speeds[i] += Vector3.DOWN * 9.8 * delta
				items[i].global_position += speeds[i] * delta
				items[i].rotate_x(delta * 9.0)
			else:
				items[i].hide()
		elif modes[i] == IN_HAND:
			_hold(i)
		elif modes[i] == IN_FLIGHT:
			ages[i] += delta
			if ages[i] > 2.2:
				if i >= SMOKE_GRENADE:
					_pop_grenade(i)
				elif wreck_left <= 0.0:
					_rest(i)
				else:
					modes[i] = SCATTERED
					items[i].hide()
				continue
			var from := items[i].global_position
			var speed: Vector3 = speeds[i] + Vector3.DOWN * 9.8 * delta
			var to := from + speed * delta
			var hit := _flight_contact(from, to, employees)
			var normal: Vector3 = hit.get("normal", Vector3.ZERO)
			to = hit.get("position", to)
			if not normal.is_zero_approx():
				if speed.length() > 2.5:
					_register_impact(to)
				speed = speed.bounce(normal) * 0.38
				to += normal * 0.025
			speeds[i] = speed
			items[i].global_position = to
			items[i].rotate_x(delta * minf(speed.length(), 8))
			if i >= SMOKE_GRENADE and ages[i] >= GRENADE_DELAY:
				_pop_grenade(i)


func _flight_contact(from: Vector3, to: Vector3, employees: Dictionary, spitball := false) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4)
	if not spitball:
		query.exclude = keyboard.collision_rids()
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	to = hit.get("position", to)
	# Seated rigs have collision disabled. Sweep against them without dealing damage.
	for other: RumbleActor in employees.values():
		if other == owner_actor:
			continue
		for limb in [1, 2]:
			var body: Node3D = other._rig.bodies[limb]
			var contact := _spitball_body_contact(from, to, body, limb) if spitball else \
				Geometry3D.segment_intersects_sphere(from, to, body.global_position, 0.24)
			if not contact.is_empty():
				to = contact[0]
				hit = {"position": to, "normal": contact[1], "collider": body}
	return hit


func _spitball_body_contact(from: Vector3, to: Vector3, body: Node3D, limb: int) -> PackedVector3Array:
	# Match the rounded art of the shirt and head more closely than the
	# generous hit radius used for bouncing thrown stationery.
	var center := Vector3.DOWN * (0.02 if limb == 2 else 0.10)
	var radii := Vector3(0.215, 0.215, 0.195) if limb == 2 else Vector3(0.29, 0.31, 0.17)
	var contact := Geometry3D.segment_intersects_sphere(
		(body.to_local(from) - center) / radii, (body.to_local(to) - center) / radii, Vector3.ZERO, 1.0)
	if not contact.is_empty():
		contact[0] = body.to_global(center + contact[0] * radii)
		contact[1] = (body.global_basis * (contact[1] / radii)).normalized()
	return contact


func _register_impact(at: Vector3) -> void:
	impacts += 1
	last_impact = at
	thunk.emit(at)


func _step_pellet(delta: float, employees: Dictionary) -> void:
	_pellet_cooldown = maxf(0.0, _pellet_cooldown - delta)
	while not _stuck_pellets.is_empty() and _stuck_pellets[0].time_left <= delta:
		_stuck_pellets.pop_front().free()
	for stuck in _stuck_pellets:
		stuck.time_left -= delta
	if pellet_left <= 0.0:
		return
	var travel_time := minf(delta, pellet_left)
	pellet_left = maxf(0.0, pellet_left - delta)
	var from := pellet.global_position
	pellet_velocity += Vector3.DOWN * 3.0 * travel_time
	var to := from + pellet_velocity * travel_time
	var hit := _flight_contact(from, to, employees, true)
	if not hit.is_empty():
		_stick_pellet(hit)
		pellet_left = 0.0
	pellet.global_position = hit.get("position", to)
	pellet.visible = pellet_left > 0.0


func _add_stuck_pellet(at: Vector3) -> StuckPellet:
	var stuck := StuckPellet.new()
	stuck.mesh = pellet.mesh
	add_child(stuck)
	stuck.global_position = at
	_stuck_pellets.append(stuck)
	return stuck


func _stick_pellet(hit: Dictionary) -> void:
	var stuck := _add_stuck_pellet(hit.position + hit.normal * PELLET_RADIUS * 0.5)
	stuck.surface = hit.get("collider") as Node3D
	if is_instance_valid(stuck.surface):
		stuck.local_point = stuck.surface.to_local(stuck.global_position)
	_register_impact(hit.position)


func capture() -> Array:
	var active := []
	for i in items.size():
		if modes[i] != ON_DESK:
			active.append([i, modes[i], items[i].global_transform, items[i].visible])
	var stuck_points := PackedVector3Array()
	for stuck in _stuck_pellets:
		stuck_points.append(stuck.surface_position())
	return [active, impacts, last_impact, straw_color, pellet.global_position if pellet.visible else null, stuck_points]


func apply(data: Array, fresh: bool) -> void:
	if straw_color != int(data[3]):
		_set_straw_color(int(data[3]))
	pellet.visible = data[4] is Vector3
	if pellet.visible:
		pellet.global_position = data[4]
	var stuck_points: PackedVector3Array = data[5]
	while _stuck_pellets.size() > stuck_points.size():
		_stuck_pellets.pop_back().free()
	for i in stuck_points.size():
		if i < _stuck_pellets.size():
			_stuck_pellets[i].global_position = stuck_points[i]
		else:
			_add_stuck_pellet(stuck_points[i])
	var active := []
	for entry: Array in data[0]:
		var i := int(entry[0])
		active.append(i)
		modes[i] = entry[1]
		items[i].global_transform = entry[2]
		items[i].visible = entry[3]
		if i == STRAW:
			_straw_mesh.visible = modes[i] != IN_HAND or not owner_actor.is_local
		if i == 0:
			keyboard.hide()
	if not fresh and impacts < int(data[1]):
		thunk.emit(data[2])
	impacts = data[1]
	for i in items.size():
		if modes[i] != ON_DESK and i not in active:
			_rest(i)
