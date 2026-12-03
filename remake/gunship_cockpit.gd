extends Node3D
## Local-only interior. Origin is the seated eye; forward is -Z.

const PANEL := Color("#353c40")
const RUBBER := Color("#191f21")
const SWITCH := Color("#707978")
const GREEN := Color("#8dfa96")
const FABRIC := Color("#54604b")
const GLOVE := Color("#403f37")
var cyclic := Node3D.new()
var lever := Node3D.new()
var readout: Label3D
var horizon: MeshInstance3D
var right_arm: MeshInstance3D
var left_arm: MeshInstance3D
var finishes := {}


func solid(parent: Node3D, mesh: PrimitiveMesh, at: Vector3, color: Color) -> MeshInstance3D:
	if not finishes.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.82
		if color == GREEN:
			mat.emission_enabled = true
			mat.emission = GREEN
		finishes[color] = mat
	mesh.material = finishes[color]
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = at
	parent.add_child(part)
	return part


func box(at: Vector3, size: Vector3, color: Color, parent: Node3D = self) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return solid(parent, mesh, at, color)


func round_part(a: Vector3, b: Vector3, radius: float, color: Color, parent: Node3D = self) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(radius * 2, a.distance_to(b) + radius)
	mesh.radial_segments = 12
	mesh.rings = 4
	var part := solid(parent, mesh, (a+b)*0.5, color)
	part.basis = Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	return part


func lettering(at: Vector3, text: String, scale_px: float) -> Label3D:
	var label := Label3D.new()
	label.position = at
	label.text = text
	label.font_size = 32
	label.pixel_size = scale_px
	label.modulate = GREEN
	label.outline_size = 0
	add_child(label)
	return label


func _ready() -> void:
	box(Vector3(0,-0.99,-0.21),Vector3(1.38,0.08,1.75),RUBBER)
	box(Vector3(0,-0.43,-0.87), Vector3(1.22,0.56,0.2), PANEL)
	round_part(Vector3(-0.45,-0.14,-0.8),Vector3(0.45,-0.14,-0.8),0.029,RUBBER)
	for s: float in [-1,1]:
		round_part(Vector3(0.45*s,-0.14,-0.8),Vector3(0.61*s,-0.27,-0.78),0.027,RUBBER)
		round_part(Vector3(0.62*s,-0.31,-0.86), Vector3(0.51*s,0.62,-0.5),0.023,PANEL)
		round_part(Vector3(0.51*s,0.62,-0.5),Vector3(0.5*s,0.52,0.3),0.03,RUBBER)
		box(Vector3(0.55*s,-0.61,-0.26),Vector3(0.17,0.18,0.9),PANEL)
		box(Vector3(0.67*s,-0.67,-0.21),Vector3(0.08,0.59,1.38),RUBBER)
		for row in 7:
			for col in 3:
				box(Vector3((0.50+0.04*col)*s,-0.51,-0.53+row*0.076),Vector3(0.023,0.019,0.039), SWITCH if col == 0 else RUBBER)
		var x := 0.18*s
		box(Vector3(x,-0.40,-0.751),Vector3(0.34,0.32,0.046),RUBBER)
		box(Vector3(x,-0.40,-0.724),Vector3(0.261,0.237,0.012),Color("#182724") if s < 0 else Color("#414c47"))
		for i in 6:
			for edge: float in [-1,1]:
				box(Vector3(x-0.105+i*0.042,-0.40+edge*0.139,-0.719),Vector3(0.025,0.014,0.012),SWITCH)
				box(Vector3(x+edge*0.152,-0.493+i*0.037,-0.719),Vector3(0.014,0.019,0.012),SWITCH)
		# Knees, trousers and boots sit below the instrument shelf.
		round_part(Vector3(s*0.22,-0.79,0.13),Vector3(s*0.26,-0.59,-0.39),0.112,FABRIC)
		round_part(Vector3(s*0.26,-0.60,-0.39),Vector3(s*0.22,-0.83,-0.62),0.078,FABRIC)
		round_part(Vector3(s*0.22,-0.83,-0.60),Vector3(s*0.22,-0.80,-0.76),0.078,RUBBER)
	for radius: float in [0.051,0.098]:
		var ring := TorusMesh.new()
		ring.inner_radius = radius - 0.0015
		ring.outer_radius = radius + 0.0015
		solid(self,ring,Vector3(-0.18,-0.4,-0.715),GREEN).rotation.x = PI/2
	lettering(Vector3(-0.18,-0.40,-0.71),"⌃",0.00062)
	lettering(Vector3(0.18,-0.39,-0.71),"      10\n─ ─ ┼ ─ ─\n    -10",0.00050)
	lettering(Vector3(0.18,-0.304,-0.71),"ATT      HDG      NAV",0.00032)
	lettering(Vector3(-0.18,-0.50,-0.71),"NORM       RANGE  1",0.00032)
	horizon = box(Vector3(0.18,-0.4,-0.714),Vector3(0.17,0.0018,0.001),GREEN)
	for side: float in [-1,1]:
		var x := side*0.47
		var dial := CylinderMesh.new()
		dial.top_radius = 0.053
		dial.bottom_radius = 0.058
		dial.height = 0.022
		solid(self,dial,Vector3(x,-0.47,-0.756),RUBBER).rotation.x = PI/2
		for i in 9:
			var angle := float(i)*0.57-2.3
			box(Vector3(x+sin(angle)*0.041,-0.47+cos(angle)*0.041,-0.738),Vector3(0.002,0.011,0.004),SWITCH).rotation.z = -angle
		box(Vector3(x+0.009,-0.46,-0.731),Vector3(0.004,0.037,0.004),GREEN).rotation.z = -0.73
		for i in 4:
			box(Vector3(x+(i-1.5)*0.026,-0.575,-0.75),Vector3(0.016,0.025,0.024),SWITCH)
	# Helmet symbology floats above the coaming without hiding the outside scene.
	lettering(Vector3(0,-0.077,-1.08),"─  +  ─",0.00054)
	for i in 5:
		box(Vector3((i-2)*0.034,-0.035,-1.08),Vector3(0.0015,0.008,0.001),GREEN)
	box(Vector3(0,-0.20,-0.745),Vector3(0.39,0.075,0.04),RUBBER)
	readout = lettering(Vector3(0,-0.20,-0.718),"",0.00063)
	lettering(Vector3(-0.475,-0.35,-0.76),"MASTER\n CAUTION",0.00040)
	lettering(Vector3(0.47,-0.37,-0.76),"ROTOR\n  SYS",0.00042)
	cyclic.position = Vector3(0,-0.82,-0.36)
	lever.position = Vector3(-0.44,-0.72,-0.1)
	add_child(cyclic)
	add_child(lever)
	round_part(Vector3.ZERO,Vector3(0,0.37,-0.03),0.022,RUBBER,cyclic)
	round_part(Vector3(0,0.32,-0.03),Vector3(0,0.41,-0.03),0.041,GLOVE,cyclic)
	box(Vector3(0,0.422,-0.025),Vector3(0.017,0.012,0.015),Color("#aa4238"),cyclic)
	round_part(Vector3.ZERO,Vector3(0,0.16,-0.23),0.021,RUBBER,lever)
	round_part(Vector3(0,0.14,-0.20),Vector3(0,0.17,-0.25),0.037,GLOVE,lever)
	right_arm = round_part(Vector3.ZERO, Vector3.UP*0.49,0.064,FABRIC)
	left_arm = round_part(Vector3.ZERO, Vector3.UP*0.42,0.061,FABRIC)


func sleeve(part: MeshInstance3D, elbow: Vector3, hand: Vector3) -> void:
	part.position = (elbow + hand)*0.5
	part.basis = Basis(Quaternion(Vector3.UP, elbow.direction_to(hand)))
	part.scale.y = elbow.distance_to(hand) / (part.mesh.height - part.mesh.radius)


func update_panel(tilt: Vector2, collective: float, speed: float, height: float) -> void:
	horizon.rotation.z = -tilt.y
	horizon.position.y = -0.40 - tilt.x * 0.10
	cyclic.rotation = Vector3(tilt.x*0.52,0,tilt.y*0.52)
	lever.rotation.x = collective*0.28
	sleeve(right_arm, Vector3(0.39,-0.54,-0.03),cyclic.transform * Vector3(0,0.36,-0.03))
	sleeve(left_arm, Vector3(-0.34,-0.64,0.08),lever.transform * Vector3(0,0.15,-0.21))
	readout.text = "SPD %02d    ALT %02d" % [roundi(speed),roundi(height)]
