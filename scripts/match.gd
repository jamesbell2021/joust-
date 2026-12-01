class_name JoustMatch
extends Node3D
## One running match. Authority split:
##   - each peer simulates ITS OWN rider and reports it (c_state)       -> instant controls
##   - the server owns everything that can be argued about: clashes,
##     kills, eggs, scores, AI, the troll and the clock                 -> one truth
## All RPCs go through this node and address riders by small integer id.

enum Mode { FFA, TEAM, COOP }
enum Cause { CLASH, LAVA }
enum EggEnd { COLLECTED, HATCHED, LAVA }

const SNAPSHOT_EVERY := 2 # physics ticks -> 30 Hz
const FLOATS_PER_RIDER := 11

var config := {}
var mode := 0
var arena: Arena
var hand: TrollHand
var cam: ChaseCamera
var hud: Hud
var riders := {} # id -> Rider
var eggs := {}   # id -> Egg
var board := {}  # id -> {name, color, team, mount, bot, peer, score, lives, eggs, kills}
var local_id := -1
var time_left := 0.0
var wave := 0
var banner := ""
var banner_t := 0.0
var over := false
var results := {}
var feed: Array = [] # [text, seconds left]
var age := 0.0

# --- server only ---
var _peer_rider := {}
var _brains := {}
var _respawns: Array = []
var _pair_cd := {}
var _next_egg := 1
var _next_enemy := 100
var _tick := 0
var _started := false
var _wave_timer := 3.0
var _wave_queue: Array = []
var _spawn_stagger := 0.0
var _end_t := 0.0

func _ready() -> void:
	mode = config.mode
	arena = Arena.new()
	add_child(arena)
	arena.build(config.seed)
	hand = TrollHand.new()
	add_child(hand)
	cam = ChaseCamera.new()
	add_child(cam)
	cam.make_current()
	Sfx.listener = cam
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.joust = self
	layer.add_child(hud)
	var me: Variant = config.players.get(multiplayer.get_unique_id())
	if me != null:
		local_id = me.slot
	time_left = Tuning.MATCH_TIME
	if multiplayer.is_server():
		Net.peer_left.connect(_on_peer_left)
		# Short beat so every client has built its arena before spawns arrive.
		get_tree().create_timer(0.5).timeout.connect(_server_start)

func _exit_tree() -> void:
	Engine.time_scale = 1.0

# ============================================================ shared helpers

func rider_colors(info: Dictionary) -> Array:
	var silver := Color(0.82, 0.84, 0.9)
	if info.tier >= 0:
		var tc: Color = Tuning.TIER_COLORS[info.tier]
		return [Color(0.17, 0.2, 0.17), tc, tc]
	var personal: Color = Tuning.COLORS[info.color]
	if mode == Mode.TEAM:
		return [Tuning.TEAM_COLORS[info.team], personal, silver]
	return [personal, Color(0.98, 0.96, 0.9), silver]

## Two riders fight only if their teams differ.
func team_of(info: Dictionary, rider_id: int) -> int:
	match mode:
		Mode.TEAM:
			return info.team
		Mode.COOP:
			return 0 if info.tier < 0 else 1
	return rider_id

func hostile(a: Rider, b: Rider) -> bool:
	return team_of(a.info, a.id) != team_of(b.info, b.id)

func can_collect(r: Rider, e: Egg) -> bool:
	# Wave enemies never collect: in co-op an egg is the players' objective.
	return r.info.tier < 0 and r.id != e.from_id and team_of(r.info, r.id) != team_of(e.info, e.from_id)

func nearest_hostile(r: Rider, max_dist: float) -> Rider:
	var best: Rider = null
	var best_d := max_dist
	for o: Rider in riders.values():
		if o == r or o.dead or not hostile(r, o):
			continue
		var d := r.global_position.distance_to(o.global_position)
		if d < best_d:
			best_d = d
			best = o
	return best

func team_eggs(team: int) -> int:
	var total := 0
	for b: Dictionary in board.values():
		if b.team == team:
			total += b.eggs
	return total

func display_name(rider_id: int, info: Dictionary = {}) -> String:
	if board.has(rider_id):
		return board[rider_id].name
	return info.get("name", "?")

func _say(text: String) -> void:
	feed.append([text, 5.0])
	if feed.size() > 5:
		feed.pop_front()

# ================================================================= main loop

func _physics_process(delta: float) -> void:
	_tick += 1
	age += delta
	banner_t = maxf(banner_t - delta, 0.0)
	for line in feed:
		line[1] -= delta
	feed = feed.filter(func(l: Array) -> bool: return l[1] > 0.0)

	if _tick % 3 == 0:
		for r: Rider in riders.values():
			r.rival = nearest_hostile(r, Tuning.RIVAL_RANGE)
	for r: Rider in riders.values():
		r.grabbed = hand.state == TrollHand.HOLD and hand.target_id == r.id

	if multiplayer.is_server():
		if over:
			_end_t -= delta
			if _end_t <= 0.0:
				_end_t = 999.0
				Net.finish_match()
		elif _started:
			_server_tick(delta)
		if _tick % SNAPSHOT_EVERY == 0:
			_send_snapshot()
	else:
		if not over and mode != Mode.COOP:
			time_left = maxf(time_left - delta, 0.0)
		if _tick % SNAPSHOT_EVERY == 0:
			var me: Rider = riders.get(local_id)
			if me != null and me.sim_local:
				var s := me.get_state()
				c_state.rpc_id(1, s[0], s[1], s[2], s[3], s[4], s[5])

# ==================================================================== server

func _server_start() -> void:
	var team_counts := [0, 0]
	var used_colors := []
	for pid: int in config.players:
		var p: Dictionary = config.players[pid]
		_peer_rider[pid] = p.slot
		board[p.slot] = _board_entry(p.name, p.color, p.team, p.mount, false, pid)
		team_counts[p.team] += 1
		used_colors.append(p.color)
	for i in int(config.bots):
		var color := 0
		while color in used_colors and color < 7:
			color += 1
		used_colors.append(color)
		var team := 0 if team_counts[0] <= team_counts[1] else 1
		team_counts[team] += 1
		board[11 + i] = _board_entry("Bot %s" % Tuning.COLOR_NAMES[color], color, team, randi() % 3, true, 1)
	s_board.rpc(board)
	for rid: int in board:
		_spawn_roster(rid)
	_started = true
	if mode != Mode.COOP:
		s_banner.rpc("JOUST!")

func _board_entry(p_name: String, color: int, team: int, mount: int, bot: bool, peer: int) -> Dictionary:
	return {"name": p_name, "color": color, "team": team, "mount": mount, "bot": bot, "peer": peer,
			"score": 0, "eggs": 0, "kills": 0, "lives": -1 if mode == Mode.TEAM else Tuning.START_LIVES}

func _info_of(rid: int) -> Dictionary:
	var b: Dictionary = board[rid]
	return {"name": b.name, "mount": b.mount, "color": b.color, "team": b.team, "tier": -1, "bot": b.bot}

func _spawn_roster(rid: int, pos: Variant = null, invuln: float = Tuning.SPAWN_INVULN) -> void:
	if not board.has(rid) or riders.has(rid):
		return
	var b: Dictionary = board[rid]
	var info := _info_of(rid)
	var p: Vector3 = pos if pos != null else _pick_spawn(info, rid)
	s_spawn_rider.rpc(rid, b.peer, info, p, atan2(p.x, p.z), invuln)
	if b.bot or (AIBrain.debug_autopilot and b.peer == 1):
		_brains[rid] = AIBrain.new(1, true)

func _spawn_enemy(tier: int, pos: Variant = null) -> void:
	var rid := _next_enemy
	_next_enemy = 100 + (_next_enemy - 99) % 800
	var info := {"name": Tuning.TIER_NAMES[tier], "mount": 2, "color": 0, "team": 1, "tier": tier, "bot": true}
	var p: Vector3 = pos if pos != null else _pick_spawn(info, rid)
	s_spawn_rider.rpc(rid, 1, info, p, atan2(p.x, p.z), 1.5)
	_brains[rid] = AIBrain.new(tier, false)

## Spawn as far from trouble as possible (random among the best three).
func _pick_spawn(info: Dictionary, rid: int) -> Vector3:
	var scored := []
	for sp in arena.spawn_points:
		var nearest := 999.0
		for o: Rider in riders.values():
			if team_of(o.info, o.id) != team_of(info, rid):
				nearest = minf(nearest, o.global_position.distance_to(sp))
			else:
				nearest = minf(nearest, o.global_position.distance_to(sp) * 4.0) # don't stack allies
		scored.append([nearest, sp])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	return scored[randi() % mini(3, scored.size())][1]

func _server_tick(delta: float) -> void:
	var list: Array = riders.values()
	for rid: int in _brains:
		if riders.has(rid):
			_brains[rid].think(riders[rid], self, delta)
	_resolve_clashes(list)
	for r: Rider in list:
		if not r.dead and r.global_position.y < Tuning.LAVA_KILL_Y:
			_kill(r, -1, Cause.LAVA)
	_tick_eggs(delta, list)
	hand.server_tick(delta, self)

	for resp: Dictionary in _respawns:
		resp.t -= delta
		if resp.t <= 0.0:
			_spawn_roster(resp.id)
	_respawns = _respawns.filter(func(r: Dictionary) -> bool: return r.t > 0.0)
	_tick_rules(delta)

## THE rule of Joust, decided in exactly one place: higher lance wins.
func _resolve_clashes(list: Array) -> void:
	var now := Time.get_ticks_msec()
	for i in list.size():
		var a: Rider = list[i]
		for j in range(i + 1, list.size()):
			var b: Rider = list[j]
			if a.dead or b.dead or a.invuln > 0.0 or b.invuln > 0.0 or not hostile(a, b):
				continue
			var d := b.global_position - a.global_position
			if absf(d.y) > Tuning.CLASH_DY or Vector2(d.x, d.z).length() > Tuning.CLASH_DIST:
				continue
			var key := mini(a.id, b.id) * 1000 + maxi(a.id, b.id)
			if int(_pair_cd.get(key, 0)) > now:
				continue
			_pair_cd[key] = now + 500
			var dy := a.lance_y() - b.lance_y()
			if absf(dy) < Tuning.CLASH_LEVEL:
				var n := Vector3(d.x, 0.0, d.z)
				n = n.normalized() if n.length() > 0.01 else Vector3.RIGHT
				var up := Vector3.UP * Tuning.REBOUND_UP
				var va: Vector3 = -n * Tuning.REBOUND_SPEED * float(b.stats.kb_out) * float(a.stats.kb_in) + up
				var vb: Vector3 = n * Tuning.REBOUND_SPEED * float(a.stats.kb_out) * float(b.stats.kb_in) + up
				s_clash.rpc(a.id, b.id, a.global_position + d * 0.5 + Vector3.UP * 1.8, va, vb)
			elif dy > 0.0:
				_kill(b, a.id, Cause.CLASH)
			else:
				_kill(a, b.id, Cause.CLASH)

func _kill(victim: Rider, killer_id: int, cause: int) -> void:
	victim.dead = true
	var pos := victim.global_position
	var vel := victim.velocity
	var info := victim.info
	var vid := victim.id
	_brains.erase(vid)
	s_kill.rpc(vid, killer_id, pos, cause, info)
	if cause == Cause.CLASH:
		if board.has(killer_id):
			board[killer_id].kills += 1
			if mode != Mode.TEAM: # Egg Hoard scores eggs only
				board[killer_id].score += Tuning.KILL_POINTS[info.tier + 1]
		var eid := _next_egg
		_next_egg += 1
		s_egg_spawn.rpc(eid, pos + Vector3.UP, Vector3(vel.x * 0.5, 5.0, vel.z * 0.5), vid, info, Tuning.EGG_HATCH_TIME)
	else:
		_confirm_knockout(vid)
	s_board.rpc(board)

## A knockout only costs a life once it is final (egg taken, or lava).
func _confirm_knockout(vid: int) -> void:
	if not board.has(vid):
		return
	var b: Dictionary = board[vid]
	if b.lives > 0:
		b.lives -= 1
	if b.lives != 0:
		_respawns.append({"t": Tuning.RESPAWN_DELAY, "id": vid})

func _tick_eggs(_delta: float, list: Array) -> void:
	for e: Egg in eggs.values():
		var p := e.global_position
		if p.y < 0.5:
			_end_egg(e, EggEnd.LAVA, -1)
			continue
		var flat := Vector3(p.x, 0.0, p.z)
		if flat.length() > Tuning.ARENA_RADIUS - 1.0:
			var n := flat.normalized()
			var vn := e.linear_velocity.dot(n)
			if vn > 0.0:
				e.linear_velocity -= n * vn * 1.8
		if e.time_left <= 0.0:
			_end_egg(e, EggEnd.HATCHED, -1)
			continue
		for r: Rider in list:
			if r.dead or not can_collect(r, e):
				continue
			if (r.global_position + Vector3.UP).distance_to(p) < Tuning.EGG_COLLECT_DIST:
				_end_egg(e, EggEnd.COLLECTED, r.id)
				break

func _end_egg(e: Egg, how: int, by: int) -> void:
	var vid := e.from_id
	var info := e.info
	var pos := e.global_position
	s_egg_gone.rpc(e.id, how, by)
	match how:
		EggEnd.COLLECTED:
			if board.has(by):
				board[by].eggs += 1
				board[by].score += 1 if mode == Mode.TEAM else Tuning.EGG_POINTS
			_confirm_knockout(vid)
		EggEnd.HATCHED:
			if board.has(vid):
				_spawn_roster(vid, pos + Vector3.UP * 0.4, 1.5) # hatched back in: no life lost
			elif info.tier >= 0:
				_spawn_enemy(mini(info.tier + 1, 2), pos + Vector3.UP * 0.4) # ...and enemies come back meaner
		EggEnd.LAVA:
			_confirm_knockout(vid)
	s_board.rpc(board)

func _tick_rules(delta: float) -> void:
	match mode:
		Mode.FFA:
			time_left -= delta
			var alive := 0
			for b: Dictionary in board.values():
				if b.lives != 0:
					alive += 1
			if time_left <= 0.0 or (board.size() >= 2 and alive <= 1):
				_finish()
		Mode.TEAM:
			time_left -= delta
			if time_left <= 0.0 or team_eggs(0) >= Tuning.TEAM_EGG_TARGET or team_eggs(1) >= Tuning.TEAM_EGG_TARGET:
				_finish()
		Mode.COOP:
			_tick_waves(delta)
			var anyone := false
			for b: Dictionary in board.values():
				if b.lives != 0:
					anyone = true
			if not anyone:
				_finish()

func _tick_waves(delta: float) -> void:
	if _wave_queue.size() > 0:
		_spawn_stagger -= delta
		if _spawn_stagger <= 0.0:
			_spawn_stagger = 0.7
			_spawn_enemy(_wave_queue.pop_back())
		return
	var remaining := 0
	for r: Rider in riders.values():
		if r.info.tier >= 0:
			remaining += 1
	for e: Egg in eggs.values():
		if e.info.tier >= 0:
			remaining += 1
	if remaining > 0:
		return
	_wave_timer -= delta
	if _wave_timer <= 0.0:
		_wave_timer = 3.0
		wave += 1
		var count := mini(2 + wave + board.size(), 14)
		for i in count:
			var roll := randf()
			var tier := 0
			if roll < clampf((wave - 3) * 0.12, 0.0, 0.5):
				tier = 2
			elif roll < clampf(wave * 0.15, 0.0, 0.7):
				tier = 1
			_wave_queue.append(tier)
		s_banner.rpc("WAVE %d" % wave)

func _finish() -> void:
	var title := ""
	var ranked: Array = board.values()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	match mode:
		Mode.FFA:
			title = "%s WINS!" % ranked[0].name if ranked.size() > 0 else "MATCH OVER"
		Mode.TEAM:
			var a := team_eggs(0)
			var b := team_eggs(1)
			title = "DRAW!" if a == b else "%s TEAM WINS!" % Tuning.TEAM_NAMES[0 if a > b else 1]
		Mode.COOP:
			title = "OVERRUN ON WAVE %d" % wave
	_end_t = 8.0
	s_over.rpc({"title": title})

func _send_snapshot() -> void:
	var rd := PackedFloat32Array()
	for r: Rider in riders.values():
		var s := r.get_state()
		var p: Vector3 = s[0]
		var v: Vector3 = s[1]
		rd.append_array([r.id, p.x, p.y, p.z, v.x, v.y, v.z, s[2], s[3], s[4], s[5]])
	var ed := PackedFloat32Array()
	for e: Egg in eggs.values():
		var p := e.global_position
		ed.append_array([e.id, p.x, p.y, p.z])
	s_snapshot.rpc(rd, ed, hand.position, hand.state, hand.target_id, time_left, wave)

func _on_peer_left(pid: int) -> void:
	var rid: int = _peer_rider.get(pid, -1)
	_peer_rider.erase(pid)
	board.erase(rid)
	if riders.has(rid):
		s_remove_rider.rpc(rid)
	s_board.rpc(board)

# ====================================================================== RPCs

## Client -> server, 30 Hz: "here is where my rider is".
@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_state(pos: Vector3, vel: Vector3, yaw: float, bank: float, flags: int, flaps: int) -> void:
	if not multiplayer.is_server():
		return
	var r: Rider = riders.get(_peer_rider.get(multiplayer.get_remote_sender_id(), -1))
	if r != null and not r.sim_local:
		r.net_update(pos, vel, yaw, bank, flags, flaps)

## Server -> clients, 30 Hz: everything that moves, in flat float arrays.
@rpc("authority", "call_remote", "unreliable_ordered")
func s_snapshot(rd: PackedFloat32Array, ed: PackedFloat32Array, hand_pos: Vector3, hand_state: int,
		hand_target: int, p_time: float, p_wave: int) -> void:
	for i in range(0, rd.size(), FLOATS_PER_RIDER):
		var r: Rider = riders.get(int(rd[i]))
		if r != null and not r.sim_local:
			r.net_update(Vector3(rd[i + 1], rd[i + 2], rd[i + 3]), Vector3(rd[i + 4], rd[i + 5], rd[i + 6]),
					rd[i + 7], rd[i + 8], int(rd[i + 9]), int(rd[i + 10]))
	for i in range(0, ed.size(), 4):
		var e: Egg = eggs.get(int(ed[i]))
		if e != null:
			e.net_pos = Vector3(ed[i + 1], ed[i + 2], ed[i + 3])
	hand.net_pos = hand_pos
	hand.state = hand_state
	hand.target_id = hand_target
	time_left = p_time
	wave = p_wave

@rpc("authority", "call_local", "reliable")
func s_board(p_board: Dictionary) -> void:
	board = p_board

@rpc("authority", "call_local", "reliable")
func s_banner(text: String) -> void:
	banner = text
	banner_t = 2.5
	Sfx.play("wave")

@rpc("authority", "call_local", "reliable")
func s_spawn_rider(rid: int, owner_peer: int, info: Dictionary, pos: Vector3, yaw: float, invuln: float) -> void:
	if riders.has(rid):
		riders[rid].queue_free()
	var r := Rider.new()
	r.setup(rid, owner_peer, info, self)
	r.position = pos
	r.yaw = yaw
	r.net_pos = pos
	r.net_yaw = yaw
	r.invuln = invuln
	add_child(r)
	riders[rid] = r
	if rid == local_id:
		cam.target = r
		cam.snap()
	Fx.burst(self, pos + Vector3.UP, [r.main_color, Color.WHITE], 14, 5.0)
	Sfx.play("hatch", pos, -6.0)

@rpc("authority", "call_local", "reliable")
func s_remove_rider(rid: int) -> void:
	if riders.has(rid):
		riders[rid].queue_free()
		riders.erase(rid)

@rpc("authority", "call_local", "reliable")
func s_clash(a_id: int, b_id: int, pos: Vector3, va: Vector3, vb: Vector3) -> void:
	var a: Rider = riders.get(a_id)
	var b: Rider = riders.get(b_id)
	# Knockback is applied by whichever peer simulates that rider.
	if a != null and a.sim_local:
		a.velocity = va
	if b != null and b.sim_local:
		b.velocity = vb
	Fx.burst(self, pos, [Color(1, 0.95, 0.6), Color.WHITE, Tuning.TIP_LEVEL], 18, 9.0)
	Sfx.play("clash", pos)
	if a_id == local_id or b_id == local_id:
		cam.add_trauma(0.45)

@rpc("authority", "call_local", "reliable")
func s_kill(vid: int, killer_id: int, pos: Vector3, cause: int, info: Dictionary) -> void:
	var r: Rider = riders.get(vid)
	if r == null:
		return
	r.dead = true
	Fx.burst(self, pos + Vector3.UP * 1.2, [r.main_color, r.accent_color, Color(0.85, 0.87, 0.92), Color.WHITE],
			40 if cause == Cause.CLASH else 24, 9.0)
	if cause == Cause.CLASH:
		Sfx.play("kill", pos)
		var killer: Rider = riders.get(killer_id)
		_say("%s unseated %s" % [display_name(killer_id, killer.info if killer != null else {}), display_name(vid, info)])
		if vid == local_id or killer_id == local_id:
			Fx.hitstop(get_tree(), Tuning.HITSTOP)
			cam.add_trauma(0.75)
	else:
		Sfx.play("lava", pos)
		Fx.burst(self, Vector3(pos.x, 0.3, pos.z), [Color(1, 0.5, 0.1), Color(1, 0.85, 0.3)], 24, 7.0)
		_say("%s fell to the lava" % display_name(vid, info))
	if cam.target == r:
		cam.target = null
	riders.erase(vid)
	r.queue_free()

@rpc("authority", "call_local", "reliable")
func s_egg_spawn(eid: int, pos: Vector3, vel: Vector3, from_id: int, info: Dictionary, hatch_time: float) -> void:
	var e := Egg.new()
	e.setup(eid, from_id, info, rider_colors(info)[1 if info.tier >= 0 else 0], hatch_time, multiplayer.is_server())
	e.position = pos
	e.net_pos = pos
	e.linear_velocity = vel
	add_child(e)
	eggs[eid] = e
	if from_id == local_id:
		cam.target = e

@rpc("authority", "call_local", "reliable")
func s_egg_gone(eid: int, how: int, by: int) -> void:
	var e: Egg = eggs.get(eid)
	if e == null:
		return
	var pos := e.global_position
	match how:
		EggEnd.COLLECTED:
			Sfx.play("egg", pos)
			Fx.burst(self, pos, [Color.WHITE, e.color, Color(1, 0.9, 0.4)], 16, 6.0)
			_say("%s took %s's egg" % [display_name(by), display_name(e.from_id, e.info)])
		EggEnd.HATCHED:
			Fx.burst(self, pos, [Color(0.96, 0.94, 0.86), e.color], 22, 7.0)
		EggEnd.LAVA:
			Sfx.play("lava", pos, -4.0)
	if cam.target == e:
		cam.target = null
	eggs.erase(eid)
	e.queue_free()

@rpc("authority", "call_local", "reliable")
func s_over(p_results: Dictionary) -> void:
	over = true
	results = p_results
	Sfx.play("over")

func debug_print() -> void:
	var parts := []
	for r: Rider in riders.values():
		parts.append("%d%s(%.0f,%.0f,%.0f)" % [r.id, "L" if r.sim_local else "r", r.global_position.x, r.global_position.y, r.global_position.z])
	var scores := []
	for rid: int in board:
		scores.append("%d:%d/%dL/%de" % [rid, board[rid].score, board[rid].lives, board[rid].eggs])
	print("[%s t=%.0f wave=%d over=%s] riders=%s eggs=%d hand=%d board=%s" % [
		"SRV" if multiplayer.is_server() else "CLI", time_left, wave, over, " ".join(parts), eggs.size(), hand.state, " ".join(scores)])
