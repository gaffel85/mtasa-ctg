# Research: Configurable Gold Stealing Mode (Always Steal vs. Momentum-Based)

## Summary
The CTG resource currently implements a single, hardcoded gold-stealing behavior with no mode toggle:
- **Momentum check:** `ctg/server/collision.lua` unconditionally requires the attacker to satisfy `props.momentum` speed rules (or the client-synced `isCapableOfStealing` fallback) on every `onCollisionWithPlayer` event before allowing a steal.
- **Post-steal cooldown (`tillbakaKaka`):** `ctg/ctg.server.goldcarrier.lua` unconditionally applies a post-steal shield/cooldown lasting `props.consts.tillbakaKakatime` (5000 ms) inside `changeGoldCarrier()`.
- **Client momentum warnings:** `ctg/client/speed_warning.lua` unconditionally runs both the 3D DGS "Too low speed" warning and the 2D HUD speed warning on `onClientRender`, and also maintains/syncs the `isCapableOfStealing` player elementData flag.
- **Admin UI:** `ctg/client/admin_dgs.lua` (opened with `F6`) has a `Momentum` tab that dynamically renders edit boxes for all keys in `props.momentum` and a `Save Props` button that triggers `savePropsFromServer`. There are currently no ACL/admin permission checks anywhere in `ctg/`.

There is no `momentum_config.lua` file in the repository; momentum settings live inside `props.momentum` in `ctg/ctg.server.properties.lua`.

## Architecture & Components Involved
- Components touched:
  - **Server:** `ctg/server/collision.lua`, `ctg/ctg.server.goldcarrier.lua`, `ctg/server/admin.control.lua`, `ctg/ctg.server.properties.lua`
  - **Client / UI / Visuals:** `ctg/client/speed_warning.lua`, `ctg/client/admin_dgs.lua`, `ctg/ctg.client.collision.lua`, `ctg/ctg.client.goldcarrier.lua`, `ctg/client/power.shielded.lua`
  - **Shared / Data:** `ctg/ctg.server.properties.lua` (loaded on both server and client), `ctg/data/goldcarrier.shared.lua`, `ctg/data/goldcarrier.server.lua`
  - **Maps & `meta.xml`:** `ctg/meta.xml` (no map elements or EDF definitions are involved in gold stealing mode)
- External resources involved: `dgs` (used by `ctg/client/admin_dgs.lua` and `ctg/client/speed_warning.lua`)

## Server-Side Logic

### `collisisionWithPlayer` & Shield Management - `ctg/server/collision.lua:L1-L100`
- Maintains a local `shieldedPlayers = {}` table (`L1`).
- Defines global functions:
  - `isShielded(player)` (`L3-L5`): returns `shieldedPlayers[player] ~= nil`.
  - `addShieldedPlayer(player, hits, duration)` (`L7-L21`): inserts/updates `shieldedPlayers[player]` and triggers `onShieldAddedFromServer` on `root` with source `root` (`L20`).
  - `removeShieldedPlayer(player)` (`L23-L30`): kills any timer, clears `shieldedPlayers[player]`, and triggers `onShieldRemovedFromServer` on `root` with source `resourceRoot` (`L29`).
  - `increaseHits(player)` (`L32-L39`): increments `hits` on `shieldedPlayers[player]`.
- `getVehicleSpeed(vehicle)` (`L41-L45`): computes `math.sqrt(vx^2 + vy^2 + vz^2) * 180`.
- `collisisionWithPlayer(otherPlayer, damage)` (`L47-L100`), bound to `onCollisionWithPlayer` on `root`:
  1. Returns early if `isVictorySequenceActiveFunc()` is true (`L48-L50`).
  2. Identifies `notGoldCarrier` as whichever of `client` or `otherPlayer` is not `getGoldCarrier()` (`L52-L62`).
  3. **Momentum check** (`L64-L82`): if both `attackerVehicle` and `carrierVehicle` exist, reads `momentumCfg = getElementData(resourceRoot, "props").momentum`, evaluates:
     - `rule1 = attackerSpeed > momentumCfg.Rule1MinSpeed`
     - `rule2 = attackerSpeed > (carrierSpeed + momentumCfg.Rule2RelativeSpeed)`
     - `isCapable = getElementData(notGoldCarrier, "isCapableOfStealing")`
     - Returns early if `not rule1 and not rule2 and not isCapable`.
  4. **Shield check** (`L84-L97`): calls `isShielded(goldCarrier)`. If true, calls `increaseHits(goldCarrier)` and starts a removal timer if `newHits <= 0` and no timer exists. Otherwise calls `changeGoldCarrier(notGoldCarrier)`.

### Gold Carrier & Cooldown Logic - `ctg/ctg.server.goldcarrier.lua:L1-L176`
- Maintains local state `tillbakaKakaShield = false` and `shieldedPlayer = nil` (`L5-L6`).
- `shieldPlayer(player)` (`L29-L33`): sets `tillbakaKakaShield = true`, `shieldedPlayer = player`, and calls `addShieldedPlayer(player, 10000, 2)`.
- `clearShield()` (`L35-L41`): calls `removeShieldedPlayer(shieldedPlayer)` if set, resets `tillbakaKakaShield = false` and `shieldedPlayer = nil`.
- `isShielded(player)` (`L43-L45`): **overwrites** the global `isShielded` defined earlier in `ctg/server/collision.lua` (see `meta.xml` load order below). Ignores the `player` parameter and returns the single boolean `tillbakaKakaShield`.
- `clearGoldCarrier()` (`L47-L66`): clears gold carrier via `setGoldCarrier(nil)`, calls `clearShield()`, calls `onGoldCarrierChanged(nil, tmpGoldCarrier)`, and triggers client event `goldCarrierCleared` on `root`.
- `changeGoldCarrier(player)` (`L68-L96`):
  - Returns early if `player == getGoldCarrier()` (`L69-L71`).
  - Returns early if `isShielded(getGoldCarrier()) == true` (`L73-L76`).
  - Unconditionally calls `shieldPlayer(player)` (`L80`) and starts an untracked one-shot timer calling `clearShield()` after `getConst().tillbakaKakatime` ms (`L81-L83`).
  - Calls `setGoldCarrier(player)` (`L85`), awards 50 points (`L88`), calls `onGoldCarrierChanged(getGoldCarrier(), oldGoldCarrier)` (`L92`), and triggers client event `onGoldCarrierChanged` with source `player` (`L95`).
- `onRequestGoldSteal` (`L157-L176`): server event for vertical tether steals when `getElementData(carrier, "isCarrierUsingJumpAbility")` is true, `dist2D <= 5.0`, and `rz < cz`. Calls `changeGoldCarrier(requester)` directly without any momentum check.
- Note: `ctg/ctg.server.main.lua:L13` also calls `changeGoldCarrier(player)` (gold pickup).

### Admin Event Handlers - `ctg/server/admin.control.lua:L1-L264`
- Registers custom events `fromClientSetPlayerMoney`, `fromClientSetPlayerScore`, `fromClientSetPlayerRank`, `savePropsFromServer` (`L2-L5`), plus gold/player/game-state admin events (`adminSpawnGoldAt10sAgo`, `adminRespawnGoldClosest`, `adminRespawnGoldLast`, `adminRespawnGoldRandomNearby`, `adminFixPlayer`, `adminTeleportPlayerToPlayer`, `saveGameState`, `loadGameState`).
- `savePropsFromServer` (`L251-L264`): sets `setElementData(resourceRoot, "props", props)` and writes a debug backup file `props_backup_<timestamp>.txt`. It does not broadcast any chat message.
- **No permission checks:** Neither `admin.control.lua` nor any other script in `ctg/` calls `hasObjectPermissionTo` or `isObjectInACLGroup`.

### Shield Power-Up - `ctg/server/powerups/shield.power.lua:L1-L23`
- On activation (`L16-L19`), calls `addShieldedPlayer(player, 1, 2)`.
- On deactivation (`L20-L22`), calls `removeShieldedPlayer(player, 1, 2)`.

## Client-Side Logic, UI & Visuals

### Momentum Warnings & `isCapableOfStealing` - `ctg/client/speed_warning.lua:L1-L259`
- Uses `exports.dgs` (`L1`, `L18`, `L48-L51`).
- Contains **two separate `onClientRender` handlers**, neither of which checks any steal-mode setting:
  1. **3D DGS Warning** (`L47-L140`):
     - Reads `props = getElementData(resourceRoot, "props")` and `momentumCfg = props.momentum`.
     - Computes `rule1` (`localSpeed > momentumCfg.Rule1MinSpeed`) and `rule2` (`localSpeed > carrierSpeed + momentumCfg.Rule2RelativeSpeed`).
     - Maintains stickiness via `lastCapableTick` and `momentumCfg.CapableOffDelay or 1000` (`L80-L83`, `L99-L102`).
     - Syncs `isCapableOfStealing` on `localPlayer` via `setElementData(localPlayer, "isCapableOfStealing", isCapable, true)` (`L86-L88`, `L103-L105`).
     - Lazily creates a 4x4m, 800x800 `dgsCreate3DInterface` (`createWarningUI`, `L16-L43`) containing `img/forbidden.png` and `"Too low speed"` label, positioned at `{cx, cy, cz + 1.5}` over the carrier's vehicle (`L137`).
     - Fades alpha smoothly at `fadeSpeed = 0.05` per frame (`L8`, `L111-L131`).
  2. **2D HUD Warning** (`L172-L259`):
     - Returns early if not in a vehicle (`L174-L177`), if `localSpeed >= momentumCfg.HUDWarningMinSpeed` or `goldCarrier == localPlayer` (`L188-L191`), if no `goldCarrier` (`L198-L201`), or if `(currentTick - lowSpeedStartTime) < (momentumCfg.HUDWarningDelay or 4000)` (`L204-L206`).
     - Draws `"Can't steal gold with too low speed"` at `SCREEN_HEIGHT * 0.8` (`L209-L212`).
     - Computes minimum distance to the Gold Carrier or opponent hideout (`getOpponentHideoutPos`, `L147-L170`). If `< momentumCfg.HUDWarningDistance`, draws a pulsating `img/forbidden.png` icon whose pulse frequency scales from `0.1 Hz` to `1.0 Hz` (`L239-L254`).

### Client Collision Trigger - `ctg/ctg.client.collision.lua:L20-L32`
- `onCollision(collider, damageImpulseMag)` is attached to `onClientVehicleCollision` on `root`.
- Runs only when `collider` is truthy, `localPlayer == getGoldCarrier()`, `source == getPedOccupiedVehicle(localPlayer)`, and `collider` is a vehicle with an occupant (`otherPlayer`).
- Triggers server event `onCollisionWithPlayer` on `resourceRoot` with `(otherPlayer, damage)`.

### Admin Panel DGS UI - `ctg/client/admin_dgs.lua:L1-L266`
- Toggled with keybind `F6` (`L248`), with no client-side ACL/admin check.
- Creates a 500x700 DGS window (`L125-L127`) with tabs: `Players`, `Gold`, `Momentum`, `Game State`, `Temp Powers`, plus bottom buttons `Save Props` and `Close`.
- `refreshMomentumTab(tab)` (`L97-L116`): iterates `pairs(localConsts.momentum)` and generates a label + text `dgsCreateEdit` for each key.
- `Save Props` click handler (`L225-L235`): converts each edit box value via `tonumber(valStr)`, assigns it back to `localConsts.momentum[row.key]` if numeric, and triggers `savePropsFromServer` with `localConsts`.

### Client Shield State - `ctg/client/power.shielded.lua:L1-L22`
- Tracks `shieldedPlayers[player] = true/nil` in response to `onShieldAddedFromServer` and `onShieldRemovedFromServer` handlers attached to `resourceRoot` (`L16`, `L22`).
- Note: `ctg/server/collision.lua:L20` triggers `onShieldAddedFromServer` with source `getRootElement()`, which does not match the `resourceRoot` handler attachment in `power.shielded.lua:L16`.

## Shared Modules, Data & Events

### Properties & Momentum Configuration - `ctg/ctg.server.properties.lua:L1-L233`
- Loaded on both server and client (`ctg/meta.xml:L47-L48`).
- Initializes a local `props` table and executes `setElementData(resourceRoot, "props", props)` at load time (`L199`).
- `props.consts.tillbakaKakatime = 5000` (`L19`).
- `props.momentum` (`L45-L53`):
  - `Rule1MinSpeed = 80` (km/h; note that `feature-prevent-blocking-hideout.md` originally specified 50)
  - `Rule2RelativeSpeed = 50` (km/h; note that `feature-prevent-blocking-hideout.md` originally specified 20)
  - `WarningDistance = 150` (meters)
  - `HUDWarningMinSpeed = 20` (km/h)
  - `HUDWarningDistance = 100` (meters)
  - `HUDWarningDelay = 3000` (milliseconds)
  - `CapableOffDelay = 1000` (milliseconds)
- Helper functions: `getConst()` (`L201-L203`), `getPowerConst()` (`L205-L207`), `getProps(key)` (`L210-L218`), `updateProps(key, value)` (`L221-L233`).

### Element Data Keys
- `resourceRoot`: `"props"` — full server/client config table (`ctg/ctg.server.properties.lua:L199`, `ctg/server/admin.control.lua:L253`).
- `resourceRoot`: `"GOLD_CARRIER_DATA_KEY"` — current Gold Carrier player element (`ctg/data/goldcarrier.shared.lua:L1-L21`, `ctg/data/goldcarrier.server.lua:L1-L6`).
- `localPlayer` / attacker: `"isCapableOfStealing"` — boolean synced from client to server (`ctg/client/speed_warning.lua:L86-L88,L103-L105`, read in `ctg/server/collision.lua:L77`).
- carrier: `"isCarrierUsingJumpAbility"` — boolean checked in `onRequestGoldSteal` (`ctg/ctg.server.goldcarrier.lua:L166`, cleared on carrier change at `L19`).

### Custom Events
- `onCollisionWithPlayer` (client → server, `resourceRoot`): `(otherPlayer, damage)` — `ctg/ctg.client.collision.lua:L28`, handled in `ctg/server/collision.lua:L99-L100`.
- `onRequestGoldSteal` (client → server): `()` — handled in `ctg/ctg.server.goldcarrier.lua:L157-L176`.
- `savePropsFromServer` (client → server, `resourceRoot`): `(props)` — `ctg/client/admin_dgs.lua:L233`, handled in `ctg/server/admin.control.lua:L5,L251-L264`.
- `onGoldCarrierChanged` (server → client, source `player`): `(oldGoldCarrier)` — `ctg/ctg.server.goldcarrier.lua:L95`, handled in `ctg/ctg.client.goldcarrier.lua:L7-L8`.
- `goldCarrierCleared` (server → client, source `root`): `()` — `ctg/ctg.server.goldcarrier.lua:L65`, handled in `ctg/ctg.client.goldcarrier.lua:L11-L12`.
- `onShieldAddedFromServer` (server → client, source `root`): `(player)` — `ctg/server/collision.lua:L20`, handler attached to `resourceRoot` in `ctg/client/power.shielded.lua:L16`.
- `onShieldRemovedFromServer` (server → client, source `resourceRoot`): `(player)` — `ctg/server/collision.lua:L29,L91`, handled in `ctg/client/power.shielded.lua:L22`.

## Resource Manifest & Maps (`meta.xml` / `[maps]/`)
Relevant script load order in `ctg/meta.xml`:
- `L32`: `client/speed_warning.lua` (client)
- `L38-L41`: `data/goldcarrier.shared.lua` (server & client), `data/goldcarrier.server.lua` (server)
- `L47-L48`: `ctg.server.properties.lua` (server & client)
- `L98`: `server/collision.lua` (server) — defines global `isShielded`
- `L100`: `server/admin.control.lua` (server)
- `L125`: `client/power.shielded.lua` (client)
- `L127`: `client/admin_dgs.lua` (client)
- `L139`: `ctg.server.gold.lua` (server)
- `L140`: `ctg.server.goldcarrier.lua` (server) — **overwrites** global `isShielded`
- `L142`: `ctg.client.goldcarrier.lua` (client)
- `L148`: `ctg.client.collision.lua` (client)

Assets referenced by the momentum warning UI in `ctg/meta.xml`:
- `L14`: `<file src="img/forbidden.png" />`

## Edge Cases & Current Lifecycle Handling
- **Global `isShielded` shadowing:** Because `ctg/meta.xml` loads `server/collision.lua` (`L98`) before `ctg.server.goldcarrier.lua` (`L140`), `goldcarrier.lua`'s `isShielded(player)` (returning the single boolean `tillbakaKakaShield`) overwrites `collision.lua`'s `isShielded(player)` (checking `shieldedPlayers[player]`). Both `collision.lua:L84` and `goldcarrier.lua:L73` call `goldcarrier.lua`'s version at runtime.
- **Untracked cooldown timer:** `changeGoldCarrier()` (`ctg/ctg.server.goldcarrier.lua:L81-L83`) creates a one-shot `setTimer` to call `clearShield()` after `tillbakaKakatime` ms without storing the timer handle. Calling `clearGoldCarrier()` does not kill this timer.
- **Client-side `props` initialization:** Because `ctg/ctg.server.properties.lua` is registered as both a server and client script (`ctg/meta.xml:L47-L48`) and executes `setElementData(resourceRoot, "props", props)` at top level (`L199`), a joining client executes that line locally on resource start.
- **Player quit / join persistence:** `ctg/server/persistence.lua:L1-L49` saves `score`, `teamName`, `pos`, `rot`, `model`, and `tick` per serial on `onPlayerQuit`. No server properties or steal mode settings are persisted to disk or `persistence.lua`.
- **Resource restart:** Restarting the resource re-runs `ctg/ctg.server.properties.lua`, resetting `props` to its hardcoded defaults, and destroys/recreates all client DGS elements and timers.
- **Mid-round carrier/vehicle changes:** `ctg/client/speed_warning.lua` checks `getGoldCarrier()`, `getPedOccupiedVehicle(goldCarrier)`, and `getPedOccupiedVehicle(localPlayer)` every frame and hides/fades the 3D warning if any are missing. The 2D HUD warning resets `lowSpeedStartTime` when the local player exits a vehicle, speeds up, or becomes the Gold Carrier.
- **No ACL check on admin panel or events:** Both opening the `F6` admin panel (`ctg/client/admin_dgs.lua:L248`) and triggering admin events in `ctg/server/admin.control.lua` currently lack server/client admin authorization checks.
- **Documentation vs. code threshold drift:** `feature-prevent-blocking-hideout.md` lists 50 km/h (absolute) and 20 km/h (relative), whereas `ctg/ctg.server.properties.lua:L46-L47` currently defines `Rule1MinSpeed = 80` and `Rule2RelativeSpeed = 50`.
