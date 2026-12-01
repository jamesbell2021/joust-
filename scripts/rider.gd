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
	add_child(_rig)
	_neck = _rig.get_node("Neck")
	_wing_l = _rig.get_node("WingL")
	_wing_r = _rig.get_node("WingR")
	_leg_l = _rig.get_node("LegL")
	_leg_r = _rig.get_node("LegR")
	_tip_mat = StandardMaterial3D.new()
	_tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	(_rig.get_node("Tip") as MeshInstance3D).material_override = _tip_mat

func lance_y() -> float:
	return global_position.y + lance_h

func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

func _physics_process(delta: float) -> void:
	if dead or joust.over: # freeze the tableau behind the results screen
		return
	invuln = maxf(invuln - delta, 0.0)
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
	var want_flap := in_flap and _flap_cd <= 0.0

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
	var speed_k: float = stats.speed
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
		vy = minf(vy + float(stats.flap), Tuning.MAX_RISE)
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
