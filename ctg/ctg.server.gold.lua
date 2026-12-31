local goldSpawns
local goldSpawnMarker = nil
local goldCarrierMarker = nil
local activeGoldObject = nil
local fallingDummyObject = nil
local landingTimer = nil

local goldSpawnBlip = nil
local goldCarrierBlip = nil
local lastGoldSpawn = nil
local nextGoldEdl = nil

local spawnTimer = nil
local countDownTimer = nil
local coundownTextKey = 3242554


function setGoldSpawns(spawns)
    goldSpawns = spawns
end

function getLastGoldSpawn()
    return lastGoldSpawn
end

function respawnGoldAtLastSpawn()
    if not lastGoldSpawn then return false end
    clearGoldCarrier()
    spawnGoldAtTransform(lastGoldSpawn.x, lastGoldSpawn.y, lastGoldSpawn.z)
    return true
end

function respawnGoldRandomNearby()
    local x, y, z
    if activeGoldObject and isElement(activeGoldObject) then
        x, y, z = getElementPosition(activeGoldObject)
    elseif lastGoldSpawn then
        x, y, z = lastGoldSpawn.x, lastGoldSpawn.y, lastGoldSpawn.z
    else
        return false
    end

    local locations = getLocations(x, y, z, 100)
    if not locations or #locations == 0 then
        return false
    end

    local randomLoc = locations[math.random(#locations)]
    -- The quadtree stores objects with x, y, z
    if randomLoc and randomLoc.x and randomLoc.y and randomLoc.z then
        spawnGoldAtTransform(randomLoc.x, randomLoc.y, randomLoc.z)
        return true
    end
    return false
end

function respawnGoldCloseToCurrent()
    local x, y, z
    if activeGoldObject and isElement(activeGoldObject) then
        x, y, z = getElementPosition(activeGoldObject)
    elseif lastGoldSpawn then
        x, y, z = lastGoldSpawn.x, lastGoldSpawn.y, lastGoldSpawn.z
    else
        return false
    end

    local closestSpawn = nil
    local minDistance = 999999
    for _, spawn in ipairs(goldSpawns or {}) do
        local sx, sy, sz = coordsFromEdl(spawn)
        local dist = getDistanceBetweenPoints3D(x, y, z, sx, sy, sz)
        if dist < minDistance then
            minDistance = dist
            closestSpawn = {x=sx, y=sy, z=sz}
        end
    end

    if closestSpawn then
        clearGoldCarrier()
        spawnGoldAtTransform(closestSpawn.x, closestSpawn.y, closestSpawn.z)
        return true
    end
    return false
end

function clearLastGoldSpawn()
    lastGoldSpawn = nil
end

function prepareNextGold()
    if isDynamicSpawnsEnabled and isDynamicSpawnsEnabled() then
        nextGoldEdl = nil
        return
    end
    nextGoldEdl = chooseRandomCloseToByLimits(goldSpawns, meanPositionOfPlayers(), getConst().goldSpawnDistance, getConst().goldSpawnSafeDistance, getConst().goldSpawnMinDistance)
end

function cancelScheduledGold()
    if isTimer(spawnTimer) then
        killTimer(spawnTimer)
    end
    spawnTimer = nil
end

function scheduleNextGold(countdown)
    cancelScheduledGold()
    spawnTimer = setTimer(spawnNewGold, countdown * 1000, 1)
    countDownTextForAll(countdown, coundownTextKey, "Gold will spawn in", nil, nil, 0.5, 0.4, 88, 255, 120, 255, 3)
end

function spawnNewGold()
    if isDynamicSpawnsEnabled and isDynamicSpawnsEnabled() then
        nextGoldEdl = nil
        local pick = selectDynamicGoldSpawn and selectDynamicGoldSpawn()
        if pick then
            lastGoldSpawn = {
                edl = pick.edl,
                x = pick.x,
                y = pick.y,
                z = pick.z,
                desc = pick.desc,
            }
            spawnGoldAtTransform(pick.x, pick.y, pick.z)
            return pick.x, pick.y, pick.z
        end
    end

    local spawnEdl = nextGoldEdl
    if not spawnEdl then
        spawnEdl = chooseRandomCloseToByLimits(goldSpawns, meanPositionOfPlayers(), getConst().goldSpawnDistance, getConst().goldSpawnSafeDistance, getConst().goldSpawnMinDistance)
    end
    nextGoldEdl = nil
    
    local posX, posY, posZ = coordsFromEdl(spawnEdl)
    lastGoldSpawn = {
        edl = spawnEdl,
        x = posX,
        y = posY,
        z = posZ,
        desc = getElementData(spawnEdl, "desc")
    }
    spawnGoldAtTransform(posX, posY, posZ)
    return posX, posY, posZ
end

function spawnGoldAtTransform(posX, posY, posZ, hideVisual)
    clearGoldCarrier()
    removeOldGold()
    if (goldSpawnMarker == nil) then
        goldSpawnMarker = createGold(posX, posY, posZ, hideVisual)
    end
    if not lastGoldSpawn then
        lastGoldSpawn = {}
    end
    lastGoldSpawn.x = posX
    lastGoldSpawn.y = posY
    lastGoldSpawn.z = posZ
    refreshAllBlips()
    -- goldSpawnBlip = createBlip(posX, posY, posZ, 52)
end

function createGold(posX, posY, posZ, hideVisual)
    local marker = createMarker(posX, posY, posZ + 6, "arrow", 2.0, 255, 0, 0)
    local hitMarker = createMarker(posX, posY, posZ - 2, "checkpoint", 2.0, 0, 0, 0, 0, marker)
    --setElementVisibleTo(blip, getRootElement(), false)
    
    -- Create the persistent gold object
    if not activeGoldObject or not isElement(activeGoldObject) then
        activeGoldObject = createObject(1212, posX, posY, posZ + 1.5)
        setElementData(activeGoldObject, "isGold", true)
        setElementCollisionsEnabled(activeGoldObject, false)
    else
        detachElements(activeGoldObject)
        setElementPosition(activeGoldObject, posX, posY, posZ + 1.5)
    end

    if hideVisual then
        setElementAlpha(activeGoldObject, 0)
        setElementPosition(activeGoldObject, posX, posY, posZ - 100)
    else
        setElementAlpha(activeGoldObject, 255)
        setElementPosition(activeGoldObject, posX, posY, posZ + 1.5)
    end

    triggerClientEvent("onClientSetGoldElement", root, activeGoldObject)
    setObjectScale(activeGoldObject, 8.0)

    setElementParent(marker, hitMarker)
    return hitMarker
end

function cleanUpFallingGold()
    if fallingDummyObject and isElement(fallingDummyObject) then
        destroyElement(fallingDummyObject)
    end
    fallingDummyObject = nil
    if isTimer(landingTimer) then
        killTimer(landingTimer)
    end
    landingTimer = nil
end

function removeOldGold()
	destroySpawnBlip()
    destroySpawnMarker()
    destroyCarrierMarker()
    refreshAllBlips()
end

function destroySpawnMarker()
    if (goldSpawnMarker) then
        destroyElement(goldSpawnMarker)
    end
    goldSpawnMarker = nil
    -- Detach gold object if it was attached to the marker
    if activeGoldObject and isElement(activeGoldObject) then
        detachElements(activeGoldObject)
    end
end

function destroySpawnBlip()
    refreshAllBlips()
end

function destroyCarrierMarker()
    if (goldCarrierMarker) then
        destroyElement(goldCarrierMarker)
    end
    goldCarrierMarker = nil
end

function getVehicleZOffset(vehicle)
    if not vehicle then return 4 end
    local radius, x1, y1, z1, x2, y2, z2 = getVehicleSizeData(vehicle)
    return z2 + 0.5
end
function createCarrierMarker(player)
    local vehicle = getPedOccupiedVehicle(player)
    if not vehicle then return nil end

    local zOffset = getVehicleZOffset(vehicle)
    local marker = createMarker(0, 0, 0, "arrow", 2.0, 255, 0, 0)
    setElementData(marker, "isGoldCarrierMarker", true)

    attachElements(marker, vehicle, 0, 0, zOffset + 4.0)

    -- Also attach the gold bar if it exists
    if activeGoldObject and isElement(activeGoldObject) then
        detachElements(activeGoldObject)
        attachElements(activeGoldObject, vehicle, 0, 0, zOffset)
        setElementAlpha(activeGoldObject, 255)
    end

    return marker
end

function markerHit(markerHit, matchingDimension)
    if markerHit == goldSpawnMarker then
        if getElementData(source, "blockGoldPickup") then
            --outputServerLog("[CTG-REWIND] Player " .. getPlayerName(source) .. " is blocked from picking up gold.")
            return
        end
        -- Don't destroy activeGoldObject, just detach it from whatever it might be
        cleanUpFallingGold()
        destroySpawnMarker()
        destroySpawnBlip()
		goldPickedUp(source)
        refreshAllBlips()
        return
    end
end
addEventHandler("onPlayerMarkerHit", getRootElement(), markerHit)

function onGoldCarrierChanged(newGoldCarrier, oldGoldCarrier)
    destroyCarrierMarker()
    handlePowersForGoldCarrierChanged(newGoldCarrier, oldGoldCarrier)
    if (not newGoldCarrier) then
        -- If no new carrier, make sure gold is detached and hidden
        if activeGoldObject and isElement(activeGoldObject) then
            detachElements(activeGoldObject)
            setElementAlpha(activeGoldObject, 0)
            setElementPosition(activeGoldObject, 0, 0, -100)
        end
        return
    end

    goldCarrierMarker = createCarrierMarker(newGoldCarrier)
    refreshAllBlips()
end
addEventHandler("goldCarrierChanged", root, onGoldCarrierChanged)

addEvent("onClientRequestGoldElement", true)
addEventHandler("onClientRequestGoldElement", root, function()
    if activeGoldObject and isElement(activeGoldObject) then
        triggerClientEvent(client, "onClientSetGoldElement", root, activeGoldObject)
    end
end)

addEvent("onPlayerDropGold", true)
addEventHandler("onPlayerDropGold", root, function(startX, startY, startZ, groundZ)
    local player = client
    if player ~= getGoldCarrier() then return end

    -- 1. Remove from carrier
    clearGoldCarrier()

    -- 2. Spawn physical gold at ground, but hidden
    spawnGoldAtTransform(startX, startY, groundZ, true)

    -- 3. Create dummy falling object
    fallingDummyObject = createObject(1212, startX, startY, startZ)
    setElementCollisionsEnabled(fallingDummyObject, false)
    setObjectScale(fallingDummyObject, 8.0)
    
    -- 4. Animate fall
    moveObject(fallingDummyObject, 1000, startX, startY, groundZ + 1.5)

    -- 5. Set landing timer
    landingTimer = setTimer(function()
        if isElement(fallingDummyObject) then
            destroyElement(fallingDummyObject)
        end
        fallingDummyObject = nil
        if activeGoldObject and isElement(activeGoldObject) then
            setElementAlpha(activeGoldObject, 255)
            setElementPosition(activeGoldObject, startX, startY, groundZ + 1.5)
        end
        landingTimer = nil
    end, 1000, 1)
end)

-- onResourceStart clear timers
addEventHandler("onResourceStart", getResourceRootElement(getThisResource()), function()
    if isTimer(spawnTimer) then
        killTimer(spawnTimer)
    end
    spawnTimer = nil
    if isTimer(countDownTimer) then
        killTimer(countDownTimer)
    end
    countDownTimer = nil
end)
