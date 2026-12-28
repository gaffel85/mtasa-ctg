# [ctg-0006-player-head-start] Per-Player Head Start Percentage

## Metadata
- **Task ID:** `ctg-0006-player-head-start`
- **Type:** Feature
- **Status:** Implemented

## Summary
Add the ability for admins to configure a head start percentage for any player in the admin interface. At the start of each new round, a player with a non-zero head start percentage receives a head start in that percentage of rounds (e.g., 50% means 50% of new rounds). When triggered, the player spawns at a saved location positioned between the normal starting point and the Gold Bar, provided one can be found closer than 0.75 of the total distance from the starting point to the Gold Bar; otherwise, the player starts with the rest of the players.

## User Story / Motivation
As an admin, I want to set a per-player head start percentage in the admin interface so that weaker players can be given a fairer chance to reach the Gold Bar in a configurable proportion of new rounds.

## Requirements
- [ ] Provide a control in the admin interface allowing admins to view and set a head start percentage (0–100%) for any player.
- [ ] Default the head start percentage to 0% (no head start) for players without a configured value.
- [ ] At the start of each new round, evaluate each player's configured head start percentage to determine whether that player receives a head start for the round (e.g., 50% triggers a head start in 50% of new rounds).
- [ ] When a player qualifies for a head start, search for a saved location between the round's normal starting point (where all other players start) and the Gold Bar's spawn location.
- [ ] Only use a candidate saved location if its distance to the Gold Bar is strictly less than 0.75 of the total distance between the normal starting point and the Gold Bar.
- [ ] If no saved location satisfies the distance requirement (or no saved locations are available), spawn the player at the normal starting point with the rest of the players.
- [ ] Ensure the player remains in strict vehicle confinement when spawned at the head start location (spawned inside their vehicle as in normal round starts).

## Acceptance Criteria
- [ ] An admin can set, change, and reset (to 0%) the head start percentage for any player through the admin interface.
- [ ] A player with 0% never receives a head start and always starts with the rest of the players.
- [ ] A player with 100% attempts to receive a head start on every new round; a player with 50% receives a head start in 50% of new rounds (statistically or by configured cadence, to be confirmed during research/planning).
- [ ] When a head start is granted and a valid saved location exists closer than 0.75 of the total starting-point-to-Gold-Bar distance, the player starts at that saved location in their vehicle.
- [ ] When no saved location is closer than 0.75 of the total distance, the player cleanly falls back to starting at the normal starting point with the rest of the players.
- [ ] Edge cases are handled gracefully: player disconnect, players joining mid-round, round restarts, vehicle respawn, and resource restart.

## Suspected Areas / Components
- **Server:** TBD during research (round start/spawn logic, saved location storage/lookup, player settings/admin RPCs)
- **Client / UI / Shaders:** TBD during research (admin interface DGS/UI for per-player settings)
- **Shared / Data / Config:** TBD during research (persistence/config for per-player head start percentage, saved locations data)
- **Maps / Meta:** TBD during research

## Out of Scope
- Automatic skill detection or automatic adjustment of a player's head start percentage.
- Changing how the Gold Bar spawns or how team hideout delivery works.
- Modifying non-round-start respawns (e.g., water drops or mid-round vehicle destruction) unless required by research findings.

## Notes & References
- User description:
  > To help "weak" players I want it to be possible to set a head start percentage in the admin interface for any player. If the percentage is 50% it will get a head start 50% of the new rounds. A head start is created by finding a saved location between the starting point (where all other players are starting) and the gold bar. If a saved location can't be found that is closer than 0.75 of the total distance the player will start with the rest of the players.
- Follow-up details to verify during Research:
  - How existing saved locations are stored and queried in CTG.
  - Whether per-player admin settings are persisted across reconnects/restarts or kept in memory per session.
  - Whether the percentage should be evaluated randomly per round or via a deterministic ratio/counter.

## Implementation Plan

### Overview
Follow the existing per-player admin setting architecture used by invulnerable mode (`ctg/data/invulnerable.shared.lua` + `ctg/server/invulnerable_manager.lua`). Store each player's configured head start percentage (0–100, default 0) in server memory synced via `elementData` (`"headStartPercent"`), reset on `onPlayerJoin` and `onResourceStop`, and use a deterministic Bresenham-style accumulator per player so a configured percentage (e.g., 50%) triggers in exactly that proportion of new rounds even over short sessions.

During `startPostDeliveryTransition` (the black-screen round setup in `ctg/server/round_transition.manager.lua`), after spawning the new Gold Bar, evaluate each player's head start eligibility. Eligible players search `ctg/shared/location.repo.lua` (`getLocations(gx, gy, gz, maxGoldDist)`) for a saved location strictly between the normal starting point and the Gold Bar whose 2D distance to the Gold Bar is strictly less than `0.75 * totalDist` (centralized in `ctg/ctg.server.properties.lua`). Qualifying players are spawned at that location inside their vehicle, facing the Gold Bar, locked and ghosted through the normal countdown; otherwise they cleanly fall back to the normal starting point with everyone else.

### Phase 1: Shared Configuration & Data Accessors
#### Changes:
- **File:** `ctg/ctg.server.properties.lua`
  - **What:** Add centralized constants under `props.consts`:
    - `headStartMaxGoldDistanceRatio = 0.75` (maximum allowed distance to the Gold Bar as a fraction of total start-to-gold distance; candidate must be strictly less than `totalDist * ratio`).
    - `headStartCorridorWidthRatio = 0.35` (optional soft lateral corridor preference relative to `totalDist` so picks stay reasonably aligned between start and gold; if no candidate is inside the corridor, fall back to any candidate strictly between start and gold within `headStartMaxGoldDistanceRatio`).
- **File:** `ctg/data/head_start.shared.lua` (new)
  - **What:** Follow `ctg/data/invulnerable.shared.lua` pattern:
    - `local PLAYER_HEAD_START_DATA_KEY = "headStartPercent"`
    - `getPlayerHeadStartDataKey()` → returns `"headStartPercent"`.
    - `clampHeadStartPercent(value)` → converts to number, clamps to `[0, 100]`, rounds to integer (`math.floor(n + 0.5)`), returns `0` for invalid input.
    - `getPlayerHeadStartPercent(player)` → returns clamped value from `getElementData(player, PLAYER_HEAD_START_DATA_KEY)` or `0` if invalid/unset.

### Phase 2: Server-Side Head Start Manager & Admin RPC
#### Changes:
- **File:** `ctg/server/head_start_manager.lua` (new)
  - **What:**
    - Maintain module-local tables keyed by player element:
      - `headStartPercents = {}` (integer `0..100`)
      - `headStartAccumulators = {}` (running accumulator for deterministic percentage cadence)
    - `setPlayerHeadStartPercent(player, percent)`:
      - Validate `isElement(player)` and `getElementType(player) == "player"`.
      - Clamp via `clampHeadStartPercent(percent)`.
      - Store in `headStartPercents[player]`, reset `headStartAccumulators[player] = 0` so changes take effect cleanly, and sync via `setElementData(player, getPlayerHeadStartDataKey(), clamped)`.
      - Return `true, clamped`.
    - `consumePlayerHeadStartForRound(player)`:
      - Read `percent = headStartPercents[player] or 0`.
      - If `percent <= 0`, return `false`.
      - If `percent >= 100`, return `true`.
      - Deterministic accumulator: `acc = (headStartAccumulators[player] or 0) + percent`; if `acc >= 100` then set `headStartAccumulators[player] = acc - 100` and return `true`; else set `headStartAccumulators[player] = acc` and return `false`.
    - `findHeadStartLocation(sx, sy, sz, gx, gy, gz)`:
      - Compute `dx = gx - sx`, `dy = gy - sy`, `totalDist = getDistanceBetweenPoints2D(sx, sy, gx, gy)`. If `totalDist <= 0`, return `nil`.
      - Read `maxRatio` (default `0.75`) and `corridorRatio` (default `0.35`) from `getConst()`.
      - Compute `maxGoldDist = totalDist * maxRatio` and `lenSq = dx * dx + dy * dy`.
      - Guard if `getLocations` is unavailable or returns empty; query `getLocations(gx, gy, gz, maxGoldDist)`.
      - Filter candidates where:
        - `loc` has valid numeric `x, y, z`.
        - Projection `t = ((loc.x - sx) * dx + (loc.y - sy) * dy) / lenSq` satisfies `t > 0 and t < 1` (strictly between start and gold along the segment).
        - `distToGold = getDistanceBetweenPoints2D(loc.x, loc.y, gx, gy)` satisfies `distToGold < maxGoldDist` (strictly less than `0.75 * totalDist`).
        - Partition matches into `corridorCandidates` (perpendicular distance `math.abs((loc.x - sx) * (-dy) + (loc.y - sy) * dx) / totalDist <= totalDist * corridorRatio`) and `otherCandidates`.
      - Use `corridorCandidates` if non-empty, otherwise `otherCandidates`; if both are empty, return `nil`.
      - Prefer rotated (`speedMet`) locations via `getRotatedLocationsOrOther(pool, 1, true)` when available (matching `gather.players.lua` convention), otherwise choose a random entry from `pool`.
      - Return the chosen `{ x, y, z, ... }` table.
    - Lifecycle handlers (matching `invulnerable_manager.lua`):
      - `onPlayerJoin`: `setElementData(source, getPlayerHeadStartDataKey(), 0)` (and ensure tables are cleared).
      - `onPlayerQuit`: `headStartPercents[source] = nil`, `headStartAccumulators[source] = nil`.
      - `onResourceStop` (on `resourceRoot`): reset `elementData` to `0` for all tracked valid players and clear both tables.
- **File:** `ctg/server/admin.control.lua`
  - **What:**
    - Register `addEvent("adminSetPlayerHeadStart", true)`.
    - Add handler `addEventHandler("adminSetPlayerHeadStart", resourceRoot, function(targetPlayer, percent) ...)`:
      - Authorize via existing `isAuthorizedAdmin(client)`; send error chat message if unauthorized.
      - Validate `isElement(targetPlayer) and getElementType(targetPlayer) == "player"`.
      - Validate `tonumber(percent) ~= nil`.
      - Call `local ok, applied = setPlayerHeadStartPercent(targetPlayer, percent)`.
      - On success, notify players/admin via `outputChatBox` (e.g., `"Head start for <name> set to <applied>%."`).

### Phase 3: Server Round-Start Integration
#### Changes:
- **File:** `ctg/server/round_transition.manager.lua`
  - **What:**
    - In `startPostDeliveryTransition(oldHideoutEdl)` inside the `"black"` phase loop (`for _, player in ipairs(getElementsByType("player"))`):
      - Default spawn target for the player to `(sx, sy, sz, rz)`.
      - If `consumePlayerHeadStartForRound` and `consumePlayerHeadStartForRound(player)` returns `true`:
        - Call `local hsLoc = findHeadStartLocation and findHeadStartLocation(sx, sy, sz, gx, gy, gz)`.
        - If `hsLoc` is found, override that player's spawn coordinates to `hsLoc.x, hsLoc.y, hsLoc.z` and orient them toward the Gold Bar using `computeHeadingToTarget(hsLoc.x, hsLoc.y, gx, gy)`.
        - If `hsLoc` is `nil`, leave the player at `(sx, sy, sz, rz)` (clean fallback to normal starting point).
      - Call `placeAndLockPlayer(player, px, py, pz, prz, initialGhostSeconds, true)` — preserves strict vehicle confinement, spawns/warps vehicle if needed, fixes vehicle, freezes/locks until countdown 0, and applies ghost mode.
    - Leave `handlePlayerJoinDuringTransition(player)` spawning at the shared `spawnPos` since newly joined players default to `0%` head start.

### Phase 4: Client-Side Admin Panel UI
#### Changes:
- **File:** `ctg/client/admin_dgs.lua`
  - **What:**
    - Add module-local `headStartEdit = nil` (cleared when closing `adminWindow` alongside `powerListPane`, `stealModeLabel`, etc.).
    - In the `"Players"` tab:
      - Shrink `playerList` height from `height - 300` to `height - 340` to make room for the Head Start row.
      - Update grid list columns to 4 columns totaling `1.0`: `"Player"` (`0.42`), `"Power"` (`0.18`), `"Invuln"` (`0.18`), `"Head Start"` (`0.22`).
      - Shift existing control rows up by 40px (or place the new Head Start row cleanly right below `Teleport Selected to Destination` at `height - 125`—since `tabPanel` height is `height - 80`, keeping `playerList` at `height - 340` and placing Head Start at `height - 125` leaves comfortable margins without touching other row Y coordinates). Specifically:
        - `headStartLabel = DGS:dgsCreateLabel(10, height - 125, 110, 30, "Head Start %:", false, playerTab)`
        - `headStartEdit = DGS:dgsCreateEdit(120, height - 125, 80, 30, "0", false, playerTab)`
        - `setHeadStartBtn = DGS:dgsCreateButton(210, height - 125, width - 220, 30, "Set Head Start %", false, playerTab)`
      - Note: Since `tabPanel` has tabs taking ~25px at the top, verify exact bottom fit inside `playerTab` (`height - 80` = 620px; placing the bottom-most row at `y = height - 165` with the new row right above or adjusting `playerList` to `height - 340` and moving the 4 rows up by 40px guarantees no clipping at the bottom of `tabPanel`). Moving the 4 rows up by 40px (`height - 320`, `height - 280`, `height - 240/245`, `height - 205`, new Head Start row at `height - 165`) keeps the exact same safe bottom margin as the existing UI.
      - On `setHeadStartBtn` click (`onDgsMouseClickUp`): read selected player row and `tonumber(DGS:dgsGetText(headStartEdit))`, validate non-nil, resolve `getPlayerFromName(playerName)`, and call `triggerServerEvent("adminSetPlayerHeadStart", resourceRoot, targetPlayer, val)`.
      - On `playerList` selection change (`onDgsGridListSelect`): populate `headStartEdit` with the selected player's current `getPlayerHeadStartPercent(targetPlayer)` so admins can inspect/edit easily.
    - In `updatePlayerList()`: populate column 4 with `tostring(getPlayerHeadStartPercent(player)) .. "%"`.
    - In `onClientElementDataChange` (on `root`): also refresh `updatePlayerList()` when `dataName == getPlayerHeadStartDataKey()`.

### Phase 5: Resource Manifest (`meta.xml`)
#### Changes:
- **File:** `ctg/meta.xml`
  - **What:**
    - Register `data/head_start.shared.lua` (both server and client) right after `data/invulnerable.shared.lua` (`L33-L34`), so `getPlayerHeadStartDataKey()`, `clampHeadStartPercent()`, and `getPlayerHeadStartPercent()` load before `admin.control.lua`, `head_start_manager.lua`, `round_transition.manager.lua`, and `client/admin_dgs.lua`.
    - Register `server/head_start_manager.lua` (server) right after `server/invulnerable_manager.lua` (`L117`), before `server/round_transition.manager.lua` (`L140`).

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on all modified/created `.lua` files (`luac -p` or `luajit -bl` if available, plus manual review of globals/locals).
- [ ] `data/head_start.shared.lua` (server + client) and `server/head_start_manager.lua` (server) are listed in `ctg/meta.xml` in valid load order.
- [ ] Event name `adminSetPlayerHeadStart` matches between `addEvent(..., true)`, `addEventHandler`, and `triggerServerEvent`.
- [ ] `elementData` key `"headStartPercent"` is accessed strictly through `getPlayerHeadStartDataKey()`.

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] Admin panel (`F6` → `Players` tab) displays the `"Head Start"` column defaulting to `0%`, with no UI overlap or bottom clipping.
- [ ] Admin can select a player, enter values (e.g., `0`, `50`, `100`, and out-of-range like `150` or `-10` which clamp to `100`/`0`), click `Set Head Start %`, and see the column update immediately.
- [ ] Non-admin player attempting to trigger `adminSetPlayerHeadStart` is rejected with an authorization message.
- [ ] Player with `0%` always starts with the rest of the players at the normal starting point.
- [ ] Player with `100%` spawns at a saved location between start and Gold Bar (closer than `0.75 * totalDist`), inside their vehicle facing the Gold Bar, locked/ghosted during preview and countdown.
- [ ] Player with `50%` alternates receiving a head start on every other new round (exact 50% cadence).
- [ ] When no saved location satisfies `< 0.75 * totalDist` (e.g., empty/unloaded `locations.json`), player cleanly falls back to the normal starting point.
- [ ] Edge cases verified: player quit/rejoin resets to `0%` and clears tables, mid-round join during transition spawns at shared `spawnPos`, vehicle-less player is spawned into a new vehicle at the head start location, and `restart ctg` leaves no orphaned data/UI.

## Implementation Summary

### Files Created
- [ctg/data/head_start.shared.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/data/head_start.shared.lua) — Shared data key accessor (`getPlayerHeadStartDataKey()` → `"headStartPercent"`), integer clamping helper (`clampHeadStartPercent(value)`), and element data reader (`getPlayerHeadStartPercent(player)`).
- [ctg/server/head_start_manager.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/server/head_start_manager.lua) — Server-authoritative manager storing per-player percentages and deterministic Bresenham-style round accumulators, candidate location search (`findHeadStartLocation`), and lifecycle cleanup (`onPlayerJoin`, `onPlayerQuit`, `onResourceStop`).

### Files Modified
- [ctg/ctg.server.properties.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/ctg.server.properties.lua) — Added `headStartMaxGoldDistanceRatio = 0.75` and `headStartCorridorWidthRatio = 0.35` under `props.consts`.
- [ctg/server/admin.control.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/server/admin.control.lua) — Registered and handled `adminSetPlayerHeadStart` with `isAuthorizedAdmin(client)` check, player/number validation, clamping via `setPlayerHeadStartPercent`, and chat broadcast on change.
- [ctg/server/round_transition.manager.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/server/round_transition.manager.lua) — Updated the `"black"` phase loop in `startPostDeliveryTransition` to consume head start eligibility per player, search for a qualifying saved location, orient qualifying players toward the Gold Bar, and fall back cleanly to `(sx, sy, sz, rz)` when none is found; all spawns continue through `placeAndLockPlayer`.
- [ctg/client/admin_dgs.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/client/admin_dgs.lua) — Added `"Head Start"` column (`0.22`), shifted existing `"Players"` tab controls up by 40px (shrinking `playerList` height to `height - 340`), added the `Head Start %` edit box and `Set Head Start %` button, synced selection into `headStartEdit`, and refreshed the list on `headStartPercent` element data changes.
- [ctg/meta.xml](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/meta.xml) — Registered `data/head_start.shared.lua` (server & client) after `data/invulnerable.shared.lua` and `server/head_start_manager.lua` (server) after `server/invulnerable_manager.lua`.

### Key Architectural & Behavioral Notes
- **Vehicle confinement & server authority:** Qualifying players are spawned through the existing `placeAndLockPlayer` path so vehicle creation/warp, freeze/lock, and ghosting stay identical to normal round starts. Percentages and accumulators live only on the server and are synced read-only via `"headStartPercent"`.
- **Deterministic cadence:** Changing a player's percentage resets their accumulator to `0`. A `50%` setting grants a head start on every other new round; `0%` never triggers; `100%` always attempts to trigger.
- **Distance & corridor filtering:** `findHeadStartLocation` queries `getLocations(gx, gy, gz, totalDist * maxRatio)` and filters strictly to `0 < t < 1` and `distToGold < totalDist * maxRatio`, preferring candidates within `headStartCorridorWidthRatio * totalDist` perpendicular distance and preferring rotated (`speedMet`) locations via `getRotatedLocationsOrOther`.

### Verification Performed
- **Static & cross-file checks:**
  - Verified `adminSetPlayerHeadStart` matches across `addEvent(..., true)`, `addEventHandler` (`ctg/server/admin.control.lua`), and `triggerServerEvent` (`ctg/client/admin_dgs.lua`).
  - Verified `"headStartPercent"` is accessed strictly through `getPlayerHeadStartDataKey()`.
  - Verified `ctg/meta.xml` load order places `data/head_start.shared.lua` and `server/head_start_manager.lua` before all consumers.
  - Manual Lua syntax review completed for all created/modified `.lua` files (`luac`/`luajit`/`lua` not installed in environment).
- **Server smoke check (`MTA Server.exe`):** Not executed — sandbox denied access to `c:\games\mtasa\server\MTA Server.exe` (`PermissionDenied`).

### Manual MTA:SA Test Checklist
1. Run `restart ctg` on the server and enable `/debugscript 3` on the client; verify zero errors or warnings in both server console and client debugscript.
2. Open the Admin Panel (`F6` → `Players` tab); confirm the `"Head Start"` column appears defaulting to `0%`, with no control overlap or clipping.
3. Select a player, test setting `0`, `50`, `100`, and out-of-range values (`-10` → `0%`, `150` → `100%`) via `Set Head Start %`; confirm the column updates immediately and selecting the row populates `Head Start %`.
4. Confirm a non-admin cannot use `adminSetPlayerHeadStart` (rejected with authorization message).
5. Play multiple rounds:
   - `0%` player always starts at the normal starting point.
   - `100%` player starts at a saved location between start and Gold Bar (closer than `0.75 * totalDist`), inside their vehicle facing the Gold Bar, locked and ghosted through preview/countdown.
   - `50%` player alternates receiving a head start every other new round.
   - If no saved location satisfies `< 0.75 * totalDist`, the player falls back to the normal starting point.
6. Verify edge cases: player quit/rejoin resets to `0%`, mid-round join during transition spawns at shared `spawnPos`, vehicle-less player spawns into a new vehicle at the head start location, and `restart ctg` cleans up state and UI.

## Post-Implementation Updates

The following changes were applied after initial implementation based on in-game testing:

1. **Removed authorization restriction on `adminSetPlayerHeadStart`** (`ctg/server/admin.control.lua`)
   - Removed the `isAuthorizedAdmin(client)` check so any player can set head start percentages (matching `adminTogglePlayerInvulnerable`).
2. **Prevented keybinds from firing while typing in Admin Panel edit boxes** (`ctg/client/admin_dgs.lua`)
   - Added `onDgsFocus` / `onDgsBlur` listeners on `adminWindow` that toggle `guiSetInputEnabled(true/false)` for `dgs-dxedit` elements, plus cleanup in `closeAdminWindow()` and `onClientResourceStop`.
   - Previously, typing digits like `5` in `Head Start %` triggered debug keybinds.
3. **Removed victory sequence debug keybinds** (`ctg/client/victory.client.lua`)
   - Removed the temporary `5`–`9` `bindKey` loop that triggered `requestVictorySequence`.
4. **Added `[HEADSTART]` server debug logging** (`ctg/server/head_start_manager.lua`, `ctg/server/round_transition.manager.lua`)
   - Logged percentage updates, accumulator transitions (`consumePlayerHeadStartForRound`), candidate filtering counts (`invalid`, `outsideT`, `tooClose`, `tooFar`, `corridor`, `other`), selected location ratios, and fallback events via `outputDebugString`.
5. **Added minimum gold distance ratio** (`ctg/ctg.server.properties.lua`, `ctg/server/head_start_manager.lua`)
   - Added `headStartMinGoldDistanceRatio = 0.50` so qualifying locations must satisfy `0.50 * totalDist <= distToGold < 0.75 * totalDist` (between 25% and 50% of the way to the Gold Bar), preventing players from spawning right next to the Gold Bar.
6. **Added global Head Start Gold Distance % range and Steal Shield Duration to Admin GUI** (`ctg/client/admin_dgs.lua`, `ctg/server/admin.control.lua`)
   - **Players tab:** Added `HS Gold Dist %:` with **Min** (`50`) and **Max** (`75`) edit boxes and a `Set Global Dist %` button, calling `adminSetHeadStartDistanceRange` (no auth check; updates `consts.headStartMinGoldDistanceRatio` and `consts.headStartMaxGoldDistanceRatio` via `updateProps`). Shrank `playerList` height to `height - 380` and shifted rows up by 40px.
   - **Gold tab:** Added `Steal Shield Duration (s):` (defaults to `5`, from `consts.tillbakaKakatime / 1000`) and a `Set Shield Time` button, calling `adminSetStealShieldSeconds` (no auth check; clamps `[0, 60]`s and updates `consts.tillbakaKakatime` in ms via `updateProps`).
   - Added `updatePropsFieldsUI()` synced via `onClientElementDataChange` on `resourceRoot` (`"props"`), skipping overwrite while an edit box is focused.
