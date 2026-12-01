class_name Arena
extends Node3D
## Builds the whole cavern from code with a shared seed, so every peer
## generates an identical level and nothing needs replicating.

const LAVA_SHADER := preload("res://shaders/lava.gdshader")
const FIELD_SHADER := preload("res://shaders/field.gdshader")

var spawn_points: Array[Vector3] = []
var _field_mat: ShaderMaterial
var _flash := 0.0

func build(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_build_environment()
	_build_lava()
	_build_platforms(rng)
	_build_cavern(rng)
	_build_field()

func flash() -> void:
	_flash = 1.0

func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta * 3.0, 0.0)
		_field_mat.set_shader_parameter("flash", _flash)

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.02, 0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.30, 0.27, 0.55)
	env.ambient_light_energy = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.10, 0.06, 0.26)
	env.fog_density = 0.006
	env.glow_enabled = true
	env.glow_intensity = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# Key light shines UP from the magma: under-lights every flyer, so the
	# brighter the belly, the higher they are above you.
	var magma := DirectionalLight3D.new()
	magma.rotation_degrees = Vector3(90, 0, 0)
	magma.light_color = Color(1.0, 0.5, 0.15)
	magma.light_energy = 1.3
	add_child(magma)
	var sky := DirectionalLight3D.new()
	sky.rotation_degrees = Vector3(-60, 30, 0)
	sky.light_color = Color(0.5, 0.55, 1.0)
	sky.light_energy = 0.55
	add_child(sky)

func _build_lava() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (Tuning.ARENA_RADIUS * 2.0 + 16.0)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = LAVA_SHADER
	mi.material_override = mat
	add_child(mi)

func _build_platforms(rng: RandomNumberGenerator) -> void:
	# [top-centre, radius x, radius z]
	var defs := [[Vector3(0, 14, 0), 8.5, 8.5]]
	for i in 4:
		var a := i * TAU / 4.0
		defs.append([Vector3(roundf(cos(a) * 23.0), 6, roundf(sin(a) * 23.0)), 6.5, 5.5])
		var b := a + TAU / 8.0
		defs.append([Vector3(roundf(cos(b) * 28.0), 18, roundf(sin(b) * 28.0)), 6.0, 5.0])
	for i in 3:
		var a := i * TAU / 3.0 + 0.5
		defs.append([Vector3(roundf(cos(a) * 15.0), 27, roundf(sin(a) * 15.0)), 4.5, 4.5])

	var basalt := Color(0.16, 0.15, 0.2)
	var rock := []
	var glow := []
	for def in defs:
		var c: Vector3 = def[0]
		var rx: float = def[1]
		var rz: float = def[2]
		for i in range(-int(rx) - 1, int(rx) + 2):
			for j in range(-int(rz) - 1, int(rz) + 2):
				var d := sqrt(pow(i / rx, 2.0) + pow(j / rz, 2.0)) + rng.randf_range(-0.08, 0.08)
				if d >= 1.0:
					continue
				var depth := 1.0 + floorf((1.0 - d) * 3.0 + rng.randf() * 1.5)
				rock.append([c.x + i - 0.5, c.y - depth, c.z + j - 0.5, 1, depth - 0.25, 1, VoxelLib.jitter(basalt, 0.25, rng)])
				rock.append([c.x + i - 0.5, c.y - 0.25, c.z + j - 0.5, 1, 0.25, 1, VoxelLib.jitter(basalt.lightened(0.18), 0.12, rng)])
				glow.append([c.x + i - 0.4, c.y - depth - 0.12, c.z + j - 0.4, 0.8, 0.12, 0.8,
						VoxelLib.jitter(Color(1.0, 0.45, 0.08), 0.3, rng)])
		spawn_points.append(c + Vector3.UP * 0.5)
		if rx > 6.0:
			spawn_points.append(c + Vector3(rx * 0.5, 0.5, 0))
			spawn_points.append(c + Vector3(-rx * 0.5, 0.5, 0))

	var mesh := VoxelLib.build(rock)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = VoxelLib.lit_material()
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	body.add_child(mi)
	add_child(body)
	var gi := MeshInstance3D.new()
	gi.mesh = VoxelLib.build(glow)
	gi.material_override = VoxelLib.glow_material()
	add_child(gi)

func _build_cavern(rng: RandomNumberGenerator) -> void:
	var obsidian := Color(0.13, 0.11, 0.19)
	var rock := []
	var veins := []
	var r0 := Tuning.ARENA_RADIUS + 3.5
	var block := 3.2
	var levels := int((Tuning.ARENA_CEILING + 10.0) / block)
	for k in range(-1, levels):
		var count := int(TAU * r0 / block)
		for i in count:
			var a := i * TAU / count
			var r := r0 + rng.randf_range(0.0, 2.5)
			var p := Vector3(cos(a) * r, k * block, sin(a) * r)
			if rng.randf() < 0.035:
				veins.append([p.x - block / 2, p.y, p.z - block / 2, block, block, block, Color(1.0, 0.4, 0.06)])
			else:
				rock.append([p.x - block / 2, p.y, p.z - block / 2, block, block + 0.1, block, VoxelLib.jitter(obsidian, 0.35, rng)])
	# Stepped dome roof.
	var n := int(r0 / block) + 2
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var d := Vector2(i, j).length() * block
			if d > r0 + 2.0:
				continue
			var y := Tuning.ARENA_CEILING + 5.0 + (1.0 - pow(d / r0, 2.0)) * 10.0 + rng.randf_range(-1.0, 1.0)
			rock.append([i * block - block / 2, y, j * block - block / 2, block, block, block, VoxelLib.jitter(obsidian, 0.35, rng)])
	var mi := MeshInstance3D.new()
	mi.mesh = VoxelLib.build(rock)
	mi.material_override = VoxelLib.lit_material()
	add_child(mi)
	var vi := MeshInstance3D.new()
	vi.mesh = VoxelLib.build(veins)
	vi.material_override = VoxelLib.glow_material()
	add_child(vi)

func _build_field() -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = Tuning.ARENA_RADIUS
	cyl.bottom_radius = Tuning.ARENA_RADIUS
	cyl.height = Tuning.ARENA_CEILING + 6.0
	cyl.radial_segments = 64
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	mi.position.y = cyl.height / 2.0 - 1.0
	_field_mat = ShaderMaterial.new()
	_field_mat.shader = FIELD_SHADER
	_field_mat.set_shader_parameter("radius", Tuning.ARENA_RADIUS)
	mi.material_override = _field_mat
	add_child(mi)
