class_name Ragdoll
extends Node3D
## Cosmetic dismount. Takes the dead rider's own meshes and splits them into
## four physics bodies: the mount, the knight, his head (pinned to the knight
## so it flops) and the lance. Every peer simulates its own copy: it decides
## nothing, so it never needs syncing.
## Anything that tumbles into the lava chars, smokes and sinks; on the Sky
## Islands map it drops through the clouds and puffs away instead.

const LIFE := 7.0
const MAX_ALIVE := 24

static var _alive: Array = []

var _bodies: Array[RigidBody3D] = []
var _mat: ShaderMaterial
var _t := 0.0
var _burning := {}
var _sky := false
var _arena: Arena

static func spawn(parent: Node3D, r: Rider, from_dir: Vector3, arena: Arena) -> void:
	var rd := Ragdoll.new()
	parent.add_child(rd)
	rd._build(r, from_dir, arena)
	_alive.append(rd)
	while _alive.size() > MAX_ALIVE:
		var old: Ragdoll = _alive.pop_front()
		if is_instance_valid(old):
			old.queue_free()

func _exit_tree() -> void:
	_alive.erase(self)

func _build(r: Rider, from_dir: Vector3, arena: Arena) -> void:
	_arena = arena
	_sky = arena != null and arena.map == Arena.SKY
	var rig: Node3D = r.get_node_or_null("Rig")
	if rig == null:
		return
	rig.visible = true
	_mat = (VoxelLib.rider_material() as ShaderMaterial).duplicate()
	var vel := r.velocity
	var push := from_dir.normalized() if from_dir.length() > 0.1 else -r.forward()

	var mount := _make_body(rig.global_transform, 3.0)
	for part_name in ["Body", "Neck", "WingL", "WingR", "LegL", "LegR"]:
		_adopt(rig.get_node_or_null(part_name), mount, rig)
	mount.linear_velocity = vel * 0.6 + Vector3.UP * 2.0
	mount.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-3, 3), randf_range(-6, 6))

	var knight := _part_body(rig.get_node_or_null("Knight"), 1.2)
	var head := _part_body(rig.get_node_or_null("Head"), 0.4)
	var lance := _part_body(rig.get_node_or_null("Lance"), 0.6)
	var tip: Node3D = rig.get_node_or_null("Tip")
	if lance != null and tip != null:
		var xf := tip.global_transform
		tip.get_parent().remove_child(tip)
		lance.add_child(tip)
		tip.global_transform = xf
		(tip as MeshInstance3D).material_override = _mat

	# The knight is thrown up and away from whoever unseated him.
	if knight != null:
		knight.linear_velocity = vel * 0.4 + push * 7.0 + Vector3.UP * 8.0
		knight.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-5, 5), randf_range(-9, 9))
	if head != null and knight != null:
		head.linear_velocity = knight.linear_velocity
		var pin := PinJoint3D.new()
		add_child(pin)
		pin.global_position = head.global_position
		pin.node_a = knight.get_path()
		pin.node_b = head.get_path()
		head.add_collision_exception_with(knight)
	if lance != null:
		lance.linear_velocity = vel * 0.5 + push * 3.0 + Vector3.UP * 5.0
		lance.angular_velocity = Vector3(randf_range(-14, 14), randf_range(-4, 4), randf_range(-14, 14))
	for a in _bodies:
		for b in _bodies:
			if a != b:
				a.add_collision_exception_with(b)

func _make_body(xf: Transform3D, mass: float) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.collision_layer = 8
	body.collision_mask = 1
	body.mass = mass
	body.angular_damp = 0.6
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.25
	pm.friction = 0.8
	body.physics_material_override = pm
	add_child(body)
	body.global_transform = xf
	_bodies.append(body)
	return body

func _adopt(part: Node3D, body: RigidBody3D, rig: Node3D) -> void:
	if part == null:
		return
	var local := rig.global_transform.affine_inverse() * part.global_transform
	part.get_parent().remove_child(part)
	body.add_child(part)
	part.transform = local
	if part is MeshInstance3D:
		(part as MeshInstance3D).material_override = _mat
		_add_shape(body, part as MeshInstance3D, local)

func _part_body(part: Node3D, mass: float) -> RigidBody3D:
	if part == null:
		return null
	var body := _make_body(part.global_transform, mass)
	part.get_parent().remove_child(part)
	body.add_child(part)
	part.transform = Transform3D.IDENTITY
	if part is MeshInstance3D:
		(part as MeshInstance3D).material_override = _mat
		_add_shape(body, part as MeshInstance3D, Transform3D.IDENTITY)
	return body

func _add_shape(body: RigidBody3D, mi: MeshInstance3D, local: Transform3D) -> void:
	if mi.mesh == null:
		return
	var aabb := mi.mesh.get_aabb()
	if aabb.size.length() < 0.05:
		return
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = (aabb.size * 0.85).max(Vector3.ONE * 0.12)
	shape.shape = box
	shape.transform = local * Transform3D(Basis.IDENTITY, aabb.get_center())
	body.add_child(shape)

func _physics_process(delta: float) -> void:
	_t += delta
	for body in _bodies:
		if not is_instance_valid(body):
			continue
		var y := body.global_position.y
		if not _burning.has(body) and y < 0.9:
			_burning[body] = 0.0
			if _sky:
				_vanish_into_clouds(body)
			else:
				_ignite(body)
		elif _burning.has(body) and not _sky:
			_burning[body] += delta
			var k: float = _burning[body]
			body.linear_velocity = body.linear_velocity.lerp(Vector3(0, -0.35, 0), 1.0 - exp(-4.0 * delta))
			body.scale = Vector3.ONE * clampf(1.0 - (k - 1.2) * 0.8, 0.05, 1.0)
			if k > 2.6:
				body.queue_free()
	var live: Array[RigidBody3D] = []
	for b in _bodies:
		if is_instance_valid(b):
			live.append(b)
	_bodies = live
	for b in _burning:
		if is_instance_valid(b) and b.has_meta("burn_mat"):
			(b.get_meta("burn_mat") as ShaderMaterial).set_shader_parameter("burn", clampf(float(_burning[b]), 0.0, 1.0))
	if _t > LIFE and not _sky:
		# Settle into the ledges, then shrink away.
		var k := clampf((_t - LIFE) / 1.2, 0.0, 1.0)
		for b in _bodies:
			b.scale = Vector3.ONE * (1.0 - k)
		if k >= 1.0:
			queue_free()
	elif _bodies.is_empty() or _t > LIFE + 4.0:
		queue_free()

func _ignite(body: RigidBody3D) -> void:
	# This piece alone chars: a mount still sitting on a ledge stays its colour.
	var own := _mat.duplicate() as ShaderMaterial
	body.set_meta("burn_mat", own)
	for child in body.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).material_override = own
	body.gravity_scale = 0.1
	body.linear_damp = 3.0
	body.angular_damp = 4.0
	Sfx.play("burn", body.global_position, -2.0)
	Fx.burst(get_parent(), body.global_position, [Color(1.0, 0.5, 0.1), Color(1.0, 0.85, 0.3), Color(0.9, 0.2, 0.05)], 16, 6.0)
	body.add_child(_flames())
	body.add_child(_smoke())

func _vanish_into_clouds(body: RigidBody3D) -> void:
	Fx.burst(get_parent(), body.global_position, [Color(1, 1, 1), Color(0.85, 0.9, 1.0)], 14, 4.0)
	body.queue_free()

func _flames() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.16
	p.mesh = cube
	p.material_override = VoxelLib.glow_material()
	p.amount = 26
	p.lifetime = 0.55
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35
	p.direction = Vector3.UP
	p.spread = 20.0
	p.gravity = Vector3(0, 5, 0)
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.5))
	grad.set_color(1, Color(0.6, 0.05, 0.0))
	grad.add_point(0.4, Color(1.0, 0.45, 0.05))
	p.color_ramp = grad
	return p

func _smoke() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.3
	p.mesh = cube
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p.material_override = m
	p.amount = 14
	p.lifetime = 1.6
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 25.0
	p.gravity = Vector3(0.4, 2.0, 0)
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.6
	p.scale_amount_min = 0.8
	p.scale_amount_max = 2.0
	var grad := Gradient.new()
	grad.set_color(0, Color(0.25, 0.22, 0.22, 0.7))
	grad.set_color(1, Color(0.4, 0.4, 0.45, 0.0))
	p.color_ramp = grad
	return p
