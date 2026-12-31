local transitionPhase = nil -- nil | "delay" | "fade_out" | "black" | "gold_preview" | "countdown"
local activeTimers = {}
local spawnPos = nil -- { x, y, z, rz }
local goldPos = nil -- { x, y, z }
local previewStartTick = nil
local previewEndTick = nil
local countdownEndTick = nil
local lockedPlayers = {}

local function getTransitionConfig()
    local consts = getConst and getConst() or {}
    return {
        postVictoryDelayMs = consts.postVictoryDelayMs or 3000,
        roundFadeOutMs = consts.roundFadeOutMs or 1000,
        roundBlackHoldMs = consts.roundBlackHoldMs or 500,
        roundFadeInMs = consts.roundFadeInMs or 1000,
        goldPreviewOrbitMs = consts.goldPreviewOrbitMs or 8000,
        roundStartCountdownSeconds = consts.roundStartCountdownSeconds or 3,
        roundStartGhostAfterGoSeconds = consts.roundStartGhostAfterGoSeconds or 3,
    }
end

local function clearActiveTimers()
    for _, timerHandle in ipairs(activeTimers) do
        if isTimer(timerHandle) then
            killTimer(timerHandle)
        end
    end
    activeTimers = {}
end

local function scheduleTimer(fn, delayMs)
    local timerHandle
    timerHandle = setTimer(function()
        for i = #activeTimers, 1, -1 do
            if activeTimers[i] == timerHandle then
                table.remove(activeTimers, i)
                break
            end
        end
        fn()
    end, delayMs, 1)
    table.insert(activeTimers, timerHandle)
    return timerHandle
end

local function computeHeadingToTarget(x1, y1, x2, y2)
    return (-math.deg(math.atan2(x2 - x1, y2 - y1))) % 360
end

local function getVehicleGroundOffset(vehicle)
    if isElement(vehicle) and getVehicleSizeData then
        local _, _, _, z1 = getVehicleSizeData(vehicle)
        -- z1 is the negative distance from vehicle center to base of model.
        -- Guard against the defaultSide (7) fallback when a model is missing from vehicleSizeData.
        if type(z1) == "number" and z1 < 0 and z1 > -3 then
            return -z1 + 0.1
        end
    end
    return 1.0
end

local function lockVehicleAndPlayer(player, vehicle, ghostSeconds, fadeBlack)
    if not isElement(player) then return end

    if isElement(vehicle) then
        setElementVelocity(vehicle, 0, 0, 0)
        setElementAngularVelocity(vehicle, 0, 0, 0)
        setElementFrozen(vehicle, true)
    end

    toggleAllControls(player, false, true, false)
    lockedPlayers[player] = true

    if makePlayerGhost then
        makePlayerGhost(player, ghostSeconds, true, false)
    end

    if fadeBlack then
        fadeCamera(player, false, 0)
    end
end

local function placeAndLockPlayer(player, x, y, z, rz, ghostSeconds, fadeBlack)
    if not isElement(player) then return end

    local vehicle = getPedOccupiedVehicle(player)

    if isPedDead(player) or not isElement(vehicle) then
        local model = (getCurrentVehicle and getCurrentVehicle()) or 411
        vehicle = createVehicle(model, x, y, z + 1.0, 0, 0, rz, "Hunter")
        local spawnZ = z + getVehicleGroundOffset(vehicle)
        if isElement(vehicle) then
            setElementPosition(vehicle, x, y, spawnZ)
            setElementVelocity(vehicle, 0, 0, 0)
            setElementAngularVelocity(vehicle, 0, 0, 0)
            setElementFrozen(vehicle, true)
        end
        spawnPlayer(player, x, y, spawnZ, rz, 285)
        toggleAllControls(player, false, true, false)
        lockedPlayers[player] = true
        if fadeBlack then
            fadeCamera(player, false, 0)
        end

        scheduleTimer(function()
            if not isElement(player) then return end
            if isElement(vehicle) then
                warpPedIntoVehicle(player, vehicle)
                setElementPosition(vehicle, x, y, spawnZ)
                setElementRotation(vehicle, 0, 0, rz)
            end
            if transitionPhase ~= "gold_preview" then
                setCameraTarget(player, player)
            end
            if transitionPhase ~= nil then
                local stillBlack = (transitionPhase == "fade_out" or transitionPhase == "black")
                lockVehicleAndPlayer(player, vehicle, ghostSeconds, stillBlack)
            else
                if isElement(vehicle) then
                    setElementFrozen(vehicle, false)
                end
                toggleAllControls(player, true, true, true)
                lockedPlayers[player] = nil
                fadeCamera(player, true, 0)
            end
        end, 50)
        return
    end

    local spawnZ = z + getVehicleGroundOffset(vehicle)
    setElementPosition(vehicle, x, y, spawnZ)
    setElementRotation(vehicle, 0, 0, rz)
    fixVehicle(vehicle)
    lockVehicleAndPlayer(player, vehicle, ghostSeconds, fadeBlack)
end

function isRoundTransitionLocked()
    return transitionPhase ~= nil
end

function handlePlayerJoinDuringTransition(player)
    if not transitionPhase or not isElement(player) then return end

    local cfg = getTransitionConfig()
    local shouldBeBlack = (transitionPhase == "fade_out" or transitionPhase == "black")

    if shouldBeBlack then
        fadeCamera(player, false, 0)
    elseif transitionPhase == "gold_preview" or transitionPhase == "countdown" then
        fadeCamera(player, true, 0)
    end

    if spawnPos then
        local ghostSeconds = cfg.roundStartCountdownSeconds + cfg.roundStartGhostAfterGoSeconds
        if transitionPhase == "gold_preview" and previewEndTick then
            local remainingPreviewSec = math.max(0.5, (previewEndTick - getTickCount()) / 1000)
            ghostSeconds = remainingPreviewSec + cfg.roundStartCountdownSeconds + cfg.roundStartGhostAfterGoSeconds
        elseif transitionPhase == "countdown" and countdownEndTick then
            local remainingSec = math.max(0.5, (countdownEndTick - getTickCount()) / 1000)
            ghostSeconds = remainingSec + cfg.roundStartGhostAfterGoSeconds
        end
        placeAndLockPlayer(player, spawnPos.x, spawnPos.y, spawnPos.z, spawnPos.rz, ghostSeconds, shouldBeBlack)
    elseif transitionPhase == "delay" then
        return
    end

    if transitionPhase == "gold_preview" and goldPos and previewStartTick and previewEndTick then
        local elapsedMs = math.max(0, getTickCount() - previewStartTick)
        local durationMs = math.max(100, previewEndTick - previewStartTick)
        triggerClientEvent(player, "onClientGoldPreviewStart", resourceRoot, goldPos.x, goldPos.y, goldPos.z, durationMs, elapsedMs)
    elseif transitionPhase == "countdown" and countdownEndTick then
        local remainingSec = math.max(1, math.ceil((countdownEndTick - getTickCount()) / 1000))
        triggerClientEvent(player, "onClientRoundCountdownStart", resourceRoot, remainingSec)
    end
end

function releaseAllPlayers()
    local cfg = getTransitionConfig()
    clearActiveTimers()

    for _, player in ipairs(getElementsByType("player")) do
        if isElement(player) then
            local vehicle = getPedOccupiedVehicle(player)
            if isElement(vehicle) then
                setElementFrozen(vehicle, false)
            end
            toggleAllControls(player, true, true, true)
            if makePlayerGhost then
                makePlayerGhost(player, cfg.roundStartGhostAfterGoSeconds, true, false)
            end
        end
    end

    lockedPlayers = {}
    goldPos = nil
    previewStartTick = nil
    previewEndTick = nil
    countdownEndTick = nil
    transitionPhase = nil
    spawnPos = nil
end

function cancelRoundTransition()
    local hadTransition = transitionPhase ~= nil or #activeTimers > 0 or next(lockedPlayers) ~= nil
    clearActiveTimers()

    for _, player in ipairs(getElementsByType("player")) do
        if isElement(player) then
            local vehicle = getPedOccupiedVehicle(player)
            if isElement(vehicle) then
                setElementFrozen(vehicle, false)
            end
            toggleAllControls(player, true, true, true)
            if hadTransition then
                setCameraTarget(player, player)
            end
            fadeCamera(player, true, 0)
        end
    end

    lockedPlayers = {}
    goldPos = nil
    previewStartTick = nil
    previewEndTick = nil
    countdownEndTick = nil
    transitionPhase = nil
    spawnPos = nil

    if hadTransition then
        triggerClientEvent("onClientGoldPreviewStop", resourceRoot)
        triggerClientEvent("onClientRoundCountdownStop", resourceRoot)
    end
end

function startPostDeliveryTransition(oldHideoutEdl)
    cancelRoundTransition()
    if cancelScheduledGold then
        cancelScheduledGold()
    end

    local cfg = getTransitionConfig()
    local sx, sy, sz
    if type(oldHideoutEdl) == "table" and oldHideoutEdl.x and oldHideoutEdl.y then
        sx, sy, sz = oldHideoutEdl.x, oldHideoutEdl.y, oldHideoutEdl.z or 0
    else
        sx, sy, sz = coordsFromEdl(oldHideoutEdl)
    end
    spawnPos = { x = sx, y = sy, z = sz, rz = 0 }
    transitionPhase = "delay"

    -- Step 1: Brief post-victory delay before fading to black
    scheduleTimer(function()
        transitionPhase = "fade_out"
        local fadeOutSec = cfg.roundFadeOutMs / 1000
        for _, player in ipairs(getElementsByType("player")) do
            if isElement(player) then
                fadeCamera(player, false, fadeOutSec)
            end
        end

        -- Step 2: Black screen setup (rotate vehicle, place gold, gather & orient & lock & ghost players)
        scheduleTimer(function()
            transitionPhase = "black"

            if nextVehicle then
                nextVehicle()
            end

            local gx, gy, gz = spawnNewGold()
            gx = tonumber(gx) or 0
            gy = tonumber(gy) or 0
            gz = tonumber(gz) or 0
            goldPos = { x = gx, y = gy, z = gz }
            local rz = computeHeadingToTarget(sx, sy, gx, gy)
            spawnPos = { x = sx, y = sy, z = sz, rz = rz }

            local initialGhostSeconds = (cfg.roundBlackHoldMs + cfg.goldPreviewOrbitMs) / 1000
                + cfg.roundStartCountdownSeconds
                + cfg.roundStartGhostAfterGoSeconds

            for _, player in ipairs(getElementsByType("player")) do
                if isElement(player) then
                    local px, py, pz, prz = sx, sy, sz, rz
                    if consumePlayerHeadStartForRound and consumePlayerHeadStartForRound(player) then
                        local hsLoc = findHeadStartLocation and findHeadStartLocation(sx, sy, sz, gx, gy, gz)
                        if hsLoc then
                            px, py, pz = hsLoc.x, hsLoc.y, hsLoc.z
                            prz = computeHeadingToTarget(px, py, gx, gy)
                            outputDebugString(string.format("[HEADSTART] Placing %s at head start (%.1f,%.1f,%.1f) rz=%.1f", getPlayerName(player), px, py, pz, prz))
                        else
                            outputDebugString(string.format("[HEADSTART] %s eligible but no location found; falling back to start (%.1f,%.1f,%.1f)", getPlayerName(player), sx, sy, sz))
                        end
                    end
                    placeAndLockPlayer(player, px, py, pz, prz, initialGhostSeconds, true)
                end
            end

            -- Step 3: Fade in onto a single 360-degree camera orbit preview around the new Gold Bar
            scheduleTimer(function()
                transitionPhase = "gold_preview"
                previewStartTick = getTickCount()
                previewEndTick = previewStartTick + cfg.goldPreviewOrbitMs

                triggerClientEvent("onClientGoldPreviewStart", resourceRoot, gx, gy, gz, cfg.goldPreviewOrbitMs, 0)

                local fadeInSec = cfg.roundFadeInMs / 1000
                for _, player in ipairs(getElementsByType("player")) do
                    if isElement(player) then
                        fadeCamera(player, true, fadeInSec)
                    end
                end

                -- Step 4: Jump camera to start position and begin synchronized countdown while locked
                scheduleTimer(function()
                    previewStartTick = nil
                    previewEndTick = nil
                    triggerClientEvent("onClientGoldPreviewStop", resourceRoot)
                    for _, player in ipairs(getElementsByType("player")) do
                        if isElement(player) then
                            setCameraTarget(player, player)
                        end
                    end

                    transitionPhase = "countdown"
                    local countdownSeconds = cfg.roundStartCountdownSeconds
                    countdownEndTick = getTickCount() + (countdownSeconds * 1000)
                    triggerClientEvent("onClientRoundCountdownStart", resourceRoot, countdownSeconds)

                    -- Step 5: Simultaneous release at countdown 0
                    scheduleTimer(function()
                        releaseAllPlayers()
                    end, countdownSeconds * 1000)
                end, cfg.goldPreviewOrbitMs)
            end, cfg.roundBlackHoldMs)
        end, cfg.roundFadeOutMs)
    end, cfg.postVictoryDelayMs)
end

addEventHandler("onPlayerQuit", root, function()
    lockedPlayers[source] = nil
end)

addEventHandler("onResourceStop", resourceRoot, function()
    cancelRoundTransition()
end)
