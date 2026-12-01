class_name VoxelLib
extends RefCounted
## Builds flat-shaded, vertex-coloured meshes out of axis-aligned boxes.
## One call = one surface = one draw call, however many boxes go in.

static var _mat_lit: StandardMaterial3D
static var _mat_glow: StandardMaterial3D
static var _mat_rider: ShaderMaterial

static func rider_material() -> ShaderMaterial:
	if _mat_rider == null:
		_mat_rider = ShaderMaterial.new()
		_mat_rider.shader = load("res://shaders/voxel_rider.gdshader")
	return _mat_rider

static func lit_material() -> StandardMaterial3D:
	if _mat_lit == null:
		_mat_lit = StandardMaterial3D.new()
		_mat_lit.vertex_color_use_as_albedo = true
		_mat_lit.vertex_color_is_srgb = true
		_mat_lit.roughness = 0.95
	return _mat_lit

static func glow_material() -> StandardMaterial3D:
	if _mat_glow == null:
		_mat_glow = StandardMaterial3D.new()
		_mat_glow.vertex_color_use_as_albedo = true
		_mat_glow.vertex_color_is_srgb = true
		_mat_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _mat_glow

## boxes: Array of [x, y, z, size_x, size_y, size_z, Color] (min corner + size),
## in voxel units. `scale` converts to metres, `origin` is the pivot.
static func build(boxes: Array, scale: float = 1.0, origin: Vector3 = Vector3.ZERO) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for b in boxes:
		var mn: Vector3 = (Vector3(b[0], b[1], b[2]) - origin) * scale
		var sz: Vector3 = Vector3(b[3], b[4], b[5]) * scale
		_add_box(verts, normals, colors, indices, mn, sz, b[6])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	if verts.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# (normal, u, v) with u x v = normal, so the quad winds consistently.
const _FACES := [
	[Vector3.RIGHT, Vector3.UP, Vector3.BACK],
	[Vector3.LEFT, Vector3.BACK, Vector3.UP],
	[Vector3.UP, Vector3.BACK, Vector3.RIGHT],
	[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
	[Vector3.BACK, Vector3.RIGHT, Vector3.UP],
	[Vector3.FORWARD, Vector3.UP, Vector3.RIGHT],
]

static func _add_box(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray,
		indices: PackedInt32Array, mn: Vector3, sz: Vector3, color: Color) -> void:
	var c := mn + sz * 0.5
	var h := sz * 0.5
	for face in _FACES:
		var n: Vector3 = face[0]
		var u: Vector3 = face[1] * h
		var v: Vector3 = face[2] * h
		var fc: Vector3 = c + n * h
		var base := verts.size()
		verts.append(fc - u - v)
		verts.append(fc + u - v)
		verts.append(fc + u + v)
		verts.append(fc - u + v)
		for i in 4:
			normals.append(n)
			colors.append(color)
		# Godot front faces are clockwise.
		indices.append(base)
		indices.append(base + 2)
		indices.append(base + 1)
		indices.append(base)
		indices.append(base + 3)
		indices.append(base + 2)

const _DIRS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]

## True voxel model: `vox` maps Vector3i cell -> Color. Only faces with no
## neighbour are emitted, so a solid shape costs just its visible shell.
static func build_grid(vox: Dictionary, scale: float = 1.0, origin: Vector3 = Vector3.ZERO) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var h := scale * 0.5
	for cell: Vector3i in vox:
		var col: Color = vox[cell]
		var c := (Vector3(cell) + Vector3.ONE * 0.5 - origin) * scale
		for f in 6:
			if vox.has(cell + _DIRS[f]):
				continue
			var face: Array = _FACES[f]
			var n: Vector3 = face[0]
			var u: Vector3 = face[1] * h
			var v: Vector3 = face[2] * h
			var fc: Vector3 = c + n * h
			var base := verts.size()
			verts.append(fc - u - v)
			verts.append(fc + u - v)
			verts.append(fc + u + v)
			verts.append(fc - u + v)
			for i in 4:
				normals.append(n)
				colors.append(col)
			indices.append_array([base, base + 2, base + 1, base, base + 3, base + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	if verts.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func jitter(c: Color, amount: float, rng: RandomNumberGenerator) -> Color:
	var k := 1.0 + rng.randf_range(-amount, amount)
	return Color(clampf(c.r * k, 0.0, 1.0), clampf(c.g * k, 0.0, 1.0), clampf(c.b * k, 0.0, 1.0))
