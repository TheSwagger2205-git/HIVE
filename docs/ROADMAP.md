# HIVE development roadmap

| Version | Milestone | State |
| --- | --- | --- |
| 0.1 | GPS, wireless telemetry, fleet monitor, installer | Implemented; Minecraft testing pending |
| 0.2 | Safe movement and heading calibration, ore recognition, strip + vein mining | Planned |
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

Do not deploy the prototype unattended: it deliberately has no autonomous movement or mining yet.
