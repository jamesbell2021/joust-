class_name MenuBackdrop
extends Node3D
## Living background for the menu and lobby: a real arena (alternating
## between the maps), knights circling on flapping mounts, Santa at
## Christmas, and a slow orbiting camera. Purely visual: no physics, no network.

static var _next_map := 0

var _flyers: Array = []
var _santa: Santa
var _cam: Camera3D
var _orbit := 0.0
var _t := 0.0

func _ready() -> void:
	# Moved every rendered frame, so no physics interpolation anywhere in here.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var xmas := Net.christmas_season()
	MountModels.xmas = xmas
	var arena := Arena.new()
	add_child(arena)
	arena.build(1234 + _next_map, xmas, _next_map)
	_next_map = (_next_map + 1) % Arena.MAP_NAMES.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 9:
		var c: Color = Tuning.COLORS[(i * 3) % Tuning.COLORS.size()]
		var rig := MountModels.build_rig(i % 3, c, Color(0.98, 0.96, 0.9), Color(0.82, 0.84, 0.9))
		add_child(rig)
		_flyers.append({"rig": rig, "r": rng.randf_range(14.0, 46.0), "h": rng.randf_range(9.0, 34.0),
				"w": rng.randf_range(0.18, 0.4) * (1.0 if i % 2 == 0 else -1.0), "a": rng.randf() * TAU,
				"bob": rng.randf() * TAU})
	if xmas:
		_santa = Santa.new()
		_santa.quiet = true
		add_child(_santa)
	_cam = Camera3D.new()
	_cam.fov = 70.0
	_cam.far = 400.0
	add_child(_cam)
	_cam.make_current()
	Sfx.listener = _cam

func _process(delta: float) -> void:
	_t += delta
	_orbit += delta * 0.05
	_cam.position = Vector3(sin(_orbit) * 58.0, 24.0 + sin(_t * 0.2) * 3.0, cos(_orbit) * 58.0)
	_cam.look_at(Vector3(0, 15, 0))
	for f: Dictionary in _flyers:
		f.a += f.w * delta
		var rig: Node3D = f.rig
		var p := Vector3(cos(f.a) * f.r, f.h + sin(_t * 1.3 + f.bob) * 1.5, sin(f.a) * f.r)
		var tangent := Vector3(-sin(f.a), 0, cos(f.a)) * signf(f.w)
		rig.position = p
		rig.look_at(p + tangent, Vector3.UP)
		rig.rotate_object_local(Vector3.FORWARD, -0.35 * signf(f.w)) # lean into the turn
		var flap := sin(_t * 9.0 + f.bob)
		rig.get_node("WingR").rotation.z = 0.2 - flap * 0.9
		rig.get_node("WingL").rotation.z = -(0.2 - flap * 0.9)
		rig.get_node("LegL").rotation.x = -1.0
		rig.get_node("LegR").rotation.x = -1.0
	if _santa != null:
		_santa.t += Tuning.SANTA_SPEED * delta
