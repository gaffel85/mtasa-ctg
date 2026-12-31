# Research: Adaptive Telemetry-Based Objective Spawning

## Summary
- The Capture the Gold gamemode currently selects both **Gold Bar spawns** and **Team Hideouts** exclusively from hand-picked map elements (`<goldSpawnPoint>` and `<hideout>`) loaded in `startGameMap`.
- Player vehicular telemetry is already collected client-side (`ctg/client/location.client.lua`), streamed to the server via the `locationFromClient` event (`ctg/server/location.db.lua`), and stored in a shared in-memory repository (`ctg/shared/location.repo.lua` — note that `story.md` refers to it as `location.reop.lua`).
- Each stored location record includes a `speedMet` boolean (`speedInKmh >= 50`) and is indexed in a `QuadTree` (`ctg/shared/quad.tree.lua`) bounded to `[-3500, 3500]` on both axes.
- The two existing maps differ sharply in hand-picked marker counts: `ctg-sf.map` has 51 `goldSpawnPoint` and 28 `hideout` elements (no `maparea`), while `ctg-debug.map` has 3 `goldSpawnPoint` and 2 `hideout` elements (with 1 `maparea`).

## Architecture & Components Involved
- Components touched:
  - **Server**: `ctg/ctg.server.main.lua`, `ctg/ctg.server.gold.lua`, `ctg/ctg.server.hideout.lua`, `ctg/ctg.server.teams.lua`, `ctg/ctg.server.blips.lua`, `ctg/server/location.db.lua`, `ctg/server/utils.lua`, `ctg/server/round_transition.manager.lua`, `ctg/server/distance.meter.lua`, `ctg/server/victory.manager.lua`
  - **Shared**: `ctg/shared/location.repo.lua`, `ctg/shared/quad.tree.lua`, `ctg/shared/map.area.lua`, `ctg/ctg.server.properties.lua`
  - **Client**: `ctg/client/location.client.lua` (produces and transmits `speedMet` telemetry)
  - **Maps & manifest**: `ctg/meta.xml`, `ctg/ctg.edf`, `[maps]/ctg-sf/ctg-sf.map`, `[maps]/ctg-debug/ctg-debug.map`
- External resources involved:
  - `easytext` (used by `ctg/server/distance.meter.lua` via `displayMessageForAll` / `displayMessageForPlayer` in `ctg/ctg.server.texts.lua` to display `spawn.desc` / `hideout.desc`)
  - `scoreboard`, `votemanager`, `dgs` (included in `ctg/meta.xml` but not directly involved in objective spawning)

## Server-Side Logic

### Map Start & Initialization
- `startGameMap(startedMap)` — `ctg/ctg.server.main.lua:L206-L219`
  - Handles `onGamemodeMapStart` on `root`.
  - Reads `playerSpawnPoint`, `goldSpawnPoint`, and `hideout` elements from `mapRoot`.
  - Calls `parseMapArea(mapRoot)` (`ctg/ctg.server.main.lua:L180-L193`).
  - Sets `currentSpawn = math.random(#spawnPoints)`.
  - Calls `mapChanged(respawnAfterMapFinished)` (`ctg/shared/location.repo.lua:L63-L68`), which clears all locations and asynchronously loads `locations.json` in chunks of `2000` via `setTimer(insertSomeLocationsAndWait, 1, 1)`.
  - Immediately calls `setGoldSpawns(goldSpawnPoints)`, `setHideouts(hideouts)`, and `resetGame()`.
  - Because `mapChanged` loads `locations.json` asynchronously, `location.repo.lua` is empty at the exact moment `startGameMap` calls `resetGame()`.
- `parseMapArea(mapRoot)` — `ctg/ctg.server.main.lua:L180-L193`
  - Reads the first `<maparea>` element (`xMin`, `xMax`, `yMin`, `yMax`) and calls `setMapArea(...)`.
  - If no `<maparea>` element exists, it assigns a local/global `mapArea` table `{ xMin = -3500, xMax = 3500, yMin = -3500, yMax = 3500 }` without calling `setMapArea(...)`.
- `resetGame()` — `ctg/ctg.server.main.lua:L373-L388`
  - Cancels victory sequence and round transition timers, removes old hideouts and gold, resets scores, repairs cars, respawns all players, calls `resetRoundVars()`, and calls `scheduleNextGold(2)`.

### Gold Bar Spawning & Selection
- `setGoldSpawns(spawns)` — `ctg/ctg.server.gold.lua:L18-L20`
  - Stores the `goldSpawnPoint` element list in module-local `goldSpawns`.
- `getLastGoldSpawn()` — `ctg/ctg.server.gold.lua:L22-L24`
  - Returns `lastGoldSpawn` (table with `edl`, `x`, `y`, `z`, `desc`). Used by `ctg/ctg.server.blips.lua:L25`, `ctg/server/distance.meter.lua:L15`, and `ctg/ctg.server.teleport.lua:L95,L103`.
- `prepareNextGold()` — `ctg/ctg.server.gold.lua:L91-L93`
  - Sets `nextGoldEdl = chooseRandomCloseToByLimits(goldSpawns, meanPositionOfPlayers(), getConst().goldSpawnDistance, getConst().goldSpawnSafeDistance, getConst().goldSpawnMinDistance)`.
- `scheduleNextGold(countdown)` — `ctg/ctg.server.gold.lua:L101-L105`
  - Schedules `spawnNewGold` via `setTimer(spawnNewGold, countdown * 1000, 1)` and shows a countdown text.
- `spawnNewGold()` — `ctg/ctg.server.gold.lua:L107-L124`
  - Uses `nextGoldEdl` if set, otherwise calls `chooseRandomCloseToByLimits(goldSpawns, meanPositionOfPlayers(), getConst().goldSpawnDistance, getConst().goldSpawnSafeDistance, getConst().goldSpawnMinDistance)`.
  - Calls `coordsFromEdl(spawnEdl)` (`ctg/ctg.server.main.lua:L438-L446`) to read `posX`, `posY`, `posZ` element data.
  - Populates `lastGoldSpawn = { edl = spawnEdl, x = posX, y = posY, z = posZ, desc = getElementData(spawnEdl, "desc") }`.
  - Calls `spawnGoldAtTransform(posX, posY, posZ)` and returns `posX, posY, posZ`.
- `spawnGoldAtTransform(posX, posY, posZ, hideVisual)` — `ctg/ctg.server.gold.lua:L126-L137`
  - Clears gold carrier, removes old gold markers, creates new gold marker/object via `createGold(...)`, mutates `lastGoldSpawn.x/y/z`, and calls `refreshAllBlips()`.
  - Assumes `lastGoldSpawn` is already a non-nil table when assigning `lastGoldSpawn.x/y/z`.
- `respawnGoldCloseToCurrent()` — `ctg/ctg.server.gold.lua:L57-L85`
  - Iterates `goldSpawns` and calls `coordsFromEdl(spawn)` to find the nearest hand-picked gold spawn.
- `respawnGoldRandomNearby()` — `ctg/ctg.server.gold.lua:L33-L55`
  - Queries `getLocations(x, y, z, 100)` from `location.repo.lua` and calls `spawnGoldAtTransform` with a random location (no `speedMet` filter).

### Hideout Spawning & Selection
- `setHideouts(spawns)` — `ctg/ctg.server.hideout.lua:L95-L97`
  - Stores the `hideout` element list in module-local `hideouts`.
- `spawnNewHideout()` — `ctg/ctg.server.hideout.lua:L131-L152`
  - Called from `goldPickedUp(player)` (`ctg/ctg.server.main.lua:L11-L21`), not at round start.
  - Returns early if `getTeamHideout(teams[1])` is already truthy.
  - Calls `removeOldHideout()`.
  - When `isTeamsActivated()` is true, spawns a separate hideout per team via `spawnNewHideoutForTeam(team, lastTeamHideout)`.
  - When teams are not activated, spawns one hideout for `teams[1]` and assigns the same hideout object to remaining teams via `setTeamHideoutObj(teams[i], hideout)`.
  - Calls `refreshAllBlips()`.
- `spawnNewHideoutForTeam(team, otherTeamsHideout)` — `ctg/ctg.server.hideout.lua:L99-L129`
  - Determines `sourcePos` from the gold carrier's position if present, otherwise `meanPositionOfPlayers()`.
  - For the first team (`otherTeamsHideout == nil`): calls `chooseRandomCloseToByLimits(hideouts, sourcePos, getConst().hideoutSpawnDistance, getConst().goldSpawnSafeDistance, getConst().goldSpawnMinDistance)`.
  - For the second team (`otherTeamsHideout ~= nil`): excludes `otherTeamsHideout.edl` from `hideouts` and calls `positionCloseTo(filteredHideouts, sourcePos, distanceFromMean, otherTeamsHideout.pos, 300, 0.4)`.
  - Reads `posX, posY, posZ = coordsFromEdl(hideout)`.
  - Computes an enemy radar area via `computeEnemyHideoutArea(posX, posY, posZ)` (`ctg/ctg.server.hideout.lua:L4-L70`), which uses `getLocations(cx, cy, posZ, queryRadius)`.
  - Calls `setTeamHideout(team, hideout, { x = posX, y = posY, z = posZ }, createMarker(posX, posY, posZ, "checkpoint", 2.0, 255, 0, 0), getElementData(hideout, "desc"))` (`ctg/ctg.server.teams.lua:L74-L84`).
- `removeOldHideout()` — `ctg/ctg.server.hideout.lua:L154-L167`
  - Destroys each team's hideout marker, clears `setTeamHideoutObj(team, nil)`, clears `enemyHideoutAreas`, and refreshes blips.

### Delivery & Round Transition Flow
- `goldDelivered(player)` — `ctg/ctg.server.main.lua:L308-L327`
  - Sets `isVictorySequenceActive = true`.
  - Records `lastOldHideout = getPlayerHideout(player).edl`.
  - Awards points/team score and calls `startVictorySequence(player)` (`ctg/server/victory.manager.lua`) or falls back to `activeRoundFinished(lastOldHideout)`.
- `onVictorySequenceFinished` handler — `ctg/ctg.server.main.lua:L329-L337`
  - Calls `activeRoundFinished(lastOldHideout)` and clears `lastOldHideout` and `lastNewGoldEdl`.
- `activeRoundFinished(oldHideout)` — `ctg/ctg.server.main.lua:L354-L364`
  - Calls `removeOldHideout()`, resets round vars, and calls `startPostDeliveryTransition(oldHideout)` (`ctg/server/round_transition.manager.lua:L238-L332`).
  - `startPostDeliveryTransition` extracts `sx, sy, sz = coordsFromEdl(oldHideoutEdl)` (`ctg/server/round_transition.manager.lua:L245`) as the player gathering/spawn location for the next round, then calls `spawnNewGold()` during the `"black"` phase (`ctg/server/round_transition.manager.lua:L265`).
  - Note: If `oldHideoutEdl` is `nil` (or not an element), `coordsFromEdl` returns `0, 0, 0` (`ctg/ctg.server.main.lua:L438-L446`).

### Existing Selection Utilities
- `ctg/server/utils.lua:L1-L150`
  - `chooseRandomCloseToByLimits(edls, position, wantedRadius, safeDeviation, minRadius)` (`L1-L28`): expects an array of MTA elements convertible by `coordsFromEdl`.
  - `positionCloseTo(edls, firstPosition, firstRadius, secondPosition, secondRadius, secondWeight)` (`L86-L115`): expects an array of MTA elements convertible by `coordsFromEdl`.
  - `meanPositionOfPlayers()` (`L117-L120`): returns `{ x, y, z, rotationZ }` (returns `{0,0,0,0}` when no players exist).

### Telemetry Ingestion (Server)
- `locationFromClient` event handler — `ctg/server/location.db.lua:L72-L92`
  - Receives `newLocations`, an array of compact arrays `{ x, y, z, rx, ry, rz, speedMet }`.
  - Constructs a table `{ x, y, z, ry = [4], rx = [5], rz = [6], speedMet = [7] or false }` (note: swaps `rx`/`ry` relative to `client/location.client.lua:L109-L110` and `convertLocationToSaveFormat` at `ctg/shared/location.repo.lua:L187-L188`).
  - Calls `addLocation(location)` directly without filtering by `isInsideMapArea`.
  - Calls `addPlotPoint(location)` and `plotAllPositions()`.
- `onResourceStart` — `ctg/server/location.db.lua:L95-L103`
  - Calls `clearLocations()` and clears `blips`.

### Blips & Target Text Consumers
- `refreshAllBlips()` — `ctg/ctg.server.blips.lua:L1-L92`
  - Calls `updateDescriptionOnBlipsChange()` (`ctg/server/distance.meter.lua:L12-L53`).
  - When no carrier exists, uses `getLastGoldSpawn()` (`x, y, z`) to create gold blips and reads `spawn.desc`.
  - When a carrier exists, uses `getTeamHideout(team)` (`pos.x, pos.y, pos.z`) and `getEnemyHideoutArea(team)` to create blips/radar area, and reads `hideout.desc`.
  - Neither file requires `edl` to be a live MTA element as long as `pos` / `x, y, z` and optional `desc` exist.

## Client-Side Logic, UI & Visuals
- Telemetry sampling — `ctg/client/location.client.lua:L30-L114,L189`
  - Runs `saveLocationsForAllPlayers` every `500` ms (`L189`).
  - `saveLocationForPlayer(player)` (`L58-L102`):
    - Requires an occupied vehicle with all 4 wheels on the ground (`isAllWheelsOnGround`).
    - Uses `getGroundPosition(x, y, z)` for `z`.
    - Deduplicates against the client's local rolling buffer (`maxLocactions = 500`) using `minDistance = 5`.
    - Computes `speedInKmh = math.sqrt(vx^2 + vy^2 + vz^2) * 180`.
    - Sets `speedMet = speedInKmh >= minSpeedForRotation` (`minSpeedForRotation = 50`).
  - For `localPlayer`, buffers entries in `locationsToSend` and triggers `triggerServerEvent("locationFromClient", resourceRoot, locationsToSend)` when `#locationsToSend > serverPackageSize` (`serverPackageSize = 10`, i.e., every 11 samples).

## Shared Modules, Data & Events

### Location Repository — `ctg/shared/location.repo.lua`
- File path: `ctg/shared/location.repo.lua` (referenced as `location.reop.lua` in `story.md`).
- Loaded on both server and client in `ctg/meta.xml:L119-L120`.
- Internal state:
  - `quadTree = QuadTree.new(-3500, 3500, -3500, 3500)` (`L5`)
  - `locationsInList = {}` (`L6`)
  - `locationsNotUsed = {}` (`L2`) — points outside `isInsideMapArea` when loaded from JSON.
  - `locationsToInsert = {}` (`L7`) — queue for async JSON loading.
  - `isAddingFromFile = false` (`L8`)
- Key functions:
  - `addLocation(location)` (`L23-L32`): assigns `id`, sets `location.new = true` when not loading from file, inserts into `quadTree` and `locationsInList`.
  - `getAllLocations()` (`L34-L36`): returns `locationsInList` (all locations currently in repo, both `speedMet == true` and `speedMet == false`).
  - `getLocations(x, y, z, radius)` (`L50-L52`): returns `quadTree:queryRadius({ x = x, y = y }, radius)`.
  - `clearLocations()` (`L38-L43`): clears `quadTree`, `locationsNotUsed`, `totalRead`, `locationsInList`.
  - `readLocationsFromJsonFile(useClientFile)` (`L84-L127`): reads `locations.json` (or last numbered file), parses into `{ x, y, z, ry, rx, rz, speedMet }`, and schedules batched insertion via `insertSomeLocationsAndWait()`.
  - `insertSomeLocationsAndWait()` (`L150-L181`): inserts up to `2000` points per timer tick, skips duplicates (`containsLocation`), filters by `isInsideMapArea(x, y, z)`, updates neighbor counts, and calls `callCallbacks()` when done.
  - There is currently **no** bounding-box query helper exposed by `location.repo.lua` (only `getAllLocations()` and `getLocations(x, y, z, radius)`), though `quadTree:queryRange({ xMin, xMax, yMin, yMax })` already exists in `ctg/shared/quad.tree.lua:L141-L162`.
  - There is currently **no** `speedMet` filter helper in `location.repo.lua` other than `getRotatedLocationsOrOther(locations, minNumbers, randomOrder)` (`L274-L300`), which falls back to `speedMet == false` entries if fewer than `minNumbers` are found.

### QuadTree — `ctg/shared/quad.tree.lua`
- `QuadTree.new(xMin, xMax, yMin, yMax, capacity)` (`L4-L14`) — default `capacity = 4`.
- `QuadTree:queryRange(range, found)` (`L141-L162`) — accepts `{ xMin, xMax, yMin, yMax }` and returns all matching points inside the box.
- `QuadTree:queryRadius(center, radius, found)` (`L164-L194`).
- `QuadTree:add`, `remove`, `contains`, `getAll`, `clear`, `searchClosest`.

### Map Area — `ctg/shared/map.area.lua`
- `elementData` key on `resourceRoot`: `"mapArea"`.
- `getMapArea()` (`L3-L5`), `setMapArea(area)` (`L7-L9`), `isInsideMapArea(x, y, z)` (`L11-L17`). Returns `true` if no map area is set.

### Hideout Synchronization — `ctg/data/hideout.shared.lua` & `ctg/data/hideout.server.lua`
- `elementData` key on each native MTA team element: `"HIDEOUT_DATA_KEY"`.
- `setHideoutData(teamElement, hideout)` (`ctg/data/hideout.server.lua:L1-L4`) sets element data and updates local cache `cachedHideouts`.
- `getHideoutData(teamElement)` (`ctg/data/hideout.shared.lua:L12-L21`) reads cached or element data.
- Hideout table shape created by `setTeamHideout` (`ctg/ctg.server.teams.lua:L74-L84`):
  ```lua
  { edl = edl, pos = { x = position.x, y = position.y, z = position.z }, marker = marker, desc = desc }
  ```

### Configuration — `ctg/ctg.server.properties.lua`
- `props.consts` (`L3-L64`) holds spawning constants:
  - `goldSpawnDistance = 1200`
  - `goldSpawnSafeDistance = 300`
  - `goldSpawnMinDistance = 300`
  - `hideoutSpawnDistance = 1000`
  - `enemyHideoutAreaSize = 300`
  - `goldSpawnTime = 5`
  - `gatherTime = 20`
- Stored on `resourceRoot` under `elementData` key `"props"`. Read via `getConst()`.

### Custom Events
- `locationFromClient` (`client -> server`, `resourceRoot`) — sends batch of `{ x, y, z, rx, ry, rz, speedMet }`.
- `onVictorySequenceFinished` (server internal, `root`) — triggers `activeRoundFinished(lastOldHideout)`.

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- Script load order relevant to spawning and telemetry in `ctg/meta.xml`:
  - `L51-L53`: `data/hideout.shared.lua` (server & client), `data/hideout.server.lua`
  - `L55-L56`: `ctg.server.properties.lua` (server & client)
  - `L59-L62`: `shared/quad.tree.lua`, `shared/map.area.lua` (client & server)
  - `L69-L73`: `ctg.server.blips.lua`, `ctg.server.teams.lua`, `ctg.server.hideout.lua`, `ctg.server.main.lua`, `ctg.server.vehicles.lua`
  - `L76`: `server/utils.lua`
  - `L119-L121`: `shared/location.repo.lua` (server & client), `server/location.db.lua`
  - `L142`: `client/location.client.lua`
  - `L155-L157`: `server/round_transition.manager.lua`, `ctg.server.gold.lua`, `ctg.server.goldcarrier.lua`
- `ctg/meta.xml:L8`: registers `<file src="locations.json" />`.
- `ctg/ctg.edf`: defines `playerSpawnPoint`, `goldSpawnPoint`, `hideout`, and `lobbyStart` map elements.
- Map element counts:
  - `[maps]/ctg-sf/ctg-sf.map`: `goldSpawnPoint = 51`, `hideout = 28`, `playerSpawnPoint = 58`, `maparea = 0`.
  - `[maps]/ctg-debug/ctg-debug.map`: `goldSpawnPoint = 3`, `hideout = 2`, `playerSpawnPoint = 5`, `maparea = 1`.

## Edge Cases & Current Lifecycle Handling
- **Async location loading on map start**: `startGameMap` triggers `mapChanged(respawnAfterMapFinished)` which clears `location.repo.lua` and reloads `locations.json` asynchronously via timers, then immediately calls `resetGame()` -> `scheduleNextGold(2)`.
- **Live telemetry vs. `maparea`**: `location.db.lua`'s `locationFromClient` calls `addLocation(location)` without checking `isInsideMapArea`, whereas `location.repo.lua`'s JSON loader checks `isInsideMapArea`.
- **Missing `maparea` element**: In `ctg/ctg.server.main.lua:L183`, when a map has no `<maparea>`, `parseMapArea` sets a variable `mapArea` without calling `setMapArea(...)`.
- **`lastGoldSpawn` mutation**: `spawnGoldAtTransform` (`ctg/ctg.server.gold.lua:L132-L134`) mutates `lastGoldSpawn.x/y/z` directly, assuming `spawnNewGold` initialized `lastGoldSpawn`.
- **`lastOldHideout` assumption**: `goldDelivered` (`ctg/ctg.server.main.lua:L313`) stores `getPlayerHideout(player).edl`, and `startPostDeliveryTransition` (`ctg/server/round_transition.manager.lua:L245`) calls `coordsFromEdl(oldHideoutEdl)`. Dynamic hideouts without an MTA element `edl` would return `0, 0, 0` unless coordinates are passed directly.
- **`plotPointsFromClient` debug handler**: `ctg/ctg.server.main.lua:L222-L238` iterates `goldSpawnPoints` and `hideouts` calling `coordsFromEdl`.
- **Player quit / death as carrier**: `playerDied` (`ctg/ctg.server.main.lua:L390-L413`) and `quitPlayer` (`ctg/ctg.server.main.lua:L454-L468`) call `spawnGoldAtTransform(x, y, z)` to drop the gold where the carrier died/quit.
- **Resource restart / stop**: `location.db.lua` clears locations on `onResourceStart`; `ctg.server.gold.lua` kills `spawnTimer` and `countDownTimer` on `onResourceStart`; `round_transition.manager.lua` cancels transition timers on `onResourceStop`; `victory.manager.lua` cancels victory timers on `onResourceStop`.
- **`location.repo.lua` filename note**: `story.md` mentions `location.reop.lua`; the actual file in the repository is `ctg/shared/location.repo.lua`.
