extends SceneTree

const Catalog = preload("res://remake/weapon_catalog.gd")
const Projectile = preload("res://remake/rumble_projectile.gd")
static var KINDS := Catalog.kinds()

var failures := 0
var world: Node3D
var contacts: Array = []


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error("Component projectile: " + message)


func make_shot(kind: String, id: String) -> RumbleProjectile:
	var shot := Projectile.new()
	shot.kind = kind
	shot.component_id = id
	shot.heavy = bool(Catalog.component(kind, id)["heavy"])
	world.add_child(shot)
	shot.set_process(false)
	shot.contacted.connect(func(_shot, collider, _at, _normal): contacts.append(collider))
	return shot


func check_meshes(node: Node3D, local: Transform3D, envelope: AABB) -> void:
	var transform := local * node.transform
	if node is MeshInstance3D:
		var bounds: AABB = node.get_aabb()
		for index in 8:
			check(envelope.has_point(transform * bounds.get_endpoint(index)),
				"model mesh fits centered sweep: " + str(node.name))
	for child in node.get_children():
		if child is Node3D:
			check_meshes(child, transform, envelope)


func _run() -> void:
	world = Node3D.new()
	root.add_child(world)
	for kind in KINDS:
		var ids: Array = Catalog.component_ids(kind)
		var fallback := Projectile.new()
		fallback.kind = kind
		fallback.component_id = "invalid-component"
		world.add_child(fallback)
		check(fallback.component_id == ids[0], "invalid id defaults to first component")
		fallback.free()
		for id in ids:
			var shot := make_shot(kind, id)
			var descriptor: Dictionary = Catalog.component(kind, id)
			var bounds: AABB = descriptor["bounds"]
			var size := (bounds.size * float(descriptor["throw_scale"])).max(Vector3.ONE * 0.04)
			check(shot._shape.size.is_equal_approx(size), "descriptor box dimensions")
			check(is_equal_approx(shot.radius, size.length() * 0.5), "conservative radius")
			check_meshes(shot._model, Transform3D.IDENTITY, AABB(-size * 0.5, size).grow(0.0001))
			var expected := Catalog.make_component_model(kind, id, true)
			check(shot._model.transform.is_equal_approx(expected.transform), "projectile root never scales authored geometry a second time")
			for index in expected.get_child_count():
				check(shot._model.get_child(index).transform.is_equal_approx(expected.get_child(index).transform), "exact component visual transform " + kind + "/" + id)
			expected.free()
			shot.charged = 2.0
			check(shot.charged == 1.0 and shot.heavy == bool(descriptor["heavy"]), "charge independent of weight")
			shot.charged = -1.0
			check(shot.charged == 0.0, "charge clamped")
			shot.free()

	# Thin walls and actor capsules must both stop high-speed oriented boxes.
	for actor in [false, true]:
		var body: PhysicsBody3D = CharacterBody3D.new() if actor else StaticBody3D.new()
		body.collision_layer = 2 if actor else 1
		var collision := CollisionShape3D.new()
		if actor:
			var capsule := CapsuleShape3D.new()
			capsule.radius = 0.4
			capsule.height = 2.0
			collision.shape = capsule
		else:
			var box := BoxShape3D.new()
			box.size = Vector3(8, 8, 0.04)
			collision.shape = box
		body.add_child(collision)
		world.add_child(body)
		await physics_frame
		await physics_frame
		for kind in KINDS:
			for id in Catalog.component_ids(kind):
				for yaw in [0.0, PI * 0.5, 0.37]:
					var shot := make_shot(kind, id)
					shot.position = Vector3(0, 0, 5)
					shot.rotation.y = yaw
					shot.velocity = Vector3(0, 0, -100)
					contacts.clear()
					shot.simulate(0.1)
					check(contacts.size() == 1 and contacts[0] == body, "wall/actor sweep " + kind + "/" + id)
					check(shot.position.z > 0.0 and not shot.simulation_enabled, "sweep stops before target")
					shot.free()
		# Existing overlaps and synchronous reflection remain explicit-simulation safe.
		var reflected := make_shot("chair", Catalog.component_ids("chair")[0])
		reflected.contacted.connect(func(shot, _body, _at, _normal):
			shot.position = Vector3(0, 0, 5)
			shot.velocity = Vector3(0, 0, 10)
			shot.owner_body = body
			shot.simulation_enabled = true)
		reflected.simulate(0.01)
		check(reflected.simulation_enabled and reflected.position.z == 5.0, "overlap callback can rearm/reposition")
		reflected.simulate(0.01)
		check(reflected.position.z > 5.0, "reflected projectile continues")
		reflected.free()
		body.free()
		await physics_frame

	for id in Catalog.component_ids("extinguisher"):
		for charge in [0.79, 0.8]:
			var shot := make_shot("extinguisher", id)
			shot.charged = charge
			shot.velocity = Vector3(10, 0, 0)
			shot.simulate(0.1)
			var rocket: bool = Catalog.component("extinguisher", id)["special"] == "rocket" and charge >= 0.8
			check((shot.velocity.y == 0.0 and shot.velocity.x > 10.0) if rocket else shot.velocity.y < 0.0,
				"rocket requires special and threshold: " + id)
			shot.free()
	world.free()
	print("COMPONENT PROJECTILE: %d failures" % failures)
	quit(0 if failures == 0 else 1)
