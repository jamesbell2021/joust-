class_name TrollHand
extends Node3D
## Lava Troll: punishes hugging the lava. Server runs the state machine;
## clients only ease towards the replicated transform and curl the fingers.

enum { IDLE, RISING, HOLD, RETREAT }

var state := IDLE
var enabled := true
var target_id := -1
var net_pos := Vector3(0, -Tuning.HAND_DEPTH, 0)

var _cooldown := 6.0
var _timer := 0.0
var _grab_flaps := 0
var _low_time := {}
var _fingers: Array = []
var _curl := 0.0
var _last_state := IDLE

func _ready() -> void:
	position = net_pos
	visible = enabled
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rock := Color(0.32, 0.07, 0.04)
	var s := 0.45
	var boxes := [[-1.5, -24, -1.5, 3, 23, 3, rock], [-2.5, -1.5, -2.0, 5, 1.5, 4, rock.lightened(0.08)]]
	for i in 10:
		boxes.append([rng.randf_range(-2.0, 1.0), rng.randf_range(-22, -3), rng.randf_range(-2.0, 1.0), 1, 2, 1,
				VoxelLib.jitter(rock, 0.3, rng)])
	var arm := MeshInstance3D.new()
	arm.mesh = VoxelLib.build(boxes, s)
	arm.material_override = VoxelLib.lit_material()
	add_child(arm)
	var glow := MeshInstance3D.new()
	glow.mesh = VoxelLib.build([[-1.0, -1.7, -1.0, 2, 0.3, 2, Color(1.0, 0.5, 0.1)],
			[-1.7, -14, -0.5, 0.3, 9, 1, Color(1.0, 0.4, 0.05)], [1.4, -20, -0.5, 0.3, 8, 1, Color(1.0, 0.4, 0.05)]], s)
	glow.material_override = VoxelLib.glow_material()
	add_child(glow)
	# Three fingers on the front edge, two "thumbs" on the back, curling inward.
	for f in [[-2.0, -2.0, 1.0], [-0.5, -2.0, 1.0], [1.0, -2.0, 1.0], [-1.5, 1.0, -1.0], [0.5, 1.0, -1.0]]:
		var finger := MeshInstance3D.new()
		finger.mesh = VoxelLib.build([[0, 0, 0, 1, 2.5, 1, rock.lightened(0.12)], [0.1, 2.5, 0.1, 0.8, 2, 0.8, rock],
				[0.2, 4.5, 0.2, 0.6, 0.6, 0.6, Color(0.9, 0.85, 0.7)]], s)
		finger.material_override = VoxelLib.lit_material()
		finger.position = Vector3(f[0], 0, f[1]) * s
		finger.set_meta("dir", f[2])
		add_child(finger)
		_fingers.append(finger)

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		position = position.lerp(net_pos, 1.0 - exp(-18.0 * delta))
	if state != _last_state:
		if state == RISING:
			Sfx.play("troll", position + Vector3.UP * 8.0)
		_last_state = state
	_curl = lerpf(_curl, 1.0 if state == HOLD else 0.0, 1.0 - exp(-14.0 * delta))
	for finger: Node3D in _fingers:
		finger.rotation.x = float(finger.get_meta("dir")) * lerpf(-0.45, 0.95, _curl)

func server_tick(delta: float, joust: JoustMatch) -> void:
	if not enabled:
		return
	# Track how long each rider has loitered in the danger band.
	for r: Rider in joust.riders.values():
		if r.global_position.y < Tuning.HAND_TRIGGER_Y and not r.dead:
			_low_time[r.id] = float(_low_time.get(r.id, 0.0)) + delta
		else:
			_low_time.erase(r.id)
	var target: Rider = joust.riders.get(target_id)
	match state:
		IDLE:
			_cooldown -= delta
			if _cooldown <= 0.0:
				for rid in _low_time:
					if _low_time[rid] > 0.5 and joust.riders.has(rid) and joust.riders[rid].invuln <= 0.0:
						target_id = rid
						var tp: Vector3 = joust.riders[rid].global_position
						position = Vector3(tp.x, -Tuning.HAND_DEPTH, tp.z)
						reset_physics_interpolation()
						state = RISING
						_timer = 0.0
						break
		RISING:
			_timer += delta
			if target == null or target.dead or _timer > 2.5:
				state = RETREAT
				return
			var tp := target.global_position
			var flat := Vector2(position.x, position.z).move_toward(Vector2(tp.x, tp.z), 8.0 * delta)
			var y := move_toward(position.y, minf(tp.y - 0.3, Tuning.HAND_MAX_Y), 10.0 * delta)
			position = Vector3(flat.x, y, flat.y)
			if flat.distance_to(Vector2(tp.x, tp.z)) < 1.5 and tp.y - position.y < 1.2:
				state = HOLD
				_grab_flaps = target.flap_count
		HOLD:
			if target == null or target.dead:
				state = RETREAT
				return
			position = target.global_position - Vector3(0, 0.2, 0)
			if ((target.flap_count - _grab_flaps) & 255) >= Tuning.GRAB_ESCAPE_FLAPS:
				state = RETREAT
		RETREAT:
			target_id = -1
			position.y = move_toward(position.y, -Tuning.HAND_DEPTH, 9.0 * delta)
			if position.y <= -Tuning.HAND_DEPTH + 0.01:
				state = IDLE
				_cooldown = randf_range(4.0, 8.0)
