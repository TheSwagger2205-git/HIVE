# HIVE — Autonomous Mining Drone Network

**Deploy. Mine. Return. Repeat.**

HIVE is a CC: Tweaked project for an autonomous mining turtle fleet, developed in the Aero SMP 2 modpack.

## Current version: v0.3.0 — autonomous docking

- Four-host GPS network
- Wireless drone registration by computer ID
- Live coordinates, fuel, inventory slot usage, and online/offline status
- Automatic dashboard pagination for multiple drones
- Single-line role installer with automatic startup
- Explicit bounded strip-mining missions, optional descent to a target Y, and face-connected ore scanning
- Breadcrumb return, fuel reserve, and early inventory stop
- Optional docking mode with cargo unloading, refuelling, and resuming an interrupted mining trip
- No movement on boot; persistent restart recovery and infinite missions are still planned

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

The optional Y must be at or below your current position, and no more than 160 blocks lower. Use a disposable test area, not your docking bay. Length is capped at 64; vein exploration is capped at 6 steps deep and 24 branches per tunnel position. It only detects exposed, face-connected ores, including many modded ores via common tags and name fallback. It cannot find all hidden or unusually untagged ores.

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
- `controller/startup.lua` — fleet dashboard
- `drone/startup.lua` — telemetry reporter
- [Development roadmap and test checklist](docs/ROADMAP.md)
- `tests/smoke.lua` — mocked GPS, telemetry, offline-state, installer, mining, ore recognition, return, docking, chest failure, and resume tests

Run `lua tests/smoke.lua` locally with Lua 5.2+ (or `texlua tests/smoke.lua`). These are not a substitute for in-game testing.

## Documentation

- [CC: Tweaked GPS guide](https://tweaked.cc/guide/gps_setup.html)
- [Rednet API](https://tweaked.cc/module/rednet.html)
- [Startup programs](https://tweaked.cc/guide/startup.html)

The swarm must grow.
