class_name MountModels
extends RefCounted
## Procedural voxel mounts, sculpted cell-by-cell on a 0.1 m grid (roughly
## 16 x 16 x 28 cells) from ellipsoids, lines and boxes. Each rig is split
## into pivoted parts (Body, Neck, WingL/R, LegL/R, Tip) so Rider can animate
## them. To swap in authored .glb models, return a Node3D with the same
## child names.

const V := 0.1 # metres per voxel

const DIMS := [
	{"bw": 6, "bh": 6, "bl": 10, "leg": 9, "neck": 8, "wing": 8, "wingl": 7, "beak": 2}, # Ostrich
	{"bw": 4, "bh": 5, "bl": 9, "leg": 11, "neck": 8, "wing": 10, "wingl": 6, "beak": 4}, # Stork
	{"bw": 8, "bh": 7, "bl": 10, "leg": 6, "neck": 4, "wing": 11, "wingl": 8, "beak": 2}, # Buzzard
]

static var _cache := {}
static var _rng := RandomNumberGenerator.new()
## Christmas theme: knights swap their plume for a Santa hat.
static var xmas := false

## Height of the lance above the rider origin (feet). Clash resolution uses
## this, so what the player sees is exactly what the server compares.
static func lance_height(mount: int) -> float:
	var d: Dictionary = DIMS[mount]
	return (d.leg + d.bh + 3.5) * V

static func build_rig(mount: int, main: Color, accent: Color, knight: Color) -> Node3D:
	var key := "%d|%s|%s|%s|%s" % [mount, main.to_html(), accent.to_html(), knight.to_html(), xmas]
	if not _cache.has(key):
		_cache[key] = _build_parts(mount, main, accent, knight)
	var rig := Node3D.new()
	for part in _cache[key]:
		var mi := MeshInstance3D.new()
		mi.name = part.name
		mi.mesh = part.mesh
		mi.position = part.pivot * V
		mi.material_override = VoxelLib.rider_material()
		rig.add_child(mi)
	return rig

# ------------------------------------------------------------ voxel painting

static func _put(vox: Dictionary, cell: Vector3i, col: Color, recolour: bool = false) -> void:
	if recolour and not vox.has(cell):
		return
	vox[cell] = VoxelLib.jitter(col, 0.07, _rng)

static func _ellipsoid(vox: Dictionary, c: Vector3, r: Vector3, col: Color, recolour: bool = false) -> void:
	for x in range(floori(c.x - r.x), ceili(c.x + r.x)):
		for y in range(floori(c.y - r.y), ceili(c.y + r.y)):
			for z in range(floori(c.z - r.z), ceili(c.z + r.z)):
				var p := (Vector3(x + 0.5, y + 0.5, z + 0.5) - c) / r
				if p.length_squared() <= 1.0:
					_put(vox, Vector3i(x, y, z), col, recolour)

static func _box(vox: Dictionary, x: int, y: int, z: int, sx: int, sy: int, sz: int, col: Color, recolour: bool = false) -> void:
	for i in sx:
		for j in sy:
			for k in sz:
				_put(vox, Vector3i(x + i, y + j, z + k), col, recolour)

## 2x2-thick line in the YZ plane, centred on x = 0 (necks).
static func _limb(vox: Dictionary, a: Vector3, b: Vector3, col: Color) -> void:
	var steps := int(a.distance_to(b) * 2.0) + 1
	for s in steps + 1:
		var p := a.lerp(b, float(s) / steps)
		_box(vox, -1, floori(p.y), floori(p.z) - 1, 2, 1, 2, col)

static func _mirror_x(vox: Dictionary) -> Dictionary:
	var out := {}
	for cell: Vector3i in vox:
		out[Vector3i(-1 - cell.x, cell.y, cell.z)] = vox[cell]
	return out

# ---------------------------------------------------------------- the models

static func _build_parts(mount: int, main: Color, accent: Color, knight: Color) -> Array:
	_rng.seed = 4242 + mount
	var d: Dictionary = DIMS[mount]
	var bw: int = d.bw
	var bh: int = d.bh
	var bl: int = d.bl
	var leg: int = d.leg
	var neck: int = d.neck
	var wing: int = d.wing
	var wl: int = d.wingl
	var beak: int = d.beak
	var hw := bw / 2
	var top := leg + bh
	var cy := leg + bh / 2.0
	var dark := main.darkened(0.35)
	var light := main.lightened(0.35)
	var feather := Color(0.96, 0.95, 0.9)
	var gold := Color(0.98, 0.66, 0.12)
	var black := Color(0.03, 0.03, 0.05)
	var silver := Color(0.93, 0.95, 1.0)
	var steel := knight.lightened(0.15)
	var parts := []

	# ---- Body: plump ellipsoid, darker belly, pale chest, feathered tail fan.
	var b := {}
	_ellipsoid(b, Vector3(0, cy, 0), Vector3(hw, bh / 2.0, bl / 2.0), main)
	_ellipsoid(b, Vector3(0, cy - bh * 0.42, 0), Vector3(hw, bh * 0.3, bl / 2.0), dark, true)
	_ellipsoid(b, Vector3(0, cy, -bl / 2.0 + 0.5), Vector3(hw - 0.5, bh / 2.0 - 0.5, 2.0), light, true)
	_ellipsoid(b, Vector3(0, cy + bh * 0.3, bl / 2.0 + 0.5), Vector3(hw - 0.5, bh * 0.5, 2.4), feather)
	_ellipsoid(b, Vector3(0, cy + bh * 0.55, bl / 2.0 + 1.5), Vector3(hw - 1.0, bh * 0.35, 1.6), accent)
	# Saddle cloth draped over the back, in the rider's accent colour.
	_box(b, -hw, top - 1, -2, bw, 1, 4, accent)
	_box(b, -hw - 1, top - 4, -2, 1, 3, 4, accent)
	_box(b, hw, top - 4, -2, 1, 3, 4, accent)
	parts.append(_grid_part("Body", b, Vector3.ZERO))

	# Knight, head and lance are separate parts so a dismount can throw them
	# off as individual ragdoll bodies.
	# Knight: bright steel so the rider reads against the mount, with a cape
	# in the PLAYER colour on his back, which is what the chase cam looks at.
	var k := {}
	_box(k, -2, top, -1, 4, 5, 3, steel)
	_box(k, -3, top + 3, -1, 1, 2, 3, silver)
	_box(k, 2, top + 3, -1, 1, 2, 3, silver)
	_box(k, 2, top + 2, -3, 1, 1, 2, steel)
	_box(k, -hw - 2, top - 5, -1, 1, 4, 2, knight.darkened(0.2))
	_box(k, hw + 1, top - 5, -1, 1, 4, 2, knight.darkened(0.2))
	_box(k, -4, top, -2, 1, 4, 4, accent) # shield
	_box(k, -4, top + 1, -1, 1, 2, 2, main)
	_box(k, -2, top + 1, 2, 4, 4, 1, main) # cape
	_box(k, -2, top - 1, 3, 4, 3, 1, main)
	parts.append(_grid_part("Knight", k, Vector3(0, top, 0)))

	var h := {}
	_box(h, -2, top + 5, -2, 4, 4, 4, silver) # helmet
	_box(h, -2, top + 6, -2, 4, 1, 1, black) # visor slit
	if xmas:
		var red := Color(0.9, 0.06, 0.08)
		_box(h, -3, top + 9, -3, 6, 1, 6, feather) # fur trim
		_box(h, -2, top + 10, -2, 4, 2, 4, red)
		_box(h, -1, top + 12, -1, 2, 2, 3, red)
		_box(h, -1, top + 13, 2, 2, 1, 2, red)
		_box(h, -1, top + 12, 4, 2, 2, 2, feather) # bobble
	else:
		_box(h, -1, top + 9, -2, 2, 1, 5, accent) # plume
		_box(h, -1, top + 10, -1, 2, 1, 4, accent)
		_box(h, -1, top + 8, 2, 2, 1, 2, accent)
	parts.append(_grid_part("Head", h, Vector3(0, top + 5, 0)))

	var l := {}
	_box(l, hw + 1, top + 3, -19, 1, 1, 22, silver)
	_box(l, hw, top + 2, -3, 3, 3, 1, accent)
	parts.append(_grid_part("Lance", l, Vector3(hw + 1.5, top + 3.5, -2)))


	# ---- Neck + head: S-curve neck, rounded head, beak, eyes.
	var n := {}
	var base := Vector3(0, top - 2, -bl / 2.0 + 1.0)
	var mid := base + Vector3(0, neck * 0.5, -2.5)
	var crown := base + Vector3(0, neck, -1.5)
	var head := crown + Vector3(0, 0.5, -1.5)
	_limb(n, base, mid, light)
	_limb(n, mid, crown, light)
	_ellipsoid(n, head, Vector3(1.6, 1.6, 2.6), main)
	var beak_z := floori(head.z - 2.6)
	_box(n, -1, floori(head.y) - 1, beak_z - beak, 2, 1, beak, gold)
	_put(n, Vector3i(-2, floori(head.y), floori(head.z) - 1), black, true)
	_put(n, Vector3i(1, floori(head.y), floori(head.z) - 1), black, true)
	if mount == 1: # stork: black eye-stripe, long beak already set by DIMS
		_box(n, -1, floori(head.y) - 1, beak_z - beak, 2, 1, 1, Color(0.9, 0.3, 0.1))
	if mount == 2: # buzzard: pale ruff, hooked beak
		_ellipsoid(n, base + Vector3(0, 1.0, -0.5), Vector3(2.6, 1.6, 2.6), feather)
		_box(n, -1, floori(head.y) - 2, beak_z - beak, 2, 1, 1, gold)
	parts.append(_grid_part("Neck", n, Vector3(0, top - 2, -bl / 2.0 + 1.0)))

	# ---- Wings: tapered planform, raised coverts, coloured trailing feathers.
	var w := {}
	var wy := floori(cy) + 1
	var tip_col := black if mount == 1 else accent
	for i in wing:
		var x := hw - 1 + i
		var z0 := -wl / 2 + int(i * 0.4)
		var z1 := wl / 2 + (2 if i > 1 and i < wing - 2 else 0) - maxi(0, i - (wing - 3))
		for z in range(z0, z1 + 1):
			var col := dark
			if i >= wing - 2:
				col = tip_col
			elif z >= z1 - 1:
				col = feather if (i % 2) == 0 else tip_col
			_put(w, Vector3i(x, wy, z), col)
		if i < wing / 2 + 1:
			for z in range(z0, z0 + wl / 2 + 1):
				_put(w, Vector3i(x, wy + 1, z), main)
	parts.append(_grid_part("WingR", w, Vector3(hw, wy + 0.5, 0)))
	parts.append(_grid_part("WingL", _mirror_x(w), Vector3(-hw, wy + 0.5, 0)))

	# ---- Legs: feathered thigh, backward knee, splayed three-toed foot.
	var lg := {}
	var lx := maxi(hw - 2, 1)
	var knee := leg / 2
	_box(lg, lx, leg - 2, -1, 1, 3, 2, main)
	_box(lg, lx, knee, 0, 1, leg - 2 - knee, 1, gold)
	_put(lg, Vector3i(lx, knee, 1), gold.darkened(0.15))
	_box(lg, lx, 1, 0, 1, knee - 1, 1, gold.darkened(0.1))
	_box(lg, lx, 0, -2, 1, 1, 3, gold)
	_put(lg, Vector3i(lx - 1, 0, -2), gold)
	_put(lg, Vector3i(lx + 1, 0, -2), gold)
	parts.append(_grid_part("LegR", lg, Vector3(lx + 0.5, leg, 0)))
	parts.append(_grid_part("LegL", _mirror_x(lg), Vector3(-lx - 0.5, leg, 0)))

	# ---- Lance tip: own mesh so Rider can recolour it (the height "ruler").
	parts.append({"name": "Tip", "pivot": Vector3.ZERO,
			"mesh": VoxelLib.build([[hw + 0.7, top + 2.7, -21.5, 1.6, 1.6, 2.5, Color.WHITE]], V)})
	return parts

static func _grid_part(part_name: String, vox: Dictionary, pivot: Vector3) -> Dictionary:
	return {"name": part_name, "mesh": VoxelLib.build_grid(vox, V, pivot), "pivot": pivot}
