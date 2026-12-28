# [ctg-0001-debug-location-blips] Debug Visualization of Saved Locations on Map

## Metadata
- **Task ID:** `ctg-0001-debug-location-blips`
- **Type:** Feature
- **Status:** Implemented

## Summary
Add a client-only debug toggle bound to an available function (`F#`) key that visualizes saved locations as blips on the map for the pressing player only. Because MTA:SA has a cap on simultaneous map blips, nearby locations are clustered within a configurable radius (~10–20m) and rendered with intensity scaled by group size, with any remaining blip budget filled by individual locations closest to the player.

## User Story / Motivation
As a developer or admin debugging CTG, I want to press a function key to toggle a local map visualization of saved locations (grouped intelligently to respect the blip limit) so that I can inspect saved location distribution and density without affecting other players or hitting the blip cap.

## Requirements
- [ ] **Toggle Keybind:** Bind an unused `F#` key (exact key TBD during research to avoid conflicts with existing bindings) to toggle the debug location blips on and off.
- [ ] **Local-Only Visibility:** Blips created by this feature are visible strictly to the local player who pressed the key; no other players see them, and no gameplay state is modified.
- [ ] **Blip Limit Awareness:** Respect MTA:SA's maximum blip count limit (exact safe budget TBD during research, accounting for existing gameplay blips so active objective/team blips are not crowded out).
- [ ] **Proximity Grouping / Clustering:** Group saved locations that fall within a ~10–20m radius (exact default/config TBD during research) into single cluster blips to stay within the blip budget.
- [ ] **Group Size Visualization:** Render cluster blips with a more intense color (or equivalent visual intensity cue) when a group contains more member locations.
- [ ] **Closest Individual Fallback:** When the cluster blips do not exhaust the available blip budget, display individual saved locations closest to the local player until the budget is reached.
- [ ] **Clean Removal:** Toggling the visualization off (or stopping the resource) cleanly destroys all debug blips created by this feature without affecting existing game blips.

## Acceptance Criteria
- [ ] Pressing the assigned `F#` key displays saved locations on the map for the local player only; other connected players see no change.
- [ ] Total debug blips created never exceed the configured blip budget / MTA:SA blip limit.
- [ ] Locations within the configured grouping radius (10–20m) are grouped into a cluster blip, and groups with more members display with noticeably higher color intensity than smaller groups.
- [ ] If total clusters are below the blip budget, individual saved locations closest to the player are shown until the budget is filled (or all locations are represented).
- [ ] Pressing the `F#` key again removes all debug blips cleanly.
- [ ] Stopping/restarting the resource or disconnecting leaves no orphaned blips and does not interfere with active gameplay blips (Gold Bar, hideouts, players, power-ups).

## Suspected Areas / Components
- **Server:** `ctg/server/location.db.lua` (if saved locations need to be synced to the client on demand; TBD during research)
- **Client / UI / Shaders:** `ctg/client/location.client.lua`, `ctg/client/location.plotter.lua`, `ctg/client/keybinds.ui.lua` (check existing F-key bindings and location visualization helpers)
- **Shared / Data / Config:** `ctg/shared/location.repo.lua`, `ctg/shared/locations/reducer.cluster.lua`, `ctg/shared/locations/reducer.meanPos.lua`, `ctg/locations.json`
- **Maps / Meta:** `ctg/meta.xml` (only if a new script file is added; TBD during research)

## Out of Scope
- Modifying core gameplay mechanics (Gold Bar spawning, stealing, hideouts, scoring, vehicle confinement, or power-ups).
- Showing saved locations to all players or altering existing gameplay blips.
- Adding UI menus/windows or editing/deleting saved locations from the map.
- Persistent storage changes to `locations.json` or the location database schema.

## Notes & References
- **Original user request:** "By pressing a key (a F# key) saved locations should be shown on the map. I think there is a limit how many locations that can have blips on the map so we need to be a bit smart. We probably need to group saved locations that are close together (and maybe show them with a more intense color of it has many members in the group). Maybe group every location in 10 or 20m radious. If we haven't reached the blip limit we can start showing indiviual locations that are closest to the player. THe visualisation will only be visible for the player who pressed the button and is only used for debug purposes."
- Project already includes `ctg/shared/locations/reducer.cluster.lua`, `ctg/shared/locations/reducer.meanPos.lua`, `ctg/shared/location.repo.lua`, `ctg/client/location.client.lua`, and `ctg/client/location.plotter.lua` — research should inspect these for reuse.
- Research should also verify which `F#` keys are already bound and confirm the safe MTA:SA blip limit.

## Implementation Plan

### Overview
Implement a self-contained, client-only debug visualizer in a new script `ctg/client/location.debug.blips.lua`, registered in `ctg/meta.xml` after the shared location repository and `client/location.client.lua`.

- **No server changes / strictly local:** All blips are created client-side via `createBlip(...)` so only the pressing player sees them. Server-side `destroyElementsByType("blip")` in `ctg/ctg.server.blips.lua` cannot affect them, and no gameplay state, `elementData`, or network traffic is introduced.
- **Non-destructive clustering:** Instead of calling `reduceLocationsInRepo()` / `ClusterReducer` (which mutate point objects, assume `point.id == index`, omit member counts, and overwrite `location.repo.lua`), compute clusters in a local spatial-hash-accelerated greedy radius pass over a snapshot of `getAllLocations()`.
- **Safe defaults (all centralized at the top of `ctg/client/location.debug.blips.lua`):**
  - `TOGGLE_KEY = "F5"` (confirmed unbound across all CTG client/server scripts; avoids MTA-reserved `F8`, `F11`, `F12` and active CTG binds `F1`, `F2`, `F4`, `F6`, `F7`).
  - `MAX_DEBUG_BLIPS = 120` (leaves generous headroom below MTA:SA's hard radar blip cap of 175 for server-created player and objective blips).
  - `CLUSTER_RADIUS = 15` meters (midpoint of the requested 10–20m range).
  - `MIN_CLUSTER_MEMBERS = 2` (groups with ≥2 points render as intensity-scaled cluster blips; remaining budget fills with closest individual saved locations to the local player).
- **No changes to `ctg/client/keybinds.ui.lua`:** Consistent with existing debug/admin keys (`F6`, `F7`), the player-facing keybinds HUD stays clean.

### Phase 1: Client-Side Debug Blip Visualizer
#### Changes:
- **File:** `ctg/client/location.debug.blips.lua` *(new file)*
- **What:**
  1. **Configuration constants** at the top of the file:
     - `TOGGLE_KEY = "F5"`
     - `MAX_DEBUG_BLIPS = 120`
     - `CLUSTER_RADIUS = 15.0`
     - `MIN_CLUSTER_MEMBERS = 2`
     - `BLIP_VISIBLE_DISTANCE = 16383` (visible across the entire map)
     - Color ramp constants for cluster intensity (low: warm yellow `255, 220, 80, 180` → high: bright red `255, 30, 0, 255`) and individual fallback blips (soft cyan `100, 200, 255, 200`).
     - Blip ordering kept strictly below active objective blips (`ordering = 1..5` for clusters scaled by size, `0` for individuals; `ctg.server.blips.lua` uses `10` for critical gold/hideout blips).
  2. **State tracking:**
     - `isVisible = false`
     - `debugBlips = {}` (array of blip elements created exclusively by this module)
  3. **Blip cleanup helper (`clearDebugBlips()`):**
     - Iterates `debugBlips`, calls `destroyElement(blip)` when `isElement(blip)` is true, and resets `debugBlips = {}`.
  4. **Spatial-grid radius clustering (`clusterLocations(points, radius)`):**
     - Uses a 2D spatial hash grid keyed by `floor(x / radius) .. ":" .. floor(y / radius)` so lookups run in ~O(N) for 7,077+ locations without blocking the frame or mutating `location.repo.lua` entries.
     - For each point, checks the 3×3 neighboring grid cells for an existing cluster whose anchor/mean position is within `radius` (squared distance `dx*dx + dy*dy <= radius*radius`).
     - If found, adds the point to that cluster and updates its running centroid sum (`sumX`, `sumY`, `sumZ`, `count`).
     - Otherwise, starts a new cluster entry seeded by that point.
     - Returns two lists: `multiClusters` (`count >= MIN_CLUSTER_MEMBERS`) and `singletons` (`count == 1`).
  5. **Color & size scaling (`getClusterVisuals(count, maxCount)`):**
     - Uses logarithmic normalization `t = maxCount > 1 and math.min(1, math.log(count) / math.log(maxCount)) or 0` so differences between small, medium, and large clusters remain visually clear even if a few dense hotspots exist.
     - Linearly interpolates `(r, g, b, a)` from low-intensity yellow to high-intensity red.
     - Uses `icon = 0` (tintable marker), `size = (t >= 0.5) and 2 or 1`, and `ordering = 1 + math.floor(t * 4)` (range `1..5`).
  6. **Render / budget allocation (`showDebugBlips()`):**
     - Calls `clearDebugBlips()` first to guarantee idempotency.
     - Reads `local allLocations = getAllLocations()`; if empty (e.g., pressed immediately during async initial load from `locations.json`), notifies the local player via `outputChatBox` and returns cleanly.
     - Runs `clusterLocations(allLocations, CLUSTER_RADIUS)`.
     - **Step A — Cluster blips:** Sorts `multiClusters` by `count` descending. Creates blips up to `MAX_DEBUG_BLIPS` using the centroid `(sumX/count, sumY/count, sumZ/count)` and `getClusterVisuals(count, maxCount)`.
     - **Step B — Closest individual fallback:** Computes `remaining = MAX_DEBUG_BLIPS - #debugBlips`. If `remaining > 0`:
       - Reads `px, py = getElementPosition(localPlayer)`.
       - Collects candidate individual points (preferring `singletons` first; if still short of `remaining`, includes remaining individual locations from `allLocations` that weren't already placed at a cluster centroid).
       - Sorts candidates by squared 2D distance to `(px, py)` ascending.
       - Creates individual blips (`icon = 0`, `size = 1`, soft cyan `100, 200, 255, 200`, `ordering = 0`) until `#debugBlips == MAX_DEBUG_BLIPS` or candidates are exhausted.
     - Logs a concise local chat summary (e.g., cluster count, individual count, total blips created vs `MAX_DEBUG_BLIPS`, and total saved locations scanned).
  7. **Toggle & keybind (`toggleDebugLocationBlips()`):**
     - Flips `isVisible`; if `true` calls `showDebugBlips()`, else calls `clearDebugBlips()` and outputs a brief local status message.
     - Binds `TOGGLE_KEY` (`"F5"`, `"down"`) on `onClientResourceStart` (and avoids double-binding by calling `unbindKey` first or binding once at startup).
  8. **Lifecycle cleanup:**
     - `addEventHandler("onClientResourceStop", resourceRoot, ...)` calls `clearDebugBlips()`, unbinds `TOGGLE_KEY`, and resets `isVisible = false`.

### Phase 2: Resource Manifest (`meta.xml`) Registration
#### Changes:
- **File:** `ctg/meta.xml`
- **What:**
  - Add `<script src="client/location.debug.blips.lua" type="client" />` directly after `<script src="client/location.client.lua" type="client" />` (so `shared/quad.tree.lua`, `shared/location.repo.lua`, and `client/location.plotter.lua` are already loaded).

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on `ctg/client/location.debug.blips.lua` (`luac -p` or `luajit -bl` if available, plus manual review for typos and global/local scoping).
- [ ] `ctg/meta.xml` is valid XML and registers `client/location.debug.blips.lua` with `type="client"` after `shared/location.repo.lua` and `client/location.client.lua`.
- [ ] Confirm zero server events or `elementData` writes are added, and zero mutations are made to `location.repo.lua` or `locations.json`.

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] Pressing `F5` displays debug location blips on the radar and `F11` map for the pressing player only; a second connected client sees no debug blips.
- [ ] Chat summary reports total blips created ≤ `120` (well under MTA's 175 blip cap) alongside the cluster and individual counts.
- [ ] Nearby saved locations within 15m are merged into single cluster blips, and larger clusters render noticeably redder/more intense (and larger/on top) than smaller clusters.
- [ ] When cluster blips are below `120`, remaining budget fills with individual cyan blips closest to the local player's position.
- [ ] Pressing `F5` a second time removes all debug blips cleanly while leaving all gameplay blips (Gold Bar, hideouts, players) untouched.
- [ ] Edge cases verified:
  - Pressing `F5` immediately after join (while `locations.json` is still loading in 2,000-point chunks) handles empty/partial data gracefully without errors.
  - Gold carrier / round state changes (which trigger server `refreshAllBlips()`) do not remove or break local debug blips, and debug blips do not hide objective blips (`ordering = 10` remains on top).
  - `restart ctg` or player disconnect leaves no orphaned blips.

## Implementation Summary

### Files Created
- `ctg/client/location.debug.blips.lua` — Self-contained client-only debug visualizer bound to `F5`:
  - Centralized config constants at top of file: `TOGGLE_KEY = "F5"`, `MAX_DEBUG_BLIPS = 120`, `CLUSTER_RADIUS = 15.0`, `MIN_CLUSTER_MEMBERS = 2`, `BLIP_VISIBLE_DISTANCE = 16383`, cluster color ramp (`CLUSTER_COLOR_LOW` warm yellow → `CLUSTER_COLOR_HIGH` bright red), `INDIVIDUAL_COLOR` (soft cyan), and ordering (`0` for individuals, `1..5` for clusters so critical objective blips at `ordering = 10` remain on top).
  - Non-destructive 2D spatial-hash greedy radius clustering (`clusterLocations`) over `getAllLocations()` without mutating `location.repo.lua` entries or running `ClusterReducer`.
  - Logarithmic color/size/ordering scaling (`getClusterVisuals`) sorted largest-cluster-first up to `MAX_DEBUG_BLIPS`.
  - Remaining blip budget filled with closest individual locations to `localPlayer` (preferring singletons first, then remaining saved locations if still under budget).
  - Idempotent cleanup (`clearDebugBlips`), chat status summary, graceful handling when `locations.json` has not finished loading yet, and clean `onClientResourceStart` / `onClientResourceStop` keybind & element lifecycle management.

### Files Modified
- `ctg/meta.xml` — Registered `<script src="client/location.debug.blips.lua" type="client" />` directly after `client/location.client.lua` (line 141).

### Architectural & Behavioral Notes
- Strictly client-side and local to the pressing player; zero server changes, zero custom events, zero `elementData` writes, and zero mutations to `location.repo.lua` or `locations.json`.
- Server-side `destroyElementsByType("blip")` in `ctg/ctg.server.blips.lua` does not affect these client-created blips.
- `ctg/client/keybinds.ui.lua` was intentionally left unchanged, matching existing debug/admin keys (`F6`, `F7`).

### Verification Performed
- **Lua syntax / static review:** No local `luac`/`luajit`/`lua` binary is installed in this environment; performed manual static review of `ctg/client/location.debug.blips.lua` (all blocks balanced, all symbols `local`, MTA client API signatures verified, element validation with `isElement`).
- **Manifest check:** Verified `ctg/meta.xml` places `client/location.debug.blips.lua` with `type="client"` after `shared/location.repo.lua` and `client/location.client.lua`. (PowerShell `[xml]` cast reported only the pre-existing undeclared `edf:` prefix on line 2 of MTA's `meta.xml`.)
- **Cross-file consistency:** Confirmed zero new network events or `elementData` keys; only calls `getAllLocations()` from `shared/location.repo.lua`.
- **Server smoke test (`MTA Server.exe`):** Skipped because `c:\games\mtasa\server\MTA Server.exe` is inaccessible from the sandboxed shell (`Access Denied`), and `MTA Server.exe` does not validate client-only scripts.

### Manual MTA:SA In-Game Test Checklist
1. Start or restart the resource (`restart ctg`) with `/debugscript 3` active; verify zero errors or warnings.
2. Press `F5` and confirm debug location blips appear on the radar and `F11` map for you only (a second player should see no change).
3. Check the local chat summary confirms total blips ≤ `120`, with cluster and individual counts displayed.
4. Confirm nearby locations within `15m` merge into single cluster blips, and larger clusters render noticeably redder/larger/higher-ordering than smaller clusters.
5. Confirm that when clusters are below `120`, remaining budget fills with soft cyan individual blips closest to your position.
6. Press `F5` again and confirm all debug blips are removed cleanly while gameplay blips (Gold Bar, hideouts, players) remain intact.
7. Test edge cases: pressing `F5` right after join before `locations.json` finishes loading, verifying server `refreshAllBlips()` (gold pickup/drop) does not break local debug blips, and confirming `restart ctg` / disconnect leaves no orphaned blips.
