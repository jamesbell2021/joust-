extends SceneTree
## One-off tool: writes the input actions into project.godot so they show up
## in Project Settings > Input Map. Run:
##   godot --headless --path . -s tools/gen_input.gd

func _init() -> void:
	var defs := {
		"turn_left": [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"turn_right": [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"thrust": [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)],
		"brake": [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)],
		"scoreboard": [_key(KEY_TAB), _btn(JOY_BUTTON_BACK)],
		"flap": [_key(KEY_SPACE), _btn(JOY_BUTTON_A), _btn(JOY_BUTTON_RIGHT_SHOULDER), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)],
	}
	for action: String in defs:
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.25, "events": defs[action]})
	ProjectSettings.save()
	quit()

func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e

func _btn(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e

func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e
