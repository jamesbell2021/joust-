class_name MountModels
extends RefCounted
## Procedural voxel mounts. Each rig is split into pivoted parts
## (Body, Neck, WingL/R, LegL/R, Tip) so Rider can animate them. To swap in
## authored .glb models, return a Node3D with the same child names.

const V := 0.1 # metres per voxel

const DIMS := [
	{"bw": 6.0, "bh": 6.0, "bl": 10.0, "leg": 9.0, "neck": 8.0, "wing": 7.0, "wingl": 7.0, "beak": 2.0}, # Ostrich
	{"bw": 4.0, "bh": 5.0, "bl": 9.0, "leg": 11.0, "neck": 8.0, "wing": 9.0, "wingl": 6.0, "beak": 4.0}, # Stork
	{"bw": 8.0, "bh": 7.0, "bl": 10.0, "leg": 6.0, "neck": 4.0, "wing": 10.0, "wingl": 8.0, "beak": 2.0}, # Buzzard
]

static var _cache := {}

## Height of the lance above the rider origin (feet). Clash resolution uses
## this, so what the player sees is exactly what the server compares.
static func lance_height(mount: int) -> float:
	var d: Dictionary = DIMS[mount]
	return (d.leg + d.bh + 4.0) * V

static func build_rig(mount: int, main: Color, accent: Color, knight: Color) -> Node3D:
	var key := "%d|%s|%s|%s" % [mount, main.to_html(), accent.to_html(), knight.to_html()]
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

static func _build_parts(mount: int, main: Color, accent: Color, knight: Color) -> Array:
	var d: Dictionary = DIMS[mount]
	var bw: float = d.bw
	var bh: float = d.bh
	var bl: float = d.bl
	var leg: float = d.leg
	var neck: float = d.neck
	var wing: float = d.wing
	var wl: float = d.wingl
	var beak: float = d.beak
	var top := leg + bh
	var dark := main.darkened(0.3)
	var light := main.lightened(0.3)
	var gold := Color(0.95, 0.62, 0.1)
	var black := Color(0.03, 0.03, 0.05)
	var silver := Color(0.9, 0.92, 0.96)
	var parts := []

	# Body + knight + lance shaft: rigid, so merged into one mesh.
	var body := [
		[-bw / 2, leg, -bl / 2, bw, bh, bl, main],
		[-bw / 2 + 1, leg - 1, -bl / 2 + 1, bw - 2, 1, bl - 2, dark],
		[-bw / 2 + 1, top - 3, bl / 2, bw - 2, 4, 2, light],
		[-bw / 2 - 0.5, top, -2, bw + 1, 1, 4, accent],
		[-2, top + 1, -1.5, 4, 5, 3, knight],
		[2, top + 3, -1.5, 1, 3, 3, knight.darkened(0.15)],
		[-3, top + 3, -1.5, 1, 3, 3, knight.darkened(0.15)],
		[bw / 2, top - 2, -1, 1, 4, 2, knight.darkened(0.25)],
		[-bw / 2 - 1, top - 2, -1, 1, 4, 2, knight.darkened(0.25)],
		[-2, top + 6, -2, 4, 4, 4, knight.lightened(0.1)],
		[-1.5, top + 7.5, -2.3, 3, 1, 0.3, black],
		[-0.5, top + 10, -1, 1, 2, 4, accent],
		[bw / 2 + 1, top + 3.5, -19, 1, 1, 22, silver],
		[bw / 2 + 0.5, top + 3, -3, 2, 2, 1, accent],
	]
	parts.append(_part("Body", body, Vector3.ZERO))

	var nz := -bl / 2 - 1
	var hy := top + neck - 1
	var neck_boxes := [
		[-1, top - 1, nz, 2, neck + 1, 2, light],
		[-1.5, hy, nz - 3, 3, 3, 5, main],
		[-0.5, hy + 0.5, nz - 3 - beak, 1, 1, beak, gold],
		[-1.7, hy + 1.5, nz - 2, 0.2, 1, 1, black],
		[1.5, hy + 1.5, nz - 2, 0.2, 1, 1, black],
	]
	if mount == 2: # buzzard ruff and hooked beak
		neck_boxes.append([-2, top - 1, nz - 0.5, 4, 2, 3, Color(0.92, 0.9, 0.85)])
		neck_boxes.append([-0.5, hy - 0.5, nz - 3 - beak, 1, 1, 1, gold])
	parts.append(_part("Neck", neck_boxes, Vector3(0, top - 1, -bl / 2 + 1)))

	for side in [1.0, -1.0]:
		var w := [
			[0, top - 1.5, -wl / 2, wing * 0.55, 1, wl, dark],
			[wing * 0.55, top - 1.5, -wl / 2 + 1, wing * 0.45, 1, wl - 1, dark.darkened(0.2)],
			[wing - 1, top - 1.4, -wl / 2 + 2, 1.5, 1, wl - 2, accent],
		]
		for b in w:
			b[0] = bw / 2 + b[0] if side > 0 else -(bw / 2 + b[0] + b[3])
		parts.append(_part("WingR" if side > 0 else "WingL", w, Vector3(side * bw / 2, top - 1, 0)))

		var lx: float = side * maxf(bw / 2 - 1.5, 1.2)
		var l := [
			[lx - 0.5, leg * 0.45, -0.5, 1, leg * 0.55, 1, gold],
			[lx - 0.5, 1, -0.5, 1, leg * 0.45 - 1, 1, gold.darkened(0.15)],
			[lx - 1, 0, -2, 2, 1, 3, gold],
		]
		parts.append(_part("LegR" if side > 0 else "LegL", l, Vector3(lx, leg, 0)))

	parts.append(_part("Tip", [[bw / 2 + 0.7, top + 3.2, -21.5, 1.6, 1.6, 2.5, Color.WHITE]], Vector3.ZERO))
	return parts

static func _part(part_name: String, boxes: Array, pivot: Vector3) -> Dictionary:
	return {"name": part_name, "mesh": VoxelLib.build(boxes, V, pivot), "pivot": pivot}
