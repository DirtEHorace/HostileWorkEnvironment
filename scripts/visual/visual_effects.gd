class_name VisualEffects
extends Node3D

const MATERIAL_COLORS := {
	"metal": Color("b9c5ca"),
	"wood": Color("a87845"),
	"soft": Color("315e63"),
	"ceramic": Color("e7e2d2"),
	"glass": Color("72c8d4"),
	"plant": Color("3d8149"),
	"flesh": Color("6e1019"),
	"plastic": Color("efa51f"),
}


func spawn_impact(material: String, at: Vector3, strength: float) -> void:
	var color: Color = MATERIAL_COLORS.get(material, Color("b5b19f"))
	_spawn_burst(at, color, 5 + ceili(strength * 7.0), 0.7 + strength * 2.2, Vector3(0, -5.5, 0), 0.055)
	_spawn_flash(at, color.lightened(0.35), 0.12 + strength * 0.16)


func spawn_launch(material: String, at: Vector3, direction: Vector3, strength: float) -> void:
	var color: Color = MATERIAL_COLORS.get(material, Color("efa51f"))
	_spawn_burst(at - direction.normalized() * 0.12, color, 4 + ceili(strength * 4.0), 0.5 + strength * 1.1, -direction.normalized() * 1.5, 0.04)


func _spawn_burst(at: Vector3, color: Color, amount: int, speed: float, gravity: Vector3, size: float) -> void:
	var particles := GPUParticles3D.new()
	particles.name = "BlockBurst"
	particles.amount = amount
	particles.lifetime = 0.46
	particles.one_shot = true
	particles.explosiveness = 1.0
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = speed * 0.55
	process.initial_velocity_max = speed
	process.gravity = gravity
	process.color = color
	process.angular_velocity_min = -280.0
	process.angular_velocity_max = 280.0
	particles.process_material = process
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * size
	mesh.material = BlockVisuals.material(color, 0.72)
	particles.draw_pass_1 = mesh
	add_child(particles)
	particles.global_position = at
	particles.emitting = true
	particles.finished.connect(particles.queue_free)


func _spawn_flash(at: Vector3, color: Color, size: float) -> void:
	var flash := MeshInstance3D.new()
	flash.name = "ImpactFlash"
	flash.mesh = BlockVisuals.box_mesh(Vector3.ONE * size, size * 0.14)
	flash.material_override = BlockVisuals.material(color, 0.3, 0.0, color, 3.2)
	add_child(flash)
	flash.global_position = at
	flash.rotation = Vector3(randf() * PI, randf() * PI, randf() * PI)
	flash.scale = Vector3(0.2, 1.0, 1.0)
	var tween := flash.create_tween()
	tween.set_parallel(true)
	tween.tween_property(flash, "scale", Vector3(0.02, 1.8, 1.8), 0.1)
	tween.tween_property(flash, "transparency", 1.0, 0.12)
	tween.chain().tween_callback(flash.queue_free)
