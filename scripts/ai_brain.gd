class_name AIBrain
extends RefCounted
## Drives a Rider through the same virtual gamepad a human uses, so AI obeys
## identical physics. Difficulty is purely reaction rate + altitude intent:
##  0 Bounder     - wanders, only fights what blunders close, sloppy height
##  1 Hunter      - seeks the nearest foe and tries to arrive slightly above
##  2 Shadow Lord - arena-wide aggro, fast flapping, arrives well above

const FLAP_INTERVAL := [0.34, 0.25, 0.17]
const AGGRO := [14.0, 45.0, 200.0]
const ALT_BIAS := [0.0, 1.2, 2.0]
const THROTTLE := [0.55, 0.9, 1.0]

var tier := 0
var collects_eggs := false

var _wander := Vector3(0, 16, 0)
var _wander_t := 0.0
var _flap_t := 0.0
var _alt_noise := 0.0
var _unstick_t := 0.0
var _ceiling := 28.0

## Dev flag (--test-low): makes AI skim the lava so the troll hand can be tested.
static var debug_low := false
## Dev flag (--autopilot): AI flies the host's own rider (for unattended tests).
static var debug_autopilot := false

func _init(p_tier: int, p_collects_eggs: bool) -> void:
	tier = p_tier
	collects_eggs = p_collects_eggs

func think(r: Rider, joust: JoustMatch, delta: float) -> void:
	_wander_t -= delta
	_flap_t -= delta
	var pos := r.global_position
	var goal := _wander
	var have_target := false

	if collects_eggs:
		var best := 30.0
		for e: Egg in joust.eggs.values():
			if not joust.can_collect(r, e):
				continue
			var d := pos.distance_to(e.global_position)
			if d < best:
				best = d
				goal = e.global_position + Vector3.UP * 0.3
				have_target = true

	# Prizes and presents are worth a detour for anything that can use them.
	if collects_eggs and not have_target:
		var best_p := 34.0
		for pk: Pickup in joust.pickups.values():
			var d := pos.distance_to(pk.global_position)
			if d < best_p and pk.global_position.y > 2.0:
				best_p = d
				goal = pk.global_position + Vector3.UP * 0.3
				have_target = true
	if collects_eggs and not have_target and joust.mode == JoustMatch.Mode.SANTA:
		var carrying: int = joust.board[r.id].carrying if joust.board.has(r.id) else 0
		if carrying >= 1:
			# Bank at the tree: come in high, then stop flapping over the
			# ledge and drop onto it, beside the trunk rather than into it.
			var spot := Vector3(cos(r.id * 1.7) * 5.5, 0.0, sin(r.id * 1.7) * 5.5)
			var flat_d := Vector2(pos.x - spot.x, pos.z - spot.z).length()
			goal = spot + Vector3.UP * (Tuning.CENTRE_Y + 4.0 if flat_d > 7.0 else Tuning.CENTRE_Y - 2.0)
		else:
			# Aim where the sleigh WILL be, and arrive just above it.
			var lead := clampf(pos.distance_to(joust.santa_pos()) / 12.0, 0.0, 4.0)
			goal = joust.santa_pos(lead) + Vector3.UP * 1.5
		have_target = true

	if not have_target:
		var foe: Rider = joust.nearest_hostile(r, AGGRO[tier])
		if foe != null:
			goal = foe.global_position + foe.velocity * 0.3
			goal.y = foe.global_position.y + ALT_BIAS[tier] + _alt_noise
			have_target = true

	var flat_to_wander := Vector2(_wander.x - pos.x, _wander.z - pos.z).length()
	if _wander_t <= 0.0 or flat_to_wander < 4.0:
		var ang := randf() * TAU
		var rad := randf_range(5.0, Tuning.ARENA_RADIUS - 12.0)
		_wander = Vector3(cos(ang) * rad, randf_range(8.0, 36.0), sin(ang) * rad)
		_wander_t = randf_range(4.0, 8.0)
		_alt_noise = randf_range(-1.5, 1.5) * float(2 - tier)
		_ceiling = randf_range(22.0, 40.0)

	# Stay off the energy field and out of the troll's reach.
	if Vector2(pos.x, pos.z).length() > Tuning.ARENA_RADIUS - 7.0:
		goal = Vector3(0.0, goal.y, 0.0)
	# Wedged under a ledge: stop flapping and slide out sideways for a moment.
	_unstick_t -= delta
	if r.is_on_ceiling() and _unstick_t <= 0.0:
		_unstick_t = 1.2
		var out := Vector3(pos.x, 0.0, pos.z).normalized().rotated(Vector3.UP, randf_range(-1.0, 1.0))
		_wander = pos + out * 14.0 - Vector3.UP * 3.0
		_wander_t = 3.0
	if _unstick_t > 0.0:
		goal = _wander
	# A personal, re-rolled altitude cap stops two AIs out-climbing each other
	# forever and makes them periodically beatable from above.
	var want_y := clampf(goal.y, 6.5, _ceiling)
	if debug_low:
		want_y = 2.5

	var dx := goal.x - pos.x
	var dz := goal.z - pos.z
	var desired_yaw := atan2(-dx, -dz)
	var diff := wrapf(desired_yaw - r.yaw, -PI, PI)
	r.in_turn = clampf(-diff * 2.0, -1.0, 1.0)
	r.in_throttle = THROTTLE[tier]

	var should_flap := pos.y < want_y and r.velocity.y < 2.0 and (_unstick_t <= 0.0 or pos.y < 6.5)
	if r.grabbed:
		should_flap = true
	if should_flap and _flap_t <= 0.0:
		r.in_flap = true
		_flap_t = FLAP_INTERVAL[tier] * randf_range(0.85, 1.35)
