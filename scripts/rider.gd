class_name Rider
extends CharacterBody3D
## One mounted knight. The same script runs in three roles:
##  - local human  : reads Input and simulates here (zero-latency flaps)
##  - local AI     : server feeds in_turn / in_throttle / in_flap
##  - remote proxy : smooths towards states received over the network

var id := 0
var owner_peer := 1
var info := {}
var stats := {}
var joust: JoustMatch
var sim_local := false
var human := false
var dead := false

var yaw := 0.0
var bank := 0.0
var flap_count := 0 # wraps at 256; replicated so proxies can animate/sfx flaps
var invuln := 0.0
var grabbed := false
var grounded := false
var rival: Rider = null
var shield := false # one free lost clash (server-owned, set via s_effect)
var turbo_t := 0.0
var lance_h := 1.9
var main_color := Color.WHITE
var accent_color := Color.WHITE

# Virtual gamepad (AI writes these, humans fill them from Input).
var in_turn := 0.0
var in_throttle := 0.0
var in_flap := false

# Latest network state (proxies only).
var net_pos := Vector3.ZERO
var net_vel := Vector3.ZERO
var net_yaw := 0.0
var net_bank := 0.0

var _flap_cd := 0.0
## A tap that lands during the cooldown is held this long and fires as soon
## as the cooldown ends, so mashing never silently eats a flap.
var _flap_buffer := 0.0
const FLAP_BUFFER := 0.15
var _was_grabbed := false
var _seen_flaps := 0
var _wing := 0.0
var _wing_angle := -1.2
var _leg_angle := 0.0
var _run_phase := 0.0
var _rig: Node3D
var _neck: Node3D
var _wing_l: Node3D
var _wing_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _tip_mat: StandardMaterial3D
var _shadow: MeshInstance3D
var _bubble: MeshInstance3D
var _carry: MeshInstance3D
var _carry_n := 0
var _crown: Node3D
static var _shadow_mat: StandardMaterial3D

func setup(p_id: int, p_owner: int, p_info: Dictionary, p_joust: JoustMatch) -> void:
	id = p_id
	owner_peer = p_owner
	info = p_info
	joust = p_joust
	stats = Tuning.MOUNTS[info.mount]
	sim_local = owner_peer == joust.multiplayer.get_unique_id()
	human = sim_local and info.tier < 0 and not info.bot and not AIBrain.debug_autopilot
	lance_h = MountModels.lance_height(info.mount)

	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(50.0)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.55
	capsule.height = 2.0
	shape.shape = capsule
	shape.position.y = 1.0
	add_child(shape)

	var cols: Array = joust.rider_colors(info)
	main_color = cols[0]
	accent_color = cols[1]
	_rig = MountModels.build_rig(info.mount, cols[0], cols[1], cols[2])
	_rig.name = "Rig"
	add_child(_rig)
	_neck = _rig.get_node("Neck")
	_wing_l = _rig.get_node("WingL")
	_wing_r = _rig.get_node("WingR")
	_leg_l = _rig.get_node("LegL")
	_leg_r = _rig.get_node("LegR")
	_tip_mat = StandardMaterial3D.new()
	_tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	(_rig.get_node("Tip") as MeshInstance3D).material_override = _tip_mat

	# Blob shadow: grounds the mount and, more importantly, shows exactly what
	# is beneath you, which is the main depth cue in a game about height.
	if _shadow_mat == null:
		_shadow_mat = StandardMaterial3D.new()
		_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shadow_mat.albedo_color = Color(0, 0, 0, 0.6)
		_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# Soft round blob, not a hard square: radial gradient, dark centre.
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 1))
		grad.set_color(1, Color(1, 1, 1, 0))
		grad.add_point(0.55, Color(1, 1, 1, 0.75))
		var tex := GradientTexture2D.new()
		tex.gradient = grad
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(0.5, 0.0)
		tex.width = 64
		tex.height = 64
		_shadow_mat.albedo_texture = tex
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.2, 2.2)
	_shadow = MeshInstance3D.new()
	_shadow.mesh = plane
	_shadow.material_override = _shadow_mat
	_shadow.top_level = true
	add_child(_shadow)

	var sphere := SphereMesh.new()
	sphere.radius = 1.7
	sphere.height = 3.4
	sphere.radial_segments = 8
	sphere.rings = 4
	var bubble_mat := StandardMaterial3D.new()
	bubble_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bubble_mat.albedo_color = Color(0.3, 0.9, 1.0, 0.22)
	bubble_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bubble = MeshInstance3D.new()
	_bubble.mesh = sphere
	_bubble.material_override = bubble_mat
	_bubble.position.y = 1.6
	_bubble.visible = false
	add_child(_bubble)
	_carry = MeshInstance3D.new()
	_carry.material_override = VoxelLib.glow_material()
	_rig.add_child(_carry)

## The leader's crown: floats above the helmet and spins, visible across the arena.
func set_crown(on: bool) -> void:
	if on and _crown == null:
		var g := Color(1.0, 0.8, 0.15)
		var boxes := [[-2.5, 0, -2.5, 5, 1.5, 5, g], [-2.5, 1.5, -2.5, 1, 1.5, 1, g], [1.5, 1.5, -2.5, 1, 1.5, 1, g],
				[-2.5, 1.5, 1.5, 1, 1.5, 1, g], [1.5, 1.5, 1.5, 1, 1.5, 1, g], [-0.5, 0.3, -2.7, 1, 1, 0.3, Color(1, 0.15, 0.2)]]
		_crown = MeshInstance3D.new()
		(_crown as MeshInstance3D).mesh = VoxelLib.build(boxes, MountModels.V)
		(_crown as MeshInstance3D).material_override = VoxelLib.glow_material()
		var head: Node3D = _rig.get_node("Head")
		head.add_child(_crown)
		_crown.position = Vector3(0, (10.0 if MountModels.xmas else 7.5) * MountModels.V, 0)
	elif not on and _crown != null:
		_crown.queue_free()
		_crown = null

## Presents carried (Steal Santa's Presents): a visible, tempting stack.
func set_carry(n: int) -> void:
	if n == _carry_n:
		return
	_carry_n = n
	var d: Dictionary = MountModels.DIMS[info.mount]
	var top: float = d.leg + d.bh
	var wrap := [Color(0.9, 0.1, 0.1), Color(0.1, 0.75, 0.25), Color(1.0, 0.8, 0.1), Color(0.2, 0.5, 1.0)]
	var boxes := []
	for i in mini(n, 6):
		boxes.append([-1.5 + (i % 2) * 0.6 - 0.3, top + i * 3.0, 5.0, 3, 3, 3, wrap[i % 4]])
		boxes.append([-0.3 + (i % 2) * 0.6 - 0.3, top + i * 3.0 - 0.05, 4.95, 0.6, 3.1, 3.1, Color.WHITE])
	_carry.mesh = VoxelLib.build(boxes, MountModels.V)

func lance_y() -> float:
	return global_position.y + lance_h

func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

func _physics_process(delta: float) -> void:
	if dead or joust.frozen: # freeze the tableau behind the match report
		return
	invuln = maxf(invuln - delta, 0.0)
	turbo_t = maxf(turbo_t - delta, 0.0)
	if sim_local:
		if human:
			in_turn = Input.get_axis("turn_left", "turn_right")
			in_throttle = Input.get_axis("brake", "thrust")
			in_flap = Input.is_action_just_pressed("flap")
		_simulate(delta)
		in_flap = false
	else:
		_follow_network(delta)
	_animate(delta)

# ---------------------------------------------------------------- simulation

func _simulate(delta: float) -> void:
	_flap_cd -= delta
	_flap_buffer -= delta
	if in_flap:
		_flap_buffer = FLAP_BUFFER
	var want_flap := _flap_buffer > 0.0 and _flap_cd <= 0.0
	if want_flap:
		_flap_buffer = 0.0

	if grabbed:
		# Held by the troll: dragged down, each flap is a struggle upwards.
		# The server counts flap_count to decide when you break free.
		velocity = Vector3(0.0, -Tuning.GRAB_SINK, 0.0)
		if want_flap:
			_register_flap()
			global_position.y += Tuning.GRAB_STRUGGLE
		_was_grabbed = true
		move_and_slide()
		_clamp_to_arena()
		return
	if _was_grabbed:
		_was_grabbed = false
		velocity = Vector3(0.0, Tuning.GRAB_ESCAPE_VY, 0.0)

	grounded = is_on_floor()
	var turn_k: float = stats.turn
	if grounded:
		# Crisp arcade turning on foot.
		bank = move_toward(bank, 0.0, 6.0 * delta)
		yaw -= in_turn * Tuning.GROUND_TURN * turn_k * delta
	else:
		# In the air you steer by rolling into a bank; yaw rate follows bank,
		# so direction changes carry weight instead of snapping.
		bank = move_toward(bank, in_turn * Tuning.MAX_BANK, Tuning.BANK_RATE * turn_k * delta)
		yaw -= (bank / Tuning.MAX_BANK) * Tuning.AIR_TURN * turn_k * delta
	yaw = wrapf(yaw, -PI, PI)

	var fwd := forward()
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var speed_k: float = float(stats.speed) * (Tuning.TURBO_SPEED if turbo_t > 0.0 else 1.0)
	if grounded:
		var fwd_speed := hv.dot(fwd)
		var lateral := hv - fwd * fwd_speed
		var target := Tuning.RUN_SPEED * speed_k * maxf(in_throttle, 0.0)
		var rate := Tuning.GROUND_ACCEL if target > fwd_speed else Tuning.GROUND_BRAKE
		fwd_speed = move_toward(fwd_speed, target, rate * delta)
		# Sideways momentum bleeds off at a fixed rate = visible skid on landing.
		lateral = lateral.move_toward(Vector3.ZERO, Tuning.SKID_FRICTION * delta)
		hv = fwd * fwd_speed + lateral
	else:
		var speed := hv.length()
		hv = hv.lerp(fwd * speed, 1.0 - exp(-Tuning.AIR_ALIGN * delta))
		hv += fwd * in_throttle * Tuning.AIR_ACCEL * delta
		hv *= 1.0 - Tuning.AIR_DRAG * delta
		hv += _soft_lock() * delta
		var max_speed := Tuning.AIR_MAX_SPEED * speed_k
		if hv.length() > max_speed:
			hv = hv.move_toward(hv.normalized() * max_speed, 20.0 * delta)

	var vy := velocity.y - Tuning.GRAVITY * float(stats.gravity) * delta
	vy = maxf(vy, -Tuning.TERMINAL_FALL)
	if want_flap:
		_register_flap()
		if vy < 0.0:
			vy *= Tuning.FALL_CANCEL
		vy = minf(vy + float(stats.flap) * (Tuning.TURBO_FLAP if turbo_t > 0.0 else 1.0), Tuning.MAX_RISE)
		hv += fwd * Tuning.FLAP_FORWARD_BOOST

	velocity = Vector3(hv.x, vy, hv.z)
	floor_snap_length = 0.0 if vy > 0.0 else 0.3
	move_and_slide()
	_clamp_to_arena()

func _register_flap() -> void:
	_flap_cd = Tuning.FLAP_COOLDOWN
	flap_count = (flap_count + 1) & 255
	_seen_flaps = flap_count
	_wing = 1.0
	Sfx.play("flap", global_position, -6.0)

## Gentle horizontal pull towards a rival we are already closing on. It only
## acts in the horizontal plane: lining up is assisted, height is pure skill.
func _soft_lock() -> Vector3:
	if rival == null or not is_instance_valid(rival) or rival.dead:
		return Vector3.ZERO
	var to := rival.global_position - global_position
	if absf(to.y) > Tuning.SOFT_LOCK_MAX_DY:
		return Vector3.ZERO
	var flat := Vector3(to.x, 0.0, to.z)
	var dist := flat.length()
	if dist > Tuning.SOFT_LOCK_RANGE or dist < 0.3:
		return Vector3.ZERO
	var dir := flat / dist
	if (velocity - rival.velocity).dot(dir) < 1.0:
		return Vector3.ZERO
	return dir * Tuning.SOFT_LOCK_ACCEL * (1.0 - dist / Tuning.SOFT_LOCK_RANGE)

## Energy field: replaces the 2D screen-wrap by bouncing riders back inward.
func _clamp_to_arena() -> void:
	var p := global_position
	var flat := Vector3(p.x, 0.0, p.z)
	var limit := Tuning.ARENA_RADIUS - 1.2
	if flat.length() > limit:
		var n := flat.normalized()
		var vn := velocity.dot(n)
		if vn > 0.0:
			velocity -= n * vn * (1.0 + Tuning.FIELD_BOUNCE)
			velocity -= n * 3.0
			if human:
				joust.arena.flash()
				Sfx.play("field", p, -4.0)
		p.x = n.x * limit
		p.z = n.z * limit
	if p.y > Tuning.ARENA_CEILING:
		p.y = Tuning.ARENA_CEILING
		velocity.y = -absf(velocity.y) * 0.5 - 2.0
	if p.y < 0.3: # the server rules on lava deaths; just don't sink through
		p.y = 0.3
		velocity.y = maxf(velocity.y, 0.0)
	global_position = p

# ------------------------------------------------------------------- network

func get_state() -> Array:
	if sim_local:
		return [global_position, velocity, yaw, bank, 1 if grounded else 0, flap_count]
	return [net_pos, net_vel, net_yaw, net_bank, 1 if grounded else 0, flap_count]

func net_update(pos: Vector3, vel: Vector3, p_yaw: float, p_bank: float, flags: int, flaps: int) -> void:
	net_pos = pos
	net_vel = vel
	net_yaw = p_yaw
	net_bank = p_bank
	grounded = (flags & 1) == 1
	flap_count = flaps & 255

func _follow_network(delta: float) -> void:
	# Dead-reckon the last known state forward, then ease towards it. On a
	# LAN (1-2 ms) this is smoother and far simpler than a snapshot buffer.
	net_pos += net_vel * delta
	if global_position.distance_to(net_pos) > 8.0:
		global_position = net_pos
		reset_physics_interpolation()
	else:
		global_position = global_position.lerp(net_pos, 1.0 - exp(-20.0 * delta))
	velocity = net_vel
	yaw = lerp_angle(yaw, net_yaw, 1.0 - exp(-15.0 * delta))
	bank = lerpf(bank, net_bank, 1.0 - exp(-15.0 * delta))
	if flap_count != _seen_flaps:
		_seen_flaps = flap_count
		_wing = 1.0
		Sfx.play("flap", global_position, -10.0)

# ------------------------------------------------------------------- visuals

func _animate(delta: float) -> void:
	rotation.y = yaw
	_rig.rotation.z = -bank
	_rig.rotation.x = clampf(velocity.y * 0.03, -0.35, 0.35) if not grounded else 0.0
	_rig.visible = invuln <= 0.0 or int(invuln * 14.0) % 2 == 0

	_wing = maxf(_wing - delta * 4.5, 0.0)
	var wing_target := -1.25 if grounded else 0.3 - sin(_wing * PI) * 1.1
	_wing_angle = lerpf(_wing_angle, wing_target, 1.0 - exp(-22.0 * delta))
	_wing_r.rotation.z = _wing_angle
	_wing_l.rotation.z = -_wing_angle

	var leg_target := 0.0
	if grounded:
		var run := Vector2(velocity.x, velocity.z).length()
		_run_phase += run * delta * 1.6
		var swing := sin(_run_phase) * clampf(run / Tuning.RUN_SPEED, 0.0, 1.0) * 0.8
		_leg_l.rotation.x = swing
		_leg_r.rotation.x = -swing
		_neck.rotation.x = sin(_run_phase * 2.0) * 0.06
	else:
		leg_target = -1.0 # tucked back in flight
		_leg_angle = lerpf(_leg_angle, leg_target, 1.0 - exp(-10.0 * delta))
		_leg_l.rotation.x = _leg_angle
		_leg_r.rotation.x = _leg_angle
		_neck.rotation.x = lerpf(_neck.rotation.x, -0.25, 1.0 - exp(-8.0 * delta))
	if grounded:
		_leg_angle = 0.0

	var from := global_position + Vector3.UP * 0.5
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 50.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var ground_y: float = hit.position.y if not hit.is_empty() else 0.0
	_shadow.global_position = Vector3(global_position.x, ground_y + 0.07, global_position.z)
	_shadow.scale = Vector3.ONE * lerpf(1.25, 0.55, clampf((global_position.y - ground_y) / 28.0, 0.0, 1.0))
	_shadow.visible = _rig.visible
	_bubble.visible = shield
	_bubble.rotation.y += 0.05
	if _crown != null:
		_crown.rotation.y += delta * 2.5

	# Lance tip = the "visual ruler": colour is relative to the nearest rival.
	var tip := Color(0.9, 0.95, 1.0)
	if rival != null and is_instance_valid(rival) and not rival.dead:
		var dy := lance_y() - rival.lance_y()
		if dy > Tuning.CLASH_LEVEL:
			tip = Tuning.TIP_ABOVE
		elif dy < -Tuning.CLASH_LEVEL:
			tip = Tuning.TIP_BELOW
		else:
			tip = Tuning.TIP_LEVEL
	_tip_mat.albedo_color = tip
