# [ctg-0001] Configurable Gold Stealing Mode (Always Steal vs. Momentum-Based)

## Metadata
- **Task ID:** `ctg-0001`
- **Type:** Feature
- **Status:** Implemented

## Summary
Make the gold stealing mechanic switchable between two modes: the classic **"Always Steal (Cooldown)"** mode (where any collision steals the gold, followed by a brief steal-protection cooldown for the new carrier) and the **"Momentum-Based"** mode introduced in `feature-prevent-blocking-hideout.md` (where stealing requires meeting speed thresholds, with no post-steal cooldown). Classic "Always Steal (Cooldown)" mode will be the default, and admins can toggle between modes live from the admin interface.

## User Story / Motivation
As an admin, I want to switch between classic cooldown-based gold stealing and momentum-based gold stealing from the admin interface so that I can use the classic behavior by default while still being able to enable momentum-based anti-blocking rules whenever desired.

## Requirements
- [ ] Support two server-authoritative gold stealing modes:
  1. **Always Steal (Cooldown)** *(default)*: Any valid collision with the Gold Carrier transfers the gold regardless of vehicle speed, and applies the post-steal protection cooldown to prevent immediate re-stealing.
  2. **Momentum-Based**: Gold transfer requires the attacker to satisfy the momentum speed rules (from `feature-prevent-blocking-hideout.md`), and the post-steal protection cooldown is disabled.
- [ ] Add a toggle/control in the admin interface allowing authorized admins to switch between the two modes at any time.
- [ ] Switching the mode takes effect immediately (including mid-round) for all connected players and syncs to clients joining later.
- [ ] Announce mode changes in chat to all players when an admin toggles the setting.
- [ ] Show the client-side momentum warnings (3D "Too low speed" sign above the carrier and 2D pulsating HUD warning) **only** when Momentum-Based mode is active; hide/suppress them completely when Always Steal (Cooldown) mode is active.
- [ ] Reset the steal mode to the default (**Always Steal (Cooldown)**) on resource restart (no disk persistence required).

## Acceptance Criteria
- [ ] On resource start, the active steal mode defaults to **Always Steal (Cooldown)**.
- [ ] In **Always Steal (Cooldown)** mode:
  - Colliding with the Gold Carrier at any speed (even low/stationary speeds) transfers the gold.
  - The new Gold Carrier is protected from being stolen from during the steal-protection cooldown window.
  - Neither the 3D "Too low speed" carrier warning nor the 2D HUD speed warning is displayed to any player.
- [ ] In **Momentum-Based** mode:
  - Colliding with the Gold Carrier transfers the gold only when the attacker meets the momentum speed rules.
  - The post-steal protection cooldown is not enforced (a fast attacker can steal immediately without waiting for a cooldown).
  - The 3D carrier warning and 2D HUD speed warning are displayed according to the momentum warning rules.
- [ ] An admin can view the current steal mode and toggle it from the admin interface; non-admins cannot toggle it.
- [ ] Toggling the mode updates gameplay behavior and client warning visibility immediately mid-round, and broadcasts a chat message to all players.
- [ ] Players joining mid-round receive the currently active steal mode state accurately.
- [ ] Restarting the resource cleanly resets the mode to **Always Steal (Cooldown)** with no stale UI or timers left behind.

## Suspected Areas / Components
- **Server:** Gold collision/steal logic, admin command/event handler, server properties/state sync (TBD during research)
- **Client / UI / Shaders:** Admin DGS UI (`ctg/client/admin_dgs.lua` or equivalent), momentum 3D/2D warning scripts (TBD during research)
- **Shared / Data / Config:** `momentum_config.lua` or shared properties/settings (TBD during research)
- **Maps / Meta:** `ctg/meta.xml` (if load order or new files are needed; TBD during research)

## Out of Scope
- Changing the momentum speed thresholds (50 km/h absolute / 20 km/h relative) or HUD warning distance/speed constants.
- Persisting the selected steal mode across server/resource restarts (e.g., via SQLite/XML/settings file).
- Changing the duration of the post-steal protection cooldown itself.

## Notes & References
- Related design doc: [feature-prevent-blocking-hideout.md](../../../feature-prevent-blocking-hideout.md)
- Decisions confirmed during story creation:
  - Momentum warnings (3D + 2D HUD) are hidden in Always Steal mode and shown only in Momentum mode.
  - Steal-protection cooldown applies only in Always Steal mode (disabled in Momentum mode).
  - Mode toggle takes effect immediately mid-round, announces in chat to all players, and resets to default on resource restart.

## Implementation Plan

### Overview
Implement **Option A**: a dedicated, server-authoritative steal mode state module (`ctg/data/stealmode.shared.lua` + `ctg/data/stealmode.server.lua`) mirroring the existing `ctg/data/goldcarrier.*` pattern.

- **State & Sync:** Store the active mode in a dedicated `elementData` key (`"GOLD_STEAL_MODE"`) on `resourceRoot` with values `"always"` *(default)* and `"momentum"`. This avoids the late-joiner overwrite hazard in `ctg/ctg.server.properties.lua` (which executes `setElementData(resourceRoot, "props", props)` on both server and client).
- **Server Authority:** Keep all mode mutations, ACL checks, cooldown timer management, collision checks, and chat announcements on the server.
- **Client UI & Warnings:** Gate both `onClientRender` loops in `ctg/client/speed_warning.lua` on `getGoldStealMode() == "momentum"` and add a dedicated status label + toggle button to the `Momentum` tab in `ctg/client/admin_dgs.lua` (kept separate from the numeric `props.momentum` rows and `Save Props` flow).
- **Manifest:** Register the new `data/stealmode.*` files in `ctg/meta.xml` before server/client scripts that consume them.

### Phase 1: Shared Configuration, Data & Events
#### Changes:
- **File:** `ctg/data/stealmode.shared.lua` *(new)*
  - **What:** Define constants and shared read helpers:
    - `STEAL_MODE_DATA_KEY = "GOLD_STEAL_MODE"`
    - `STEAL_MODE_ALWAYS = "always"`
    - `STEAL_MODE_MOMENTUM = "momentum"`
    - `getGoldStealModeDataKey()` returning `STEAL_MODE_DATA_KEY`
    - `getGoldStealMode()` reading `getElementData(resourceRoot, STEAL_MODE_DATA_KEY)` and defaulting to `STEAL_MODE_ALWAYS` if `nil` or `false`
    - `isMomentumStealMode()` returning `getGoldStealMode() == STEAL_MODE_MOMENTUM`
    - `isAlwaysStealMode()` returning `getGoldStealMode() == STEAL_MODE_ALWAYS`
    - `getGoldStealModeLabel(mode)` returning human-readable label (`"Always Steal (Cooldown)"` / `"Momentum-Based"`)
    - Note: Do **not** cache in a stale local variable without invalidation, or read directly from `getElementData(resourceRoot, ...)` so clients immediately reflect changes pushed from the server.
- **File:** `ctg/data/stealmode.server.lua` *(new)*
  - **What:** Define server-authoritative setter and startup initialization:
    - `setGoldStealMode(mode)` validating `mode` is `STEAL_MODE_ALWAYS` or `STEAL_MODE_MOMENTUM`, updating `setElementData(resourceRoot, STEAL_MODE_DATA_KEY, mode)` (which automatically syncs to all connected and late-joining clients).
    - Initialize `setGoldStealMode(STEAL_MODE_ALWAYS)` on `onResourceStart` (for `resourceRoot`) so every resource start/restart cleanly resets to the default without disk persistence.
- **Event contract:**
  - `adminSetGoldStealMode` (client → server, attached to `resourceRoot`): `(targetMode)` — requests switching to `"always"` or `"momentum"`.

### Phase 2: Server-Side Logic
#### Changes:
- **File:** `ctg/server/collision.lua`
  - **What:** In `collisisionWithPlayer(otherPlayer, damage)` (`L64-L82`), wrap the momentum speed check (`Rule1MinSpeed`, `Rule2RelativeSpeed`, and `isCapableOfStealing` check) in `if isMomentumStealMode() then ... end`.
  - When in **Always Steal (Cooldown)** mode, skip the momentum check so any valid collision with the Gold Carrier proceeds directly to the shield check and `changeGoldCarrier(notGoldCarrier)`.
- **File:** `ctg/ctg.server.goldcarrier.lua`
  - **What:**
    - Track the post-steal cooldown timer handle in a local variable (e.g., `local tillbakaKakaTimer = nil`) and add a small helper `clearTillbakaKakaTimer()` that kills it if `isTimer(tillbakaKakaTimer)` and clears the reference.
    - Export/define a helper `clearGoldCarrierCooldown()` that calls `clearTillbakaKakaTimer()` and `clearShield()`.
    - In `clearGoldCarrier()`: call `clearTillbakaKakaTimer()` before `clearShield()` so clearing the carrier does not leave an orphaned cooldown timer.
    - In `changeGoldCarrier(player)`:
      - Only enforce the post-steal cooldown shield check (`if isShielded(getGoldCarrier()) == true then return end`) when `isAlwaysStealMode()` is true.
      - Only apply `shieldPlayer(player)` and start the `tillbakaKakatime` timer when `isAlwaysStealMode()` is true (cancelling any prior `tillbakaKakaTimer` before creating a new one).
    - Add an `onResourceStop` cleanup handler (for `resourceRoot`) to call `clearTillbakaKakaTimer()`.
  - **Note on `isShielded` shadowing:** Because `ctg.server.goldcarrier.lua` overwrites `collision.lua`'s global `isShielded(player)`, keeping the existing Shield power-up behavior intact is unchanged by this task; refactoring that pre-existing shadowing is intentionally left out of scope to avoid unrelated regressions.
- **File:** `ctg/server/admin.control.lua`
  - **What:**
    - Add `addEvent("adminSetGoldStealMode", true)` and `addEventHandler("adminSetGoldStealMode", resourceRoot, ...)`.
    - Add a local ACL helper `isAuthorizedAdmin(player)` checking that `player` is logged in (`not isGuestAccount(acc)`) and belongs to the `"Admin"` ACL group (`isObjectInACLGroup("user." .. getAccountName(acc), aclGetGroup("Admin"))`) or has `"command.ban"` permission (`hasObjectPermissionTo(player, "command.ban", false)`).
    - If unauthorized, ignore the change and send a private chat notice via `outputChatBox` to `client`.
    - Validate `targetMode` is either `STEAL_MODE_ALWAYS` or `STEAL_MODE_MOMENTUM`, and no-op if `targetMode == getGoldStealMode()`.
    - Call `setGoldStealMode(targetMode)`.
    - If switching to `STEAL_MODE_MOMENTUM`, immediately call `clearGoldCarrierCooldown()` so any active post-steal cooldown from the previous mode does not block fast attackers.
    - Broadcast the change to all players via `outputChatBox` (e.g., `"#FFD700[CTG] #FFFFFFGold stealing mode changed to: " .. getGoldStealModeLabel(targetMode)` with color codes enabled).

### Phase 3: Client-Side UI, Visuals & Input
#### Changes:
- **File:** `ctg/client/speed_warning.lua`
  - **What:**
    - Track whether momentum mode was active on the previous frame (or listen to `onClientElementDataChange` on `resourceRoot` for `getGoldStealModeDataKey()`).
    - On transition out of Momentum mode (or whenever `not isMomentumStealMode()`):
      - Immediately set 3D warning UI `currentAlpha = 0`, hide/disable the 3D DGS interface (`dgsSetVisible` / `alpha = 0`), and reset `lastCapableTick = 0`.
      - Reset `lowSpeedStartTime = nil` for the 2D HUD warning.
      - If `getElementData(localPlayer, "isCapableOfStealing")` is `true`, set it to `false` once (avoiding per-frame `setElementData` spam).
    - Guard both `onClientRender` handlers at the top with `if not isMomentumStealMode() then ... return end` so neither the 3D "Too low speed" carrier sign nor the 2D HUD warning runs or displays in Always Steal mode.
- **File:** `ctg/client/admin_dgs.lua`
  - **What:**
    - In `refreshMomentumTab(tab)`:
      - Add a section at the top of the `Momentum` tab (shifting the dynamic `props.momentum` rows down by ~70 px so nothing overlaps) containing:
        - A label showing `"Steal Mode: " .. getGoldStealModeLabel(getGoldStealMode())`
        - A toggle button (e.g., `"Switch to Momentum-Based"` when in `"always"` mode, `"Switch to Always Steal (Cooldown)"` when in `"momentum"` mode)
      - Track and clean up these elements alongside `momentumRows` when refreshing/recreating the tab.
      - Clicking the button determines the opposite mode and calls `triggerServerEvent("adminSetGoldStealMode", resourceRoot, nextMode)`.
    - Add an `onClientElementDataChange` handler on `resourceRoot` for `getGoldStealModeDataKey()` so that if the admin panel is open while the mode changes (by this admin or another admin), the status label and button text update live.
    - Clean up the button/label references cleanly when `toggleAdminWindow()` closes the window (and on resource stop, DGS destroys child elements automatically).

### Phase 4: Resource Manifest (`meta.xml`) & Integration
#### Changes:
- **File:** `ctg/meta.xml`
  - **What:** Register the new shared and server data scripts directly alongside `data/goldcarrier.*` (before `ctg.server.properties.lua`, `client/speed_warning.lua`, `server/collision.lua`, `server/admin.control.lua`, `client/admin_dgs.lua`, and `ctg.server.goldcarrier.lua`).
  - Note: `client/speed_warning.lua` is currently listed at `L31`, **before** `data/goldcarrier.shared.lua` (`L38-L39`). Place `data/stealmode.shared.lua` (server & client) and `data/stealmode.server.lua` (server) above `client/speed_warning.lua` (or inside the Core Systems block with `client/speed_warning.lua` safe because it only calls `isMomentumStealMode()` inside event handlers/render loops, after all scripts finish loading). Putting `data/stealmode.shared.lua` right before `client/speed_warning.lua` guarantees zero load-order ambiguity.

```xml
<script src="data/stealmode.shared.lua" />
<script src="data/stealmode.shared.lua" type="client" />
<script src="data/stealmode.server.lua" />
```

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on all modified/created `.lua` files (`luac -p` or `luajit -bl` if available, plus manual review of globals/locals).
- [ ] All new scripts (`data/stealmode.shared.lua`, `data/stealmode.server.lua`) are listed in `ctg/meta.xml` in valid load order (`type="client"` included for the shared file).
- [ ] Event name `adminSetGoldStealMode` matches between `triggerServerEvent` in `ctg/client/admin_dgs.lua` and `addEvent(..., true)` / `addEventHandler` in `ctg/server/admin.control.lua`.
- [ ] `resourceRoot` elementData key helper `getGoldStealModeDataKey()` is used consistently across server and client (no hardcoded mismatched strings).

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] On fresh start/restart, steal mode defaults to **Always Steal (Cooldown)** (confirmed in `F6` → `Momentum` tab).
- [ ] In **Always Steal (Cooldown)** mode:
  - Colliding with the Gold Carrier at low/stationary speed transfers the gold.
  - The new Gold Carrier cannot be immediately re-stolen from during the 5000 ms cooldown window.
  - Neither the 3D "Too low speed" carrier sign nor the 2D HUD speed warning appears.
- [ ] Admin toggles mode via `F6` → `Momentum` tab:
  - A chat announcement is broadcast to all players.
  - The label and button text in the admin panel update immediately (and on any other open admin panel).
- [ ] In **Momentum-Based** mode:
  - Slow collisions below the momentum thresholds do **not** steal the gold.
  - Fast collisions meeting the momentum thresholds **do** steal the gold, including immediately after a previous steal (no post-steal cooldown).
  - The 3D "Too low speed" carrier sign and 2D HUD speed warning display according to existing momentum warning rules.
- [ ] Toggle mid-round while a carrier has an active post-steal cooldown (`Always` → `Momentum`): cooldown clears immediately and a fast attacker can steal right away.
- [ ] Toggle mid-round while warnings are visible (`Momentum` → `Always`): both 3D and 2D warnings disappear immediately and do not linger.
- [ ] Non-admin player attempts to toggle mode via `F6` → `Momentum` tab: server rejects the request, mode does not change, and no global chat announcement is broadcast.
- [ ] Late-joining player (reconnect while server is in **Momentum-Based** mode) immediately receives `"momentum"` mode, sees the warnings, and sees the correct state in the admin tab.
- [ ] Restarting the resource (`restart ctg`) while in **Momentum-Based** mode resets it to **Always Steal (Cooldown)** with no orphaned timers, warnings, or stale UI elements.

## Implementation Summary

### Files Created
- `ctg/data/stealmode.shared.lua` — Shared constants (`STEAL_MODE_ALWAYS = "always"`, `STEAL_MODE_MOMENTUM = "momentum"`, `STEAL_MODE_DATA_KEY = "GOLD_STEAL_MODE"`) and helper functions (`getGoldStealModeDataKey()`, `getGoldStealMode()`, `isMomentumStealMode()`, `isAlwaysStealMode()`, `getGoldStealModeLabel(mode)`).
- `ctg/data/stealmode.server.lua` — Server-authoritative `setGoldStealMode(mode)` setter and `onResourceStart` initialization resetting the mode to `STEAL_MODE_ALWAYS` on resource start/restart.

### Files Modified
- `ctg/server/collision.lua` — Guarded the momentum speed check (`Rule1MinSpeed`, `Rule2RelativeSpeed`, `isCapableOfStealing`) inside `if isMomentumStealMode() then ... end`.
- `ctg/ctg.server.goldcarrier.lua` — Tracked the post-steal cooldown timer handle (`tillbakaKakaTimer`), added `clearTillbakaKakaTimer()` and `clearGoldCarrierCooldown()`, applied the cooldown check and timer only in `isAlwaysStealMode()`, and cleaned up the timer in `clearGoldCarrier()` and `onResourceStop`.
- `ctg/server/admin.control.lua` — Registered `adminSetGoldStealMode` on `resourceRoot` with server-side ACL verification (`isAuthorizedAdmin` checking `"Admin"` group or `"command.ban"` permission), cleared active cooldown when switching to Momentum-Based mode, and broadcast mode changes to all players via chat.
- `ctg/client/speed_warning.lua` — Guarded both `onClientRender` loops (3D DGS warning and 2D HUD warning) with `isMomentumStealMode()`, added `resetMomentumWarnings()` and an `onClientElementDataChange` handler to immediately hide warnings and clear `isCapableOfStealing` when leaving Momentum-Based mode, and hoisted `lowSpeedStartTime` so it is reset cleanly.
- `ctg/client/admin_dgs.lua` — Added a live steal mode status label and toggle button to the top of the `Momentum` tab (shifting dynamic `props.momentum` rows down to `yPos = 80 + (index * 35)`), wired the button to `triggerServerEvent("adminSetGoldStealMode", resourceRoot, nextMode)`, added an `onClientElementDataChange` listener for live UI updates, and cleared element references on window close.
- `ctg/meta.xml` — Registered `data/stealmode.shared.lua` (server & client) and `data/stealmode.server.lua` (server) ahead of `client/speed_warning.lua` and all consuming scripts.

### Verification Performed
- **Lua syntax check:** No local Lua binary (`luac`/`luajit`/`lua`) was found in the environment; manually reviewed all created/modified Lua files for balanced blocks, scopes, and MTA:SA API usage.
- **Cross-file consistency:** Verified `adminSetGoldStealMode`, `GOLD_STEAL_MODE`, `getGoldStealModeDataKey`, and `ctg/meta.xml` entries match across server, client, and shared files.
- **Manifest check:** Verified `ctg/meta.xml` edits; only pre-existing undeclared `edf:` XML namespace prefix on line 2 was reported by PowerShell's strict XML parser.

### Manual In-Game Verification Checklist (MTA:SA)
1. Run `restart ctg` and open `/debugscript 3` — confirm zero errors/warnings.
2. Open `F6` → `Momentum` tab — confirm default mode is **Always Steal (Cooldown)**.
3. In **Always Steal (Cooldown)** mode:
   - Collide at low/stationary speed to confirm gold transfers.
   - Confirm immediate re-steal is blocked during the 5000 ms cooldown window.
   - Confirm neither the 3D "Too low speed" sign nor the 2D HUD warning appears.
4. Toggle mode as an Admin via `F6` → `Momentum` tab:
   - Confirm global chat announcement and live label/button update.
5. In **Momentum-Based** mode:
   - Confirm slow collisions do not steal and fast collisions steal immediately (even without waiting for a cooldown).
   - Confirm 3D and 2D speed warnings display as expected.
6. Toggle mid-round (`Always` → `Momentum` during cooldown, and `Momentum` → `Always` while warnings are visible) and confirm immediate state transition.
7. Test as a non-admin player — confirm toggle is rejected with no global announcement.
8. Reconnect mid-round while in **Momentum-Based** mode — confirm late joiner receives the active mode.
9. Run `restart ctg` while in **Momentum-Based** mode — confirm mode resets to **Always Steal (Cooldown)**.
