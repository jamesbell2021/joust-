class_name Tuning
extends RefCounted
## Every gameplay number lives here so balance passes never mean hunting
## through systems code.

# --- Arena ---
const ARENA_RADIUS := 60.0
const ARENA_CEILING := 46.0
## The central ledge: spawn hub, and the bank in Steal Santa's Presents.
const CENTRE_Y := 16.0
const CENTRE_R := 10.0
const LAVA_KILL_Y := 0.7
const FIELD_BOUNCE := 0.8

# --- Flight ---
const GRAVITY := 17.0
const TERMINAL_FALL := 16.0
const MAX_RISE := 11.0
const FLAP_COOLDOWN := 0.12
const FLAP_FORWARD_BOOST := 2.0
## Fraction of downward speed kept when a flap lands. Low = a single tap
## reliably arrests a dive, which is what makes tap-to-flap feel responsive.
const FALL_CANCEL := 0.25
const AIR_MAX_SPEED := 14.0
const AIR_ACCEL := 7.0
const AIR_DRAG := 0.25
## How fast velocity swings round to match heading. Low = drifty momentum.
const AIR_ALIGN := 1.6
const AIR_TURN := 2.3
const MAX_BANK := 0.6
const BANK_RATE := 2.6

# --- Ground ---
const RUN_SPEED := 9.0
const GROUND_ACCEL := 30.0
const GROUND_BRAKE := 22.0
const SKID_FRICTION := 14.0
const GROUND_TURN := 4.2

# --- Combat ---
const RIVAL_RANGE := 16.0
const SOFT_LOCK_RANGE := 6.0
const SOFT_LOCK_ACCEL := 9.0
const SOFT_LOCK_MAX_DY := 3.0
const CLASH_DIST := 1.7
const CLASH_DY := 2.4
## Lance height difference below which a clash is a draw (rebound).
const CLASH_LEVEL := 0.45
const REBOUND_SPEED := 13.0
const REBOUND_UP := 4.0
const HITSTOP := 0.03
const SPAWN_INVULN := 2.0

# --- Eggs ---
const EGG_HATCH_TIME := 8.0
const EGG_COLLECT_DIST := 1.8
const RESPAWN_DELAY := 2.5

# --- Troll hand ---
const HAND_TRIGGER_Y := 4.5
const HAND_MAX_Y := 4.0
const HAND_DEPTH := 12.0
const GRAB_SINK := 3.0
const GRAB_STRUGGLE := 0.35
const GRAB_ESCAPE_FLAPS := 6
const GRAB_ESCAPE_VY := 9.0

# --- Rules ---
const MATCH_TIME := 240.0
const START_LIVES := 5
const TEAM_EGG_TARGET := 15
const KILL_POINTS := [500, 500, 750, 1500] # player, bounder, hunter, shadow lord
const EGG_POINTS := 250

# --- Prizes, streaks, Santa ---
const PRIZE_INTERVAL := 9.0
const PICKUP_LIFE := 25.0
const GOLD_POINTS := 500
const TURBO_TIME := 8.0
const TURBO_SPEED := 1.35
const TURBO_FLAP := 1.2
const STREAK_AT := 3
const STREAK_BOUNTY := 500
const CROWN_BOUNTY := 300
const SANTA_SPEED := 0.2 # radians per second round the circuit
const SANTA_HIT_DIST := 3.6
const SANTA_SPILL := 4
const SANTA_HIT_POINTS := 50
const PRESENT_POINTS := 200
const MAX_CARRY_SPILL := 8

# --- Mount archetypes ---
const MOUNTS := [
	{"name": "Ostrich", "flap": 7.5, "gravity": 1.0, "turn": 1.0, "speed": 1.0, "kb_out": 1.0, "kb_in": 1.0},
	{"name": "Stork", "flap": 7.0, "gravity": 0.85, "turn": 1.3, "speed": 1.08, "kb_out": 0.8, "kb_in": 1.25},
	{"name": "Buzzard", "flap": 8.2, "gravity": 1.15, "turn": 0.8, "speed": 0.95, "kb_out": 1.5, "kb_in": 0.7},
]

const COLOR_NAMES := ["Crimson", "Cobalt", "Gold", "Emerald", "Orange", "Violet", "Cyan", "Magenta", "Lime", "Pink",
		"Teal", "Sky", "Brown", "White", "Navy", "Olive", "Peach", "Lavender", "Mint", "Maroon"]
const COLORS := [
	Color(0.86, 0.08, 0.16), Color(0.10, 0.30, 0.95), Color(1.0, 0.80, 0.10), Color(0.10, 0.80, 0.35),
	Color(1.0, 0.45, 0.05), Color(0.58, 0.25, 0.95), Color(0.10, 0.85, 0.95), Color(0.95, 0.20, 0.75),
	Color(0.60, 0.95, 0.10), Color(1.0, 0.55, 0.75), Color(0.0, 0.60, 0.55), Color(0.45, 0.70, 1.0),
	Color(0.60, 0.35, 0.15), Color(0.95, 0.95, 0.95), Color(0.15, 0.15, 0.60), Color(0.55, 0.60, 0.15),
	Color(1.0, 0.75, 0.55), Color(0.75, 0.65, 1.0), Color(0.55, 1.0, 0.75), Color(0.55, 0.05, 0.25),
]
const TEAM_NAMES := ["RED", "BLUE"]
const TEAM_COLORS := [Color(0.86, 0.08, 0.16), Color(0.10, 0.30, 0.95)]
const TIER_NAMES := ["Bounder", "Hunter", "Shadow Lord"]
const TIER_COLORS := [Color(0.95, 0.25, 0.15), Color(0.80, 0.82, 0.88), Color(0.35, 0.45, 1.0)]

const TIP_ABOVE := Color(0.2, 1.0, 0.3)
const TIP_LEVEL := Color(1.0, 0.75, 0.1)
const TIP_BELOW := Color(1.0, 0.15, 0.1)
