class_name Arena
extends Node3D
## Builds the whole cavern from code with a shared seed, so every peer
## generates an identical level and nothing needs replicating.

const LAVA_SHADER := preload("res://shaders/lava.gdshader")
const FIELD_SHADER := preload("res://shaders/field.gdshader")

var spawn_points: Array[Vector3] = []
var _field_mat: ShaderMaterial
var _flash := 0.0
var xmas := false
var _snow: CPUParticles3D

func build(seed_value: int, p_xmas: bool = false) -> void:
	xmas = p_xmas
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_build_environment()
	_build_lava()
	_build_platforms(rng)
	_build_cavern(rng)
	_build_field()
	if xmas:
		spawn_points.remove_at(0) # the tree stands on the centre spawn
		_build_tree(Vector3(0, Tuning.CENTRE_Y, 0))
		_build_snow()

func flash() -> void:
	_flash = 1.0

func _process(delta: float) -> void:
	if _snow != null:
		# The snow volume follows the camera: constant cost, endless blizzard.
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			_snow.global_position = cam.global_position + Vector3.UP * 12.0
	if _flash > 0.0:
		_flash = maxf(_flash - delta * 3.0, 0.0)
		_field_mat.set_shader_parameter("flash", _flash)

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.02, 0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.30, 0.27, 0.55)
	env.ambient_light_energy = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.10, 0.06, 0.26)
	env.fog_density = 0.004
	env.glow_enabled = not OS.has_feature("mobile") # glow is the costliest pass on phone GPUs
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
	sky.light_energy = 0.7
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
	# Six rings of ledges at staggered heights: something to land on (and
	# fight over) at every altitude, with clear lava gaps between them.
	var defs := [[Vector3(0, Tuning.CENTRE_Y, 0), Tuning.CENTRE_R, Tuning.CENTRE_R]]
	var rings := [[6, 27.0, 7, 6.5, 5.5, 0.0], [6, 42.0, 20, 6.5, 5.0, 0.52], [4, 19.0, 30, 4.5, 4.5, 0.4],
			[6, 50.0, 10, 5.5, 4.5, 0.52], [3, 35.0, 35, 5.0, 5.0, 1.2], [5, 47.0, 31, 4.5, 4.0, 0.2]]
	for ring: Array in rings:
		for i in int(ring[0]):
			var a: float = i * TAU / ring[0] + ring[5]
			defs.append([Vector3(roundf(cos(a) * ring[1]), ring[2], roundf(sin(a) * ring[1])), ring[3], ring[4]])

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
				# Pale ash rim + mottled top so a ledge separates from the dark
				# cavern and its edge (where you fall off) is always legible.
				var cap := Color(0.50, 0.47, 0.58) if d > 0.78 else Color(0.27, 0.25, 0.36)
				if d <= 0.78 and rng.randf() < 0.12:
					cap = Color(0.36, 0.33, 0.44)
				if xmas: # a fresh fall of snow, with the odd bare patch
					cap = Color(0.93, 0.95, 1.0) if rng.randf() > 0.07 else Color(0.6, 0.63, 0.75)
				rock.append([c.x + i - 0.5, c.y - 0.25, c.z + j - 0.5, 1, 0.25, 1, VoxelLib.jitter(cap, 0.14, rng)])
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
	var obsidian := Color(0.11, 0.10, 0.19)
	var warm := Color(0.46, 0.20, 0.11)
	var rock := []
	var veins := []
	var r0 := Tuning.ARENA_RADIUS + 3.5
	var block := 3.2
	var levels := int((Tuning.ARENA_CEILING + 10.0) / block)
	for k in range(-1, levels):
		var count := int(TAU * r0 / block)
		# Bake the magma glow into the rock: warm near the lava, cold indigo
		# higher up. The wall becomes readable and doubles as an altitude cue.
		var t := clampf(k * block / Tuning.ARENA_CEILING, 0.0, 1.0)
		var tint := warm.lerp(obsidian, sqrt(t))
		for i in count:
			var a := i * TAU / count
			var r := r0 + rng.randf_range(0.0, 2.5)
			var p := Vector3(cos(a) * r, k * block, sin(a) * r)
			rock.append([p.x - block / 2, p.y, p.z - block / 2, block, block + 0.1, block, VoxelLib.jitter(tint, 0.3, rng)])
			if rng.randf() < 0.09 * (1.0 - t):
				# Thin glowing crack on the inner face (not a whole glowing block,
				# which read as a tile floating in mid-air).
				var q := p - Vector3(cos(a), 0, sin(a)) * (block / 2 + 0.6)
				var hgt := block * rng.randf_range(0.8, 2.2)
				veins.append([q.x - 0.2, p.y, q.z - 0.2, 0.4, hgt, 0.4, Color(1.0, 0.45, 0.08)])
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

func _build_tree(base: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 25
	var vox := {}
	var baubles := [Color(1.0, 0.15, 0.15), Color(1.0, 0.8, 0.1), Color(0.2, 0.6, 1.0), Color(1.0, 1.0, 1.0)]
	for y in 3:
		for x in range(-1, 1):
			for z in range(-1, 1):
				vox[Vector3i(x, y, z)] = Color(0.4, 0.24, 0.1)
	var glow := []
	# Three stacked cones of foliage, widest at the bottom.
	for tier in 3:
		var y0 := 3 + tier * 5
		for y in 7:
			var r := (5.5 - tier * 1.2) * (1.0 - y / 7.5)
			for x in range(-6, 6):
				for z in range(-6, 6):
					if Vector2(x + 0.5, z + 0.5).length() <= r:
						vox[Vector3i(x, y0 + y, z)] = VoxelLib.jitter(Color(0.08, 0.45, 0.16), 0.25, rng)
						if Vector2(x + 0.5, z + 0.5).length() > r - 1.0 and rng.randf() < 0.14:
							glow.append([x - 0.1, y0 + y - 0.1, z - 0.1, 1.2, 1.2, 1.2, baubles[rng.randi() % 4]])
	glow.append([-1, 20, -1, 2, 3, 2, Color(1.0, 0.9, 0.3)]) # star
	glow.append([-2, 21, -0.5, 4, 1, 1, Color(1.0, 0.9, 0.3)])
	var s := 0.45
	var tree := MeshInstance3D.new()
	tree.mesh = VoxelLib.build_grid(vox, s)
	tree.material_override = VoxelLib.rider_material()
	tree.position = base
	add_child(tree)
	var lights := MeshInstance3D.new()
	lights.mesh = VoxelLib.build(glow, s)
	lights.material_override = VoxelLib.glow_material()
	lights.position = base
	add_child(lights)
	# The trunk is solid so you can't fly straight through the bank.
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.6
	cyl.height = 9.0
	shape.shape = cyl
	shape.position = base + Vector3.UP * 4.5
	body.add_child(shape)
	add_child(body)

func _build_snow() -> void:
	_snow = CPUParticles3D.new()
	var flake := BoxMesh.new()
	flake.size = Vector3.ONE * 0.09
	_snow.mesh = flake
	_snow.material_override = VoxelLib.glow_material()
	_snow.amount = 220 if OS.has_feature("mobile") else 500
	_snow.lifetime = 7.0
	_snow.preprocess = 7.0
	_snow.local_coords = false
	_snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_snow.emission_box_extents = Vector3(30, 1, 30)
	_snow.direction = Vector3.DOWN
	_snow.spread = 12.0
	_snow.gravity = Vector3(0.6, -1.2, 0.3)
	_snow.initial_velocity_min = 2.5
	_snow.initial_velocity_max = 4.5
	_snow.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_snow)
