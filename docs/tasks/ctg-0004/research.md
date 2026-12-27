# Research: New Gold Bar Camera Orbit Preview Before Round Countdown (`ctg-0004`)

## Summary
The Capture the Gold (`ctg`) resource currently implements a post-delivery round transition (`ctg-0003`) managed by `ctg/server/round_transition.manager.lua` and a synchronized client countdown HUD in `ctg/client/round_countdown.client.lua`. After a victory sequence finishes (`onVictorySequenceFinished`), the server delays briefly, fades all players' cameras to black, spawns the next Gold Bar, repositions/locks/ghosts all players at the previous hideout facing the new Gold Bar, fades players' cameras directly back in on their own vehicle camera (`setCameraTarget`), starts the 3-second countdown (`onClientRoundCountdownStart`), and releases everyone simultaneously when the countdown expires.

There is currently **no** Gold Bar camera orbit preview phase between `black` and `countdown`. The 360° orbiting camera logic referenced by the story already exists for victory sequences 1 ("Matrix Freeze") and 2 ("Bullet Time") in `ctg/client/victory.client.lua`.

## Architecture & Components Involved
- **Components touched:**
  - Server: `ctg/server/round_transition.manager.lua`, `ctg/ctg.server.main.lua`, `ctg/ctg.server.gold.lua`, `ctg/server/victory.manager.lua`, `ctg/server/persistence.lua`
  - Client / UI / Visuals: `ctg/client/victory.client.lua`, `ctg/client/round_countdown.client.lua`, `ctg/client/events.lua`, `ctg/client/gold.visuals.lua`, `ctg/client/gold.marker.lua`
  - Shared / Config: `ctg/ctg.server.properties.lua` (loaded on both server and client), `ctg/shared/camera.path.lua` (loaded on client, unused by round transition/victory)
  - Resource Manifest: `ctg/meta.xml`
- **External resources involved:** None directly for the transition camera/countdown (`dgs`, `scoreboard`, `easytext`, `votemanager` are included in `ctg/meta.xml:L3-L6` for unrelated systems).

## Server-Side Logic
- **Post-delivery transition state machine** - `ctg/server/round_transition.manager.lua:L1-L289`
  - State variables (`L1-L5`): `transitionPhase` (`nil | "delay" | "fade_out" | "black" | "fade_in" | "countdown"`), `activeTimers`, `spawnPos` (`{ x, y, z, rz }`), `countdownEndTick`, `lockedPlayers`.
  - `getTransitionConfig()` (`L7-L17`) reads `getConst()` with defaults:
    - `postVictoryDelayMs = 3000`
    - `roundFadeOutMs = 1000`
    - `roundBlackHoldMs = 500`
    - `roundFadeInMs = 1000`
    - `roundStartCountdownSeconds = 3`
    - `roundStartGhostAfterGoSeconds = 3`
  - `clearActiveTimers()` (`L19-L26`) and `scheduleTimer(fn, delayMs)` (`L28-L41`) manage one-shot transition timers in `activeTimers`.
  - `computeHeadingToTarget(x1, y1, x2, y2)` (`L43-L45`) computes vehicle Z-rotation facing target coordinates.
  - `getVehicleGroundOffset(vehicle)` (`L47-L56`) calculates ground offset from `getVehicleSizeData(vehicle)` with a `1.0` fallback.
  - `lockVehicleAndPlayer(player, vehicle, ghostSeconds, fadeBlack)` (`L58-L77`) zeroes velocity/angular velocity, sets `setElementFrozen(vehicle, true)`, calls `toggleAllControls(player, false, true, false)`, records `lockedPlayers[player] = true`, calls `makePlayerGhost(player, ghostSeconds, true, false)`, and optionally calls `fadeCamera(player, false, 0)`.
  - `placeAndLockPlayer(player, x, y, z, rz, ghostSeconds, fadeBlack)` (`L79-L130`) handles both dead/on-foot players (creates vehicle, calls `spawnPlayer`, schedules 50ms warp + `setCameraTarget(player, player)` + re-lock) and alive players in vehicles (teleports, rotates, fixes, locks).
  - `isRoundTransitionLocked()` (`L132-L134`) returns `transitionPhase ~= nil`.
  - `handlePlayerJoinDuringTransition(player)` (`L136-L163`) sets fade state (`fadeCamera(player, false, 0)` during `fade_out`/`black`, `true` during `fade_in`/`countdown`), calls `placeAndLockPlayer` if `spawnPos` is set, and triggers `onClientRoundCountdownStart` with remaining seconds if `transitionPhase == "countdown"`.
  - `releaseAllPlayers()` (`L165-L186`) clears timers, unfreezes all players' vehicles, restores `toggleAllControls(player, true, true, true)`, applies post-GO ghosting (`roundStartGhostAfterGoSeconds`), and clears `lockedPlayers`, `countdownEndTick`, `transitionPhase`, and `spawnPos`.
  - `cancelRoundTransition()` (`L188-L211`) clears timers, unfreezes all vehicles, re-enables controls, calls `fadeCamera(player, true, 0)`, clears transition state, and triggers `onClientRoundCountdownStop` on `resourceRoot` if a transition was active.
  - `startPostDeliveryTransition(oldHideoutEdl)` (`L213-L280`) orchestrates:
    1. Cancels any existing transition and scheduled gold spawn.
    2. Sets `transitionPhase = "delay"`, waits `postVictoryDelayMs`.
    3. Sets `transitionPhase = "fade_out"`, calls `fadeCamera(player, false, roundFadeOutMs / 1000)` for all players, waits `roundFadeOutMs`.
    4. Sets `transitionPhase = "black"`, calls `nextVehicle()`, calls `local gx, gy, gz = spawnNewGold()` (`L243`), computes heading `rz`, updates `spawnPos`, and calls `placeAndLockPlayer(...)` for all players with `fadeBlack = true`, waits `roundBlackHoldMs`.
    5. Sets `transitionPhase = "fade_in"`, calls `fadeCamera(player, true, roundFadeInMs / 1000)` for all players, waits `roundFadeInMs`.
    6. Sets `transitionPhase = "countdown"`, records `countdownEndTick`, calls `triggerClientEvent("onClientRoundCountdownStart", resourceRoot, countdownSeconds)`, waits `countdownSeconds * 1000`.
    7. Calls `releaseAllPlayers()`.
  - Event handlers: `onPlayerQuit` (`L282-L284`) removes quitting player from `lockedPlayers`; `onResourceStop` (`L286-L288`) calls `cancelRoundTransition()`.

- **Gold bar spawning & element sync** - `ctg/ctg.server.gold.lua:L102-L163`
  - `spawnNewGold()` (`L102-L119`) picks a spawn EDL (using `nextGoldEdl` or `chooseRandomCloseToByLimits`), sets `lastGoldSpawn`, calls `spawnGoldAtTransform(posX, posY, posZ)`, and returns `posX, posY, posZ`.
  - `createGold(posX, posY, posZ, hideVisual)` (`L135-L163`) creates a red arrow marker (`posZ + 6`), a checkpoint hitMarker (`posZ - 2`), and reuses/positions `activeGoldObject` (model `1212`) at `posZ + 1.5` with `setElementAlpha(activeGoldObject, 255)` (when not `hideVisual`), then calls `triggerClientEvent("onClientSetGoldElement", root, activeGoldObject)` and `setObjectScale(activeGoldObject, 8.0)`.
  - `cancelScheduledGold()` (`L90-L95`) kills `spawnTimer`.
  - `onClientRequestGoldElement` (`L267-L271`) sends `activeGoldObject` to a requesting client.

- **Round lifecycle entry points & cancellation** - `ctg/ctg.server.main.lua`
  - `goldDelivered(player)` (`L306-L327`) guards with `isVictorySequenceActive`, stores `lastOldHideout`, awards score, and invokes `startVictorySequence(player)` (or `activeRoundFinished(lastOldHideout)` if unavailable).
  - `onVictorySequenceFinished` (`L329-L337`) calls `activeRoundFinished(lastOldHideout)`.
  - `activeRoundFinished(oldHideout)` (`L353-L368`) removes old hideout, clears `isVictorySequenceActive`, calls `resetRoundVars()`, and calls `startPostDeliveryTransition(oldHideout)` (with legacy gather/schedule fallback).
  - `forceNextRound()` (`L339-L351`) calls `cancelVictorySequenceTimers()`, `cancelRoundTransition()`, `removeOldHideout()`, clears `isVictorySequenceActive`, calls `resetRoundVars()`, and calls `scheduleNextGold(1)`. Bound to `forceNextRoundFromClient`.
  - `resetGame()` (`L378-L396`) calls `cancelVictorySequenceTimers()`, `cancelRoundTransition()`, resets scores/cars/players/round vars, and calls `scheduleNextGold(2)`.
  - `joinHandler()` (`L242-L269`) checks `isRoundTransitionLocked()` and calls `handlePlayerJoinDuringTransition(source)` (or defers by `100ms` if `restoreSavedState` ran first).
  - `playerDied(player)` (`L398-L418`) skips its 4-second safety respawn timer if `isRoundTransitionLocked()` returns true (`L411`).

- **Victory sequence server logic** - `ctg/server/victory.manager.lua:L1-L189`
  - `startVictorySequence(winner, forcedSequenceId)` (`L41-L151`) selects a sequence ID from `getConst().victoryQuotas`, triggers `onClientVictorySequenceStart` for all players with `(winner, sequenceId, victorySequenceDuration, enemyVehicles)`, runs sequence-specific server effects (sequence 1 freezes all vehicles, sequence 2 sets `setGameSpeed(0.05)`), and sets `victoryEndTimer` for `victorySequenceDuration`.
  - `endVictorySequence(sequenceId)` (`L153-L179`) unfreezes vehicles, resets `invulnerable`, resets game speed for sequence 2, clears control states for sequence 5, and triggers `onVictorySequenceFinished`.
  - `cancelVictorySequenceTimers()` (`L12-L30`) kills timers, unfreezes vehicles, clears `invulnerable`, resets game speed to `1.0`, and clears `accelerate` control state.

- **Persistence on quit/rejoin** - `ctg/server/persistence.lua:L1-L49`
  - Saves player score, team name, position, rotation, vehicle model, and tick on `onPlayerQuit` with `"high"` priority. Used by `joinHandler()` in `ctg/ctg.server.main.lua:L243-L260`.

## Client-Side Logic, UI & Visuals
- **Matrix Freeze / Bullet Time orbiting camera** - `ctg/client/victory.client.lua:L1-L187`
  - `getOrbitSpeed()` (`L40-L43`) reads `props.consts.victoryCameraOrbitSpeed` (default `1.0`; configured to `0.5` in `ctg/ctg.server.properties.lua:L8`).
  - `updateVictoryCamera()` (`L45-L105`), specifically `victorySequenceId == 1 or victorySequenceId == 2` (`L58-L86`):
    - Computes `elapsed = getTickCount() - victoryStartTime` and `progress = math.min(elapsed / victoryDuration, 1.0)`.
    - Calls `getVehicleBoundingBox(vh, enemyVehicles)` (`L11-L38`) to find `{centerX, centerY, centerZ, radius}` (with minimum `radius` of `10`).
    - Computes `angle = progress * math.pi * 2 * orbitSpeed`.
    - Interpolates look-at target linearly from `(wx, wy, wz)` to `(centerX, centerY, centerZ)` using `progress`.
    - Interpolates camera distance from `startDist = 12` to `endDist = math.max(radius * 2.5, 20)`.
    - Interpolates camera height from `startHeight = 3` to `endHeight = 15`.
    - Positions camera at `(targetX + cos(angle) * camDist, targetY + sin(angle) * camDist, targetZ + camHeight)` looking at `(targetX, targetY, targetZ)` via `setCameraMatrix`.
  - Sequence 1 additionally applies the `desat.fx` screen-source shader (`L128-L138`, `L149-L154`) and hides all HUD components (`L126`).
  - `stopVictorySequence()` (`L156-L174`) removes `onClientPreRender` and `onClientHUDRender` handlers, destroys shader/screen source, restores HUD, and calls `setCameraTarget(localPlayer)`.
  - `onClientResourceStop` (`L176-L181`) calls `stopVictorySequence()`, restores HUD, calls `setCameraTarget(localPlayer)`, and calls `fadeCamera(true, 0)`.

- **Synchronized countdown HUD** - `ctg/client/round_countdown.client.lua:L1-L92`
  - Uses `onClientHUDRender` to draw `3` → `2` → `1` → `GO!` in `bankgothic` with scale pulse and fade-out.
  - `onClientRoundCountdownStart` (`L68-L84`) starts/restarts countdown with `durationSeconds` (defaults to `3`).
  - `onClientRoundCountdownStop` (`L86-L88`) and `onClientResourceStop` (`L90-L92`) call `stopCountdownHud()`.
  - Does not manipulate the camera or player controls.

- **Gold visuals & marker** - `ctg/client/gold.visuals.lua:L1-L64`, `ctg/client/gold.marker.lua:L1-L68`
  - `gold.visuals.lua` replaces model `1212` with `goldbar.txd`/`goldbar.dff`, applies `gold_shader.fx`, listens for `onClientSetGoldElement`, and rotates `goldBarElement` each `onClientPreRender` frame (`L37-L64`). When no player is carrying gold, it forces object scale to `5.0` (`L51-L53`).
  - `gold.marker.lua` manages visibility of markers tagged `isGoldCarrierMarker` (not the spawn arrow/checkpoint markers).

- **Client event registrations** - `ctg/client/events.lua:L1-L13`
  - Registers remote events including `onClientRoundCountdownStart` (`L8`) and `onClientRoundCountdownStop` (`L9`).
  - No Gold Bar preview events are registered yet.

- **Note on `ctg/client/victory.client.lua` timer cleanup** - `ctg/client/victory.client.lua:L143-L145`
  - `onClientVictorySequenceStart` uses an anonymous `setTimer(function() stopVictorySequence() end, duration, 1)` rather than storing the timer handle, so it is not killed early if `onClientResourceStop` fires before `duration` elapses (only the handler cleanup in `stopVictorySequence` runs).

- **Note on `ctg/shared/camera.path.lua`** - `ctg/shared/camera.path.lua:L1-L346`
  - Provides Catmull-Rom spline fly-through helpers (`cameraFly`, `cancelCameraFly`). Currently not called by `victory.client.lua`, `round_countdown.client.lua`, or `round_transition.manager.lua`.

## Shared Modules, Data & Events
- **Configuration constants** - `ctg/ctg.server.properties.lua:L1-L241`
  - Stored in `elementData` on `resourceRoot` under key `"props"` (`L208`), synced to both server and client.
  - Relevant `props.consts` entries (`L7-L24`):
    - `victorySequenceDuration = 5000` (`L7`)
    - `victoryCameraOrbitSpeed = 0.5` (`L8`)
    - `victoryQuotas = { matrix = 0, bulletTime = 1, shockwave = 0, orbital = 0, getaway = 0 }` (`L9-L15`)
    - `goldSpawnTime = 5` (`L17`)
    - `postVictoryDelayMs = 3000` (`L19`)
    - `roundFadeOutMs = 1000` (`L20`)
    - `roundBlackHoldMs = 500` (`L21`)
    - `roundFadeInMs = 1000` (`L22`)
    - `roundStartCountdownSeconds = 3` (`L23`)
    - `roundStartGhostAfterGoSeconds = 3` (`L24`)
  - No preview duration constant exists yet.
  - Accessors: `getConst()` (`L210-L212`), `getPowerConst()` (`L214-L216`), `getProps(key)` (`L219-L227`), `updateProps(key, value)` (`L230-L241`).

- **Existing custom events used in round transition**
  - `onClientRoundCountdownStart` (server -> client, `resourceRoot`, arg: `durationSeconds`): registered in `ctg/client/events.lua:L8`, triggered in `ctg/server/round_transition.manager.lua:L161, L271`, handled in `ctg/client/round_countdown.client.lua:L68-L84`.
  - `onClientRoundCountdownStop` (server -> client, `resourceRoot`, no args): registered in `ctg/client/events.lua:L9`, triggered in `ctg/server/round_transition.manager.lua:L209`, handled in `ctg/client/round_countdown.client.lua:L86-L88`.
  - `onClientVictorySequenceStart` (server -> client, `root`, args: `winner, sequenceId, duration, enemies`): registered in `ctg/client/victory.client.lua:L115`, triggered in `ctg/server/victory.manager.lua:L88`.
  - `onVictorySequenceFinished` (server local): registered in `ctg/ctg.server.main.lua:L329`, triggered in `ctg/server/victory.manager.lua:L178`.
  - `onClientSetGoldElement` (server -> client, `root`, arg: `activeGoldObject`): registered in `ctg/client/gold.visuals.lua:L8`, triggered in `ctg/ctg.server.gold.lua:L157, L269`.
  - `forceNextRoundFromClient` (client -> server, `resourceRoot`): registered in `ctg/ctg.server.main.lua:L350`.

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- Relevant script load order in `ctg/meta.xml`:
  - `shared/camera.path.lua` (client) - `ctg/meta.xml:L29`
  - `client/events.lua` (client) - `ctg/meta.xml:L30`
  - `client/round_countdown.client.lua` (client) - `ctg/meta.xml:L31`
  - `client/victory.client.lua` (client) - `ctg/meta.xml:L38`
  - `ctg.server.properties.lua` (server & client) - `ctg/meta.xml:L53-L54`
  - `ctg.server.main.lua` (server) - `ctg/meta.xml:L70`
  - `server/round_transition.manager.lua` (server) - `ctg/meta.xml:L149`
  - `ctg.server.gold.lua` (server) - `ctg/meta.xml:L150`
  - `client/gold.visuals.lua` (client) - `ctg/meta.xml:L155`
  - `client/gold.marker.lua` (client) - `ctg/meta.xml:L156`
- Shaders/assets relevant to victory/gold visuals: `goldbar.dff` (`L17`), `goldbar.txd` (`L18`), `gold_shader.fx` (`L19`), `gold_beam.fx` (`L20`), `desat.fx` (`L21`).
- Map elements (`goldSpawnPoint`, `hideout`, `playerSpawnPoint`) are parsed in `startGameMap()` (`ctg/ctg.server.main.lua:L207-L218`).

## Edge Cases & Current Lifecycle Handling
- **Player join during transition:** `joinHandler()` (`ctg/ctg.server.main.lua:L242-L269`) detects `isRoundTransitionLocked()` and calls `handlePlayerJoinDuringTransition(source)` (delayed `100ms` if `restoreSavedState` ran). `handlePlayerJoinDuringTransition` (`ctg/server/round_transition.manager.lua:L136-L163`) sets fade state, locks/places the player at `spawnPos` if available, and sends `onClientRoundCountdownStart` only when `transitionPhase == "countdown"`.
- **Player quit during transition:** `onPlayerQuit` in `ctg/server/round_transition.manager.lua:L282-L284` removes `source` from `lockedPlayers`. Transition timers run globally on `resourceRoot` / module scope and do not depend on any single player remaining connected.
- **Dead / on-foot players during placement:** `placeAndLockPlayer()` (`ctg/server/round_transition.manager.lua:L79-L122`) spawns a new vehicle, calls `spawnPlayer`, and schedules a `50ms` timer to warp the player in, call `setCameraTarget(player, player)` (`L107`), and re-apply locking/fade state if `transitionPhase ~= nil`. Notably, line `L107` unconditionally resets camera target to the player `50ms` after respawn, which would override a custom `setCameraMatrix` if it ran while a camera preview was active.
- **Single-player sessions:** `round_transition.manager.lua` iterates over `getElementsByType("player")` and works with 1 player. `victory.client.lua`'s `getVehicleBoundingBox` safely handles an empty `enemies` table by falling back to `radius = 10` (`L37`).
- **Cancellation & resource restart:**
  - `forceNextRound()` (`ctg/ctg.server.main.lua:L339-L351`) and `resetGame()` (`ctg/ctg.server.main.lua:L378-L396`) call both `cancelVictorySequenceTimers()` and `cancelRoundTransition()`.
  - `onResourceStop` in `ctg/server/round_transition.manager.lua:L286-L288` calls `cancelRoundTransition()`.
  - `onClientResourceStop` in `ctg/client/victory.client.lua:L176-L181` resets camera target, HUD, and `fadeCamera(true, 0)`.
  - `onClientResourceStop` in `ctg/client/round_countdown.client.lua:L90-L92` stops the countdown HUD.
- **Victory sequence orbit speed vs. full lap:** In `ctg/ctg.server.properties.lua:L8`, `victoryCameraOrbitSpeed` is set to `0.5` (meaning `angle = progress * math.pi * 2 * 0.5`, which is half a lap in the victory sequence), whereas `victory.client.lua:L42` defaults to `1.0` (one full 360° lap) if the property is missing.
- **Remote gold object streaming:** In `ctg/ctg.server.gold.lua:L135-L163`, `activeGoldObject` is created/positioned on the server and synced via `onClientSetGoldElement`. When a client's camera moves to orbit the Gold Bar far from the player's locked vehicle, the new Gold Bar location may be outside the vehicle's streaming radius, though `setCameraMatrix` centers the camera near the Gold Bar coordinates.
