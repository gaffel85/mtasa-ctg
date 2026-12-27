# Research: Admin Per-Player Invulnerable Mode with Upside-Down Respawn (`ctg-0002`)

## Summary
- The admin panel (`ctg/client/admin_dgs.lua`) is opened with `F6` and uses DGS tabs; its **Players** tab currently displays two columns (`Player`, `Power` for `hasSuperCatchup`) and controls for toggling Super Catchup, setting score, fixing/respawning a player, and teleporting a player to another player.
- There is currently **no** per-player invulnerability toggle, server event, or `elementData` key for player invulnerability.
- Existing `elementData` key `"invulnerable"` is set **only** on vehicles during victory sequences (`ctg/server/victory.manager.lua`) and cleared globally at the end of every victory sequence (`setElementData(veh, "invulnerable", nil)`). Nothing in the codebase reads that `"invulnerable"` elementData key.
- Damage-proofing is currently applied transiently via `setVehicleDamageProof(vehicle, true/false)` in three places: rewind respawn (`ctg/server/respawn_manager.lua`), super catch-up teleport/release (`ctg/server/super_catchup_manager.lua`), and client fallback repair (`ctg/ctg.client.collision.lua`). All three unconditionally call `setVehicleDamageProof(vehicle, false)` on completion/release.
- Player health is continuously synced from vehicle health on the client (`syncVehicleHealthToPed` in `ctg/ctg.client.collision.lua`), running both on `onClientVehicleDamage` and on a 500ms timer.
- Normal player death flows through `onPlayerWasted` on the server (`playerWastedMain` -> `playerDied` in `ctg/ctg.server.main.lua`, dropping gold if carrier and starting a 4-second fallback spawn timer) and `onClientPlayerWasted` on the client (`paralyzeAndRepairCar` in `ctg/ctg.client.collision.lua`, which performs a 2-second rewind via `onRespawnOnDamageTeleport` / `onRespawnOnDamageRelease` in `ctg/server/respawn_manager.lua`).
- Upside-down detection currently exists only on the client as a 1-second timer in `ctg/ctg.client.collision.lua` checking `(rx > 90 and rx < 270) or (ry > 90 and ry < 270)` to show the `"Press 'R' to flip your vehicle!"` DX text.
- Admin authorization helper `isAuthorizedAdmin(player)` already exists locally in `ctg/server/admin.control.lua`, checking membership in the `"Admin"` ACL group or `hasObjectPermissionTo(player, "command.ban", false)`. It is currently used only by `adminSetGoldStealMode`.

## Architecture & Components Involved
- Components touched:
  - Server: `ctg/server/admin.control.lua`, `ctg/server/respawn_manager.lua`, `ctg/server/super_catchup_manager.lua`, `ctg/server/victory.manager.lua`, `ctg/ctg.server.main.lua`, `ctg/ctg.server.vehicles.lua`, `ctg/ctg.server.waterdetect.lua`, `ctg/server/cleaner.server.lua`, `ctg/server/ghost.server.lua`, `ctg/server/persistence.lua`
  - Client: `ctg/client/admin_dgs.lua`, `ctg/ctg.client.collision.lua`
  - Shared / Data: `ctg/data/stealmode.shared.lua` (existing reference pattern for admin-controlled state synced via `elementData`)
  - Resource Manifest: `ctg/meta.xml`
- External resources involved: `dgs` (used by `ctg/client/admin_dgs.lua` via `exports.dgs`)

## Server-Side Logic

### Admin Panel Events & Authorization — `ctg/server/admin.control.lua`
- `ctg/server/admin.control.lua:L1-L6`: Registers server events `fromClientSetPlayerMoney`, `fromClientSetPlayerScore`, `fromClientSetPlayerRank`, `savePropsFromServer`, `adminSetGoldStealMode`. Additional events (`adminSpawnGoldAt10sAgo`, `adminRespawnGoldClosest`, `adminRespawnGoldLast`, `adminRespawnGoldRandomNearby`, `adminFixPlayer`, `adminTeleportPlayerToPlayer`, `saveGameState`, `loadGameState`) are registered inline later in the file.
- `ctg/server/admin.control.lua:L267-L281`: `local function isAuthorizedAdmin(player)`:
  - Returns `false` if `not isElement(player)`.
  - Checks `getPlayerAccount(player)` -> if non-guest, checks `aclGetGroup("Admin")` and `isObjectInACLGroup("user." .. getAccountName(acc), adminGroup)`.
  - Falls back to `hasObjectPermissionTo(player, "command.ban", false)`.
- `ctg/server/admin.control.lua:L283-L305`: `adminSetGoldStealMode` handler on `resourceRoot` is the only existing admin handler calling `isAuthorizedAdmin(client)`. Other handlers in this file (e.g., `adminFixPlayer` at `L75-L91`, `fromClientSetPlayerScore` at `L18-L26`) do not call `isAuthorizedAdmin`.
- `ctg/server/admin.control.lua:L93-L125`: `fixPlayer(targetPlayer)` drops the gold if `targetPlayer == getGoldCarrier()`, destroys any occupied vehicle, calls `spawn(targetPlayer, false)`, and triggers `useCatchUpForce(p)` after 1000ms.

### Normal Death & Respawn Flow — `ctg/ctg.server.main.lua`
- `ctg/ctg.server.main.lua:L99-L110`: `spawnAt(player, posX, posY, posZ, rotX, rotY, rotZ, model)` creates a new vehicle with `createVehicle(model or getCurrentVehicle(), posX, posY, posZ + 2, rotX, rotY, rotZ, "Hunter")`, calls `spawnPlayer(player, 0, 0, 0, 0, 285)`, and after 50ms warps the player into the vehicle, fades camera in, sets camera target, and calls `makePlayerGhost(player, 2, true, false)`.
- `ctg/ctg.server.main.lua:L368-L388`: `playerDied(player)`:
  - If `player == getGoldCarrier()`, clears the gold carrier, spawns the gold at the player's `(posX, posY, posZ)` via `spawnGoldAtTransform`, and calls `refreshAllBlips()`.
  - Does not spawn immediately (comments note rewind/repair handles spawning).
  - Sets a 4000ms safety timer: if `isElement(p) and isPedDead(p)`, finds closest `spawnPoint` and calls `spawnAtSpawnpointEdl(p, closestSpawn)`.
- `ctg/ctg.server.main.lua:L390-L399`: `onRepairCar(player)` (event `"repairCar"`) spawns the player at the closest spawn point only if `isPedDead(player)`.
- `ctg/ctg.server.main.lua:L401-L406`: `playerWastedMain` handles `"onPlayerWasted"` on `root`, calling `cleanStuffInWorld()` and `playerDied(source)`.
- `ctg/ctg.server.main.lua:L453-L466`: `quitPlayer` handles `"onPlayerQuit"` on `root`. If the quitting player is the gold carrier, removes old hideout, spawns gold at their vehicle position, destroys the vehicle, sets `goldCarrier = nil`, and calls `refreshAllBlips()`.

### Rewind Respawn Manager — `ctg/server/respawn_manager.lua`
- `ctg/server/respawn_manager.lua:L1-L3`: Maintains local tables `storedVelocity`, `storedAngularVelocity`, `isRewinding`.
- `ctg/server/respawn_manager.lua:L5-L62`: `onRespawnOnDamageTeleport` handler on `resourceRoot`:
  - Sets `isRewinding[client] = true` and elementData `"isRewinding"` to `true`.
  - If `client == getGoldCarrier()`, drops gold at `(gx or px, gy or py, gz or pz)`, calls `clearGoldCarrier()`, `spawnGoldAtTransform`, `refreshAllBlips()`, and sets elementData `"blockGoldPickup"` to `true` for 1500ms.
  - Creates a new vehicle if the player has none, resurrects via `spawnPlayer` if `isPedDead(client)`.
  - Warps player into vehicle, sets position/rotation, zeroes velocity/angular velocity, freezes vehicle, calls `fixVehicle(vehicle)` and `setVehicleDamageProof(vehicle, true)` (`L50`).
  - Stores velocity/angular velocity, disables controls (`toggleAllControls(client, false, true, false)`), calls `makePlayerGhost(client, 2, true, false)`.
- `ctg/server/respawn_manager.lua:L64-L87`: `onRespawnOnDamageRelease` handler on `resourceRoot`:
  - Unfreezes vehicle and unconditionally calls `setVehicleDamageProof(vehicle, false)` (`L69`).
  - Restores stored velocity and angular velocity.
  - Re-enables controls, clears `isRewinding[client]` and sets elementData `"isRewinding"` to `false`.
- `ctg/server/respawn_manager.lua:L89-L96`: Initializes `isRewinding` to `false` on `onPlayerJoin`; clears `isRewinding[source] = nil` on `onPlayerQuit`.

### Super Catch-Up Manager — `ctg/server/super_catchup_manager.lua`
- `ctg/server/super_catchup_manager.lua:L4-L14`: `onSuperCatchupToggle` handler checks `if getPlayerName(client) ~= "gaffel" then return end`, stores state in `superCatchupPlayers[targetPlayer]`, and sets elementData `"hasSuperCatchup"`.
- `ctg/server/super_catchup_manager.lua:L16-L36`: `onSuperCatchupTeleport` freezes vehicle, disables controls, and calls `setVehicleDamageProof(vehicle, true)` (`L29`).
- `ctg/server/super_catchup_manager.lua:L38-L53`: `onSuperCatchupRelease` unfreezes vehicle, re-enables controls, restores velocity, and unconditionally calls `setVehicleDamageProof(vehicle, false)` (`L44`).
- `ctg/server/super_catchup_manager.lua:L59-L62`: Sets `"hasSuperCatchup"` to `false` on `onPlayerJoin`.

### Vehicle Management — `ctg/ctg.server.vehicles.lua`
- `ctg/ctg.server.vehicles.lua:L136-L157`: `setVehicleForAll()` calls `setVehicleForPlayer` for players not in `playersToKeepTheirVehicle`.
- `ctg/ctg.server.vehicles.lua:L147-L159`: `setVehicleForPlayer(player, model, reason)` changes the **model** of the existing occupied vehicle via `setElementModel(theVehicle, model)`, sets team color, and re-applies upgrades (does not recreate the vehicle element).
- `ctg/ctg.server.vehicles.lua:L176-L182`: `/changeveh` command invokes `setVehicleForPlayer`.

### Victory Sequence — `ctg/server/victory.manager.lua`
- `ctg/server/victory.manager.lua:L65, L89, L102`: Sets `setElementData(veh, "invulnerable", true)` on winning vehicle (sequences 3 and 5) or winning team vehicles (sequence 4).
- `ctg/server/victory.manager.lua:L94-L100`: Sequence 4 (Orbital Strike) calls `createExplosion(ex, ey, ez, 10)` and `blowVehicle(veh)` on every enemy vehicle after 2000ms.
- `ctg/server/victory.manager.lua:L117-L120`: `endVictorySequence` loops over all vehicles in the world and executes `setElementFrozen(veh, false)` and `setElementData(veh, "invulnerable", nil)`.

### Water Detection — `ctg/ctg.server.waterdetect.lua`
- `ctg/ctg.server.waterdetect.lua:L11-L29`: `checkWater()` runs every 3000ms via `setTimer`. If `preventDieFromWaterCount <= 0` and `isElementInWater(player)`, requests gold drop via `reportLastTransform` if carrier and calls `killPed(player, player)` (`L25`). It does not check vehicle damage-proof or invulnerability state.

### Other Related Server Files
- `ctg/server/cleaner.server.lua:L1-L12`: Destroys unoccupied vehicles every 10000ms.
- `ctg/server/persistence.lua:L1-L49`: Saves player score, team, position, rotation, and vehicle model by serial on `onPlayerQuit` (priority `"high"`). Does not save any invulnerability state.
- `ctg/server/ghost.server.lua`: Manages collision ghosting timers in `ghosts` table; independent of damage proofing.

## Client-Side Logic, UI & Visuals

### Admin Dialog (DGS) — `ctg/client/admin_dgs.lua`
- `ctg/client/admin_dgs.lua:L1-L11`: Loads `exports.dgs`, stores local UI element references (`adminWindow`, `playerList`, `destCombo`, `momentumRows`, `stealModeLabel`, `stealModeToggleBtn`, `localConsts`).
- `ctg/client/admin_dgs.lua:L81-L95`: `updatePlayerList()`:
  - Clears `playerList` and `destCombo`.
  - Iterates `getElementsByType("player")`, adds rows with column 1 = player name, column 2 = `hasSuperCatchup` (`"Yes"` green / `"No"` red), and populates `destCombo`.
- `ctg/client/admin_dgs.lua:L111-L115`: Listens to `onClientElementDataChange` on `resourceRoot` only for `getGoldStealModeDataKey()`. No listener updates `playerList` on player elementData changes (it currently refreshes once via `setTimer(updatePlayerList, 200, 1)` after toggling Super Catchup at `L182`).
- `ctg/client/admin_dgs.lua:L151-L219`: `toggleAdminWindow()` (bound to `F6` at `L283`):
  - Window size: `500 x 700`.
  - Tab panel height: `height - 80` (`620`).
  - **Players** tab (`L167-L220`):
    - `playerList` gridlist at `(10, 10)` size `(480, 400)`. Columns: `"Player"` (`0.6`), `"Power"` (`0.3`).
    - `grantBtn` ("Toggle Super Catchup") at `(10, 420)` size `(235, 30)`.
    - `scoreEdit` at `(255, 420)` size `(60, 30)` and `setScoreBtn` ("Set Score") at `(320, 420)` size `(170, 30)`.
    - `fixBtn` ("Fix & Respawn Player") at `(10, 460)` size `(480, 30)`.
    - Label `"Teleport to:"` at `(10, 500)` and `destCombo` at `(110, 495)` size `(380, 30)`.
    - `teleportBtn` ("Teleport Selected to Destination") at `(10, 535)` size `(480, 30)`.
- `ctg/client/admin_dgs.lua:L266-L275`: `closeBtn` and `toggleAdminWindow` close branch clear UI element references.

### Client Collision, Damage, Death & Upside-Down Prompt — `ctg/ctg.client.collision.lua`
- `ctg/ctg.client.collision.lua:L1-L9`: `syncVehicleHealthToPed()` returns if `isPedDead(localPlayer)` or no occupied vehicle; otherwise maps vehicle health `[250..1000]` to ped health `[0..100]` via `setElementHealth(localPlayer, progress * 100)`.
- `ctg/ctg.client.collision.lua:L11-L18`: Called on `onClientVehicleDamage` (when occupant is `localPlayer`) and every 500ms via `setTimer`. Does **not** cancel `onClientVehicleDamage`.
- `ctg/ctg.client.collision.lua:L20-L33`: `onCollision` handles `onClientVehicleCollision` for gold carrier, sending `onCollisionWithPlayer` to server (for gold-steal collision logic, not vehicle damage).
- `ctg/ctg.client.collision.lua:L35-L43`: `flipIfNeeded(vehicle)` checks `rx > 90 and rx < 270 or ry > 90 and ry < 270`.
- `ctg/ctg.client.collision.lua:L48-L114`: `paralyzeAndRepairCar(vehicle, isManual)`:
  - Guarded by local `isRespawning`.
  - Uses `findLocationClosestToTimeAgo(2)` (rewind position) and `findLocationClosestToTimeAgo(0)` (gold drop position).
  - If no location is found (`L55-L72`): disables controls, calls `setVehicleDamageProof(vehicle, true)`, `fixVehicle(vehicle)`, `flipIfNeeded(vehicle)`, triggers `clientText` (`"showRepairingCar"`) and `repairCar`, and after `getConst().repairTime * 1000` restores controls and unconditionally calls `setVehicleDamageProof(vehicle, false)` (`L68`).
  - If location is found (`L74-L113`): fades camera out (1s), shows `"Your vehicle was too damaged! Respawning..."` if not manual, then triggers `onRespawnOnDamageTeleport`, displays a 2s countdown, and triggers `onRespawnOnDamageRelease`.
- `ctg/ctg.client.collision.lua:L116-L118`: `onClientPlayerWasted` on `localPlayer` calls `paralyzeAndRepairCar(getPedOccupiedVehicle(localPlayer))`.
- `ctg/ctg.client.collision.lua:L120-L125`: `manualRepair()` bound to `"R"` up calls `paralyzeAndRepairCar(vehicle, true)`.
- `ctg/ctg.client.collision.lua:L152-L162`: 1000ms repeating timer checks occupied vehicle rotation `(rx > 90 and rx < 270) or (ry > 90 and ry < 270)` and adds/removes `onClientRender` handler `drawFlipMessage` (`"Press 'R' to flip your vehicle!"`). Note: there is no `removeEventHandler` guard checking if it is already added/removed.

## Shared Modules, Data & Events
- **Existing `elementData` keys in this area:**
  - `"hasSuperCatchup"` (player): boolean, synced from `ctg/server/super_catchup_manager.lua` and displayed in `ctg/client/admin_dgs.lua`.
  - `"isRewinding"` (player): boolean, managed by `ctg/server/respawn_manager.lua`.
  - `"blockGoldPickup"` (player): boolean, set for 1500ms on rewind gold drop in `ctg/server/respawn_manager.lua`.
  - `"invulnerable"` (vehicle): boolean/`nil`, written only in `ctg/server/victory.manager.lua` (`L65, L89, L102, L119`); never read anywhere in the codebase.
  - `"GOLD_STEAL_MODE"` (resourceRoot): string, managed via `ctg/data/stealmode.shared.lua` (example of an admin-controlled toggle with `onClientElementDataChange` UI sync in `ctg/client/admin_dgs.lua`).
- **Existing custom events in this area:**
  - `adminSetGoldStealMode` (client -> server, `resourceRoot`) — `ctg/server/admin.control.lua:L283`
  - `onSuperCatchupToggle` (client -> server, `resourceRoot`) — `ctg/server/super_catchup_manager.lua:L4`
  - `onSuperCatchupTeleport` / `onSuperCatchupRelease` (client -> server, `resourceRoot`) — `ctg/server/super_catchup_manager.lua:L16, L38`
  - `adminFixPlayer` (client -> server, `resourceRoot`) — `ctg/server/admin.control.lua:L75`
  - `onRespawnOnDamageTeleport` / `onRespawnOnDamageRelease` (client -> server, `resourceRoot`) — `ctg/server/respawn_manager.lua:L5, L64`
  - `repairCar` (client -> server, `resourceRoot`) — `ctg/ctg.server.main.lua:L397`

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
- Relevant load order in `ctg/meta.xml`:
  - `ctg/meta.xml:L6`: `<include resource="dgs" />`
  - `ctg/meta.xml:L36`: `server/persistence.lua`
  - `ctg/meta.xml:L37`: `server/victory.manager.lua`
  - `ctg/meta.xml:L64`: `ctg.server.waterdetect.lua`
  - `ctg/meta.xml:L70`: `ctg.server.main.lua`
  - `ctg/meta.xml:L71`: `ctg.server.vehicles.lua`
  - `ctg/meta.xml:L109`: `server/admin.control.lua`
  - `ctg/meta.xml:L110`: `server/ghost.server.lua`
  - `ctg/meta.xml:L122`: `server/super_catchup_manager.lua`
  - `ctg/meta.xml:L123`: `server/respawn_manager.lua`
  - `ctg/meta.xml:L124`: `server/cleaner.server.lua`
  - `ctg/meta.xml:L132`: `client/admin_dgs.lua` (client)
  - `ctg/meta.xml:L155`: `ctg.client.collision.lua` (client)
- No map or EDF files are involved in damage handling or admin player toggles.

## Edge Cases & Current Lifecycle Handling
- **Multiple callers clear `setVehicleDamageProof(vehicle, false)`:** `ctg/server/respawn_manager.lua:L69`, `ctg/server/super_catchup_manager.lua:L44`, and `ctg/ctg.client.collision.lua:L68` all unconditionally set damage proof to `false` when their transient sequences finish.
- **Victory sequence clears `"invulnerable"` on all vehicles:** `ctg/server/victory.manager.lua:L119` runs `setElementData(veh, "invulnerable", nil)` for every vehicle in the world at the end of every victory sequence, so using the same key name on vehicles would collide with victory sequence cleanup.
- **Direct server kills bypass vehicle damage proof:** `killPed(player, player)` in `ctg/ctg.server.waterdetect.lua:L25` and `blowVehicle(veh)` in `ctg/server/victory.manager.lua:L98` act directly on ped/vehicle state.
- **Client-side health sync:** `syncVehicleHealthToPed()` in `ctg/ctg.client.collision.lua:L1-L9` directly writes `setElementHealth(localPlayer, progress * 100)` based on vehicle health every 500ms and on `onClientVehicleDamage`. No `onClientPlayerDamage` handler exists anywhere in the resource.
- **Vehicle replacement vs. model change:** `setVehicleForPlayer` (`ctg/ctg.server.vehicles.lua:L147`) mutates the existing vehicle's model in-place, whereas `spawnAt` (`ctg/ctg.server.main.lua:L101`) and `onRespawnOnDamageTeleport` (when no vehicle exists, `ctg/server/respawn_manager.lua:L34`) create a new vehicle element.
- **Player join/quit/restart:**
  - `onPlayerQuit` handlers exist in `ctg/ctg.server.main.lua:L453`, `ctg/server/respawn_manager.lua:L94`, and `ctg/server/persistence.lua:L47`.
  - `onPlayerJoin` resets transient player flags in `ctg/server/respawn_manager.lua:L89` (`isRewinding`) and `ctg/server/super_catchup_manager.lua:L59` (`hasSuperCatchup`).
  - No `onResourceStop` cleanup exists in `ctg/server/admin.control.lua` or `ctg/server/respawn_manager.lua`.
