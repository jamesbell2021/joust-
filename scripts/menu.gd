class_name JoustMenu
extends CanvasLayer
## Title screen, LAN server browser and lobby, drawn over the live
## MenuBackdrop. Left column: title and controls on a translucent panel.
## Right column: the Hall of Fame. Built in code so it stays diff-able.

const SETTINGS := "user://settings.cfg"
const MOUNT_BLURB := ["Ostrich: all-rounder", "Stork: light and agile, gets knocked about", "Buzzard: heavy, hits hard, turns slowly"]

var _root: Control
var _main: Control
var _lobby: Control
var _name_edit: LineEdit
var _mount_opt: OptionButton
var _mount_blurb: Label
var _color_opt: OptionButton
var _server_list: ItemList
var _ip_edit: LineEdit
var _status: Label
var _player_list: ItemList
var _mode_opt: OptionButton
var _map_opt: OptionButton
var _bots_spin: SpinBox
var _xmas_check: CheckBox
var _team_btn: Button
var _start_btn: Button
var _lobby_title: Label
var _lobby_hint: Label
var _brackets_main: CheckButton
var _brackets_lobby: CheckButton
var _fame_grids: Array[GridContainer] = []
var _server_ips: Array = []

func _ready() -> void:
	_load_settings()
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = Ui.theme()
	add_child(_root)
	# Dark fade on the left so the panel reads over the moving arena.
	var fade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.01, 0.06, 0.88))
	grad.set_color(1, Color(0.02, 0.01, 0.06, 0.0))
	grad.add_point(0.45, Color(0.02, 0.01, 0.06, 0.6))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_to = Vector2(1, 0)
	tex.width = 256
	tex.height = 4
	fade.texture = tex
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	fade.offset_right = 760
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(fade)
	_build_main()
	_build_lobby()
	var credit := _label(_root, "3BL_Indie   -   hold TAB in a match for the score table", 15, Color(1, 1, 1, 0.55))
	credit.anchor_left = 1.0
	credit.anchor_right = 1.0
	credit.anchor_top = 1.0
	credit.anchor_bottom = 1.0
	credit.offset_left = -600.0
	credit.offset_right = -30.0
	credit.offset_top = -40.0
	credit.offset_bottom = -14.0
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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
	_refresh_fame()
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

func _label(parent: Control, text: String, font_size: int = 20, color: Color = Ui.CREAM) -> Label:
	var l := Label.new()
	l.text = text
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

func _row(parent: Control, sep: int = 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	parent.add_child(h)
	return h

func _expand(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c

## Left column: big title, subtitle, then a panel to put the controls in.
func _column(title_size: int) -> Array:
	var screen := Control.new()
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(screen)
	var col := VBoxContainer.new()
	col.position = Vector2(44, 18)
	col.custom_minimum_size = Vector2(560, 0)
	col.add_theme_constant_override("separation", 4)
	screen.add_child(col)
	var title := _label(col, "VOXEL JOUST", title_size, Ui.GOLD)
	title.add_theme_font_override("font", Ui.title_font)
	title.add_theme_color_override("font_outline_color", Color(0.25, 0.04, 0.02))
	title.add_theme_constant_override("outline_size", 14)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	title.add_theme_constant_override("shadow_offset_x", 5)
	title.add_theme_constant_override("shadow_offset_y", 6)
	var sub_text := "Happy Christmas from 3BL  -  Christmas mode is on" if Net.christmas_season() else "The higher lance wins"
	var sub := _label(col, sub_text, 20, Color(1.0, 0.55, 0.55) if Net.christmas_season() else Color(1, 1, 1, 0.75))
	sub.add_theme_color_override("font_outline_color", Color.BLACK)
	sub.add_theme_constant_override("outline_size", 6)
	var panel := PanelContainer.new()
	col.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	_build_fame(screen)
	return [screen, box]

## Right column: Hall of Fame panel (one per screen, refreshed together).
func _build_fame(screen: Control) -> void:
	var panel := PanelContainer.new()
	screen.add_child(panel)
	# Anchored to the right edge, so it stays put however wide the screen is.
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -430.0
	panel.offset_right = -40.0
	panel.offset_top = 118.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	var t := _label(box, "HALL OF FAME", 34, Ui.GOLD)
	t.add_theme_font_override("font", Ui.title_font)
	_label(box, "Saved on the host's computer, shared with the lobby", 14, Color(1, 1, 1, 0.5))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	_fame_grids.append(grid)

func _build_main() -> void:
	var c := _column(96)
	_main = c[0]
	var box: VBoxContainer = c[1]

	var r1 := _row(box)
	_label(r1, "Name", 20)
	_name_edit = _expand(LineEdit.new())
	_name_edit.text = Net.my_info.name
	_name_edit.max_length = 14
	_name_edit.text_changed.connect(func(t: String) -> void: Net.my_info.name = t if t.strip_edges() != "" else "Knight")
	r1.add_child(_name_edit)

	var r2 := _row(box)
	_mount_opt = _expand(OptionButton.new())
	for m: Dictionary in Tuning.MOUNTS:
		_mount_opt.add_item(m.name)
	_mount_opt.selected = Net.my_info.mount
	_mount_opt.item_selected.connect(func(i: int) -> void:
		Net.my_info.mount = i
		_mount_blurb.text = MOUNT_BLURB[i])
	r2.add_child(_mount_opt)
	_color_opt = _expand(OptionButton.new())
	for i in Tuning.COLOR_NAMES.size():
		_color_opt.add_icon_item(Ui.swatch(Tuning.COLORS[i]), Tuning.COLOR_NAMES[i])
	_color_opt.selected = Net.my_info.color
	_color_opt.item_selected.connect(func(i: int) -> void: Net.my_info.color = i)
	r2.add_child(_color_opt)
	_mount_blurb = _label(box, MOUNT_BLURB[Net.my_info.mount], 16, Color(1, 1, 1, 0.6))

	var host := _button(box, "HOST A GAME", _on_host)
	Ui.primary(host)
	_label(box, "Playing alone? Host anyway: bots fill the arena.", 15, Color(1, 1, 1, 0.55))

	_label(box, "GAMES ON YOUR NETWORK", 16, Ui.GOLD)
	_server_list = ItemList.new()
	_server_list.custom_minimum_size = Vector2(0, 84)
	_server_list.item_activated.connect(func(_i: int) -> void: _on_join_selected())
	box.add_child(_server_list)
	var r3 := _row(box)
	_button(r3, "JOIN", _on_join_selected)
	_ip_edit = _expand(LineEdit.new())
	_ip_edit.placeholder_text = "or the host's IP, e.g. 192.168.1.20"
	r3.add_child(_ip_edit)
	_button(r3, "JOIN BY IP", func() -> void: _join(_ip_edit.text.strip_edges()))

	var r4 := _row(box)
	_brackets_main = _brackets_toggle(r4)
	r4.add_child(_expand(Control.new()))
	_button(r4, "QUIT", func() -> void: get_tree().quit())
	_status = _label(box, "", 16, Color(1.0, 0.6, 0.3))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _brackets_toggle(parent: Control) -> CheckButton:
	var cb := CheckButton.new()
	cb.text = "Target brackets"
	cb.tooltip_text = "Corner brackets around nearby rivals, coloured by who is higher"
	cb.button_pressed = Hud.show_brackets
	cb.toggled.connect(func(on: bool) -> void:
		Hud.show_brackets = on
		for other in [_brackets_main, _brackets_lobby]:
			if other != null:
				other.set_pressed_no_signal(on)
		_save_settings())
	parent.add_child(cb)
	return cb

func _build_lobby() -> void:
	var c := _column(64)
	_lobby = c[0]
	var box: VBoxContainer = c[1]
	_lobby_title = _label(box, "LOBBY", 28, Ui.GOLD)
	_lobby_title.add_theme_font_override("font", Ui.title_font)
	_player_list = ItemList.new()
	_player_list.custom_minimum_size = Vector2(0, 176)
	_player_list.focus_mode = Control.FOCUS_NONE
	_player_list.max_columns = 2
	_player_list.same_column_width = true
	box.add_child(_player_list)

	var r1 := _row(box)
	_mode_opt = _expand(OptionButton.new())
	for m: String in Net.MODES:
		_mode_opt.add_item(m)
	_mode_opt.item_selected.connect(func(i: int) -> void: Net.set_lobby("mode", i))
	r1.add_child(_mode_opt)
	_map_opt = _expand(OptionButton.new())
	for m: String in Arena.MAP_NAMES:
		_map_opt.add_item(m)
	_map_opt.item_selected.connect(func(i: int) -> void: Net.set_lobby("map", i))
	r1.add_child(_map_opt)

	var r2 := _row(box)
	_label(r2, "Bots fill up to", 18)
	_bots_spin = SpinBox.new()
	_bots_spin.min_value = 1
	_bots_spin.max_value = 24
	_bots_spin.value_changed.connect(func(v: float) -> void:
		if Net.hosting and int(v) != int(Net.lobby.fill):
			Net.set_lobby("fill", int(v)))
	r2.add_child(_bots_spin)
	_label(r2, "riders", 18)
	r2.add_child(_expand(Control.new()))
	_xmas_check = CheckBox.new()
	_xmas_check.text = "Christmas"
	_xmas_check.toggled.connect(func(on: bool) -> void:
		if Net.hosting and on != bool(Net.lobby.xmas):
			Net.set_lobby("xmas", on))
	r2.add_child(_xmas_check)

	var r3 := _row(box)
	_team_btn = _expand(_button(r3, "SWITCH TEAM", func() -> void:
		var me: Variant = Net.players.get(multiplayer.get_unique_id())
		if me != null:
			Net.request_update({"team": 1 - int(me.team)})))
	_brackets_lobby = _brackets_toggle(r3)

	_start_btn = _button(box, "START MATCH", func() -> void: Net.begin_match())
	Ui.primary(_start_btn)
	var r4 := _row(box)
	_button(r4, "LEAVE", func() -> void:
		Net.leave()
		show_main(""))
	_lobby_hint = _expand(_label(r4, "", 16, Color(1, 1, 1, 0.6)))
	_lobby_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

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
		var state := "" if s.get("open", true) else "   (in a match)"
		_server_list.add_item("%s   -   %s   -   %d/%d%s" % [s.get("name", "?"),
				Net.MODES[clampi(int(s.get("mode", 0)), 0, Net.MODES.size() - 1)], int(s.get("players", 0)), int(s.get("max", 20)), state])
		_server_ips.append(ip)
	if _server_ips.is_empty():
		_server_list.add_item("Looking for games on your network...")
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
		var line := "%s  (%s)" % [p.name, Tuning.MOUNTS[p.mount].name]
		if pid == 1:
			line += "  - host"
		var idx := _player_list.add_item(line, Ui.swatch(Tuning.TEAM_COLORS[p.team] if team_mode else Tuning.COLORS[p.color]))
		_player_list.set_item_custom_fg_color(idx, Ui.CREAM)
	var bots := maxi(0, int(Net.lobby.fill) - Net.players.size())
	if bots > 0:
		var idx := _player_list.add_item("+ %d bot%s" % [bots, "" if bots == 1 else "s"])
		_player_list.set_item_custom_fg_color(idx, Color(1, 1, 1, 0.45))
	_mode_opt.selected = int(Net.lobby.mode)
	_mode_opt.disabled = not Net.hosting
	_map_opt.selected = int(Net.lobby.get("map", 0))
	_map_opt.disabled = not Net.hosting
	_bots_spin.set_value_no_signal(int(Net.lobby.fill))
	_bots_spin.editable = Net.hosting
	_xmas_check.set_pressed_no_signal(bool(Net.lobby.xmas) or int(Net.lobby.mode) == 3)
	_xmas_check.disabled = not Net.hosting or int(Net.lobby.mode) == 3
	_team_btn.visible = team_mode
	_start_btn.visible = Net.hosting
	_lobby_hint.text = "%d / %d players. Others on this network see this game automatically." % [Net.players.size(), Net.MAX_PLAYERS] \
			if Net.hosting else "Waiting for the host to start..."
	_refresh_fame()

func _refresh_fame() -> void:
	var rows := Net.leaderboard_rows()
	for grid in _fame_grids:
		for child in grid.get_children():
			child.queue_free()
		if rows.is_empty():
			grid.columns = 1
			_label(grid, "No matches yet. Win one to get your name up here.", 17, Color(1, 1, 1, 0.7))
			continue
		grid.columns = 4
		for head in ["", "KNIGHT", "WINS", "BEST"]:
			_label(grid, head, 14, Color(1, 1, 1, 0.5))
		for i in mini(rows.size(), 8):
			var e: Dictionary = rows[i]
			var medal: Color = [Ui.GOLD, Color(0.85, 0.87, 0.92), Color(0.85, 0.55, 0.3)][i] if i < 3 else Color(1, 1, 1, 0.6)
			_label(grid, "%d." % (i + 1), 20, medal)
			_label(grid, str(e.name), 20, Ui.CREAM)
			_label(grid, str(e.wins), 20, Ui.CREAM)
			_label(grid, str(e.best), 20, Color(1, 1, 1, 0.75))

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		Net.my_info.name = str(cfg.get_value("player", "name", "Knight"))
		Net.my_info.mount = clampi(int(cfg.get_value("player", "mount", 0)), 0, 2)
		Net.my_info.color = clampi(int(cfg.get_value("player", "color", 0)), 0, 19)
		Hud.show_brackets = bool(cfg.get_value("options", "brackets", true))

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", Net.my_info.name)
	cfg.set_value("player", "mount", Net.my_info.mount)
	cfg.set_value("player", "color", Net.my_info.color)
	cfg.set_value("options", "brackets", Hud.show_brackets)
	cfg.save(SETTINGS)
