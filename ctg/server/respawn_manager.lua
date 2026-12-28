local storedVelocity = {}
local storedAngularVelocity = {}
local isRewinding = {}
local lastRespawnLocation = {}

local function findNearbyFallbackLocation(refX, refY, refZ, avoidX, avoidY, avoidZ, tolerance, startRadius, step, maxRadius)
    if type(getAllLocations) ~= "function" or type(getLocations) ~= "function" or type(getRotatedLocationsOrOther) ~= "function" then
        return nil
    end

    local allLocations = getAllLocations()
    if not allLocations or #allLocations == 0 then
        return nil
    end

    for radius = startRadius, maxRadius, step do
        local locations = getLocations(refX, refY, refZ, radius)
        if locations and #locations > 0 then
            local candidates = getRotatedLocationsOrOther(locations, #locations, true)
            if candidates and #candidates > 0 then
                for _, candidate in ipairs(candidates) do
                    if getDistanceBetweenPoints3D(candidate.x, candidate.y, candidate.z, avoidX, avoidY, avoidZ) > tolerance then
                        return elementWisePos(candidate)
                    end
                end
                return elementWisePos(candidates[1])
            end
        end
    end

    return nil
end

addEvent("onRespawnOnDamageTeleport", true)
addEventHandler("onRespawnOnDamageTeleport", resourceRoot, function(x, y, z, rx, ry, rz, vx, vy, vz, avx, avy, avz, gx, gy, gz)
    isRewinding[client] = true
    setElementData(client, "isRewinding", true)
    
    local px, py, pz = getElementPosition(client)

    -- Drop gold if carrier
    local currentCarrier = getGoldCarrier()
    if client == currentCarrier then
        outputServerLog("[CTG-REWIND] Player " .. getPlayerName(client) .. " is carrier, dropping gold.")
        -- Use provided ground position if available, otherwise fallback to current position
        local sx, sy, sz = gx or px, gy or py, gz or pz
        clearGoldCarrier()
        spawnGoldAtTransform(sx, sy, sz)
        refreshAllBlips()
        
        -- Prevent immediate re-pickup
        setElementData(client, "blockGoldPickup", true)
        setTimer(function(p)
            if isElement(p) then
                setElementData(p, "blockGoldPickup", false)
            end
        end, 1500, 1, client)
    end

    local consts = (type(getConst) == "function" and getConst()) or {}
    local sameLocTolerance = consts.respawnSameLocationTolerance or 2.0
    local maxDistFromGround = consts.respawnMaxDistanceFromGround or 100
    local searchStartRadius = consts.respawnFallbackSearchStartRadius or 20
    local searchStep = consts.respawnFallbackSearchStep or 10
    local searchMaxRadius = consts.respawnFallbackSearchMaxRadius or 500

    local prev = lastRespawnLocation[client]
    local distFromPrev = prev ~= nil and getDistanceBetweenPoints3D(x, y, z, prev.x, prev.y, prev.z) or nil
    local distFromGround = (gx ~= nil and gy ~= nil and gz ~= nil) and getDistanceBetweenPoints3D(px, py, pz, gx, gy, gz) or nil
    local isRepeatedLocation = distFromPrev ~= nil and distFromPrev <= sameLocTolerance
    local isTooFarFromGround = distFromGround ~= nil and distFromGround > maxDistFromGround
    local usedFallback = false

    if isRepeatedLocation or isTooFarFromGround then
        local fx, fy, fz, frx, fry, frz = findNearbyFallbackLocation(
            px, py, pz,
            x, y, z,
            sameLocTolerance,
            searchStartRadius,
            searchStep,
            searchMaxRadius
        )
        if fx then
            x, y, z, rx, ry, rz = fx, fy, fz, frx, fry, frz
            usedFallback = true
            local reasons = {}
            if isRepeatedLocation then
                table.insert(reasons, "repeated location")
            end
            if isTooFarFromGround then
                table.insert(reasons, ">" .. tostring(maxDistFromGround) .. "m from last grounded pos")
            end
            outputServerLog("[CTG-REWIND] Player " .. getPlayerName(client) .. " fallback respawn (" .. table.concat(reasons, ", ") .. ").")
        end
    end

    outputServerLog(string.format(
        "[CTG-REWIND] %s target=(%.1f,%.1f,%.1f) prevDist=%s groundDist=%s fallback=%s",
        getPlayerName(client),
        x, y, z,
        distFromPrev and string.format("%.1f", distFromPrev) or "nil",
        distFromGround and string.format("%.1f", distFromGround) or "nil",
        tostring(usedFallback)
    ))

    local vehicle = getPedOccupiedVehicle(client)
    if not vehicle or not isElement(vehicle) then
        -- Create new vehicle if current one is gone
        local model = getCurrentVehicle and getCurrentVehicle() or 415
        vehicle = createVehicle(model, x, y, z + 1, rx, ry, rz)
    end

    -- Resurrect player if they were dead
    if isPedDead(client) then
        spawnPlayer(client, x, y, z + 1, rz, getElementModel(client), getElementInterior(client), getElementDimension(client))
    end
    
    if vehicle and isElement(vehicle) then
        warpPedIntoVehicle(client, vehicle)
        setElementPosition(vehicle, x, y, z + 1)
        setElementRotation(vehicle, rx, ry, rz)
        setElementVelocity(vehicle, 0, 0, 0)
        setElementAngularVelocity(vehicle, 0, 0, 0)
        setElementFrozen(vehicle, true)
        fixVehicle(vehicle)
        setVehicleDamageProof(vehicle, true)
    end
    
    if usedFallback then
        storedVelocity[client] = {0, 0, 0}
        storedAngularVelocity[client] = {0, 0, 0}
    else
        storedVelocity[client] = {vx, vy, vz}
        storedAngularVelocity[client] = {avx, avy, avz}
    end

    lastRespawnLocation[client] = { x = x, y = y, z = z }
    
    toggleAllControls(client, false, true, false)
    
    -- Optional: Ghost mode to prevent getting stuck
    if type(makePlayerGhost) == "function" then
        makePlayerGhost(client, 2, true, false)
    end
end)

addEvent("onRespawnOnDamageRelease", true)
addEventHandler("onRespawnOnDamageRelease", resourceRoot, function()
    local vehicle = getPedOccupiedVehicle(client)
    if vehicle then
        setElementFrozen(vehicle, false)
        if not isPlayerInvulnerable(client) then
            setVehicleDamageProof(vehicle, false)
        end
        
        local vel = storedVelocity[client]
        if vel then
            setElementVelocity(vehicle, vel[1], vel[2], vel[3])
            storedVelocity[client] = nil
        end

        local avel = storedAngularVelocity[client]
        if avel then
            setElementAngularVelocity(vehicle, avel[1], avel[2], avel[3])
            storedAngularVelocity[client] = nil
        end
    end
    
    toggleAllControls(client, true, true, true)
    isRewinding[client] = false
    setElementData(client, "isRewinding", false)
end)

addEventHandler("onPlayerJoin", root, function()
    setElementData(source, "isRewinding", false)
    isRewinding[source] = false
    lastRespawnLocation[source] = nil
end)

addEventHandler("onPlayerQuit", root, function()
    isRewinding[source] = nil
    lastRespawnLocation[source] = nil
    storedVelocity[source] = nil
    storedAngularVelocity[source] = nil
end)

addEventHandler("onGamemodeMapStart", root, function()
    lastRespawnLocation = {}
end)

addEventHandler("onResourceStop", resourceRoot, function()
    lastRespawnLocation = {}
    storedVelocity = {}
    storedAngularVelocity = {}
    isRewinding = {}
end)
