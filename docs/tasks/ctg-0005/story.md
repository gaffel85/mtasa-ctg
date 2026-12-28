# [ctg-0005] Fallback Nearby Saved Location on Respawn

## Metadata
- **Task ID:** `ctg-0005`
- **Type:** Enhancement
- **Status:** Implemented

## Summary
When a player's vehicle is totally broken and the respawn (rewind) system runs, it currently sends the player back to a recent historical position from a few seconds earlier, which can cause repeated crashes. This task adds a fallback that instead respawns the player at a nearby saved player location when either of two safety rules is triggered, followed by the normal vehicle lock and countdown.

## User Story / Motivation
As a player, I want to be respawned at a safe nearby saved location if rewinding to my recent position would repeatedly trap me or put me far from where I last had my wheels on the ground, so that I don't get stuck in a crash loop.

## Requirements
- [ ] When a player's vehicle is totally broken and the rewind/respawn logic selects a historical respawn location, evaluate two fallback rules before respawning:
  1. **Repeated location rule:** The game wants to respawn the player at the same location 2 times in a row.
  2. **Distance rule:** The player's last valid location (with wheels on the ground) is more than 100m away.
- [ ] If either rule is fulfilled, select a nearby location from the saved player locations instead of the rewind location.
- [ ] Apply the normal respawn vehicle lock (freeze) and countdown sequence after placing the player at the fallback location.
- [ ] Preserve existing rewind/respawn behavior when neither fallback rule is triggered.

## Acceptance Criteria
- [ ] If the rewind system would respawn a player at the same location 2 consecutive times, the player is spawned at a nearby saved player location instead.
- [ ] If the player's last valid grounded location (wheels on the ground) is more than 100m away when respawning, the player is spawned at a nearby saved player location instead.
- [ ] On fallback respawn, the normal lock (freeze) and countdown are applied before releasing the player's vehicle.
- [ ] When neither rule is triggered, the player respawns at their recent historical location as before.
- [ ] Edge cases are handled cleanly (e.g., resetting consecutive-respawn tracking when appropriate, handling missing/empty saved locations, player disconnect, vehicle destruction, or resource restart).

## Suspected Areas / Components
- **Server:** `ctg/server/respawn_manager.lua`, `ctg/server/location.db.lua`, `ctg/ctg.server.main.lua` (exact roles TBD during research)
- **Client / UI / Shaders:** `ctg/ctg.client.lastpositions.lua`, `ctg/client/location.client.lua` (exact roles TBD during research)
- **Shared / Data / Config:** `ctg/shared/location.repo.lua`, `ctg/locations.json` (exact roles TBD during research)
- **Maps / Meta:** None expected (TBD during research)

## Out of Scope
- Changing the saved player location collection format or database schema.
- Modifying the normal rewind lock duration, countdown UI/visuals, or Gold Bar drop rules.
- Altering manual flip/repair behavior unless it shares the exact same respawn path (to be verified during research).

## Notes & References
- Related existing feature doc: [feature-respawn-on-damage.md](../../../feature-respawn-on-damage.md)
- Specific thresholds and details to confirm during Research/Planning: exact definition/tolerance for "same location 2 times in a row", reference point for the 100m distance check, how "nearby" saved location is chosen, and velocity handling when spawning at a saved location.

## Implementation Plan

### Overview
Implement both fallback rules **server-side** in `ctg/server/respawn_manager.lua` inside the existing `onRespawnOnDamageTeleport` handler, backed by tunable constants in `ctg/ctg.server.properties.lua` and the existing server-side saved location quadtree in `ctg/shared/location.repo.lua`.

Because the client already sends both the historical rewind transform `(x, y, z, rx, ry, rz)` and the last grounded position `(gx, gy, gz)` to `onRespawnOnDamageTeleport`, and already manages the 2-second freeze/countdown and `onRespawnOnDamageRelease` flow, no client-side changes, new network events, or `ctg/meta.xml` edits are required.

**Key Design Decisions:**
- **Rule 1 (Repeated location):** Track `lastRespawnLocation[client] = { x, y, z }` (the resolved spawn coordinates). If the incoming rewind target `(x, y, z)` is within `respawnSameLocationTolerance` (default `2.0` m; client records grounded points at `minDistance = 5` m) of `lastRespawnLocation[client]`, trigger fallback.
- **Rule 2 (Distance from last grounded position):** If `gx, gy, gz` are provided and `getDistanceBetweenPoints3D(x, y, z, gx, gy, gz) > respawnMaxDistanceFromGround` (default `100` m), trigger fallback.
- **Fallback selection:** Query `getLocations(refX, refY, refZ, radius)` starting at `respawnFallbackSearchStartRadius` (`20` m), expanding by `respawnFallbackSearchStep` (`10` m) up to `respawnFallbackSearchMaxRadius` (`500` m), anchored at `(gx, gy, gz)` if available or `(x, y, z)` otherwise. Shuffle results via `getRotatedLocationsOrOther(locations, #locations, true)` and pick the first candidate farther than `respawnSameLocationTolerance` from the rejected `(x, y, z)` (falling back to the first result if all candidates are within tolerance).
- **Empty/missing saved locations:** If `getAllLocations()` is empty or no candidate is found within max radius, keep the original `(x, y, z, rx, ry, rz)` instead of spawning at `(0, 0, 0)`.
- **Velocity on fallback:** Store `{0, 0, 0}` for `storedVelocity[client]` and `storedAngularVelocity[client]` when using a fallback saved location so pre-crash momentum is not replayed at an unrelated position/orientation.
- **Shared path note:** Both death (`onClientPlayerWasted`) and manual flip/repair (`R`) invoke `onRespawnOnDamageTeleport`; applying the safety fallback to both prevents players from getting trapped in a crash loop via either trigger without changing the RPC contract.

### Phase 1: Centralized Configuration
#### Changes:
- **File:** `ctg/ctg.server.properties.lua`
- **What:** Add tunable respawn fallback constants under `props.consts`:
  - `respawnSameLocationTolerance = 2.0` — 3D distance tolerance (meters) for considering two consecutive rewind targets the "same location".
  - `respawnMaxDistanceFromGround = 100` — max allowed 3D distance (meters) between the rewind location and the last grounded location `(gx, gy, gz)`.
  - `respawnFallbackSearchStartRadius = 20` — initial 2D search radius for `getLocations(...)`.
  - `respawnFallbackSearchStep = 10` — radius expansion increment per iteration.
  - `respawnFallbackSearchMaxRadius = 500` — upper bound to prevent unbounded loops when saved locations are sparse.

### Phase 2: Server-Side Respawn Fallback Logic & Lifecycle Cleanup
#### Changes:
- **File:** `ctg/server/respawn_manager.lua`
- **What:**
  1. Add module-level tracking table `local lastRespawnLocation = {}`.
  2. Add local helper `findNearbyFallbackLocation(refX, refY, refZ, avoidX, avoidY, avoidZ, tolerance, startRadius, step, maxRadius)`:
     - Checks `getAllLocations()` is non-empty (returns `nil` immediately otherwise).
     - Loops `radius` from `startRadius` to `maxRadius` in increments of `step`, calling `getLocations(refX, refY, refZ, radius)`.
     - When `#locations > 0`, calls `getRotatedLocationsOrOther(locations, #locations, true)`.
     - Prefers the first candidate whose 3D distance to `(avoidX, avoidY, avoidZ)` exceeds `tolerance` (avoiding re-picking the rejected repeated spot); otherwise uses the first candidate in the shuffled list.
     - Returns `elementWisePos(chosen)` or `nil` if nothing found.
  3. In `onRespawnOnDamageTeleport(x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz, gx, gy, gz)`:
     - Read thresholds from `getConst()` (with safe defaults matching Phase 1).
     - Evaluate:
       - `isRepeatedLocation`: `lastRespawnLocation[client]` exists and `getDistanceBetweenPoints3D(x, y, z, prev.x, prev.y, prev.z) <= sameLocTolerance`.
       - `isTooFarFromGround`: `gx and gy and gz` are present and `getDistanceBetweenPoints3D(x, y, z, gx, gy, gz) > maxDistFromGround`.
     - If `isRepeatedLocation or isTooFarFromGround`:
       - Anchor search at `(gx or x, gy or y, gz or z)`.
       - Call `findNearbyFallbackLocation(...)`.
       - If a fallback location is found, replace `x, y, z, rx, ry, rz` with the fallback transform, set `usedFallback = true`, and log a concise `[CTG-REWIND]` reason message (`repeated location` / `>100m from last grounded pos`).
     - Keep existing gold drop, vehicle creation/warp, `spawnPlayer`, `setElementFrozen(vehicle, true)`, `fixVehicle`, `setVehicleDamageProof(vehicle, true)`, `toggleAllControls(client, false, true, false)`, and `makePlayerGhost(client, 2, true, false)` logic unchanged using the resolved `(x, y, z, rx, ry, rz)`.
     - If `usedFallback`, store `{0, 0, 0}` in `storedVelocity[client]` and `storedAngularVelocity[client]`; otherwise store `{vx, vy, vz}` and `{avx, avy, avz}` as before.
     - Update `lastRespawnLocation[client] = { x = x, y = y, z = z }`.
  4. Lifecycle cleanup:
     - `onPlayerJoin`: initialize `lastRespawnLocation[source] = nil`.
     - `onPlayerQuit`: clear `lastRespawnLocation[source] = nil`, `storedVelocity[source] = nil`, and `storedAngularVelocity[source] = nil` (fixes the existing leak noted in research).
     - `onGamemodeMapStart`: clear `lastRespawnLocation = {}` so coordinates from a previous map never trigger false repeat checks on a new map.
     - `onResourceStop`: clear `lastRespawnLocation`, `storedVelocity`, `storedAngularVelocity`, and `isRewinding` (defensive cleanup).

### Phase 3: Client-Side UI, Visuals & Input
#### Changes:
- **None required.** `ctg/ctg.client.collision.lua` already transmits `(gx, gy, gz)` from `findLocationClosestToTimeAgo(0)`, fades out/in, renders the 2-second lock countdown (`2`, `1`), and triggers `onRespawnOnDamageRelease`.

### Phase 4: Resource Manifest (`meta.xml`) & Integration
#### Changes:
- **None required.** No new scripts, assets, models, or shaders are introduced, and `ctg/server/respawn_manager.lua` already loads after `ctg/ctg.server.properties.lua` and `ctg/shared/location.repo.lua` in `ctg/meta.xml`.

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on `ctg/ctg.server.properties.lua` and `ctg/server/respawn_manager.lua` (`luac -p` or `luajit -bl` if available, plus manual review of globals/locals).
- [ ] Verify all event names and `getConst()` keys match between `ctg/ctg.server.properties.lua`, `ctg/server/respawn_manager.lua`, and `ctg/ctg.client.collision.lua`.
- [ ] Verify no new globals are accidentally introduced in `ctg/server/respawn_manager.lua`.

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] **Normal rewind:** Crash once in a normal area with grounded position < 100m away; confirm player rewinds to the historical position ~2s ago, keeps momentum on release, and sees the normal freeze/countdown.
- [ ] **Repeated location rule:** Trigger respawn twice in a row targeting the same historical location (e.g., crash, rewind, crash immediately again before recording a new position 5m+ away); confirm `[CTG-REWIND]` logs fallback, player spawns at a nearby saved location (not the exact same spot) with vehicle frozen during the `2`, `1` countdown, and velocity is `{0, 0, 0}` on release.
- [ ] **Distance rule (>100m):** Get into a situation where the last grounded location is >100m from the 2s rewind location (e.g., falling/launched far off a cliff or high-speed launch); confirm fallback triggers and spawns at a nearby saved location with normal freeze/countdown and zeroed velocity.
- [ ] **Gold carrier interaction:** Die while carrying gold and trigger fallback; confirm gold still drops at the last grounded position `(gx, gy, gz)` with the 1500ms `blockGoldPickup` guard.
- [ ] **Edge cases:**
  - Empty `locations.json` / no nearby saved locations within 500m falls back safely to the original rewind position without spawning at `(0, 0, 0)` or hanging the server.
  - Player quit/rejoin clears `lastRespawnLocation`, `storedVelocity`, and `storedAngularVelocity`.
  - Map change resets `lastRespawnLocation`.
  - Vehicle destroyed before teleport still creates a new vehicle at the fallback location and warps the player in cleanly.
  - Resource restart leaves no orphaned timers, UI elements, or blips.

## Implementation Summary

### Files Modified
- [ctg.server.properties.lua](../../../ctg/ctg.server.properties.lua) — Added tunable respawn fallback constants under `props.consts`:
  - `respawnSameLocationTolerance = 2.0`
  - `respawnMaxDistanceFromGround = 100`
  - `respawnFallbackSearchStartRadius = 20`
  - `respawnFallbackSearchStep = 10`
  - `respawnFallbackSearchMaxRadius = 500`
- [respawn_manager.lua](../../../ctg/server/respawn_manager.lua) — Added server-side fallback selection and lifecycle cleanup inside the `onRespawnOnDamageTeleport` flow:
  - Added `local lastRespawnLocation = {}` to track each player's last resolved respawn coordinates.
  - Added local helper `findNearbyFallbackLocation(...)` querying `getLocations(refX, refY, refZ, radius)` in expanding steps from `respawnFallbackSearchStartRadius` to `respawnFallbackSearchMaxRadius`, shuffling results via `getRotatedLocationsOrOther(locations, #locations, true)`, preferring the first candidate farther than `respawnSameLocationTolerance` from the rejected `(x, y, z)`, and returning `nil` when saved locations are empty or exhausted.
  - Evaluated both fallback rules before placing the player/vehicle:
    1. **Repeated location rule:** incoming `(x, y, z)` within `respawnSameLocationTolerance` (2.0 m) of `lastRespawnLocation[client]`.
    2. **Distance rule:** `gx, gy, gz` present and 3D distance from `(x, y, z)` exceeds `respawnMaxDistanceFromGround` (100 m).
  - Kept gold carrier drop (`gx, gy, gz` with 1500 ms `blockGoldPickup` guard), vehicle creation/warp, `spawnPlayer`, `setElementFrozen(vehicle, true)`, `fixVehicle`, `setVehicleDamageProof(vehicle, true)`, `toggleAllControls`, and `makePlayerGhost` unchanged using the resolved `(x, y, z, rx, ry, rz)`.
  - Zeroed `storedVelocity[client]` and `storedAngularVelocity[client]` when fallback is used so pre-crash momentum is not replayed at an unrelated saved location.
  - Logged concise `[CTG-REWIND]` server log messages indicating which fallback rule(s) triggered.
  - Added cleanup in `onPlayerJoin`, `onPlayerQuit` (also clearing `storedVelocity` and `storedAngularVelocity`), `onGamemodeMapStart`, and `onResourceStop`.

### Files Unchanged (Verified)
- `ctg/meta.xml` — No new files added; `shared/location.repo.lua` already loads before `server/respawn_manager.lua`.
- `ctg/ctg.client.collision.lua` — Already sends `(gx, gy, gz)` in `onRespawnOnDamageTeleport`, manages the 2-second freeze/countdown, and triggers `onRespawnOnDamageRelease`.

### Architectural & Behavioral Notes
- Both death (`onClientPlayerWasted`) and manual flip/repair (`R`) share `onRespawnOnDamageTeleport`, so both benefit from the fallback safety net with no network contract changes.
- When `getAllLocations()` is empty or no candidate is found within `respawnFallbackSearchMaxRadius` (500 m), the server safely retains the original rewind `(x, y, z, rx, ry, rz)` instead of spawning at `(0, 0, 0)`.

### Verification Performed
- **Static & Cross-File Review:** Verified Lua syntax (balanced blocks, commas, `local` scoping, MTA API signatures), matching `onRespawnOnDamageTeleport` / `onRespawnOnDamageRelease` event arguments between `ctg/ctg.client.collision.lua` and `ctg/server/respawn_manager.lua`, matching `props.consts` keys, and `ctg/meta.xml` load order.
- **Not run in sandbox:** No `luac`/`luajit`/`lua` binary is installed in the environment, and `c:\games\mtasa\server\MTA Server.exe` is inaccessible from the sandbox, so runtime server startup and in-game behavior should be verified manually below.

### Manual MTA:SA Test Checklist
- [ ] Run `/debugscript 3` and `restart ctg`; confirm zero errors/warnings on server console and client.
- [ ] **Normal rewind:** Crash once with last grounded location < 100 m away; confirm normal rewind ~2 s back with freeze/countdown and preserved velocity on release.
- [ ] **Repeated location rule:** Trigger respawn twice in a row targeting the same location (within 2.0 m); confirm `[CTG-REWIND]` logs `repeated location`, player spawns at a nearby saved location with normal `2`, `1` freeze/countdown, and velocity is zeroed on release.
- [ ] **Distance rule (> 100 m):** Trigger respawn when `(gx, gy, gz)` is > 100 m from the rewind point; confirm `[CTG-REWIND]` logs `>100m from last grounded pos`, player spawns at a nearby saved location with normal freeze/countdown, and velocity is zeroed on release.
- [ ] **Gold carrier interaction:** Die while carrying gold and trigger fallback; confirm gold drops at `(gx, gy, gz)` with the 1500 ms `blockGoldPickup` guard.
- [ ] **Edge cases:** Verify safe fallback when `locations.json` is empty / no nearby location exists within 500 m; verify player quit/rejoin clears tracking; verify map change resets `lastRespawnLocation`.
