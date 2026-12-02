class_name JoustMenu
extends CanvasLayer
## Title screen, LAN server browser and lobby. Built in code so the whole
## project is diff-able text; restyle by editing _build_* or swapping in a scene.

const SETTINGS := "user://settings.cfg"

var _root: Control
var _main: Control
var _lobby: Control
var _name_edit: LineEdit
var _mount_opt: OptionButton
var _color_opt: OptionButton
var _server_list: ItemList
var _ip_edit: LineEdit
var _status: Label
var _player_list: ItemList
var _mode_opt: OptionButton
var _bots_spin: SpinBox
var _xmas_check: CheckBox
var _fame: Label
var _main_fame: Label
var _team_btn: Button
var _start_btn: Button
var _lobby_title: Label
var _lobby_hint: Label
var _server_ips: Array = []

func _ready() -> void:
	_load_settings()
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var theme := Theme.new()
	theme.default_font_size = 20
	_root.theme = theme
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.03, 0.11)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	_build_main()
	_build_lobby()
	Net.lobby_changed.connect(_refresh_lobby)
	Net.servers_changed.connect(_refresh_servers)
	show_main("")

func hide_all() -> void:
	visible = false

func show_main(message: String) -> void:
	visible = true
	_main.visible = true
	_lobby.visible = false
	_status.text = message
	if message == "" and not Net.discovery_ok:
		_status.text = "LAN discovery port %d is busy on this PC - use Join by IP." % Net.BEACON_PORT
	_refresh_servers()
	_main_fame.text = _fame_text(5)
	Sfx.set_music("menu")
	_name_edit.grab_focus()

func show_lobby() -> void:
	visible = true
	_main.visible = false
	_lobby.visible = true
	_refresh_lobby()
	Sfx.set_music("menu")
	_start_btn.grab_focus()

# --------------------------------------------------------------------- build

func _panel() -> Array:
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(centre)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(600, 0)
	box.add_theme_constant_override("separation", 7)
	centre.add_child(box)
	return [centre, box]

func _label(parent: Control, text: String, font_size: int = 20, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l

func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(func() -> void:
		Sfx.play("ui")
		action.call())
	parent.add_child(b)
	return b

func _row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	return h

func _build_main() -> void:
	var p := _panel()
	_main = p[0]
	var box: VBoxContainer = p[1]
	_label(box, "VOXEL JOUST", 56, Color(1.0, 0.8, 0.15))
	_label(box, "the higher lance wins", 18, Color(1, 1, 1, 0.6))

	var r1 := _row(box)
	_label(r1, "Name")
	_name_edit = LineEdit.new()
	_name_edit.text = Net.my_info.name
	_name_edit.max_length = 14
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(t: String) -> void: Net.my_info.name = t if t.strip_edges() != "" else "Knight")
	r1.add_child(_name_edit)

	var r2 := _row(box)
	_mount_opt = OptionButton.new()
	for m: Dictionary in Tuning.MOUNTS:
		_mount_opt.add_item(m.name)
	_mount_opt.selected = Net.my_info.mount
	_mount_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mount_opt.item_selected.connect(func(i: int) -> void: Net.my_info.mount = i)
	r2.add_child(_mount_opt)
	_color_opt = OptionButton.new()
	for c: String in Tuning.COLOR_NAMES:
		_color_opt.add_item(c)
	_color_opt.selected = Net.my_info.color
	_color_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_opt.item_selected.connect(func(i: int) -> void: Net.my_info.color = i)
	r2.add_child(_color_opt)
	_label(box, "Ostrich: balanced   Stork: light, agile   Buzzard: heavy, big knockback", 14, Color(1, 1, 1, 0.5))

	_button(box, "HOST GAME  (also solo practice with bots)", _on_host)
	_label(box, "LAN games", 18, Color(1, 1, 1, 0.7))
	_server_list = ItemList.new()
	_server_list.custom_minimum_size = Vector2(0, 96)
	_server_list.item_activated.connect(func(_i: int) -> void: _on_join_selected())
	box.add_child(_server_list)
	_button(box, "JOIN SELECTED", _on_join_selected)
	var r3 := _row(box)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "or type host IP, e.g. 192.168.1.20"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r3.add_child(_ip_edit)
	_button(r3, "JOIN BY IP", func() -> void: _join(_ip_edit.text.strip_edges()))
	_status = _label(box, "", 16, Color(1.0, 0.6, 0.3))
	_main_fame = _label(box, "", 14, Color(1.0, 0.85, 0.4))
	_button(box, "QUIT", func() -> void: get_tree().quit())

func _build_lobby() -> void:
	var p := _panel()
	_lobby = p[0]
	var box: VBoxContainer = p[1]
	_lobby_title = _label(box, "LOBBY", 40, Color(1.0, 0.8, 0.15))
	_player_list = ItemList.new()
	_player_list.custom_minimum_size = Vector2(0, 190)
	_player_list.focus_mode = Control.FOCUS_NONE
	box.add_child(_player_list)

	var r1 := _row(box)
	_label(r1, "Mode")
	_mode_opt = OptionButton.new()
	for m: String in Net.MODES:
		_mode_opt.add_item(m)
	_mode_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_opt.item_selected.connect(func(i: int) -> void: Net.set_lobby("mode", i))
	r1.add_child(_mode_opt)
	var r2 := _row(box)
	_label(r2, "Bots fill the arena up to")
	_bots_spin = SpinBox.new()
	_bots_spin.min_value = 1
	_bots_spin.max_value = 24
	_bots_spin.value_changed.connect(func(v: float) -> void:
		if Net.hosting and int(v) != int(Net.lobby.fill):
			Net.set_lobby("fill", int(v)))
	r2.add_child(_bots_spin)
	_label(r2, "riders")
	_xmas_check = CheckBox.new()
	_xmas_check.text = "Christmas theme"
	_xmas_check.toggled.connect(func(on: bool) -> void:
		if Net.hosting and on != bool(Net.lobby.xmas):
			Net.set_lobby("xmas", on))
	r2.add_child(_xmas_check)

	_team_btn = _button(box, "SWITCH TEAM", func() -> void:
		var me: Variant = Net.players.get(multiplayer.get_unique_id())
		if me != null:
			Net.request_update({"team": 1 - int(me.team)}))
	_start_btn = _button(box, "START MATCH", func() -> void: Net.begin_match())
	_lobby_hint = _label(box, "", 16, Color(1, 1, 1, 0.6))
	_fame = _label(box, "", 14, Color(1.0, 0.85, 0.4))
	_button(box, "LEAVE", func() -> void:
		Net.leave()
		show_main(""))

# ------------------------------------------------------------------- actions

func _on_host() -> void:
	_save_settings()
	var err := Net.host()
	if err != OK:
		_status.text = "Could not host: port %d is in use (is another host running on this PC?)" % Net.GAME_PORT
		return
	show_lobby()

func _on_join_selected() -> void:
	var sel := _server_list.get_selected_items()
	if sel.size() > 0 and sel[0] < _server_ips.size():
		_join(_server_ips[sel[0]])
	elif _server_ips.size() == 1:
		_join(_server_ips[0])

func _join(ip: String) -> void:
	if ip == "":
		return
	_save_settings()
	_status.text = "Connecting to %s ..." % ip
	if Net.join(ip) != OK:
		_status.text = "Could not start a connection to %s" % ip

func _refresh_servers() -> void:
	if _server_list == null:
		return
	_server_list.clear()
	_server_ips.clear()
	for ip: String in Net.servers:
		var s: Dictionary = Net.servers[ip]
		var state := "" if s.get("open", true) else "  [in match]"
		_server_list.add_item("%s   -   %s   -   %d/%d   -   %s%s" % [s.get("name", "?"),
				Net.MODES[clampi(int(s.get("mode", 0)), 0, 3)], int(s.get("players", 0)), int(s.get("max", 20)), ip, state])
		_server_ips.append(ip)
	if _server_ips.is_empty():
		_server_list.add_item("Searching the local network ...")
		_server_list.set_item_disabled(0, true)

func _refresh_lobby() -> void:
	if _lobby == null:
		return
	# First lobby sync after connecting is what moves a client into the lobby.
	if Net.online and not Net.in_match and _main.visible and Net.players.has(multiplayer.get_unique_id()):
		show_lobby()
		return
	var team_mode := int(Net.lobby.mode) == 1
	_lobby_title.text = str(Net.lobby.name)
	_player_list.clear()
	for pid: int in Net.players:
		var p: Dictionary = Net.players[pid]
		var line := "%s   -   %s   -   %s" % [p.name, Tuning.MOUNTS[p.mount].name, Tuning.COLOR_NAMES[p.color]]
		if team_mode:
			line += "   -   %s team" % Tuning.TEAM_NAMES[p.team]
		if pid == 1:
			line += "   (host)"
		var idx := _player_list.add_item(line)
		_player_list.set_item_custom_fg_color(idx, Tuning.TEAM_COLORS[p.team] if team_mode else Tuning.COLORS[p.color])
	_mode_opt.selected = int(Net.lobby.mode)
	_mode_opt.disabled = not Net.hosting
	_bots_spin.set_value_no_signal(int(Net.lobby.fill))
	_bots_spin.editable = Net.hosting
	_xmas_check.set_pressed_no_signal(bool(Net.lobby.xmas) or int(Net.lobby.mode) == 3)
	_xmas_check.disabled = not Net.hosting or int(Net.lobby.mode) == 3
	_fame.text = _fame_text(6)
	_team_btn.visible = team_mode
	_start_btn.visible = Net.hosting
	_lobby_hint.text = "%d / %d players  -  others on this network will see this game automatically" % [Net.players.size(), Net.MAX_PLAYERS] \
			if Net.hosting else "Waiting for the host to start ..."

func _fame_text(count: int) -> String:
	var rows := Net.leaderboard_rows()
	if rows.is_empty():
		return "HALL OF FAME  -  no matches recorded yet"
	var lines := ["HALL OF FAME"]
	for i in mini(count, rows.size()):
		var e: Dictionary = rows[i]
		lines.append("%d.  %s   %d win%s   %d pts   %d KOs   best %d" % [i + 1, e.name, e.wins, "" if e.wins == 1 else "s", e.score, e.kos, e.best])
	return "\n".join(lines)

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		Net.my_info.name = str(cfg.get_value("player", "name", "Knight"))
		Net.my_info.mount = clampi(int(cfg.get_value("player", "mount", 0)), 0, 2)
		Net.my_info.color = clampi(int(cfg.get_value("player", "color", 0)), 0, 19)

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", Net.my_info.name)
	cfg.set_value("player", "mount", Net.my_info.mount)
	cfg.set_value("player", "color", Net.my_info.color)
	cfg.save(SETTINGS)
