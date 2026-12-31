# Feature Specification: Adaptive Telemetry-Based Objective Spawning

This document details the implementation of a dynamic system that procedurally selects coordinates for both the **Gold Bar** and **Team Hideouts** using player movement data. This system replaces static configurations to ensure the playable map organically expands as players discover new routes.

---

## 1. Trigger Condition & Scope
The system remains dormant unless the following condition is met:
* **Activation:** Triggered only if the loaded map has defined that is should use dynamic gold spawns.
* **Scope:** When active, this algorithm controls the selection of **both** the Gold Bar spawn and the Team Hideout locations.
* **Bootstrapping (Initial Seed):** Hand-picked locations are included as initial valid candidates for both Gold Spawns and Hideouts so the game can start immediately before player telemetry populates the map.

---

## 2. Environment Setup
The "Playable Zone" is defined by the physical limits of the initial hand-picked markers.

### A. The Bounding Box
* **Calculation:** On resource start, determine the $\min(X, Y)$ and $\max(X, Y)$ coordinates from all hand-picked locations.
* **Padding:** Apply a **10% outward buffer** to these dimensions to create the "Active Game Boundary."

### B. The Exploration Grid
* Subdivide the Bounding Box into a 2D grid of **$50\text{m} \times 50\text{m}$ cells**.
* Each cell tracks:
  * `visitCount`: Number of valid telemetry points (or initial hand-picked seeds) recorded in this cell.
  * `spawnCount`: Number of times this cell has hosted an objective (Gold or Hideout).

---

## 3. Telemetry Integration
Periodic location saving is already implemented. The system must leverage the existing `location.reop.lua` (Location Repository) to identify viable vehicular paths.

* **Data Source:** Access `location.reop.lua` to retrieve saved player coordinates within the Bounding Box.
* **Filter (`speedMet`):** Only coordinates where `speedMet == true` are considered valid candidates. This ensures objectives never spawn in areas where players are stuck, wedged, or immobile.
* **Grid Mapping:** Every valid coordinate from the repository (plus the initial hand-picked locations) is assigned to its corresponding $50\text{m} \times 50\text{m}$ grid cell to populate `visitCount`.

---

## 4. The "Path Discovery" Selection Algorithm
When a new round begins, the system selects coordinates for both the **Gold Spawn** and the **Hideout** using a weighted random selection across all cells where `visitCount > 0`.

### A. The Weight Formula ($W$)
For every candidate cell, calculate its weight:

$$W = \frac{D \times (1 + E \times \beta)}{S + 1}$$

| Variable | Description |
| :--- | :--- |
| **$D$ (Distance)** | Euclidean distance from the reference point (e.g., previous objective or map center). Encourages longer drives. |
| **$E$ (Exploration)** | **Path Sampling:** Draw a straight line from the reference point to the candidate cell, sampling every $50$ units. $E$ is the count of sampled cells where `visitCount == 0`. |
| **$S$ (Spawn Count)** | The number of times this specific cell has already hosted an objective. Penalizes repetition. |
| **$\beta$ (Bias)** | A tuning multiplier (recommended: $2.0$) to prioritize routes that force players through unvisited sectors. |

### B. Selection Workflow
1. **Pick Gold Spawn:** Run the weighted selection to pick a cell (using the last capture point or map center as the reference point). Pick a random valid coordinate (`speedMet == true` or hand-picked seed) from that cell.
2. **Pick Hideout:** Run the weighted selection a second time, setting the newly chosen **Gold Spawn** as the reference point for both Distance ($D$) and Path Exploration ($E$). This ensures the delivery route is long and encourages players to drive through unvisited cells.

---

## 5. Technical Implementation Notes

### Integration with `location.reop.lua`
The implementation should query the existing repository to:
* Fetch all saved locations within `(minX, minY, maxX, maxY)`.
* Filter for locations where `speedMet == true`.

### Grid Processing & Performance
* Calculate the **Exploration Score ($E$)** using a lightweight line-stepping function (interpolating every $50$ units) rather than complex pathfinding.
* To prevent CPU spikes on large grids, consider shortlisting the top 20 candidate cells by distance/novelty before running the line-sampling calculation.
* Cells with `visitCount == 0` are never selected as spawn candidates, but they are counted toward the Path Exploration score ($E$) to incentivize players to drive through them.

---

## 6. Expected Gameplay Loop
1. **Early Game:** Objectives spawn at the hand-picked seed locations. As players drive between them, `location.reop.lua` populates the grid cells along the main roads.
2. **Mid Game:** The algorithm detects unvisited cells between known points and places Gold Spawns and Hideouts to encourage players to cut through new alleyways and off-road routes.
3. **Late Game:** As most reachable cells become visited ($E \to 0$), the algorithm naturally shifts to prioritizing distance ($D$) and novelty ($S$), keeping matches varied across the entire discovered map.

## Implementation Plan

### Overview
Implement adaptive telemetry-based objective spawning as a dedicated, server-authoritative module (`ctg/server/dynamic_spawn.manager.lua`) backed by centralized configuration in `ctg/ctg.server.properties.lua` and a new bounding-box query helper in `ctg/shared/location.repo.lua`.

When the loaded map contains `<dynamicSpawns enabled="true" />`, the module initializes a 10%-buffered bounding box from the map's hand-picked `<goldSpawnPoint>` and `<hideout>` markers, subdivides it into `50m × 50m` grid cells, seeds the grid immediately with those hand-picked markers, ingests valid (`speedMet == true`) telemetry points from `location.repo.lua` once async loading completes (plus incrementally on live `locationFromClient` events), and drives **both** Gold Bar and Team Hideout selection via the weighted Path Discovery formula. When the flag is absent or false, the existing static selection paths remain completely unchanged.

No client-side Lua changes or new network events are required because `ctg/client/location.client.lua` already collects and transmits `speedMet` telemetry via `locationFromClient`, and blips/markers/radar areas continue to consume server-authoritative coordinates.

### Phase 1: Shared Configuration & Location Repository Query Helper
#### Changes:
- **File:** `ctg/ctg.server.properties.lua`
  - **What:** Add tunable constants to `props.consts`:
    - `dynamicSpawnBufferRatio = 0.10` (10% outward padding on bounding box)
    - `dynamicSpawnCellSize = 50` (50m × 50m exploration grid cell size)
    - `dynamicSpawnExplorationBeta = 2.0` (exploration bias multiplier β)
    - `dynamicSpawnShortlistSize = 20` (top candidate cells shortlisted before line-stepping for E)
    - `dynamicSpawnDefaultDesc = "Uncharted Zone"` (fallback description for telemetry-based spawn coordinates without an element `desc`)
- **File:** `ctg/shared/location.repo.lua` *(note: referred to as `location.reop.lua` in the spec above)*
  - **What:** Add `getLocationsInRange(xMin, xMax, yMin, yMax, onlySpeedMet)` wrapping the existing `quadTree:queryRange({ xMin = xMin, xMax = xMax, yMin = yMin, yMax = yMax })`. When `onlySpeedMet` is truthy, filter and return only points where `pt.speedMet == true`. Existing `getLocations` and `getAllLocations` remain untouched.

### Phase 2: Dynamic Spawn Manager (Server-Side)
#### Changes:
- **File:** `ctg/server/dynamic_spawn.manager.lua` *(new file)*
  - **What:** Create the server-authoritative adaptive spawning module exposing:
    - `resetDynamicSpawns()`: Clears active flag, bounding box, grid table, visited cell counts, and `lastCapturePos`.
    - `initDynamicSpawns(mapRoot, goldSpawnEdls, hideoutEdls)`:
      - Checks `getElementsByType("dynamicSpawns", mapRoot)` for an element whose `enabled` attribute equals `"true"` (matching the `<maparea>` element pattern in `parseMapArea`).
      - If disabled, calls `resetDynamicSpawns()` and returns `false`.
      - Computes `minX, maxX, minY, maxY` across all hand-picked `goldSpawnEdls` and `hideoutEdls` (if fewer than 2 distinct points or zero span on an axis, enforce a minimum span equal to `cellSize` so the box is non-degenerate).
      - Applies `dynamicSpawnBufferRatio` (10%) outward padding on both axes to define `bounds = { xMin, xMax, yMin, yMax }` and `mapCenter`.
      - Seeds the grid with all hand-picked `goldSpawnEdls` and `hideoutEdls` (`isSeed = true`, incrementing `visitCount` and appending `{ x, y, z, desc, edl, isSeed = true }` to each cell's `candidates`) so spawning works immediately before async `locations.json` loading finishes.
    - `syncDynamicSpawnsFromRepo()`:
      - Guarded by `isDynamicSpawnsEnabled()`.
      - Queries `getLocationsInRange(bounds.xMin, bounds.xMax, bounds.yMin, bounds.yMax, true)` (`speedMet == true` only).
      - Inserts every returned point into its grid cell (using a lightweight `seenTelemetryIds` set to avoid double-counting on re-sync), incrementing `visitCount` and appending `{ x, y, z, desc = nil, edl = nil, isSeed = false }`.
    - `onDynamicSpawnTelemetryAdded(location)`:
      - Guarded by `isDynamicSpawnsEnabled()`.
      - If `location and location.speedMet == true` and `(location.x, location.y)` lies inside `bounds`, inserts it into the corresponding cell incrementally (tracking `location.id` when available) without rebuilding the grid.
    - `isDynamicSpawnsEnabled()`: Returns boolean active state.
    - `setLastDynamicCapturePos(x, y, z)`: Stores the last delivery/capture coordinates as the reference point for the next round's Gold Spawn.
    - **Grid & Selection Helpers (module-local):**
      - `getCellKey(gx, gy)` / `worldToCell(x, y)` using `math.floor((x - bounds.xMin) / cellSize)`.
      - `countUnvisitedCellsAlongLine(refX, refY, targetX, targetY)`: Steps from `(refX, refY)` to `(targetX, targetY)` every `cellSize` (50) units, deduplicating stepped cell keys with a local table, and counts cells where `visitCount == 0` (cells outside the grid or absent from the cell map count as unvisited).
      - `selectWeightedCell(refX, refY, excludeCellKey)`:
        1. Collect all grid cells with `visitCount > 0` (excluding `excludeCellKey` if provided, falling back to allowing it if it is the only candidate cell).
        2. Sort candidates by cheap preliminary score `D / (S + 1)` descending and keep the top `dynamicSpawnShortlistSize` (20) cells.
        3. Compute `E = countUnvisitedCellsAlongLine(refX, refY, cell.cx, cell.cy)` for each shortlisted cell and final weight `W = (D * (1 + E * beta)) / (S + 1)`.
        4. Perform weighted random selection across the shortlist (falling back to uniform random choice from the shortlist if total weight is `<= 0`).
      - `pickCoordinateFromCell(cell)`: Picks a random entry from `cell.candidates`, increments `cell.spawnCount`, and returns `{ x, y, z, desc, edl, cellKey }`.
    - `selectDynamicGoldSpawn()`:
      - Uses `lastCapturePos` if set, otherwise `mapCenter`, as the reference point.
      - Calls `selectWeightedCell(ref.x, ref.y, nil)` and `pickCoordinateFromCell(cell)`.
      - Sets `desc = candidate.desc or consts.dynamicSpawnDefaultDesc`.
    - `selectDynamicHideout(excludeCellKey)`:
      - Uses `getLastGoldSpawn()` coordinates as the reference point (falling back to `getGoldCarrier()` position or `mapCenter` if nil).
      - Calls `selectWeightedCell(ref.x, ref.y, excludeCellKey)` and `pickCoordinateFromCell(cell)`.
      - Sets `desc = candidate.desc or consts.dynamicSpawnDefaultDesc`.
    - Registers `onResourceStop` handler to call `resetDynamicSpawns()`.

### Phase 3: Integration with Existing Server Spawning & Round Lifecycle
#### Changes:
- **File:** `ctg/server/location.db.lua`
  - **What:** In the `locationFromClient` handler right after `addLocation(location)`, call `if onDynamicSpawnTelemetryAdded then onDynamicSpawnTelemetryAdded(location) end` so live `speedMet == true` points expand the exploration grid in real time.
- **File:** `ctg/ctg.server.gold.lua`
  - **What:**
    - In `prepareNextGold()`: When `isDynamicSpawnsEnabled and isDynamicSpawnsEnabled()`, clear `nextGoldEdl` (dynamic selection runs fresh when `spawnNewGold()` executes so it reflects the latest `lastCapturePos` and telemetry).
    - In `spawnNewGold()`: When `isDynamicSpawnsEnabled and isDynamicSpawnsEnabled()`, call `selectDynamicGoldSpawn()`. Populate `lastGoldSpawn = { edl = pick.edl, x = pick.x, y = pick.y, z = pick.z, desc = pick.desc }`, call `spawnGoldAtTransform(pick.x, pick.y, pick.z)`, and return `pick.x, pick.y, pick.z`. Otherwise keep the exact existing `nextGoldEdl` / `chooseRandomCloseToByLimits` path.
    - In `spawnGoldAtTransform(posX, posY, posZ, hideVisual)`: Guard `if not lastGoldSpawn then lastGoldSpawn = {} end` before assigning `lastGoldSpawn.x/y/z` so edge cases (e.g., carrier death/drop) never error.
- **File:** `ctg/ctg.server.hideout.lua`
  - **What:**
    - In `spawnNewHideoutForTeam(team, otherTeamsHideout)`: When `isDynamicSpawnsEnabled and isDynamicSpawnsEnabled()`, pass `excludeCellKey = otherTeamsHideout and otherTeamsHideout.cellKey or nil` into `selectDynamicHideout(excludeCellKey)`.
    - Compute `enemyHideoutAreas[team.team] = computeEnemyHideoutArea(pick.x, pick.y, pick.z)` as usual.
    - Call `setTeamHideout(team, pick.edl, { x = pick.x, y = pick.y, z = pick.z }, createMarker(pick.x, pick.y, pick.z, "checkpoint", 2.0, 255, 0, 0), pick.desc)` and attach `hideoutObj.cellKey = pick.cellKey` on the returned hideout table so multi-team selection can exclude the same cell.
    - When dynamic spawns are disabled, keep the exact existing `chooseRandomCloseToByLimits` / `positionCloseTo` path.
- **File:** `ctg/ctg.server.main.lua`
  - **What:**
    - In `startGameMap(startedMap)`: Call `initDynamicSpawns(mapRoot, goldSpawnPoints, hideouts)` after reading `goldSpawnPoints` and `hideouts`, before `resetGame()`.
    - In `respawnAfterMapFinished()` (the callback invoked when `locations.json` finishes async loading): Call `if syncDynamicSpawnsFromRepo then syncDynamicSpawnsFromRepo() end` before `respawnAllPlayers()`.
    - Fix `lastOldHideout` handling for dynamic hideouts (whose `edl` is `nil`):
      - In `goldDelivered(player)`, store a coordinate snapshot table `{ edl = h.edl, x = h.pos.x, y = h.pos.y, z = h.pos.z }` instead of just `h.edl` (so `onVictorySequenceFinished`'s `if lastOldHideout then` check never skips when `edl` is `nil`), and call `if setLastDynamicCapturePos then setLastDynamicCapturePos(h.pos.x, h.pos.y, h.pos.z) end`.
      - Update `activeRoundFinished(oldHideout)` fallback `coordsFromEdl` call to resolve from `oldHideout.x, oldHideout.y, oldHideout.z` when `type(oldHideout) == "table"`.
- **File:** `ctg/server/round_transition.manager.lua`
  - **What:** In `startPostDeliveryTransition(oldHideout)`, resolve `sx, sy, sz` from `oldHideout.x, oldHideout.y, oldHideout.z` when `type(oldHideout) == "table"`, otherwise fall back to `coordsFromEdl(oldHideout)`. This prevents dynamic hideouts (`edl == nil`) from gathering players at `(0, 0, 0)` after delivery.

### Phase 4: Resource Manifest (`meta.xml`) & Verification Setup
#### Changes:
- **File:** `ctg/meta.xml`
  - **What:** Register `<script src="server/dynamic_spawn.manager.lua" type="server" />` immediately after `server/location.db.lua` (line ~121), ensuring `ctg.server.properties.lua`, `shared/quad.tree.lua`, and `shared/location.repo.lua` are all loaded before it.
- **Note on Maps:** Existing maps (`ctg-sf.map`, `ctg-debug.map`) remain unaffected until explicitly opted in by adding `<dynamicSpawns enabled="true" />` to a map's `.map` file (or temporarily added to `ctg-debug.map` during manual verification).

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on all modified/created `.lua` files (`luac -p` or `luajit -bl` if available, plus manual check for globals/locals and `nil` guards).
- [ ] `ctg/server/dynamic_spawn.manager.lua` is registered in `ctg/meta.xml` in valid load order after `shared/location.repo.lua` and `ctg.server.properties.lua`.
- [ ] No new client/server RPC names were introduced; existing `locationFromClient` and `onVictorySequenceFinished` contracts remain consistent.
- [ ] All references to the repository use the actual filename `ctg/shared/location.repo.lua`.

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] **Dormant by default:** Loading `ctg-sf` or `ctg-debug` without `<dynamicSpawns enabled="true" />` uses the existing static gold/hideout selection with no behavioral change.
- [ ] **Opt-in bootstrapping:** With `<dynamicSpawns enabled="true" />` added to a test map (e.g., `ctg-debug.map`), the first round spawns gold and hideouts immediately using the hand-picked seed locations without waiting for `locations.json`.
- [ ] **Telemetry ingestion & filtering:** After `locations.json` finishes loading (and after driving in-game to generate `locationFromClient` batches), only `speedMet == true` points within the 10%-buffered bounding box are eligible candidates; immobile/slow points (`speedMet == false`) are never picked.
- [ ] **Path Discovery behavior:** Gold spawns favor distant/less-repeated cells via `D / (S + 1)` and exploration score `E`, and Hideouts use the newly spawned Gold location as the reference point (producing long routes across unvisited cells when available).
- [ ] **Post-delivery transition & capture reference:** Delivering the gold at a dynamic telemetry hideout (where `edl == nil`) properly triggers `onVictorySequenceFinished`, gathers players at the hideout's `(x, y, z)` rather than `(0, 0, 0)`, and uses that capture position as the reference point for the next Gold Spawn.
- [ ] **Multi-team hideouts:** With teams enabled, both teams receive distinct hideout cells when more than one cell is populated.
- [ ] **Edge cases verified:** Player quit/death as gold carrier (`spawnGoldAtTransform` drop), map restart, and resource restart leave no orphaned timers, blips, or stale grid state.

## Implementation Summary

### Files Created
- `ctg/server/dynamic_spawn.manager.lua` — Server-authoritative adaptive spawning module implementing the 10%-buffered bounding box, `50m × 50m` exploration grid, hand-picked seed bootstrapping, `speedMet == true` telemetry sync + live incremental ingestion, line-stepping exploration score (`E`), shortlisted weighted cell selection (`W = (D * (1 + E * β)) / (S + 1)`), and `onResourceStop` cleanup.

### Files Modified
- `ctg/ctg.server.properties.lua` — Added `dynamicSpawnBufferRatio` (`0.10`), `dynamicSpawnCellSize` (`50`), `dynamicSpawnExplorationBeta` (`2.0`), `dynamicSpawnShortlistSize` (`20`), and `dynamicSpawnDefaultDesc` (`"Uncharted Zone"`) to `props.consts`.
- `ctg/shared/location.repo.lua` — Added `getLocationsInRange(xMin, xMax, yMin, yMax, onlySpeedMet)` wrapping `quadTree:queryRange`.
- `ctg/server/location.db.lua` — Hooked `locationFromClient` to call `onDynamicSpawnTelemetryAdded(location)` after `addLocation(location)`.
- `ctg/ctg.server.gold.lua` — Integrated `isDynamicSpawnsEnabled()` / `selectDynamicGoldSpawn()` into `prepareNextGold()` and `spawnNewGold()` (with fallback to existing static logic if nil), and guarded `if not lastGoldSpawn then lastGoldSpawn = {} end` in `spawnGoldAtTransform()`.
- `ctg/ctg.server.hideout.lua` — Integrated `isDynamicSpawnsEnabled()` / `selectDynamicHideout(excludeCellKey)` into `spawnNewHideoutForTeam()`, attaching `cellKey` to the returned hideout object so multi-team mode avoids duplicating the same cell.
- `ctg/ctg.server.main.lua` — Called `initDynamicSpawns(mapRoot, goldSpawnPoints, hideouts)` in `startGameMap()`, `syncDynamicSpawnsFromRepo()` in `respawnAfterMapFinished()`, stored `{ edl, x, y, z }` in `lastOldHideout` and called `setLastDynamicCapturePos(h.pos.x, h.pos.y, h.pos.z)` in `goldDelivered()`, and handled coordinate-table `oldHideout` in `activeRoundFinished()`.
- `ctg/server/round_transition.manager.lua` — Updated `startPostDeliveryTransition(oldHideoutEdl)` to read `x, y, z` directly when `oldHideoutEdl` is a coordinate table (preventing `(0, 0, 0)` fallback when a dynamic hideout has `edl == nil`).
- `ctg/meta.xml` — Registered `<script src="server/dynamic_spawn.manager.lua" type="server" />` after `server/location.db.lua`.

### Verification Performed
- **Static & cross-file review:** No `luac`/`luajit`/`lua` binary is installed locally. Verified Lua block balance, `meta.xml` load order, `getLocationsInRange` usage of `quadTree:queryRange`, and no new client/server RPC events were introduced.
- **`MTA Server.exe` smoke check:** Parsed all manifests cleanly (`Resources: 206 loaded, 0 failed`), confirming `ctg/meta.xml` is valid. The temporary server instance exited on `ERROR: Could not bind the server on interface '' and port '22003'!`, so live `start ctg` script execution could not be completed automatically.

### Manual In-Game Test Checklist
1. Run `restart ctg` and enable `/debugscript 3`; confirm zero server or client errors.
2. Confirm existing maps without `<dynamicSpawns enabled="true" />` remain unchanged (dormant by default).
3. Add `<dynamicSpawns enabled="true" />` to a test map (e.g., `ctg-debug.map`), restart it, and verify:
   - Initial gold and hideout spawn immediately from seed markers.
   - Server log reports `[CTG-DYNAMIC-SPAWN] Initialized with ...` and `[CTG-DYNAMIC-SPAWN] Synced ... speedMet telemetry points from repo ...`.
   - Delivering gold at a telemetry hideout triggers the victory/post-delivery transition at the hideout's coordinates (not `(0, 0, 0)`), and subsequent gold/hideout spawns expand across visited `speedMet == true` cells.
   - With teams enabled, teams receive distinct hideout cells when multiple cells are populated.
