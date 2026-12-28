# Research: Fallback Nearby Saved Location on Respawn (`ctg-0005`)

## Summary
The current damage/manual respawn ("rewind") system is split between client-side trigger/location lookup (`ctg/ctg.client.collision.lua` and `ctg/client/location.client.lua`) and server-side teleport/freeze/release handling (`ctg/server/respawn_manager.lua`). When a player dies (`onClientPlayerWasted`) or presses `R` (`manualRepair`), the client selects a historical grounded location from ~2 seconds ago (`findLocationClosestToTimeAgo(2)`) and the most recent grounded location (`findLocationClosestToTimeAgo(0)`), fades the camera out for 1 second, triggers `onRespawnOnDamageTeleport` on the server, displays a 2-second countdown (`2`, `1`), and triggers `onRespawnOnDamageRelease` to unfreeze the vehicle and restore its stored velocity/angular velocity.

The server currently performs no repeat-location tracking and no distance check between the rewind location and the player's last grounded location. Meanwhile, the server maintains a spatial quadtree and flat list of saved player locations in `ctg/shared/location.repo.lua`, populated from `locations.json` on map start (`startGameMap` -> `mapChanged` -> `readLocationsFromJsonFile`) and incrementally updated from clients via `locationFromClient` (`ctg/server/location.db.lua`).

## Architecture & Components Involved
- Components touched: Server / Client / Shared / Data / `meta.xml`
- External resources involved: None directly in the respawn path (`dgs`, `scoreboard`, `easytext`, `votemanager` are included globally in `ctg/meta.xml`).
- Related docs: `feature-respawn-on-damage.md`

## Server-Side Logic
- **Respawn Manager** - `ctg/server/respawn_manager.lua:L1-L98`
  - Module state tables (`L1-L3`): `storedVelocity = {}`, `storedAngularVelocity = {}`, `isRewinding = {}`.
  - `onRespawnOnDamageTeleport` handler (`L5-L62`):
    - Parameters: `(x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz, gx, gy, gz)`.
    - Marks `isRewinding[client] = true` and `setElementData(client, "isRewinding", true)` (`L7-L8`).
    - If `client == getGoldCarrier()`, drops gold at `gx or px, gy or py, gz or pz`, calls `clearGoldCarrier()`, `spawnGoldAtTransform(sx, sy, sz)`, `refreshAllBlips()`, and sets `blockGoldPickup` element data to `true` for 1500ms (`L11-L28`).
    - Gets occupied vehicle; if missing/invalid, creates a new vehicle with `getCurrentVehicle and getCurrentVehicle() or 415` at `(x, y, z + 1)` (`L30-L35`).
    - If `isPedDead(client)`, calls `spawnPlayer(client, x, y, z + 1, rz, ...)` (`L38-L40`).
    - Warps ped into vehicle, sets position to `(x, y, z + 1)`, rotation to `(rx, ry, rz)`, zeroes velocity and angular velocity, calls `setElementFrozen(vehicle, true)`, `fixVehicle(vehicle)`, and `setVehicleDamageProof(vehicle, true)` (`L42-L51`).
    - Stores `storedVelocity[client] = {vx, vy, vz}` and `storedAngularVelocity[client] = {avx, avy, avz}` (`L53-L54`).
    - Disables player controls via `toggleAllControls(client, false, true, false)` (`L56`).
    - Calls `makePlayerGhost(client, 2, true, false)` if defined (`L59-L61`).
    - Does not track previous respawn locations and does not check distance against `(gx, gy, gz)` or query `getLocations(...)`.
  - `onRespawnOnDamageRelease` handler (`L64-L89`):
    - Unfreezes vehicle (`setElementFrozen(vehicle, false)`).
    - Clears `setVehicleDamageProof(vehicle, false)` if `not isPlayerInvulnerable(client)` (`L69-L71`).
    - Restores and clears `storedVelocity[client]` and `storedAngularVelocity[client]` (`L73-L83`).
    - Re-enables controls (`toggleAllControls(client, true, true, true)`) and clears `isRewinding[client]` and element data `"isRewinding"` (`L86-L88`).
  - `onPlayerJoin` (`L91-L94`): Initializes `isRewinding` element data and table entry to `false`.
  - `onPlayerQuit` (`L96-L98`): Sets `isRewinding[source] = nil`. Does not explicitly clear `storedVelocity[source]` or `storedAngularVelocity[source]`.
- **Saved Location Ingestion** - `ctg/server/location.db.lua:L72-L110`
  - `locationFromClient` event handler (`L72-L92`): Accepts an array of compact arrays `{x, y, z, rx, ry, rz, speedMet}` from clients, converts each to a table (note: assigns index `[4]` to `ry` and index `[5]` to `rx` at `L79-L80`), and calls `addLocation(location)` and `addPlotPoint(location)`.
  - `onResourceStart` (`L95-L103`): Calls `clearLocations()` and clears `blips`.
  - `onResourceStop` (`L105-L110`): Calls `destroyOldBlips()`.
- **Main Server Respawn / Map Load / Spawn Helpers** - `ctg/ctg.server.main.lua`
  - `spawnAtSpawnpoint` (`L76-L98`): Existing pattern for querying nearby saved locations from the server quadtree. Starts at `radius = 20`, loops calling `getLocations(posX, posY, posZ, radius)` incrementing `radius` by `10` until `#locations > 0` (when `#allLocations > 0`), then picks coordinates via `getRandomRotatedLocationOrOther(locations, 1)`.
  - `startGameMap` (`L207-L219`): On `onGamemodeMapStart`, parses map elements and calls `mapChanged(respawnAfterMapFinished)` (`L215`), which loads `locations.json` on the server.
  - `playerDied` (`L398-L417`): Drops gold if carrier, skips immediate spawn so rewind handles it, and schedules a 4000ms safety timer that spawns the dead player at the closest `spawnPoints` EDL element if `isPedDead(p)` and not in round transition.
  - `onRepairCar` (`L419-L427`): Fallback event used when the client finds no location for rewind; if player is dead, spawns at closest `spawnPoints` EDL element.
- **Other Server Usages of `getLocations` and `isRewinding`**
  - `ctg/ctg.server.gold.lua:L33-L55`: `respawnGoldRandomNearby()` calls `getLocations(x, y, z, 100)` and picks a random element.
  - `ctg/server/gather.players.lua:L66-L70`: `teleportPlayers()` calls `getLocations(position.x, position.y, position.z, 100)` and passes the result to `getRotatedLocationsOrOther(allLocations, #playersToGather, true)`.
  - `ctg/server/invulnerable_manager.lua:L21, L94`: Checks `getElementData(player, "isRewinding")` to suppress upside-down auto-kill and avoid unsetting `damageProof` during a rewind.

## Client-Side Logic, UI & Visuals
- **Collision, Damage & Rewind Trigger** - `ctg/ctg.client.collision.lua:L59-L180`
  - `isRespawning` local guard (`L59, L63-L64`).
  - `paralyzeAndRepairCar(vehicle, isManual)` (`L62-L129`):
    - Shared entry point for both death (`onClientPlayerWasted` at `L131-L133`) and manual flip/repair (`manualRepair` bound to `"R"` `"up"` at `L135-L147`).
    - Calls `location = findLocationClosestToTimeAgo(2)` (`L66`) and `goldLocation = findLocationClosestToTimeAgo(0)` (`L67`).
    - If `not location` (`L69-L87`): Runs legacy in-place repair fallback (disables controls, sets damage proof, `fixVehicle`, `flipIfNeeded`, triggers `clientText` `"showRepairingCar"` and `repairCar`, re-enables controls after `getConst().repairTime * 1000` ms).
    - Otherwise (`L89-L128`):
      - Calls `fadeCamera(false, 1.0)` (`L89`).
      - If `not isManual`, draws `"Your vehicle was too damaged! Respawning..."` for 1000ms (`L91-L97`).
      - After 1000ms (`L99-L128`): calls `fadeCamera(true, 1.0)`, extracts `gx, gy, gz` from `goldLocation` if present, triggers `onRespawnOnDamageTeleport` (`L105-L110`), renders a countdown (`2` for first 1000ms, `1` for second 1000ms), and after 2000ms removes the renderer, triggers `onRespawnOnDamageRelease`, and sets `isRespawning = false` (`L122-L127`).
  - Upside-down prompt (`L165-L179`): Checks vehicle rotation every 1000ms and draws `"Press 'R' to flip your vehicle!"` when `rx` or `ry` is in `(90, 270)`.
  - Keybind quirk (`L145-L151`): `bindConfigResetKeys` binds `"R"`, while `unbindConfigResetKeys` unbinds `"F3"`.
- **Client Grounded Location Tracking** - `ctg/client/location.client.lua:L1-L235`
  - Configuration locals (`L1-L8`): `minDistance = 5`, `minSpeedForRotation = 50`, `serverPackageSize = 10`, `maxLocactions = 500`.
  - `isAllWheelsOnGround(vehicle)` (`L20-L22`): Returns true only if wheels `0, 1, 2, 3` are all on the ground (`isVehicleWheelOnGround`).
  - `getVehicleGroundPos(vehicle)` (`L24-L28`): Returns `x, y, getGroundPosition(x, y, z)`.
  - `hasLocationCloseToForPlayer(x, y, z)` (`L10-L18`): Checks 3D distance `< minDistance` (5m) against every entry currently in `locations` (not just the most recent entry).
  - `saveLocationsForAllPlayers()` (`L30-L56`), scheduled every 500ms (`L182`):
    - Loops through all players, calls `saveLocationForPlayer(player)` (requires occupied vehicle, `isAllWheelsOnGround(vehicle)`, and not within 5m of any entry in `localPlayer`'s `locations`).
    - Calls `addLocation(newLocation)` into the client-side `location.repo.lua` quadtree for every player whose check passes.
    - For `localPlayer` only: appends to `locations` (capped at 500 by removing oldest), appends compact format to `locationsToSend`, and sends `triggerServerEvent("locationFromClient", resourceRoot, locationsToSend)` when `#locationsToSend > 10`.
    - Records `timestamp = getRealTime().timestamp` (integer seconds).
  - `findLocationClosestToTimeAgo(timeAgo)` (`L160-L180`): Searches only the local `locations` table for the entry minimizing `math.abs((getRealTime().timestamp - location.timestamp) - timeAgo)`. Returns `nil` if `#locations == 0`.
  - Does not call `mapChanged()` or `readLocationsFromJsonFile()`, so on the client `location.repo.lua` only holds live locations recorded during the session (unless loaded manually by `location.plotter.lua`).
- **Legacy Unused Position Tracker** - `ctg/ctg.client.lastpositions.lua:L1-L35`
  - Contains `storeTransform()` with its `setTimer` commented out (`L32`). Not used by the rewind respawn flow.

## Shared Modules, Data & Events
- **Location Repository** - `ctg/shared/location.repo.lua:L1-L321` (loaded on both server and client)
  - Uses `QuadTree.new(-3500, 3500, -3500, 3500)` (`L5`) and `locationsInList` (`L6`).
  - `addLocation(location)` (`L23-L32`): Assigns auto-incrementing `id`, inserts into `quadTree` and `locationsInList`.
  - `getAllLocations()` (`L34-L36`): Returns `locationsInList`.
  - `clearLocations()` (`L38-L43`): Clears `quadTree`, `locationsNotUsed`, `totalRead`, `locationsInList`.
  - `getLocations(x, y, z, radius)` (`L50-L52`): Calls `quadTree:queryRadius({ x = x, y = y }, radius)` (2D XY distance; `z` is ignored).
  - `mapChanged(callback)` (`L64-L69`): Clears locations, registers callback, calls `readLocationsFromJsonFile()`.
  - `readLocationsFromJsonFile(useClientFile)` (`L84-L127`): Reads `locations.json` (or latest numbered file if `useClientFile`), assigns index `[4]` to `ry` and `[5]` to `rx` (`L113-L114`), and inserts in batches of 2000 filtered by `isInsideMapArea`.
  - `convertLocationToSaveFormat(location)` (`L181-L191`): Writes `{x, y, z, floor(rx+0.5), floor(ry+0.5), floor(rz+0.5), speedMet}` (note swapped `rx`/`ry` order compared to `readLocationsFromJsonFile` and `locationFromClient`).
  - `getRotatedLocationsOrOther(locations, minNumbers, randomOrder)` (`L274-L299`): Prefers entries with `speedMet == true`, optionally shuffles, pads from non-`speedMet` entries up to `minNumbers`.
  - `getRandomRotatedLocationOrOther(locations, minNumbers)` (`L307-L321`): Returns `elementWisePos` of the first entry from `getRotatedLocationsOrOther` (called without `randomOrder`), or `getAllLocations()[1]`, or `0,0,0,0,0,0`.
- **QuadTree** - `ctg/shared/quad.tree.lua:L1-L213`
  - `QuadTree:queryRadius(center, radius, found)` (`L165-L193`): 2D circle query on `x, y`.
  - `QuadTree:searchClosest(pos, bestPoint, bestDistance)` (`L121-L138`): Returns nearest 2D point and distance in the quadtree.
- **Custom Events**
  - `onRespawnOnDamageTeleport` (client -> server): `(x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz, gx, gy, gz)`
  - `onRespawnOnDamageRelease` (client -> server): no args
  - `repairCar` (client -> server): `(localPlayer)` — fallback when `findLocationClosestToTimeAgo(2)` returns `nil`
  - `locationFromClient` (client -> server): `(locationsToSend)`
- **Element Data Keys**
  - `"isRewinding"` (player): boolean synced by `ctg/server/respawn_manager.lua`
  - `"blockGoldPickup"` (player): boolean set for 1500ms after gold drop on rewind

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- `ctg/meta.xml:L8`: `<file src="locations.json" />` (downloaded to clients as well).
- `ctg/meta.xml:L57-L60`: `shared/quad.tree.lua` and `shared/map.area.lua` (client & server).
- `ctg/meta.xml:L115-L117`: `shared/location.repo.lua` (server & client), `server/location.db.lua` (server).
- `ctg/meta.xml:L126`: `server/respawn_manager.lua` (server).
- `ctg/meta.xml:L138`: `client/location.client.lua` (client).
- `ctg/meta.xml:L160-L161`: `ctg.client.collision.lua` (client), `ctg.client.lastpositions.lua` (client).
- `ctg/ctg.server.properties.lua:L31`: `consts.repairTime = 5` (used only for the legacy `not location` fallback in `ctg.client.collision.lua:L85`).

## Edge Cases & Current Lifecycle Handling
- **Player Join / Quit**:
  - `ctg/server/respawn_manager.lua:L91-L98`: Resets `isRewinding` on join and clears `isRewinding[source]` on quit. `storedVelocity[source]` and `storedAngularVelocity[source]` are not cleared on quit.
  - `ctg/ctg.server.main.lua:L243-L270`: Restores saved state on rejoin via `persistence.lua`.
- **Empty / Missing Locations**:
  - If client `locations` is empty (`findLocationClosestToTimeAgo(2)` returns `nil`), `paralyzeAndRepairCar` falls back to in-place repair + `repairCar` server event.
  - On the server, `getLocations(x, y, z, radius)` returns `{}` if no saved locations exist in that radius or if `locations.json` has not been loaded/is empty.
- **Gold Carrier Drop**:
  - During `onRespawnOnDamageTeleport`, gold is dropped at `(gx, gy, gz)` if provided, otherwise at the player's current server position (`px, py, pz`), with a 1500ms `blockGoldPickup` timer.
- **Vehicle Destruction / Dead Player**:
  - If `getPedOccupiedVehicle(client)` is missing/invalid in `onRespawnOnDamageTeleport`, a new vehicle is created at `(x, y, z + 1)`.
  - If `isPedDead(client)`, `spawnPlayer` is called before warping into the vehicle.
  - If the client fails to send `onRespawnOnDamageTeleport` within 4000ms of death, `ctg/ctg.server.main.lua:L409-L416` spawns the player at the closest `spawnPoints` EDL element.
- **Resource Restart**:
  - `ctg/server/location.db.lua:L95-L103` clears the server location repo on `onResourceStart`.
  - `ctg/server/respawn_manager.lua` has no `onResourceStop` handler (Lua module tables reset on restart).
  - `ctg/ctg.client.collision.lua` has no `onClientResourceStop` handler.
- **Shared Path for Damage vs. Manual Repair**:
  - Both `onClientPlayerWasted` and the `R` key (`manualRepair`) call `paralyzeAndRepairCar(vehicle, isManual)` and send the same `onRespawnOnDamageTeleport` event with no `isManual` flag passed to the server.
