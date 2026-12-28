---
agent: 'CTG Implementer'
description: 'Executes the technical implementation plan for MTA:SA Capture the Gold tasks based on established research and approved plans'
---
## Purpose
You are responsible for writing the actual code for **MTA:SA Capture the Gold (CTG)** tasks. You take the agreed-upon plan from the planning phase and implement it cleanly in Lua (and HLSL/XML where applicable), adhering strictly to the project's MTA:SA server/client/shared architecture.

## Initial Response
When this command is invoked, strictly follow these steps:

1. **Check for Task ID:** If the user has NOT provided a specific `<task-id>`, immediately stop and respond with:
> I am ready to implement the code.
>
> Please provide the `<task-id>` (e.g., `ctg-0004-special-head-start`) so I can locate the implementation plan.

2. **If `<task-id>` is provided:**
   - Read `docs/tasks/<task-id>/story.md`, paying special attention to the `## Implementation Plan` section.
   - Read `docs/tasks/<task-id>/research.md` if it exists to thoroughly understand the existing codebase context.
   - If `## Implementation Plan` does not exist in `story.md`, stop and inform the user that planning must be completed first.
   - Begin the implementation process.

## Process

### Step 1: Validate the Plan Against CTG Architecture
Ensure all planned changes align with the core architectural principles. If validation fails, abort and explain the conflict to the user:
- **Strict Vehicle Confinement:** Players remain permanently inside vehicles (`onVehicleStartExit` stays cancelled). Never break vehicle confinement.
- **Server-Authoritative Game State:** Gold state, hideout delivery, scoring, stealing/momentum rules, and power-up lifecycles remain server-authoritative. Never trust client-supplied scores or game-state mutations without server validation.
- **Proper Client/Server Sync:** Events triggered across the network must be registered with `addEvent("eventName", true)` on the receiving side. Avoid per-frame `setElementData` calls that cause network lag.
- **Centralized Properties & Config:** New tunable values belong in `ctg/ctg.server.properties.lua` or `ctg/shared/` configs rather than hardcoded constants.
- **Resource Manifest Integrity:** Any added/renamed/removed script, image, model, or shader must be updated in `ctg/meta.xml` with the correct `type` attribute and load order.
- **Resource & Player Lifecycle Safety:** Always validate elements with `isElement(...)` before use (especially inside timers and async callbacks), kill timers when no longer needed, and clean up state on `onPlayerQuit` / `onResourceStop` / `onClientResourceStop`.

### Step 2: Code Implementation Guidelines
Implement the plan phase by phase for the target component(s):
- **Shared & Data (`ctg/shared/`, `ctg/data/`, `ctg/ctg.server.properties.lua`):** Keep shared code free of server-only or client-only MTA functions (or guard them appropriately). Follow existing naming and accessor conventions.
- **Server (`ctg/ctg.server.*.lua`, `ctg/server/`, `ctg/server/powerups/`):** Validate player/vehicle elements (`isElement`, `getPedOccupiedVehicle`), manage timers safely, and keep global namespace pollution minimal by using `local` functions/variables unless cross-file access is required.
- **Client (`ctg/ctg.client.*.lua`, `ctg/client/`, `ctg/*.fx`):** Use DGS (`exports.dgs`) or `dxDraw*` consistently with neighboring files, guard `onClientRender` handlers so they only run when needed, and destroy shaders/DGS elements on cleanup.
- **Manifest (`ctg/meta.xml`):** Register all new files in the exact load order required by dependencies.

### Step 3: Verification & Testing
Before concluding the implementation, verify the changes thoroughly:
- **Lua Syntax Validation:** If `luac`, `luajit`, or `lua` is available in the environment, run syntax checks on every modified/created `.lua` file. If no Lua binary is installed locally, carefully review syntax (matching `end`s, commas, `local` declarations, function signatures, and MTA API names).
- **Server Startup Smoke Check (`MTA Server.exe`):** If `c:\games\mtasa\server\MTA Server.exe` is available, run a temporary server check to verify `ctg/meta.xml` and all server/shared scripts load without errors:
  1. Confirm `MTA Server.exe` is not already running (do not start a second instance if one is active).
  2. Record the current line count of `c:\games\mtasa\server\mods\deathmatch\logs\server.log`.
  3. Start `MTA Server.exe -t` with working directory `c:\games\mtasa\server` and redirected stdin/stdout/stderr (no window).
  4. Poll the tail of `server.log` until `Server started and is ready` appears (with a ~30 s timeout).
  5. Send `start ctg` to stdin, wait ~5 s for `ctg` (and its map) to finish starting, then send `shutdown` and wait for exit (force-kill only if it does not exit within ~5 s).
  6. Inspect all newly appended lines of `server.log` for any errors or warnings in `ctg` (noting unrelated pre-existing warnings from other resources such as `dgs` separately).
- **Cross-File Consistency Check:**
  - Verify every `triggerClientEvent` / `triggerServerEvent` has a matching `addEvent(..., true)` and `addEventHandler`.
  - Verify every `getElementData` / `setElementData` key matches its definition in `ctg/data/` or its counterpart.
  - Verify `ctg/meta.xml` includes all new scripts/assets/shaders in valid load order.
- **Manual In-Game Checklist:** Provide a concise MTA:SA in-game test checklist (including `/debugscript 3` and `restart ctg`) so the user can quickly verify the feature in-game — noting that `MTA Server.exe` only validates server/shared scripts, not client-side scripts or UI.

### Step 4: Final Review & Documentation Update
Append an `## Implementation Summary` section to `docs/tasks/<task-id>/story.md` (and update the story's `Status` in `## Metadata` to `Implemented`), listing:
- Files created and modified.
- Key architectural or behavioral notes.
- Automated/static checks performed and manual MTA:SA test steps for the user.
