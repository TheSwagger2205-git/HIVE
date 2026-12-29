# HIVE — Autonomous Mining Drone Network

**Deploy. Mine. Return. Repeat.**

HIVE is a CC: Tweaked project for an autonomous mining turtle fleet, developed in the Aero SMP 2 modpack.

## Current version: v0.6.1 — headquarters mine configuration

- Four-host GPS network
- Wireless drone registration by computer ID
- Live coordinates, fuel, inventory slot usage, and online/offline status
- Selectable fleet pages and touchscreen drone controls
- Single-line role installer with automatic startup
- Explicit bounded strip-mining missions, optional descent to a target Y, and face-connected ore scanning
- Breadcrumb return, fuel reserve, and early inventory stop
- Optional docking mode with cargo unloading, refuelling, and resuming an interrupted mining trip
- HQ-managed mine registries (optional standalone legacy registry), dig-free transit corridors, and cuboid-restricted automatic mining
- Automatic dock GPS registration and saved completed-lane checkpoints
- Touchscreen mine assignment, deploy, pause, resume, recall and recall-all
- Strip-mining Y presets and exact-size quarry jobs with top/bottom Y configuration
- No movement on boot; interrupted mid-lane movement is not automatically recovered

## Quick start

All computers need an Ender Modem (a normal wireless modem works for nearby testing). Use an Advanced Computer with an attached Advanced Monitor for HQ, and an Advanced Mining Turtle with a modem and pickaxe for each drone.

Keep all hosts and active drones chunk-loaded. The test fleet should stay in the same dimension.

### 1. GPS constellation

Place four stationary computers at non-coplanar positions. Example computer blocks:

| Host | X | Y | Z |
| --- | ---: | ---: | ---: |
| 1 | 100 | 70 | 100 |
| 2 | 110 | 70 | 100 |
| 3 | 100 | 70 | 110 |
| 4 | 100 | 80 | 100 |

Attach a modem to each. In each computer shell, install the GPS role with its **actual computer block coordinates** (F3 targeted block), not the example coordinates:

```sh
wget run https://raw.githubusercontent.com/TheSwagger2205-git/HIVE/main/install.lua gps 100 70 100
```

Repeat for all four computers with their respective coordinates. Verify on the turtle:

```sh
gps locate
```

### 2. Headquarters

Connect a monitor (3 wide × 2 tall recommended) and Ender Modem directly to an Advanced Computer. Run:

```sh
wget run https://raw.githubusercontent.com/TheSwagger2205-git/HIVE/main/install.lua controller
```

### 3. Drone

On your Advanced Mining Turtle equipped with an Ender Modem:

```sh
label set HIVE-001
wget run https://raw.githubusercontent.com/TheSwagger2205-git/HIVE/main/install.lua drone
```

Use a unique label per turtle. Without a label, HIVE generates one from the computer ID. Headquarters should display the drone within a few seconds.

### First mining mission

Update both the controller and drone using the installer commands above (hold Ctrl+T to stop their running programs first). The drone initially remains idle. Stop it with Ctrl+T, put fuel in its selected inventory slot, and use the built-in `refuel` command. Keep at least two inventory slots empty.

Place the turtle **away from the base**, facing a natural stone wall or a clear mining lane, with no valuables, other turtles, or water/lava nearby. The launch position is where it returns. On a fresh creative test, start with 8 blocks:

```sh
/hive/drone.lua mine 8
```

This scans connected ores beside the tunnel at its current Y and returns to the launch block, restoring the initial heading. For a test with a downward shaft to Y 60, use:

```sh
/hive/drone.lua mine 8 60
```

The optional Y must be at or below your current position, and no more than 160 blocks lower. Use a disposable test area, not your docking bay. Length is capped at 64; vein exploration follows exposed, face-connected ores without a fixed depth or block-count cap, subject to return fuel, inventory, docking and route safety. It only detects exposed, face-connected ores, including many modded ores via common tags and name fallback. It cannot find all hidden or unusually untagged ores.

The turtle refuses unrecognized tunnel blocks, known fluids, bedrock and waterlogged blocks; this is not a guarantee against liquids, falling blocks, or player-built structures made from natural blocks. It conserves a 12-move fuel buffer and stops outbound activity with 15 occupied inventory slots. It returns along the successful-movement trail without digging on the way home; a blocked return requires manual recovery. No resources are discarded.

**Do not reboot, break, or terminate a drone mid-mission:** movement history is currently in memory only. If interrupted, find it using the last reported GPS position and recover it manually. Do not start a fresh mission until you have verified its position and heading. Ctrl+T is available for emergencies, but is not a recall command. Telemetry continues once the mission finishes.

## Autonomous dock mode (v0.3)

Build a simple dock using normal chests (or barrels):

```text
   [ Cargo chest ]
   [    Turtle   ]  -> clear departure block -> mining lane
   [ Fuel chest  ]
```

The turtle must start directly between the two containers, facing a clear block away from the base. Put coal or charcoal in the lower chest and leave room in the upper chest. Do not put tools or items you want to keep inside the turtle inventory: dock mode unloads all cargo, even items already present at launch.

Update both HQ and turtle, then stop the turtle's idle telemetry with Ctrl+T. Start a bounded docking mission:

```sh
/hive/drone.lua dock 16
```

Optional target depth:

```sh
/hive/drone.lua dock 16 60
```

The turtle unloads its inventory and refuels to at least 512 fuel (or a calculated higher target when required and supported by its fuel capacity). It leaves the dock through the clear block ahead, **then** descends if a target Y is provided. It mines the requested tunnel length beyond that departure block.

When the inventory reaches its outbound threshold or fuel needs attention, the turtle returns along its breadcrumbs, unloads and refuels, then travels the same cleared path back to the exact previous mining position and orientation. It resumes the same bounded mission, including any interrupted vein scan. At mission completion it returns to the dock, unloads and tops up fuel, and stays there reporting telemetry.

The dashboard now reports completed dock services (`D`), including initial and final servicing. A complete uncomplicated trip normally shows D: 2; interrupted/resumed missions show more.

If a chest is missing/full, the fuel chest is empty, the fuel is invalid, or the path becomes blocked, the drone stops or returns safely where possible and reports a reason. No items are intentionally dropped into the world; the expected chest must be detected before each transfer. Keep the dock and route loaded and clear. The code only accepts normal chests, trapped chests and barrels; modded containers are not supported yet. Use coal or charcoal for initial tests.

This is not a continuous mining scheduler. A new mission must be launched explicitly when the current one is done. Manual `mine` mode still works. Do not interrupt an active mission except in an emergency; return/resume paths are still in memory only. Full restart recovery is a later milestone.

## Continuous mining with protected bases (v0.4)

**Use `auto` mode for production-style mining.** The legacy `mine` and `dock` commands are still available for manual testing and do not enforce a mine boundary.

Mines can be configured directly on headquarters. Alternatively, a legacy mine can have a stationary computer with an Ender Modem. The computer advertises a named, inclusive rectangular GPS cuboid. It does not need its own GPS fix and can boot before the GPS hosts (drones still need GPS). It does not need to be physically inside the mine. Install it using two opposite corners:

```sh
wget run https://raw.githubusercontent.com/TheSwagger2205-git/HIVE/main/install.lua mine MINE-01 96 55 110 104 65 124
```

These are EXAMPLE coordinates, not your actual world. Set X/Y/Z corners to the exact area authorized for excavation; don't include any base or structures. Initial mine sides are capped at 256 horizontal blocks per axis per registry; Y can be -64 through 319. Host configurations are snapshots at mission launch. Reinstall the registry with new bounds and restart the drone mission from its dock to expand a mine; changed bounds begin a fresh lane plan, so previously cleared tunnels may be revisited.

### Safe transit example

For the example above, a dock at **100,70,100 facing south (+Z)** is aligned with the zone. Keep these passage blocks empty before deployment:

- Departure: 100,70,101.
- Vertical shaft: X=100, Z=101, from Y=70 down to Y=60.
- Horizontal corridor at Y=60: X=100, Z=102 through 109.
- First authorized mining block: 100,60,110.

The drone moves through existing corridors only; it refuses to dig transit blocks. It enters the near side of the zone, excavates a header inside the zone and creates longitudinal tunnels every three blocks, including the last edge lane if necessary. It checks GPS before every dig and mining move. Ordinary excavation remains restricted to the registered cuboid, while a face-connected ore vein may be followed beyond any X/Y/Z boundary. Outside the zone, only recognized ores may be dug; ordinary blocks are not mined to reach hidden ore. User-placed ore can also be mined if connected.

The v0.4.2 ore algorithm revision restarts existing completed-lane checkpoints once so it can revisit old tunnels and collect eligible ore. The initial fuel target includes a small vein allowance, and docking raises it as a long vein requires more return/replay fuel, up to turtle fuel capacity. No additional chunks are force-loaded; keep vein excursions loaded or recover manually if necessary.

The zone must be directly ahead of the dock relative to its registered facing, spanning the dock's perpendicular coordinate. Mining begins at least two blocks ahead, with up to 512 blocks of forward transit and 160 blocks of vertical transit. The example uses a downward shaft; an upward clear shaft is also supported. No digging occurs in the access corridor.

### Plug-and-play drone

Install the drone while it is sitting between its output chest and fuel chest. If it has no computer label, it assigns its own ID-based HIVE label. It saves the dock's GPS coordinates to `/hive/home.dat` without moving. On first auto launch it calibrates its heading with a single clear forward-and-back step, then saves that heading. Future auto missions must launch at the same dock facing the same direction. If no dock was found during installation, it registers when an auto mission starts at a complete dock.

On the turtle, stop idle telemetry with Ctrl+T, then run:

```sh
/hive/drone.lua auto MINE-01 60
```

Optionally append a shaft offset to the command: `/hive/drone.lua auto MINE-01 60 6` travels six clear blocks straight ahead of the dock before changing Y instead of the default one block. The shaft must be before the near edge of the authorized zone. All of these access blocks must already be clear.

The drone repeatedly excavates one lane, returns, unloads and refuels, saves a completed-lane checkpoint, and launches the next lane. It also services itself mid-lane as needed. When there are no more lanes it stays docked and reports ZONE_DONE. It does not start a new lane after a mission failure. Assign one drone per mine and Y level for now; automatic area reservations between drones are not implemented. Choose separated Y bands if several levels use overlapping cuboids, because vein excursions can span several blocks.

### Restart behaviour and safeguards

- Completed lanes are saved in `/hive/auto-progress.dat`. At rest, reboot starts telemetry only. Explicitly rerun the same auto command to continue from the next completed checkpoint. Idle drones also retry GPS-based home registration when sitting at an unregistered dock.
- If interrupted during travel or mining, the active marker indicates recovery is needed. Locate and move the turtle back to its registered dock, face the original direction, then rerun the same auto command. The incomplete lane is retried rather than guessing the remaining movement history.
- GPS loss pauses excavation in WAIT_GPS and retries indefinitely (without moving while waiting). If the recovered fix matches the tracked position, it resumes automatically; a mismatch stops motion for manual recovery. A commanded auto mission also waits at startup for a GPS fix and a reachable mine registry (WAIT_MINE), instead of crashing. GPS is verified before digging, while clear transit telemetry reports movement-tracked coordinates.
- Keep the dock, transit shaft, mine zone, GPS hosts and mine registry chunk-loaded. HIVE cannot force-load chunks itself. If CC:Tweaked refuses movement into an unloaded destination, HIVE reports OUT_OF_BOUNDS (including attempted chunk coordinates when known), stops the mission and returns along the existing path if possible. If the return route unloads too, manual recovery is needed. A drone whose own chunk unloads may stop executing entirely and appear OFFLINE; this is not detectable reliably from the drone itself. For creative tests, use vanilla `/forceload` over the needed X/Z regions. Closed single-player worlds cannot continue mining.
- The mine registry is a trusted-world service, not authenticated. Do not rely on it to protect a base on an adversarial multiplayer server. Keep players and contraptions from moving turtles during a mission; GPS does not measure orientation.
- Do not use manual mining modes near your base; they intentionally retain the original behavior.
- To relocate a drone, only while safely stopped at a dock, explicitly clear its home, progress, and active data files **and their .bak copies**, then reinstall or restart at its new dock. This intentionally discards mission history.

## Touchscreen fleet management (v0.5)

Update headquarters and each drone. If importing an existing standalone mine, its registry needs v0.5 or later for automatic discovery on the monitor. GPS hosts need no software change. Stop active mining only after return; do not terminate a drone underground to update.

Use a 3×2 (or larger) advanced monitor; the interface needs at least 36×15 characters at text scale 0.5. HQ announces itself as HIVE-HQ on Rednet. An idle drone automatically discovers the HQ and saves its computer ID to `/hive/hq.dat`. Wait for the drone and mine registry to appear, then touch a drone row.

- **MINE>** cycles through HQ-managed and online legacy mines.
- **Mining Y ±** sets the strip-mining level inside the selected mine's Y bounds. LEVEL> cycles presets (-58, -16, 0, 16, 48, 60, 96) that fall within the registered Y bounds.
- **Shaft start ±** is the number of clear blocks forward from the dock before changing vertical level (default 1). It is not the Y coordinate of the shaft. Touch the label for help.
- **EXP:ON/OFF** chooses forward-only expansion versus fixed mine boundaries. Default is OFF.
- **DEPLOY** starts the continuous lane mission from its registered dock; assignment settings are saved on HQ.
- **PAUSE** stops new outbound movements and digs at a safe checkpoint; it does not interrupt an active turtle operation or the safe return path.
- **RESUME** continues a paused active mission.
- **RECALL** requests safe return to the registered dock, unload and refuel, then remain idle.
- **RECALL ALL** sends that request to every currently online paired drone reporting an active mission.

The HQ shows command acknowledgements. Acknowledgement means the drone accepted the request, not that it has finished acting. If GPS is lost while the turtle is mining, recall may wait for a verified GPS fix before it can continue safely. If movement is blocked, the status reports the issue; recover manually if necessary. After an interrupted or recalled lane, re-deploying the same mine/level retries the unfinished lane from the beginning and skips completed checkpoints for the most recent matching assignment (changing mine or level begins a new checkpoint plan).

Mine bounds limit ordinary excavation by default. Enable **EXP:ON** on the monitor (before DEPLOY) to explicitly authorize forward-only expansion. The drone completes the original zone, then extends its far face in 16-block sections while retaining the original width, Y bounds and near face. It completes all lanes in each section, reuses cleared lanes for transit, and saves each completed lane/section at the dock. An existing v0.5.0 completed-zone checkpoint automatically becomes the starting point for the first new section. It continues until recalled, obstructed, out of loaded chunks, or beyond safe fuel range. An incomplete lane is retried on the next deployment. Only authorize expansion if the entire forward corridor is free of structures you want to preserve; ordinary blocks in future sections are authorized for excavation. Expansion does not force-load chunks or avoid buildings within the approved corridor. Turn EXP:OFF before deployment to restrict mining to the original registered bounds. Use one drone per mine/level with separate corridors until collision avoidance is implemented.

**Network safety:** Pairing is trust-on-first-use with an HQ computer ID, not cryptographic authentication. Rednet packets can be spoofed. Use HIVE only in a trusted world/network. To move a safely docked drone to another HQ, stop it and intentionally delete `/hive/hq.dat` and `/hive/hq.dat.bak`, then boot it with the intended HQ online. Never delete its home or recovery files while it is away.

## Quarry jobs (v0.6)

Select the STRIP/QUARRY button to switch the selected drone's assignment mode. Quarry mode uses these settings:

- **Top Y:** uppermost block layer to excavate (not the air block above).
- **Bottom Y:** lowest block layer to excavate, inclusive.
- **Size:** square width and length, from 1×1 to 32×32, limited by the registered mine's horizontal size.
- **Shaft start:** clear blocks ahead of the dock before changing Y.

The quarry starts at the registered mine's near face as viewed from the dock. Its square is centered on the dock's perpendicular coordinate where possible, clamped within the mine's width. The drone uses the existing clear route to Top Y, enters the square, then excavates each horizontal layer in a serpentine pattern from top to bottom. Maximum depth is 128 layers. Each completed layer is checkpointed after returning to the dock; the interrupted layer is retried on redeployment. Quarry checkpoints are separate from strip-mining checkpoints.

The excavation is precisely bounded: quarry mode does not expand or follow ore veins outside its square. It still refuses protected/unrecognized blocks, known liquid hazards and blocked routes rather than blindly destroying them. It automatically unloads/refuels as required, continues to the bottom Y, and shows QUARRY_DONE when finished. Do not authorize a quarry containing structures or sharing a narrow active drone transit route.

For a direct CLI job (if desired):

```sh
/hive/drone.lua quarry MINE-01 63 57 5 6
```

This example excavates 5×5 blocks horizontally from Y=63 through Y=57 inclusive (175 positions), using a shaft six clear blocks ahead of the dock. It requires the registered area to contain that footprint and Y range, with a pre-cleared route to the top layer. The monitor offers the same settings, without typing commands.

To use deeper strip-mining presets, configure the mine registry to include those Y values and manually clear the dedicated shaft/access at each assigned level. Keep separate docks/routes for concurrently operating drones until collision avoidance exists.

## Updating and stopping

The installer downloads from the public main branch, writes the selected role under `/hive/`, and manages its own `/startup/hive.lua` launcher. It does not replace unrelated startup files. Re-run the same installer command to update that role.

Hold Ctrl+T to stop a running role. Run `reboot` to restart it. To disable HIVE autostart, stop the role and run `delete /startup/hive.lua`. An existing long-running startup program may prevent HIVE's startup launcher from running.

Only install one role per computer. Installing another role changes the HIVE startup launcher.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| HTTP/download error | HTTP must be enabled and raw.githubusercontent.com allowed in CC: Tweaked. |
| No wireless modem | Equip or attach a wireless/Ender modem; a wired modem is not enough. |
| GPS unavailable | All four hosts must run concurrently, have correct coordinates, be non-coplanar, and remain within modem reach. |
| No monitor | Attach the monitor directly or via an accessible wired peripheral network. |
| Drone offline | Check the drone is running, chunk-loaded, in the same dimension, and within wireless range. |
| Fuel 0 | Telemetry works without fuel. Use manual refuel for mine mode, or stock the lower chest for dock mode. |

Telemetry is unauthenticated and is intended for a trusted test world. It accepts no remote commands.

## Project structure

- `install.lua` — role installer
- `gps/startup.lua` — GPS host
- `mine/startup.lua` — dedicated mining-zone registry
- `controller/startup.lua` — fleet dashboard
- `drone/startup.lua` — telemetry reporter
- [Development roadmap and test checklist](docs/ROADMAP.md)
- `tests/smoke.lua` — mocked GPS, telemetry, offline-state, installer, mining, ore recognition, return, docking, chest failure, resume, GPS bounds, and lane checkpoint tests

Run `lua tests/smoke.lua` locally with Lua 5.2+ (or `texlua tests/smoke.lua`). These are not a substitute for in-game testing.

## Documentation

- [CC: Tweaked GPS guide](https://tweaked.cc/guide/gps_setup.html)
- [Rednet API](https://tweaked.cc/module/rednet.html)
- [Startup programs](https://tweaked.cc/guide/startup.html)

The swarm must grow.

To launch expandable mode directly instead of from the monitor, use `/hive/drone.lua auto MINE-01 60 6 expand` (replace mine, Y and shaft distance for your dock). The expansion direction is always the stored dock heading; it cannot turn toward the base.


## Mine configuration on headquarters (v0.6.1)

Update HQ and drones together. Leave any old mine registry running until its boundaries have been imported. On the monitor, touch **MINES** to open the setup screen.

- **NEXT** selects another known mine. A discovered external mine shows all six inclusive coordinates.
- Adjust X min/max, Y min/max and Z min/max using the corresponding buttons. **Y MIN -64** is a quick shortcut for the Overworld's lower build limit. This does not change the selected mining level or dig a shaft.
- **SAVE** stores this mine on HQ, including imported mines. **CANCEL** discards edits. **FLEET** returns to fleet controls.
- **NEW** starts an automatically named mine from a registered docking position. The initial draft is not deployable: set both corners away from all base structures. Saving rejects inverted or oversized bounds and zones containing a known registered dock.
- After saving an imported mine, its standalone registry may be shut down. Paired drones ask HQ for its saved definition first; an explicit missing-name reply permits fallback to an external registry.
- Recall active drones and wait for them to reach the dock before changing their assignments. Active missions keep their original boundary snapshots; changed boundaries reset their lane/layer plan at the next launch.
- GPS hosts still need to run. The shaft and transit corridor must be clear all the way to the selected level, and the zone must be away from structures. The editor does not automatically verify terrain or chunk loading.
- HQ persists the definitions in `/hive/mines.dat`. Mines are available immediately after an HQ restart.
