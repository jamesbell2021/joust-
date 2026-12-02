extends Node
## Root: swaps between the menu/lobby and a running match.
##
## Dev flags (after `--` on the command line), handy for headless LAN tests:
##   --autohost [--mode=N] [--bots=N] [--wait-players=N]   host and auto-start
##   --autojoin=IP                                         join and wait
##   --quit-after=SECONDS  --log                           exit / print state
##   --autopilot  --shot=PATH_PREFIX                       AI flies the local rider / save a PNG every 3 s

var menu: JoustMenu
var joust: JoustMatch
var backdrop: MenuBackdrop
var _args := {}
var _autostart_pending := false
var _log_t := 0.0
var _shot_t := 4.0
var _shot_n := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	AIBrain.debug_low = _args.has("test-low")
	AIBrain.debug_autopilot = _args.has("autopilot")
	_show_backdrop()
	menu = JoustMenu.new()
	add_child(menu)
	Net.match_start.connect(_on_match_start)
	Net.match_end.connect(_on_match_end)
	Net.disconnected.connect(_on_disconnected)

	if _args.has("autohost"):
		Net.my_info.name = "Host"
		if Net.host() == OK:
			Net.lobby.mode = int(_args.get("mode", "0"))
			Net.lobby.fill = int(_args.get("bots", "0")) + int(_args.get("wait-players", "1"))
			# Christmas follows the clock unless a test forces it either way.
			if _args.has("xmas") or _args.has("noxmas"):
				Net.lobby.xmas = _args.has("xmas")
			Net.lobby.map = int(_args.get("map", "0"))
			_autostart_pending = true
			menu.show_lobby()
		else:
			print("AUTOHOST FAILED")
	elif _args.has("autojoin"):
		Net.my_info.name = "Client%d" % (randi() % 100)
		Net.my_info.color = randi() % 20
		Net.join(_args.autojoin)
	if _args.has("quit-after"):
		get_tree().create_timer(float(_args["quit-after"]), true, false, true).timeout.connect(get_tree().quit)

func _process(delta: float) -> void:
	if _autostart_pending and Net.players.size() >= int(_args.get("wait-players", "1")):
		_autostart_pending = false
		get_tree().create_timer(0.5).timeout.connect(Net.begin_match)
	if _args.has("shot"):
		_shot_t -= delta
		if _shot_t <= 0.0:
			_shot_t = 3.0
			get_viewport().get_texture().get_image().save_png("%s%d.png" % [_args.shot, _shot_n])
			_shot_n += 1
	if _args.has("log"):
		_log_t -= delta
		if _log_t <= 0.0:
			_log_t = 1.0
			if joust != null:
				joust.debug_print()
			else:
				print("[MENU] online=%s players=%d servers=%s music=%s" % [Net.online, Net.players.size(), Net.servers.keys(), Sfx._track if Sfx._music and Sfx._music.playing else "-"])

func _notification(what: int) -> void:
	# Android back button / gesture: leave the match, or quit from the menu.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if joust != null:
			_leave_match()
		else:
			get_tree().quit()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and joust != null:
		_leave_match()

func _leave_match() -> void:
	# Host leaving ends the match for everyone; a client just drops out.
	if Net.hosting:
		Net.finish_match()
	else:
		Net.leave()
		_on_disconnected("")

func _show_backdrop() -> void:
	if backdrop == null:
		backdrop = MenuBackdrop.new()
		add_child(backdrop)

func _hide_backdrop() -> void:
	if backdrop != null:
		backdrop.queue_free()
		backdrop = null

func _on_match_start(config: Dictionary) -> void:
	_free_match()
	_hide_backdrop()
	menu.hide_all()
	joust = JoustMatch.new()
	joust.name = "Match"
	joust.config = config
	add_child(joust)

func _on_match_end() -> void:
	_free_match()
	_show_backdrop()
	menu.show_lobby()

func _on_disconnected(reason: String) -> void:
	_free_match()
	_show_backdrop()
	menu.show_main(reason)

func _free_match() -> void:
	Engine.time_scale = 1.0
	if joust != null:
		remove_child(joust)
		joust.queue_free()
		joust = null
