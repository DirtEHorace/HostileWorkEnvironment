class_name RumblePickup
extends RigidBody3D

const Catalog = preload("res://remake/weapon_catalog.gd")
const CARRY_SOLIDS := 1 | 4 | RumbleProjectile.DEBRIS_LAYER
## Held props get a dedicated layer so they block projectiles without snagging the world.
const HELD_SHIELD_LAYER := RumbleProjectile.SHIELD_LAYER
const PROJECTILE_LAYER := RumbleProjectile.FLIGHT_LAYER
signal wind_hit(victim: Node, owner_id: int, speed: float, motion: Vector3, point: Vector3, source: String)

const BLOWER_CAPACITY := 3
var gusts_left := 0
var wind_owner := 0
var _wind_left := 0.0
var _wind_hits := {}
var _impact_source := "leaf_blower"
var _wind_motion := {}

var pickup_id: int = 0
var kind: String = "chair"
var remaining_parts := PackedStringArray()
var parts_initialized: bool = false
var ammo: int:
	get:
		return remaining_parts.size()
var available: bool = true:
	set(value):
		if available == value:
			return
		available = value
		if is_node_ready():
			_apply_availability()
var dynamic_drop: bool = false
var walk_through := false:
	set(value):
		if walk_through == value:
			return
		walk_through = value
		if is_node_ready():
			_update_collision_filters()
var support_id: int = -1
## A Riot Shield set down as cover: it stays standing until picked up or broken.
var planted: bool = false
## Who planted it; their stuff outside is cleared when they go back to the break room.
var planted_by: int = 0
var carry_blocked := false
var home_position := Vector3.ZERO
var holder_id: int = 0:
	set(value):
		if holder_id != value:
			if holder_id != 0:
				pose_art(Vector3.ZERO)
			holder_id = value
			local_grip = false
			carry_blocked = false
			physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF if value != 0 else PHYSICS_INTERPOLATION_MODE_INHERIT
			reset_physics_interpolation()
			if is_node_ready():
				_update_collision_filters()
				_apply_highlight()
var simulation_enabled: bool = true:
	set(value):
		_simulation_explicit = true
		if simulation_enabled == value:
			return
		simulation_enabled = value
		if is_node_ready():
			_apply_availability()

var _simulation_explicit := false
var _model: Node3D
var _grip_meshes: Array[MeshInstance3D] = []
var _model_kind := ""
var _shapes: Array[CollisionShape3D] = []
var _bodies: Dictionary = {}
var _joints: Dictionary = {}
var _exclusions: Array[RID] = []
var _target: Dictionary = {}
var local_grip := false:
	set(value):
		if local_grip != value:
			local_grip = value
			reset_physics_interpolation()
var _replica_settled := false
var _highlighted := false
var _selection_material: StandardMaterial3D
var _highlighted_component := ""
var _component_charging := false
var _component_material: StandardMaterial3D
var _carry_shape := BoxShape3D.new()


func _init() -> void:
	collision_layer = 4
	collision_mask = 1 | 2 | 4 | 8
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	linear_damp = 0.15
	angular_damp = 0.4
	continuous_cd = true
	can_sleep = true
	set_meta("pickup_ref", self)


func _ready() -> void:
	planted = kind in Catalog.MOUNTED and not dynamic_drop
	if not _simulation_explicit:
		simulation_enabled = multiplayer.is_server()
	if not parts_initialized:
		remaining_parts = Catalog.component_ids(kind)
		parts_initialized = true
	_selection_material = StandardMaterial3D.new()
	_selection_material.albedo_color = Color(1.0, 0.68, 0.23, 0.32)
	_selection_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_selection_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_component_material = _selection_material.duplicate()
	_refresh_geometry()


func set_parts(ids: PackedStringArray) -> void:
	var canonical := PackedStringArray()
	for id in Catalog.component_ids(kind):
		if id in ids:
			canonical.append(id)
	if parts_initialized and remaining_parts == canonical and _model_kind == kind:
		return
	remaining_parts = canonical
	parts_initialized = true
	if is_node_ready():
		_refresh_geometry()
		sleeping = false


func _set_mass(body: RigidBody3D, ids: PackedStringArray, factor: float) -> void:
	body.mass = maxf(0.01, Catalog.physics_mass(kind, ids) * factor)
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Catalog.physics_center(kind, ids)
	body.inertia = Vector3.ZERO
	body.physics_material_override = Catalog.physics_material(kind, ids)
	body.gravity_scale = gravity_scale


func _refresh_geometry() -> void:
	clear_wind()
	var old_state := capture_physics()
	for joint: Joint3D in _joints.values():
		joint.free()
	_joints.clear()
	for body: RigidBody3D in _bodies.values():
		_set_holder_exceptions(body, false)
		remove_collision_exception_with(body)
		body.free()
	_bodies.clear()
	for shape in _shapes:
		shape.free()
	_shapes.clear()
	if is_instance_valid(_model):
		_model.free()
	_grip_meshes.clear()
	_model = Node3D.new()
	_model.name = "FurnitureModel"
	add_child(_model)
	_model_kind = kind
	var articulated: String = {"toilet": "seat_lid", "copier": "scanner_lid", "fridge": "door_0", "cabinet": "door_0", "desk": "drawer_0", "chair": "base"}.get(kind, "")
	if remaining_parts.size() < 2 or articulated not in remaining_parts:
		articulated = ""
	var root_ids := remaining_parts.duplicate()
	if not articulated.is_empty():
		root_ids.remove_at(root_ids.find(articulated))
	var total := Catalog.physics_mass(kind, remaining_parts)
	var factor := minf(1.0, 80.0 / maxf(total, 0.01))
	_set_mass(self, root_ids, factor)
	for id in remaining_parts:
		var parent: Node3D = _model
		if id == articulated:
			var body := RigidBody3D.new()
			body.name = "Articulated_" + id
			body.top_level = true
			body.collision_layer = 4
			body.collision_mask = collision_mask
			body.angular_damp = 1.5
			body.linear_damp = 0.5
			body.continuous_cd = true
			body.set_meta("pickup_ref", self)
			body.set_meta("component_id", id)
			add_child(body)
			body.global_transform = global_transform
			body.linear_velocity = linear_velocity
			body.angular_velocity = angular_velocity
			_set_mass(body, PackedStringArray([id]), factor)
			body.add_collision_exception_with(self)
			add_collision_exception_with(body)
			_set_holder_exceptions(body, true)
			_bodies[id] = body
			parent = body
		var art := Catalog.make_component_model(kind, id, false)
		parent.add_child(art)
		for mesh: MeshInstance3D in art.get_children():
			_grip_meshes.append(mesh)
		if kind == "rpg" and id == "tube":
			var stamp := Label3D.new()
			stamp.text = "FOR INTERNAL USE ONLY" if "memo" in remaining_parts else "ISSUE RESOLVED"
			stamp.font_size = 32
			stamp.pixel_size = 0.00055
			stamp.position = Vector3(0.058, 0.23, 0.086)
			stamp.rotation.y = PI / 2
			parent.add_child(stamp)
	for descriptor: Dictionary in Catalog.physics_shapes(kind, remaining_parts):
		var shape := CollisionShape3D.new()
		shape.shape = descriptor.shape
		shape.transform = descriptor.transform
		shape.set_meta("component_id", descriptor.component_id)
		var body: RigidBody3D = _bodies.get(str(descriptor.component_id), self)
		body.add_child(shape)
		if body == self:
			_shapes.append(shape)
	if not articulated.is_empty():
		var spec := Catalog.joint_spec(kind, articulated)
		var joint: Joint3D
		if spec.type == "slider":
			var slider := SliderJoint3D.new()
			slider.basis = Basis(Quaternion(Vector3.RIGHT, spec.axis))
			slider.set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_LOWER, spec.limits.x)
			slider.set_param(SliderJoint3D.PARAM_LINEAR_LIMIT_UPPER, spec.limits.y)
			slider.set_param(SliderJoint3D.PARAM_ANGULAR_LIMIT_LOWER, 0.0)
			slider.set_param(SliderJoint3D.PARAM_ANGULAR_LIMIT_UPPER, 0.0)
			joint = slider
		else:
			var hinge := HingeJoint3D.new()
			hinge.basis = Basis(Quaternion(Vector3.BACK, spec.axis))
			# A swivel crosses the +/-PI seam without a mechanical stop.
			hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, kind != "chair")
			hinge.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, spec.limits.x)
			hinge.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, spec.limits.y)
			joint = hinge
		joint.name = spec.type.to_pascal_case() + "_" + articulated
		joint.position = spec.anchor
		add_child(joint)
		# Hinge angles use child-to-root; slider displacement uses root-to-child.
		joint.node_a = joint.get_path_to(self if spec.type == "slider" else _bodies[articulated])
		joint.node_b = joint.get_path_to(_bodies[articulated] if spec.type == "slider" else self)
		_joints[articulated] = joint
		var previous: Dictionary = old_state.get("joints", {}).get(articulated, {})
		if not previous.is_empty():
			_write_state(_bodies[articulated], previous)
	_apply_availability()


func set_available(value: bool) -> void:
	available = value


func _apply_availability() -> void:
	var usable := available and not remaining_parts.is_empty()
	visible = usable
	freeze = not usable or not simulation_enabled or holder_id != 0 or planted
	if freeze:
		clear_wind()
	_update_collision_filters()
	for shape in _shapes:
		shape.disabled = not usable
	for body: RigidBody3D in _bodies.values():
		body.visible = usable
		body.freeze = freeze
	if not usable:
		end_hold()
		_highlighted = false
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
	_apply_highlight()


func _update_collision_filters() -> void:
	var usable := available and not remaining_parts.is_empty()
	var solid := usable and holder_id == 0
	var held := usable and holder_id != 0
	var layer := RumbleProjectile.DEBRIS_LAYER if walk_through else 4
	var mask := CARRY_SOLIDS | RumbleProjectile.FLIGHT_LAYER if walk_through else 15
	collision_layer = layer if solid else (HELD_SHIELD_LAYER if held else 0)
	collision_mask = mask if solid else (PROJECTILE_LAYER if held else 0)
	for body: RigidBody3D in _bodies.values():
		body.collision_layer = collision_layer
		body.collision_mask = collision_mask


func _set_holder_exceptions(body: RigidBody3D, enabled: bool) -> void:
	for limb in _exclusions:
		if enabled:
			PhysicsServer3D.body_add_collision_exception(body.get_rid(), limb)
			PhysicsServer3D.body_add_collision_exception(limb, body.get_rid())
		else:
			PhysicsServer3D.body_remove_collision_exception(body.get_rid(), limb)
			PhysicsServer3D.body_remove_collision_exception(limb, body.get_rid())


func begin_hold(new_holder_id: int, exclusions: Array[RID]) -> void:
	end_hold()
	if not available or remaining_parts.is_empty() or new_holder_id == 0:
		return
	holder_id = new_holder_id
	planted = false
	planted_by = 0
	_exclusions = exclusions.duplicate()
	for body: RigidBody3D in [self] + _bodies.values():
		_set_holder_exceptions(body, true)
		body.sleeping = false
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
	_apply_availability()


func end_hold() -> void:
	for body: RigidBody3D in [self] + _bodies.values():
		_set_holder_exceptions(body, false)
	_exclusions.clear()
	var released := holder_id != 0
	holder_id = 0
	if released and available and not remaining_parts.is_empty() and simulation_enabled and not planted:
		for body: RigidBody3D in [self] + _bodies.values():
			body.freeze = false
			body.sleeping = false
	set_component_highlight("", false)


func collision_rids() -> Array[RID]:
	var result: Array[RID] = [get_rid()]
	for body: RigidBody3D in _bodies.values():
		result.append(body.get_rid())
	return result


# Move only render roots, including pieces attached to a separate hinged body.
func pose_art(world_offset: Vector3) -> void:
	if is_instance_valid(_model):
		_model.position = global_basis.inverse() * world_offset
	for id: String in _bodies:
		var body: RigidBody3D = _bodies[id]
		var art := body.get_node(NodePath(id)) as Node3D
		art.position = body.global_basis.inverse() * world_offset


func grip_pose(anchor: Vector3, yaw: float, pitch: float, lift: float = 0.0) -> Transform3D:
	return Catalog.hold_pose(kind, remaining_parts, anchor, yaw, pitch, lift)


## Follow a remaining piece's rendered surface, including art offsets and hinges.
## The assembly bounds alone can place the hand in gaps between pieces.
func visible_grip(palm: Vector3, eye: Vector3) -> Vector3:
	var closest := palm
	var best := INF
	for mesh in _grip_meshes:
		var pose := mesh.global_transform
		var inverse := pose.affine_inverse()
		var bounds := mesh.get_aabb()
		var local_palm := inverse * palm
		var point := local_palm.clamp(bounds.position, bounds.end)
		if bounds.has_point(local_palm):
			# If the palm is already inside the piece, use its camera-facing surface.
			var near_face: Variant = bounds.intersects_segment(inverse * eye, local_palm)
			if near_face is Vector3:
				point = near_face
		var surface := pose * point
		var distance := palm.distance_squared_to(surface)
		if distance < best:
			best = distance
			# Keep the fist center just in front of the mesh so the fingers stay visible.
			closest = surface + surface.direction_to(eye) * 0.035
	return closest


## What a hit does to this held assembly. See Catalog.shield_absorb.
func shield_absorb(hit_mass: float, speed: float, hit_class: String) -> Dictionary:
	return Catalog.shield_absorb(kind, remaining_parts, hit_mass, speed, hit_class)


## Riot Shield: the top stands upright across the chest, legs pointing outward.
func shield_pose(origin: Vector3, yaw: float) -> Transform3D:
	var bounds := Catalog.assembly_bounds(kind, remaining_parts)
	var facing := Basis(Vector3.UP, yaw)
	var basis := facing * Basis(Vector3.RIGHT, PI / 2.0)
	var center := origin + Vector3.UP * 1.1 - facing.z * 0.95
	return Transform3D(basis, center - basis * bounds.get_center())


func drive_hold(target: Transform3D) -> void:
	if holder_id == 0 or not freeze or not available:
		return
	var start := global_transform
	if start.is_equal_approx(target):
		return
	var change := target * start.affine_inverse()
	for body: RigidBody3D in _bodies.values():
		body.global_transform = change * body.global_transform
	global_transform = target


static func clear_visual_travel(space: PhysicsDirectSpaceState3D, shape: Shape3D, start: Transform3D, motion: Vector3, excluded: Array[RID]) -> float:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = start
	query.collision_mask = CARRY_SOLIDS
	query.exclude = excluded
	if not space.intersect_shape(query, 1).is_empty():
		return -1.0
	if motion.is_zero_approx():
		return 1.0
	query.motion = motion
	return space.cast_motion(query)[0]


func drive_clear_hold(target: Transform3D, anchor: Vector3) -> void:
	var bounds := _carry_bounds()
	var half_height := 0.5 * (target.basis.inverse() * Vector3.UP).abs().dot(_carry_shape.size)
	var minimum_y := anchor.y - 1.2 + half_height + 0.025
	anchor.y = maxf(anchor.y, minimum_y)
	var target_center_y := (target * bounds.get_center()).y
	target.origin.y += maxf(0.0, minimum_y - target_center_y)
	var center := target * bounds.get_center()
	var motion := center - anchor
	var fraction := clear_visual_travel(get_world_3d().direct_space_state, _carry_shape,
		Transform3D(target.basis, anchor), motion, collision_rids())
	carry_blocked = fraction < 0.0
	if not carry_blocked:
		target.origin -= motion * (1.0 - fraction)
		drive_hold(target)
		return
	# The new orientation doesn't fit at the shoulder. Slide the last safe
	# grip toward the target so walking parallel to a wall still carries it.
	var start := Transform3D(global_basis, global_transform * bounds.get_center())
	var displacement := center - start.origin
	var moved := Vector3.ZERO
	var excluded := collision_rids()
	for axis in [Vector3.UP, Vector3.RIGHT, Vector3.BACK]:
		var step: Vector3 = axis * displacement.dot(axis)
		if not step.is_zero_approx():
			var safe := clear_visual_travel(get_world_3d().direct_space_state, _carry_shape, start.translated(moved), step, excluded)
			moved += step * maxf(0.0, safe)
	drive_hold(global_transform.translated(moved))


func carry_boundary(offset := Vector3.ZERO) -> Dictionary:
	var bounds := _carry_bounds()
	return {"shape": _carry_shape, "pose": Transform3D(global_basis, global_transform * bounds.get_center() + offset)}


func pose_clear_art(offset: Vector3) -> void:
	if carry_blocked or offset.is_zero_approx():
		pose_art(Vector3.ZERO)
		return
	var boundary := carry_boundary()
	var fraction := clear_visual_travel(get_world_3d().direct_space_state, boundary.shape, boundary.pose, offset, collision_rids())
	pose_art(offset * maxf(0.0, fraction))


func _carry_bounds() -> AABB:
	var bounds := Catalog.assembly_bounds(kind, remaining_parts)
	for id: String in _bodies:
		var relative: Transform3D = global_transform.affine_inverse() * _bodies[id].global_transform
		bounds = bounds.merge(relative * Catalog.component(kind, id).bounds)
	var size := bounds.size + Vector3.ONE * 0.024
	if not _carry_shape.size.is_equal_approx(size):
		_carry_shape.size = size
	return bounds


func release_is_clear(pose: Transform3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = CARRY_SOLIDS | 2 | RumbleProjectile.FLIGHT_LAYER
	query.exclude = collision_rids()
	var change := pose * global_transform.affine_inverse()
	var space := get_world_3d().direct_space_state
	for shape in _shapes:
		if shape.disabled:
			continue
		query.shape = shape.shape
		query.transform = change * shape.global_transform
		if not space.intersect_shape(query, 1).is_empty():
			return false
	return true


func reset_home(pose: Transform3D, full_parts: PackedStringArray) -> void:
	clear_wind()
	planted = kind in Catalog.MOUNTED and not dynamic_drop
	planted_by = 0
	end_hold()
	_target.clear()
	freeze = true
	global_transform = pose
	home_position = pose.origin
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	set_parts(full_parts)
	for body: RigidBody3D in _bodies.values():
		body.freeze = true
		body.global_transform = pose
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = false
		body.reset_physics_interpolation()
	available = not remaining_parts.is_empty()
	sleeping = false
	reset_physics_interpolation()
	_apply_availability()


func capture_physics() -> Dictionary:
	var state := {"t": global_transform, "v": linear_velocity, "w": angular_velocity, "sleep": sleeping}
	if kind == "leaf_blower":
		state["gusts_left"] = gusts_left
	if carry_blocked:
		state["carry_blocked"] = true
	if walk_through:
		state["walk_through"] = true
	var joints := {}
	for id in _bodies:
		var body: RigidBody3D = _bodies[id]
		joints[id] = {"t": body.global_transform, "v": body.linear_velocity, "w": body.angular_velocity, "sleep": body.sleeping}
	state["joints"] = joints
	return state


func _write_state(body: RigidBody3D, state: Dictionary) -> void:
	body.global_transform = state.get("t", body.global_transform)
	body.linear_velocity = state.get("v", Vector3.ZERO)
	body.angular_velocity = state.get("w", Vector3.ZERO)
	body.sleeping = state.get("sleep", false)
	body.reset_physics_interpolation()


func apply_physics(state: Dictionary, snap: bool = false) -> void:
	if simulation_enabled:
		return
	walk_through = bool(state.get("walk_through", false))
	if kind == "leaf_blower":
		gusts_left = clampi(int(state.get("gusts_left", gusts_left)), 0, BLOWER_CAPACITY)
	if not local_grip:
		snap = snap or (carry_blocked and not bool(state.get("carry_blocked", false)))
		carry_blocked = bool(state.get("carry_blocked", false))
	_target = state
	_replica_settled = false
	if snap:
		_write_state(self, state)
		for id in _bodies:
			_write_state(_bodies[id], state.get("joints", {}).get(id, {"t": global_transform}))


func clear_wind() -> void:
	if wind_owner == 0:
		return
	for body: RigidBody3D in [self] + _bodies.values():
		body.max_contacts_reported = 0
	wind_owner = 0
	_wind_left = 0
	_wind_motion.clear()
	_wind_hits.clear()


func blow_loose(owner_id: int, direction: Vector3, speed: float, source := "leaf_blower") -> void:
	if freeze or not simulation_enabled:
		return
	var gain := clampf(speed - linear_velocity.dot(direction), 0, speed)
	if gain < 0.5:
		return
	if wind_owner != owner_id:
		_wind_hits.clear()
	wind_owner = owner_id
	_impact_source = source
	_wind_left = 1.5
	for body: RigidBody3D in [self] + _bodies.values():
		body.max_contacts_reported = 12
		body.sleeping = false
		_wind_motion[body] = body.linear_velocity + direction * gain
		body.apply_central_impulse(direction * gain * body.mass)


func _wind_contacts(delta: float) -> void:
	_wind_left -= delta
	if _wind_left <= 0 or sleeping or freeze:
		clear_wind()
		return
	for body: RigidBody3D in [self] + _bodies.values():
		var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
		if not state:
			continue
		var motion: Vector3 = _wind_motion[body]
		_wind_motion[body] = body.linear_velocity
		for i in state.get_contact_count():
			var collider := state.get_contact_collider_object(i) as Node
			if not collider or not collider.has_meta("actor"):
				continue
			var id := int(collider.get_meta("actor_id"))
			var speed := -motion.dot(state.get_contact_local_normal(i))
			if id == wind_owner or _wind_hits.has(id) or speed < 3.0:
				continue
			_wind_hits[id] = true
			wind_hit.emit(collider.get_meta("actor"), wind_owner, speed, motion, state.get_contact_local_position(i), _impact_source)


func _physics_process(delta: float) -> void:
	if wind_owner != 0:
		_wind_contacts(delta)
	# Jolt may leave a sleeper suspended when a static support is deleted.
	# Stagger compound contact probes; never wake an entire resting map at once.
	if simulation_enabled and sleeping and not freeze and (Engine.get_physics_frames() + get_instance_id()) % 30 == 0:
		var query := PhysicsShapeQueryParameters3D.new()
		var excluded: Array[RID] = [get_rid()]
		for body: RigidBody3D in _bodies.values():
			excluded.append(body.get_rid())
		query.exclude = excluded
		query.collision_mask = collision_mask
		query.margin = 0.015
		var supported := false
		for body: RigidBody3D in [self] + _bodies.values():
			for shape: Node in body.get_children():
				if not shape is CollisionShape3D or shape.disabled:
					continue
				query.shape = shape.shape
				query.transform = shape.global_transform
				query.transform.origin += Vector3.DOWN * 0.04
				if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
					supported = true
					break
			if supported:
				break
		if not supported:
			sleeping = false
			for body: RigidBody3D in _bodies.values():
				body.sleeping = false
	if simulation_enabled or _target.is_empty() or local_grip or _replica_settled:
		return
	var weight := 1.0 - exp(-18.0 * delta)
	_replica_settled = global_transform.is_equal_approx(_target.t)
	var pose := global_transform.interpolate_with(_target.get("t", global_transform), weight)
	if holder_id != 0:
		var bounds := _carry_bounds()
		var center := Transform3D(pose.basis, pose * bounds.get_center())
		if clear_visual_travel(get_world_3d().direct_space_state, _carry_shape, center, Vector3.ZERO, collision_rids()) < 0.0:
			return
	global_transform = pose
	linear_velocity = _target.get("v", Vector3.ZERO)
	angular_velocity = _target.get("w", Vector3.ZERO)
	sleeping = _target.get("sleep", false)
	for id in _bodies:
		var body: RigidBody3D = _bodies[id]
		var state: Dictionary = _target.get("joints", {}).get(id, {})
		_replica_settled = _replica_settled and body.global_transform.is_equal_approx(state.get("t", global_transform))
		body.global_transform = body.global_transform.interpolate_with(state.get("t", global_transform), weight)
		body.linear_velocity = state.get("v", Vector3.ZERO)
		body.angular_velocity = state.get("w", Vector3.ZERO)
		body.sleeping = state.get("sleep", false)


func component_world_transform(id: String) -> Transform3D:
	# Assembly-local geometry (make_component_model(..., false)) uses this pose.
	var body: RigidBody3D = _bodies.get(id, self)
	return body.global_transform


func component_velocity(id: String) -> Vector3:
	if id not in remaining_parts:
		return Vector3.ZERO
	var body: RigidBody3D = _bodies.get(id, self)
	var center := Catalog.physics_center(kind, PackedStringArray([id]))
	var offset := body.global_basis * (center - body.center_of_mass)
	return body.linear_velocity + body.angular_velocity.cross(offset)


func break_candidate(impact_strength: float) -> String:
	if not available or impact_strength < maxf(18.0, mass * 1.5):
		return ""
	for id in remaining_parts:
		if kind == "bookcase" and id == "frame" and remaining_parts.size() > 1:
			continue # Knock a book loose before destroying its supporting frame.
		if impact_strength >= maxf(18.0, float(Catalog.component(kind, id).mass) * 8.0):
			return id
	return ""


func interaction_point() -> Vector3:
	return global_transform * Catalog.assembly_bounds(kind, remaining_parts).get_center()


func nearest_point_to(world_position: Vector3) -> Vector3:
	var nearest := global_position
	var distance := INF
	for id in remaining_parts:
		var pose := component_world_transform(id)
		var bounds: AABB = Catalog.component(kind, id).bounds
		var point := pose * (pose.affine_inverse() * world_position).clamp(bounds.position, bounds.end)
		if point.distance_squared_to(world_position) < distance:
			nearest = point
			distance = point.distance_squared_to(world_position)
	return nearest


var _hover_part := ""

func set_highlight(active: bool, part := "") -> void:
	if _highlighted == active and _hover_part == part:
		return
	_hover_part = part
	_highlighted = active and available and not remaining_parts.is_empty()
	_apply_highlight()


func set_component_highlight(id: String, charging: bool) -> void:
	var component := id if id in remaining_parts else ""
	if _highlighted_component == component and _component_charging == charging:
		return
	_highlighted_component = component
	_component_charging = charging
	_apply_highlight()


func _apply_highlight() -> void:
	if not is_instance_valid(_component_material):
		return
	_component_material.albedo_color.a = 0.6 if _component_charging else 0.32
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var selected := _hover_part.is_empty() or str(mesh.get_parent().get_meta("component_id", "")) == _hover_part
		mesh.material_overlay = _selection_material if selected and _highlighted and holder_id == 0 and available else null
		if holder_id == 0 or not available or _highlighted_component.is_empty():
			continue
		var component_root := mesh.get_parent()
		while component_root != null and component_root != self:
			if component_root.has_meta("component_id"):
				if str(component_root.get_meta("component_id")) == _highlighted_component:
					mesh.material_overlay = _component_material
				break
			component_root = component_root.get_parent()
