# Research: Configurable Max Handicap in Admin GUI (`ctg-0007-admin-max-handicap`)

## Summary
The Capture the Gold handicap system lives in `ctg/server/catch.up.lua` and runs every 5 seconds via a server timer. It adjusts each player's vehicle `mass`, `maxVelocity`, and `engineAcceleration` based on three multiplicative factors: score percentage, distance-to-leader percentage, and gold-carrier percentage, normalized against the highest combined percentage and clamped at a floor.

Contrary to the story's initial assumption of a hardcoded ~60% max handicap, the handicap bounds are already stored in the `props.consts` table inside `ctg/ctg.server.properties.lua` (synced via `elementData` key `"props"` on `resourceRoot`):
- `handicapHandlingMinPercentage = 0.8` (score-based percentage floor, i.e., up to 20% score-based reduction)
- `handicapHandlingMaxForDistance = 0.5` (maximum distance-based reduction, scaling `distancePercentage` between `0.5` and `1.0`)
- `handicapTotalMinPercentage = 0.7` (overall combined `totalPercentage` floor, i.e., up to 30% net slowdown relative to original handling)
- `handicapHandlingExtraPercentage = 0` (read into an unused local variable)

There is currently **no** admin GUI field or dedicated admin event to view or edit any of the handicap constants at runtime. Existing runtime-configurable global `props.consts` fields in the admin GUI (`admin_dgs.lua` + `admin.control.lua`) follow a pattern using `updateProps("consts.<key>", value)` on the server and `updatePropsFieldsUI()` with `onClientElementDataChange` on the client.

## Architecture & Components Involved
- Components touched: Server (`ctg/server/catch.up.lua`, `ctg/server/admin.control.lua`, `ctg/ctg.server.goldcarrier.lua`, `ctg/ctg.server.main.lua`), Client (`ctg/client/admin_dgs.lua`), Shared/Config (`ctg/ctg.server.properties.lua`, `ctg/data/score.shared.lua`), Manifest (`ctg/meta.xml`).
- External resources involved: `dgs` (admin GUI framework), `easytext` (`displayMessageForPlayer` used for percentage readout in `catch.up.lua`), `scoreboard` (`ScorePercentage` column in `ctg/server/scoreboard.lua`).

## Server-Side Logic
- **Periodic Handicap Loop** - `ctg/server/catch.up.lua:L262-L272`, `L312-L322`
  - `onResourceStart` creates `checkScoresTimer = setTimer(compareScores, 5000, 0)`.
  - `onResourceStop` kills `checkScoresTimer` if valid.
  - `compareScores()` computes `scorePercentageForPlayers(getElementsByType("player"))`, toggles the catch-up notification display (`Press Z to catch up`), and calls `handicapHandling(playersWithScore)`.

- **Score Percentage Calculation** - `ctg/server/catch.up.lua:L146-L166`
  - `scorePercentageForPlayers(players)` finds `bestScore` via `getScoreForCatchup(player)` (which delegates to `getPlayerScore(player)` at `L325-L327`).
  - Computes `percentage = score / bestScore` for each player. (When `bestScore == 0`, Lua produces `nan` / `inf` for `score / bestScore`.)

- **Distance-to-Leader Percentage** - `ctg/server/catch.up.lua:L107-L144`
  - `playersWithDistanceToLeader(playersWithScore)` measures 3D distance from each player to `getGoldCarrier()` (or `0` when there is no carrier).
  - Uses `distanceLimit = 300` and `maxDistanceHandicap = getConst().handicapHandlingMaxForDistance` (`0.5`).
  - When `biggestDistanceInLimit > 0`, computes:
    - `distancePercentBeforeCap = math.min((player.distance + extraDistanceToAdd) / distanceLimit, 1)`
    - `distancePercentage = (1 - maxDistanceHandicap) + distancePercentBeforeCap * maxDistanceHandicap`
  - Otherwise `distancePercentage = 1`.

- **Adjusted Score Percentage (Score Handicap)** - `ctg/server/catch.up.lua:L92-L105`
  - `adjustedScorePercentageForPlayers(playersWithScore)` finds `lowestPercentage` (initialized to `1`).
  - Line `L100` reads `local maxPercentage = 1 + getConst().handicapHandlingExtraPercentage` (unused).
  - Line `L102-L103` computes `handlingPercentage = 1 - (player.percentage - lowestPercentage)` and clamps it with `player.scorePercentage = math.max(handlingPercentage, getConst().handicapHandlingMinPercentage)`.

- **Gold Carrier Percentage** - `ctg/server/catch.up.lua:L80-L90`
  - `goldCarrierPercentageForPlayers(players)` checks `if player == getGoldCarrier()` (comparing the entry table `{player=..., distance=..., percentage=..., scorePercentage=...}` against the player element returned by `getGoldCarrier()`). Because of this type mismatch, the `else` branch runs for all entries (`goldCarrierPercentage = 1`, `extraGoldMass = 0`).

- **Vehicle Size Compensation & Total Percentage Clamp** - `ctg/server/catch.up.lua:L30-L78`
  - `handicapHandling(playersWithScore)` computes `combinedPercentage = player.scorePercentage * player.distancePercentage * player.goldCarrierPercentage` and tracks `highestCombinedPercentage` and `highestPercentagePlayer`.
  - Computes `extraPercentage = calculateExtraVehiclePercentage(maxSpeed)` for `highestPercentagePlayer`'s vehicle (`2` if `maxSpeed < 50`, `1` if `maxSpeed > 200`, linear `(7/3) - (maxSpeed / 150)` in between).
  - Normalizes via `coeffToMakeHighestGoTo100 = extraPercentage / highestCombinedPercentage`.
  - Line `L57-L58`:
    - `local total = coeffToMakeHighestGoTo100 * (player.scorePercentage * player.distancePercentage * player.goldCarrierPercentage)`
    - `player.totalPercentage = math.max(total, getConst().handicapTotalMinPercentage)`
  - Displays the three percentages on the right edge of each player's screen via `showPercentageForPlayer` (`L7-L12`), then calls `changeHandlingForPlayer(player.player, player.extraGoldMass, player.totalPercentage)` (`L14-L28`).

- **Applying Vehicle Handling** - `ctg/server/catch.up.lua:L14-L28`
  - Fetches `originalHandling = getOriginalHandling(getElementModel(vehicle))`.
  - Sets `mass = originalHandling["mass"] + extraGoldMass`, `maxVelocity = originalHandling["maxVelocity"] * totalPercentage`, and `engineAcceleration = originalHandling["engineAcceleration"] * totalPercentage`.

- **Gold Carrier Handling (Separate System)** - `ctg/ctg.server.goldcarrier.lua:L115-L164`
  - `setVechicleHandling(carrier)` stores current handling in `vechicleHandlingLookup[vehicleId]`, adds `getConst().goldMass` to `mass`, adjusts `centerOfMass`, and multiplies `engineAcceleration` and `brakeDeceleration` by `getConst().goldHandlingCoeff` (`maxVelocity` line `L161` is commented out).
  - `removeVechicleHandling(oldCarrier)` restores those values from `vechicleHandlingLookup[vehicleId]`.

- **Admin Server Handlers & Authorization** - `ctg/server/admin.control.lua:L1-L10`, `L257-L384`
  - Registered custom events: `fromClientSetPlayerMoney`, `fromClientSetPlayerScore`, `fromClientSetPlayerRank`, `savePropsFromServer`, `adminSetGoldStealMode`, `adminTogglePlayerInvulnerable`, `adminSetPlayerHeadStart`, `adminSetHeadStartDistanceRange`, `adminSetStealShieldSeconds`.
  - `isAuthorizedAdmin(player)` (`L271-L285`) checks membership in the `"Admin"` ACL group or `hasObjectPermissionTo(player, "command.ban", false)`.
  - Currently, only `adminSetGoldStealMode` (`L287-L309`) calls `isAuthorizedAdmin(client)`. Other handlers (`savePropsFromServer`, `adminTogglePlayerInvulnerable`, `adminSetPlayerHeadStart`, `adminSetHeadStartDistanceRange`, `adminSetStealShieldSeconds`) do not perform an `isAuthorizedAdmin(client)` check.
  - Existing global `props.consts` admin handlers follow this pattern:
    - `adminSetHeadStartDistanceRange` (`L347-L367`): parses `tonumber`, rejects `nil` / `NaN`, clamps integers to `[0, 100]`, checks `minP <= maxP`, calls `updateProps("consts.headStartMinGoldDistanceRatio", minP / 100)` and `updateProps("consts.headStartMaxGoldDistanceRatio", maxP / 100)`, logs via `outputDebugString`, broadcasts chat message to `root`.
    - `adminSetStealShieldSeconds` (`L370-L384`): parses `tonumber`, rejects `nil` / `NaN`, clamps to `[0, 60]`, converts to ms, calls `updateProps("consts.tillbakaKakatime", ms)`, logs via `outputDebugString`, broadcasts chat message to `root`.
  - `savePropsFromServer` (`L257-L269`): replaces `elementData(resourceRoot, "props")` with the entire client-sent `props` table and writes a timestamped `props_backup_<timestamp>.txt` file.

- **Debug Command** - `ctg/ctg.server.main.lua:L573-L593`
  - `/param <name> <value>` modifies fields on the table returned by `getConst()` (`coeff`, `height`, `mass`, `damage`). It does not expose any `handicap*` keys and does not call `setElementData` / `updateProps`.

## Client-Side Logic, UI & Visuals
- **Admin DGS Panel** - `ctg/client/admin_dgs.lua:L1-L430`
  - Toggled via `F6` (`bindKey("F6", "down", toggleAdminWindow)` at `L410`) with no client-side admin check.
  - Creates a `500 x 700` DGS window (`L211`) with five tabs:
    - `Players` (`L226-L333`): player gridlist, `Toggle Super Catchup`, `Set Score`, `Fix & Respawn Player`, `Toggle Invulnerable`, `Teleport Selected to Destination`, per-player `Head Start %`, and global `HS Gold Dist %` (`hsMinDistEdit`, `hsMaxDistEdit`, `Set Global Dist %`).
    - `Gold` (`L335-L361`): gold spawn/respawn buttons and `Steal Shield Duration (s)` (`stealShieldEdit`, `Set Shield Time`).
    - `Momentum` (`L363-L365`): steal mode toggle (`adminSetGoldStealMode`) and dynamic rows for every key in `localConsts.momentum` (`refreshMomentumTab`, `L153-L188`).
    - `Game State` (`L367-L371`): `Save Score & Teams` / `Load Score & Teams`.
    - `Temp Powers` (`L373-L386`): dynamic quota edit fields for `TemporaryPowerups`.
  - Bottom bar (`L389-L404`): `Save Props` (updates only `localConsts.momentum` from `momentumRows`, then triggers `savePropsFromServer`) and `Close`.
  - `updatePropsFieldsUI()` (`L121-L138`) reads `getElementData(resourceRoot, "props").consts` and refreshes `hsMinDistEdit`, `hsMaxDistEdit`, and `stealShieldEdit` unless currently focused. Called on window open (`L361`) and inside `onClientElementDataChange` for `resourceRoot` when `dataName == "props"` (`L140-L146`).
  - `closeAdminWindow()` (`L190-L204`) destroys the window, hides the cursor, disables GUI input, and clears element references.
  - `onDgsFocus` / `onDgsBlur` (`L214-L223`) toggle `guiSetInputEnabled` for `dgs-dxedit` fields so typing does not trigger game keybinds.

- **Client Catch-up File** - `ctg/client/catch.up.client.lua:L1-L180`
  - Handles the `startCatchUp` / `stopCatchUp` events for the active catch-up throw/camera sequence (`Z` key). It does not participate in handicap calculation or handling updates.

## Shared Modules, Data & Events
- **Properties & Helpers** - `ctg/ctg.server.properties.lua:L1-L250`
  - Loaded on both server and client in `ctg/meta.xml:L55-L56`.
  - Initializes `setElementData(resourceRoot, "props", props)` (`L216`).
  - Handicap constants under `props.consts` (`L27-L30`):
    - `handicapHandlingExtraPercentage = 0`
    - `handicapHandlingMaxForDistance = 0.5`
    - `handicapHandlingMinPercentage = 0.8`
    - `handicapTotalMinPercentage = 0.7`
  - Related gold constant: `goldHandlingCoeff = 0.8` (`L45`).
  - Helper functions:
    - `getConst()` (`L218-L220`): returns `getElementData(resourceRoot, "props").consts`.
    - `getPowerConst()` (`L222-L224`): returns `getElementData(resourceRoot, "props").powers`.
    - `getProps(key)` (`L227-L235`): splits dot-delimited key and traverses `props`.
    - `updateProps(key, value)` (`L238-L250`): splits dot-delimited key, sets the nested value, and calls `setElementData(resourceRoot, "props", props)` to sync to all clients.

- **Score Data** - `ctg/data/score.shared.lua:L1-L101`
  - Stores player score under element data key `"Score"`, total score on `resourceRoot` under `"TotalScore"`, and `"ScorePercentage"` (used by `scoreboard.lua`, separate from `catch.up.lua`'s `scorePercentage`).
  - `getPlayerScore(player)` (`L61-L63`) returns `getElementData(player, "Score")`.

- **Existing Custom Events (Admin Props Pattern)**
  - `adminSetHeadStartDistanceRange` (client -> server, `resourceRoot`)
  - `adminSetStealShieldSeconds` (client -> server, `resourceRoot`)
  - `savePropsFromServer` (client -> server, `resourceRoot`)
  - `adminSetGoldStealMode` (client -> server, `resourceRoot`)
  - `onClientElementDataChange` on `resourceRoot` with `dataName == "props"` (automatic MTA sync when `updateProps` calls `setElementData`).

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- Relevant script load order in `ctg/meta.xml`:
  - `ctg/ctg.server.properties.lua` (server & client): `ctg/meta.xml:L55-L56`
  - `ctg/server/admin.control.lua` (server): `ctg/meta.xml:L110`
  - `ctg/server/catch.up.lua` (server): `ctg/meta.xml:L122`
  - `ctg/client/admin_dgs.lua` (client): `ctg/meta.xml:L135`
  - `ctg/client/catch.up.client.lua` (client): `ctg/meta.xml:L145`
- No map elements or EDF definitions are involved in the handicap system.

## Edge Cases & Current Lifecycle Handling
- **Resource Restart / Reload**: `props` is reset to the hardcoded defaults in `ctg/ctg.server.properties.lua` on every resource start (`L216`). Changes made via `updateProps` are in-memory only and are not persisted across restarts. (Only `savePropsFromServer` writes a `props_backup_<timestamp>.txt` file, which is never read back.)
- **Dual-Side Initialization**: Because `ctg/ctg.server.properties.lua` is loaded on both server and client, `setElementData(resourceRoot, "props", props)` executes on the client as well when a client loads the resource.
- **`localConsts` Caching in Admin GUI**: `localConsts` in `ctg/client/admin_dgs.lua` is populated only inside `refreshMomentumTab()` (`L176`). Updating `"props"` via `updateProps()` fires `onClientElementDataChange` and refreshes `updatePropsFieldsUI()`, but does not refresh `localConsts`. Clicking `Save Props` sends the cached `localConsts` back via `savePropsFromServer`, which overwrites the server's `"props"` table.
- **Persistence on Player Quit/Join**: `ctg/server/persistence.lua` saves/restores player `Score`, team, position, rotation, and vehicle model by serial; handicap values are recomputed dynamically every 5 seconds from current scores and positions.
- **Empty / Zero-Score Edge Case**: In `scorePercentageForPlayers` (`ctg/server/catch.up.lua:L162`), `score / bestScore` is not guarded against `bestScore == 0`.
- **Backup Files in `ctg/`**: Several `ctg/props_backup_*.txt` files exist in the repository from past `Save Props` clicks, all showing the same default handicap values (`0`, `0.5`, `0.8`, `0.7`).
