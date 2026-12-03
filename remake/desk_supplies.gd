extends Node3D
## One employee's setup-only props. No rigid bodies or damage to coworkers.
const Catalog = preload("res://remake/weapon_catalog.gd")
const NAMES := ["keyboard", "stapler", "blue pen", "red pen", "spitballs", "smoke grenade", "explosive grenade"]
const OFFSETS := [Vector3.ZERO, Vector3(-0.48, 0, -0.10), Vector3(0.40, 0, 0.04), Vector3(0.55, 0, -0.11),
	Vector3(0.48, 0, 0.25), Vector3(-0.48, 0, 0.16), Vector3(0.30, 0, -0.28)]
const SPITBALLS := 4
const SMOKE_GRENADE := 5
const EXPLOSIVE_GRENADE := 6
const GRENADE_DELAY := Catalog.DESK_GRENADE_FUSE
const RESET_SECONDS := 5.0
const SCATTER_SECONDS := 0.65
enum { ON_DESK, IN_HAND, IN_FLIGHT, SPENT, SCATTERED }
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
signal thunk(at: Vector3)
signal grenade_pop(kind: int, at: Vector3)


func build(key: RumblePickup, seat: Vector3) -> void:
	keyboard = key
	chair = seat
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
		elif i == SPITBALLS:
			_box(prop, Vector3(0.11, 0.006, 0.09), Vector3(0, 0.003, 0), Color("a6b4a0"))
			for at in [Vector3(-0.02, 0.022, -0.02), Vector3(0.02, 0.022, 0), Vector3(-0.01, 0.022, 0.02)]:
				_box(prop, Vector3(0.031, 0.030, 0.029), at, Color("f1eee2")).rotation.y = at.x * 30.0
			_box(prop, Vector3(0.043, 0.037, 0.039), Vector3.ZERO, Color("f1eee2")).rotation = Vector3(0.45, 0.6, 0.17)
		elif i >= SMOKE_GRENADE:
			prop.add_child(Catalog.make_model(Catalog.DESK_GRENADES[i - SMOKE_GRENADE]))
		else:
			var ink := Color("294e93") if i == 2 else Color("a33e43")
			_box(prop, Vector3(0.016, 0.016, 0.16), Vector3(0, 0.009, 0), ink)
			_box(prop, Vector3(0.020, 0.021, 0.05), Vector3(0, 0.012, 0.068), ink.darkened(0.35))
			_box(prop, Vector3(0.009, 0.010, 0.023), Vector3(0, 0.009, -0.088), Color.SILVER)
		_rest(i)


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
	items[i].global_transform = Transform3D(Basis(Vector3.UP, 0.35 * i), keyboard.home_position + OFFSETS[i])
	if i == SPITBALLS:
		_spitball_art(false)
	if i == 0:
		items[i].hide()
		keyboard.visible = keyboard.available


func _spitball_art(in_flight: bool) -> void:
	var prop := items[SPITBALLS]
	for child: Node3D in prop.get_children():
		child.visible = (child == prop.get_child(-1)) == in_flight


func _exit_tree() -> void:
	if is_instance_valid(keyboard):
		keyboard.visible = keyboard.available


func target(origin: Vector3, direction: Vector3) -> int:
	var result := -1
	var best := INF
	for i in items.size():
		if modes[i] != ON_DESK:
			continue
		var offset := items[i].global_position + Vector3.UP * 0.035 - origin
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
	items[i].global_transform = Transform3D(aim(), eye() + aim() * Vector3(0.18, -0.16, -0.36))


func toss() -> void:
	var i := modes.find(IN_HAND)
	if i < 0:
		return
	_hold(i)
	modes[i] = IN_FLIGHT
	ages[i] = 0.0
	if i == SPITBALLS:
		_spitball_art(true)
		items[i].global_position = eye() + aim() * Vector3(0.04, -0.05, -0.28)
		speeds[i] = -aim().z * 24.0
	else:
		speeds[i] = -aim().z * 10.0 + Vector3.UP * 2.0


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


func step(delta: float, owner_actor: RumbleActor, employees: Dictionary) -> void:
	wreck_left = maxf(0.0, wreck_left - delta)
	rise = move_toward(rise, RumbleActor.PEEK_RISE if want_peek else 0.0, delta * 1.7)
	var posture := Vector3(rise, yaw, pitch)
	if posture != last_posture:
		owner_actor.desk_posture(rise, yaw, pitch)
		last_posture = posture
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
			var gravity := 3.0 if i == SPITBALLS else 9.8
			var speed: Vector3 = speeds[i] + Vector3.DOWN * gravity * delta
			var to := from + speed * delta
			var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4)
			query.exclude = keyboard.collision_rids()
			var hit := get_world_3d().direct_space_state.intersect_ray(query)
			var normal: Vector3 = hit.get("normal", Vector3.ZERO)
			to = hit.get("position", to)
			# Seated rigs deliberately have collision disabled. Sweep against their
			# head and torso without ever calling combat or moving the victim.
			for other: RumbleActor in employees.values():
				if other == owner_actor:
					continue
				for limb in [1, 2]:
					var center: Vector3 = other._rig.bodies[limb].global_position
					var contact := Geometry3D.segment_intersects_sphere(from, to, center, 0.24)
					if not contact.is_empty():
						to = contact[0]
						normal = contact[1]
			if not normal.is_zero_approx():
				if speed.length() > 2.5:
					impacts += 1
					last_impact = to
					thunk.emit(to)
				if i == SPITBALLS:
					if wreck_left <= 0.0:
						_rest(i)
					else:
						modes[i] = SCATTERED
						items[i].hide()
					continue
				speed = speed.bounce(normal) * 0.38
				to += normal * 0.025
			speeds[i] = speed
			items[i].global_position = to
			items[i].rotate_x(delta * minf(speed.length(), 8))
			if i >= SMOKE_GRENADE and ages[i] >= GRENADE_DELAY:
				_pop_grenade(i)


func capture() -> Array:
	var active := []
	for i in items.size():
		if modes[i] != ON_DESK:
			active.append([i, modes[i], items[i].global_transform, items[i].visible])
	return [active, impacts, last_impact]


func apply(data: Array, fresh: bool) -> void:
	var active := []
	for entry: Array in data[0]:
		var i := int(entry[0])
		active.append(i)
		modes[i] = entry[1]
		items[i].global_transform = entry[2]
		items[i].visible = entry[3]
		if i == SPITBALLS:
			_spitball_art(modes[i] == IN_FLIGHT)
		if i == 0:
			keyboard.hide()
	if not fresh and impacts < int(data[1]):
		thunk.emit(data[2])
	impacts = data[1]
	for i in items.size():
		if modes[i] != ON_DESK and i not in active:
			_rest(i)
