class_name ChaseCamera
extends Camera3D
## Tight third-person chase camera. Pulls back and widens FOV with speed,
## rolls with the mount's bank, and carries trauma-based shake.

const BASE_FOV := 92.0
const MAX_FOV := 100.0
const DIST := 5.2
const HEIGHT := 2.7

var target: Node3D
var trauma := 0.0
var _yaw := 0.0
var _orbit := 0.0

func _ready() -> void:
	# Moved every rendered frame, so it must not be physics-interpolated.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	fov = BASE_FOV
	far = 300.0
	position = Vector3(0, 30, 45)

func add_trauma(amount: float) -> void:
	trauma = minf(trauma + amount, 1.0)

func snap() -> void:
	if target is Rider:
		_yaw = (target as Rider).yaw
		var back := Vector3(sin(_yaw), 0, cos(_yaw))
		global_position = target.global_position + back * DIST + Vector3.UP * HEIGHT

func _process(delta: float) -> void:
	trauma = maxf(trauma - delta * 1.8, 0.0)
	var roll := 0.0
	if target != null and is_instance_valid(target):
		var tpos := target.get_global_transform_interpolated().origin
		var speed := 0.0
		if target is Rider:
			var r := target as Rider
			_yaw = lerp_angle(_yaw, r.yaw, 1.0 - exp(-7.0 * delta))
			speed = Vector2(r.velocity.x, r.velocity.z).length()
			roll = -r.bank * 0.35
		var back := Vector3(sin(_yaw), 0, cos(_yaw))
		var want := tpos + back * (DIST + speed * 0.12) + Vector3.UP * HEIGHT
		global_position = global_position.lerp(want, 1.0 - exp(-11.0 * delta))
		look_at(tpos + Vector3.UP * 1.9 - back * 2.5)
		fov = lerpf(fov, clampf(BASE_FOV + speed * 0.6, BASE_FOV, MAX_FOV), 1.0 - exp(-4.0 * delta))
	else:
		# No one to follow (spectating / between lives): slow arena orbit.
		_orbit += delta * 0.15
		var want := Vector3(sin(_orbit) * 34.0, 26.0, cos(_orbit) * 34.0)
		global_position = global_position.lerp(want, 1.0 - exp(-1.5 * delta))
		look_at(Vector3(0, 12, 0))
	rotation.z = roll + (randf() - 0.5) * trauma * trauma * 0.12
	h_offset = (randf() - 0.5) * trauma * trauma * 0.5
	v_offset = (randf() - 0.5) * trauma * trauma * 0.5
