# Research: Per-Player Head Start Percentage (`ctg-0006-player-head-start`)

## Summary
The MTA:SA Capture the Gold (CTG) gamemode currently spawns all players at a single shared starting position (the previous round's hideout coordinates) during post-delivery round transitions (`ctg/server/round_transition.manager.lua`). There is no per-player head start setting or percentage evaluation logic anywhere in the codebase today.

Saved locations are stored in an in-memory quadtree (`QuadTree`) and flat array inside `ctg/shared/location.repo.lua`, populated asynchronously from `locations.json` on `onGamemodeMapStart` (and extended at runtime via `locationFromClient`). Existing per-player admin toggles (`hasSuperCatchup` and `isInvulnerable`) are stored in server memory and synchronized via MTA `elementData`, resetting to their defaults on `onPlayerJoin` and not persisted to disk across server/resource restarts.

## Architecture & Components Involved
- **Components touched:**
  - **Server:** Round start transition & player placement (`ctg/server/round_transition.manager.lua`, `ctg/ctg.server.main.lua`, `ctg/server/gather.players.lua`), gold spawning (`ctg/ctg.server.gold.lua`), admin RPC handlers (`ctg/server/admin.control.lua`), per-player state patterns (`ctg/server/super_catchup_manager.lua`, `ctg/server/invulnerable_manager.lua`, `ctg/server/persistence.lua`), location ingestion (`ctg/server/location.db.lua`).
  - **Client:** DGS Admin Panel UI (`ctg/client/admin_dgs.lua`).
  - **Shared / Data:** Location repository & quadtree (`ctg/shared/location.repo.lua`, `ctg/shared/quad.tree.lua`), invulnerable data helper (`ctg/data/invulnerable.shared.lua`), config constants (`ctg/ctg.server.properties.lua`).
  - **Maps & `meta.xml`:** Script load order and `locations.json` file registration (`ctg/meta.xml`).
- **External resources involved:** `dgs` (used by `ctg/client/admin_dgs.lua`).

## Server-Side Logic

### Round Transition & Starting Spawn Placement
- **`startPostDeliveryTransition(oldHideoutEdl)`** - `ctg/server/round_transition.manager.lua:L236-L321`
  - Called by `activeRoundFinished(oldHideout)` (`ctg/ctg.server.main.lua:L349-L369`) after a gold delivery/victory sequence.
  - Derives the round's normal starting point from the old hideout element: `local sx, sy, sz = coordsFromEdl(oldHideoutEdl)` (`L243`) and stores `spawnPos = { x = sx, y = sy, z = sz, rz = 0 }` (`L244`).
  - Runs a timed sequence of phases (`"delay"` → `"fade_out"` → `"black"` → `"gold_preview"` → `"countdown"` → `nil`):
    - **Black screen setup (`L256-L280`):** Calls `nextVehicle()`, calls `local gx, gy, gz = spawnNewGold()` (`L263`), computes heading `rz = computeHeadingToTarget(sx, sy, gx, gy)` (`L268`), stores `goldPos` and `spawnPos`, calculates `initialGhostSeconds`, and loops over `getElementsByType("player")` calling `placeAndLockPlayer(player, sx, sy, sz, rz, initialGhostSeconds, true)` (`L275-L279`).
    - **Gold preview orbit (`L283-L296`):** Triggers `onClientGoldPreviewStart` for `cfg.goldPreviewOrbitMs` and fades cameras in.
    - **Countdown (`L299-L312`):** Triggers `onClientGoldPreviewStop`, restores `setCameraTarget(player, player)`, and triggers `onClientRoundCountdownStart` for `cfg.roundStartCountdownSeconds`.
    - **Release (`L315-L317`):** Calls `releaseAllPlayers()` (`L178-L202`), which unfreezes each player's vehicle, re-enables controls, and applies `roundStartGhostAfterGoSeconds` ghost mode.
- **`placeAndLockPlayer(player, x, y, z, rz, ghostSeconds, fadeBlack)`** - `ctg/server/round_transition.manager.lua:L83-L135`
  - If the player is dead or not in a vehicle (`L88`), creates a vehicle (`getCurrentVehicle() or 411`) at `(x, y, z + 1.0)`, computes `spawnZ = z + getVehicleGroundOffset(vehicle)` (`L91`), freezes the vehicle, calls `spawnPlayer(player, x, y, spawnZ, rz, 285)` (`L98`), disables controls, and schedules a 50 ms timer to call `warpPedIntoVehicle(player, vehicle)` and lock via `lockVehicleAndPlayer`.
  - If the player already has a vehicle (`L129-L134`), repositions and rotates it to `(x, y, z + getVehicleGroundOffset(vehicle))` with heading `rz`, repairs it with `fixVehicle(vehicle)`, and calls `lockVehicleAndPlayer`.
- **`handlePlayerJoinDuringTransition(player)`** - `ctg/server/round_transition.manager.lua:L141-L176`
  - Places late-joining players during an active transition at the single shared `spawnPos` (`L153-L162`) and syncs either `onClientGoldPreviewStart` or `onClientRoundCountdownStart`.
- **`lockVehicleAndPlayer(player, vehicle, ghostSeconds, fadeBlack)`** - `ctg/server/round_transition.manager.lua:L61-L81`
  - Zeroes linear/angular velocity, freezes vehicle, calls `toggleAllControls(player, false, true, false)`, records `lockedPlayers[player] = true`, and invokes `makePlayerGhost(player, ghostSeconds, true, false)`.
- **`cancelRoundTransition()`** - `ctg/server/round_transition.manager.lua:L204-L234`
  - Clears active timers, unfreezes vehicles, re-enables controls, resets cameras, and stops client preview/countdown events. Called on `onResourceStop` (`L327-L329`), `forceNextRound()` (`ctg/ctg.server.main.lua:L334-L347`), and `resetGame()` (`ctg/ctg.server.main.lua:L379-L396`).
- **Fallback round start path (`gatherPlayersAt`)** - `ctg/ctg.server.main.lua:L359-L368`, `ctg/server/gather.players.lua:L19-L90`
  - Only runs if `startPostDeliveryTransition` is nil; teleports players outside `radius` (70) to rotated saved locations within radius 100 of the old hideout.
- **Other round-reset paths:**
  - `forceNextRound()` (`ctg/ctg.server.main.lua:L334-L347`) cancels transition/victory timers, resets round vars, and calls `scheduleNextGold(1)` without calling `startPostDeliveryTransition`.
  - `resetGame()` (`ctg/ctg.server.main.lua:L379-L396`) cancels timers, removes hideout/gold, resets scores, calls `respawnAllPlayers()` (which spawns players at random saved locations via `spawn(v, true)` at `L51-L67`, `L112-L117`), and calls `scheduleNextGold(2)`.
- **Vehicle confinement** - `ctg/ctg.server.main.lua:L28-L32`
  - `exitVehicle` cancels `onVehicleStartExit` for all players.

### Gold Spawning
- **`spawnNewGold()`** - `ctg/ctg.server.gold.lua:L104-L120`
  - Uses `nextGoldEdl` if prepared or selects a spawn via `chooseRandomCloseToByLimits(...)`.
  - Saves `lastGoldSpawn = { edl, x, y, z, desc }` (`L111-L117`), calls `spawnGoldAtTransform(posX, posY, posZ)`, and returns `posX, posY, posZ`.

### Saved Locations Ingestion
- **`locationFromClient` event handler** - `ctg/server/location.db.lua:L72-L90`
  - Appends client-reported location arrays `{ x, y, z, ry, rx, rz, speedMet }` into the shared repository via `addLocation(location)`.
- **`onResourceStart` / `onResourceStop`** - `ctg/server/location.db.lua:L93-L109`
  - Calls `clearLocations()` on `onResourceStart`.
- **`startGameMap(startedMap)`** - `ctg/ctg.server.main.lua:L206-L219`
  - Calls `mapChanged(respawnAfterMapFinished)` (`L215`), which clears locations and starts asynchronous loading from `locations.json` (`ctg/shared/location.repo.lua:L64-L69`, `L84-L126`).

### Admin RPC Handlers & Existing Per-Player Admin Settings
- **`ctg/server/admin.control.lua`**
  - Registers RPC events (`L2-L7`): `fromClientSetPlayerMoney`, `fromClientSetPlayerScore`, `fromClientSetPlayerRank`, `savePropsFromServer`, `adminSetGoldStealMode`, `adminTogglePlayerInvulnerable`.
  - **`isAuthorizedAdmin(player)`** (`L268-L282`): Checks membership in ACL group `"Admin"` or `hasObjectPermissionTo(player, "command.ban", false)`. Used by `adminSetGoldStealMode` (`L286`); not called by `fromClientSetPlayerScore` (`L19-L27`), `adminFixPlayer` (`L79-L94`), `adminTeleportPlayerToPlayer` (`L141-L155`), or `adminTogglePlayerInvulnerable` (`L308-L322`).
  - **`saveGameState` / `loadGameState`** (`L158-L250`): Reads/writes `gamestate.json` containing only player scores, team scores/members, and `TotalScore`.
- **`ctg/server/super_catchup_manager.lua`**
  - Stores `superCatchupPlayers` in a module-local table (`L1`), checks `getPlayerName(client) ~= "gaffel"` (`L6`), and sets `elementData` key `"hasSuperCatchup"` (`L10`).
  - Resets `"hasSuperCatchup"` to `false` on `onPlayerJoin` (`L62-L64`). Not persisted to disk.
- **`ctg/server/invulnerable_manager.lua`**
  - Stores `invulnerablePlayers` in a module-local table (`L1`). `setPlayerInvulnerable(player, enabled)` (`L64-L100`) sets `elementData` key `"isInvulnerable"` (`getPlayerInvulnerableDataKey()`).
  - Resets to `false` on `onPlayerJoin` (`L108-L110`), removes from table on `onPlayerQuit` (`L112-L116`), and clears/resets on `onResourceStop` (`L118-L138`). Not persisted to disk.
- **`ctg/server/persistence.lua`**
  - Stores `savedData[serial]` in memory only (keyed by `getPlayerSerial(player)`), capturing `score`, `teamName`, `pos`, `rot`, `model`, and `tick` on `onPlayerQuit` with `"high"` priority (`L47-L49`).
  - `ctg/ctg.server.main.lua:L240-L287` restores saved state on `onPlayerJoin` and clears it after 1000 ms (`setTimer(clearSavedPlayerState, 1000, 1, player)` at `L286`). Not persisted to disk.

## Client-Side Logic, UI & Visuals
- **Admin Panel (`ctg/client/admin_dgs.lua`)**
  - Uses `local DGS = exports.dgs` (`L2`), opened/closed with keybind `"F6"` (`L312`).
  - Window size is `500 x 700` (`L170`), with a `tabPanel` (`L173`) containing tabs: `"Players"`, `"Gold"`, `"Momentum"`, `"Game State"`, `"Temp Powers"`.
  - **`"Players"` tab (`L175-L238`):**
    - `playerList` grid list (`L176-L179`) sized `(width - 20) x (height - 300)` with 3 columns: `"Player"` (`0.5`), `"Power"` (`0.2`), `"Invuln"` (`0.2`).
    - Below the grid list:
      - Row `height - 280`: `Toggle Super Catchup` button (left half), `scoreEdit` + `Set Score` button (right half).
      - Row `height - 240`: `Fix & Respawn Player` button (left half), `Toggle Invulnerable` button (right half).
      - Row `height - 200` / `height - 205`: `"Teleport to:"` label and `destCombo` combo box.
      - Row `height - 165`: `Teleport Selected to Destination` button.
  - **`updatePlayerList()` (`L79-L97`):** Clears and repopulates `playerList` (and `destCombo`) from `getElementsByType("player")`, reading `hasSuperCatchup` and `isPlayerInvulnerable(player)`.
  - **`onClientElementDataChange` (`L117-L121`):** Calls `updatePlayerList()` whenever `adminWindow` is open and `dataName` equals `getPlayerInvulnerableDataKey()` or `"hasSuperCatchup"`.

## Shared Modules, Data & Events

### Saved Locations Repository & QuadTree
- **`ctg/shared/location.repo.lua`**
  - Module locals: `quadTree = QuadTree.new(-3500, 3500, -3500, 3500)` (`L5`) and `locationsInList = {}` (`L6`).
  - Each location object stored has fields `{ x, y, z, ry, rx, rz, speedMet, id, neighbors, new }` (`L23-L32`, `L109-L117`). Note: in `readLocationsFromJsonFile` (`L112-L113`) and `locationFromClient` (`ctg/server/location.db.lua:L79-L80`), index 4 is assigned to `ry` and index 5 to `rx`.
  - Query APIs:
    - `getAllLocations()` (`L34-L36`): Returns `locationsInList`.
    - `getLocations(x, y, z, radius)` (`L50-L52`): Calls `quadTree:queryRadius({ x = x, y = y }, radius)` (2D XY radius check).
    - `getRotatedLocationsOrOther(locations, minNumbers, randomOrder)` (`L268-L291`): Prefers locations where `location.speedMet` is truthy.
    - `getRandomRotatedLocationOrOther(locations, minNumbers)` (`L297-L310`).
    - `containsLocation(location)` (`L45-L47`).
  - Async loader: `readLocationsFromJsonFile(useClientFile)` (`L84-L126`) loads `locations.json` (or `getLastFilePath()` when `useClientFile` is true) and inserts in batches of `2000` using `setTimer(insertSomeLocationsAndWait, 1, 1)` (`L147-L176`), filtering points through `isInsideMapArea(x, y, z)`.
- **`ctg/shared/quad.tree.lua`**
  - `QuadTree:searchClosest(pos, bestPoint, bestDistance)` (`L124-L141`): 2D Euclidean distance search.
  - `QuadTree:queryRange(range, found)` (`L144-L165`): 2D axis-aligned bounding box query (`xMin`, `xMax`, `yMin`, `yMax`).
  - `QuadTree:queryRadius(center, radius, found)` (`L167-L195`): 2D circular radius query.

### Configuration (`ctg/ctg.server.properties.lua`)
- Stores `props` in `resourceRoot` element data key `"props"` (`L216`).
- `props.consts` (`L3-L58`) includes round transition settings (`postVictoryDelayMs = 3000`, `roundFadeOutMs = 1000`, `roundBlackHoldMs = 500`, `roundFadeInMs = 1000`, `goldPreviewOrbitMs = 8000`, `roundStartCountdownSeconds = 3`, `roundStartGhostAfterGoSeconds = 3`) and `gatherTime = 20`, `goldSpawnTime = 5`.
- Helper functions: `getConst()` (`L218-L220`), `getPowerConst()` (`L222-L224`), `getProps(key)` (`L227-L235`), `updateProps(key, value)` (`L238-L247`).

### Existing Data Keys & Events
- **Per-player `elementData` keys used in admin panel:**
  - `"hasSuperCatchup"` (`ctg/server/super_catchup_manager.lua:L10`, `ctg/client/admin_dgs.lua:L88`)
  - `"isInvulnerable"` (`ctg/data/invulnerable.shared.lua:L1`, `ctg/client/admin_dgs.lua:L91`)
- **Admin client-to-server events:**
  - `fromClientSetPlayerScore`, `adminFixPlayer`, `adminTeleportPlayerToPlayer`, `adminSetGoldStealMode`, `adminTogglePlayerInvulnerable` (`ctg/server/admin.control.lua`)
  - `onSuperCatchupToggle` (`ctg/server/super_catchup_manager.lua:L4`)
- **Round transition server-to-client events:**
  - `onClientGoldPreviewStart`, `onClientGoldPreviewStop`, `onClientRoundCountdownStart`, `onClientRoundCountdownStop` (`ctg/server/round_transition.manager.lua`)

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- Relevant entries in `ctg/meta.xml`:
  - `L8`: `<file src="locations.json" />`
  - `L33-L34`: `data/invulnerable.shared.lua` (server & client)
  - `L53-L54`: `ctg.server.properties.lua` (server & client)
  - `L57-L58`: `shared/quad.tree.lua` (client & server)
  - `L59-L60`: `shared/map.area.lua` (server & client)
  - `L68`: `ctg.server.main.lua`
  - `L103`: `server/admin.control.lua`
  - `L109-L110`: `shared/location.repo.lua` (server & client)
  - `L111`: `server/location.db.lua`
  - `L112`: `server/gather.players.lua`
  - `L116`: `server/super_catchup_manager.lua`
  - `L117`: `server/invulnerable_manager.lua`
  - `L125`: `client/admin_dgs.lua`
  - `L140`: `server/round_transition.manager.lua`
  - `L141`: `ctg.server.gold.lua`
- Note: `server/round_transition.manager.lua` is loaded after `ctg.server.main.lua`, `server/admin.control.lua`, `shared/location.repo.lua`, and `ctg.server.properties.lua`.

## Edge Cases & Current Lifecycle Handling
- **Player join mid-round or during transition:** `joinHandler()` (`ctg/ctg.server.main.lua:L240-L266`) restores transient `persistence.lua` state if present, otherwise calls `handlePlayerJoinDuringTransition(source)` if locked (placing the player at `spawnPos`) or `spawn(source, false)`.
- **Player disconnect (`onPlayerQuit`):**
  - `persistence.lua:L47-L49` snapshots `score`, `teamName`, `pos`, `rot`, `model`, `tick` in memory by serial.
  - `round_transition.manager.lua:L323-L325` clears `lockedPlayers[source]`.
  - `invulnerable_manager.lua:L112-L116` clears `invulnerablePlayers[source]` and `upsideDownSince[source]`.
  - `ctg.server.main.lua:L493-L505` drops gold if the quitting player was the carrier.
- **Player without vehicle during round start:** `placeAndLockPlayer()` (`ctg/server/round_transition.manager.lua:L88-L127`) creates a vehicle, spawns the player, and warps the player into it after 50 ms. It then checks `transitionPhase ~= "gold_preview"` before resetting camera target.
- **Empty or partially loaded locations repository:** On `onGamemodeMapStart`, `readLocationsFromJsonFile()` inserts points asynchronously in batches of 2000; until finished, `getAllLocations()` may be empty or incomplete. `spawn()` and `spawnAtSpawnpoint()` handle `#all == 0` by falling back to map `playerSpawnPoint` coordinates (`ctg/ctg.server.main.lua:L52-L67`, `L77-L81`).
- **Resource stop/restart:** `round_transition.manager.lua:L327-L329` calls `cancelRoundTransition()`, `location.db.lua:L95` clears locations on start, and in-memory admin tables (`superCatchupPlayers`, `invulnerablePlayers`, `persistence.lua`'s `savedData`) are lost on resource restart.
- **Fallback round start & admin force-next-round:** `activeRoundFinished` falls back to `gatherPlayersAt` only if `startPostDeliveryTransition` is nil. `forceNextRound()` and `resetGame()` do not invoke `startPostDeliveryTransition`.
