extends Node
## Autoload. Owns the ENet session, the lobby roster and zero-config LAN
## discovery. Topology is a listen-server: the host is peer 1 and also plays.
##
## Discovery: the host broadcasts a small JSON beacon over UDP once a second
## on BEACON_PORT; menus listen on that port and list whatever they hear.

signal lobby_changed
signal servers_changed
signal match_start(config: Dictionary)
signal match_end
signal disconnected(reason: String)
signal peer_left(peer_id: int)

const GAME_PORT := 7778
const BEACON_PORT := 7777
const MAX_PLAYERS := 20
const BEACON_ID := "voxel-joust"
const MODES := ["Free-For-All", "Team Egg Hoard", "Co-op Waves", "Steal Santa's Presents"]
const LEADERBOARD_FILE := "user://leaderboard.json"

var my_info := {"name": "Knight", "mount": 0, "color": 0}
var players := {} # peer id -> {name, mount, color, team, slot}
## fill = minimum riders in a match; bots top the roster up to it, so a lone
## host (or a small class) always gets a full, lively arena.
var lobby := {"mode": 0, "fill": 8, "xmas": false, "map": 0, "name": "Joust"}
## Hall of Fame, keyed by player name. Lives on the HOST machine and is
## pushed to everyone in its lobby, so a LAN party shares one table.
var leaderboard := {}
var servers := {} # ip -> {name, players, max, mode, port, seen}
var hosting := false
var online := false
var in_match := false
var discovery_ok := false

var _udp_out: PacketPeerUDP
var _udp_in: PacketPeerUDP
var _beacon_t := 0.0

## Christmas runs from 1 December to Twelfth Night (6 January), read from
## the computer's clock. The host can still untick it in the lobby.
static func christmas_season() -> bool:
	var d := Time.get_date_dict_from_system()
	return d.month == 12 or (d.month == 1 and d.day <= 6)

func _ready() -> void:
	lobby.xmas = christmas_season()
	multiplayer.peer_connected.connect(func(_id: int) -> void: pass)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: _drop("Could not connect to host."))
	multiplayer.server_disconnected.connect(func() -> void: _drop("Host closed the game."))
	_load_leaderboard()
	start_listening()

# ------------------------------------------------------------------ session

func host() -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(GAME_PORT, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	hosting = true
	online = true
	in_match = false
	lobby.name = "%s's game" % my_info.name
	players = {}
	_add_player(1, my_info)
	stop_listening()
	_udp_out = PacketPeerUDP.new()
	_udp_out.set_broadcast_enabled(true)
	lobby_changed.emit()
	return OK

func join(ip: String, port: int = GAME_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	hosting = false
	stop_listening()
	return OK

func leave() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_udp_out = null
	hosting = false
	online = false
	in_match = false
	players = {}
	_load_leaderboard()
	start_listening()

func _drop(reason: String) -> void:
	leave()
	disconnected.emit(reason)

func _on_connected() -> void:
	register.rpc_id(1, my_info)

func _on_peer_disconnected(id: int) -> void:
	if not hosting or not players.has(id):
		return
	players.erase(id)
	peer_left.emit(id)
	sync_lobby.rpc(players, lobby)

# -------------------------------------------------------------------- lobby

@rpc("any_peer", "call_remote", "reliable")
func register(info: Dictionary) -> void:
	if not hosting:
		return
	var id := multiplayer.get_remote_sender_id()
	if in_match or players.size() >= MAX_PLAYERS:
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(id)
		return
	_add_player(id, info)
	sync_lobby.rpc(players, lobby)
	sync_leaderboard.rpc_id(id, leaderboard)

@rpc("any_peer", "call_remote", "reliable")
func update_info(info: Dictionary) -> void:
	if hosting:
		_apply_update(multiplayer.get_remote_sender_id(), info)

@rpc("authority", "call_local", "reliable")
func sync_lobby(p_players: Dictionary, p_lobby: Dictionary) -> void:
	players = p_players
	lobby = p_lobby
	lobby_changed.emit()

@rpc("authority", "call_local", "reliable")
func start_match(config: Dictionary) -> void:
	in_match = true
	match_start.emit(config)

@rpc("authority", "call_local", "reliable")
func end_match() -> void:
	in_match = false
	match_end.emit()

## Any peer: ask to change own mount / colour / team.
func request_update(info: Dictionary) -> void:
	if hosting:
		_apply_update(1, info)
	elif online:
		update_info.rpc_id(1, info)

## Host only.
func set_lobby(key: String, value: Variant) -> void:
	if hosting:
		lobby[key] = value
		sync_lobby.rpc(players, lobby)

## Host only.
func begin_match() -> void:
	if not hosting or in_match:
		return
	var config := {"mode": lobby.mode, "bots": maxi(0, int(lobby.fill) - players.size()), "seed": randi(),
			"xmas": bool(lobby.xmas) or int(lobby.mode) == 3, "map": int(lobby.get("map", 0)),
			"players": players.duplicate(true)}
	start_match.rpc(config)

## Host only.
func finish_match() -> void:
	if hosting and in_match:
		end_match.rpc()

func _add_player(id: int, info: Dictionary) -> void:
	var slot := 1
	var used := players.values().map(func(p: Dictionary) -> int: return p.slot)
	while slot in used:
		slot += 1
	var team_counts := [0, 0]
	for p: Dictionary in players.values():
		team_counts[p.team] += 1
	players[id] = {
		"name": str(info.get("name", "Knight")).substr(0, 14),
		"mount": clampi(int(info.get("mount", 0)), 0, 2),
		"color": _free_color(int(info.get("color", 0)), id),
		"team": 0 if team_counts[0] <= team_counts[1] else 1,
		"slot": slot,
	}

func _apply_update(id: int, info: Dictionary) -> void:
	if not players.has(id) or in_match:
		return
	var p: Dictionary = players[id]
	if info.has("mount"):
		p.mount = clampi(int(info.mount), 0, 2)
	if info.has("color"):
		p.color = _free_color(int(info.color), id)
	if info.has("team"):
		p.team = clampi(int(info.team), 0, 1)
	sync_lobby.rpc(players, lobby)

# Colours are identity in a fast FFA, so the host keeps them unique.
func _free_color(wanted: int, for_id: int) -> int:
	var taken := []
	for pid in players:
		if pid != for_id:
			taken.append(players[pid].color)
	for i in 20:
		var c := (wanted + i) % 20
		if c not in taken:
			return c
	return wanted

# -------------------------------------------------------------- leaderboard

@rpc("authority", "call_remote", "reliable")
func sync_leaderboard(lb: Dictionary) -> void:
	leaderboard = lb
	lobby_changed.emit()

## Host only: fold one finished match into the Hall of Fame and share it.
func record_match(rows: Array, winners: Array) -> void:
	if not hosting:
		return
	for row: Dictionary in rows:
		if row.bot:
			continue
		var e: Dictionary = leaderboard.get(row.name, {"wins": 0, "games": 0, "score": 0, "best": 0, "kos": 0, "eggs": 0, "presents": 0, "streak": 0})
		e.games += 1
		e.score += row.score
		e.best = maxi(e.best, row.score)
		e.kos += row.kills
		e.eggs += row.eggs
		e.presents += row.presents
		e.streak = maxi(int(e.get("streak", 0)), int(row.get("best_streak", 0)))
		if row.name in winners:
			e.wins += 1
		leaderboard[row.name] = e
	var f := FileAccess.open(LEADERBOARD_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(leaderboard))
	sync_leaderboard.rpc(leaderboard)

## Names sorted by wins, then total score.
func leaderboard_rows() -> Array:
	var rows := []
	for n: String in leaderboard:
		var e: Dictionary = leaderboard[n].duplicate()
		e["name"] = n
		rows.append(e)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.wins > b.wins if a.wins != b.wins else a.score > b.score)
	return rows

func _load_leaderboard() -> void:
	leaderboard = {}
	if FileAccess.file_exists(LEADERBOARD_FILE):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(LEADERBOARD_FILE))
		if data is Dictionary:
			for n: String in data:
				var e: Dictionary = data[n]
				for k: String in e: # JSON numbers come back as floats
					e[k] = int(e[k])
				leaderboard[n] = e

# ---------------------------------------------------------------- discovery

func start_listening() -> void:
	servers = {}
	_udp_in = PacketPeerUDP.new()
	discovery_ok = _udp_in.bind(BEACON_PORT) == OK
	servers_changed.emit()

func stop_listening() -> void:
	if _udp_in != null:
		_udp_in.close()
	_udp_in = null

func _process(delta: float) -> void:
	if hosting and _udp_out != null:
		_beacon_t -= delta
		if _beacon_t <= 0.0:
			_beacon_t = 1.0
			_send_beacon()
	if _udp_in != null and discovery_ok:
		var changed := false
		while _udp_in.get_available_packet_count() > 0:
			var raw := _udp_in.get_packet().get_string_from_utf8()
			var ip := _udp_in.get_packet_ip()
			var data: Variant = JSON.parse_string(raw)
			if data is Dictionary and data.get("id") == BEACON_ID:
				data["seen"] = Time.get_ticks_msec()
				servers[ip] = data
				changed = true
		var now := Time.get_ticks_msec()
		for ip: String in servers.keys():
			if now - int(servers[ip].seen) > 3500:
				servers.erase(ip)
				changed = true
		if changed:
			servers_changed.emit()

func _send_beacon() -> void:
	var packet := JSON.stringify({
		"id": BEACON_ID, "name": lobby.name, "players": players.size(), "max": MAX_PLAYERS,
		"mode": lobby.mode, "port": GAME_PORT, "open": not in_match,
	}).to_utf8_buffer()
	# Limited broadcast, plus each adapter's /24 directed broadcast: machines
	# with several NICs (VPN, Wi-Fi + Ethernet) otherwise beacon on only one.
	var targets := ["255.255.255.255"]
	for addr in IP.get_local_addresses():
		var parts := addr.split(".")
		if parts.size() == 4 and not addr.begins_with("127."):
			targets.append("%s.%s.%s.255" % [parts[0], parts[1], parts[2]])
	for t: String in targets:
		_udp_out.set_dest_address(t, BEACON_PORT)
		_udp_out.put_packet(packet)
