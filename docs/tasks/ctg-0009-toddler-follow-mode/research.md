# Research: Toddler Follow Mode (`ctg-0009-toddler-follow-mode`)

## Summary
The Capture the Gold (`ctg`) resource currently has no follow/replay mode, no per-player follow target `elementData` key, and no client-side vehicle path playback controller. Players are strictly confined to vehicles (`onVehicleStartExit` is cancelled server-side). Existing patterns in the repository cover:
- Per-player admin toggles/settings synced via `elementData` (`isInvulnerable`, `headStartPercent`) and edited from the DGS Admin Panel (`F6`).
- Client-side per-pair vehicle collision disabling via `setElementCollidableWith` (used by the ghosting system).
- Client-side control disabling via `toggleAllControls` (used during vehicle repair/respawn).
- Client-side transform sampling (`ctg/client/location.client.lua` and unused `ctg/ctg.client.lastpositions.lua`).

There is no existing continuous per-frame server-to-client transform streaming mechanism. On the toddler player's client, reading a target player's vehicle via `getPedOccupiedVehicle(targetPlayer)` and `getElementPosition`/`getElementRotation` works directly while the target vehicle is streamed in on that client (MTA:SA element streaming). When a vehicle is streamed out on a client (distant or unloaded), its client-side position/rotation is not updated live from the server until streamed back in.

## Architecture & Components Involved
- **Components touched (existing areas):**
  - Server: `ctg/server/admin.control.lua`, `ctg/ctg.server.main.lua`, `ctg/server/ghost.server.lua`, `ctg/server/invulnerable_manager.lua`, `ctg/server/head_start_manager.lua`, `ctg/server/persistence.lua`, `ctg/server/cleaner.server.lua`, `ctg/ctg.server.vehicles.lua`
  - Client: `ctg/client/admin_dgs.lua`, `ctg/client/ghost.client.lua`, `ctg/ctg.client.collision.lua`, `ctg/client/location.client.lua`, `ctg/ctg.client.lastpositions.lua`, `ctg/client/super_catchup_sequence.lua`
  - Shared / Data: `ctg/data/invulnerable.shared.lua`, `ctg/data/head_start.shared.lua`, `ctg/shared/ghost.shared.lua`
  - Meta: `ctg/meta.xml`
- **External resources involved:** `dgs` (used by `ctg/client/admin_dgs.lua` via `exports.dgs`). `scoreboard`, `votemanager`, and `easytext` are included in `ctg/meta.xml` but unrelated to admin toggling or vehicle following.

## Server-Side Logic
- **Admin Control Events & Permission Check** — `ctg/server/admin.control.lua:L1-L12`, `L271-L347`
  - Custom admin events are registered with `addEvent(..., true)` at `L2-L11`.
  - `isAuthorizedAdmin(player)` (`L271-L285`) checks membership in the `"Admin"` ACL group or `hasObjectPermissionTo(player, "command.ban", false)`.
  - `adminSetGoldStealMode` (`L287-L309`) checks `isAuthorizedAdmin(client)` before modifying state.
  - `adminTogglePlayerInvulnerable` (`L311-L326`) and `adminSetPlayerHeadStart` (`L328-L347`) validate that `targetPlayer` is a player element, but do not call `isAuthorizedAdmin(client)`.
  - `adminTeleportPlayerToPlayer` (`L137-L152`) resolves `target` and `dest` by `getPlayerFromName` and triggers `startSuperCatchupSequence` on `target`.
  - `fixPlayer(targetPlayer)` (`L92-L125`) destroys the player's current vehicle and calls `spawn(targetPlayer, false)` (causing a vehicle element change for that player).
- **Strict Vehicle Confinement & Spawning** — `ctg/ctg.server.main.lua:L27-L31`, `L96-L106`, `L460-L473`
  - `exitVehicle` (`L27-L31`) cancels `onVehicleStartExit` for all players.
  - `spawnAt(player, posX, posY, posZ, rotX, rotY, rotZ, model)` (`L96-L106`) creates a new vehicle, calls `spawnPlayer(player, 0, 0, 0, 0, 285)`, and after a 50ms timer calls `warpPedIntoVehicle(player, vehicle)`, resets camera target, and calls `makePlayerGhost(player, 2, true, false)`.
  - `quitPlayer` (`L460-L473`) drops gold if the quitting player is the carrier and destroys their occupied vehicle on `onPlayerQuit`.
- **Vehicle Model Switching** — `ctg/ctg.server.vehicles.lua:L146-L157`
  - `setVehicleForPlayer(player, model, reason)` updates the existing vehicle's model in place via `setElementModel(theVehicle, model)` rather than destroying/recreating it.
- **Orphan Vehicle Cleanup** — `ctg/server/cleaner.server.lua:L1-L12`
  - Every 10 seconds (`setTimer(cleanStuffInWorld, 10000, 0)`), destroys any vehicle with no occupant (`not getVehicleOccupant(v)`).
- **Per-Player Admin Manager Patterns**
  - `ctg/server/invulnerable_manager.lua:L1-L138`: Maintains a server table (`invulnerablePlayers`), syncs boolean `isInvulnerable` via `setElementData`, listens to `onPlayerVehicleEnter`, `onPlayerJoin`, `onPlayerQuit`, and cleans up timers/element data on `onResourceStop`.
  - `ctg/server/head_start_manager.lua:L1-L157`: Maintains server tables (`headStartPercents`, `headStartAccumulators`), syncs integer `headStartPercent` via `setElementData`, cleans up on `onPlayerJoin`, `onPlayerQuit`, and `onResourceStop`.
- **Ghosting Server Manager** — `ctg/server/ghost.server.lua:L1-L129`
  - Tracks ghost state in `ghosts[player]` and broadcasts `makeGhostFromServer` / `unmakeGhostFromServer` to all clients (`getRootElement()`). Re-sends active ghosts on `onPlayerJoin` (`L103-L110`) and cleans up timers on `onPlayerQuit` (`L112-L120`) and `onResourceStop` (`L122-L129`).
- **Player State Persistence** — `ctg/server/persistence.lua:L1-L49`
  - Saves `score`, `teamName`, `pos`, `rot`, `model`, and `tick` by player serial on `onPlayerQuit` (`high` priority). Does not store admin toggles or follow modes.

## Client-Side Logic, UI & Visuals
- **Admin DGS Panel** — `ctg/client/admin_dgs.lua:L1-L462`
  - Uses `local DGS = exports.dgs` (`L2`) and is toggled via `F6` (`L444`).
  - Creates a `500x700` window (`L222-L224`) with 5 tabs: `Players`, `Gold`, `Momentum`, `Game State`, `Temp Powers`.
  - `Players` tab (`L237-L344`) contains:
    - `playerList` grid list (`L238-L242`) with columns: `Player` (0.42), `Power` (0.18), `Invuln` (0.18), `Head Start` (0.22).
    - Buttons/controls below the grid list stacked down to `y = height - 165` (`L244-L327`): Toggle Super Catchup, Set Score, Fix & Respawn Player, Toggle Invulnerable, Teleport `destCombo` + button, Head Start `%` edit + button, Global HS Gold Dist `%` edits + button.
  - `updatePlayerList()` (`L89-L108`) repopulates both `playerList` and `destCombo` from `getElementsByType("player")`.
  - `onClientElementDataChange` on `root` (`L158-L162`) automatically refreshes `playerList` when `isInvulnerable`, `hasSuperCatchup`, or `headStartPercent` changes.
  - `closeAdminWindow()` (`L200-L216`) resets window/element references, hides cursor, and calls `guiSetInputEnabled(false)`.
  - `onClientResourceStop` (`L446-L450`) calls `guiSetInputEnabled(false)` if `adminWindow` is open.
- **Client-Side Collision Disabling (Ghost Pattern)** — `ctg/client/ghost.client.lua:L1-L128`
  - Uses `setElementCollidableWith(vehicle, otherVehicle, false)` when enabling ghosting (`L25-L31` for local player vs all other players; `L49-L52` for another player vs local player).
  - Restores collisions with `setElementCollidableWith(vehicle, otherVehicle, true)` when unmaking ghost (`L74-L81`, `L92-L95`), skipping players who are still ghosts (`L77`).
  - Re-applies collision disabling on `onClientVehicleEnter` (`L111-L128`).
  - Because `spawnAt` calls `makePlayerGhost(player, 2, true, false)` (`ctg/ctg.server.main.lua:L104`), ghosting also toggles `setElementCollidableWith` for 2+ seconds after every spawn/respawn.
- **Client Collision, Controls & Repair** — `ctg/ctg.client.collision.lua:L1-L180`
  - `onCollision` (`L35-L48`) listens to `onClientVehicleCollision` and triggers `onCollisionWithPlayer` on the server when `localPlayer` is the gold carrier and hits another player's vehicle.
  - `paralyzeAndRepairCar` (`L62-L128`) uses `toggleAllControls(false, true, false)` / `toggleAllControls(true, true, true)` in its fallback path (`L71`, `L80`).
  - Manual repair (`manualRepair`) is bound to key `"R"` (`up`) on client (`L140-L162`).
- **Existing Transform Recording (Client)**
  - `ctg/client/location.client.lua:L1-L235`: Runs `saveLocationsForAllPlayers()` every 500ms (`L181`). It records `{x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz, timestamp, speedMet, player}` for all players only when all 4 wheels are on the ground (`L64-L66`) and outside `minDistance = 5` (`L68-L71`). Only `localPlayer`'s samples are pushed to `locations` (`L38`). Also handles `reportLastTransform` and `reportLastTransformTimeAgo` events.
  - `ctg/ctg.client.lastpositions.lua:L1-L35`: Defines a 5-entry `transforms` table and `storeTransform()`, with its timer (`--setTimer(storeTransform, 3000, 0)`) commented out. Currently inactive.
- **Client-Side Vehicle Sequence** — `ctg/client/super_catchup_sequence.lua:L1-L82`
  - Receives `startSuperCatchupSequence(leader)` from server, targets camera at `leader`, reads the leader's occupied vehicle position/rotation/velocity on the client (`L51-L55`), and triggers `onSuperCatchupTeleport` / `onSuperCatchupRelease` on the server.

## Shared Modules, Data & Events
- **Shared ElementData Helper Pattern**
  - `ctg/data/invulnerable.shared.lua:L1-L17`: Defines `PLAYER_INVULNERABLE_DATA_KEY = "isInvulnerable"`, `getPlayerInvulnerableDataKey()`, `isPlayerInvulnerable(player)`, `isVehicleUpsideDown(vehicle)`.
  - `ctg/data/head_start.shared.lua:L1-L27`: Defines `PLAYER_HEAD_START_DATA_KEY = "headStartPercent"`, `getPlayerHeadStartDataKey()`, `clampHeadStartPercent(value)`, `getPlayerHeadStartPercent(player)`.
  - `ctg/shared/ghost.shared.lua:L1-L10`: Defines `VEHICLE_BOUNDING_BOX_KEY` and `getVehicleBoundingBoxData(vehicle)`.
- **Relevant Existing Events**
  - Server-bound admin events (`ctg/server/admin.control.lua:L2-L11`): `fromClientSetPlayerMoney`, `fromClientSetPlayerScore`, `fromClientSetPlayerRank`, `savePropsFromServer`, `adminSetGoldStealMode`, `adminTogglePlayerInvulnerable`, `adminSetPlayerHeadStart`, `adminSetHeadStartDistanceRange`, `adminSetStealShieldSeconds`, `adminSetHandicapMinPercentages`.
  - Ghost events (`ctg/server/ghost.server.lua`, `ctg/client/ghost.client.lua`): `makeGhostFromServer`, `unmakeGhostFromServer`.
  - Collision event (`ctg/ctg.client.collision.lua:L43`): `onCollisionWithPlayer`.
  - Respawn/teleport events (`ctg/ctg.client.collision.lua:L103,L124`, `ctg/client/super_catchup_sequence.lua:L56,L77`): `onRespawnOnDamageTeleport`, `onRespawnOnDamageRelease`, `onSuperCatchupTeleport`, `onSuperCatchupRelease`.

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- `ctg/meta.xml:L1-L172`:
  - `min_mta_version server="1.5.3" client="1.5.3"` (`L169`).
  - Shared `data/*.shared.lua` scripts are registered twice (once without `type` for server, once with `type="client"` for client), e.g., `L36-L39` (`invulnerable.shared.lua`, `head_start.shared.lua`).
  - `server/admin.control.lua` is loaded at `L104`.
  - `server/ghost.server.lua` at `L105`, `server/invulnerable_manager.lua` at `L120`, `server/head_start_manager.lua` at `L121`.
  - `client/admin_dgs.lua` at `L131`, `client/ghost.client.lua` at `L133`, `client/location.client.lua` at `L134`.
  - `ctg.client.collision.lua` at `L164`, `ctg.client.lastpositions.lua` at `L165`.
  - No map elements or EDF definitions are specific to player following.

## Edge Cases & Current Lifecycle Handling
- **Player Disconnect (`onPlayerQuit`)**:
  - `ctg/ctg.server.main.lua:L460-L473` destroys the quitting player's occupied vehicle.
  - `ctg/server/invulnerable_manager.lua:L113-L117` and `ctg/server/head_start_manager.lua:L143-L146` clear their per-player tracking tables.
  - `ctg/server/ghost.server.lua:L112-L120` kills any active ghost timer and removes the player from `ghosts`.
- **Player Join (`onPlayerJoin`)**:
  - `ctg/server/invulnerable_manager.lua:L109-L111` sets `isInvulnerable` to `false`.
  - `ctg/server/head_start_manager.lua:L137-L141` clears tables and sets `headStartPercent` to `0`.
  - `ctg/server/ghost.server.lua:L103-L110` syncs existing ghosts to joining clients.
- **Vehicle Respawn / Destruction / Replacement**:
  - `spawnAt` (`ctg/ctg.server.main.lua:L96-L106`) creates a new vehicle element and warps the player in after 50ms, triggering a 2-second ghost state.
  - `fixPlayer` (`ctg/server/admin.control.lua:L92-L125`) destroys the old vehicle and calls `spawn(targetPlayer, false)`.
  - `setVehicleForPlayer` (`ctg/ctg.server.vehicles.lua:L146-L157`) mutates the existing vehicle's model in place.
  - `cleanStuffInWorld` (`ctg/server/cleaner.server.lua:L1-L12`) destroys unoccupied vehicles every 10s.
- **Ghosting Interaction with `setElementCollidableWith`**:
  - `ctg/client/ghost.client.lua:L74-L81` and `L92-L95` call `setElementCollidableWith(vehicle, otherVehicle, true)` whenever a ghost state ends (checking only `isPlayerGhost`), which would re-enable collisions even if another system had disabled them for the same vehicle pair.
- **Resource Stop (`onResourceStop`)**:
  - `ctg/server/invulnerable_manager.lua:L119-L138` clears timers, resets `setVehicleDamageProof(vehicle, false)`, and resets `elementData`.
  - `ctg/server/head_start_manager.lua:L148-L157` resets `elementData` and clears tables.
  - `ctg/server/ghost.server.lua:L122-L129` clears ghost timers and tables.
  - `ctg/client/admin_dgs.lua:L446-L450` calls `guiSetInputEnabled(false)` if the window is open.
- **Client-Only Execution & MTA:SA Behavior Notes (Factual)**:
  - On the toddler player's client, `setElementPosition`, `setElementRotation`, `setElementVelocity`, and `setElementCollidableWith` are all standard client-side MTA:SA functions (supported on `1.5.3+`).
  - `setElementCollidableWith` is client-local unless applied on all clients observing the collision; applying it on the toddler's client prevents the toddler's own sync/physics from colliding with the followed vehicle, while the followed player's client would still collide unless also disabled on that client (or on all clients via shared `elementData`).
  - When a vehicle is moved via `setElementPosition` / `setElementRotation` every frame on the driver's client (the toddler is the syncer of their own occupied vehicle), MTA:SA automatically syncs that vehicle's transform to the server and other clients without custom `triggerServerEvent` calls.
  - MTA:SA streams out vehicles that are far from the local player; while the followed vehicle is streamed out on the toddler's client, its element position on the toddler's client is not live-updated by MTA:SA sync.
