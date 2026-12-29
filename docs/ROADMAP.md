# HIVE development roadmap

| Version | Milestone | State |
| --- | --- | --- |
| 0.1 | GPS, wireless telemetry, fleet monitor, installer | Telemetry and GPS verified in creative world |
| 0.2 | Bounded movement, relative heading, ore recognition, strip + vein mining, breadcrumb return | Implemented; Minecraft testing pending |
| 0.3 | Docking, unloading, refuelling, return fuel reserve | Planned |
| 0.4 | Persistent missions, bounded mining areas, restart recovery | Planned |
| 0.5 | Fleet assignments, collision avoidance, remote commands | Planned |
| 1.0 | Reliable autonomous mining operations | Planned |

## Design goals

- Mine all vanilla and modded ores using common ore tags with configurable exceptions.
- Assign different depths and non-overlapping regions to different drones.
- Keep an explicit safe return path, check fuel before movement, and stop on unexpected obstacles.
- Reserve a separate docking bay for each drone; unload resources and refill fuel at home.
- Detect offline drones and surface failures at headquarters.
- Use GPS and Ender Modems in one dimension. Keep the relevant chunks loaded.
- Do not assume telemetry is authenticated; design command authentication before accepting remote movement requests.

## First in-game acceptance test

- [ ] Install four GPS hosts and verify their coordinates using targeted block coordinates (F3).
- [ ] Confirm `gps locate` returns the exact turtle block position.
- [ ] Install headquarters; verify the monitor says it is waiting for drones.
- [ ] Install a named drone; confirm position, fuel, and occupied slots appear.
- [ ] Add fuel and inventory items; confirm the dashboard updates.
- [ ] Hold Ctrl+T on the drone; confirm OFFLINE after about 15 seconds.
- [ ] Restart the drone using `reboot`; confirm it becomes online again.
- [ ] Stop the drone, move it manually, and restart; verify changed coordinates.
- [ ] Repeat with a second drone and confirm both are shown.
- [ ] Reboot every GPS host and HQ; verify automatic startup.

## v0.2 in-game acceptance test

- [ ] Update HQ and drone; check v0.2.0, idle telemetry, and ore/tunnel counters.
- [ ] Fuel the turtle, face a safe test wall, and run `/hive/drone.lua mine 8`.
- [ ] Verify it follows adjacent vanilla and tagged modded ores, reports counters, and returns to its launch position and heading.
- [ ] Test low fuel and nearly full inventory; verify early return without discarding items.
- [ ] Test a blocked outward path with a chest, and a short downward mission.
- [ ] Confirm reboot starts IDLE, not another mining mission.

Do not deploy unattended in survival yet. No liquid handling guarantee, persistent movement history, docking or automated recovery exists.
