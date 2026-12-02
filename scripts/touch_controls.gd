class_name TouchControls
extends Control
## Phone controls, shown only on touch screens (or with the --touch dev flag).
##   Left half  : floating thumbstick - appears wherever the thumb lands.
##                Left/right banks, up/down is speed.
##   Right half : tap ANYWHERE to flap. A big target zone, because flapping
##                is the one input you hammer constantly.
## Both feed the normal input actions, so Rider needs no mobile-specific code.

const STICK_RADIUS := 90.0
const DEAD := 0.15

var _stick_id := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _flap_touches := {}
var _flap_flash := 0.0
var _release_ticks := 0

static func wanted() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") \
			or "--touch" in OS.get_cmdline_user_args()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _exit_tree() -> void:
	for action in ["turn_left", "turn_right", "thrust", "brake", "flap"]:
		Input.action_release(action)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		var p := _to_local(t.position)
		if t.pressed and _trophy_rect().has_point(p):
			Hud.table_touch = not Hud.table_touch
			return
		if t.pressed:
			if p.x < size.x * 0.45 and _stick_id == -1:
				_stick_id = t.index
				_stick_origin = p
				_stick_pos = p
			elif p.x >= size.x * 0.45:
				_flap_touches[t.index] = true
				_flap()
		else:
			if t.index == _stick_id:
				_stick_id = -1
				_apply_stick(Vector2.ZERO)
			_flap_touches.erase(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _stick_id:
			_stick_pos = _to_local(d.position)
			var v := (_stick_pos - _stick_origin) / STICK_RADIUS
			if v.length() > 1.0:
				# Drag past the rim and the stick follows the thumb.
				_stick_origin = _stick_pos - v.normalized() * STICK_RADIUS
				v = v.normalized()
			_apply_stick(v)

func _trophy_rect() -> Rect2:
	return Rect2(Vector2(14, 56), Vector2(64, 64))

func _to_local(screen_pos: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * screen_pos

func _flap() -> void:
	# Press now, release after two PHYSICS ticks. Releasing on the next render
	# frame can beat the physics step on fast screens, and the tap is lost.
	Input.action_release("flap")
	Input.action_press("flap")
	_release_ticks = 2
	_flap_flash = 1.0

func _apply_stick(v: Vector2) -> void:
	var x := 0.0 if absf(v.x) < DEAD else v.x
	var y := 0.0 if absf(v.y) < DEAD else v.y
	_set_axis("turn_left", "turn_right", x)
	_set_axis("thrust", "brake", y) # screen up (negative y) = thrust

func _set_axis(neg: String, pos: String, value: float) -> void:
	if value < 0.0:
		Input.action_press(neg, -value)
		Input.action_release(pos)
	elif value > 0.0:
		Input.action_press(pos, value)
		Input.action_release(neg)
	else:
		Input.action_release(neg)
		Input.action_release(pos)

func _physics_process(_delta: float) -> void:
	if _release_ticks > 0:
		_release_ticks -= 1
		if _release_ticks == 0:
			Input.action_release("flap")

func _process(delta: float) -> void:
	_flap_flash = maxf(_flap_flash - delta * 5.0, 0.0)
	queue_redraw()

func _draw() -> void:
	var ring := Color(1, 1, 1, 0.22)
	var fill := Color(1, 1, 1, 0.35)
	if _stick_id != -1:
		draw_arc(_stick_origin, STICK_RADIUS, 0, TAU, 48, ring, 4.0)
		draw_circle(_stick_pos, 38.0, fill)
	else:
		# Resting hint where the thumb naturally sits.
		var home := Vector2(size.x * 0.14, size.y * 0.72)
		draw_arc(home, STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.12), 3.0)
		draw_circle(home, 34.0, Color(1, 1, 1, 0.12))
	var btn := Vector2(size.x * 0.86, size.y * 0.72)
	var r := 70.0 + 10.0 * _flap_flash
	draw_circle(btn, r, Color(1.0, 0.8, 0.2, 0.16 + 0.3 * _flap_flash))
	draw_arc(btn, r, 0, TAU, 48, Color(1.0, 0.8, 0.2, 0.5), 4.0)
	var tr := _trophy_rect()
	draw_style_box(Ui.box(Color(0, 0, 0, 0.35), Color(1.0, 0.8, 0.2, 0.6 if Hud.table_touch else 0.3), 2, 10), tr)
	var c := tr.get_center()
	draw_rect(Rect2(c + Vector2(-11, -16), Vector2(22, 16)), Ui.GOLD) # trophy cup
	draw_rect(Rect2(c + Vector2(-3, 0), Vector2(6, 8)), Ui.GOLD)
	draw_rect(Rect2(c + Vector2(-10, 8), Vector2(20, 5)), Ui.GOLD)
	var font := Ui.font
	draw_string(font, btn + Vector2(-60, 9), "FLAP", HORIZONTAL_ALIGNMENT_CENTER, 120, 26, Color(1, 1, 1, 0.8))
