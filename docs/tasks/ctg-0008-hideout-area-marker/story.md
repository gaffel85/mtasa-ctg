# [ctg-0008-hideout-area-marker] Replace Enemy Hideout Skull Blip with Offset Radar Area

## Metadata
- **Task ID:** `ctg-0008-hideout-area-marker`
- **Type:** Enhancement
- **Status:** Implemented

## Summary
Currently, the opposing team's hideout is shown on the map/minimap as a skull blip placed at the exact hideout coordinates. This lets opposing players camp the exact delivery point, block the Gold Carrier's path, and steal the goal. This task replaces that exact enemy hideout blip with an offset radar area that contains the hideout without being centered on it, preferring drivable land (avoiding water) on a best-effort basis, along with a skull blip placed at the center of the offset area so it remains easy to spot when the minimap is out of range.

## User Story / Motivation
As a Gold Carrier or defending/attacking player, I want the opposing team's hideout to be shown as a general offset map area rather than an exact skull icon so that opponents cannot easily camp the exact delivery point and steal the goal at the last second.

## Requirements
- [ ] Replace the exact-location skull blip shown to players for the **opposing team's** hideout with a map/radar area covering a broader region around the hideout.
- [ ] The radar area must still contain the actual hideout coordinates, but must **not** be centered directly on the hideout.
- [ ] When choosing the offset position of the radar area, prefer placing it over drivable areas (avoiding water) where possible; this is a best-effort preference, not a hard requirement (fallback gracefully if no ideal land-only offset is found).
- [ ] Place a skull blip at the **center of the offset area** (not the actual hideout location) so players can still navigate toward the general region when the minimap is out of range.
- [ ] Keep the exact hideout location/blip behavior for the owning team unchanged.
- [ ] Keep configurable/tunable parameters (such as area size, minimum/maximum offset from the actual hideout, and color/alpha) easy to adjust.
- [ ] Clean up the radar area and center skull blip properly whenever the hideout changes, a round resets/ends, a player switches teams/disconnects, or the resource restarts.

## Acceptance Criteria
- [ ] Players viewing the opposing team's hideout on the map/minimap no longer see a skull blip on the exact hideout coordinates.
- [ ] Players see a shaded radar area for the opposing team's hideout that contains the actual hideout, is noticeably offset from center, and has a skull icon centered inside that area.
- [ ] On maps where the hideout is near water, the area offset selection prefers drivable land over water when feasible, and still produces a valid area containing the hideout even if water cannot be fully avoided.
- [ ] Players on the owning team still see their own hideout accurately.
- [ ] When the minimap is out of range of the area, the skull icon at the center of the offset area remains visible on the radar edge/map to guide navigation.
- [ ] No stale radar areas or skull blips persist across round transitions, team changes, player disconnects, hideout updates, or resource restarts.

## Suspected Areas / Components
- **Server:** TBD during research (likely hideout creation/sync logic)
- **Client / UI / Shaders:** TBD during research (likely radar area/blip creation and water/land checks such as `testLineAgainstWater` / `getWaterLevel` if evaluated client-side)
- **Shared / Data / Config:** TBD during research (configurable area size / offset parameters if appropriate)
- **Maps / Meta:** None expected

## Out of Scope
- Changing the owning team's own hideout marker or exact delivery checkpoint mechanics.
- Changing Gold Bar spawning, stealing/tag mechanics, scoring rules, or strict vehicle confinement.
- Guaranteeing 100% water-free placement on all maps/locations (best-effort only).
- Hiding or relocating the actual in-world hideout checkpoint itself.

## Notes & References
- User description: replace the opposite team's exact hideout skull blip with an offset area on the map to prevent camping/blocking the goal, preferring drivable areas (no water) as a soft requirement, and keeping a skull icon at the center of the offset area for out-of-range minimap navigation.
- Exact area dimensions, offset margin, and visual styling (color/opacity) should be proposed during the Research/Planning phase using existing CTG conventions.

## Implementation Plan

### Overview
Keep the enemy hideout area marker fully **server-authoritative** to match the existing blip architecture in `ctg/ctg.server.blips.lua`. When a hideout is spawned for a team in `ctg/ctg.server.hideout.lua`, compute a single stable offset square radar area around the real hideout coordinates and store it in a server-local map keyed by team element (so the area never jumps on subsequent `refreshAllBlips()` calls and does not alter the replicated `HIDEOUT_DATA_KEY` payload).

To prefer drivable land over water on a best-effort basis without relying on client-side world streaming (remote hideouts are not streamed on clients, so client `testLineAgainstWater`/`getWaterLevel` would fail), evaluate candidate offsets server-side using the already-loaded drivable road network `QuadTree` via `getLocations(cx, cy, z, radius)` in `ctg/shared/location.repo.lua`, scoring candidates by drivable point count and quadrant coverage. Render both the `createRadarArea(...)` and the center skull `createBlip(..., 23, ...)` server-side with `setElementVisibleTo` scoped to `team.otherTeam.team`, and destroy radar areas alongside blips inside `refreshAllBlips()`.

### Phase 1: Centralized Configuration (`ctg/ctg.server.properties.lua`)
#### Changes:
- **File:** `ctg/ctg.server.properties.lua`
- **What:** Add tunable constants inside `props.consts` (near `hideoutSpawnDistance`):
  - `enemyHideoutAreaSize = 600` (square width & height in world units)
  - `enemyHideoutAreaMinOffset = 100` (minimum distance between area center and actual hideout so it is noticeably off-center)
  - `enemyHideoutAreaMaxOffset = 240` (maximum desired offset; also clamped to `size / 2 - edgeMargin` so the hideout always stays inside)
  - `enemyHideoutAreaEdgeMargin = 40` (minimum inset from the area border to the actual hideout)
  - `enemyHideoutAreaCandidates = 24` (number of random offset candidates evaluated when scoring for drivable land)
  - `enemyHideoutAreaColor = { r = 255, g = 50, b = 50, a = 110 }` (translucent red shading for the radar area)

### Phase 2: Offset Area Selection & Lifecycle (`ctg/ctg.server.hideout.lua`)
#### Changes:
- **File:** `ctg/ctg.server.hideout.lua`
- **What:**
  - Add a server-local table `local enemyHideoutAreas = {}` keyed by `team.team` (native MTA team element) so each hideout keeps a stable offset area until it is replaced or removed.
  - Implement `computeEnemyHideoutArea(posX, posY, posZ)`:
    - Read sizing, offset, margin, and candidate-count settings from `getConst()`.
    - Compute `halfSize = size / 2`, `maxAxisOffset = math.max(0, halfSize - edgeMargin)`, and `effectiveMaxOffset = math.min(maxOffset, maxAxisOffset)` (clamping `effectiveMinOffset = math.min(minOffset, effectiveMaxOffset)`).
    - Generate up to `candidateCount` candidate centers `(cx, cy) = (posX + dx, posY + dy)` where:
      - `|dx| <= maxAxisOffset` and `|dy| <= maxAxisOffset` (guarantees the real hideout is strictly inside the square with edge margin).
      - `math.sqrt(dx * dx + dy * dy)` is between `effectiveMinOffset` and `effectiveMaxOffset` (guarantees the area is not centered on the hideout).
    - For each candidate, score drivable land coverage using `getLocations(cx, cy, posZ, halfSize)` from `ctg/shared/location.repo.lua` (wrapped in a guard in case `locationsInList` is empty or `getLocations` returns empty):
      - Filter returned points to those inside the candidate square `[cx - halfSize, cx + halfSize] × [cy - halfSize, cy + halfSize]`.
      - Score by `(quadrantsCovered * 1000) + pointCount` so candidates covering multiple quadrants of the square with drivable roads beat candidates where a single road hugs one edge of an otherwise water-filled box.
    - Keep the highest-scoring candidate. If no drivable locations are available at all (empty repo / fallback), accept the first valid geometric candidate so a valid containing offset area is always produced.
    - Return `{ leftX = bestCx - halfSize, bottomY = bestCy - halfSize, sizeX = size, sizeY = size, centerX = bestCx, centerY = bestCy }`.
  - Expose `getEnemyHideoutArea(team)` (returns `enemyHideoutAreas[team.team]`, or lazily computes and caches it if a hideout exists for `team` without a cached area) and `clearEnemyHideoutArea(team)`.
  - In `spawnNewHideoutForTeam(team, otherTeamsHideout)`, compute and store `enemyHideoutAreas[team.team] = computeEnemyHideoutArea(posX, posY, posZ)` right after spawning the hideout.
  - In `removeOldHideout()`, clear `enemyHideoutAreas[team.team] = nil` for every team before calling `refreshAllBlips()`.

### Phase 3: Radar Area & Center Skull Blip Rendering (`ctg/ctg.server.blips.lua`)
#### Changes:
- **File:** `ctg/ctg.server.blips.lua`
- **What:**
  - At the top of `refreshAllBlips()`, right after `destroyElementsByType("blip")`, also call `destroyElementsByType("radararea")` so no stale radar areas persist across refreshes, team switches, quits, round resets, or hideout updates.
  - Inside the `if isTeamsActivated()` loop over `getTeams()`, keep `ownTeamHideoutBlip` (icon `31`) and the Gold Carrier's extra red dot blip (icon `0`) at the exact `(posX, posY, posZ)` **unchanged**.
  - Replace the opposing team's exact-coordinate skull blip (`otherTeamHideoutBlip`) with:
    - Fetch `local area = getEnemyHideoutArea(team)` and `local areaColor = getConst().enemyHideoutAreaColor`.
    - Create `local enemyArea = createRadarArea(area.leftX, area.bottomY, area.sizeX, area.sizeY, areaColor.r, areaColor.g, areaColor.b, areaColor.a, root)` (hidden from `root`, then `setElementVisibleTo(enemyArea, member, true)` for each `member` in `getPlayersInTeam(team.otherTeam.team)`).
    - Create `local otherTeamHideoutBlip = createBlip(area.centerX, area.centerY, posZ, 23, 1, 255, 0, 0, 255, 5)` (hidden from `root`, then `setElementVisibleTo(otherTeamHideoutBlip, member, true)` for each `member` in `getPlayersInTeam(team.otherTeam.team)`).
  - Leave non-team mode (`not isTeamsActivated()`) unchanged (shared icon `31` for all players).

### Phase 4: Resource Manifest (`ctg/meta.xml`) & Integration
#### Changes:
- **File:** `ctg/meta.xml`
- **What:** No changes required. All modified files (`ctg.server.properties.lua`, `ctg.server.hideout.lua`, `ctg.server.blips.lua`) and `shared/location.repo.lua` are already registered in `ctg/meta.xml`.
  - Verify no client-side changes are needed: `ctg/data/hideout.shared.lua` keeps its exact existing shape, so `ctg/client/speed_warning.lua` continues working without modification.

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on `ctg/ctg.server.properties.lua`, `ctg/ctg.server.hideout.lua`, and `ctg/ctg.server.blips.lua` (`luac -p` or `luajit -bl` if available, plus manual check of locals/globals and nil guards).
- [ ] Confirm `enemyHideoutArea*` property names match between `ctg/ctg.server.properties.lua` and their usages in `ctg/ctg.server.hideout.lua` / `ctg/ctg.server.blips.lua`.
- [ ] Confirm `destroyElementsByType("radararea")` in `ctg/ctg.server.blips.lua` does not conflict with any other radar areas in `ctg/` (none exist today).

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] With both teams active and a Gold Carrier holding the gold:
  - Owning team members still see their exact hideout icon (`31`) and the Gold Carrier sees the exact red target blip (`0`).
  - Opposing team members see a translucent red radar area covering the enemy hideout (off-center, never centered directly on the hideout) with a skull blip (`23`) centered inside that area, and **no** skull blip on the exact hideout coordinates.
- [ ] Driving far away so the enemy hideout area leaves the minimap range: the skull blip at the center of the offset area remains visible on the radar edge to guide navigation.
- [ ] Testing coastal/near-water hideouts: the offset area shifts toward drivable land rather than out over open water when feasible, and still produces a valid containing area if water cannot be avoided.
- [ ] Area stability: when a player joins, dies, respawns, or switches teams during an active round, the existing enemy hideout radar area does not jump to a new random offset.
- [ ] Edge cases verified: hideout removal, round end/reset (`forceNextRound`, `resetGame`), team switch, player quit/rejoin, and `restart ctg` leave no stale radar areas or skull blips.
- [ ] Non-team mode (`isTeamsActivated() == false`) continues to show the shared icon `31` with no skull blip or enemy radar area.

## Implementation Summary

### Files Modified
- [ctg.server.properties.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/ctg.server.properties.lua) — Added `enemyHideoutAreaSize` (`600`), `enemyHideoutAreaMinOffset` (`100`), `enemyHideoutAreaMaxOffset` (`240`), `enemyHideoutAreaEdgeMargin` (`40`), `enemyHideoutAreaCandidates` (`24`), and `enemyHideoutAreaColor` (`{ r = 255, g = 50, b = 50, a = 110 }`) inside `props.consts`.
- [ctg.server.hideout.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/ctg.server.hideout.lua) — Added server-local `enemyHideoutAreas` cache keyed by native team element, `computeEnemyHideoutArea(posX, posY, posZ)` using polar sampling and `getLocations(cx, cy, posZ, halfSize * math.sqrt(2))` scored by `(quadrantsCovered * 1000) + pointCount`, `getEnemyHideoutArea(team)` (with lazy cache fallback), `clearEnemyHideoutArea(team)`, caching in `spawnNewHideoutForTeam(...)`, and clearing in `removeOldHideout()`.
- [ctg.server.blips.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/ctg.server.blips.lua) — Added `destroyElementsByType("radararea")` in `refreshAllBlips()`, replaced the opposing team's exact-coordinate skull blip with `createRadarArea(...)` and a center skull `createBlip(area.centerX, area.centerY, posZ, 23, ...)` scoped via `setElementVisibleTo` to `team.otherTeam.team`, and left owning-team and non-team blips unchanged.
- `ctg/meta.xml` — No changes required (all modified files and `shared/location.repo.lua` are already registered).

### Architectural & Behavioral Notes
- Fully server-authoritative, matching existing blip visibility scoping (`setElementVisibleTo`).
- Replicated `HIDEOUT_DATA_KEY` payload shape is unchanged, so `ctg/client/speed_warning.lua` and `ctg/server/distance.meter.lua` continue working without modification.
- Query radius uses `halfSize * math.sqrt(2)` (filtered strictly back to the square `[cx - halfSize, cx + halfSize] × [cy - halfSize, cy + halfSize]`) so corner quadrants of the candidate square are not under-counted.
- Sampling candidate offsets in polar coordinates with `r ∈ [effectiveMinOffset, effectiveMaxOffset]` guarantees every candidate stays inside the square with `enemyHideoutAreaEdgeMargin` and is noticeably off-center.
- Falls back gracefully to the first valid geometric offset candidate if `getLocations` is unavailable or returns no points.

### Verification Performed
- **Cross-file symbol & property check:** Verified via PowerShell `Select-String` across all `ctg/**/*.lua` files that every `enemyHideoutArea*`, `getEnemyHideoutArea`, and `clearEnemyHideoutArea` symbol matches its definition, and confirmed no other `radararea` / `createRadarArea` usages exist in `ctg/`.
- **Manual syntax review:** Verified matching `function`/`if`/`for`/`end` blocks, table syntax, local scoping, and MTA:SA API signatures (`createRadarArea`, `createBlip`, `setElementVisibleTo`, `destroyElementsByType`).
- **Environment limits:** No `luac`/`luajit`/`lua` binary is installed in PATH. Running `c:\games\mtasa\server\MTA Server.exe` smoke check was skipped because the binary path is outside the sandbox (`PermissionDenied`).

### Manual MTA:SA In-Game Test Checklist
1. Enable `/debugscript 3` and run `restart ctg`; confirm zero server or client errors/warnings.
2. With both teams active and a Gold Carrier holding the gold:
   - Owning team sees exact hideout icon (`31`), and Gold Carrier sees exact red target dot (`0`).
   - Opposing team sees a translucent red radar area containing the hideout (off-center) with a skull blip (`23`) centered in the area and **no** skull blip on the exact hideout coordinates.
3. Drive away until the enemy radar area leaves the minimap range; confirm the skull blip remains visible on the radar edge.
4. Test a coastal/near-water hideout; confirm the offset area favors drivable land when feasible and still contains the hideout if water cannot be avoided.
5. Verify area stability when a player joins, dies, respawns, or switches teams during an active round.
6. Verify cleanup on hideout removal, `forceNextRound`, `resetGame`, team switch, player quit/rejoin, and `restart ctg` (no stale radar areas or skull blips).
7. Verify non-team mode (`isTeamsActivated() == false`) continues to show only the shared icon (`31`).
