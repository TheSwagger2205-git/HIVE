# HIVE development roadmap

| Version | Milestone | State |
| --- | --- | --- |
| 0.1 | GPS, wireless telemetry, fleet monitor, installer | Telemetry and GPS verified in creative world |
| 0.2 | Bounded movement, relative heading, ore recognition, strip + vein mining, breadcrumb return | Verified in creative world |
| 0.3 | Docking, unloading, refuelling, return fuel reserve, resume same mission | Verified in creative world |
| 0.4 | Dedicated mine registries, GPS mining bounds, continuous lanes, saved dock and checkpoints | Implemented; Minecraft testing pending; mid-lane restart requires manual recovery |
| 0.5 | Touchscreen fleet assignments, deployment, pause/resume and recall | Implemented; Minecraft testing pending |
| Later | Collision avoidance, authenticated commands, persistent mid-lane recovery | Planned |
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

## v0.3 in-game acceptance test

- [ ] Add a chest above the turtle for cargo and a chest below for coal.
- [ ] Ensure the front block is clear, and update the controller and drone.
- [ ] Launch `/hive/drone.lua dock 8` with zero fuel and check it refuels, mines, and unloads on return.
- [ ] Use a larger mission through diverse ores to force 15 occupied slots; observe RETURNING, UNLOADING, REFUELLING, RESUMING and continued mining.
- [ ] Check the two chests remain intact after a short downward mission.
- [ ] Test empty fuel, full output, and a blocked front route; confirm a reported failure and no unintentional item drops.
- [ ] Confirm the drone stays docked after mission completion and starts idle after reboot.

Do not deploy unattended in survival yet. Liquids and falling blocks can still obstruct routes. Persistent movement history, restart recovery, continuous scheduling, and remote recall are not implemented.

## v0.4 in-game acceptance test

- [ ] Register a mine cuboid entirely away from any base/buildings.
- [ ] Register a dock automatically and verify the GPS coordinates.
- [ ] Build a clear corridor to the near face of the zone and launch auto mode.
- [ ] Verify successive lanes, ore collection, docking, and ZONE_DONE.
- [ ] Put natural stone in the transit corridor; verify it is not dug.
- [ ] Place exposed ore just outside the cuboid; verify it remains untouched.
- [ ] Stop GPS hosts while mining; verify further automated digs stop.
- [ ] Reboot at the dock and rerun the same auto command; verify completed lanes are skipped.
- [ ] Test an interrupted mission in creative only; manually recover to the dock and rerun.

Do not treat the GPS-zone mode as a substitute for checking area bounds, loaded chunks, or safe construction. Mid-lane restart recovery, remote recall, automatic expansion beyond configured bounds and collision-free fleet scheduling remain planned.

### v0.4.1

- Configurable clear horizontal distance from the registered docking position to the shaft, using `auto MINE Y [SHAFT_OFFSET]` (default 1).
- Test an existing shaft six blocks ahead of the dock; the original one-block-offset path must remain untouched.

### v0.4.2

- Face-connected veins can cross zone boundaries; only recognized ore blocks may be excavated outside the cuboid.
- Iterative vein traversal removes the fixed six-depth/24-block limits. Dock fuel target grows as necessary to replay long veins.
- GPS verification, no ordinary excavation outside the zone, fuel/inventory checks, and return-path safety remain.
- Existing automatic lane checkpoints restart once under the ore traversal revision.

- Mine registry startup hotfix: configured absolute bounds no longer require a GPS fix on the registry itself; drone GPS checks are unchanged.

### v0.4.3 – GPS recovery

- Auto launches wait for a valid GPS fix and mine registry; idle dock registration retries on new GPS fixes.
- Temporary GPS outages pause excavation without motion and automatically resume only after the recovered location matches expected coordinates.
- Dock servicing and heading calibration wait for GPS as necessary. GPS mismatches still require manual recovery.
- Next: monitor-based fleet control (start/assign missions, pause, safely recall, and inspect drones). No remote commands are accepted yet.

### v0.4.4 – Loaded-chunk boundary handling

- Map explicit movement failures caused by unloaded chunks to OUT_OF_BOUNDS, with attempted chunk coordinates when known.
- Return to dock using the existing path when possible; preserve status after unloading. If the return route is unavailable, stop for recovery. No force-loading or preflight chunk-map API is assumed.

### v0.5.0 – Fleet control

- Automatic discovery and persistent HQ pairing by computer ID (trusted network only).
- Touchscreen list, per-drone mine/Y/shaft assignment, deploy, pause, resume, recall and recall all.
- Cooperative command checks preserve fuel, GPS, obstacle and breadcrumb safety. No hard termination underground.
- Mine registries respond to discovery requests. Completed-lane checkpoints remain valid across remote deployments.
- Automatic zone expansion, collision avoidance and full mid-motion restart recovery remain future work.

### v0.5.1 – Expanding mine sections

- Opt-in EXP:ON authorizes 16-block forward extensions, keeping width, Y limits and near face unchanged.
- Completed initial lanes migrate without restarting them. Persist section/lane checkpoints after verified docking; reuse earlier cleared lane segments as transit.
- Recalculate safe round-trip fuel target for growing distance. Stop on recall, range limit, unavailable route or unloaded chunks.
- This is not a map-aware building protection system beyond the declared fixed width/Y corridor. Users must reserve that entire expansion corridor.

### v0.6.0 – Mining levels and quarry

- Clearer monitor controls: Mining Y, Shaft start (blocks ahead of dock), and selectable Y presets within registered bounds.
- STRIP/QUARRY mode selector with square size and inclusive top/bottom Y.
- Exact quarry cuboid constrained to the registered mining zone; layer-by-layer serpentine excavation and separate layer checkpoints. No expansion or outside-footprint vein excursions in quarry mode.
- Automatic docking, refuelling, pause, resume and recall remain available for quarry jobs.

### v0.6.1 – Headquarters mine configuration

- Touchscreen mine editor with inclusive X/Y/Z min/max, fast minimum Y shortcut, save/cancel and automatic mine names.
- HQ persists mine definitions and answers zone requests from paired drones. Legacy registries can be imported and turned off afterward.
- Active mission bounds remain immutable; new assignments use saved bounds upon redeploy.

### v0.7.0 – Bedrock, independent quarry, shared passages

- Remove artificial 128-layer and 160-block depth caps; retain world bounds and fuel reserve.
- Independent square quarry by dock heading/distance, top/bottom Y and size, with per-column checkpoints and bedrock-aware stopping.
- GPS mine-computer entrance marker; import the shared shaft into HQ. Docks on a row may use the same shaft at separate mining levels.
- Downward excavation restricted to the designated vertical shaft column. Horizontal access and all return paths remain dig-free.
- Persisted HQ shaft passage locks with WAIT_ENTRY, acquire before transit, release inside mining level or after verified docking. No automatic expiry for stranded drones. Full mine-level collision avoidance and restart recovery remain future work.

### v0.7.1 – Monitor entrance editor

- Edit or create entrance XYZ on HQ without relocating mine computers. Import GPS or clear the shared entrance from the same screen. Active shaft passage locks prevent unsafe changes.

### v0.7.2 – Smart labels and block approval

- HQ assigns stable numbered labels to drones, GPS hosts and automatically named physical mines; device allocations persist across restarts.
- Create raw stone mining support; unknown block decisions pause paired auto missions until HQ ALLOW/BLOCK/RECALL. Persist fleet-wide block decisions. Hard hazards and infrastructure stay protected.
- Block policy editing and safe detour planning remain future work.

### v0.7.3 – Consistent drone display names

- Unregistered turtles display DRONE-PENDING, not their internal computer ID. Refresh terminal header after the stable HQ assignment; existing matching DRONE labels remain unchanged.
