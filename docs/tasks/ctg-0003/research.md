# Research: Post-Delivery Fade Transition, Synchronized Respawn & Race Start Countdown (`ctg-0003`)

## Summary
When a Gold Carrier enters their team's hideout checkpoint, `ctg.server.hideout.lua` calls `goldDelivered(player)` in `ctg.server.main.lua`, which awards points, displays the winner text, records `lastOldHideout`, and starts one of 5 cinematic victory sequences via `startVictorySequence(player)` in `server/victory.manager.lua`. After `victorySequenceDuration` (default `5000` ms), `endVictorySequence(sequenceId)` resets vehicle freeze/invulnerability flags, game speed, and control states, and fires `onVictorySequenceFinished`.

The `onVictorySequenceFinished` handler in `ctg.server.main.lua` immediately calls `activeRoundFinished(lastOldHideout)`, which removes the hideout, clears `isVictorySequenceActive`, rotates the round vehicle model via `nextVehicle()`, resets gold carrier and power states, calls `gatherPlayersAt(x, y, z, 70, gatherTime)` to fade and teleport only players farther than 70 units away onto nearby quadtree locations, and calls `scheduleNextGold(getConst().goldSpawnTime)` to spawn the next Gold Bar after a countdown timer. There is currently no post-victory delay before fading to black, no synchronized all-player fade-to-black round transition, no shared-coordinate spawn with forced ghosting and heading toward the new Gold Bar, and no 3-second pre-race freeze/countdown release.

## Architecture & Components Involved
- Components touched:
  - **Server:** `ctg/ctg.server.main.lua`, `ctg/server/victory.manager.lua`, `ctg/ctg.server.gold.lua`, `ctg/ctg.server.hideout.lua`, `ctg/server/gather.players.lua`, `ctg/server/ghost.server.lua`, `ctg/ctg.server.vehicles.lua`, `ctg/ctg.server.texts.lua`, `ctg/server/respawn_manager.lua`, `ctg/server/super_catchup_manager.lua`, `ctg/server/cleaner.server.lua`, `ctg/server/persistence.lua`, `ctg/server/collision.lua`, `ctg/ctg.server.goldcarrier.lua`, `ctg/ctg.server.blips.lua`
  - **Client:** `ctg/client/victory.client.lua`, `ctg/client/ghost.client.lua`, `ctg/client/events.lua`, `ctg/ctg.client.collision.lua`, `ctg/client/super_catchup_sequence.lua`
  - **Shared / Config / Data:** `ctg/ctg.server.properties.lua`, `ctg/shared/ghost.shared.lua`, `ctg/data/hideout.shared.lua`, `ctg/data/hideout.server.lua`
  - **Shaders & Assets:** `ctg/desat.fx` (used by victory sequence 1)
  - **Resource Manifest:** `ctg/meta.xml`
- External resources involved:
  - `easytext` (server-side text/countdown messages called from `ctg/ctg.server.texts.lua:L103-L120`)
  - `scoreboard`, `votemanager`, `dgs` (included in `ctg/meta.xml:L3-L6`; `votemanager` is used by `ctg/ctg.server.vehicles.lua:L204`)

## Server-Side Logic

### Delivery & Round Transition Flow
- `markerHit` - `ctg/ctg.server.hideout.lua:L74-L85`
  - Listens to `onPlayerMarkerHit` on `root`. When `player == getGoldCarrier()` and `markerHit == hideout.marker`, calls `goldDelivered(player)` (does not remove the hideout immediately).
- `goldDelivered` / `isVictorySequenceActiveFunc` - `ctg/ctg.server.main.lua:L288-L313`
  - Guards re-entry with module-local `isVictorySequenceActive`.
  - Sets `lastOldHideout = getPlayerHideout(player).edl`.
  - Calls `givePointsToPlayer(getGoldCarrier(), 500)`, `giveTeamScore(player, 500)`, and `showTextGoldDelivered(getGoldCarrier())`.
  - Calls `startVictorySequence(player)` if defined; otherwise falls back directly to `activeRoundFinished(lastOldHideout)`.
- `onVictorySequenceFinished` handler - `ctg/ctg.server.main.lua:L315-L322`
  - Calls `activeRoundFinished(lastOldHideout)` immediately when `lastOldHideout` is truthy, then sets `lastOldHideout = nil` and `lastNewGoldEdl = nil`.
- `activeRoundFinished` - `ctg/ctg.server.main.lua:L334-L345`
  - Calls `removeOldHideout()`, sets `isVictorySequenceActive = false`, calls `nextVehicle()`, and calls `resetRoundVars()`.
  - Computes `x, y, z = coordsFromEdl(oldHideout)`.
  - Computes `gatherTime = math.min(getConst().goldSpawnTime, getConst().gatherTime)`.
  - Calls `gatherPlayersAt(x, y, z, 70, gatherTime)` and `scheduleNextGold(getConst().goldSpawnTime)`.
- `forceNextRound` - `ctg/ctg.server.main.lua:L324-L331`
  - Bound to `forceNextRoundFromClient` on `resourceRoot`. Calls `removeOldHideout()`, sets `isVictorySequenceActive = false`, calls `resetRoundVars()`, and calls `scheduleNextGold(1)`.
- `resetRoundVars` - `ctg/ctg.server.main.lua:L347-L353`
  - Calls `clearGoldCarrier()`, `resetPowerStatesForAllPlayers()`, and `resetTemporaryPowerState()` (if present).
- `resetGame` - `ctg/ctg.server.main.lua:L355-L366`
  - Sets `isVictorySequenceActive = false`, removes hideout and gold, resets scores, repairs cars, respawns all players, repairs cars again, calls `resetRoundVars()`, and calls `scheduleNextGold(2)`.
- `goldPickedUp` - `ctg/ctg.server.main.lua:L11-L21`
  - Changes gold carrier, presents carrier text, and calls `spawnNewHideout()`.

### Victory Sequence Manager
- `startVictorySequence` - `ctg/server/victory.manager.lua:L9-L113`
  - Uses `victorySequenceDuration` loaded on `onResourceStart` from `getConst().victorySequenceDuration or 5000` (`L1-L5`).
  - Chooses `sequenceId` randomly weighted by `getConst().victoryQuotas` (or uses `forcedSequenceId`). Note: in `ctg/ctg.server.properties.lua:L9-L15`, `victoryQuotas` is currently configured with `bulletTime = 1` and the other 4 quotas set to `0`.
  - Collects `enemyVehicles` across all players not on `winnersTeam`.
  - Broadcasts `onClientVictorySequenceStart` to `root` with `(winner, sequenceId, victorySequenceDuration, enemyVehicles)` (`L54`).
  - Per-sequence server effects:
    - `1` (Matrix Freeze): `setElementFrozen(veh, true)` for all vehicles (`L57-L60`).
    - `2` (Bullet Time): `setGameSpeed(0.05)` (`L61-L62`).
    - `3` (Kinetic Shockwave): freezes `winningVehicle`, sets `"invulnerable"` elementData to `true`, creates explosions and applies outward/upward `setElementVelocity` to enemy vehicles within 50 units (`L63-L81`).
    - `4` (Orbital Strike): freezes and marks winning team vehicles `"invulnerable"`, then after a `2000` ms timer creates explosions and calls `blowVehicle(veh)` on every vehicle in `enemyVehicles` (`L82-L100`). Note: the `2000` ms timer handle is not stored or cancelled on resource stop.
    - `5` (Automated Getaway): sets `"invulnerable"` on `winningVehicle`, sets `accelerate = true` and `vehicle_left`, `vehicle_right`, `brake_reverse = false` for `winner` (`L101-L107`).
  - Schedules `endVictorySequence(sequenceId)` via `setTimer` after `victorySequenceDuration` (`L110-L112`). Note: this timer handle is not stored or cancelled on resource stop.
- `endVictorySequence` - `ctg/server/victory.manager.lua:L115-L137`
  - Unfreezes every vehicle (`setElementFrozen(veh, false)`) and clears `"invulnerable"` (`setElementData(veh, "invulnerable", nil)`).
  - If `sequenceId == 2`, calls `setGameSpeed(1.0)`.
  - If `sequenceId == 5`, sets `accelerate` control state to `false` for all players.
  - Triggers server-side event `onVictorySequenceFinished` on `root`.
- `requestVictorySequence` - `ctg/server/victory.manager.lua:L139-L147`
  - Debug RPC allowing clients (keys 5–9) to invoke `startVictorySequence(winner, sequenceId)`.

### Gold Spawning
- `prepareNextGold` - `ctg/ctg.server.gold.lua:L89-L91`
  - Pre-selects `nextGoldEdl` via `chooseRandomCloseToByLimits(goldSpawns, meanPositionOfPlayers(), getConst().goldSpawnDistance, getConst().goldSpawnSafeDistance, getConst().goldSpawnMinDistance)`. Not currently called anywhere else.
- `scheduleNextGold(countdown)` - `ctg/ctg.server.gold.lua:L94-L97`
  - Sets `spawnTimer` to call `spawnNewGold` after `countdown * 1000` ms.
  - Calls `countDownTextForAll(countdown, coundownTextKey, "Gold will spawn in", nil, nil, 0.5, 0.4, 88, 255, 120, 255, 3)`.
- `spawnNewGold` - `ctg/ctg.server.gold.lua:L99-L116`
  - Uses `nextGoldEdl` if set, otherwise picks via `chooseRandomCloseToByLimits(...)` around `meanPositionOfPlayers()`.
  - Clears `nextGoldEdl`, updates `lastGoldSpawn` (`{ edl, x, y, z, desc }`), and calls `spawnGoldAtTransform(posX, posY, posZ)`.
- `spawnGoldAtTransform` / `createGold` - `ctg/ctg.server.gold.lua:L118-L162`
  - Calls `clearGoldCarrier()`, `removeOldGold()`, creates arrow marker + invisible checkpoint `goldSpawnMarker`, reuses or creates `activeGoldObject` (model `1212`, scale `8.0`, collisions disabled), broadcasts `onClientSetGoldElement`, and calls `refreshAllBlips()`.
- `onResourceStart` handler - `ctg/ctg.server.gold.lua:L301-L308`
  - Kills `spawnTimer` and `countDownTimer` if truthy (note: does not use `isTimer`).

### Hideout & Blips
- `spawnNewHideout` / `removeOldHideout` - `ctg/ctg.server.hideout.lua:L37-L72`
  - Creates/destroys team hideout markers and updates team hideout data via `setTeamHideoutObj(team, nil)`. Calls `refreshAllBlips()`.
- `refreshAllBlips` - `ctg/ctg.server.blips.lua:L1-L83`
  - Destroys all `"blip"` elements and recreates player blips plus either the `lastGoldSpawn` blip (when no carrier) or team hideout blips (when there is a carrier).

### Player Gathering & Spawning
- `gatherPlayersAt(x, y, z, radius, countdownSeconds)` - `ctg/server/gather.players.lua:L19-L30`
  - Splits players via `playersToGatherAndNot(x, y, z, radius)` (only players farther than `radius` are gathered).
  - Calls `preparePlayersForGathering`, which calls `fadeCamera(player, false, 0.5)` and `countDownTextForPlayer(countdownSeconds, player, GATHER_WARNING_TEXT_ID, "Telepor to starting area in", ...)`.
  - Schedules `teleportPlayers` after `countdownSeconds * 1000` ms.
- `teleportPlayers` - `ctg/server/gather.players.lua:L50-L90`
  - Re-evaluates `playersToGather` outside `radius`.
  - Fetches quadtree locations via `getLocations(position.x, position.y, position.z, 100)` and rotates/distributes players across different locations via `getRotatedLocationsOrOther(...)`.
  - Calls `setElementPosition(vehicle, location.x, location.y, location.z + 2)` and `setElementRotation(vehicle, location.rx, location.ry, location.rz)` if `vehicle` exists, then calls `fadeCamera(player, true, 0.5)`. Does not create a vehicle if a player has none, does not activate ghosting, does not freeze/lock vehicles, and does not zero velocity.
  - Note: calls `plotAllPositions2(locationsToUse)` which creates white debug blips (`L92-L112`).
- `spawnAt` - `ctg/ctg.server.main.lua:L100-L110`
  - Creates a vehicle at `(posX, posY, posZ + 2)` with `model or getCurrentVehicle()`, calls `spawnPlayer(player, 0, 0, 0, 0, 285)`, and after a `50` ms timer calls `warpPedIntoVehicle`, `fadeCamera(player, true)`, `setCameraTarget(player, player)`, and `makePlayerGhost(player, 2, true, false)`.
- `exitVehicle` - `ctg/ctg.server.main.lua:L28-L31`
  - Cancels `onVehicleStartExit` to enforce strict vehicle confinement.
- `playerDied` / `playerWastedMain` - `ctg/ctg.server.main.lua:L368-L405`
  - Drops gold if carrier died; after `4000` ms, if still dead, spawns at closest spawn point. Does not directly handle round-transition state.

### Vehicles
- `nextVehicle` / `setVehicleForAll` / `setVehicleForPlayer` - `ctg/ctg.server.vehicles.lua:L149-L190`
  - Picks a new random model based on category quotas in `getConst()`, displays `"New vehicle is ..."` text, and updates model, team color, and upgrades on each player's occupied vehicle (skipping players in `playersToKeepTheirVehicle`).
  - If a player has no occupied vehicle (e.g., destroyed during Orbital Strike), `setVehicleForPlayer` does nothing (`if theVehicle then`).
- `cleanStuffInWorld` - `ctg/server/cleaner.server.lua:L1-L12`
  - Runs every `10000` ms and destroys any vehicle without a driver (`not getVehicleOccupant(v)`).

### Ghosting System
- `makePlayerGhost(player, seconds, safeCheck, invisible)` - `ctg/server/ghost.server.lua:L68-L92`
  - Stores `{ seconds, safeCheck, invisible, timer }` in module-local `ghosts[player]`.
  - If already a ghost, kills the old timer and extends it without re-triggering the client event.
  - Otherwise broadcasts `makeGhostFromServer` to `root` with `(player, invisible)`.
- `timerOutGhost(player)` - `ctg/server/ghost.server.lua:L41-L55`
  - If `record.safeCheck` is true, checks `checkSafeFromCollision(player)`. If another player's vehicle is within `myRadius + otherRadius`, retries after `0.8–1.2` seconds (`math.random(8, 12) / 10`). Otherwise calls `unmakePlayerGhost(player)`.
- `unmakePlayerGhost(player)` - `ctg/server/ghost.server.lua:L57-L66`
  - Kills timer, clears `ghosts[player]`, broadcasts `unmakeGhostFromServer` to `root` with `(player)`.
- `checkSafeFromCollision(player)` - `ctg/server/ghost.server.lua:L17-L39`
  - Checks 3D distance against every other player's occupied vehicle using `getVehicleSizeData(vehicle)` radii.
- `onPlayerJoin` - `ctg/server/ghost.server.lua:L102-L109`
  - Broadcasts `makeGhostFromServer` to `root` for every currently ghosted player so the joining player receives their state.
- Note: `ctg/server/ghost.server.lua` has no `onPlayerQuit` cleanup for `ghosts[player]` or its timer, and no `onResourceStop` cleanup.

### Texts & Countdown Helpers
- `ctg/ctg.server.texts.lua:L1-L132`
  - Wraps `exports.easytext` (`displayMessageForPlayer` / `clearMessageForPlayer`).
  - `countDownTextForAll` (`L62-L70`) and `countDownTextForPlayer` (`L94-L102`) both write to a single shared global `countDownTimer` variable and pass an undefined variable `powX` instead of `posX` (`L67`, `L99`).
  - `countDownTextForAll` decrements `currentCountDown` before displaying, so for `countStart = 3` it displays `2s`, `1s` (skipping `3s` and `0`).
  - `showTextGoldDelivered` (`L40-L43`) displays `"<name> delivered the gold!"` for `getConst().presentGoldDeliveredTime * 1000` ms (`7000` ms by default).

### Other Systems Touching Freeze / Controls / Victory Guard
- `ctg/server/respawn_manager.lua:L48-L88`: freezes/unfreezes vehicle, zeroes velocity, toggles all controls (`false, true, false` then `true, true, true`), and calls `makePlayerGhost(client, 2, true, false)`.
- `ctg/server/super_catchup_manager.lua:L24-L43`: same pattern with `makePlayerGhost(client, 1, true, false)`.
- `ctg/server/collision.lua:L47-L50`: guards `collisisionWithPlayer` with `if isVictorySequenceActiveFunc and isVictorySequenceActiveFunc() then return end`.
- `ctg/ctg.server.goldcarrier.lua:L176-L178`: guards `onRequestGoldSteal` with `if isVictorySequenceActiveFunc and isVictorySequenceActiveFunc() then return end`.
- `ctg/server/powers.controller.lua:L22-L38`: `resetPowerStatesForAllPlayers` ends active powers and resets states to `READY`/`WAITING`; does not check a round-freeze lock.

## Client-Side Logic, UI & Visuals

### Victory Sequence Client
- `onClientVictorySequenceStart` - `ctg/client/victory.client.lua:L113-L140`
  - Sets `isVictoryActive = true`, records `victoryWinner`, `victorySequenceId`, `victoryDuration`, `victoryStartTime`, `enemyVehicles`.
  - Calls `setPlayerHudComponentVisible("all", false)`.
  - For sequence `1`, creates `desat.fx` shader and screen source and adds `renderDesat` to `onClientHUDRender`.
  - Adds `updateVictoryCamera` to `onClientPreRender` and `renderVictoryTitle` to `onClientHUDRender`.
  - Sets a client-side `setTimer(stopVictorySequence, duration, 1)` to end visuals locally after `duration`.
- `stopVictorySequence` - `ctg/client/victory.client.lua:L149-L159`
  - Removes render handlers, restores `setPlayerHudComponentVisible("all", true)`, and calls `setCameraTarget(localPlayer)`.
  - Note: does not destroy `desatShader` or the screen source created in `onClientVictorySequenceStart` (line `130`).
- Debug keybinds `5`–`9` (`ctg/client/victory.client.lua:L162-L167`): trigger `requestVictorySequence` on server.

### Ghost Client
- `onMakeGhostFromServer` - `ctg/client/ghost.client.lua:L51-L64`
  - Tracks ghost state in `ghosts[player]`. Calls `makeMeGhostForMyself` (sets alpha `150` and disables collisions with all other players' occupied vehicles) or `makeOtherPlayerGhostForMe` (sets alpha `150` or `0` if invisible, hides lights/nametag if invisible, and disables collision with `localPlayer`'s occupied vehicle).
  - Note: if `vehicle` is `nil` or `false` when the event arrives, `setElementAlpha`/`setElementCollidableWith` will be called with `false`/`nil`.
- `onUnmakeGhostFromServer` - `ctg/client/ghost.client.lua:L93-L106`
  - Restores alpha `255`, lights/nametag, and re-enables collisions for non-ghost vehicles.
- `onClientVehicleEnter` - `ctg/client/ghost.client.lua:L108-L124`
  - Re-applies ghost alpha and collision-disable flags when a ghosted player enters a vehicle.

### Other Client Fades & Controls
- `ctg/ctg.client.collision.lua:L71-L100`: uses `toggleAllControls` and `fadeCamera` (`1.0` s) during rewind respawn.
- `ctg/client/super_catchup_sequence.lua:L25-L29`: uses `fadeCamera` (`1.0` s) during super catch-up.

## Shared Modules, Data & Events

### Config (`ctg/ctg.server.properties.lua`)
Stored in `resourceRoot` elementData `"props"` (`L202`), read via `getConst()` (`L204-L206`). Relevant `consts` keys (`L3-L46`):
- `victorySequenceDuration = 5000` (`L7`)
- `victoryCameraOrbitSpeed = 0.5` (`L8`)
- `victoryQuotas = { matrix = 0, bulletTime = 1, shockwave = 0, orbital = 0, getaway = 0 }` (`L9-L15`)
- `goldSpawnTime = 5` (`L17`)
- `gatherTime = 20` (`L18`)
- `presentGoldDeliveredTime = 7` (`L27`)
- `goldSpawnDistance = 1200`, `goldSpawnSafeDistance = 300`, `goldSpawnMinDistance = 300` (`L4-L6`)

### Shared Helpers
- `ctg/shared/ghost.shared.lua:L4-L10`: `getVehicleBoundingBoxData(vehicle)` reading `"VEHICLE_BOUNDING_BOX_KEY"` elementData (defaults to `7`).
- `ctg/data/hideout.shared.lua:L1-L22` & `ctg/data/hideout.server.lua:L1-L4`: `"HIDEOUT_DATA_KEY"` elementData and `cachedHideouts` table.

### Relevant Custom Events
- Server-only: `onServerVictorySequenceStart` (`victory.manager.lua:L7`, registered but not triggered), `onVictorySequenceFinished` (`ctg.server.main.lua:L315`, triggered by `victory.manager.lua:L136`).
- Client → Server: `requestVictorySequence` (`victory.manager.lua:L139`), `forceNextRoundFromClient` (`ctg.server.main.lua:L324`).
- Server → Client: `onClientVictorySequenceStart` (`victory.client.lua:L113`), `makeGhostFromServer` (`client/events.lua:L4`), `unmakeGhostFromServer` (`client/events.lua:L5`), `goldCarrierCleared` (`client/events.lua:L3`), `onClientSetGoldElement` (`ctg.server.gold.lua:L155`).

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- `ctg/meta.xml` script load order relevant to this task:
  - `client/events.lua` (`L30`) registers client events early (`makeGhostFromServer`, `unmakeGhostFromServer`, `goldCarrierCleared`).
  - `client/victory.client.lua` (`L37`)
  - `server/persistence.lua` (`L39`)
  - `server/victory.manager.lua` (`L40`)
  - `data/hideout.shared.lua` / `data/hideout.server.lua` (`L47-L49`)
  - `ctg.server.properties.lua` (`L51-L52`, both server and client)
  - `ctg.server.texts.lua` (`L53`)
  - `ctg.server.blips.lua` (`L63`)
  - `ctg.server.hideout.lua` (`L65`)
  - `ctg.server.main.lua` (`L66`)
  - `ctg.server.vehicles.lua` (`L67`)
  - `server/ghost.server.lua` (`L103`)
  - `server/gather.players.lua` (`L111`)
  - `server/respawn_manager.lua` (`L116`)
  - `server/cleaner.server.lua` (`L117`)
  - `client/ghost.client.lua` (`L127`)
  - `shared/ghost.shared.lua` (`L137-L138`)
  - `ctg.server.gold.lua` (`L142`)
  - `ctg.server.goldcarrier.lua` (`L143`)
- Assets: `desat.fx` registered at `ctg/meta.xml:L22`.
- Map elements loaded in `startGameMap` (`ctg/ctg.server.main.lua:L207-L220`): `playerSpawnPoint`, `goldSpawnPoint`, `hideout`, `maparea`.

## Edge Cases & Current Lifecycle Handling
- **Player Join:**
  - `ctg/ctg.server.main.lua:L240-L253`: restores saved state from `persistence.lua` if present, otherwise calls `spawn(source, false)`. Does not check whether a round transition or countdown is currently in progress.
  - `ctg/server/ghost.server.lua:L102-L109`: re-broadcasts `makeGhostFromServer` for all active ghosts when any player joins.
- **Player Quit:**
  - `ctg/server/persistence.lua:L47-L49`: saves player score, team, position, rotation, and vehicle model at high priority on `onPlayerQuit`.
  - `ctg/ctg.server.main.lua:L447-L460`: if quitting player is gold carrier, removes hideout, spawns gold at their vehicle position, destroys vehicle, and clears `goldCarrier`.
  - `ctg/server/ghost.server.lua`: does not clean up `ghosts[source]` or kill its timer on `onPlayerQuit`.
- **Destroyed / Missing Vehicle (e.g., Orbital Strike):**
  - Sequence `4` in `ctg/server/victory.manager.lua:L93-L99` calls `blowVehicle(veh)` on enemy vehicles.
  - `ctg/server/gather.players.lua:L77-L84` and `ctg/ctg.server.vehicles.lua:L166-L176` both skip players without an occupied vehicle (`if vehicle then`).
  - `ctg/ctg.server.main.lua:L379-L386` has a `4000` ms delayed fallback spawn if a player is still dead.
  - `ctg/server/cleaner.server.lua:L1-L12` destroys unoccupied vehicles every `10000` ms.
- **Single Player:**
  - `startVictorySequence` and `getVehicleBoundingBox` handle empty `enemyVehicles` safely.
  - `gatherPlayersAt` returns early only if `#players == 0`.
  - `spawnGoldAtTransform` and `ghost.server.lua` handle 1 player (`checkSafeFromCollision` returns `true` immediately).
- **Resource Restart / Stop:**
  - `ctg/ctg.server.gold.lua:L301-L308` attempts to kill `spawnTimer` and `countDownTimer` on `onResourceStart`.
  - `ctg/server/victory.manager.lua` does not store or kill its `2000` ms orbital strike timer or `victorySequenceDuration` cleanup timer on `onResourceStop`.
  - `ctg/server/gather.players.lua` does not store or kill its `teleportPlayers` timer on `onResourceStop`.
  - `ctg/client/victory.client.lua` does not reset `fadeCamera` or clean up `desatShader` / active handlers on `onClientResourceStop`.
- **Global `countDownTimer` & `powX` typo:**
  - `ctg/ctg.server.texts.lua:L64,L96` both overwrite the same global `countDownTimer` and pass `powX` (undefined, `nil`) instead of `posX` (`L67`, `L99`).
