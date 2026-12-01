class_name Egg
extends RigidBody3D
## Dropped by an unseated rider. Real rigid body on the server; on clients it
## is frozen and simply eased towards replicated positions.

var id := 0
var from_id := 0
var info := {}
var time_left := 8.0
var net_pos := Vector3.ZERO
var color := Color.WHITE
var _rig: MeshInstance3D
var _t := 0.0

func setup(p_id: int, p_from: int, p_info: Dictionary, p_color: Color, hatch_time: float, authoritative: bool) -> void:
	id = p_id
	from_id = p_from
	info = p_info
	color = p_color
	time_left = hatch_time
	collision_layer = 4
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.45
	shape.shape = sphere
	add_child(shape)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.55
	pm.friction = 0.9
	physics_material_override = pm
	linear_damp = 0.2
	angular_damp = 1.5
	if not authoritative:
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true

	# Voxel ovoid: stacked square layers.
	var shell := Color(0.96, 0.94, 0.86)
	var boxes := []
	var widths := [2.0, 3.0, 4.0, 4.0, 3.0, 3.0, 2.0]
	for i in widths.size():
		var w: float = widths[i]
		var c := shell if (i % 3) != 1 else shell.lerp(color, 0.55)
		boxes.append([-w / 2, i - 3.5, -w / 2, w, 1, w, c])
	_rig = MeshInstance3D.new()
	_rig.mesh = VoxelLib.build(boxes, 0.16)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.9
	_rig.material_override = mat
	add_child(_rig)

func _physics_process(delta: float) -> void:
	time_left -= delta
	_t += delta
	if freeze:
		if global_position.distance_to(net_pos) > 6.0:
			global_position = net_pos
			reset_physics_interpolation()
		else:
			global_position = global_position.lerp(net_pos, 1.0 - exp(-18.0 * delta))
	# Wobble harder as hatching approaches: a readable "act now" tell.
	var urgency := clampf(1.0 - time_left / 2.0, 0.0, 1.0)
	_rig.rotation.z = sin(_t * 28.0) * 0.28 * urgency
	_rig.scale = Vector3.ONE * (1.0 + 0.08 * sin(_t * 6.0) + 0.15 * urgency)
