# [ctg-0007-admin-max-handicap] Configurable Max Handicap in Admin GUI

## Metadata
- **Task ID:** `ctg-0007-admin-max-handicap`
- **Type:** Enhancement
- **Status:** Implemented

## Summary
The existing Capture the Gold handicap system slows down players who have high points, using a fixed maximum handicap percentage (thought to be around 60%). This task replaces the fixed max handicap value with a configurable setting exposed as a field in the admin GUI so admins can tune the maximum handicap percentage during gameplay.

## User Story / Motivation
As an admin, I want a field in the admin GUI to set the maximum handicap percentage so that I can adjust how strongly the handicap system slows down high-scoring players without editing code or restarting the resource.

## Requirements
- [ ] Replace the fixed maximum handicap percentage used by the handicap system with a runtime-configurable setting initialized to the current default value.
- [ ] Add an input field (and any accompanying label/apply control matching existing admin GUI conventions) in the admin GUI allowing admins to view and set the max handicap percentage.
- [ ] Sync and validate the configured max handicap value on the server (ensuring valid numeric input within safe bounds, enforcing admin permission checks consistent with other admin GUI settings).
- [ ] Ensure the handicap calculation uses the updated max handicap value when applied to players with high points.
- [ ] Reflect the current server max handicap value accurately when an admin opens or refreshes the admin GUI.

## Acceptance Criteria
- [ ] An admin can open the admin GUI, see the current max handicap percentage (matching the previous hardcoded default initially), and enter a new valid value.
- [ ] Saving/applying a new max handicap percentage updates the server setting and changes the maximum slowdown enforced by the handicap system for high-scoring players.
- [ ] Invalid or out-of-range inputs are rejected or safely clamped without breaking the handicap system or vehicle handling.
- [ ] Non-admin players cannot modify the max handicap setting.
- [ ] After a resource restart, the setting initializes cleanly to the default value (or persisted value, matching existing admin GUI setting behavior).

## Suspected Areas / Components
- **Server:** Handicap calculation/application logic and admin setting handler (TBD during research)
- **Client / UI / Shaders:** Admin GUI (e.g., `ctg/client/admin_dgs.lua` or similar; TBD during research)
- **Shared / Data / Config:** `ctg/ctg.server.properties.lua` or shared settings config (TBD during research)
- **Maps / Meta:** None expected (verify during research)

## Out of Scope
- Changing the underlying handicap formula or point-threshold scaling logic (other than making the maximum handicap cap configurable).
- Adding new HUD indicators or visual effects for players affected by handicap.
- Changing how handicap interacts with non-handicap vehicle speed modifiers or power-ups.

## Notes & References
- User request: "There is already a handicap system in place that makes player with high points go slower than other players. Right now the max handicap percentage is fixed (maybe 60% or something). Can you add a field in the admin gui to set the max handicap?"
- Confirm the exact existing hardcoded max handicap percentage, valid bounds, and existing admin GUI field patterns during the Research phase.

## Implementation Plan

### Overview
Expose the two existing handicap floor constants in `props.consts` (`handicapHandlingMinPercentage`, default `0.8` / `80%`, and `handicapTotalMinPercentage`, default `0.7` / `70%`) as **Min Speed %** fields in the Admin DGS Panel (`ctg/client/admin_dgs.lua`), synced via a new admin-authorized server event (`adminSetHandicapMinPercentages`) in `ctg/server/admin.control.lua` using the existing `updateProps()` / `onClientElementDataChange` pattern.

Because `ctg/server/catch.up.lua` already reads `getConst().handicapHandlingMinPercentage` (`L103`) and `getConst().handicapTotalMinPercentage` (`L58`) dynamically on every 5-second tick, no changes are required in `catch.up.lua`, `ctg.server.properties.lua`, or `ctg/meta.xml`.

### Decisions
- **Exposed settings:** Both `handicapHandlingMinPercentage` (score-based floor, default `80%`) and `handicapTotalMinPercentage` (overall combined floor, default `70%`), so admins can lower the score handicap below `70%` without hitting the hidden total floor.
- **UI convention:** **Min speed %** (e.g., `80` and `70`), matching `props.consts` values and the existing right-edge HUD readout.
- **Validation bounds:** Clamped to integers in `[1, 100]` (minimum `1%` avoids setting `maxVelocity` / `engineAcceleration` to `0`, which would freeze vehicles).
- **Authorization:** Enforce `isAuthorizedAdmin(client)` on the server handler (matching `adminSetGoldStealMode`).

### Phase 1: Server-Side Admin Event Handler
#### Changes:
- **File:** `ctg/server/admin.control.lua`
- **What:**
  1. Register `addEvent("adminSetHandicapMinPercentages", true)` at the top of the file alongside the other admin events (`L1-L10`).
  2. Add `addEventHandler("adminSetHandicapMinPercentages", resourceRoot, function(scoreMinPercent, totalMinPercent) ... end)`:
     - Check `isAuthorizedAdmin(client)`; if unauthorized, send a red chat error to `client` and return.
     - Parse both values with `tonumber`; reject `nil` or `NaN` (`x ~= x`) with a red chat error to `client` and return.
     - Clamp and round both to integers in `[1, 100]`: `math.max(1, math.min(100, math.floor(x + 0.5)))`.
     - Call:
       - `updateProps("consts.handicapHandlingMinPercentage", scoreMinP / 100)`
       - `updateProps("consts.handicapTotalMinPercentage", totalMinP / 100)`
     - Log via `outputDebugString(string.format("[CTG] Handicap min speed set to score=%d%%, total=%d%%", scoreMinP, totalMinP))`.
     - Broadcast confirmation to `root`: `#FFD700[CTG] #FFFFFFHandicap min speed set to Score: <scoreMinP>%, Total: <totalMinP>%.`

### Phase 2: Client-Side Admin GUI Controls & Sync
#### Changes:
- **File:** `ctg/client/admin_dgs.lua`
- **What:**
  1. Add module-level locals `handicapScoreMinEdit = nil` and `handicapTotalMinEdit = nil` (near `stealShieldEdit`), and clear both to `nil` in `closeAdminWindow()`.
  2. In `toggleAdminWindow()`, inside the **Game State** tab (currently holds only two buttons at `y=10` and `y=50`, leaving ample space without crowding `Players` or `Gold`):
     - Label: `Handicap Min Speed %:` at `(10, 100, 190, 30)`
     - Label `Score:` at `(10, 135, 50, 30)` + `handicapScoreMinEdit` at `(60, 135, 65, 30)` (initial text `"80"`)
     - Label `Total:` at `(140, 135, 50, 30)` + `handicapTotalMinEdit` at `(190, 135, 65, 30)` (initial text `"70"`)
     - Button: `Set Handicap %` at `(270, 135, width - 280, 30)`
     - Helper label: `1-100% (lower = stronger slowdown)` at `(10, 170, width - 20, 22)`
     - On `onDgsMouseClickUp` for `Set Handicap %`: parse both edits with `tonumber`; if both are non-nil, call `triggerServerEvent("adminSetHandicapMinPercentages", resourceRoot, scoreVal, totalVal)`; otherwise output a red chat error (`"Enter valid numeric handicap min speed percentages (1-100)."`).
  3. Extend `updatePropsFieldsUI()` to refresh both new edits (when `isElement(...)` and `DGS:dgsGetFocused() ~= edit`):
     - `handicapScoreMinEdit`: `math.floor(((consts.handicapHandlingMinPercentage or 0.8) * 100) + 0.5)`
     - `handicapTotalMinEdit`: `math.floor(((consts.handicapTotalMinPercentage or 0.7) * 100) + 0.5)`
  4. Move (or add) the initial `updatePropsFieldsUI()` call after the **Game State** tab edits are created so the fields populate immediately when opening the panel.
  5. Prevent `Save Props` from silently reverting runtime `props.consts` changes (from `research.md` `localConsts` staleness note): in the `saveBtn` click handler, fetch the latest `getElementData(resourceRoot, "props")` table as the base before copying `momentumRows` edits into `.momentum` and triggering `savePropsFromServer`.

### Phase 3: Resource Manifest & Integration Check
#### Changes:
- **File:** `ctg/meta.xml`
- **What:** No changes required. All modified scripts (`ctg/server/admin.control.lua` and `ctg/client/admin_dgs.lua`) are already registered in valid load order after `ctg/ctg.server.properties.lua`.

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on `ctg/server/admin.control.lua` and `ctg/client/admin_dgs.lua` (`luac -p` or `luajit -bl` if available, plus manual check of locals/globals).
- [ ] Event contract matches: `triggerServerEvent("adminSetHandicapMinPercentages", resourceRoot, scoreVal, totalVal)` matches `addEvent("adminSetHandicapMinPercentages", true)` and `addEventHandler("adminSetHandicapMinPercentages", resourceRoot, ...)`.
- [ ] Confirm `closeAdminWindow()` clears `handicapScoreMinEdit` and `handicapTotalMinEdit`, and `updatePropsFieldsUI()` runs on window open and on `onClientElementDataChange` (`dataName == "props"`).

#### Manual In-Game Verification (MTA:SA):
- [ ] `restart ctg` succeeds cleanly with zero errors/warnings in server console and client `/debugscript 3`.
- [ ] Admin opens Admin Panel (`F6`) -> **Game State** tab: fields show `80` (Score) and `70` (Total) initially.
- [ ] Admin sets Score to `50` and Total to `40` and clicks `Set Handicap %`: confirmation chat message appears, debug output logs the change, and within ~5 seconds high-scoring players' right-edge percentage HUD and vehicle handling reflect the lower floor (down to `50%` score / `40%` total).
- [ ] Admin enters out-of-range values (e.g., `0`, `-10`, `150`) or non-numeric input (`abc`): non-numeric is rejected with an error message; out-of-range numeric values are clamped to `[1, 100]` and reflected back in the GUI fields.
- [ ] Non-admin player attempts to trigger the change: server rejects with unauthorized chat message and leaves `props.consts` unchanged.
- [ ] Clicking `Save Props` after updating handicap % does **not** revert `handicapHandlingMinPercentage` or `handicapTotalMinPercentage` back to old cached values.
- [ ] After `restart ctg`, values initialize cleanly back to `80` and `70`.
- [ ] Edge cases verified: reopening the Admin Panel while editing does not throw nil-element errors; `updatePropsFieldsUI()` does not overwrite a currently focused edit box.

## Implementation Summary

### Files Modified
- [`ctg/server/admin.control.lua`](../../../ctg/server/admin.control.lua)
  - Registered `adminSetHandicapMinPercentages` with `addEvent("adminSetHandicapMinPercentages", true)`.
  - Added `addEventHandler("adminSetHandicapMinPercentages", resourceRoot, ...)` which enforces `isAuthorizedAdmin(client)`, parses both percentages via `tonumber` (rejecting `nil`/`NaN`), clamps and rounds both to integers in `[1, 100]`, updates `consts.handicapHandlingMinPercentage` and `consts.handicapTotalMinPercentage` via `updateProps()`, logs via `outputDebugString`, and broadcasts confirmation to `root`.
- [`ctg/client/admin_dgs.lua`](../../../ctg/client/admin_dgs.lua)
  - Added module-level locals `handicapScoreMinEdit` and `handicapTotalMinEdit`, cleared to `nil` in `closeAdminWindow()`.
  - Added **Handicap Min Speed %** controls (`Score:`, `Total:`, `Set Handicap %` button, and helper label) to the **Game State** tab of the Admin Panel (`F6`), validating numeric inputs before triggering `adminSetHandicapMinPercentages`.
  - Extended `updatePropsFieldsUI()` to sync both new edit fields (skipping focused edits) and called `updatePropsFieldsUI()` after creating the **Game State** tab edits so values populate on open.
  - Updated the `Save Props` click handler to use the latest `getElementData(resourceRoot, "props") or localConsts` as its base so saving momentum edits does not revert runtime `props.consts` changes.

### Files Unchanged
- `ctg/server/catch.up.lua`: Already reads `getConst().handicapHandlingMinPercentage` and `getConst().handicapTotalMinPercentage` dynamically on each 5-second tick.
- `ctg/ctg.server.properties.lua`: Existing defaults (`0.8` and `0.7`) remain unchanged.
- `ctg/meta.xml`: All modified scripts are already registered in valid load order.

### Key Architectural & Behavioral Notes
- **Server-authoritative & authorized:** Unlike some older admin handlers, `adminSetHandicapMinPercentages` enforces `isAuthorizedAdmin(client)` and validates/clamps inputs on the server to `[1, 100]` (preventing `0%` handling values from freezing vehicles).
- **UI & sync convention:** Displays and accepts **Min Speed %** (`80` / `70` by default, lower = stronger slowdown), matching `props.consts` and the right-edge HUD readout. Updates sync automatically to all clients via `updateProps()` / `onClientElementDataChange` (`dataName == "props"`).
- **Stale cache protection:** `Save Props` now reads the latest synced `props` element data before applying `momentumRows` edits, avoiding accidental overwrite of runtime handicap settings.

### Verification Performed
- **Static & Cross-File Consistency Checks:**
  - Verified `triggerServerEvent("adminSetHandicapMinPercentages", resourceRoot, scoreVal, totalVal)` matches `addEvent("adminSetHandicapMinPercentages", true)` and `addEventHandler("adminSetHandicapMinPercentages", resourceRoot, ...)`.
  - Verified element data keys (`props`, `consts.handicapHandlingMinPercentage`, `consts.handicapTotalMinPercentage`) match `ctg/ctg.server.properties.lua` and `ctg/server/catch.up.lua`.
  - Verified `ctg/meta.xml` load order (`ctg.server.properties.lua` -> `server/admin.control.lua` -> `server/catch.up.lua` -> `client/admin_dgs.lua`).
  - Verified Lua syntax manually (matching `end`s, locals, commas, and MTA API calls).
- **Environment Limitations:**
  - `luac`, `luajit`, and `lua` binaries are not installed in this environment.
  - `c:\games\mtasa\server\MTA Server.exe` could not be accessed from the sandbox (`PermissionDenied`), so the headless server smoke test was not executed here.

### Manual MTA:SA Test Checklist
- [ ] Run `restart ctg` and enable `/debugscript 3`: confirm zero errors/warnings on server and client.
- [ ] Open Admin Panel (`F6`) -> **Game State** tab: confirm fields display `80` (Score) and `70` (Total) initially.
- [ ] Set Score to `50` and Total to `40`, click `Set Handicap %`: confirm chat broadcast + debug log, and within ~5s high-scoring players' right-edge percentage readout and vehicle handling reflect the new lower floors.
- [ ] Test non-numeric input (`abc`): confirm red client error message and no server change.
- [ ] Test out-of-range numeric input (`0`, `-10`, `150`): confirm server clamps to `[1, 100]` and GUI refreshes to the clamped value.
- [ ] As a non-admin player, attempt to trigger `adminSetHandicapMinPercentages`: confirm unauthorized error and no change to `props.consts`.
- [ ] Click `Save Props` after updating handicap %: confirm `handicapHandlingMinPercentage` and `handicapTotalMinPercentage` are **not** reverted.
- [ ] Run `restart ctg`: confirm values initialize back to `80` and `70`.
- [ ] Reopen the Admin Panel and edit values while another update arrives: confirm no nil-element errors and focused edit boxes are not overwritten.
