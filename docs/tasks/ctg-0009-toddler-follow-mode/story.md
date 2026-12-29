# [ctg-0009-toddler-follow-mode] Toddler Follow Mode

## Metadata
- **Task ID:** `ctg-0009-toddler-follow-mode`
- **Type:** Feature
- **Status:** Implemented

## Summary
Add an admin-activated "Toddler Mode" for a specific player so their vehicle automatically replays the exact path of a chosen target player's vehicle with a 2-second delay, regardless of what keys the toddler player presses. The motion playback should pause whenever the next/last delayed position is within 5 meters of the followed car, keep vehicle collisions enabled (excluding collisions with the followed car if feasible), and run on the toddler player's client to minimize client-server network traffic.

## User Story / Motivation
As an admin, I want to enable a follow mode ("Toddler Mode") on a specific player and pick another player for them to follow so that the toddler's vehicle automatically trails the target's exact path without requiring the toddler player to drive.

## Requirements
- [ ] **Admin UI Control:** Add controls in the admin UI (`ctg/client/admin_dgs.lua`) allowing an admin to select a specific player, choose a target player to follow, and enable or disable Toddler Mode for that player.
- [ ] **Ignore Player Input:** While Toddler Mode is active, the toddler player's driving/movement keys must not steer, accelerate, or override the followed path.
- [ ] **2-Second Delayed Exact Path:** The toddler's vehicle must follow the exact path (position/rotation transform) of the target player's vehicle, delayed by 2 seconds. Smooth interpolation between recorded transforms is allowed if needed.
- [ ] **5-Meter Proximity Pause:** If the delayed/last recorded position is closer than 5 meters to the followed vehicle's current position, the toddler vehicle must hold its current position instead of advancing closer.
- [ ] **Client-Side Execution (Minimal Network Traffic):** The path recording, delay buffer, interpolation, and vehicle transform updates should run on the toddler player's client only, keeping client-server communication limited to state changes (e.g., enabling/disabling and target assignment) rather than streaming position updates every frame. (Feasibility and MTA:SA streaming limitations to be evaluated during Research.)
- [ ] **Collisions:** Keep vehicle collisions enabled for the toddler vehicle with the world and other vehicles where possible, while optionally disabling collisions specifically with the followed vehicle (`setElementCollidableWith`).
- [ ] **Server Authority / Validation:** Validate admin permissions server-side when toggling Toddler Mode and prevent invalid assignments (e.g., following oneself).
- [ ] **Clean Disable & Restoration:** When Toddler Mode is disabled, normal player control, physics, and collision with the previously followed vehicle must be cleanly restored.

## Acceptance Criteria
- [ ] An admin can activate Toddler Mode for Player A following Player B from the admin UI, and deactivate it at any time.
- [ ] While active, Player A's vehicle follows Player B's vehicle along the same path with a 2-second delay regardless of keys pressed by Player A.
- [ ] When the delayed/last target position is less than 5m from Player B's vehicle, Player A's vehicle stays in place until Player B moves far enough away.
- [ ] Path tracking and replay run on Player A's client without continuous per-frame client-server events (or Research documents any required fallback if the target vehicle streams out).
- [ ] Collisions with the world and other vehicles remain functional; collisions with the followed vehicle do not disrupt following (disabled if feasible).
- [ ] Deactivating Toddler Mode immediately restores normal driving input and vehicle collisions for Player A.
- [ ] Edge cases are handled gracefully without errors or stuck states:
  - Target player disconnects or leaves their vehicle.
  - Toddler player disconnects or respawns/switches vehicles.
  - Resource stops/restarts (cleans up state, handlers, and collision overrides).
  - Admin tries to set a player to follow themselves (rejected or disallowed in UI).

## Suspected Areas / Components
- **Server:** `ctg/server/admin.control.lua`, and a new/existing server-side manager or element-data handler to store and broadcast Toddler Mode state (TBD during research).
- **Client / UI / Shaders:** `ctg/client/admin_dgs.lua`, plus a new client-side toddler follow controller script (TBD during research).
- **Shared / Data / Config:** TBD during research (e.g., element data keys or event names following `ctg/data/*.shared.lua` conventions).
- **Maps / Meta:** `ctg/meta.xml` (register any new scripts).

## Out of Scope
- Self-driving AI / obstacle avoidance pathfinding (the toddler follows the target's recorded transforms directly).
- Modifying core Gold Bar rules, scoring, or hideout mechanics specifically for Toddler Mode.
- Server-side per-frame position streaming of vehicle transforms (unless Research proves a minimal fallback is strictly required for MTA:SA element streaming).

## Notes & References
- **Research question from user:** Confirm whether this can be solved entirely on the toddler player's client side to minimize client-server communication, and evaluate how MTA:SA handles vehicle transform updates (`setElementPosition` / `setElementRotation` / `setElementVelocity`), interpolation, and vehicle-to-vehicle collisions (`setElementCollidableWith`) in that setup.
- Existing project context: `description.md` (strict vehicle confinement — players are always inside vehicles).
- Existing admin UI/control: `ctg/client/admin_dgs.lua`, `ctg/server/admin.control.lua`.

## Implementation Plan

### Overview
Implement Toddler Follow Mode using the same `elementData`-backed per-player manager architecture as `invulnerable_manager.lua` and `head_start_manager.lua`:
- **Shared data/constants (`ctg/data/toddler_follow.shared.lua`)**: Defines the `elementData` key (`toddlerFollowTarget`), delay (`2000 ms`), proximity pause threshold (`5.0 m`), sample interval (`50 ms`), and pair collision helper used by both `toddler_follow.client.lua` and `ghost.client.lua`.
- **Server manager (`ctg/server/toddler_follow_manager.lua`) + admin event (`ctg/server/admin.control.lua`)**: Authoritatively validates admin permission (`isAuthorizedAdmin(client)`), rejects invalid/self-follow targets, syncs `toddlerFollowTarget` via `elementData`, and handles join/quit/target-disconnect/resource-stop cleanup.
- **Client controller (`ctg/client/toddler_follow.client.lua`) + Ghost guard (`ctg/client/ghost.client.lua`)**: Runs path sampling, 2-second delayed interpolation, 5-meter proximity pause, control locking (`toggleAllControls`), and transform replay purely on the toddler's client (relying on MTA:SA's native occupied-vehicle driver sync — zero per-frame custom server traffic). Applies `setElementCollidableWith(..., false)` on every client observing the active pair via `elementData` so neither the toddler nor the followed player disrupts the other.
- **Admin UI (`ctg/client/admin_dgs.lua`)**: Adds a `Follow` column to the `Players` grid list and dedicated target combo + Enable/Disable controls in the `Players` tab.

**MTA:SA Streaming Note:** Because no continuous server-to-client transform stream exists, target sampling uses `getPedOccupiedVehicle(target)` on the toddler's client while `isElementStreamedIn(targetVeh)` is true. If the target vehicle streams out temporarily, playback holds cleanly at the last valid recorded transform without errors until it streams back in.

### Phase 1: Shared Configuration, Data & Helpers
#### Changes:
- **File:** `ctg/data/toddler_follow.shared.lua` (new)
- **What:**
  - Define constants:
    - `PLAYER_TODDLER_TARGET_DATA_KEY = "toddlerFollowTarget"`
    - `TODDLER_FOLLOW_DELAY_MS = 2000`
    - `TODDLER_FOLLOW_MIN_DISTANCE_M = 5.0`
    - `TODDLER_FOLLOW_SAMPLE_INTERVAL_MS = 50` (20 Hz sampling)
  - Define shared helpers (following `ctg/data/invulnerable.shared.lua` / `head_start.shared.lua` style):
    - `getPlayerToddlerTargetDataKey()`
    - `getPlayerToddlerTarget(player)` — returns the target player element if valid and `~= player`, otherwise `false`.
    - `isPlayerToddlerFollowing(player)` — returns `true` when `getPlayerToddlerTarget(player)` is a valid player element.
    - `isToddlerFollowCollisionPair(playerA, playerB)` — returns `true` if `playerA` follows `playerB` OR `playerB` follows `playerA` (used to protect collision overrides in `ghost.client.lua`).

### Phase 2: Server-Side Logic & Admin Validation
#### Changes:
- **File:** `ctg/server/toddler_follow_manager.lua` (new)
- **What:**
  - Maintain server table `toddlerTargets = {}` mapping `[toddlerPlayer] = targetPlayer`.
  - Implement `setPlayerToddlerTarget(toddlerPlayer, targetPlayer)`:
    - Validate `isElement(toddlerPlayer) and getElementType(toddlerPlayer) == "player"`.
    - If `targetPlayer` is `nil` or `false`: clear `toddlerTargets[toddlerPlayer]` and call `setElementData(toddlerPlayer, PLAYER_TODDLER_TARGET_DATA_KEY, false)`. Return `true, false`.
    - Validate `isElement(targetPlayer) and getElementType(targetPlayer) == "player"` and `targetPlayer ~= toddlerPlayer`. Return `false, "invalid_target"` or `false, "self_follow"` if invalid.
    - Store `toddlerTargets[toddlerPlayer] = targetPlayer` and call `setElementData(toddlerPlayer, PLAYER_TODDLER_TARGET_DATA_KEY, targetPlayer)`. Return `true, targetPlayer`.
  - Lifecycle handlers:
    - `onPlayerJoin`: initialize `setElementData(source, PLAYER_TODDLER_TARGET_DATA_KEY, false)`.
    - `onPlayerQuit`:
      - Clear `toddlerTargets[source]` if the quitting player was a toddler.
      - Iterate `toddlerTargets`; for any toddler whose target is `source`, call `setPlayerToddlerTarget(toddler, false)` and notify them in chat (`"[CTG] Toddler mode disabled because your followed player left."`).
    - `onResourceStop` (`resourceRoot`): clear `toddlerTargets` and reset `PLAYER_TODDLER_TARGET_DATA_KEY` to `false` for all online players.

- **File:** `ctg/server/admin.control.lua`
- **What:**
  - Register `addEvent("adminSetPlayerToddlerFollow", true)` alongside existing admin events (`L2-L11`).
  - Add `addEventHandler("adminSetPlayerToddlerFollow", resourceRoot, function(toddlerPlayer, targetPlayer) ... end)`:
    - Enforce `if not isAuthorizedAdmin(client) then ... return end` (matching `adminSetGoldStealMode`).
    - Delegate validation & state change to `setPlayerToddlerTarget(toddlerPlayer, targetPlayer)`.
    - Send feedback via `outputChatBox` to `client` on rejection (invalid player / cannot follow self) and broadcast status change message to `root` on enable/disable.

### Phase 3: Client-Side Follow Controller, Collision Guard & Admin UI
#### Changes:
- **File:** `ctg/client/toddler_follow.client.lua` (new)
- **What:**
  - Track local playback state:
    - `activeTarget = nil`
    - `pathBuffer = {}` (FIFO list of `{tick, x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz}`)
    - `lastSampleTick = 0`
    - `isPreRenderBound = false`
    - `previousTargetPairs = {}` (or per-toddler table `[toddler] = prevTarget` to restore `setElementCollidableWith` across all clients)
  - Collision helper:
    - `setPairCollision(playerA, playerB, collidable)`: safely gets occupied vehicles for both players and calls `setElementCollidableWith(vehA, vehB, collidable)`. When restoring (`collidable == true`), skip if either player is currently a ghost (`isPlayerGhost` check if available) or still forms a `isToddlerFollowCollisionPair`.
  - Shortest-angle interpolation helper:
    - `lerpAngle(a, b, t)`: computes `delta = ((b - a + 180) % 360) - 180` and returns `(a + delta * t) % 360`.
  - Sampling & delayed playback (`onClientPreRender`, bound **only** while `localPlayer` has an active target):
    - Get `localVeh = getPedOccupiedVehicle(localPlayer)` and `targetVeh = getPedOccupiedVehicle(activeTarget)`.
    - If `not isElement(localVeh)` or `not isElement(targetVeh)`: safely skip this frame (handles respawn 50ms warp window without errors).
    - Re-ensure `setElementCollidableWith(localVeh, targetVeh, false)` whenever either vehicle element reference changes (e.g., after respawn).
    - If `isElementStreamedIn(targetVeh)` and `now - lastSampleTick >= TODDLER_FOLLOW_SAMPLE_INTERVAL_MS`:
      - Append current `{tick = now, x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz}` to `pathBuffer` and update `lastSampleTick = now`.
    - Compute `playbackTick = now - TODDLER_FOLLOW_DELAY_MS`.
    - Find bracketing samples `(s1, s2)` around `playbackTick` (or wait/hold if buffer hasn't reached `2000 ms` delay yet; clamp to last sample if target streamed out).
    - Prune samples older than the current bracket `s1` to keep memory bounded.
    - Compute target delayed transform `(x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz)` via linear interpolation (and `lerpAngle` for rotation).
    - **5-Meter Proximity Pause:**
      - Read target vehicle's current position `(tx, ty, tz)`.
      - Compute `dist = getDistanceBetweenPoints3D(x, y, z, tx, ty, tz)`.
      - If `dist < TODDLER_FOLLOW_MIN_DISTANCE_M`: hold `localVeh` in place (`setElementVelocity(localVeh, 0, 0, 0)` and `setElementAngularVelocity(localVeh, 0, 0, 0)`) and do **not** advance `localVeh` closer to the target.
    - Otherwise, apply transform to `localVeh`:
      - `setElementPosition(localVeh, x, y, z, false)`
      - `setElementRotation(localVeh, rx, ry, rz)`
      - `setElementVelocity(localVeh, vx, vy, vz)`
      - `setElementAngularVelocity(localVeh, avx, avy, avz)`
  - Control lock & state transitions (`onClientElementDataChange` on `root` for `PLAYER_TODDLER_TARGET_DATA_KEY`):
    - **Any player (all clients):** restore collision with previous target (if any and not ghosted), apply `setPairCollision(source, newTarget, false)` when enabled.
    - **When `source == localPlayer`:**
      - On enable/target change: reset `pathBuffer` and `lastSampleTick`, call `toggleAllControls(false, true, false)` to ignore driving keys while keeping chat/UI/menu usable, and bind `onClientPreRender` if not already bound.
      - On disable: unbind `onClientPreRender`, clear `pathBuffer`, call `toggleAllControls(true, true, true)`, and restore collision with the previous target (if not ghosted).
  - Late-join / resource-start sync: on `onClientResourceStart` (`resourceRoot`), scan `getElementsByType("player")` and apply `setPairCollision` for any player with an active `toddlerFollowTarget` (and activate playback if `localPlayer` already has one).
  - Vehicle enter (`onClientVehicleEnter` on `root`): re-apply `setPairCollision` when a toddler or target enters/respawns into a new vehicle element.
  - Cleanup (`onClientResourceStop` on `resourceRoot`): if `activeTarget` was set, unbind `onClientPreRender` and call `toggleAllControls(true, true, true)`; restore collisions for all tracked pairs.

- **File:** `ctg/client/ghost.client.lua`
- **What:**
  - Guard `setElementCollidableWith(vehicle, otherVehicle, true)` in both `unmakeMeGhostForMyself` (`L77-L81`) and `unmakeOtherPlayerGhostForMe` (`L92-L95`) with `and not isToddlerFollowCollisionPair(player, otherPlayer)` (and `localPlayer` vs `player` respectively) so expiring post-spawn ghosting does not accidentally re-enable collisions between a toddler and their followed target.

- **File:** `ctg/client/admin_dgs.lua`
- **What:**
  - Track `local toddlerTargetCombo = nil`.
  - In `playerList` (`L238-L242`), add a `Follow` column (adjust column widths: `Player` `0.34`, `Power` `0.13`, `Invuln` `0.13`, `HS` `0.14`, `Follow` `0.26`).
  - Tighten `playerList` height by ~40px (e.g., `height - 420`) and adjust existing control row Y offsets cleanly (or add the Toddler row at the bottom of the `Players` tab without overlapping `HS Gold Dist %`).
  - Add controls in the `Players` tab:
    - Label: `"Toddler Follow:"`
    - Combo box: `toddlerTargetCombo` populated with all player names in `updatePlayerList()`.
    - Button: `"Follow"` — gets selected player in `playerList` and selected target in `toddlerTargetCombo`; warns in chat if missing or if `selected == target`; triggers `triggerServerEvent("adminSetPlayerToddlerFollow", resourceRoot, toddlerPlayer, targetPlayer)`.
    - Button: `"Stop"` — gets selected player in `playerList`; triggers `triggerServerEvent("adminSetPlayerToddlerFollow", resourceRoot, toddlerPlayer, false)`.
  - In `updatePlayerList()`: populate the `Follow` column with the target player's name (green) or `"No"` (red), and repopulate `toddlerTargetCombo`.
  - In `onClientElementDataChange` (`L158-L162`): include `dataName == getPlayerToddlerTargetDataKey()` so the grid list updates live when Toddler Mode changes.
  - In `closeAdminWindow()`: reset `toddlerTargetCombo = nil`.

### Phase 4: Resource Manifest (`ctg/meta.xml`)
#### Changes:
- **File:** `ctg/meta.xml`
- **What:**
  - Register `data/toddler_follow.shared.lua` for both server and client alongside `data/invulnerable.shared.lua` and `data/head_start.shared.lua` (`L36-L39`):
    ```xml
    <script src="data/toddler_follow.shared.lua" />
    <script src="data/toddler_follow.shared.lua" type="client" />
    ```
  - Register `server/toddler_follow_manager.lua` right after `server/head_start_manager.lua` (`L121`), before `server/admin.control.lua`? (Note: in MTA:SA Lua, event handlers fire at runtime so any load order works after `data/toddler_follow.shared.lua`, and placing it near `invulnerable_manager.lua` / `head_start_manager.lua` matches the repo convention.)
  - Register `client/toddler_follow.client.lua` alongside `client/ghost.client.lua` (`L133`) and before `client/admin_dgs.lua` or right after it.

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on all modified/created `.lua` files (`luac -p` or `luajit -bl` if available, plus manual review of globals/locals).
- [ ] All new scripts (`data/toddler_follow.shared.lua`, `server/toddler_follow_manager.lua`, `client/toddler_follow.client.lua`) are listed in `ctg/meta.xml` in valid load order.
- [ ] Event contract matches: `adminSetPlayerToddlerFollow` registered with `addEvent(..., true)` and handled on `resourceRoot` in `server/admin.control.lua`, triggered from `client/admin_dgs.lua`.
- [ ] Element data key matches everywhere via `getPlayerToddlerTargetDataKey()`.

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] Non-admin attempting to trigger `adminSetPlayerToddlerFollow` is rejected server-side.
- [ ] Admin opens `F6` -> `Players` tab, selects Player A, chooses Player B in Toddler Follow combo, clicks `Follow`; `Follow` column updates to Player B.
- [ ] Admin attempting to set Player A to follow Player A is rejected (both UI warning and server validation).
- [ ] While active, Player A's driving/movement keys (W/A/S/D/Space/etc.) have no effect, and Player A's vehicle replays Player B's exact path with a ~2-second delay.
- [ ] When Player B stops and the delayed position is within 5 meters of Player B, Player A's vehicle holds its position and resumes once Player B drives away.
- [ ] Toddler vehicle retains world/other-vehicle collisions, while collisions with Player B's vehicle remain disabled (including after a respawn / 2s ghost expiry).
- [ ] Clicking `Stop` restores Player A's normal controls and collision with Player B immediately.
- [ ] Edge cases verified: Player B quits while followed (auto-disables Player A), Player A quits while following, Player A or B respawns via `Fix & Respawn`, and `restart ctg` leaves no stuck controls, handlers, or collision overrides.

## Implementation Summary

### Files Created
- `ctg/data/toddler_follow.shared.lua` — Shared constants (`PLAYER_TODDLER_TARGET_DATA_KEY = "toddlerFollowTarget"`, `TODDLER_FOLLOW_DELAY_MS = 2000`, `TODDLER_FOLLOW_MIN_DISTANCE_M = 5.0`, `TODDLER_FOLLOW_SAMPLE_INTERVAL_MS = 50`) and helper functions (`getPlayerToddlerTargetDataKey`, `getPlayerToddlerTarget`, `isPlayerToddlerFollowing`, `isToddlerFollowCollisionPair`).
- `ctg/server/toddler_follow_manager.lua` — Server-authoritative per-player follow manager (`setPlayerToddlerTarget`) with validation (invalid player, invalid target, self-follow rejection), `elementData` syncing, and cleanup on `onPlayerJoin`, `onPlayerQuit` (clears quitting toddler and auto-disables any toddlers following the quitting player with a chat notice), and `onResourceStop`.
- `ctg/client/toddler_follow.client.lua` — Client-side path sampler, 2-second delay buffer with shortest-angle interpolation (`lerpAngle`), 5-meter proximity hold (`holdVehicleInPlace`), control lock (`toggleAllControls(false, true, false)` / `toggleAllControls(true, true, true)`), `onClientPreRender` lifecycle binding (only active while `localPlayer` is following), per-pair collision disabling (`setElementCollidableWith`), respawn handling (`onClientVehicleEnter` + vehicle reference tracking), late-join sync (`onClientResourceStart`), quit handling (`onClientPlayerQuit`), and cleanup (`onClientResourceStop`).

### Files Modified
- `ctg/server/admin.control.lua` — Registered `adminSetPlayerToddlerFollow` event and handler with `isAuthorizedAdmin(client)` permission check, delegating to `setPlayerToddlerTarget`, with chat feedback on rejection and enable/disable broadcast.
- `ctg/client/ghost.client.lua` — Guarded `setElementCollidableWith(..., true)` in `unmakeMeGhostForMyself` and `unmakeOtherPlayerGhostForMe` with `not isToddlerFollowCollisionPair(...)` so post-spawn ghost expiry does not re-enable collisions for an active toddler/target pair.
- `ctg/client/admin_dgs.lua` — Added `Follow` column to the `Players` grid list (tightened grid height by 40px and shifted control rows up by 40px), added `Toddler Follow:` target combo box + `Follow` / `Stop` buttons with client-side self-follow/missing-selection warnings, refreshed `Follow` column on `getPlayerToddlerTargetDataKey()` changes, and reset `toddlerTargetCombo = nil` in `closeAdminWindow()`.
- `ctg/meta.xml` — Registered `data/toddler_follow.shared.lua` (server & client), `server/toddler_follow_manager.lua`, and `client/toddler_follow.client.lua` in valid load order.

### Key Architectural & Behavioral Notes
- **Zero Per-Frame Custom Network Traffic:** Path sampling, delay buffering, interpolation, and transform replay run strictly on the toddler player's client. MTA:SA's native occupied-vehicle driver sync replicates the toddler's vehicle position/rotation to the server and other clients automatically.
- **MTA:SA Streaming Fallback:** Target sampling only appends new samples when `isElementStreamedIn(targetVeh)` is true. If the target vehicle streams out temporarily, playback holds cleanly at the last valid recorded sample without errors until it streams back in.
- **Bidirectional Collision Safety:** `onClientElementDataChange` applies `setElementCollidableWith(..., false)` on every client observing the active pair, and `ghost.client.lua` respects `isToddlerFollowCollisionPair` when restoring collisions after respawn ghosting.
- **Control Lock Safety:** `toggleAllControls(false, true, false)` disables driving keys while keeping chat/UI/menu accessible; `onClientResourceStop`, `onPlayerQuit`, and disabling Toddler Mode all restore controls via `toggleAllControls(true, true, true)`.

### Verification Performed
- **Static & Cross-File Review:** Confirmed `adminSetPlayerToddlerFollow` event registration (`addEvent(..., true)` / `addEventHandler` on `resourceRoot` / `triggerServerEvent` from `admin_dgs.lua`), consistent `elementData` key access via `getPlayerToddlerTargetDataKey()`, and `ctg/meta.xml` XML validity and script load order.
- **Environment Notes:** `luac`/`luajit`/`lua` binaries are not installed in this environment, and `c:\games\mtasa\server\MTA Server.exe` is outside the sandbox (`PermissionDenied`), so automated Lua compilation and `MTA Server.exe` smoke startup were not run here. Please run the manual in-game verification below.

### Manual MTA:SA Test Checklist
1. Start/restart the resource (`restart ctg`) with `/debugscript 3` enabled and verify zero server/client errors or warnings.
2. As a non-admin, attempt to trigger `adminSetPlayerToddlerFollow` and verify server-side rejection.
3. As an admin, open `F6` -> `Players` tab, select Player A, select Player B in `Toddler Follow`, and click `Follow`; confirm the `Follow` column updates to Player B (green).
4. Attempt to make Player A follow Player A; verify both the client UI warning and server rejection.
5. While active, verify Player A's driving/movement keys do not affect steering/throttle and Player A's vehicle replays Player B's path with a ~2-second delay.
6. Have Player B stop and confirm Player A holds position when the delayed position is within 5m of Player B, then resumes when Player B drives away.
7. Confirm Player A still collides with the world/other vehicles while passing cleanly through Player B's vehicle (including after `Fix & Respawn` / 2s ghost expiry).
8. Click `Stop` and verify Player A immediately regains normal controls and collision with Player B.
9. Test edge cases: Player B disconnects while followed (auto-disables Player A), Player A disconnects while following, and `restart ctg` leaves no stuck controls, handlers, or collision overrides.
