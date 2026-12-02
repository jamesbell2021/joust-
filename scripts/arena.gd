class_name Arena
extends Node3D
## Builds the whole cavern from code with a shared seed, so every peer
## generates an identical level and nothing needs replicating.

const LAVA_SHADER := preload("res://shaders/lava.gdshader")
const FIELD_SHADER := preload("res://shaders/field.gdshader")
const CLOUD_SHADER := preload("res://shaders/clouds.gdshader")
const WATERFALL_SHADER := preload("res://shaders/waterfall.gdshader")

enum { MAGMA, SKY }
const MAP_NAMES := ["Magma Cavern", "Sky Islands"]

var map := MAGMA
## What the kill feed says when someone drops off the bottom of this map.
var fall_text := "fell to the lava"

var spawn_points: Array[Vector3] = []
var _field_mat: ShaderMaterial
var _flash := 0.0
var xmas := false
var _snow: CPUParticles3D

func build(seed_value: int, p_xmas: bool = false, p_map: int = MAGMA) -> void:
	xmas = p_xmas
	map = p_map
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	if map == SKY:
		fall_text = "fell through the clouds"
		_build_sky_environment()
		_build_cloud_sea()
		_build_islands(rng, _platform_defs())
		_build_far_mountains(rng)
	else:
		_build_environment()
		_build_lava()
		_build_platforms(rng, _platform_defs())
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

## [top-centre, radius x, radius z]. Six rings of ledges at staggered heights:
## something to land on (and fight over) at every altitude, with clear gaps
## between them. Both maps share this layout, so spawns and AI work on either.
func _platform_defs() -> Array:
	var defs := [[Vector3(0, Tuning.CENTRE_Y, 0), Tuning.CENTRE_R, Tuning.CENTRE_R]]
	var rings := [[6, 27.0, 7, 6.5, 5.5, 0.0], [6, 42.0, 20, 6.5, 5.0, 0.52], [4, 19.0, 30, 4.5, 4.5, 0.4],
			[6, 50.0, 10, 5.5, 4.5, 0.52], [3, 35.0, 35, 5.0, 5.0, 1.2], [5, 47.0, 31, 4.5, 4.0, 0.2]]
	for ring: Array in rings:
		for i in int(ring[0]):
			var a: float = i * TAU / ring[0] + ring[5]
			defs.append([Vector3(roundf(cos(a) * ring[1]), ring[2], roundf(sin(a) * ring[1])), ring[3], ring[4]])
	return defs

func _add_spawns(c: Vector3, rx: float) -> void:
	spawn_points.append(c + Vector3.UP * 0.5)
	if rx > 6.0:
		spawn_points.append(c + Vector3(rx * 0.5, 0.5, 0))
		spawn_points.append(c + Vector3(-rx * 0.5, 0.5, 0))

func _solid(mesh: ArrayMesh, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	body.add_child(mi)
	add_child(body)

func _deco(boxes: Array, mat: Material) -> void:
	if boxes.is_empty():
		return
	var mi := MeshInstance3D.new()
	mi.mesh = VoxelLib.build(boxes)
	mi.material_override = mat
	add_child(mi)

func _build_platforms(rng: RandomNumberGenerator, defs: Array) -> void:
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
		_add_spawns(c, rx)
	_solid(VoxelLib.build(rock), VoxelLib.lit_material())
	_deco(glow, VoxelLib.glow_material())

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

# ================================================================ Sky Islands

func _build_sky_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.13, 0.30, 0.62)
	sky_mat.sky_horizon_color = Color(0.78, 0.84, 0.96)
	sky_mat.ground_horizon_color = Color(0.78, 0.84, 0.96)
	sky_mat.ground_bottom_color = Color(0.55, 0.60, 0.82)
	sky_mat.sun_angle_max = 25.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.58, 0.66, 0.86)
	env.ambient_light_energy = 0.85
	env.fog_enabled = true
	env.fog_light_color = Color(0.74, 0.81, 0.95)
	env.fog_density = 0.0055
	env.fog_sky_affect = 0.25
	env.glow_enabled = not OS.has_feature("mobile")
	env.glow_intensity = 0.45
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 35, 0)
	sun.light_color = Color(1.0, 0.93, 0.80)
	sun.light_energy = 1.25
	add_child(sun)
	# Light bounced up off the clouds: same altitude cue as the magma glow.
	var bounce := DirectionalLight3D.new()
	bounce.rotation_degrees = Vector3(80, 0, 0)
	bounce.light_color = Color(0.70, 0.80, 1.0)
	bounce.light_energy = 0.45
	add_child(bounce)

func _build_cloud_sea() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 700.0
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = CLOUD_SHADER
	mi.material_override = mat
	mi.position.y = 0.2
	add_child(mi)

func _build_islands(rng: RandomNumberGenerator, defs: Array) -> void:
	var grass := Color(0.30, 0.66, 0.26)
	var dirt := Color(0.42, 0.29, 0.18)
	var rock_hi := Color(0.46, 0.40, 0.50)
	var rock_lo := Color(0.28, 0.24, 0.36)
	var vine := Color(0.14, 0.46, 0.22)
	var flowers := [Color(1.0, 0.35, 0.8), Color(1.0, 0.85, 0.2), Color(0.35, 0.9, 1.0), Color(1.0, 1.0, 1.0)]
	var biolum := [Color(0.25, 0.95, 1.0), Color(0.85, 0.35, 1.0)]
	var rock := []
	var deco := []
	var glow := []
	var falls := []
	for idx in defs.size():
		var def: Array = defs[idx]
		var c: Vector3 = def[0]
		var rx: float = def[1]
		var rz: float = def[2]
		for i in range(-int(rx) - 1, int(rx) + 2):
			for j in range(-int(rz) - 1, int(rz) + 2):
				var d := sqrt(pow(i / rx, 2.0) + pow(j / rz, 2.0)) + rng.randf_range(-0.07, 0.07)
				if d >= 1.0:
					continue
				var x := c.x + i - 0.5
				var z := c.z + j - 0.5
				# Islands hang like upside-down mountains: deepest in the middle.
				var depth := 1.2 + pow(1.0 - d, 0.8) * rx * 1.5 + rng.randf() * 1.2
				var mid := c.y - 0.6 - depth * 0.45
				rock.append([x, c.y - depth, z, 1, mid - (c.y - depth), 1, VoxelLib.jitter(rock_lo, 0.2, rng)])
				rock.append([x, mid, z, 1, c.y - 0.6 - mid, 1, VoxelLib.jitter(rock_hi, 0.18, rng)])
				rock.append([x, c.y - 0.6, z, 1, 0.35, 1, VoxelLib.jitter(dirt, 0.2, rng)])
				var top := Color(0.94, 0.96, 1.0) if xmas and rng.randf() > 0.06 else VoxelLib.jitter(grass, 0.18, rng)
				rock.append([x, c.y - 0.25, z, 1, 0.25, 1, top])
				if not xmas and d < 0.85 and rng.randf() < 0.05:
					deco.append([x + 0.35, c.y, z + 0.35, 0.3, 0.3, 0.3, flowers[rng.randi() % flowers.size()]])
				if d > 0.8 and rng.randf() < 0.2:
					var length := rng.randf_range(2.0, 7.0)
					deco.append([x + 0.38, c.y - 0.6 - length, z + 0.38, 0.24, length, 0.24, VoxelLib.jitter(vine, 0.25, rng)])
					if rng.randf() < 0.35:
						glow.append([x + 0.3, c.y - 0.75 - length, z + 0.3, 0.4, 0.4, 0.4, biolum[rng.randi() % 2]])
				if rng.randf() < 0.05:
					glow.append([x + 0.3, c.y - depth - 0.25, z + 0.3, 0.4, 0.3, 0.4, biolum[rng.randi() % 2]])
		# Trees near the rim of the bigger islands (decoration, no collision).
		if rx >= 5.5 and idx > 0:
			for t in rng.randi_range(1, 2):
				var ang := rng.randf() * TAU
				var p := c + Vector3(cos(ang) * rx * 0.62, 0, sin(ang) * rz * 0.62)
				_tree_boxes(deco, p, rng)
		# Every fourth island pours a waterfall off its edge into the clouds.
		if idx % 4 == 1:
			var ang := rng.randf() * TAU
			var e := c + Vector3(cos(ang) * (rx - 0.2), 0, sin(ang) * (rz - 0.2))
			falls.append([e.x - 0.8, 0.0, e.z - 0.8, 1.6, c.y - 0.3, 1.6, Color.WHITE])
		_add_spawns(c, rx)
	_solid(VoxelLib.build(rock), VoxelLib.lit_material())
	_deco(deco, VoxelLib.lit_material())
	_deco(glow, VoxelLib.glow_material())
	if not falls.is_empty():
		var mi := MeshInstance3D.new()
		mi.mesh = VoxelLib.build(falls)
		var mat := ShaderMaterial.new()
		mat.shader = WATERFALL_SHADER
		mi.material_override = mat
		add_child(mi)

func _tree_boxes(out: Array, base: Vector3, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(2.5, 4.5)
	out.append([base.x - 0.25, base.y, base.z - 0.25, 0.5, h, 0.5, Color(0.40, 0.26, 0.15)])
	var leaf: Color = [Color(0.10, 0.62, 0.50), Color(0.35, 0.75, 0.25), Color(0.75, 0.30, 0.70)][rng.randi() % 3]
	var w := rng.randf_range(2.2, 3.2)
	out.append([base.x - w / 2, base.y + h - 0.6, base.z - w / 2, w, 1.4, w, VoxelLib.jitter(leaf, 0.12, rng)])
	out.append([base.x - w / 3, base.y + h + 0.8, base.z - w / 3, w / 1.5, 1.0, w / 1.5, VoxelLib.jitter(leaf.lightened(0.15), 0.12, rng)])
	if xmas:
		out.append([base.x - w / 2, base.y + h + 0.79, base.z - w / 2, w, 0.12, w, Color(0.95, 0.97, 1.0)])

## The skyline: huge floating spires well outside the arena, hung with vines
## and fading into the haze. Pure decoration.
func _build_far_mountains(rng: RandomNumberGenerator) -> void:
	var boxes := []
	var block := 3.0
	for m in 18:
		var ang := m * TAU / 18.0 + rng.randf_range(-0.12, 0.12)
		var r := rng.randf_range(95.0, 185.0)
		var cx := cos(ang) * r
		var cz := sin(ang) * r
		var w := rng.randf_range(7.0, 17.0)
		var h := rng.randf_range(28.0, 72.0)
		var top := rng.randf_range(25.0, 70.0)
		var levels := int(h / block)
		for k in levels:
			var t := float(k) / levels # 0 = top, 1 = bottom tip
			var width := w * (1.0 - pow(t, 1.8)) * rng.randf_range(0.9, 1.05) + 1.0
			var y := top - (k + 1) * block
			var col := Color(0.42, 0.38, 0.52).lerp(Color(0.26, 0.24, 0.36), t)
			boxes.append([cx - width / 2, y, cz - width / 2, width, block, width, VoxelLib.jitter(col, 0.12, rng)])
		var cap := Color(0.94, 0.96, 1.0) if xmas else Color(0.32, 0.66, 0.30)
		boxes.append([cx - w / 2 - 0.5, top - 0.6, cz - w / 2 - 0.5, w + 1.0, 1.2, w + 1.0, cap])
		for v in 6:
			var side := rng.randi() % 4
			var off := rng.randf_range(-w / 2, w / 2)
			var vx := cx + (off if side < 2 else (w / 2 if side == 2 else -w / 2))
			var vz := cz + (off if side >= 2 else (w / 2 if side == 0 else -w / 2))
			var length := rng.randf_range(8.0, 22.0)
			boxes.append([vx - 0.4, top - 0.6 - length, vz - 0.4, 0.8, length, 0.8, Color(0.16, 0.48, 0.24)])
	var mi := MeshInstance3D.new()
	mi.mesh = VoxelLib.build(boxes)
	mi.material_override = VoxelLib.lit_material()
	add_child(mi)
