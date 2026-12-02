class_name JoustMatch
extends Node3D
## One running match. Authority split:
##   - each peer simulates ITS OWN rider and reports it (c_state)       -> instant controls
##   - the server owns everything that can be argued about: clashes,
##     kills, eggs, prizes, Santa, scores, AI, the troll and the clock  -> one truth
## All RPCs go through this node and address riders by small integer id
## (players 1-20, bots 31+, wave enemies 100-249).

enum Mode { FFA, TEAM, COOP, SANTA }
enum Cause { CLASH, LAVA }
enum EggEnd { COLLECTED, HATCHED, LAVA }
enum Effect { SHIELD_ON, SHIELD_POP, TURBO, GOLD }

const SNAPSHOT_EVERY := 2 # physics ticks -> 30 Hz

var config := {}
var mode := 0
var arena: Arena
var hand: TrollHand
var santa: Santa
var cam: ChaseCamera
var hud: Hud
var riders := {}  # id -> Rider
var eggs := {}    # id -> Egg
var pickups := {} # id -> Pickup
var board := {}   # id -> see _board_entry
var local_id := -1
var time_left := 0.0
var wave := 0
var banner := ""
var banner_t := 0.0
var over := false
var results := {}
var feed: Array = [] # [text, seconds left]
var age := 0.0
## Current leader (FFA / Santa): wears a crown and is worth a bounty.
var crown_id := -1
## Real-time ms when the match ended (results appear after the slow-mo finish).
var over_ms := 0
## True once the slow-mo finish is done and the scene freezes for the results.
var frozen := false

# --- server only ---
var _peer_rider := {}
var _brains := {}
var _respawns: Array = []
var _pair_cd := {}
var _santa_cd := {}
var _next_egg := 1
var _next_pickup := 1
var _next_enemy := 100
var _tick := 0
var _started := false
var _wave_timer := 3.0
var _wave_queue: Array = []
var _spawn_stagger := 0.0
var _prize_t := 6.0
var _hand_was_holding := false
var _end_t := 0.0

func _ready() -> void:
	mode = config.mode
	MountModels.xmas = config.xmas
	arena = Arena.new()
	add_child(arena)
	arena.build(config.seed, config.xmas, int(config.get("map", 0)))
	hand = TrollHand.new()
	# The Lava Troll lives in the magma; the Sky Islands have no lava for him.
	hand.enabled = arena.map == Arena.MAGMA
	add_child(hand)
	if mode == Mode.SANTA:
		santa = Santa.new()
		add_child(santa)
	cam = ChaseCamera.new()
	if arena.map == Arena.SKY:
		cam.orbit_radius = 74.0
		cam.orbit_height = 34.0
	add_child(cam)
	cam.make_current()
	Sfx.listener = cam
	Sfx.set_music("match_xmas" if config.xmas else "match")
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.joust = self
	layer.add_child(hud)
	if TouchControls.wanted():
		layer.add_child(TouchControls.new())
	var me: Variant = config.players.get(multiplayer.get_unique_id())
	if me != null:
		local_id = me.slot
	time_left = Tuning.MATCH_TIME
	if multiplayer.is_server():
		Net.peer_left.connect(_on_peer_left)
		# Short beat so every client has built its arena before spawns arrive.
		get_tree().create_timer(0.5).timeout.connect(_server_start)

func _exit_tree() -> void:
	Fx.base_scale = 1.0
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

func santa_pos(lead: float = 0.0) -> Vector3:
	return Santa.path(santa.t + lead * Tuning.SANTA_SPEED) if santa != null else Vector3.ZERO

func team_eggs(team: int) -> int:
	var total := 0
	for b: Dictionary in board.values():
		if b.team == team:
			total += b.eggs
	return total

func ranked() -> Array:
	var rows: Array = board.values()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	return rows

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
	if santa != null and not over:
		santa.t += Tuning.SANTA_SPEED * delta # clients free-run, snapshots correct drift

	if multiplayer.is_server():
		if over:
			_end_t -= delta
			if _end_t <= 0.0:
				_end_t = 999.0
				# Deferred: finishing frees this node, which must not happen
				# half-way through its own physics step.
				Net.finish_match.call_deferred()
			if _end_t < 0.4 or _end_t > 900.0:
				return # stop streaming just before teardown
		elif _started:
			_server_tick(delta)
		if _tick % SNAPSHOT_EVERY == 0:
			_send_snapshot()
	else:
		if not over and mode != Mode.COOP:
			time_left = maxf(time_left - delta, 0.0)
		if _tick % SNAPSHOT_EVERY == 0:
			var me: Rider = riders.get(local_id)
			if me != null and me.sim_local and not over:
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
		while color in used_colors and color < Tuning.COLORS.size() - 1:
			color += 1
		used_colors.append(color)
		var team := 0 if team_counts[0] <= team_counts[1] else 1
		team_counts[team] += 1
		board[31 + i] = _board_entry("Bot %s" % Tuning.COLOR_NAMES[color], color, team, randi() % 3, true, 1)
	_push_board()
	for rid: int in board:
		_spawn_roster(rid)
	_started = true
	if mode == Mode.SANTA:
		s_banner.rpc("STEAL SANTA'S PRESENTS!")
	elif mode != Mode.COOP:
		s_banner.rpc("JOUST!")

## Server: send the scoreboard and re-check who wears the crown.
func _push_board() -> void:
	s_board.rpc(board)
	if mode != Mode.FFA and mode != Mode.SANTA:
		return
	var best := -1
	var best_score := 0
	for rid: int in board:
		if board[rid].score > best_score:
			best_score = board[rid].score
			best = rid
	if best != crown_id and best >= 0:
		s_crown.rpc(best, crown_id)

func _board_entry(p_name: String, color: int, team: int, mount: int, bot: bool, peer: int) -> Dictionary:
	return {"name": p_name, "color": color, "team": team, "mount": mount, "bot": bot, "peer": peer,
			"score": 0, "eggs": 0, "kills": 0, "lava": 0, "grabs": 0, "bounces": 0, "prizes": 0,
			"presents": 0, "carrying": 0, "streak": 0, "best_streak": 0, "crowns": 0,
			"lives": -1 if mode == Mode.TEAM or mode == Mode.SANTA else Tuning.START_LIVES}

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
	_next_enemy = 100 + (_next_enemy - 99) % 150
	while riders.has(_next_enemy):
		_next_enemy = 100 + (_next_enemy - 99) % 150
	var info := {"name": Tuning.TIER_NAMES[tier], "mount": 2, "color": 0, "team": 1, "tier": tier, "bot": true}
	var p: Vector3 = pos if pos != null else _pick_spawn(info, rid)
	s_spawn_rider.rpc(rid, 1, info, p, atan2(p.x, p.z), 1.5)
	_brains[rid] = AIBrain.new(tier, false)

## Spawn as far from trouble as possible (random among the best four).
func _pick_spawn(info: Dictionary, rid: int) -> Vector3:
	var scored := []
	for sp in arena.spawn_points:
		var nearest := 999.0
		for o: Rider in riders.values():
			# Any rider counts (so nobody spawns inside another); foes count 4x.
			var weight := 1.0 if team_of(o.info, o.id) != team_of(info, rid) else 4.0
			nearest = minf(nearest, o.global_position.distance_to(sp) * weight)
		scored.append([nearest, sp])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	return scored[randi() % mini(4, scored.size())][1]

func _server_tick(delta: float) -> void:
	var list: Array = riders.values()
	for rid: int in _brains:
		if riders.has(rid):
			_brains[rid].think(riders[rid], self, delta)
	_resolve_clashes(list)
	for r: Rider in list:
		if not r.dead and r.global_position.y < Tuning.LAVA_KILL_Y:
			_kill(r, -1, Cause.LAVA)
	_tick_eggs(list)
	_tick_pickups(delta, list)
	if mode == Mode.SANTA:
		_tick_santa(list)
	hand.server_tick(delta, self)
	var holding := hand.state == TrollHand.HOLD
	if holding and not _hand_was_holding and board.has(hand.target_id):
		board[hand.target_id].grabs += 1
	_hand_was_holding = holding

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
			var loser: Rider = null
			if absf(dy) >= Tuning.CLASH_LEVEL:
				loser = b if dy > 0.0 else a
			if loser != null and loser.shield:
				# A shield turns one lost joust into a draw.
				s_effect.rpc(loser.id, Effect.SHIELD_POP)
				loser = null
			if loser == null:
				var n := Vector3(d.x, 0.0, d.z)
				n = n.normalized() if n.length() > 0.01 else Vector3.RIGHT
				var up := Vector3.UP * Tuning.REBOUND_UP
				var va: Vector3 = -n * Tuning.REBOUND_SPEED * float(b.stats.kb_out) * float(a.stats.kb_in) + up
				var vb: Vector3 = n * Tuning.REBOUND_SPEED * float(a.stats.kb_out) * float(b.stats.kb_in) + up
				for r: Rider in [a, b]:
					if board.has(r.id):
						board[r.id].bounces += 1
				s_clash.rpc(a.id, b.id, a.global_position + d * 0.5 + Vector3.UP * 1.8, va, vb)
			else:
				_kill(loser, a.id if loser == b else b.id, Cause.CLASH)

func _kill(victim: Rider, killer_id: int, cause: int) -> void:
	victim.dead = true
	var pos := victim.global_position
	var vel := victim.velocity
	var info := victim.info
	var vid := victim.id
	_brains.erase(vid)
	s_kill.rpc(vid, killer_id, pos, cause, info)
	var bounty := 0
	var ended_rampage := false
	if board.has(vid):
		var vb: Dictionary = board[vid]
		if vb.streak >= Tuning.STREAK_AT:
			bounty = Tuning.STREAK_BOUNTY
			ended_rampage = true
		vb.streak = 0
		# Everything you were carrying goes flying: the richer, the juicier.
		for i in mini(vb.carrying, Tuning.MAX_CARRY_SPILL):
			_spawn_pickup(Pickup.Kind.PRESENT, pos + Vector3.UP * 1.5,
					Vector3(randf_range(-6, 6), randf_range(5, 9), randf_range(-6, 6)))
		vb.carrying = 0
	if cause == Cause.CLASH:
		if board.has(killer_id):
			var kb: Dictionary = board[killer_id]
			kb.kills += 1
			kb.streak += 1
			kb.best_streak = maxi(kb.best_streak, kb.streak)
			if vid == crown_id and killer_id != vid:
				# Knocking off the leader pays, which keeps a runaway leader honest.
				bounty += Tuning.CROWN_BOUNTY
				kb.crowns += 1
				s_banner.rpc("%s DETHRONED %s!  +%d" % [kb.name, display_name(vid, info), Tuning.CROWN_BOUNTY])
			# Egg Hoard scores eggs only; in Santa mode only presents count,
			# so unseating is a means (they drop their haul), not the goal.
			if mode != Mode.TEAM and mode != Mode.SANTA:
				kb.score += Tuning.KILL_POINTS[info.tier + 1] + bounty
			if ended_rampage:
				s_banner.rpc("%s ended %s's rampage!  +%d" % [kb.name, display_name(vid, info), Tuning.STREAK_BOUNTY])
			elif kb.streak == Tuning.STREAK_AT or kb.streak == Tuning.STREAK_AT * 2:
				s_banner.rpc("%s is on a RAMPAGE!" % kb.name)
		var eid := _next_egg
		_next_egg = _next_egg % 60000 + 1
		s_egg_spawn.rpc(eid, pos + Vector3.UP, Vector3(vel.x * 0.5, 5.0, vel.z * 0.5), vid, info, Tuning.EGG_HATCH_TIME)
	else:
		if board.has(vid):
			board[vid].lava += 1
		_confirm_knockout(vid)
	_push_board()

## A knockout only costs a life once it is final (egg taken, or lava).
func _confirm_knockout(vid: int) -> void:
	if not board.has(vid):
		return
	var b: Dictionary = board[vid]
	if b.lives > 0:
		b.lives -= 1
	if b.lives != 0:
		_respawns.append({"t": Tuning.RESPAWN_DELAY, "id": vid})

func _contain(body: RigidBody3D) -> void:
	var p := body.global_position
	var flat := Vector3(p.x, 0.0, p.z)
	if flat.length() > Tuning.ARENA_RADIUS - 1.0:
		var n := flat.normalized()
		var vn := body.linear_velocity.dot(n)
		if vn > 0.0:
			body.linear_velocity -= n * vn * 1.8

func _tick_eggs(list: Array) -> void:
	for e: Egg in eggs.values():
		var p := e.global_position
		if p.y < 0.5:
			_end_egg(e, EggEnd.LAVA, -1)
			continue
		_contain(e)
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
				if mode == Mode.TEAM:
					board[by].score += 1
				elif mode != Mode.SANTA:
					board[by].score += Tuning.EGG_POINTS
			_confirm_knockout(vid)
		EggEnd.HATCHED:
			if board.has(vid):
				_spawn_roster(vid, pos + Vector3.UP * 0.4, 1.5) # hatched back in: no life lost
			elif info.tier >= 0:
				_spawn_enemy(mini(info.tier + 1, 2), pos + Vector3.UP * 0.4) # ...and enemies come back meaner
		EggEnd.LAVA:
			_confirm_knockout(vid)
	_push_board()

# ---- prizes and presents

func _spawn_pickup(kind: int, pos: Vector3, vel: Vector3) -> void:
	if pickups.size() >= 60:
		return
	var pid := _next_pickup
	_next_pickup = _next_pickup % 60000 + 1
	s_pickup_spawn.rpc(pid, kind, pos, vel)

func _tick_pickups(delta: float, list: Array) -> void:
	# Prize drops: fall from the roof onto a random ledge. They pull the whole
	# lobby towards one spot, which is exactly where the fights should happen.
	_prize_t -= delta
	if _prize_t <= 0.0:
		_prize_t = Tuning.PRIZE_INTERVAL * randf_range(0.7, 1.3)
		var prizes := 0
		for pk: Pickup in pickups.values():
			if pk.kind != Pickup.Kind.PRESENT:
				prizes += 1
		if prizes < 2 + board.size() / 5:
			var kinds := [Pickup.Kind.SHIELD, Pickup.Kind.TURBO, Pickup.Kind.TURBO]
			if mode != Mode.TEAM:
				kinds.append(Pickup.Kind.GOLD)
			var sp: Vector3 = arena.spawn_points[randi() % arena.spawn_points.size()]
			_spawn_pickup(kinds[randi() % kinds.size()], sp + Vector3.UP * 14.0, Vector3.ZERO)

	var changed := false
	for pk: Pickup in pickups.values():
		var p := pk.global_position
		if p.y < 0.5 or pk.time_left <= 0.0:
			s_pickup_gone.rpc(pk.id, -1)
			continue
		_contain(pk)
		for r: Rider in list:
			if r.dead or r.info.tier >= 0 or not board.has(r.id):
				continue
			if (r.global_position + Vector3.UP).distance_to(p) < Tuning.EGG_COLLECT_DIST:
				var b: Dictionary = board[r.id]
				match pk.kind:
					Pickup.Kind.PRESENT:
						b.carrying += 1
					Pickup.Kind.GOLD:
						b.score += Tuning.GOLD_POINTS
						b.prizes += 1
						s_effect.rpc(r.id, Effect.GOLD)
					Pickup.Kind.SHIELD:
						b.prizes += 1
						s_effect.rpc(r.id, Effect.SHIELD_ON)
					Pickup.Kind.TURBO:
						b.prizes += 1
						s_effect.rpc(r.id, Effect.TURBO)
				s_pickup_gone.rpc(pk.id, r.id)
				changed = true
				break

	# Banking: land on the central ledge to turn carried presents into score.
	if mode == Mode.SANTA:
		for r: Rider in list:
			if r.dead or not board.has(r.id) or board[r.id].carrying <= 0 or not r.grounded:
				continue
			var p := r.global_position
			if Vector2(p.x, p.z).length() < Tuning.CENTRE_R and absf(p.y - Tuning.CENTRE_Y) < 2.0:
				var b: Dictionary = board[r.id]
				s_bank.rpc(r.id, b.carrying)
				b.presents += b.carrying
				b.score += b.carrying * Tuning.PRESENT_POINTS
				b.carrying = 0
				changed = true
	if changed:
		_push_board()

## Santa obeys the same law as everyone else: hit him from ABOVE and presents
## spill out; hit him level or from below and you bounce off his sleigh.
func _tick_santa(list: Array) -> void:
	var sp := Santa.path(santa.t)
	var now := Time.get_ticks_msec()
	for r: Rider in list:
		if r.dead or r.info.tier >= 0 or int(_santa_cd.get(r.id, 0)) > now:
			continue
		var d := r.global_position + Vector3.UP - sp
		if d.length() > Tuning.SANTA_HIT_DIST:
			continue
		_santa_cd[r.id] = now + 2000
		var success := r.global_position.y > sp.y
		var away := Vector3(d.x, 0.0, d.z)
		away = away.normalized() if away.length() > 0.01 else Vector3.RIGHT
		s_santa_hit.rpc(r.id, success, sp, away * (5.0 if success else Tuning.REBOUND_SPEED) + Vector3.UP * 6.0)
		if success:
			for i in Tuning.SANTA_SPILL:
				_spawn_pickup(Pickup.Kind.PRESENT, sp + Vector3.UP,
						Vector3(randf_range(-5, 5), randf_range(3, 7), randf_range(-5, 5)))
			if board.has(r.id):
				board[r.id].score += Tuning.SANTA_HIT_POINTS
				_push_board()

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
		Mode.SANTA:
			time_left -= delta
			if time_left <= 0.0:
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
		var count := mini(2 + wave + board.size(), 30)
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
	var rows := ranked()
	var winners := []
	match mode:
		Mode.FFA, Mode.SANTA:
			if rows.size() > 0:
				title = "%s WINS!" % rows[0].name
				winners.append(rows[0].name)
		Mode.TEAM:
			var a := team_eggs(0)
			var b := team_eggs(1)
			title = "DRAW!" if a == b else "%s TEAM WINS!" % Tuning.TEAM_NAMES[0 if a > b else 1]
			for row: Dictionary in rows:
				if a != b and row.team == (0 if a > b else 1):
					winners.append(row.name)
		Mode.COOP:
			title = "OVERRUN ON WAVE %d" % wave

	# Prizes: one silly trophy per stat, so more than the winner goes home happy.
	var awards := []
	for spec in [["kills", "SKY LORD", "most unseatings"], ["eggs", "EGG THIEF", "most eggs taken"],
			["presents", "SANTA'S NIGHTMARE", "most presents banked"], ["prizes", "MAGPIE", "most prizes grabbed"],
			["bounces", "PINBALL", "most rebounds"], ["lava", "LAVA MAGNET", "most lava baths"],
			["grabs", "TROLL'S FAVOURITE", "grabbed most often"],
			["best_streak", "UNSTOPPABLE", "longest streak"], ["crowns", "KINGSLAYER", "most leaders dethroned"]]:
		var best: Dictionary = {}
		for row: Dictionary in rows:
			if row[spec[0]] > 0 and (best.is_empty() or row[spec[0]] > best[spec[0]]):
				best = row
		if not best.is_empty():
			awards.append([spec[1], best.name, "%s (%d)" % [spec[2], best[spec[0]]], best.color])
	_end_t = 12.0 # scaled seconds: 1.6 s of slow-mo uses 0.4, the report then shows ~11.5 s
	Net.record_match(rows, winners)
	var mvp: Dictionary = rows[0] if rows.size() > 0 else {}
	s_over.rpc({"title": title, "awards": awards, "mvp": mvp.get("name", ""), "mvp_color": mvp.get("color", 0)})

## Byte-packed snapshot: 15 bytes per rider instead of ~60 as Variants, so a
## full 20-player + bots match stays inside ONE unfragmented UDP packet.
func _send_snapshot() -> void:
	var b := StreamPeerBuffer.new()
	b.put_u16(int(clampf(time_left, 0.0, 6000.0) * 10.0))
	b.put_u8(wave)
	b.put_float(santa.t if santa != null else 0.0)
	_put_pos(b, hand.position)
	b.put_u8(hand.state)
	b.put_u8(hand.target_id if hand.target_id >= 0 else 255)
	b.put_u8(riders.size())
	for r: Rider in riders.values():
		var s := r.get_state()
		var v: Vector3 = s[1]
		b.put_u8(r.id)
		_put_pos(b, s[0])
		b.put_8(clampi(roundi(v.x * 4.0), -127, 127))
		b.put_8(clampi(roundi(v.y * 4.0), -127, 127))
		b.put_8(clampi(roundi(v.z * 4.0), -127, 127))
		b.put_8(clampi(roundi(wrapf(s[2], -PI, PI) / PI * 127.0), -127, 127))
		b.put_8(clampi(roundi(float(s[3]) * 100.0), -127, 127))
		b.put_u8(s[4])
		b.put_u8(s[5])
	b.put_u8(eggs.size())
	for e: Egg in eggs.values():
		b.put_u16(e.id)
		_put_pos(b, e.global_position)
	b.put_u8(pickups.size())
	for pk: Pickup in pickups.values():
		b.put_u16(pk.id)
		_put_pos(b, pk.global_position)
	s_snapshot.rpc(b.data_array)

func _put_pos(b: StreamPeerBuffer, p: Vector3) -> void: # 2 cm resolution
	b.put_16(clampi(roundi(p.x * 50.0), -32767, 32767))
	b.put_16(clampi(roundi(p.y * 50.0), -32767, 32767))
	b.put_16(clampi(roundi(p.z * 50.0), -32767, 32767))

func _get_pos(b: StreamPeerBuffer) -> Vector3:
	var x := b.get_16()
	var y := b.get_16()
	var z := b.get_16()
	return Vector3(x, y, z) / 50.0

func _on_peer_left(pid: int) -> void:
	var rid: int = _peer_rider.get(pid, -1)
	_peer_rider.erase(pid)
	board.erase(rid)
	if riders.has(rid):
		s_remove_rider.rpc(rid)
	_push_board()

# ====================================================================== RPCs

## Client -> server, 30 Hz: "here is where my rider is".
@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_state(pos: Vector3, vel: Vector3, yaw: float, bank: float, flags: int, flaps: int) -> void:
	if not multiplayer.is_server():
		return
	var r: Rider = riders.get(_peer_rider.get(multiplayer.get_remote_sender_id(), -1))
	if r != null and not r.sim_local:
		r.net_update(pos, vel, yaw, bank, flags, flaps)

## Server -> clients, 30 Hz: everything that moves.
@rpc("authority", "call_remote", "unreliable_ordered")
func s_snapshot(data: PackedByteArray) -> void:
	var b := StreamPeerBuffer.new()
	b.data_array = data
	time_left = b.get_u16() / 10.0
	wave = b.get_u8()
	var st := b.get_float()
	if santa != null:
		santa.t = st
	hand.net_pos = _get_pos(b)
	hand.state = b.get_u8()
	var target := b.get_u8()
	hand.target_id = -1 if target == 255 else target
	for i in b.get_u8():
		var r: Rider = riders.get(b.get_u8())
		var pos := _get_pos(b)
		var vx := b.get_8()
		var vy := b.get_8()
		var vz := b.get_8()
		var yaw := b.get_8() / 127.0 * PI
		var bank := b.get_8() / 100.0
		var flags := b.get_u8()
		var flaps := b.get_u8()
		if r != null and not r.sim_local:
			r.net_update(pos, Vector3(vx, vy, vz) / 4.0, yaw, bank, flags, flaps)
	for i in b.get_u8():
		var e: Egg = eggs.get(b.get_u16())
		var pos := _get_pos(b)
		if e != null:
			e.net_pos = pos
	for i in b.get_u8():
		var pk: Pickup = pickups.get(b.get_u16())
		var pos := _get_pos(b)
		if pk != null:
			pk.net_pos = pos

@rpc("authority", "call_local", "reliable")
func s_board(p_board: Dictionary) -> void:
	board = p_board
	for rid: int in riders:
		if board.has(rid):
			riders[rid].set_carry(board[rid].carrying)

@rpc("authority", "call_local", "reliable")
func s_banner(text: String) -> void:
	banner = text
	banner_t = 2.8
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
	r.set_crown(rid == crown_id)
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
	var killer_r: Rider = riders.get(killer_id)
	var push := Vector3.ZERO
	if killer_r != null:
		push = r.global_position - killer_r.global_position
		push.y = 0.0
	Ragdoll.spawn(self, r, push, arena)
	if cause == Cause.CLASH:
		Sfx.play("kill", pos, -4.0)
		Sfx.play("oof", pos, 6.0)
		var killer: Rider = riders.get(killer_id)
		_say("%s unseated %s" % [display_name(killer_id, killer.info if killer != null else {}), display_name(vid, info)])
		if vid == local_id or killer_id == local_id:
			Fx.hitstop(get_tree(), Tuning.HITSTOP)
			cam.add_trauma(0.75)
	else:
		Sfx.play("aargh", pos, 6.0)
		if arena.map == Arena.MAGMA:
			Sfx.play("lava", pos)
			Fx.burst(self, Vector3(pos.x, 0.3, pos.z), [Color(1, 0.5, 0.1), Color(1, 0.85, 0.3)], 24, 7.0)
		else:
			Fx.burst(self, Vector3(pos.x, 0.5, pos.z), [Color.WHITE, Color(0.85, 0.9, 1.0)], 24, 6.0)
		_say("%s %s" % [display_name(vid, info), arena.fall_text])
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
func s_pickup_spawn(pid: int, kind: int, pos: Vector3, vel: Vector3) -> void:
	var pk := Pickup.new()
	pk.setup(pid, kind, multiplayer.is_server())
	pk.position = pos
	pk.net_pos = pos
	pk.linear_velocity = vel
	add_child(pk)
	pickups[pid] = pk

## by = rider id that collected it, or -1 if it expired / fell in the lava.
@rpc("authority", "call_local", "reliable")
func s_pickup_gone(pid: int, by: int) -> void:
	var pk: Pickup = pickups.get(pid)
	if pk == null:
		return
	if by >= 0:
		Fx.burst(self, pk.global_position, [pk.color, Color.WHITE, Color(1, 0.85, 0.2)], 14, 6.0)
		Sfx.play("egg" if pk.kind == Pickup.Kind.PRESENT else "prize", pk.global_position)
		if pk.kind != Pickup.Kind.PRESENT:
			_say("%s grabbed %s" % [display_name(by), Pickup.LABELS[pk.kind]])
		if by == local_id and pk.kind != Pickup.Kind.PRESENT:
			banner = Pickup.LABELS[pk.kind]
			banner_t = 1.6
	pickups.erase(pid)
	pk.queue_free()

@rpc("authority", "call_local", "reliable")
func s_effect(rid: int, effect: int) -> void:
	var r: Rider = riders.get(rid)
	if r == null:
		return
	match effect:
		Effect.SHIELD_ON:
			r.shield = true
		Effect.SHIELD_POP:
			r.shield = false
			Sfx.play("shield", r.global_position)
			Fx.burst(self, r.global_position + Vector3.UP * 1.5, [Color(0.3, 0.9, 1.0), Color.WHITE], 26, 8.0)
			_say("%s's shield saved them" % display_name(rid, r.info))
		Effect.TURBO:
			r.turbo_t = Tuning.TURBO_TIME
		Effect.GOLD:
			Fx.burst(self, r.global_position + Vector3.UP * 1.5, [Color(1.0, 0.82, 0.15), Color.WHITE], 30, 8.0)

@rpc("authority", "call_local", "reliable")
func s_santa_hit(rid: int, success: bool, pos: Vector3, vel: Vector3) -> void:
	var r: Rider = riders.get(rid)
	if r != null and r.sim_local:
		r.velocity = vel
	if santa != null:
		santa.hit_flash()
	Sfx.play("clash", pos)
	if success:
		Fx.burst(self, pos, [Color(0.9, 0.1, 0.1), Color(0.1, 0.75, 0.25), Color(1.0, 0.8, 0.1), Color.WHITE], 30, 9.0)
		_say("%s raided Santa's sleigh!" % display_name(rid))
	else:
		Sfx.play("hoho", pos, 4.0)
		_say("Santa bounced %s  -  hit him from ABOVE" % display_name(rid))
	if rid == local_id:
		cam.add_trauma(0.5)

@rpc("authority", "call_local", "reliable")
func s_bank(rid: int, count: int) -> void:
	var r: Rider = riders.get(rid)
	if r != null:
		Fx.burst(self, r.global_position + Vector3.UP * 2.0, [Color(1.0, 0.8, 0.1), Color(0.9, 0.1, 0.1), Color(0.1, 0.75, 0.25)], 10 + count * 6, 8.0)
		Sfx.play("bank", r.global_position)
	_say("%s banked %d present%s" % [display_name(rid), count, "" if count == 1 else "s"])
	if rid == local_id:
		banner = "BANKED  +%d" % (count * Tuning.PRESENT_POINTS)
		banner_t = 1.6

@rpc("authority", "call_local", "reliable")
func s_crown(new_id: int, old_id: int) -> void:
	crown_id = new_id
	if riders.has(old_id):
		riders[old_id].set_crown(false)
	if riders.has(new_id):
		riders[new_id].set_crown(true)
	if board.has(new_id):
		_say("%s takes the crown" % board[new_id].name)
		if new_id == local_id:
			banner = "YOU HAVE THE CROWN"
			banner_t = 1.8
			Sfx.play("crown")

@rpc("authority", "call_local", "reliable")
func s_over(p_results: Dictionary) -> void:
	over = true
	results = p_results
	over_ms = Time.get_ticks_msec()
	Sfx.set_music("")
	# Slow-motion finish: the last second plays out at quarter speed, then
	# the scene freezes behind the match report.
	Fx.base_scale = 0.25
	Engine.time_scale = 0.25
	cam.add_trauma(0.6)
	get_tree().create_timer(1.6, true, false, true).timeout.connect(func() -> void:
		Fx.base_scale = 1.0
		Engine.time_scale = 1.0
		frozen = true)
	Sfx.play("over")

func debug_print() -> void:
	var parts := []
	for r: Rider in riders.values():
		parts.append("%d%s(%.0f,%.0f,%.0f)" % [r.id, "L" if r.sim_local else "r", r.global_position.x, r.global_position.y, r.global_position.z])
	var scores := []
	for rid: int in board:
		scores.append("%d:%d/%dL/%de/%dp+%d" % [rid, board[rid].score, board[rid].lives, board[rid].eggs, board[rid].presents, board[rid].carrying])
	print("[%s t=%.0f wave=%d over=%s music=%s] riders=%d %s eggs=%d pickups=%d hand=%d board=%s" % [
		"SRV" if multiplayer.is_server() else "CLI", time_left, wave, over, Sfx._track if Sfx._music.playing else "-", riders.size(), " ".join(parts.slice(0, 5)), eggs.size(), pickups.size(), hand.state, " ".join(scores.slice(0, 8))])
