class_name Santa
extends Node3D
## Santa's sleigh for "Steal Santa's Presents". He flies a fixed looping
## circuit, so his position is a pure function of one replicated number (t):
## every peer animates him identically with no per-frame sync at all.

var t := 0.0
var _flash := 0.0
var _jingle := 0.0
## Menu backdrop: no sleigh bells over the menu music.
var quiet := false

static func path(p_t: float) -> Vector3:
	var r := Tuning.ARENA_RADIUS * (0.56 + 0.2 * sin(p_t * 3.0))
	return Vector3(cos(p_t) * r, 25.0 + 9.0 * sin(p_t * 2.0 + 1.0), sin(p_t) * r)

func _ready() -> void:
	var red := Color(0.85, 0.06, 0.08)
	var white := Color(0.97, 0.97, 0.95)
	var gold := Color(1.0, 0.8, 0.15)
	var brown := Color(0.5, 0.3, 0.14)
	var b := [
		# Sleigh hull, curled prow and gold runners.
		[-3, 0, -4, 6, 3, 9, red], [-3, 3, 3, 6, 2, 2, red], [-3, 1, -6, 6, 3, 2, red.darkened(0.2)],
		[-3.2, 2.8, -4, 6.4, 0.5, 9, gold], [-3, -1.5, -7, 1, 1, 14, gold], [2, -1.5, -7, 1, 1, 14, gold],
		[-3, -1.5, -8, 1, 3, 1, gold], [2, -1.5, -8, 1, 3, 1, gold],
		# Santa.
		[-2, 3, -3, 4, 4, 3, red], [-2, 4, -3.4, 4, 1, 0.5, Color(0.05, 0.05, 0.05)], [-1.5, 7, -2.5, 3, 3, 3, Color(1.0, 0.8, 0.68)],
		[-1.5, 6, -3.2, 3, 2.2, 1, white], [-2, 9.5, -3, 4, 1, 4, white], [-1.5, 10.5, -2.5, 3, 2, 3, red], [-0.5, 12, 0, 2, 1, 2, red],
		[-0.5, 11.5, 2, 1.5, 1.5, 1.5, white],
		# Sack, bulging with presents.
		[-2.5, 3, 0.5, 5, 5, 4, Color(0.2, 0.5, 0.2)], [-2, 8, 1, 4, 2, 3, Color(0.2, 0.5, 0.2)],
		[-1.5, 9.5, 1.5, 2, 2, 2, gold], [0.5, 9.5, 1.2, 2, 2, 2, Color(0.2, 0.5, 1.0)],
	]
	# Two reindeer on gold reins.
	for i in 2:
		var z := -14.0 - i * 8.0
		b.append_array([[-1.5, 1, z, 3, 3, 6, brown], [-1, 3, z - 2, 2, 4, 2, brown], [-1, 6, z - 4, 2, 2, 4, brown.lightened(0.1)],
				[-1.5, -2, z, 1, 3, 1, brown.darkened(0.3)], [0.5, -2, z, 1, 3, 1, brown.darkened(0.3)],
				[-1.5, -2, z + 5, 1, 3, 1, brown.darkened(0.3)], [0.5, -2, z + 5, 1, 3, 1, brown.darkened(0.3)],
				[-2.5, 8, z - 2, 1, 3, 1, Color(0.85, 0.8, 0.65)], [1.5, 8, z - 2, 1, 3, 1, Color(0.85, 0.8, 0.65)],
				[-0.2, 2.5, z + 6, 0.4, 0.4, 2.5, gold]])
	var mi := MeshInstance3D.new()
	mi.mesh = VoxelLib.build(b, 0.22)
	mi.material_override = VoxelLib.rider_material()
	add_child(mi)
	var nose := MeshInstance3D.new() # Rudolph
	nose.mesh = VoxelLib.build([[-0.5, 6.3, -27, 1, 1, 1, Color(1.0, 0.1, 0.1)]], 0.22)
	nose.material_override = VoxelLib.glow_material()
	add_child(nose)
	position = path(0.0)

func hit_flash() -> void:
	_flash = 1.0

func _physics_process(delta: float) -> void:
	position = path(t)
	look_at(path(t + 0.05), Vector3.UP)
	# A wobble after every hit sells the impact.
	_flash = maxf(_flash - delta * 2.5, 0.0)
	rotate_object_local(Vector3.FORWARD, sin(_flash * 20.0) * 0.4 * _flash)
	_jingle -= delta
	if _jingle <= 0.0 and not quiet:
		_jingle = 2.2
		Sfx.play("jingle", position, -2.0)
