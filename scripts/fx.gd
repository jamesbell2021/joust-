class_name Fx
extends RefCounted
## Fire-and-forget juice: voxel cube bursts and hit-stop.

static var _cube: BoxMesh
static var _shrink: Curve
## Speed to return to after a hit-stop (the slow-mo finish lowers it).
static var base_scale := 1.0

static func burst(parent: Node3D, pos: Vector3, colors: Array, amount: int = 30, speed: float = 8.0) -> void:
	if _cube == null:
		_cube = BoxMesh.new()
		_cube.size = Vector3.ONE * 0.2
		_shrink = Curve.new()
		_shrink.add_point(Vector2(0, 1))
		_shrink.add_point(Vector2(0.6, 0.9))
		_shrink.add_point(Vector2(1, 0))
	var p := CPUParticles3D.new()
	p.mesh = _cube
	p.material_override = VoxelLib.glow_material()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 1.1
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -16, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.5
	p.scale_amount_curve = _shrink
	var grad := Gradient.new()
	grad.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var offsets := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in colors.size():
		offsets.append(float(i) / colors.size())
		cols.append(colors[i])
	grad.offsets = offsets
	grad.colors = cols
	p.color_initial_ramp = grad
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	parent.get_tree().create_timer(2.0).timeout.connect(p.queue_free)

## Freeze-frame on impact. The timer ignores time_scale or it would never end.
static func hitstop(tree: SceneTree, duration: float) -> void:
	Engine.time_scale = 0.05
	tree.create_timer(duration, true, false, true).timeout.connect(func() -> void: Engine.time_scale = base_scale)
