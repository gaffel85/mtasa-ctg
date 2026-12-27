# [ctg-0002] Admin Per-Player Invulnerable Mode with Upside-Down Respawn

## Metadata
- **Task ID:** `ctg-0002`
- **Type:** Feature
- **Status:** Implemented

## Summary
Add a toggle in the admin dialog to enable or disable invulnerable mode for an individual player so that the player and their vehicle take no damage. Because an invulnerable vehicle will not explode when flipped, add a safeguard that respawns the player/vehicle using the normal death respawn flow if the vehicle remains upside down for more than 5 seconds.

## User Story / Motivation
As an admin, I want to toggle invulnerable mode for a specific player from the admin dialog so that they can play or test without taking damage, while automatically respawning if their car gets stuck upside down for more than 5 seconds.

## Requirements
- [ ] Add a control in the admin dialog to toggle invulnerable mode on or off for a selected/single player.
- [ ] Reflect the current invulnerable state for that player in the admin dialog UI (so admins can tell whether it is currently enabled).
- [ ] Enforce the toggle server-side with proper admin authorization checks.
- [ ] While invulnerable mode is enabled for a player, the player and their current vehicle take no damage (including collision, gunfire, explosion, and fire/flip damage).
- [ ] Re-apply/preserve invulnerable protection if the player's vehicle changes or respawns while the mode remains toggled on.
- [ ] While invulnerable mode is enabled, monitor whether the player's vehicle stays upside down; if it remains upside down continuously for more than 5 seconds, trigger a respawn following the same flow as when a normal player dies (including any normal gold-drop/respawn behavior).
- [ ] Reset the upside-down timer if the vehicle returns upright before 5 seconds elapse.
- [ ] Disabling invulnerable mode restores normal damage behavior and stops the upside-down respawn timer/monitoring for that player.

## Acceptance Criteria
- [ ] An admin can open the admin dialog, select a player, and toggle invulnerable mode on and off.
- [ ] A player with invulnerable mode enabled takes no damage to themselves or their vehicle from collisions, weapons, explosions, or flipping upside down.
- [ ] If an invulnerable player's vehicle stays upside down continuously for more than 5 seconds, the player respawns as if they died normally.
- [ ] If an invulnerable player's vehicle flips upside down for less than 5 seconds and recovers upright, no respawn is triggered and the timer resets.
- [ ] Toggling invulnerable mode off immediately restores normal damage handling.
- [ ] Player disconnect, vehicle destruction/change, or resource restart cleanly clears any invulnerability state and associated timers without leaving orphaned handlers or errors.
- [ ] Non-admin players cannot invoke the server event/action to toggle invulnerability.

## Suspected Areas / Components
- **Server:** `ctg/server/admin.control.lua`, `ctg/server/respawn_manager.lua`, `ctg/ctg.server.vehicles.lua`, `ctg/ctg.server.main.lua`
- **Client / UI / Shaders:** `ctg/client/admin_dgs.lua`
- **Shared / Data / Config:** TBD during research
- **Maps / Meta:** `ctg/meta.xml` (only if new files are added)

## Out of Scope
- Global (all-players) invulnerability toggle in the admin dialog.
- Permanent/persisted invulnerability across server restarts or reconnects.
- Changes to the existing normal player death/respawn mechanics beyond reusing them for the upside-down safeguard.
- New HUD indicators or visual shaders for invulnerability (unless deemed strictly necessary during planning).

## Notes & References
- User feature description: "In the admin dialog it should be possible to toggle invulnerable  mode for one player so it won't take any damage. If the car stays upside down for more than 5 seconds it should respawn as when a normal player dies."
- Project context: [description.md](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/description.md) — strict vehicle confinement means players remain inside vehicles and normally die when a flipped vehicle catches fire and explodes.

## Implementation Plan

### Overview
Add server-authoritative per-player invulnerability backed by a dedicated player `elementData` key (`"isInvulnerable"`) via a shared helper module (`ctg/data/invulnerable.shared.lua`), avoiding any collision with the existing vehicle `"invulnerable"` key cleared by `ctg/server/victory.manager.lua`. Manage state, `setVehicleDamageProof` enforcement, and upside-down monitoring in a new `ctg/server/invulnerable_manager.lua` module that reuses the normal death/respawn flow (`killPed` -> `onPlayerWasted` / `onClientPlayerWasted`) when a vehicle stays upside down past the configured 5-second threshold. Gate the admin toggle RPC behind `isAuthorizedAdmin(client)` in `ctg/server/admin.control.lua`, guard existing damage-proof reset sites (`respawn_manager.lua`, `super_catchup_manager.lua`, `ctg.client.collision.lua`), and expose a live-synced `"Invuln"` column and toggle button in `ctg/client/admin_dgs.lua`.

### Phase 1: Shared Configuration, Data Helpers & Event Contract
#### Changes:
- **File:** `ctg/ctg.server.properties.lua`
- **What:** Add tunable constants under `props.consts`:
  - `invulnerableUpsideDownRespawnMs = 5000`
  - `invulnerableCheckIntervalMs = 250`
- **File:** `ctg/data/invulnerable.shared.lua` (new)
- **What:** Follow the `ctg/data/stealmode.shared.lua` pattern and expose shared helpers:
  - `getPlayerInvulnerableDataKey()` returning `"isInvulnerable"`.
  - `isPlayerInvulnerable(player)` returning `isElement(player) and getElementData(player, "isInvulnerable") == true`.
  - `isVehicleUpsideDown(vehicle)` checking `isElement(vehicle)` and `(rx > 90 and rx < 270) or (ry > 90 and ry < 270)` from `getElementRotation(vehicle)`.
- **Event contract:**
  - `adminTogglePlayerInvulnerable` (client -> server, `resourceRoot`, args: `targetPlayer`, `enabled`) — handled in `ctg/server/admin.control.lua` with `isAuthorizedAdmin(client)`.

### Phase 2: Server-Side Invulnerability Manager & Integration
#### Changes:
- **File:** `ctg/server/invulnerable_manager.lua` (new)
- **What:** Maintain authoritative server state and lifecycle:
  - Local tables: `invulnerablePlayers = {}` and `upsideDownSince = {}` plus a single `monitorTimer` handle.
  - `setPlayerInvulnerable(player, enabled)`:
    - Updates `invulnerablePlayers[player]` and `setElementData(player, getPlayerInvulnerableDataKey(), enabled and true or false)`.
    - When enabling: resets `upsideDownSince[player] = nil`, calls `setVehicleDamageProof(vehicle, true)` and heals the player's current vehicle (`setElementHealth(vehicle, 1000)` if `< 1000`) and ped (`setElementHealth(player, 100)`) so a previously burning/damaged vehicle does not immediately explode; starts `monitorTimer` if not already running.
    - When disabling: clears `invulnerablePlayers[player]` and `upsideDownSince[player]`, restores `setVehicleDamageProof(vehicle, false)` on the player's current vehicle (if any and not currently rewinding), and stops `monitorTimer` when `next(invulnerablePlayers) == nil`.
  - `applyInvulnerabilityToVehicle(player, vehicle)`: helper called on `onPlayerVehicleEnter` (when `seat == 0`) to ensure `setVehicleDamageProof(vehicle, true)` is re-applied whenever an invulnerable player enters or receives a new vehicle.
  - `checkInvulnerablePlayers()` (runs every `getConst().invulnerableCheckIntervalMs`, default `250` ms while at least one player is invulnerable):
    - Cleans up entries for invalid player elements.
    - Resets `upsideDownSince[player] = nil` if `isPedDead(player)` or `getElementData(player, "isRewinding") == true` or player has no occupied vehicle.
    - Ensures `setVehicleDamageProof(vehicle, true)` remains applied on the occupied vehicle.
    - If `isVehicleUpsideDown(vehicle)` is true: sets `upsideDownSince[player] = now` (via `getTickCount()`) on first detection; if `now - upsideDownSince[player] >= (getConst().invulnerableUpsideDownRespawnMs or 5000)`, resets `upsideDownSince[player] = nil` and calls `killPed(player, player)` to trigger the exact normal death/respawn flow (gold drop via `playerDied`, rewind/repair via `onClientPlayerWasted`).
    - If upright: resets `upsideDownSince[player] = nil`.
  - Lifecycle handlers:
    - `onPlayerJoin`: initialize `"isInvulnerable"` to `false`.
    - `onPlayerQuit`: clear `invulnerablePlayers[source]`, `upsideDownSince[source]`, and stop `monitorTimer` if empty.
    - `onResourceStop` (on `resourceRoot`): kill `monitorTimer` if valid, restore `setVehicleDamageProof(vehicle, false)` for affected vehicles, clear `isInvulnerable` elementData, and wipe tables.
- **File:** `ctg/server/admin.control.lua`
- **What:**
  - Register `addEvent("adminTogglePlayerInvulnerable", true)` and handler on `resourceRoot`.
  - Enforce `isAuthorizedAdmin(client)` (reject unauthorized callers with an error chat message, matching `adminSetGoldStealMode`).
  - Validate `isElement(targetPlayer)` and `getElementType(targetPlayer) == "player"`, coerce `enabled = (enabled == true)`, call `setPlayerInvulnerable(targetPlayer, enabled)`, and announce the change in chat.
- **File:** `ctg/server/respawn_manager.lua`
- **What:** In `onRespawnOnDamageRelease`, change unconditional `setVehicleDamageProof(vehicle, false)` to `if not isPlayerInvulnerable(client) then setVehicleDamageProof(vehicle, false) end`.
- **File:** `ctg/server/super_catchup_manager.lua`
- **What:** In `onSuperCatchupRelease`, change unconditional `setVehicleDamageProof(vehicle, false)` to `if not isPlayerInvulnerable(client) then setVehicleDamageProof(vehicle, false) end`.

### Phase 3: Client-Side Damage Guards & Admin Dialog UI
#### Changes:
- **File:** `ctg/ctg.client.collision.lua`
- **What:**
  - In `syncVehicleHealthToPed()`: if `isPlayerInvulnerable(localPlayer)`, keep ped health at `100` (`setElementHealth(localPlayer, 100)`) and return early.
  - In `onClientVehicleDamage`: when `getVehicleOccupant(source) == localPlayer` and `isPlayerInvulnerable(localPlayer)`, call `cancelEvent()` and return.
  - Add an `onClientPlayerDamage` handler on `localPlayer` that calls `cancelEvent()` when `isPlayerInvulnerable(localPlayer)`.
  - In `paralyzeAndRepairCar()` fallback repair timer, only call `setVehicleDamageProof(vehicle, false)` if `not isPlayerInvulnerable(localPlayer)`.
- **File:** `ctg/client/admin_dgs.lua`
- **What:**
  - Update `playerList` columns to `"Player"` (`0.5`), `"Power"` (`0.2`), `"Invuln"` (`0.2`).
  - In `updatePlayerList()`, populate column 3 with `isPlayerInvulnerable(player) and "Yes" or "No"` colored green (`tocolor(0, 255, 0)`) / red (`tocolor(255, 0, 0)`).
  - Add a `"Toggle Invulnerable"` button in the Players tab (place `"Fix & Respawn Player"` and `"Toggle Invulnerable"` side-by-side at `y = height - 240`, matching the width split pattern used for the top row buttons) that sends `triggerServerEvent("adminTogglePlayerInvulnerable", resourceRoot, targetPlayer, not isPlayerInvulnerable(targetPlayer))`.
  - Add an `onClientElementDataChange` handler on `root` that calls `updatePlayerList()` when `isElement(adminWindow)` and `dataName == getPlayerInvulnerableDataKey()` (or `dataName == "hasSuperCatchup"`), keeping the UI in sync even when multiple admins toggle state.

### Phase 4: Resource Manifest (`meta.xml`)
#### Changes:
- **File:** `ctg/meta.xml`
- **What:**
  - Register `<script src="data/invulnerable.shared.lua" type="shared" />` alongside the other `data/*.shared.lua` entries (before dependent server/client scripts).
  - Register `<script src="server/invulnerable_manager.lua" type="server" />` alongside `server/super_catchup_manager.lua` and `server/respawn_manager.lua` (before `server/admin.control.lua` or before any handler invocation; since `setPlayerInvulnerable` is called at runtime, placing it next to `super_catchup_manager.lua` keeps related managers grouped cleanly).

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on all modified/created `.lua` files (`luac -p` or `luajit -bl` if available, plus manual review of globals/locals).
- [ ] `data/invulnerable.shared.lua` and `server/invulnerable_manager.lua` are listed in `ctg/meta.xml` in valid load order.
- [ ] `adminTogglePlayerInvulnerable` matches across `triggerServerEvent` (`ctg/client/admin_dgs.lua`), `addEvent(..., true)`, and `addEventHandler` (`ctg/server/admin.control.lua`).

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] Opening `F6` Admin Panel shows the new `"Invuln"` column (`Yes`/`No`) and `"Toggle Invulnerable"` button on the Players tab.
- [ ] Toggling invulnerable mode ON for a selected player updates the UI immediately to `"Yes"` and prevents damage from collisions, weapons, explosions, and flipping upside down.
- [ ] Flipping an invulnerable player's vehicle upside down for less than 5 seconds and recovering upright does **not** trigger a respawn and resets the timer.
- [ ] Leaving an invulnerable player's vehicle upside down continuously for more than 5 seconds triggers the normal death/respawn flow (including dropping the gold if carrying it) and preserves invulnerability after respawning.
- [ ] Changing vehicle model or respawning while invulnerable keeps the new/updated vehicle damage-proof.
- [ ] Completing a Super Catch-Up teleport or rewind respawn while invulnerable does not strip damage-proof protection.
- [ ] Toggling invulnerable mode OFF immediately updates the UI to `"No"`, restores normal damage handling, and stops the upside-down respawn timer.
- [ ] A non-admin player cannot trigger `adminTogglePlayerInvulnerable` to enable or disable invulnerability.
- [ ] Player quit, vehicle destruction/change, and `restart ctg` leave no orphaned timers, handlers, or errors.

## Implementation Summary

### Files Created
- [invulnerable.shared.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/data/invulnerable.shared.lua) — Shared helper module exposing `getPlayerInvulnerableDataKey()` (`"isInvulnerable"`), `isPlayerInvulnerable(player)`, and `isVehicleUpsideDown(vehicle)`.
- [invulnerable_manager.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/server/invulnerable_manager.lua) — Server-authoritative manager handling `setPlayerInvulnerable`, `applyInvulnerabilityToVehicle`, the repeating upside-down monitor timer (`killPed(player, player)` after threshold elapsed), and lifecycle cleanup on `onPlayerVehicleEnter`, `onPlayerJoin`, `onPlayerQuit`, and `onResourceStop`.

### Files Modified
- [ctg.server.properties.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/ctg.server.properties.lua) — Added `invulnerableUpsideDownRespawnMs = 5000` and `invulnerableCheckIntervalMs = 250` under `props.consts`.
- [admin.control.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/server/admin.control.lua) — Registered and handled `adminTogglePlayerInvulnerable` on `resourceRoot`, gated behind `isAuthorizedAdmin(client)` with target player validation and chat broadcast.
- [respawn_manager.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/server/respawn_manager.lua) — Guarded `setVehicleDamageProof(vehicle, false)` in `onRespawnOnDamageRelease` with `if not isPlayerInvulnerable(client)`.
- [super_catchup_manager.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/server/super_catchup_manager.lua) — Guarded `setVehicleDamageProof(vehicle, false)` in `onSuperCatchupRelease` with `if not isPlayerInvulnerable(client)`.
- [ctg.client.collision.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/ctg.client.collision.lua) — Short-circuited `syncVehicleHealthToPed()` to keep ped health at `100`, cancelled `onClientVehicleDamage` for the local player's vehicle when invulnerable, added `onClientPlayerDamage` cancellation on `localPlayer`, and guarded the fallback repair timer's `setVehicleDamageProof(vehicle, false)`.
- [admin_dgs.lua](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/client/admin_dgs.lua) — Added `"Invuln"` gridlist column (`"Yes"`/`"No"` colored green/red), placed `"Toggle Invulnerable"` beside `"Fix & Respawn Player"` at `y = height - 240`, and added an `onClientElementDataChange` listener on `root` for `getPlayerInvulnerableDataKey()` and `"hasSuperCatchup"`.
- [meta.xml](file:///c:/games/mtasa/server/mods/deathmatch/resources/[gamemodes]/[ctg]/ctg/meta.xml) — Registered `data/invulnerable.shared.lua` (both server and `type="client"` entries matching project convention) and `server/invulnerable_manager.lua`.

### Key Architectural & Behavioral Notes
- Uses dedicated player `elementData` key `"isInvulnerable"` to avoid colliding with the vehicle `"invulnerable"` key cleared globally by `ctg/server/victory.manager.lua`.
- Follows the repository's `meta.xml` convention of registering shared Lua files with separate server (default) and `type="client"` `<script>` tags rather than `type="shared"`.
- Monitor timer only runs while at least one player is invulnerable and stops automatically when the last player is disabled, quits, or the resource stops.
- Upside-down timeout invokes `killPed(player, player)`, reusing the existing `onPlayerWasted` / `onClientPlayerWasted` death, gold-drop, and rewind/respawn pipeline.

### Verification Performed
- **Cross-file consistency check:** Passed — verified all references to `adminTogglePlayerInvulnerable`, `isPlayerInvulnerable`, `getPlayerInvulnerableDataKey`, `isVehicleUpsideDown`, `setPlayerInvulnerable`, `invulnerableUpsideDownRespawnMs`, `invulnerableCheckIntervalMs`, and both new filenames in `ctg/meta.xml`.
- **Lua syntax CLI check:** Skipped — `luac`, `luajit`, and `lua` are not installed in this environment. Files were manually checked for balanced blocks and valid MTA:SA API usage.
- **MTA Server startup smoke check:** Skipped — `c:\games\mtasa\server\MTA Server.exe` is outside the sandbox and the unsandboxed permission prompt timed out waiting for response.

### Manual MTA:SA Test Checklist
- [ ] Run `restart ctg` and `/debugscript 3` — confirm zero errors or warnings on server and client.
- [ ] Open the `F6` Admin Panel → Players tab and confirm the `"Invuln"` column (`Yes`/`No`) and `"Toggle Invulnerable"` button appear cleanly.
- [ ] Toggle invulnerable mode ON for a selected player → confirm UI updates to `"Yes"` (green) and the player/vehicle take no damage from collisions, gunfire, explosions, or flipping.
- [ ] Flip an invulnerable player's vehicle upside down for < 5 s and recover upright → confirm no respawn triggers and timer resets.
- [ ] Leave an invulnerable player's vehicle upside down continuously for > 5 s → confirm normal death/respawn flow triggers (including dropping gold if carrier) and invulnerability stays enabled afterwards.
- [ ] Change vehicle model, respawn, or complete a Super Catch-Up teleport / rewind while invulnerable → confirm vehicle remains damage-proof.
- [ ] Toggle invulnerable mode OFF → confirm UI updates to `"No"` (red), normal damage returns, and upside-down monitoring stops.
- [ ] Verify a non-admin player cannot toggle invulnerability via `adminTogglePlayerInvulnerable`.
- [ ] Verify player quit, vehicle destruction/change, and `restart ctg` leave no errors or orphaned timers.
