# Research: Hideout Area Marker (`ctg-0008-hideout-area-marker`)

## Summary
Today, both teams' hideout blips are created and managed server-side in `ctg/ctg.server.blips.lua` inside `refreshAllBlips()`. When teams are active and a Gold Carrier exists, each team's hideout receives two server-side blips placed at the exact hideout coordinates:
- Icon `31` (green house/hideout marker) visible only to members of the owning team.
- Icon `23` (skull) visible only to members of the opposing team.

There are currently **no** `createRadarArea` calls anywhere in `ctg/`. Hideout state is stored as `elementData` on each native MTA team element under `HIDEOUT_DATA_KEY` and cached in `ctg/data/hideout.shared.lua`. Drivable-position data is loaded from `locations.json` into a shared `QuadTree` in `ctg/shared/location.repo.lua` (available on both server and client). Water checks in the codebase currently use only `isElementInWater` on live player/vehicle elements; neither `getWaterLevel` nor `testLineAgainstWater` is used anywhere in `ctg/`.

## Architecture & Components Involved
- Components touched: Server (`ctg/ctg.server.blips.lua`, `ctg/ctg.server.hideout.lua`, `ctg/ctg.server.teams.lua`, `ctg/ctg.server.main.lua`, `ctg/ctg.server.properties.lua`, `ctg/server/distance.meter.lua`, `ctg/server/powerups/hidemap.power.lua`, `ctg/ctg.server.waterdetect.lua`), Client (`ctg/client/speed_warning.lua`, `ctg/client/events.lua`), Shared & Data (`ctg/data/hideout.shared.lua`, `ctg/data/hideout.server.lua`, `ctg/shared/location.repo.lua`, `ctg/shared/map.area.lua`), Maps & manifest (`ctg/meta.xml`, `ctg/ctg.edf`).
- External resources involved: `easytext` (used by `distance.meter.lua` for target description text), `scoreboard`, `votemanager`, `dgs` (declared in `ctg/meta.xml:3-6`, not directly used for hideout blips).

## Server-Side Logic
- **`refreshAllBlips()`** - `ctg/ctg.server.blips.lua:1-83`
  - Line 2: Calls `updateDescriptionOnBlipsChange()` (in `ctg/server/distance.meter.lua`).
  - Line 3: Calls `destroyElementsByType("blip")` (destroys **all** blips in the resource/world before recreating them).
  - Lines 5-20: Creates attached blips for all players (icon `0`; default color for Gold Carrier, gray `128,128,128` if no team, team RGB otherwise), hidden from the player themselves.
  - Lines 22-30: When there is no Gold Carrier, creates icon `52` and an extra icon `0` red blip at `getLastGoldSpawn()`.
  - Lines 31-58: When a Gold Carrier exists and `isTeamsActivated()` is true, iterates over `getTeams()`. For each team with a `hideout`:
    - Line 41: `ownTeamHideoutBlip = createBlip(posX, posY, posZ, 31, 1, 255, 0, 0, 255, 5)`
    - Line 42: `otherTeamHideoutBlip = createBlip(posX, posY, posZ, 23, 1, 255, 0, 0, 255, 5)`
    - Lines 43-44: Sets both blips invisible to `root`.
    - Lines 45-47: Sets `ownTeamHideoutBlip` visible to members of `team.team`.
    - Lines 48-50: Sets `otherTeamHideoutBlip` visible to members of `team.otherTeam.team`.
    - Lines 52-56: If `team.team == goldCarrierNativeTeam`, creates an additional red icon `0` blip (size `2`, ordering `10`) visible only to `getGoldCarrier()`.
  - Lines 59-70: When a Gold Carrier exists and teams are **not** activated, uses `getTeams()[1]`'s hideout and creates icon `31` (size `2`, ordering `5`) visible to everyone, plus an extra red icon `0` blip visible only to `getGoldCarrier()`.
  - Lines 73-82: Iterates players and reads `getPlayerCurrentTarget(player)`, with commented-out blip creation.
  - No `createRadarArea` elements are created or destroyed anywhere in this function or elsewhere in `ctg/`.

- **Hideout creation, removal & hit detection** - `ctg/ctg.server.hideout.lua:1-85`
  - `setHideouts(spawns)` (`L3-L5`): Stores map hideout EDF elements in local `hideouts`.
  - `spawnNewHideoutForTeam(team, otherTeamsHideout)` (`L7-L35`): Picks a hideout element relative to the Gold Carrier (or mean player position), excluding the other team's hideout when `otherTeamsHideout` is passed, creates a red `"checkpoint"` marker of size `2.0` at `posX, posY, posZ`, and calls `setTeamHideout(...)`.
  - `spawnNewHideout()` (`L37-L58`): Early-returns if `getTeamHideout(teams[1])` already exists. Otherwise calls `removeOldHideout()`, spawns a hideout for each team if `isTeamsActivated()` (or shares `teams[1]`'s hideout across all teams otherwise), and calls `refreshAllBlips()`.
  - `removeOldHideout()` (`L60-L72`): Loops over `getTeams()`, destroys `hideout.marker` if valid, calls `setTeamHideoutObj(team, nil)`, and calls `refreshAllBlips()`.
  - `markerHit(markerHit, matchingDimension)` (`L74-L84`): Handler for `onPlayerMarkerHit`. If `source == getGoldCarrier()` and `markerHit == hideout.marker`, calls `goldDelivered(player)`.

- **Team state & hideout accessors** - `ctg/ctg.server.teams.lua:1-289`
  - `getTeams()` (`L39-L41`): Returns `{ team1, team2 }`.
  - `isTeamsActivated()` (`L43-L45`): Returns true when both `team1.members` and `team2.members` have length `> 0`.
  - `setTeamHideoutObj(team, hideout)` (`L71-L73`): Delegates to `setHideoutData(team.team, hideout)`.
  - `setTeamHideout(team, edl, position, marker, desc)` (`L75-L84`): Builds `{ edl = edl, pos = { x = position.x, y = position.y, z = position.z }, marker = marker, desc = desc }` and stores it via `setTeamHideoutObj`.
  - `getTeamHideout(team)` (`L86-L88`): Delegates to `getHideoutData(team.team)`.
  - `getPlayerHideout(player)` (`L90-L99`): Returns `getTeamHideout(getCtgTeam(player))` if teams are active, otherwise `getTeamHideout(getTeams()[1])`.
  - `removeFromTeam(player)` (`L157-L163`): Removes player from team, updates activation/labels, calls `refreshAllBlips()`. (Note: references `team` local which is not defined in that function.)
  - `switchToTeam(team, player, autoJoinRest)` (`L172-L188`): Updates team membership, calls `setPlayerTeam`, optionally auto-joins un-teamed players, and calls `refreshAllBlips()`.
  - `unbindTheKeys()` (`L283-L289`): `onPlayerQuit` handler; unbinds F1/F2 and calls `removeFromPreviousTeam(source)` (does not call `refreshAllBlips()`, though `quitPlayer` in `ctg.server.main.lua` does).

- **Game loop & element cleanup** - `ctg/ctg.server.main.lua`
  - `goldPickedUp(player)` (`L11-L21`): Calls `changeGoldCarrier(player)` and `spawnNewHideout()`.
  - `destroyElementsByType(elementType)` (`L173-L178`): Calls `destroyElement` on every element returned by `getElementsByType(elementType)`.
  - `plotPointsFromClient` handler (`L222-L240`): Toggles debug blips for `goldSpawnPoints` and `hideouts`; resets by calling `refreshAllBlips()`.
  - `joinHandler()` (`L242-L269`): `onPlayerJoin` handler; restores saved state or spawns player, then calls `refreshAllBlips()`.
  - `goldDelivered(player)` (`L306-L328`): Sets `isVictorySequenceActive`, stores `lastOldHideout = getPlayerHideout(player).edl`, awards points/money, starts victory sequence (or calls `activeRoundFinished`).
  - `forceNextRound()` (`L340-L350`): Cancels victory/transition timers, calls `removeOldHideout()`, resets round vars, schedules next gold.
  - `activeRoundFinished(oldHideout)` (`L354-L369`): Calls `removeOldHideout()`, resets round vars, starts post-delivery transition.
  - `resetGame()` (`L379-L395`): Cancels timers, calls `removeOldHideout()`, `removeOldGold()`, resets scores, respawns players, schedules next gold.
  - `playerDied(player)` (`L397-L418`): If carrier died, clears carrier, respawns gold, calls `refreshAllBlips()`.
  - `quitPlayer(quitType)` (`L481-L494`): `onPlayerQuit` handler; if carrier quit, calls `removeOldHideout()`, spawns gold at vehicle position, destroys vehicle, clears `goldCarrier` (local/global), then calls `refreshAllBlips()`.

- **Other callers of `refreshAllBlips()`**
  - `ctg/ctg.server.gold.lua:135, 184, 199, 245, 265`
  - `ctg/ctg.server.main.lua:226, 266, 404, 444, 492`
  - `ctg/ctg.server.teams.lua:162, 187`
  - `ctg/server/admin.control.lua:111`
  - `ctg/server/respawn_manager.lua:49`

- **Target description & distance tracking** - `ctg/server/distance.meter.lua:1-55`
  - `updateDescriptionOnBlipsChange()` (`L12-L53`): Called from `refreshAllBlips()`. For each player when a Gold Carrier exists, sets the static target for the Gold Carrier to `hideout.pos` (their own hideout) and the moving target for other players to the Gold Carrier. Displays `hideout.desc` (or `"Your hideout"`) via `easytext`.

- **Hide map power-up** - `ctg/server/powerups/hidemap.power.lua:1-32`
  - Lines 20 and 25: Calls `setPlayerHudComponentVisible(otherPlayer, "radar", false)` / `true` for opponents.

- **Water detection** - `ctg/ctg.server.waterdetect.lua:1-29`
  - Only checks `isElementInWater(player)` on a 3000ms timer. No `getWaterLevel` or `testLineAgainstWater` calls exist anywhere in `ctg/`.

## Client-Side Logic, UI & Visuals
- **Opponent hideout proximity check** - `ctg/client/speed_warning.lua:183-206, 269-274`
  - `getOpponentHideoutPos()` (`L183-L206`): Reads `getHideoutData(team)` directly for the opposing native team element (falling back to `teams[1]`) and returns `hideout.pos.x, hideout.pos.y, hideout.pos.z`.
  - Used in `onClientRender` (`L269-L274`) to compute `minDist` for the low-speed warning icon pulsation frequency.
  - Note: No client-side hideout blips or radar areas exist today.
- **Custom client events** - `ctg/client/events.lua:1-15`
  - Registers: `powerStateChangedClient`, `powerupStateChangedClient`, `goldCarrierCleared`, `makeGhostFromServer`, `unmakeGhostFromServer`, `startCatchUp`, `stopCatchUp`, `onClientRoundCountdownStart`, `onClientRoundCountdownStop`, `onClientGoldPreviewStart`, `onClientGoldPreviewStop`.
- **Client radar/HUD visibility**
  - `ctg/client/energy.ui.lua:86` hides individual HUD components; `ctg/client/victory.client.lua:125, 171, 177` toggles `"all"` HUD components during victory sequence.
- **Client ground/raycast helpers (existing patterns)**
  - `ctg/client/gold.drop.client.lua:7` and `ctg/client/location.client.lua:26` use `getGroundPosition(x, y, z)`.
  - `ctg/client/gold.tether.lua:61` uses `processLineOfSight(...)`.

## Shared Modules, Data & Events
- **Hideout data synchronization** - `ctg/data/hideout.shared.lua:1-23` and `ctg/data/hideout.server.lua:1-4`
  - `HIDEOUT_DATA_KEY = "HIDEOUT_DATA_KEY"` stored as `elementData` on each native MTA `team` element via `setHideoutData(teamElement, hideout)`.
  - `cachedHideouts[teamElement]` caches values locally on both server and client.
  - `getHideoutData(teamElement)` returns `cachedHideouts[teamElement]` if truthy, otherwise falls back to `getElementData(teamElement, HIDEOUT_DATA_KEY)` (converting `false` to `nil`).
  - Stored table shape (`ctg/ctg.server.teams.lua:76-81`): `{ edl = edl, pos = { x = ..., y = ..., z = ... }, marker = marker, desc = desc }`.
- **Configuration properties** - `ctg/ctg.server.properties.lua:1-250`
  - `props` table is stored on `resourceRoot` via `setElementData(resourceRoot, "props", props)` (`L219`) and synced to clients.
  - `getConst()` (`L221-L223`), `getPowerConst()` (`L225-L227`), `getProps(key)` (`L230-L238`), `updateProps(key, value)` (`L241-L250`).
  - Existing hideout constant: `hideoutSpawnDistance = 1000` (`L16`).
- **Drivable location repository & map bounds** - `ctg/shared/location.repo.lua:1-321`, `ctg/shared/map.area.lua:1-17`
  - Both `quad.tree.lua`, `map.area.lua`, and `location.repo.lua` are loaded on **both** server and client in `ctg/meta.xml`.
  - `locations.json` is listed as `<file src="locations.json" />` in `ctg/meta.xml:8`.
  - `getLocations(x, y, z, radius)` (`L50-L52`) queries the `QuadTree` within a 2D radius around `{ x, y }`.
  - `getAllLocations()` (`L34-L36`) returns all loaded drivable locations.
  - `isInsideMapArea(x, y, z)` (`ctg/shared/map.area.lua:11-17`) checks `{ xMin, xMax, yMin, yMax }`.
  - Note: `mapChanged()` is called server-side in `ctg/ctg.server.main.lua:215`; clients do not automatically populate `locationsInList` unless `readLocationsFromJsonFile()` is called client-side.

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- **Relevant script load order in `ctg/meta.xml`**:
  - `L53-L55`: `data/hideout.shared.lua` (server & client), `data/hideout.server.lua` (server).
  - `L57-L58`: `ctg.server.properties.lua` (server & client).
  - `L61-L64`: `shared/quad.tree.lua` (client & server), `shared/map.area.lua` (server & client).
  - `L66`: `ctg.server.waterdetect.lua` (server).
  - `L71-L74`: `ctg.server.blips.lua`, `ctg.server.teams.lua`, `ctg.server.hideout.lua`, `ctg.server.main.lua` (server).
  - `L118-L119`: `shared/location.repo.lua` (server & client).
  - `L158`: `ctg.client.goldcarrier.lua` (client).
  - `L41`: `client/speed_warning.lua` (client).
  - `L30`: `client/events.lua` (client).
- **EDF definition** - `ctg/ctg.edf:12-19`:
  - Defines `<element name="hideout">` with `position` (`coord3d`), `type` (`checkpoint,ring`), `size`, `color`, and `desc`.

## Edge Cases & Current Lifecycle Handling
- **Full blip wipe on every refresh**: `refreshAllBlips()` calls `destroyElementsByType("blip")` (`ctg/ctg.server.blips.lua:3`). Any server-side blips are wiped and recreated on every refresh; radar areas are not touched by `destroyElementsByType("blip")`.
- **Caching quirk in `hideout.shared.lua`**: `getHideoutData` returns `cachedHideouts[teamElement]` whenever it is truthy (`ctg/data/hideout.shared.lua:13-15`). On clients, `setCachedHideout` is never called automatically via `onClientElementDataChange`, so clients rely on `getElementData(teamElement, HIDEOUT_DATA_KEY)` whenever `cachedHideouts[teamElement]` is nil. On the server, `setHideoutData` updates both `elementData` and `cachedHideouts`.
- **No `onResourceStop` cleanup for blips/hideouts**: `ctg/ctg.server.blips.lua` and `ctg/ctg.server.hideout.lua` do not register `onResourceStop` handlers (MTA automatically cleans up elements parented to `resourceRoot` on resource stop).
- **Round transitions & resets**: `activeRoundFinished`, `forceNextRound`, and `resetGame` all call `removeOldHideout()`, which destroys the hideout marker, sets hideout data to `nil`, and calls `refreshAllBlips()`.
- **Player join / team switch / quit**:
  - `joinHandler` (`ctg/ctg.server.main.lua:266`) calls `refreshAllBlips()`.
  - `switchToTeam` (`ctg/ctg.server.teams.lua:187`) calls `refreshAllBlips()`.
  - `quitPlayer` (`ctg/ctg.server.main.lua:481-493`) calls `removeOldHideout()` if the quitter was the Gold Carrier, and always calls `refreshAllBlips()`.
  - In `ctg/ctg.server.teams.lua:157-163`, `removeFromTeam(player)` references an undefined `team` variable before calling `refreshAllBlips()`.
- **Non-team mode**: When `isTeamsActivated()` is false, all players share `getTeams()[1]`'s hideout and see icon `31` (no skull icon `23` is created).
- **`speed_warning.lua` reads exact hideout coordinates**: `getOpponentHideoutPos()` (`ctg/client/speed_warning.lua:183-206`) reads `hideout.pos` directly from `getHideoutData(team)`.
