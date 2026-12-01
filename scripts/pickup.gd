class_name Pickup
extends RigidBody3D
## Anything you fly through to collect: Santa's presents and the prize drops.
## Physics on the server, eased replicas on clients (same pattern as Egg).

enum Kind { PRESENT, GOLD, SHIELD, TURBO }

const LABELS := ["PRESENT", "GOLDEN EGG  +500", "SHIELD", "TURBO WINGS"]
const WRAP := [Color(0.9, 0.1, 0.1), Color(0.1, 0.75, 0.25), Color(0.2, 0.5, 1.0), Color(0.75, 0.3, 0.95)]

var id := 0
var kind := 0
var time_left := 25.0
var net_pos := Vector3.ZERO
var color := Color.WHITE
var _rig: MeshInstance3D
var _t := 0.0

func setup(p_id: int, p_kind: int, authoritative: bool) -> void:
	id = p_id
	kind = p_kind
	time_left = Tuning.PICKUP_LIFE
	collision_layer = 4
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.5
	shape.shape = sphere
	add_child(shape)
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.5
	pm.friction = 1.0
	physics_material_override = pm
	linear_damp = 0.25
	angular_damp = 4.0
	lock_rotation = true
	if not authoritative:
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true

	var boxes := []
	match kind:
		Kind.GOLD:
			color = Color(1.0, 0.82, 0.15)
			var widths := [2.0, 3.0, 4.0, 4.0, 3.0, 3.0, 2.0]
			for i in widths.size():
				var w: float = widths[i]
				boxes.append([-w / 2, i - 3.5, -w / 2, w, 1, w, color if i % 2 == 0 else color.lightened(0.4)])
		_:
			color = [WRAP[p_id % WRAP.size()], Color.WHITE, Color(0.2, 0.9, 1.0), Color(1.0, 0.5, 0.1)][kind]
			var ribbon := Color(1.0, 0.85, 0.2) if kind == Kind.PRESENT else Color.WHITE
			boxes.append([-2.5, -2.5, -2.5, 5, 5, 5, color])
			boxes.append([-0.5, -2.6, -2.6, 1, 5.2, 5.2, ribbon])
			boxes.append([-2.6, -2.6, -0.5, 5.2, 5.2, 1, ribbon])
			boxes.append([-1.5, 2.6, -0.5, 3, 1, 1, ribbon]) # bow
	_rig = MeshInstance3D.new()
	_rig.mesh = VoxelLib.build(boxes, 0.16)
	_rig.material_override = VoxelLib.glow_material()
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
	_rig.rotation.y = _t * 2.0
	_rig.position.y = 0.15 * sin(_t * 4.0)
	# Blink out over the last four seconds.
	_rig.visible = time_left > 4.0 or int(time_left * 8.0) % 2 == 0
