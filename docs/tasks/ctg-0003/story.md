# [ctg-0003] Post-Delivery Fade Transition, Synchronized Respawn & Race Start Countdown

## Metadata
- **Task ID:** `ctg-0003`
- **Type:** Feature
- **Status:** Implemented

## Summary
After a Gold Bar is delivered and the cinematic victory sequence finishes (plus a brief post-sequence delay), transition smoothly into the next round via a synchronized fade-to-black sequence. While the screen is black, place the new Gold Bar, gather all players at the previous delivery point with ghosting enabled so their vehicles do not collide, and orient every vehicle toward the new Gold Bar location. Once faded back in, run a 3-second countdown while keeping all players locked in place, then release everyone simultaneously so the race to the new Gold Bar begins fairly at the same instant.

## User Story / Motivation
As a player, I want every round after a gold delivery to transition cleanly through a fade-to-black, spawn all players together facing the new Gold Bar with ghosting active, and release everyone at the exact end of a 3-second countdown so that every new round starts as a fair, simultaneous race instead of scattering players across the map mid-action.

## Requirements
- [ ] After a Gold Bar is delivered, allow the winning sequence to finish playing, wait a few additional seconds (configurable post-victory delay), and then fade all players' screens to black.
- [ ] While the screen is black:
  - [ ] Spawn/place the new Gold Bar at its new location (if not already placed during the black screen phase).
  - [ ] Teleport/spawn all active players (in their vehicles, preserving strict vehicle confinement) to the exact same position: the previous round's delivery point (hideout checkpoint).
  - [ ] Activate vehicle ghosting (no-collision) for all players so overlapping vehicles at the shared spawn location do not collide or launch each other.
  - [ ] Rotate all player vehicles so they point toward the new Gold Bar location.
  - [ ] Lock/freeze all player vehicles (and zero their velocity) so no one can move before the countdown completes.
- [ ] Fade all players' screens back in from black once the Gold Bar and players are positioned.
- [ ] Start a synchronized 3-second countdown (3, 2, 1, GO! / 0) visible to all players while everyone remains locked in place.
- [ ] When the countdown reaches 0, unlock all players simultaneously so everyone can drive at the same time.
- [ ] Ensure ghosting remains active safely while vehicles are still stacked/overlapping at start and cleanly expires/deactivates according to existing ghosting rules (or once configured ghost duration passes).

## Acceptance Criteria
- [ ] Delivering the Gold Bar still plays the existing victory sequence normally, followed by a configurable pause of a few seconds before fading to black.
- [ ] All connected players fade to black together and see neither the teleportation nor the new Gold Bar swap happen abruptly on screen.
- [ ] When the screen fades back in, the new Gold Bar is already placed on the map, every player's vehicle is at the previous delivery point, overlapping vehicles do not collide (ghosting is active), and every vehicle is facing the new Gold Bar coordinates.
- [ ] During the 3-second countdown, no player can accelerate, move, or steer their vehicle away from the spawn point.
- [ ] At countdown 0, all players are unfrozen/unlocked at the exact same moment and can immediately drive toward the new Gold Bar.
- [ ] Existing victory sequence cleanup (HUD restore, shaders removed, game speed reset, camera target restored) completes cleanly without leaving players stuck on a black screen, frozen, or permanently ghosted.
- [ ] Edge cases are handled gracefully:
  - [ ] Players who join or disconnect during the fade/spawn/countdown transition do not break the sequence or leave timers/state stuck.
  - [ ] If a player's vehicle was blown up or destroyed (e.g., Orbital Strike victory sequence), they are cleanly respawned in a valid vehicle at the delivery point before fade-in.
  - [ ] If only a single player is present, the full fade, respawn, orientation, ghosting, and countdown sequence still completes cleanly.
  - [ ] Resource restart/stop cleans up active timers, fade state, and vehicle locks.

## Suspected Areas / Components
- **Server:** `ctg/server/victory.manager.lua`, `ctg/ctg.server.gold.lua`, `ctg/ctg.server.hideout.lua`, `ctg/server/ghost.server.lua`, `ctg/server/gather.players.lua`, `ctg/server/respawn_manager.lua`, `ctg/ctg.server.vehicles.lua`
- **Client / UI / Shaders:** `ctg/client/victory.client.lua`, `ctg/client/ghost.client.lua`, `ctg/client/events.lua` (plus a new or existing client countdown HUD script)
- **Shared / Data / Config:** `ctg/ctg.server.properties.lua`, `ctg/shared/ghost.shared.lua`
- **Maps / Meta:** `ctg/meta.xml` (only if a new script is added)

## Out of Scope
- Changing the 5 existing victory sequence animations or camera behaviors themselves.
- Redesigning the Gold Bar location selection algorithm or hideout placement logic.
- Adding a round/match limit, lobby system, or intermission voting screen.
- Modifying the power-up system beyond ensuring players cannot bypass the pre-race freeze lock during the countdown (TBD during research).

## Notes & References
- Related spec: `feature-winning-sequence.md` (defines `VICTORY_SEQUENCE_DURATION` and victory sequence cleanup phase).
- User description verbatim: *"After a gold has been delivered the screen should fade to black after the winner sequence hase played and a few more sceonds has passed. A new gold bar should be placed when the screen is black. Then all players should spawn at the exact same location with ghosting activated (to not collider). The position can be the previous delivery point. All cars should point towards the new gold location. Then the screen fades in from black en a countdown from 3 seconds start. All players are locked until the countdown reaches 0. Then every can drive at the SAME TIME."*

## Implementation Plan

### Overview
Introduce a server-authoritative round-transition state machine in `ctg/server/round_transition.manager.lua` orchestrated from `onVictorySequenceFinished` in `ctg/ctg.server.main.lua`, paired with a lightweight DX countdown HUD in `ctg/client/round_countdown.client.lua` and centralized timing constants in `ctg/ctg.server.properties.lua`.

**Sequence timeline:**
1. **Victory Sequence:** Plays as before (`victory.manager.lua` → `endVictorySequence` → `onVictorySequenceFinished`).
2. **Post-Victory Delay (`postVictoryDelayMs`, default `3000` ms):** Hideout and gold carrier are cleared immediately when victory ends so no re-delivery can occur; players get a brief pause while winner text finishes.
3. **Fade Out (`roundFadeOutMs`, default `1000` ms):** Server triggers `fadeCamera(player, false, roundFadeOutMs / 1000)` for all connected players.
4. **Black Screen Setup (`roundBlackHoldMs`, default `500` ms):**
   - Cancel any stale gold spawn timers.
   - Rotate round vehicle via `nextVehicle()` while the screen is black.
   - Spawn the new Gold Bar via `spawnNewGold()` and read its exact `(goldX, goldY, goldZ)`.
   - Compute heading `rz` from the previous delivery point `(spawnX, spawnY)` to `(goldX, goldY)`.
   - For every active player (respawning dead/vehicle-less players immediately in a valid vehicle at the delivery point): move vehicle to `(spawnX, spawnY, spawnZ + 2)` with rotation `(0, 0, rz)`, repair it, zero linear and angular velocity, freeze it (`setElementFrozen`), disable controls (`toggleAllControls(player, false, true, false)`), and activate ghosting via `makePlayerGhost(player, ghostDuration, true, false)` with `safeCheck = true`.
5. **Fade In (`roundFadeInMs`, default `1000` ms):** Server triggers `fadeCamera(player, true, roundFadeInMs / 1000)` for all players while keeping everyone frozen and locked.
6. **Synchronized Countdown (`roundStartCountdownSeconds`, default `3` s):** Server broadcasts `onClientRoundCountdownStart(countdownSeconds)` to render crisp `3 → 2 → 1 → GO!` DX visuals locally on clients, while the server holds the authoritative unlock timer.
7. **Simultaneous Start:** When the server countdown timer expires, the server unfreezes every vehicle, zeros nothing (instant response), re-enables all controls (`toggleAllControls(player, true, true, true)`), refreshes ghosting with `postGoGhostSeconds` and `safeCheck = true` so stacked vehicles cannot collide on launch, clears the transition lock, and broadcasts `onClientRoundCountdownStop`.

Replacing the post-victory `gatherPlayersAt` call with this dedicated manager eliminates scattered quadtree spawning, avoids `easytext`'s shared `countDownTimer`/`powX` bugs, and keeps every player synchronized on one authoritative server timeline.

### Phase 1: Shared Configuration & Event Registration
#### Changes:
- **File:** `ctg/ctg.server.properties.lua`
  - **What:** Add centralized tunable constants under `props.consts`:
    - `postVictoryDelayMs = 3000`
    - `roundFadeOutMs = 1000`
    - `roundBlackHoldMs = 500`
    - `roundFadeInMs = 1000`
    - `roundStartCountdownSeconds = 3`
    - `roundStartGhostAfterGoSeconds = 3`
- **File:** `ctg/client/events.lua`
  - **What:** Register client events early with `addEvent(..., true)`:
    - `onClientRoundCountdownStart`
    - `onClientRoundCountdownStop`

### Phase 2: Server-Side Round Transition, Gold Return & Lifecycle Hardening
#### Changes:
- **File:** `ctg/ctg.server.gold.lua`
  - **What:**
    - Have `spawnNewGold()` return `posX, posY, posZ` (and expose `cancelScheduledGold()` that safely checks `isTimer(spawnTimer)` before killing it) so the round transition manager can place the gold bar while black and immediately read its coordinates.
    - Guard `isTimer(spawnTimer)` and `isTimer(countDownTimer)` inside `onResourceStart`.
- **File:** `ctg/server/ghost.server.lua`
  - **What:**
    - Add an `onPlayerQuit` handler that kills `ghosts[source].timer` (if `isTimer`) and clears `ghosts[source]`.
    - Add an `onResourceStop` handler that kills all active timers in `ghosts` and clears the table.
    - Guard `makePlayerGhost` timer kill with `isTimer(record.timer)`.
- **File:** `ctg/server/victory.manager.lua`
  - **What:**
    - Store active timer handles (`orbitalStrikeTimer`, `victoryEndTimer`) and add `cancelVictorySequenceTimers()` called on `onResourceStop` (and usable by `forceNextRound` / `resetGame`).
    - Ensure `onResourceStop` resets `setGameSpeed(1.0)` and clears `"invulnerable"` / freeze flags if stopped mid-sequence.
- **File:** `ctg/server/round_transition.manager.lua` (new file)
  - **What:** Implement the authoritative post-delivery transition state machine:
    - State variables: `transitionPhase` (`nil` / `"delay"` / `"fade_out"` / `"black"` / `"fade_in"` / `"countdown"`), `activeTimers` list, `spawnPos` (`{ x, y, z, rz }`), `lockedPlayers` tracking.
    - Helper `computeHeadingToTarget(x1, y1, x2, y2)` returning `(-math.deg(math.atan2(x2 - x1, y2 - y1))) % 360`.
    - Helper `placeAndLockPlayer(player, x, y, z, rz, ghostSeconds, fadeBlack)`:
      - Validates `isElement(player)`.
      - If player is dead or has no occupied vehicle, spawns them in `getCurrentVehicle()` at `(x, y, z + 2)` with rotation `(0, 0, rz)` via `spawnPlayer` + `createVehicle` + `warpPedIntoVehicle` and sets `setCameraTarget(player, player)`.
      - Otherwise moves existing occupied vehicle with `setElementPosition`/`setElementRotation` and calls `fixVehicle`.
      - Zeroes velocity and angular velocity, calls `setElementFrozen(vehicle, true)`, `toggleAllControls(player, false, true, false)`, and `makePlayerGhost(player, ghostSeconds, true, false)`.
      - If `fadeBlack` is true, keeps screen black via `fadeCamera(player, false, 0)`.
    - `startPostDeliveryTransition(oldHideoutEdl)`:
      - Cancels any prior transition timers and scheduled gold timers.
      - Sets `transitionPhase = "delay"` and schedules fade-out after `postVictoryDelayMs`.
      - Fade-out step: calls `fadeCamera(player, false, roundFadeOutMs / 1000)` for all players and schedules black-screen setup after `roundFadeOutMs`.
      - Black-screen step: calls `nextVehicle()`, calls `local gx, gy, gz = spawnNewGold()`, computes `rz = computeHeadingToTarget(sx, sy, gx, gy)`, calls `placeAndLockPlayer` for every player with initial ghost duration covering black hold + fade-in + countdown + `roundStartGhostAfterGoSeconds`, and schedules fade-in after `roundBlackHoldMs`.
      - Fade-in step: calls `fadeCamera(player, true, roundFadeInMs / 1000)` for all players and schedules countdown start after `roundFadeInMs`.
      - Countdown step: sets `transitionPhase = "countdown"`, broadcasts `onClientRoundCountdownStart(countdownSeconds)` to `root`, and schedules `releaseAllPlayers()` after `countdownSeconds * 1000` ms.
    - `releaseAllPlayers()`:
      - Iterates all connected players: unfreezes occupied vehicle (`setElementFrozen(veh, false)`), calls `toggleAllControls(player, true, true, true)`, calls `makePlayerGhost(player, getConst().roundStartGhostAfterGoSeconds, true, false)` so vehicles stay ghosted until separated, clears `transitionPhase = nil`, and cleans up timers.
    - `cancelRoundTransition()`: kills all active timers, unfreezes all vehicles, restores `toggleAllControls(player, true, true, true)`, calls `fadeCamera(player, true, 0)`, clears `transitionPhase = nil`, and triggers `onClientRoundCountdownStop` on `root`.
    - Exports `isRoundTransitionLocked()` and `handlePlayerJoinDuringTransition(player)` so late-joining players are placed at the delivery point facing the gold, ghosted, locked, and faded to match the current phase.
    - Registers `onResourceStop` calling `cancelRoundTransition()`.
- **File:** `ctg/ctg.server.main.lua`
  - **What:**
    - Update `activeRoundFinished(oldHideout)`: clear hideout, clear `isVictorySequenceActive`, call `resetRoundVars()`, and call `startPostDeliveryTransition(oldHideout)` (removing the direct `gatherPlayersAt`, `nextVehicle`, and `scheduleNextGold` calls from `activeRoundFinished`).
    - Call `cancelRoundTransition()` and `cancelVictorySequenceTimers()` inside `forceNextRound()` and `resetGame()` so manual resets never collide with an in-flight transition.
    - In the `onPlayerJoin` handler, if `isRoundTransitionLocked()`, call `handlePlayerJoinDuringTransition(source)` so newly joined players stay synchronized with the current transition/countdown.
    - Guard `playerWastedMain` so its 4-second fallback spawn does not overwrite a player during an active round transition (the transition places them cleanly at the delivery point).

### Phase 3: Client-Side Countdown HUD & Visual Cleanup
#### Changes:
- **File:** `ctg/client/round_countdown.client.lua` (new file)
  - **What:**
    - Listen to `onClientRoundCountdownStart(durationSeconds)` and `onClientRoundCountdownStop`.
    - Display synchronized DX countdown text (`3`, `2`, `1`, then `GO!` briefly for ~`800` ms) centered on screen using `dxDrawText` with `"bankgothic"` font, drop shadow, and subtle scale/alpha pulse matching `client/victory.client.lua`.
    - Clean up `onClientHUDRender` handler and any timer cleanly when the animation finishes or on `onClientResourceStop`.
- **File:** `ctg/client/victory.client.lua`
  - **What:**
    - Destroy `desatShader` and its `ScreenSource` texture in `stopVictorySequence()` if valid.
    - Add an `onClientResourceStop` handler that calls `stopVictorySequence()`, restores `setPlayerHudComponentVisible("all", true)`, `setCameraTarget(localPlayer)`, and `fadeCamera(true, 0)`.
- **File:** `ctg/client/ghost.client.lua`
  - **What:**
    - Guard `onMakeGhostFromServer` / `onUnmakeGhostFromServer` checks so missing/unassigned vehicles (`not vehicle or not isElement(vehicle)`) are safely skipped without client warnings during respawn transitions.

### Phase 4: Resource Manifest (`ctg/meta.xml`) & Integration
#### Changes:
- **File:** `ctg/meta.xml`
  - **What:**
    - Register `server/round_transition.manager.lua` (server) after `ctg.server.properties.lua`, `server/ghost.server.lua`, `ctg.server.gold.lua`, and before or alongside `ctg.server.main.lua`.
    - Register `client/round_countdown.client.lua` (client) after `client/events.lua`.

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on all modified/created `.lua` files (`luac -p` or `luajit -bl` if available, plus manual review of globals/locals).
- [ ] `server/round_transition.manager.lua` and `client/round_countdown.client.lua` are registered in `ctg/meta.xml` in valid load order.
- [ ] `onClientRoundCountdownStart` and `onClientRoundCountdownStop` match between `ctg/client/events.lua`, `ctg/client/round_countdown.client.lua`, and `ctg/server/round_transition.manager.lua`.

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] Deliver a Gold Bar: verify victory sequence plays normally, pauses for `postVictoryDelayMs` (3s), then all players fade to black smoothly together.
- [ ] Verify when faded back in: the new Gold Bar is already spawned and blipped, every player is at the previous delivery point in a valid vehicle, ghosting is active (overlapping cars do not collide/launch), and every car faces directly toward the new Gold Bar.
- [ ] Verify during the 3-second countdown (`3`, `2`, `1`, `GO!`): no player can accelerate, brake, reverse, or steer away from spawn.
- [ ] Verify at countdown 0 / `GO!`: all players are unfrozen and regain control simultaneously, and ghosting remains active safely until vehicles clear each other.
- [ ] Edge cases verified:
  - [ ] Single player completes the full fade, respawn, orientation, ghosting, and countdown sequence cleanly.
  - [ ] Destroyed/missing vehicle (e.g., Orbital Strike victory sequence) respawns cleanly in a valid vehicle at the delivery point before fade-in.
  - [ ] Player joining or quitting during fade/black/countdown does not break the sequence or leave timers/locks stuck.
  - [ ] `forceNextRound`, `resetGame`, and `restart ctg` mid-transition leave no black screens, frozen vehicles, disabled controls, orphaned timers, or stuck countdown UI.

## Implementation Summary

### Files Created
- `ctg/server/round_transition.manager.lua` — Server-authoritative post-delivery round transition state machine (`delay` → `fade_out` → `black` → `fade_in` → `countdown` → simultaneous release), handling:
  - Configurable timing read from `getConst()` (`postVictoryDelayMs`, `roundFadeOutMs`, `roundBlackHoldMs`, `roundFadeInMs`, `roundStartCountdownSeconds`, `roundStartGhostAfterGoSeconds`).
  - Black-screen setup: cancels stale gold timers, calls `nextVehicle()`, spawns the new Gold Bar via `spawnNewGold()` and reads `(gx, gy, gz)`, computes heading `rz = (-math.deg(math.atan2(x2 - x1, y2 - y1))) % 360` from the previous delivery point to the new gold bar, moves or respawns every active player at `(sx, sy, sz + 2)` facing `rz`, repairs existing vehicles, zeroes linear/angular velocity, freezes vehicles, locks controls (`toggleAllControls(player, false, true, false)`), and activates ghosting with `safeCheck = true`.
  - Synchronized release: unfreezes all vehicles, re-enables controls, refreshes ghosting for `roundStartGhostAfterGoSeconds` with `safeCheck = true`, and clears transition state.
  - Late-join synchronization (`isRoundTransitionLocked()`, `handlePlayerJoinDuringTransition(player)`), `onPlayerQuit` cleanup, and `cancelRoundTransition()` on `onResourceStop`.
- `ctg/client/round_countdown.client.lua` — DX countdown HUD listening to `onClientRoundCountdownStart` / `onClientRoundCountdownStop` on `resourceRoot`, rendering `3 → 2 → 1 → GO!` centered with `bankgothic` font, drop shadow, and pulse scale/alpha animation, with full cleanup on completion and `onClientResourceStop`.

### Files Modified
- `ctg/ctg.server.properties.lua` — Added `postVictoryDelayMs = 3000`, `roundFadeOutMs = 1000`, `roundBlackHoldMs = 500`, `roundFadeInMs = 1000`, `roundStartCountdownSeconds = 3`, and `roundStartGhostAfterGoSeconds = 3` under `props.consts`.
- `ctg/client/events.lua` — Registered `onClientRoundCountdownStart` and `onClientRoundCountdownStop` with `addEvent(..., true)`.
- `ctg/ctg.server.gold.lua` — Added `cancelScheduledGold()`, returned `posX, posY, posZ` from `spawnNewGold()`, and guarded `spawnTimer`/`countDownTimer` cleanup with `isTimer(...)` in `onResourceStart`.
- `ctg/server/ghost.server.lua` — Guarded timer kills with `isTimer(record.timer)` in `makePlayerGhost`, added `onPlayerQuit` cleanup for `ghosts[source]` and its timer, and added `onResourceStop` cleanup for all ghost timers.
- `ctg/server/victory.manager.lua` — Tracked `orbitalStrikeTimer` and `victoryEndTimer`, guarded enemy vehicle checks with `isElement(veh)` inside the orbital strike callback, added `cancelVictorySequenceTimers()` (resetting freeze, `"invulnerable"`, game speed, and `accelerate` control state), and hooked it to `onResourceStop`.
- `ctg/ctg.server.main.lua` — Updated `activeRoundFinished(oldHideout)` to invoke `startPostDeliveryTransition(oldHideout)` (with legacy fallback), called `cancelVictorySequenceTimers()` and `cancelRoundTransition()` in `forceNextRound()` and `resetGame()`, synced joining players in `joinHandler()` when `isRoundTransitionLocked()`, and guarded the 4-second dead-player fallback timer in `playerDied()`.
- `ctg/client/victory.client.lua` — Tracked `desatScreenSource` alongside `desatShader`, properly destroyed both in `stopVictorySequence()`, and added `onClientResourceStop` cleanup restoring HUD visibility, camera target, and `fadeCamera(true, 0)`.
- `ctg/client/ghost.client.lua` — Added `isElement(player)` / `isElement(vehicle)` guards in `makeMeGhostForMyself`, `makeOtherPlayerGhostForMe`, `unmakeMeGhostForMyself`, and `unmakeOtherPlayerGhostForMe`.
- `ctg/meta.xml` — Registered `client/round_countdown.client.lua` after `client/events.lua` and `server/round_transition.manager.lua` before `ctg.server.gold.lua`.

### Verification Notes
- **Lua syntax check:** No `luac` / `luajit` / `lua` binary is installed in this environment; all created and edited Lua files were reviewed manually for syntax, scoping, element validity checks, and MTA:SA API usage.
- **Server smoke check (`MTA Server.exe`):** `c:\games\mtasa\server\MTA Server.exe` is outside the sandbox path and could not be executed here. Run `restart ctg` in MTA:SA to confirm server load.
- **Cross-file consistency:** Verified `onClientRoundCountdownStart` and `onClientRoundCountdownStop` match across `ctg/client/events.lua`, `ctg/client/round_countdown.client.lua`, and `ctg/server/round_transition.manager.lua` using `resourceRoot`, and verified both new scripts are listed in `ctg/meta.xml` in dependency order.

### Manual In-Game Test Checklist (MTA:SA)
1. Enable `/debugscript 3` on client and run `restart ctg` — verify zero errors/warnings on server console and client debugscript.
2. Deliver a Gold Bar — verify the victory sequence plays normally, pauses for `postVictoryDelayMs` (3s), then all players fade to black smoothly together.
3. When faded back in, verify the new Gold Bar is already placed and blipped, every player is at the previous delivery point in a valid vehicle, ghosting is active (overlapping vehicles do not collide or launch), and every vehicle faces directly toward the new Gold Bar.
4. During the `3 → 2 → 1 → GO!` countdown, verify no player can accelerate, reverse, or steer away from the spawn point.
5. At `0` / `GO!`, verify all players unfreeze and regain control simultaneously while ghosting remains active until vehicles separate.
6. Test edge cases: single player, Orbital Strike / destroyed vehicle respawn, joining or quitting mid-transition, and calling `forceNextRound`, `resetGame`, or `restart ctg` mid-transition (no stuck black screens, frozen cars, disabled controls, or countdown HUD).
