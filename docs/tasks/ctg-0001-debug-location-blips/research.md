# Research: Debug Visualization of Saved Locations on Map

## Summary
- Saved location data is stored in `ctg/locations.json` (368,553 bytes, 7,077 entries formatted as a nested JSON array from MTA's `toJSON`: 7,075 6-element entries `[x, y, z, rx, ry, rz]` and 2 7-element entries `[x, y, z, rx, ry, rz, speedMet]`).
- `ctg/locations.json` is declared as a downloaded file in `ctg/meta.xml:L8` and is already loaded on the client side during script load by `ctg/client/location.plotter.lua:L180-L185` via `clearLocations()` and `readLocationsFromJsonFile(useClientFile)` (using the shared `location.repo.lua` + `quad.tree.lua` store).
- `ctg/shared/location.repo.lua` loads locations asynchronously in chunks of 2,000 per timer tick (`setTimer(insertSomeLocationsAndWait, 1, 1)`), indexing them in a `QuadTree` (`-3500..3500`) and a flat list `locationsInList`.
- Existing clustering/reduction utilities exist in `ctg/shared/locations/reducer.cluster.lua` (DBSCAN-style async chunked reducer) and `ctg/shared/locations/reducer.meanPos.lua` (neighbor density/mean distance marker). Neither currently outputs cluster member counts on the returned centroids.
- Currently bound function keys in CTG are `F1`, `F2`, `F4`, `F6`, and `F7` (`F3` only has `unbindKey`). `F5`, `F9`, and `F10` are unbound in CTG (`F8` is MTA console, `F11` is GTA/MTA map toggle, `F12` is MTA screenshot).
- Active gameplay blips are created server-side in `ctg/ctg.server.blips.lua:L1-L83` (`refreshAllBlips()`). `destroyElementsByType("blip")` runs on the server only and does not affect client-side blips created via `createBlip` in client scripts.
- Per MTA:SA engine limits documentation (https://wiki.multitheftauto.com/wiki/CreateBlip / GTA:SA limits), the hard limit for traditional radar blips displayed at once is **175**.

## Architecture & Components Involved
- Components touched:
  - Client: `ctg/client/location.plotter.lua`, `ctg/client/location.client.lua`, `ctg/client/keybinds.ui.lua`, `ctg/client/admin_dgs.lua`
  - Shared: `ctg/shared/location.repo.lua`, `ctg/shared/quad.tree.lua`, `ctg/shared/map.area.lua`, `ctg/shared/locations/reducer.cluster.lua`, `ctg/shared/locations/reducer.meanPos.lua`
  - Server: `ctg/server/location.db.lua`, `ctg/ctg.server.blips.lua`, `ctg/ctg.server.main.lua`, `ctg/ctg.server.teams.lua`, `ctg/ctg.server.vehicles.lua`
  - Data / Assets / Meta: `ctg/locations.json`, `ctg/meta.xml`
- External resources involved: `dgs` (used by `location.plotter.lua`, `keybinds.ui.lua`, `admin_dgs.lua`).

## Server-Side Logic
- `ctg/ctg.server.blips.lua:L1-L83` — `refreshAllBlips()`:
  - Calls `updateDescriptionOnBlipsChange()` and `destroyElementsByType("blip")` (line 3), which destroys all **server-side** blip elements returned by `getElementsByType("blip")` (`ctg/ctg.server.main.lua:L173-L178`).
  - Creates 1 `createBlipAttachedTo` blip per connected player (hidden from that player via `setElementVisibleTo(blip, player, false)` at line 19).
  - When no gold carrier exists: creates 2 blips at `getLastGoldSpawn()` (icon `52`, plus red icon `0` size `1` ordering `10`).
  - When a gold carrier exists and teams are active: creates 2 hideout blips per team (icon `31` visible to own team, icon `23` visible to opposing team) plus 1 extra blip (icon `0` size `2` ordering `10`) visible only to the gold carrier.
  - When a gold carrier exists and teams are inactive: creates 2 hideout blips (icon `31` visible to all, icon `0` size `2` ordering `10` visible only to the gold carrier).
  - Called across `ctg.server.gold.lua`, `ctg.server.hideout.lua`, `ctg.server.main.lua`, `ctg.server.teams.lua`, `server/admin.control.lua`, and `server/respawn_manager.lua`.
- `ctg/ctg.server.main.lua:L222-L240` — `plotPointsFromClient` event handler:
  - Toggles server-side plotting of `goldSpawnPoints` (cyan blips) and `hideouts` (blue blips); calling again calls `refreshAllBlips()`.
- `ctg/server/location.db.lua:L1-L110`:
  - `pointsToPlot` and `blips` tables (`plotDistance = 60`, `plotLimit = 5`).
  - `plotPosition(x, y, z)` (`L5-L9`): `createBlip` line is commented out.
  - `destroyOldBlips()` (`L11-L18`): destroys tracked server-side blips.
  - `plotMainPoints()` (`L21-L32`): iterates `getAllLocations()`, calls `getLocations(x, y, z, 10)`, creates server-side blips where `#closeLocations > 5` (not currently wired to an event/command).
  - `locationFromClient` event (`L72-L92`): receives batched compact location arrays `{x, y, z, rx, ry, rz, speedMet}` from clients, calls `addLocation(location)` and `addPlotPoint(location)`, then `plotAllPositions()`.
  - `onResourceStart` (`L95-L103`): calls `clearLocations()`, resets `blips = {}`, schedules `plotAllPositions` once after 5,000 ms.
  - `onResourceStop` (`L105-L110`): calls `destroyOldBlips()`.
- `ctg/server/gather.players.lua:L94`: contains a server-side `createBlip(x, y, z, 0, 2, 0, 255, 255, 255, 0)`.

## Client-Side Logic, UI & Visuals
- `ctg/client/location.client.lua:L1-L235`:
  - Maintains client-local `locations` (ring buffer capped at `maxLocactions = 500`), `locationsToSend` (flushed to server via `triggerServerEvent("locationFromClient", resourceRoot, locationsToSend)` when `#locationsToSend > 10`), and `lastBlips` (`maxBlips = 5`).
  - `saveLocationsForAllPlayers()` (`L30-L56`): runs on a `500ms` timer (`L184`). For every player whose vehicle has all 4 wheels on the ground and is at least `minDistance = 5` from existing `locations`, calls `addLocation(newLocation)` into the client-side `location.repo.lua`.
  - `clientPlotPosition(x, y, z)` (`L133-L142`): creates a client-side blip (`icon = 0, size = 2, r = 120, g = 90, b = 255, a = 255, ordering = 0`), evicting the oldest if `#lastBlips > maxBlips`. Currently commented out at lines 35 and 39.
  - `plotAllPositions()` (`L144-L149`): calls `clientPlotPosition` for every entry in local `locations`.
  - `onClientResourceStart` (`L223-L227`) and `onClientResourceStop` (`L229-L233`): currently only print resource name to chat.
- `ctg/client/location.plotter.lua:L1-L217`:
  - Creates a DGS fullscreen window (`plotWindow`) drawing `img/san-fierro-h.png` and plotting `getAllLocations()` as dots via `DGS:dgsLineAddItem`.
  - At module load (`L180-L185`), calls `clearLocations()` and `readLocationsFromJsonFile(useClientFile)` (`useClientFile` is `true` only if `getPlayerName(localPlayer) == "Karl"`, otherwise `false` so it reads `locations.json`).
  - On `onClientResourceStart` (`L191-L196`), calls `bindPlotterKeys(source)` and `togglePlotterWindow()` (which opens the plotter window on start).
  - Binds `F7` (`up`) to `togglePlotterWindow` (`L201`). Registers `onPlayerJoin`/`onPlayerQuit` (server event names, though this is a client script).
  - Defines global `callReducer()` (`L101-L104`), overriding `callReducer()` from `ctg/shared/location.repo.lua:L129-L131`.
- `ctg/client/admin_dgs.lua:L350`: binds `F6` (`down`) to `toggleAdminWindow`. Cleans up `guiSetInputEnabled(false)` on `onClientResourceStop` (`L352-L356`).
- `ctg/client/keybinds.ui.lua:L7-L18`: renders a DGS overlay listing `F1`, `F2`, `F4`, `R`, `G`, `Z`, `X`, `LMB`, `RMB`, `C` (does not list `F6` or `F7`).

### Existing Function Key Bindings Across CTG
| Key | Side | File & Line | Behavior |
|-----|------|-------------|----------|
| `F1` | Server | `ctg/ctg.server.teams.lua:L265` | `switchToTeam1` |
| `F2` | Server | `ctg/ctg.server.teams.lua:L266` | `switchToTeam2` |
| `F3` | Client | `ctg/ctg.client.collision.lua:L148` | Only `unbindKey("F3")` (no active bind) |
| `F4` | Server | `ctg/ctg.server.vehicles.lua:L227` | `startVote` (next vehicle vote) |
| `F5` | — | Not bound in CTG | — |
| `F6` | Client | `ctg/client/admin_dgs.lua:L350` | `toggleAdminWindow` |
| `F7` | Client | `ctg/client/location.plotter.lua:L201` | `togglePlotterWindow` |
| `F8`–`F12` | — | Not bound in CTG | Note: MTA:SA reserves `F8` (console), `F11` (world map), `F12` (screenshot) |

Other non-function keys bound in CTG: `R` (`ctg.client.collision.lua:L144`), `G` (`client/gold.drop.client.lua:L19`), `X` (`client/temp_power_input.lua:L8`), `Z` (`server/catch.up.lua:L331`), `P` (`server/temp_power_manager.lua:L200`), `arrow_l`/`arrow_r` (`ctg.client.spectate.lua:L60-L61`), `mouse1`/`mouse2`/`C`/`lctrl`/`lshift`/`1`/`2`/`3` (`server/powers.controller.lua:L552-L567`).

## Shared Modules, Data & Events
- `ctg/shared/location.repo.lua:L1-L321`:
  - Module-local state: `locationsNotUsed`, `totalRead`, `current_id` (starts at `1`), `quadTree = QuadTree.new(-3500, 3500, -3500, 3500)`, `locationsInList = {}`, `locationsToInsert = {}`, `isAddingFromFile = false`, `callback = nil`.
  - `addLocation(location)` (`L23-L32`): assigns `location.id = current_id`, increments `current_id`, marks `location.new = true` when not loading from file, inserts into `quadTree` and `locationsInList`.
  - `getAllLocations()` (`L34-L36`): returns `locationsInList`.
  - `getLocations(x, y, z, radius)` (`L50-L52`): delegates to `quadTree:queryRadius({ x = x, y = y }, radius)`.
  - `clearLocations()` (`L38-L43`): clears `quadTree`, `locationsNotUsed`, `totalRead`, `locationsInList`. Does **not** reset `current_id`.
  - `readLocationsFromJsonFile(useClientFile)` (`L84-L127`): opens `locations.json` (or `getLastFilePath()` if `useClientFile` is true and file exists), parses via `fromJSON(content)`, pushes `{x, y, z, ry, rx, rz, speedMet}` (note `ry` and `rx` read from indices `4` and `5` respectively at `L113-L114`, whereas `convertLocationToSaveFormat` at `L183-L184` writes `rx` at index `4` and `ry` at index `5`), and calls `insertSomeLocationsAndWait()`.
  - `insertSomeLocationsAndWait()` (`L150-L179`): inserts up to `totalToInsertThisTime = 2000` points per tick via `setTimer(insertSomeLocationsAndWait, 1, 1)`, skipping duplicates (`containsLocation`) and points outside `isInsideMapArea`, and calling `updateNeighborsCnt(location)` on each inserted point.
  - `reduceLocationsInRepo(callback, cluster_distance, min_cluster_points, max_rotation_diff, astar_distance)` (`L12-L21`): calls `ClusterReducer:reduceLocations`, then **replaces** the repo contents by calling `clearLocations()` and re-adding the reduced points.
- `ctg/shared/quad.tree.lua:L1-L213`:
  - `QuadTree.new(xMin, xMax, yMin, yMax, capacity)` (default `capacity = 4`).
  - Provides `:add(pos)`, `:getAll(found)`, `:clear()`, `:remove(pos)`, `:contains(pos)`, `:searchClosest(pos, bestPoint, bestDistance)`, `:queryRange(range, found)`, `:queryRadius(center, radius, found)` (2D circle test on `x`/`y`).
- `ctg/shared/map.area.lua:L1-L17`:
  - Reads/writes `elementData` key `"mapArea"` on `resourceRoot`. `isInsideMapArea(x, y, z)` returns `true` when no map area is set.
- `ctg/shared/locations/reducer.cluster.lua:L1-L472`:
  - Defines `ClusterReducer` (DBSCAN-style chunked async reducer using `setTimer`, `chunk_size = 500`, `timer_delay = 100`).
  - Default parameters in `reduceLocations` (`L108-L115`): `epsilon = 10.0`, `minPts = 5`, `max_angle_diff_deg = 90.0`, `astar_distance = 7.0`.
  - `isInsideAngleDiffInterval` (`L31-L36`) unconditionally returns `true`.
  - Neighbor lookup (`L183`, `L383`) indexes `self.points[neighbor_ref.id]`, which assumes `point.id` equals its 1-based index in `self.points` (broken if `clearLocations()` was called previously without resetting `current_id`).
  - Centroid phase (`L230-L266`) chooses the existing member closest to the cluster mean (preferring `speedMet == true`) and does **not** attach the cluster size/member count to the resulting point.
  - Noise phase (`L269-L303`) keeps noise points farther than `epsilon` from all centroids.
- `ctg/shared/locations/reducer.meanPos.lua:L1-L110`:
  - Defines `MeanPosReducer` (`neighborsRadius = 10`, `totalToMarkAtTime = 500`). Sets `location.distance` and `location.neighbors`, and marks dense outlier points with `location.weak = true`.
- Custom events:
  - `locationFromClient` (client -> server, `ctg/client/location.client.lua:L45` -> `ctg/server/location.db.lua:L72-L92`).
  - `plotPointsFromClient` (client -> server handler at `ctg/ctg.server.main.lua:L223-L240`).
- `elementData` keys:
  - `"mapArea"` on `resourceRoot` (`ctg/shared/map.area.lua:L1`).

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- `ctg/meta.xml:L8`: `<file src="locations.json" />` (downloaded to clients).
- Shared/client script load order in `ctg/meta.xml`:
  - `L58-L61`: `shared/quad.tree.lua` (client & server), `shared/map.area.lua` (client & server)
  - `L111-L116`: `shared/locations/reducer.meanPos.lua`, `shared/locations/reducer.cluster.lua`, `shared/location.repo.lua` (each loaded on both server and client)
  - `L117`: `server/location.db.lua` (server)
  - `L129`: `client/location.plotter.lua` (client)
  - `L136`: `client/location.client.lua` (client)
  - `L138`: `client/keybinds.ui.lua` (client)
  - `L133`: `client/admin_dgs.lua` (client)

## Edge Cases & Current Lifecycle Handling
- **Async location loading:** `readLocationsFromJsonFile()` in `ctg/shared/location.repo.lua` inserts 2,000 points per timer tick (`setTimer(..., 1, 1)`), so on initial client startup `getAllLocations()` is partially populated until `insertingDone()` fires (~4 timer ticks for 7,077 points).
- **Client vs. server blip isolation:** `ctg/ctg.server.blips.lua` runs `destroyElementsByType("blip")` on the server, which only removes server-created blips. Client-created blips are visible strictly to the local player and persist until destroyed by client code or resource stop.
- **Resource stop/restart cleanup:** Client-side `ctg/client/location.client.lua:L229-L233` does not currently destroy `lastBlips` on `onClientResourceStop`. (MTA destroys elements created by a stopping resource automatically, though explicit cleanup is needed on toggle off.)
- **Existing `location.repo.lua` mutations:** `ClusterReducer:reduceLocations` mutates point objects directly (`p.visited`, `p.cluster_id`, `p.weak`), and `reduceLocationsInRepo` clears and overwrites `location.repo.lua`. `ctg/client/location.client.lua:L34` also continuously appends new runtime-recorded locations (up to `500ms` interval) into the same client `location.repo.lua`.
