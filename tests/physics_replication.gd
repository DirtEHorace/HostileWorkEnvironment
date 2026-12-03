extends SceneTree
## godot --headless --path . --script tests/physics_replication.gd

const Actor = preload("res://remake/rumble_actor.gd")
const Pickup = preload("res://remake/rumble_pickup.gd")
const Shot = preload("res://remake/rumble_projectile.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var server := Actor.new()
	server.simulation_enabled = true
	world.add_child(server)
	server.reset_at(Vector3(2, 5, -3))
	var client := Actor.new()
	client.simulation_enabled = false
	client.is_local = true
	world.add_child(client)
	var rig: Array = bytes_to_var(var_to_bytes(server.capture_physics()))
	check(rig.size() == 11, "eleven authoritative rig bodies")
	for i in rig.size():
		rig[i][0] = Transform3D(Basis.from_euler(Vector3(i * 0.07, i * -0.11, i * 0.03)), Vector3(i * 0.3, 5 + i * 0.1, -3))
		rig[i][1] = Vector3(i, -i, i * 0.5)
		rig[i][2] = Vector3(i * 0.2, 0, -i * 0.3)
		rig[i][3] = i % 2 == 0
	var decoded := Actor.ActiveRagdoll.unpack_pose(Actor.ActiveRagdoll.pack_pose(rig))
	for i in rig.size():
		check(decoded[i][0].origin == rig[i][0].origin and decoded[i][0].basis.get_rotation_quaternion().angle_to(rig[i][0].basis.get_rotation_quaternion()) < 0.002, "wire limb pose precision")
		check(decoded[i][1].distance_to(rig[i][1]) < 0.005 and decoded[i][2].distance_to(rig[i][2]) < 0.005 and decoded[i][3] == rig[i][3], "wire limb motion precision")
	var movement := {"input_tick": 0, "grounded": true, "staggered": false}
	client.apply_physics(rig, true, 0.0, movement)
	check_rig(client.capture_physics(), rig)
	# Delay the first server acknowledgement until after the local start and stop.
	var origin := client.camera.global_position
	var tick_delta := 1.0 / 60
	for i in range(1, 7):
		client.simulate(tick_delta, {"move": Vector2.RIGHT, "input_tick": i})
		client._process(1.0 / 60)
		if i == 1:
			check(client.camera.global_position.x > origin.x + 0.001, "walk responds before next snapshot")
	var release_x := client.camera.global_position.x
	for i in range(7, 10):
		client.simulate(tick_delta, {"input_tick": i})
		client._process(tick_delta)
	var stopped_x := client.camera.global_position.x
	check(stopped_x - release_x < 0.06, "view brakes before the server acknowledges release")
	client.simulate(tick_delta, {"input_tick": 10})
	client._process(tick_delta)
	check(absf(client.camera.global_position.x - stopped_x) < 0.001, "view holds still while release is in flight")
	var acknowledged := rig.duplicate(true)
	var grounded_speed := 0.0
	var travelled := 0.0
	for i in 3:
		grounded_speed = minf(grounded_speed + Actor.ActiveRagdoll.GROUND_ACCEL * tick_delta, Actor.WALK_SPEED)
		travelled += grounded_speed * tick_delta
	for limb: Array in acknowledged:
		limb[0].origin.x += travelled
		limb[1] = Vector3.RIGHT * grounded_speed
	movement.input_tick = 3
	client.apply_physics(acknowledged, false, 0.05, movement)
	client._process(tick_delta)
	check(absf(client.camera.global_position.x - stopped_x) < 0.01, "late moving snapshot replays the release instead of restarting motion")
	var peak_lead := 0.0
	for i in range(11, 45):
		client.simulate(tick_delta, {"move": Vector2.RIGHT, "input_tick": i})
		client._process(tick_delta)
		peak_lead = maxf(peak_lead, client.camera.global_position.distance_to(origin))
	check(peak_lead < 1.2, "prediction stays bounded during packet loss")
	check(client._view_lead.length() < 0.01, "stale prediction settles back to the replicated body")
	movement.input_tick = 44
	client.apply_physics(rig, true, 0.1, movement)
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 3, 3)
	collider.shape = box
	wall.add_child(collider)
	world.add_child(wall)
	wall.position = client.position + Vector3(0.55, 1, 0)
	await physics_frame
	await physics_frame
	for i in range(45, 57):
		client.simulate(tick_delta, {"move": Vector2.ONE, "input_tick": i})
		client._process(tick_delta)
	# This synthetic rig puts its head 0.6 m right of the pelvis, inside
	# the new wall. Blocking lead alone still renders from inside the wall.
	check(client._view_position.x < wall.position.x - box.size.x / 2.0 - 0.33 and client.camera.global_position.x + client._eye_shape.radius < wall.position.x - 0.099, "wall blocks both camera prediction and the penetrating head")
	check(client.camera.global_position.z > origin.z + 0.2, "predicted glancing movement continues along the wall")
	wall.free()
	client.simulate(0.1, {"move": Vector2.ONE, "jump": true, "yaw": 1.2, "pitch": 0.4})
	check_rig(client.capture_physics(), rig)
	check(is_equal_approx(client.aim_yaw, 1.2) and is_equal_approx(client.aim_pitch, 0.4), "local aim responds without predicted movement")
	check_frozen(client)
	# Constant-speed travel with alternating early/late delivery and one lost packet.
	var samples := server.capture_physics()
	var last_x := 0.0
	for tick in 120:
		var packet_tick := tick - 2 if tick % 6 == 2 else tick
		if (tick % 6 == 2 or tick % 6 == 3 or tick == 0) and tick not in [2, 50]:
			for limb: Array in samples:
				limb[0].origin.x = packet_tick * 0.1
				limb[1] = Vector3.RIGHT * 6
			client.apply_physics(samples, tick == 0, packet_tick / 60.0)
		client._process(1.0 / 60.0)
		if tick > 12:
			var step := client.position.x - last_x
			check(step > 0.085 and step < 0.115, "even movement between irregular packets at tick %d" % tick)
		last_x = client.position.x
	client.apply_physics(rig, true)
	for kind in ["cabinet", "fridge", "copier", "toilet"]:
		var source := Pickup.new()
		source.kind = kind
		source.simulation_enabled = true
		world.add_child(source)
		var replica := Pickup.new()
		replica.kind = kind
		replica.simulation_enabled = false
		world.add_child(replica)
		var state: Dictionary = source.capture_physics()
		state.t = Transform3D(Basis.from_euler(Vector3(0.2, 0.6, -0.3)), Vector3(4, 8, 2))
		state.v = Vector3(1, 2, 3)
		state.w = Vector3(0.4, -0.5, 0.6)
		check(not state.joints.is_empty(), kind + " articulated state present")
		for id in state.joints:
			state.joints[id] = {"t": state.t * Transform3D(Basis(Vector3.RIGHT, 0.35), Vector3(0, 0.2, 0)), "v": Vector3(2, 1, 0), "w": Vector3(0.5, 0, 0), "sleep": false}
		# Place the authority in a non-resting pose, then test its actual capture.
		source.global_transform = state.t
		source.linear_velocity = state.v
		source.angular_velocity = state.w
		for id in state.joints:
			var body: RigidBody3D = source._bodies[id]
			body.global_transform = state.joints[id].t
			body.linear_velocity = state.joints[id].v
			body.angular_velocity = state.joints[id].w
		state = bytes_to_var(var_to_bytes(source.capture_physics()))
		replica.holder_id = 2
		replica.apply_physics(state, true)
		check_body(replica.capture_physics(), state, kind)
		for id in state.joints:
			check_body(replica.capture_physics().joints[id], state.joints[id], kind + "/" + id)
		check(replica.visible and replica.available, "held assembly remains visible")
		check_frozen(replica)
		replica.set_available(false)
		check(not replica.visible, "removed assembly hidden")
	var source_shot := Shot.new()
	source_shot.kind = "chair"
	source_shot.component_id = "seat"
	source_shot.simulation_enabled = true
	world.add_child(source_shot)
	var replica_shot := Shot.new()
	replica_shot.kind = source_shot.kind
	replica_shot.component_id = source_shot.component_id
	replica_shot.simulation_enabled = false
	world.add_child(replica_shot)
	source_shot.global_transform = Transform3D(Basis.from_euler(Vector3(0.7, -1.1, 0.3)), Vector3(5, 9, -2))
	source_shot.linear_velocity = Vector3(3, -2, 1)
	source_shot.angular_velocity = Vector3(1, 4, -2)
	source_shot.armed = false
	var shot_state: Dictionary = bytes_to_var(var_to_bytes(source_shot.capture_physics()))
	replica_shot.apply_physics(shot_state, true)
	check_body(replica_shot.capture_physics(), shot_state, "projectile")
	check(not replica_shot.armed and replica_shot.freeze, "spent projectile frozen and disarmed on client")
	var before := replica_shot.global_transform
	replica_shot.simulate(0.25)
	replica_shot._process(0.25)
	check(replica_shot.global_transform.is_equal_approx(before), "client does not extrapolate projectile")
	# Frozen local limbs remain fixed across actual physics ticks with no new frame.
	await physics_frame
	await physics_frame
	var frozen_rig := client.capture_physics()
	for i in rig.size():
		check(frozen_rig[i][0].is_equal_approx(rig[i][0]), "frozen rig transform across physics ticks %d" % i)
	# The physics backend can reset frozen velocity/sleep caches between renders.
	client._process(0.016)
	check_rig(client.capture_physics(), rig)
	check_frozen(client)
	check_packet_budget(rig, shot_state)
	world.free()
	print("PHYSICS REPLICATION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func check_packet_budget(rig: Array, shot_state: Dictionary) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 2778896
	var state := {"frame": 42, "round": 1, "phase": "running", "time": 60.0, "actors": [], "shots": [], "supplies": [], "drops": [], "event": "", "counters": {}}
	for i in 8:
		state.actors.append({"id": i + 1, "name": "Employee %d" % i, "bot": true, "rig": rig.duplicate(true), "held": -1, "y": 0.0, "a": 0.0, "hp": 100.0, "s": 0, "d": 0, "w": "cabinet", "parts": PackedStringArray(["body", "door_0", "door_1"]), "protect": 0.0, "counter": 0.0, "ready": 0.0, "dead": 0.0, "charging": false, "charge": 0.0})
	for i in 373:
		var body := shot_state.duplicate(true)
		body.id = i
		body.t = Transform3D(Basis.from_euler(Vector3(random.randf(), random.randf(), random.randf())), Vector3(random.randf_range(-30, 30), random.randf_range(0, 10), random.randf_range(-30, 30)))
		body.v = Vector3(random.randf(), random.randf(), random.randf())
		body.w = Vector3(random.randf(), random.randf(), random.randf())
		body.merge({"kind": "cabinet", "parts": PackedStringArray(["body", "door_0", "door_1"]), "available": true, "holder": 0, "support": -1})
		if i < 277:
			body["joints"] = {"door_0": {"t": body.t, "v": body.v, "w": body.w, "sleep": false}, "door_1": {"t": body.t, "v": body.v, "w": body.w, "sleep": false}}
			state.supplies.append(body)
		else:
			body.merge({"owner": 1, "component": "door_0", "charge": false})
			state.shots.append(body)
	var encoded := var_to_bytes(state)
	var packet := encoded.compress(FileAccess.COMPRESSION_DEFLATE)
	var fragments := ceili(packet.size() / 960.0)
	check(encoded.size() <= 262144 and fragments <= 64, "synthetic populated frame fits packet budgets")
	var assembled := PackedByteArray()
	for i in fragments:
		assembled.append_array(packet.slice(i * 960, (i + 1) * 960))
	check(assembled.decompress_dynamic(262144, FileAccess.COMPRESSION_DEFLATE) == encoded, "fragmented frame lossless round trip")
	print("SYNTHETIC SNAPSHOT: 277 articulated props, 8 rigs, 96 debris: %d decoded / %d compressed bytes, %d fragments" % [encoded.size(), packet.size(), fragments])


func check_body(actual: Dictionary, expected: Dictionary, label: String) -> void:
	check(actual.t.is_equal_approx(expected.t), label + " full transform")
	check(actual.v.is_equal_approx(expected.v), label + " linear velocity")
	check(actual.w.is_equal_approx(expected.w), label + " angular velocity")
	check(actual.sleep == expected.sleep, label + " sleep state")


func check_rig(actual: Array, expected: Array) -> void:
	check(actual.size() == expected.size(), "rig body count")
	for i in mini(actual.size(), expected.size()):
		check(actual[i][0].is_equal_approx(expected[i][0]), "rig body %d transform" % i)
		check(actual[i][1].is_equal_approx(expected[i][1]), "rig body %d linear velocity" % i)
		check(actual[i][2].is_equal_approx(expected[i][2]), "rig body %d angular velocity" % i)
		check(actual[i][3] == expected[i][3], "rig body %d sleep" % i)


func check_frozen(node: Node) -> void:
	if node is RigidBody3D:
		check(node.freeze, "client body frozen: " + str(node.name))
	for child in node.get_children():
		check_frozen(child)


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)
