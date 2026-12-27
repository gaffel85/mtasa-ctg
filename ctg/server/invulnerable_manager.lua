local invulnerablePlayers = {}
local upsideDownSince = {}
local monitorTimer = nil

local function stopMonitorTimerIfEmpty()
    if next(invulnerablePlayers) == nil and isTimer(monitorTimer) then
        killTimer(monitorTimer)
        monitorTimer = nil
    end
end

local function checkInvulnerablePlayers()
    local now = getTickCount()
    local consts = getConst()
    local thresholdMs = (consts and consts.invulnerableUpsideDownRespawnMs) or 5000

    local invalidPlayers = {}
    for player in pairs(invulnerablePlayers) do
        if not isElement(player) then
            table.insert(invalidPlayers, player)
        elseif isPedDead(player) or getElementData(player, "isRewinding") == true then
            upsideDownSince[player] = nil
        else
            local vehicle = getPedOccupiedVehicle(player)
            if not isElement(vehicle) then
                upsideDownSince[player] = nil
            else
                setVehicleDamageProof(vehicle, true)
                if isVehicleUpsideDown(vehicle) then
                    if not upsideDownSince[player] then
                        upsideDownSince[player] = now
                    elseif now - upsideDownSince[player] >= thresholdMs then
                        upsideDownSince[player] = nil
                        killPed(player, player)
                    end
                else
                    upsideDownSince[player] = nil
                end
            end
        end
    end

    for _, player in ipairs(invalidPlayers) do
        invulnerablePlayers[player] = nil
        upsideDownSince[player] = nil
    end

    stopMonitorTimerIfEmpty()
end

local function startMonitorTimerIfNeeded()
    if not isTimer(monitorTimer) then
        local consts = getConst()
        local intervalMs = (consts and consts.invulnerableCheckIntervalMs) or 250
        monitorTimer = setTimer(checkInvulnerablePlayers, intervalMs, 0)
    end
end

function applyInvulnerabilityToVehicle(player, vehicle)
    if isElement(player) and isPlayerInvulnerable(player) and isElement(vehicle) then
        setVehicleDamageProof(vehicle, true)
    end
end

function setPlayerInvulnerable(player, enabled)
    if not isElement(player) or getElementType(player) ~= "player" then
        return false
    end

    enabled = (enabled == true)
    setElementData(player, getPlayerInvulnerableDataKey(), enabled)

    local vehicle = getPedOccupiedVehicle(player)
    if enabled then
        invulnerablePlayers[player] = true
        upsideDownSince[player] = nil

        if isElement(vehicle) then
            setVehicleDamageProof(vehicle, true)
            if getElementHealth(vehicle) < 1000 then
                setElementHealth(vehicle, 1000)
            end
        end

        if not isPedDead(player) and getElementHealth(player) < 100 then
            setElementHealth(player, 100)
        end

        startMonitorTimerIfNeeded()
    else
        invulnerablePlayers[player] = nil
        upsideDownSince[player] = nil

        if isElement(vehicle) and getElementData(player, "isRewinding") ~= true then
            setVehicleDamageProof(vehicle, false)
        end

        stopMonitorTimerIfEmpty()
    end

    return true
end

addEventHandler("onPlayerVehicleEnter", root, function(vehicle, seat)
    if seat == 0 and isPlayerInvulnerable(source) then
        applyInvulnerabilityToVehicle(source, vehicle)
    end
end)

addEventHandler("onPlayerJoin", root, function()
    setElementData(source, getPlayerInvulnerableDataKey(), false)
end)

addEventHandler("onPlayerQuit", root, function()
    invulnerablePlayers[source] = nil
    upsideDownSince[source] = nil
    stopMonitorTimerIfEmpty()
end)

addEventHandler("onResourceStop", resourceRoot, function()
    if isTimer(monitorTimer) then
        killTimer(monitorTimer)
        monitorTimer = nil
    end

    for player in pairs(invulnerablePlayers) do
        if isElement(player) then
            local vehicle = getPedOccupiedVehicle(player)
            if isElement(vehicle) then
                setVehicleDamageProof(vehicle, false)
            end
            setElementData(player, getPlayerInvulnerableDataKey(), false)
        end
    end

    invulnerablePlayers = {}
    upsideDownSince = {}
end)
