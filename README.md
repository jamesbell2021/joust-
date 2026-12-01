# Voxel Joust

3D third-person LAN reimagining of *Joust* for up to 20 players (bots fill empty seats). Godot 4.5 (GL Compatibility renderer), GDScript only, no art or audio assets: every mesh and sound is generated in code.

## Run it

1. Open Godot 4.5 or newer, **Import**, pick `project.godot`.
2. Press **F5**.
3. **Host Game** on one PC (set mode and bots in the lobby, then Start).
4. Other PCs on the same network see the game under **LAN games** and double-click it.

Solo: Host Game, Start. Bots top the arena up to the number set in the lobby (default 8 riders).

Menu music: put `golden_eggs_and_lava.mp3` (or `menu.mp3` / `menu.ogg`) in a `music/` folder and it loops on the menu and lobby.

| Action | Keyboard | Gamepad |
|---|---|---|
| Flap (tap, holding does nothing) | Space | A / RB / RT |
| Bank left / right | A D or arrows | Left stick |
| Speed up / brake | W S or arrows | Left stick |
| Leave match | Esc | |

## Rules

- **The higher lance wins.** Level lances (within 0.45 m) rebound. The lance tip and HUD brackets show it: green = you are higher, amber = level, red = you are lower.
- An unseated rider drops an egg. An enemy who grabs it confirms the knockout and scores. Left for 8 s it hatches: players come back without losing a mount, wave enemies come back one tier meaner.
- Lava kills outright. Hover low for too long and the Lava Troll grabs you: mash flap 6 times to break free.
- **Free-For-All**: 4 minutes, 5 mounts, 500 per unseating + 250 per egg.
- **Team Egg Hoard**: only eggs score, first team to 15 or most at 4 minutes.
- **Steal Santa's Presents**: Santa's sleigh laps the cavern. Hit him from above and presents spill out; hit him level or from below and you bounce off. Grab presents, then land on the central ledge by the tree to bank them (200 each). Get unseated and everything you carry is scattered for the others.
- **Co-op Waves**: Bounders, Hunters and Shadow Lords in rising waves until everyone is out of mounts.

## Prizes and leaderboard

- Prize drops fall onto random ledges: **Golden Egg** (+500), **Shield** (survive one lost joust), **Turbo Wings** (8 s of speed and lift).
- Three unseatings without dying is a **rampage**; ending someone's rampage pays a 500 bounty.
- Every match ends with a prize-giving (Sky Lord, Egg Thief, Lava Magnet, Troll's Favourite and more).
- The **Hall of Fame** is saved on the host PC (`user://leaderboard.json`) and shown to everyone in its lobby.
- **Christmas theme** (lobby tick box): snow, snowy ledges, a tree and Santa hats.

## Networking

- Listen-server over ENet on UDP **7778**, 60 Hz physics, 30 Hz snapshots, byte-packed to 15 bytes per rider so a full 20-player match fits in one UDP packet.
- Discovery: the host broadcasts a JSON beacon on UDP **7777** once a second. Allow Godot through the firewall on private networks on every PC, or use **Join by IP**.
- Each peer simulates its own rider (instant flaps); the server alone decides clashes, kills, eggs, scores, AI and the troll.
- Two copies on one PC: the second cannot bind the discovery port, so join with `127.0.0.1`.

## Where things are

| File | What |
|---|---|
| `scripts/tuning.gd` | Every gameplay number |
| `scripts/rider.gd` | Flight/ground physics, soft-lock, animation |
| `scripts/match.gd` | Server authority, rules, all gameplay RPCs |
| `scripts/net.gd` | ENet session, lobby, LAN discovery |
| `scripts/ai_brain.gd` | Bounder / Hunter / Shadow Lord |
| `scripts/mount_models.gd`, `voxel_lib.gd` | Procedural voxel meshes |
| `scripts/arena.gd`, `troll_hand.gd`, `egg.gd`, `pickup.gd`, `santa.gd` | World pieces |
| `scripts/hud.gd`, `menu.gd`, `chase_camera.gd`, `fx.gd`, `sfx.gd` | Presentation |

Dev flags after `--` (see `scripts/main.gd`): `--autohost --bots=4 --mode=0 --autopilot --log --quit-after=30`, `--autojoin=IP`.
