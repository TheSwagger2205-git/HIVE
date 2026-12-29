# HIVE — Autonomous Mining Drone Network

**Deploy. Mine. Return. Repeat.**

HIVE is a CC: Tweaked project for an autonomous mining turtle fleet, developed in the Aero SMP 2 modpack.

## Current version: v0.1.0 — telemetry prototype

- Four-host GPS network
- Wireless drone registration by computer ID
- Live coordinates, fuel, inventory slot usage, and online/offline status
- Automatic dashboard pagination for multiple drones
- Single-line role installer with automatic startup
- No autonomous movement or mining yet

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

### Updating and stopping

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
| Fuel 0 | This prototype can transmit without fuel; movement will require fuel unless the config disables it. |

Telemetry is unauthenticated and is intended for a trusted test world. It accepts no remote commands.

## Project structure

- `install.lua` — role installer
- `gps/startup.lua` — GPS host
- `controller/startup.lua` — fleet dashboard
- `drone/startup.lua` — telemetry reporter
- [Development roadmap and test checklist](docs/ROADMAP.md)
- `tests/smoke.lua` — mocked GPS, telemetry, offline-state, and installer tests

Run `lua tests/smoke.lua` locally with Lua 5.2+ (or `texlua tests/smoke.lua`). These are not a substitute for in-game testing.

## Documentation

- [CC: Tweaked GPS guide](https://tweaked.cc/guide/gps_setup.html)
- [Rednet API](https://tweaked.cc/module/rednet.html)
- [Startup programs](https://tweaked.cc/guide/startup.html)

The swarm must grow.
