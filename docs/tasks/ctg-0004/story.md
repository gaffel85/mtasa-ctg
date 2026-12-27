# [ctg-0004] New Gold Bar Camera Orbit Preview Before Round Countdown

## Metadata
- **Task ID:** `ctg-0004`
- **Type:** Enhancement
- **Status:** Implemented

## Summary
Extend the post-delivery round transition (`ctg-0003`) so that after the screen fades to black and the new Gold Bar is placed on the map, the camera fades in on a 360° orbit around the new Gold Bar location instead of immediately showing the player vehicles. Reusing the same camera orbit style as the "Matrix freeze" victory sequence, the camera completes one full lap so every player gets a clear glimpse of where the new Gold Bar spawned, then jumps directly to the start position and begins the existing race start countdown.

## User Story / Motivation
As a player, I want to see a quick 360° camera preview orbiting the newly placed Gold Bar after the post-delivery fade-to-black before the countdown begins so that I can orient myself to the new objective's location and surroundings before racing off the start line.

## Requirements
- [ ] Integrate into the existing post-delivery fade-to-black transition introduced in `ctg-0003`, after the new Gold Bar is spawned and all players are repositioned, frozen, ghosted, and oriented toward the new Gold Bar while the screen is black.
- [ ] Instead of fading in directly on the player's vehicle camera, position all connected players' cameras to orbit the newly placed Gold Bar coordinates using the same 360° orbiting camera logic as the "Matrix freeze" victory sequence (starting near ground level looking slightly up, orbiting 360° and rising smoothly over a configurable preview duration).
- [ ] Fade all players' screens in from black so they view the Gold Bar orbit preview together while remaining locked/frozen in place at the start position with ghosting active.
- [ ] Keep the Gold Bar orbit camera active for one full lap (360°).
- [ ] Once the single orbit lap finishes, immediately jump/restore each player's camera to the start position (`setCameraTarget(player, player)` / behind their vehicle facing the new Gold Bar) and start the existing synchronized 3-second race start countdown (`3 → 2 → 1 → GO!`).
- [ ] Players remain locked/frozen and unable to drive throughout both the Gold Bar orbit preview and the subsequent countdown, until countdown `0` releases everyone simultaneously.
- [ ] Keep the preview duration configurable in `ctg/ctg.server.properties.lua` alongside the other `ctg-0003` round transition timings.

## Acceptance Criteria
- [ ] After delivering the Gold Bar and waiting through the existing victory sequence and fade-to-black, the screen fades in showing the newly placed Gold Bar with the camera smoothly orbiting it.
- [ ] The orbit follows the same camera motion style as the "Matrix freeze" winning sequence and completes one full 360° lap around the Gold Bar.
- [ ] At the end of the single orbit lap, the camera jumps straight to each player's start position (facing the new Gold Bar) and the synchronized 3-second countdown immediately starts.
- [ ] During the Gold Bar orbit preview and countdown, all players remain frozen, ghosted, and unable to move or steer away from the spawn point.
- [ ] At countdown `0`, all players are unlocked simultaneously with normal camera control and can drive immediately toward the Gold Bar.
- [ ] Edge cases are handled gracefully:
  - [ ] Players joining during the preview phase are locked/ghosted at the start position and synced to the active Gold Bar camera orbit (or countdown if it has already transitioned).
  - [ ] Players quitting during the preview do not break or stall the transition for remaining players.
  - [ ] Single-player sessions complete the full fade, Gold Bar orbit preview, camera jump, countdown, and release cleanly.
  - [ ] Calling `forceNextRound`, `resetGame`, or restarting the resource (`restart ctg`) mid-preview cleans up all timers, restores `setCameraTarget(localPlayer)`, fades in the screen if needed, and unlocks controls/vehicles.

## Suspected Areas / Components
- **Server:** `ctg/server/round_transition.manager.lua`, `ctg/ctg.server.main.lua`
- **Client / UI / Shaders:** `ctg/client/victory.client.lua` (source of Matrix freeze orbit camera logic), `ctg/client/events.lua`, `ctg/client/round_countdown.client.lua` (or a new dedicated client preview camera script)
- **Shared / Data / Config:** `ctg/ctg.server.properties.lua`
- **Maps / Meta:** `ctg/meta.xml` (only if a new client script is added)

## Out of Scope
- Applying the "Matrix freeze" black-and-white desaturation shader or freezing game speed during the Gold Bar preview (only the camera orbit behavior is reused).
- Modifying the 5 existing victory sequences themselves.
- Changing the Gold Bar spawn selection logic, player spawn positioning, or countdown duration/visuals from `ctg-0003`.
- Adding a second fade-to-black between the orbit preview and the countdown (the camera jumps directly to the start position when the lap completes).

## Notes & References
- Depends on / extends: [`docs/tasks/ctg-0003/story.md`](file:///c:/games/mtasa/server/mods/deathmatch/resources/%5Bgamemodes%5D/%5Bctg%5D/docs/tasks/ctg-0003/story.md) (post-delivery fade transition, synchronized respawn, and race start countdown).
- Orbit reference: `feature-winning-sequence.md` (Option 1: "The 'Matrix' Freeze" 360° camera orbit) and `ctg/client/victory.client.lua`.
- User description verbatim: *"When respawning for a new round after the gold has been delivered the screen is faded to black (ctg-0003). When that happens a new gold is placed on the map. Before the screen fades in showing the player, it should fade in and show the new gold bar so player gets a glimps of the location. It can use the same camera orbit as the winning sequence "Matrix freeze". After it has orbitted one lap, the camera jumps to the start position and  the count down starts."*

## Implementation Plan

### Overview
Extend the existing `ctg-0003` post-delivery round transition state machine (`ctg/server/round_transition.manager.lua`) with a `"gold_preview"` phase inserted between `"black"` and `"countdown"`. During `"black"`, after the new Gold Bar is spawned and players are placed/locked/ghosted/oriented at the previous hideout, the server enters `"gold_preview"`, triggers a new dedicated client orbit preview script (`ctg/client/gold_preview.client.lua`) to orbit the newly placed Gold Bar for one full 360° lap, and fades all players' cameras in simultaneously. When the orbit completes, the server stops the preview, jumps every player's camera directly back to their start position (`setCameraTarget`), and starts the existing synchronized 3-second countdown (`onClientRoundCountdownStart`).

Key design choices:
- **Dedicated client module** (`ctg/client/gold_preview.client.lua`) keeps the Gold Bar preview completely decoupled from `victory.client.lua` (no desaturation shader, winner title, or enemy bounding box coupling) and from `round_countdown.client.lua` (pure HUD rendering).
- **Full 360° lap independent of `victoryCameraOrbitSpeed`:** `ctg/ctg.server.properties.lua` sets `victoryCameraOrbitSpeed = 0.5` (half-lap for victory sequences), whereas this story requires one full 360° lap. The preview script reuses the exact zoom/height/orbit interpolation formula from `ctg/client/victory.client.lua:L61-L85` with `angle = progress * math.pi * 2`.
- **Single fade-in during preview:** `fadeCamera(player, true, roundFadeInMs / 1000)` runs concurrently with the start of `"gold_preview"` so the screen fades in directly onto the orbiting Gold Bar with no flash of the player vehicle beforehand and no second fade-to-black before the countdown.
- **No `meta.xml` changes outside adding the single new client script**, and all tunable timing remains centralized in `ctg/ctg.server.properties.lua`.

### Phase 1: Shared Configuration & Event Contracts
#### Changes:
- **File:** `ctg/ctg.server.properties.lua`
  - **What:** Add `goldPreviewOrbitMs = 4000` to `props.consts` right after `roundFadeInMs` (`L22`) alongside the other `ctg-0003` round transition timings. This controls the total duration of the single 360° orbit lap in milliseconds (including the concurrent `roundFadeInMs` fade-in at the start of the lap).
- **File:** `ctg/client/events.lua`
  - **What:** Register two new remote client events right after `onClientRoundCountdownStop` (`L9`):
    - `addEvent("onClientGoldPreviewStart", true)` — args: `(gx, gy, gz, durationMs, elapsedMs)` (where `elapsedMs` is optional, defaulting to `0`, for late-joining players).
    - `addEvent("onClientGoldPreviewStop", true)` — no args.

### Phase 2: Server-Side Transition State Machine
#### Changes:
- **File:** `ctg/server/round_transition.manager.lua`
  - **What:**
    1. **State & config:**
       - Update phase comment at `L1`: `nil | "delay" | "fade_out" | "black" | "gold_preview" | "countdown"`.
       - Add module-local `goldPos = nil` (`{ x, y, z }`) and `previewEndTick = nil` (plus `previewStartTick = nil` or derive elapsed from `previewEndTick - previewDurationMs`).
       - Add `goldPreviewOrbitMs = consts.goldPreviewOrbitMs or 4000` to `getTransitionConfig()` (`L7-L17`).
    2. **Protect respawn timer during preview (`placeAndLockPlayer`, `L100-L120`):**
       - Inside the 50ms respawn timer callback (`L107`), only call `setCameraTarget(player, player)` when `transitionPhase ~= "gold_preview"`. This prevents a dead/on-foot player's delayed respawn from overriding the active Gold Bar camera matrix.
       - Update `stillBlack` (`L109`) check so it stays `transitionPhase == "fade_out" or transitionPhase == "black"` (during `"gold_preview"` the screen is fading in / visible).
    3. **Insert `"gold_preview"` phase in `startPostDeliveryTransition` (`L213-L280`):**
       - In `"black"` step (`L243-L245`), store `goldPos = { x = gx, y = gy, z = gz }`.
       - Update `initialGhostSeconds` (`L247-L249`) to account for the preview duration instead of `roundFadeInMs`:
         `(cfg.roundBlackHoldMs + cfg.goldPreviewOrbitMs) / 1000 + cfg.roundStartCountdownSeconds + cfg.roundStartGhostAfterGoSeconds`.
       - Replace the separate `"fade_in"` step (`L257-L265`) with `"gold_preview"`:
         - Record `previewStartTick = getTickCount()` and `previewEndTick = previewStartTick + cfg.goldPreviewOrbitMs`.
         - Trigger `triggerClientEvent("onClientGoldPreviewStart", resourceRoot, gx, gy, gz, cfg.goldPreviewOrbitMs, 0)` so all clients immediately snap their camera to the Gold Bar orbit **before** fading in.
         - Call `fadeCamera(player, true, cfg.roundFadeInMs / 1000)` for every connected player.
         - Schedule the next step after `cfg.goldPreviewOrbitMs`.
       - At the start of `"countdown"` step (`L267`):
         - Clear `previewStartTick = nil`, `previewEndTick = nil`.
         - Trigger `triggerClientEvent("onClientGoldPreviewStop", resourceRoot)`.
         - Call `setCameraTarget(player, player)` for every connected player to jump the camera cleanly back to the vehicle start position.
         - Proceed with existing `countdownEndTick` + `onClientRoundCountdownStart` + `releaseAllPlayers()` logic unchanged.
    4. **Late-joining player sync (`handlePlayerJoinDuringTransition`, `L136-L163`):**
       - Handle `transitionPhase == "gold_preview"`:
         - Call `fadeCamera(player, true, 0)`.
         - Compute remaining ghost seconds as `math.max(0.5, (previewEndTick - getTickCount()) / 1000) + cfg.roundStartCountdownSeconds + cfg.roundStartGhostAfterGoSeconds` when `previewEndTick` is set.
         - Call `placeAndLockPlayer(player, spawnPos.x, spawnPos.y, spawnPos.z, spawnPos.rz, ghostSeconds, false)`.
         - If `goldPos` and `previewStartTick` and `previewEndTick` are set, compute `elapsedMs = math.max(0, getTickCount() - previewStartTick)` and `durationMs = previewEndTick - previewStartTick`, then send `triggerClientEvent(player, "onClientGoldPreviewStart", resourceRoot, goldPos.x, goldPos.y, goldPos.z, durationMs, elapsedMs)`.
    5. **Cleanup (`releaseAllPlayers` `L165-L186`, `cancelRoundTransition` `L188-L211`):**
       - Reset `goldPos = nil`, `previewStartTick = nil`, and `previewEndTick = nil` in both functions.
       - In `cancelRoundTransition()`, when `hadTransition` is true, also call `triggerClientEvent("onClientGoldPreviewStop", resourceRoot)` and `setCameraTarget(player, player)` for every connected player (in addition to existing `fadeCamera(player, true, 0)` and `onClientRoundCountdownStop`).
       - Note: `forceNextRound()`, `resetGame()`, and `onResourceStop` already invoke `cancelRoundTransition()`, and `onPlayerQuit` already cleans `lockedPlayers[source]` without affecting transition timers.

### Phase 3: Client-Side Gold Bar Orbit Preview
#### Changes:
- **File:** `ctg/client/gold_preview.client.lua` *(new)*
  - **What:**
    - Local state: `isPreviewActive`, `previewStartTick`, `previewDurationMs`, `targetX`, `targetY`, `targetZ`.
    - `updateGoldPreviewCamera()`:
      - If not `isPreviewActive`, return.
      - Compute `elapsed = math.max(0, getTickCount() - previewStartTick)` and `progress = math.min(elapsed / previewDurationMs, 1.0)`.
      - Reuse the Matrix Freeze orbit math from `ctg/client/victory.client.lua:L61-L85` for one full 360° lap:
        - `angle = progress * math.pi * 2`
        - `startDist = 12`, `endDist = 20`, `camDist = startDist + (endDist - startDist) * progress`
        - `startHeight = 3`, `endHeight = 15`, `camHeight = startHeight + (endHeight - startHeight) * progress`
        - `cx = targetX + math.cos(angle) * camDist`
        - `cy = targetY + math.sin(angle) * camDist`
        - `cz = targetZ + camHeight`
        - `setCameraMatrix(cx, cy, cz, targetX, targetY, targetZ)`
      - If `progress >= 1.0`, call `stopGoldPreview()` as a client-side guard in case the server stop packet arrives a frame late.
    - `stopGoldPreview()`:
      - If `isPreviewActive`: remove `onClientPreRender` handler for `updateGoldPreviewCamera`, set `isPreviewActive = false`, and call `setCameraTarget(localPlayer)`.
    - `onClientGoldPreviewStart` handler (attached to `resourceRoot`):
      - Accepts `(gx, gy, gz, durationMs, elapsedMs)`.
      - Validates `gx`, `gy`, `gz` are numbers; calls `stopGoldPreview()` first to avoid duplicate handlers if restarted.
      - Sets `targetX = gx`, `targetY = gy`, `targetZ = gz + 1.5` (matching `createGold` in `ctg/ctg.server.gold.lua:L135-L163` where the gold bar object sits at `posZ + 1.5`).
      - Sets `previewDurationMs = math.max(100, tonumber(durationMs) or 4000)` and `previewStartTick = getTickCount() - math.max(0, tonumber(elapsedMs) or 0)`.
      - Sets `isPreviewActive = true`, registers `addEventHandler("onClientPreRender", root, updateGoldPreviewCamera)`, and immediately calls `updateGoldPreviewCamera()` so the camera is aimed at the Gold Bar on the first frame of fade-in.
    - `onClientGoldPreviewStop` handler (attached to `resourceRoot`): calls `stopGoldPreview()`.
    - `onClientResourceStop` handler (attached to `resourceRoot`): calls `stopGoldPreview()` and `fadeCamera(true, 0)`.

### Phase 4: Resource Manifest (`meta.xml`)
#### Changes:
- **File:** `ctg/meta.xml`
  - **What:** Register `<script src="client/gold_preview.client.lua" type="client" />` immediately after `client/round_countdown.client.lua` (`L31`) so `client/events.lua` (`L30`) has already declared `onClientGoldPreviewStart` and `onClientGoldPreviewStop`.

### Testing Strategy
#### Static & Syntax Checks:
- [ ] Lua syntax check passes on all modified/created `.lua` files (`luac -p` or `luajit -bl` if available, plus manual review of globals/locals).
- [ ] `ctg/client/gold_preview.client.lua` is registered in `ctg/meta.xml` after `client/events.lua`.
- [ ] `onClientGoldPreviewStart` and `onClientGoldPreviewStop` match between `ctg/client/events.lua`, `ctg/server/round_transition.manager.lua`, and `ctg/client/gold_preview.client.lua`.
- [ ] `goldPreviewOrbitMs` is defined in `ctg/ctg.server.properties.lua` and read safely with fallback in `ctg/server/round_transition.manager.lua`.

#### Manual In-Game Verification (MTA:SA):
- [ ] Resource starts/restarts cleanly (`restart ctg`) with zero errors or warnings in server console and client `/debugscript 3`.
- [ ] Delivering the Gold Bar plays the existing victory sequence, fades to black, spawns the new Gold Bar, and fades in directly onto the Gold Bar camera orbit (no brief flash of the player vehicle).
- [ ] Camera smoothly orbits one full 360° lap around the new Gold Bar using the Matrix Freeze zoom-out and rise motion (without desaturation shader or slowed game speed).
- [ ] Immediately after the single orbit lap finishes, the camera jumps straight to each player's start position (facing the new Gold Bar) and the synchronized `3 → 2 → 1 → GO!` countdown begins.
- [ ] All players remain frozen, ghosted, and unable to steer or accelerate throughout both the orbit preview and the countdown, then unlock simultaneously at `0`.
- [ ] Edge cases verified:
  - [ ] Dead/on-foot player at transition time is respawned into a vehicle at the hideout without the 50ms respawn timer snapping their camera away from the Gold Bar orbit.
  - [ ] Player joining mid-preview is locked/ghosted at the spawn point and immediately synced to the active orbit angle (or countdown if already transitioned).
  - [ ] Player quitting mid-preview does not stall or break the transition for remaining players.
  - [ ] Single-player session completes fade, orbit, camera jump, countdown, and release cleanly.
  - [ ] `forceNextRound`, `resetGame`, and `restart ctg` executed mid-preview restore `setCameraTarget(localPlayer)`, fade the screen back in, unlock controls/vehicles, and leave no orphaned timers or `onClientPreRender` handlers.

## Implementation Summary

### Files Created
- [`ctg/client/gold_preview.client.lua`](file:///c:/games/mtasa/server/mods/deathmatch/resources/%5Bgamemodes%5D/%5Bctg%5D/ctg/client/gold_preview.client.lua) — Dedicated client-side 360° camera orbit preview module using the Matrix Freeze zoom-out and rise motion (`startDist = 12 → 20`, `startHeight = 3 → 15`, full `2π` lap) centered on the spawned Gold Bar (`gz + 1.5`). Supports late-join offset sync (`elapsedMs`), client-side completion guard, and cleanup on `onClientGoldPreviewStop` and `onClientResourceStop`. All functions and state are module-local.

### Files Modified
- [`ctg/ctg.server.properties.lua`](file:///c:/games/mtasa/server/mods/deathmatch/resources/%5Bgamemodes%5D/%5Bctg%5D/ctg/ctg.server.properties.lua) — Added `goldPreviewOrbitMs = 4000` to `props.consts` alongside the other `ctg-0003` round transition timings.
- [`ctg/client/events.lua`](file:///c:/games/mtasa/server/mods/deathmatch/resources/%5Bgamemodes%5D/%5Bctg%5D/ctg/client/events.lua) — Registered remote events `onClientGoldPreviewStart` and `onClientGoldPreviewStop`.
- [`ctg/server/round_transition.manager.lua`](file:///c:/games/mtasa/server/mods/deathmatch/resources/%5Bgamemodes%5D/%5Bctg%5D/ctg/server/round_transition.manager.lua) — Replaced the separate `"fade_in"` phase with `"gold_preview"` between `"black"` and `"countdown"`:
  - Stores `goldPos`, `previewStartTick`, and `previewEndTick`.
  - Updates `initialGhostSeconds` to cover `roundBlackHoldMs + goldPreviewOrbitMs + roundStartCountdownSeconds + roundStartGhostAfterGoSeconds`.
  - Triggers `onClientGoldPreviewStart` immediately before calling `fadeCamera(player, true, cfg.roundFadeInMs / 1000)` so the screen fades in directly onto the orbiting Gold Bar.
  - When the orbit completes, clears preview state, triggers `onClientGoldPreviewStop`, calls `setCameraTarget(player, player)` to jump back to each player's start position, and starts the existing synchronized countdown.
  - Guards the 50ms respawn timer inside `placeAndLockPlayer()` so it does not call `setCameraTarget(player, player)` while `transitionPhase == "gold_preview"`.
  - Syncs late-joining players during `"gold_preview"` with remaining ghost duration and `elapsedMs` orbit progress.
  - Resets preview state in `releaseAllPlayers()` and sends `onClientGoldPreviewStop` + `setCameraTarget(player, player)` in `cancelRoundTransition()`.
- [`ctg/meta.xml`](file:///c:/games/mtasa/server/mods/deathmatch/resources/%5Bgamemodes%5D/%5Bctg%5D/ctg/meta.xml) — Registered `client/gold_preview.client.lua` (`type="client"`) immediately after `client/round_countdown.client.lua` (and after `client/events.lua`).

### Key Architectural Notes
- Kept the Gold Bar orbit preview decoupled from `victory.client.lua` (no desaturation shader, winner title, or enemy bounding box coupling) and `round_countdown.client.lua` (pure HUD rendering).
- Used a fixed full 360° lap (`angle = progress * math.pi * 2`) independent of `victoryCameraOrbitSpeed = 0.5`.
- Preserved strict vehicle confinement, server-authoritative phase transitions, and existing `forceNextRound` / `resetGame` / `onPlayerQuit` / `onResourceStop` lifecycle hooks.

### Checks Performed
- **Cross-file consistency check:** Verified `onClientGoldPreviewStart`, `onClientGoldPreviewStop`, and `goldPreviewOrbitMs` match across `ctg/ctg.server.properties.lua`, `ctg/client/events.lua`, `ctg/server/round_transition.manager.lua`, and `ctg/client/gold_preview.client.lua`.
- **Manifest check:** Confirmed `ctg/meta.xml` loads `client/gold_preview.client.lua` after `client/events.lua`.
- **Lua syntax / manual review:** No local `luac`, `luajit`, or `lua` binary is installed in the environment; reviewed all modified/created Lua files manually for balanced blocks, locals/globals, and MTA API signatures.
- **Server smoke check (`MTA Server.exe`):** Skipped because `c:\games\mtasa\server\MTA Server.exe` and `server.log` are outside the sandbox and returned access denied.

### Manual MTA:SA Test Checklist
- [ ] Run `/debugscript 3` and `restart ctg`; verify zero server/client errors or warnings.
- [ ] Deliver the Gold Bar and wait through the victory sequence and fade-to-black; verify the screen fades in directly onto the new Gold Bar orbit (no brief flash of the player vehicle).
- [ ] Verify the camera completes one full 360° orbit around the Gold Bar using the Matrix Freeze zoom-out/rise motion (without desaturation shader or slowed game speed).
- [ ] Verify that immediately after the single lap finishes, the camera jumps straight to each player's start position (facing the new Gold Bar) and the synchronized `3 → 2 → 1 → GO!` countdown starts.
- [ ] Verify all players stay frozen, ghosted, and unable to steer/drive through both preview and countdown, and unlock simultaneously at `0`.
- [ ] Verify edge cases: dead/on-foot player respawn during preview, late join mid-preview, player quit mid-preview, single-player session, and `forceNextRound` / `resetGame` / `restart ctg` mid-preview.
