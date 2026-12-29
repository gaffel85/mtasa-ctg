local activeTarget = nil
local pathBuffer = {}
local lastSampleTick = 0
local isPreRenderBound = false
local lastLocalVeh = nil
local lastTargetVeh = nil
local previousTargets = {}

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function lerpAngle(a, b, t)
    local delta = ((b - a + 180) % 360) - 180
    return (a + delta * t) % 360
end

local function setPairCollision(playerA, playerB, collidable)
    if not isElement(playerA) or not isElement(playerB) or playerA == playerB then
        return
    end

    local vehA = getPedOccupiedVehicle(playerA)
    local vehB = getPedOccupiedVehicle(playerB)
    if not isElement(vehA) or not isElement(vehB) then
        return
    end

    if collidable then
        if type(isPlayerGhost) == "function" and (isPlayerGhost(playerA) or isPlayerGhost(playerB)) then
            return
        end
        if isToddlerFollowCollisionPair(playerA, playerB) then
            return
        end
    end

    setElementCollidableWith(vehA, vehB, collidable)
end

local function holdVehicleInPlace(veh)
    setElementVelocity(veh, 0, 0, 0)
    setElementAngularVelocity(veh, 0, 0, 0)
end

local function onToddlerPreRender()
    if not isElement(activeTarget) or activeTarget == localPlayer then
        return
    end

    local localVeh = getPedOccupiedVehicle(localPlayer)
    local targetVeh = getPedOccupiedVehicle(activeTarget)
    if not isElement(localVeh) or not isElement(targetVeh) then
        return
    end

    if localVeh ~= lastLocalVeh or targetVeh ~= lastTargetVeh then
        setElementCollidableWith(localVeh, targetVeh, false)
        lastLocalVeh = localVeh
        lastTargetVeh = targetVeh
    end

    local now = getTickCount()
    if isElementStreamedIn(targetVeh) and (now - lastSampleTick >= TODDLER_FOLLOW_SAMPLE_INTERVAL_MS) then
        local x, y, z = getElementPosition(targetVeh)
        local rx, ry, rz = getElementRotation(targetVeh)
        local vx, vy, vz = getElementVelocity(targetVeh)
        local avx, avy, avz = getElementAngularVelocity(targetVeh)
        table.insert(pathBuffer, {
            tick = now,
            x = x, y = y, z = z,
            rx = rx, ry = ry, rz = rz,
            vx = vx, vy = vy, vz = vz,
            avx = avx, avy = avy, avz = avz
        })
        lastSampleTick = now
    end

    if #pathBuffer == 0 then
        holdVehicleInPlace(localVeh)
        return
    end

    local playbackTick = now - TODDLER_FOLLOW_DELAY_MS
    if pathBuffer[1].tick > playbackTick then
        holdVehicleInPlace(localVeh)
        return
    end

    while #pathBuffer > 2 and pathBuffer[2].tick <= playbackTick do
        table.remove(pathBuffer, 1)
    end

    local s1 = pathBuffer[1]
    local s2 = pathBuffer[2]
    local x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz

    if s2 and playbackTick < s2.tick and s2.tick > s1.tick then
        local t = (playbackTick - s1.tick) / (s2.tick - s1.tick)
        if t < 0 then t = 0 elseif t > 1 then t = 1 end
        x = lerp(s1.x, s2.x, t)
        y = lerp(s1.y, s2.y, t)
        z = lerp(s1.z, s2.z, t)
        rx = lerpAngle(s1.rx, s2.rx, t)
        ry = lerpAngle(s1.ry, s2.ry, t)
        rz = lerpAngle(s1.rz, s2.rz, t)
        vx = lerp(s1.vx, s2.vx, t)
        vy = lerp(s1.vy, s2.vy, t)
        vz = lerp(s1.vz, s2.vz, t)
        avx = lerp(s1.avx, s2.avx, t)
        avy = lerp(s1.avy, s2.avy, t)
        avz = lerp(s1.avz, s2.avz, t)
    else
        local last = pathBuffer[#pathBuffer]
        x, y, z = last.x, last.y, last.z
        rx, ry, rz = last.rx, last.ry, last.rz
        vx, vy, vz = last.vx, last.vy, last.vz
        avx, avy, avz = last.avx, last.avy, last.avz
    end

    local tx, ty, tz = getElementPosition(targetVeh)
    local dist = getDistanceBetweenPoints3D(x, y, z, tx, ty, tz)
    if dist < TODDLER_FOLLOW_MIN_DISTANCE_M then
        holdVehicleInPlace(localVeh)
        return
    end

    setElementPosition(localVeh, x, y, z, false)
    setElementRotation(localVeh, rx, ry, rz)
    setElementVelocity(localVeh, vx, vy, vz)
    setElementAngularVelocity(localVeh, avx, avy, avz)
end

local function startLocalFollow(targetPlayer)
    activeTarget = targetPlayer
    pathBuffer = {}
    lastSampleTick = 0
    lastLocalVeh = nil
    lastTargetVeh = nil

    toggleAllControls(false, true, false)

    if not isPreRenderBound then
        addEventHandler("onClientPreRender", root, onToddlerPreRender)
        isPreRenderBound = true
    end
end

local function stopLocalFollow()
    if isPreRenderBound then
        removeEventHandler("onClientPreRender", root, onToddlerPreRender)
        isPreRenderBound = false
    end

    activeTarget = nil
    pathBuffer = {}
    lastSampleTick = 0
    lastLocalVeh = nil
    lastTargetVeh = nil

    toggleAllControls(true, true, true)
end

local function applyPlayerToddlerState(toddlerPlayer, newTarget)
    if not isElement(toddlerPlayer) then
        return
    end

    local prevTarget = previousTargets[toddlerPlayer]
    if prevTarget and prevTarget ~= newTarget then
        previousTargets[toddlerPlayer] = nil
        setPairCollision(toddlerPlayer, prevTarget, true)
    end

    if isElement(newTarget) and getElementType(newTarget) == "player" and newTarget ~= toddlerPlayer then
        previousTargets[toddlerPlayer] = newTarget
        setPairCollision(toddlerPlayer, newTarget, false)
        if toddlerPlayer == localPlayer then
            startLocalFollow(newTarget)
        end
    else
        previousTargets[toddlerPlayer] = nil
        if toddlerPlayer == localPlayer and (activeTarget ~= nil or isPreRenderBound) then
            stopLocalFollow()
        end
    end
end

addEventHandler("onClientElementDataChange", root, function(dataName)
    if dataName ~= getPlayerToddlerTargetDataKey() then
        return
    end
    if getElementType(source) ~= "player" then
        return
    end

    local newTarget = getPlayerToddlerTarget(source)
    applyPlayerToddlerState(source, newTarget)
end)

addEventHandler("onClientVehicleEnter", root, function(thePlayer)
    if not isElement(thePlayer) or getElementType(thePlayer) ~= "player" then
        return
    end

    local ownTarget = getPlayerToddlerTarget(thePlayer)
    if ownTarget then
        setPairCollision(thePlayer, ownTarget, false)
    end

    for _, player in ipairs(getElementsByType("player")) do
        if player ~= thePlayer and getPlayerToddlerTarget(player) == thePlayer then
            setPairCollision(player, thePlayer, false)
        end
    end
end)

addEventHandler("onClientPlayerQuit", root, function()
    local quittingPlayer = source
    local prevTarget = previousTargets[quittingPlayer]
    if prevTarget then
        previousTargets[quittingPlayer] = nil
        setPairCollision(quittingPlayer, prevTarget, true)
    end

    for toddler, target in pairs(previousTargets) do
        if target == quittingPlayer then
            previousTargets[toddler] = nil
        end
    end

    if quittingPlayer == activeTarget then
        stopLocalFollow()
    end
end)

addEventHandler("onClientResourceStart", resourceRoot, function()
    for _, player in ipairs(getElementsByType("player")) do
        local target = getPlayerToddlerTarget(player)
        if target then
            applyPlayerToddlerState(player, target)
        end
    end
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    if activeTarget ~= nil or isPreRenderBound then
        stopLocalFollow()
    end

    local pairsToRestore = {}
    for toddler, target in pairs(previousTargets) do
        table.insert(pairsToRestore, { toddler = toddler, target = target })
    end
    previousTargets = {}

    for _, pair in ipairs(pairsToRestore) do
        if isElement(pair.toddler) and isElement(pair.target) then
            local vehA = getPedOccupiedVehicle(pair.toddler)
            local vehB = getPedOccupiedVehicle(pair.target)
            if isElement(vehA) and isElement(vehB) then
                if not (type(isPlayerGhost) == "function" and (isPlayerGhost(pair.toddler) or isPlayerGhost(pair.target))) then
                    setElementCollidableWith(vehA, vehB, true)
                end
            end
        end
    end
end)
