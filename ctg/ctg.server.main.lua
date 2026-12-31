local spawnPoints
local currentSpawn = 1
local participants = {}
local blowingPlayer = nil

--addEvent("goldDelivered")
--addEvent("goldCarrierChanged")

scoreboardRes = getResourceFromName("scoreboard")

function goldPickedUp(player)
    --outputServerLog("Gold picked up by "..inspect(player))
    changeGoldCarrier(player)
    if getGoldCarrier() then
        showPresentGoldCarrier(getGoldCarrier())
    else
        outputServerLog("No gold carrier found")
    end
    
    spawnNewHideout()
end

function getSpawnPoints()
    return spawnPoints
end

-- Stop player from exiting vehicle
function exitVehicle(thePlayer, seat, jacked)
    cancelEvent()
end
addEventHandler("onVehicleStartExit", getRootElement(), exitVehicle)

function filterOutLocationsWithFewestNeighbors(locations)
    local minNeighbors = 0
    for i, location in ipairs(locations) do
        if (location.neighbors or 0) < minNeighbors or minNeighbors == 0 then
            minNeighbors = location.neighbors or 0
        end
    end

    local filteredLocations = {}
    for i, location in ipairs(locations) do
        if (location.neighbors or 0) == minNeighbors then
            table.insert(filteredLocations, location)
        end
    end

    return filteredLocations
end

function spawn(thePlayer, random)
    local all = getAllLocations()
    if #all > 0 then
        local withFewestNeighbors = all --filterOutLocationsWithFewestNeighbors(all)
        local randomLocation = withFewestNeighbors[math.random(#withFewestNeighbors)]
        --outputServerLog("Spawning at random location "..inspect(randomLocation).." with "..inspect(randomLocation.neighbors).." neighbors")
        spawnAt(thePlayer, randomLocation.x, randomLocation.y, randomLocation.z, randomLocation.rx, randomLocation.ry, randomLocation.rz)
        return
    else
        local spawnPoint = spawnPoints[math.random(#spawnPoints)]
        if (random == true) then
            spawnPoint = spawnPoints[currentSpawn]
            currentSpawn = currentSpawn % #spawnPoints + 1
        end  
        spawnAtSpawnpointEdl(thePlayer, spawnPoint)
    end
end

function spawnAtSpawnpointEdl(thePlayer, spawnPointEdl)
    local posX, posY, posZ = coordsFromEdl(spawnPointEdl)
    local rotX, rotY, rotZ = rotFromEdl(spawnPointEdl)
    --outputServerLog("Spawning at spawn point edl "..inspect(spawnPointEdl).." with "..inspect(posX)..", "..inspect(posY)..", "..inspect(posZ)..", "..inspect(rotX)..", "..inspect(rotY)..", "..inspect(rotZ))
    spawnAtSpawnpoint(thePlayer, posX, posY, posZ, rotX, rotY, rotZ)
end

function spawnAtSpawnpoint(thePlayer, posX, posY, posZ, rotX, rotY, rotZ)
    local allLocations = getAllLocations()
    if #allLocations == 0 then
        spawnAt(thePlayer, posX, posY, posZ, rotX, rotY, rotZ)
        return
    end

    local radius = 20
    local locations = {}
    while #locations == 0 do
        --outputServerLog("Getting locations with radius from spawnAtSpawnpoint"..inspect(posX)..", "..inspect(posY)..", "..inspect(posZ)..", "..radius)
        locations = getLocations(posX, posY, posZ, radius)
        radius = radius + 10
    end

    local rx, ry, rz, rrx, rry, rrz = getRandomRotatedLocationOrOther(locations, 1)

    if rx == 0 then
        rx, ry, rz = posX, posY, posZ
        rrx, rry, rrz = rotX, rotY, rotZ
    end
    spawnAt(thePlayer, rx, ry, rz, rrx, rry, rrz)
end

function spawnAt(player, posX, posY, posZ, rotX, rotY, rotZ, model)
    --outputServerLog("Spawning at "..inspect(posX)..", "..inspect(posY)..", "..inspect(posZ)..", "..inspect(rotX)..", "..inspect(rotY)..", "..inspect(rotZ))
    local vehicle = createVehicle(model or getCurrentVehicle(), posX, posY, posZ + 2, rotX, rotY, rotZ, "Hunter")
    spawnPlayer(player, 0, 0, 0, 0, 285)
    setTimer(function()
        warpPedIntoVehicle(player, vehicle)
        fadeCamera(player, true)
        setCameraTarget(player, player)
        makePlayerGhost(player, 2, true, false)
    end, 50, 1)
end

function respawnAllPlayers()
    local players = getElementsByType("player")
    for k, v in ipairs(players) do
        spawn(v, true)
    end
end

function repairAllCars()
    local players = getAlivePlayers()
    for k, v in ipairs(players) do
        local veh = getPedOccupiedVehicle(v)
        if (veh and veh ~= false ) then
            fixVehicle(veh)
        end
    end
end

function arrayExists(tab, val)
    for index, value in ipairs(tab) do
        if value == val then
            return true
        end
    end

    return false
end

function getIndex(tab, val)
    local index = nil
    for i, v in ipairs (tab) do 
        if (v == val) then
          index = i 
        end
    end
    return index
end

function shuffle(tbl)
    for i = #tbl, 1, -1 do
        local rand = math.random(i)
        tbl[i], tbl[rand] = tbl[rand], tbl[i]
    end
end

function removeFromTable(tab, val)
    local idx = getIndex(tab, val)
    if idx then 
        table.remove(tab, idx)
        return true
    end
    return false
end

function contains(tab, val)
    local idx = getIndex(tab, val)
    if idx then 
        return true
    end
    return false
end

function destroyElementsByType(elementType)
    local elements = getElementsByType(elementType)
    for i, v in ipairs(elements) do
        destroyElement(v)
    end
end

function parseMapArea(mapRoot)
    local mapAreaElements = getElementsByType("maparea", mapRoot)
    if mapAreaElements == nil or #mapAreaElements == 0 then
        outputServerLog("No map area elements found")
        mapArea = { xMin = -3500, xMax = 3500, yMin = -3500, yMax = 3500 }
        return
    end
    local mapAreaEdl = mapAreaElements[1]
    local xMin = tonumber(getElementData(mapAreaEdl, "xMin"))
    local xMax = tonumber(getElementData(mapAreaEdl, "xMax"))
    local yMin = tonumber(getElementData(mapAreaEdl, "yMin"))
    local yMax = tonumber(getElementData(mapAreaEdl, "yMax"))
    setMapArea({ xMin = xMin, xMax = xMax, yMin = yMin, yMax = yMax })
end

function testGather()
    local spawn = spawnPoints[1]
    local x, y, z = coordsFromEdl(spawn)
    outputServerLog("Spawn location "..inspect(spawn).." "..inspect(x).." "..inspect(y).." "..inspect(z))
    gatherPlayersAt(x, y, z, 10, 2)
end

function respawnAfterMapFinished()
    if syncDynamicSpawnsFromRepo then
        syncDynamicSpawnsFromRepo()
    end
    outputServerLog("Respawning all players after map finished")
    respawnAllPlayers()
end

function startGameMap(startedMap)
    local mapRoot = getResourceRootElement(startedMap)
    outputServerLog("Starging map "..inspect(getElementID(mapRoot)))
    spawnPoints = getElementsByType("playerSpawnPoint", mapRoot)
    goldSpawnPoints = getElementsByType("goldSpawnPoint", mapRoot)
    hideouts = getElementsByType("hideout", mapRoot)
    parseMapArea(mapRoot)
    currentSpawn = math.random(#spawnPoints)
    mapChanged(respawnAfterMapFinished)
    setGoldSpawns(goldSpawnPoints)
    setHideouts(hideouts)
    if initDynamicSpawns then
        initDynamicSpawns(mapRoot, goldSpawnPoints, hideouts)
    end
    resetGame()
end
addEventHandler("onGamemodeMapStart", getRootElement(), startGameMap)

local hasPlotted = false
addEvent("plotPointsFromClient", true)
addEventHandler("plotPointsFromClient", resourceRoot, function()
    if hasPlotted then
        refreshAllBlips()
        hasPlotted = false
        return
    end

    for k, goldSpawn in ipairs(goldSpawnPoints) do
        local posX, posY, posZ = coordsFromEdl(goldSpawn)
        createBlip(posX, posY, posZ, 0, 2, 0, 255, 255, 255, 0)
    end
    for k, hideout in ipairs(hideouts) do
        local posX, posY, posZ = coordsFromEdl(hideout)
        createBlip(posX, posY, posZ, 0, 2, 0, 0, 255, 255, 0)
    end
    hasPlotted = true
end)

function joinHandler()
    local saved = getSavedPlayerState and getSavedPlayerState(source)
    local inTransition = isRoundTransitionLocked and isRoundTransitionLocked()

    if saved then
        restoreSavedState(source, saved)
        if inTransition then
            local joiningPlayer = source
            setTimer(function()
                if isElement(joiningPlayer) and isRoundTransitionLocked and isRoundTransitionLocked() then
                    handlePlayerJoinDuringTransition(joiningPlayer)
                end
            end, 100, 1)
        end
    else
        outputServerLog("[CTG-MAIN] No saved state for " .. getPlayerName(source))
        if inTransition then
            handlePlayerJoinDuringTransition(source)
        else
            spawn(source, false)
        end
    end
    startGameIfEnoughPlayers()
  -- outputChatBox("Welcome to Capture the Gold!", source)
    refreshAllBlips()
    setPlayerMoney(source, 10000)
    --plotPoints()
end
addEventHandler("onPlayerJoin", getRootElement(), joinHandler)

function restoreSavedState(player, saved)
    outputServerLog("[CTG-MAIN] Restoring state for " .. getPlayerName(player) .. " - Model: " .. tostring(saved.model) .. ", TeamName: " .. tostring(saved.teamName))
    spawnAt(player, saved.pos[1], saved.pos[2], saved.pos[3], saved.rot[1], saved.rot[2], saved.rot[3], saved.model)
    
    if saved.teamName and getTeams then
        setTimer(function(p, tName)
            if not isElement(p) then return end
            local teams = getTeams()
            for _, team in ipairs(teams) do
                if team.team and getTeamName(team.team) == tName then
                    outputServerLog("[CTG-MAIN] Switching " .. getPlayerName(p) .. " to team: " .. tostring(tName))
                    switchToTeam(team, p)
                    break
                end
            end
        end, 200, 1, player, saved.teamName)
    end
    -- Postpone clearing data to give other scripts a chance to read it
    setTimer(clearSavedPlayerState, 1000, 1, player)
end

function startGameIfEnoughPlayers()
    local players = getElementsByType("player")
	if #players < 3 then
        --resetGame()
    end
end

local lastOldHideout

local isVictorySequenceActive = false

function isVictorySequenceActiveFunc()
    return isVictorySequenceActive
end

function goldDelivered(player)
    if isVictorySequenceActive then return end
    isVictorySequenceActive = true

    outputServerLog("[CTG-TRACE] Gold delivered by " .. getPlayerName(player))
    local h = getPlayerHideout(player)
    if h and h.pos then
        lastOldHideout = { edl = h.edl, x = h.pos.x, y = h.pos.y, z = h.pos.z }
        if setLastDynamicCapturePos then
            setLastDynamicCapturePos(h.pos.x, h.pos.y, h.pos.z)
        end
    else
        lastOldHideout = h and h.edl or nil
    end
    -- removeOldHideout() -- Delay this
    givePointsToPlayer(getGoldCarrier(), 500)
    giveTeamScore(player, 500)
    showTextGoldDelivered(getGoldCarrier())
    
    -- clearGoldCarrier() -- Delay this
    
    -- Start cinematic victory sequence instead of immediate finish
    if startVictorySequence then
        startVictorySequence(player)
    else
        activeRoundFinished(lastOldHideout)
    end
end

addEvent("onVictorySequenceFinished")
addEventHandler("onVictorySequenceFinished", root, function()
    if lastOldHideout then
        outputServerLog("OLA: round finised")
        activeRoundFinished(lastOldHideout)
        lastOldHideout = nil
        lastNewGoldEdl = nil
    end
end)

function forceNextRound()
    if cancelVictorySequenceTimers then
        cancelVictorySequenceTimers()
    end
    if cancelRoundTransition then
        cancelRoundTransition()
    end
    removeOldHideout()
    isVictorySequenceActive = false
    resetRoundVars()
    scheduleNextGold(1)
end
addEvent("forceNextRoundFromClient", true)
addEventHandler("forceNextRoundFromClient", resourceRoot, forceNextRound)

function activeRoundFinished(oldHideout)
    removeOldHideout()
    isVictorySequenceActive = false
    resetRoundVars()

    if startPostDeliveryTransition then
        startPostDeliveryTransition(oldHideout)
    else
        nextVehicle()
        local x, y, z
        if type(oldHideout) == "table" and oldHideout.x and oldHideout.y then
            x, y, z = oldHideout.x, oldHideout.y, oldHideout.z or 0
        else
            x, y, z = coordsFromEdl(oldHideout)
        end
        local gatherTime = math.min(getConst().goldSpawnTime, getConst().gatherTime)
        gatherPlayersAt(x, y, z, 70, gatherTime)
        scheduleNextGold(getConst().goldSpawnTime)
    end
end

function resetRoundVars()
    clearGoldCarrier()
    resetPowerStatesForAllPlayers()
    if resetTemporaryPowerState then
        resetTemporaryPowerState()
    end
end

function resetGame()
    if cancelVictorySequenceTimers then
        cancelVictorySequenceTimers()
    end
    if cancelRoundTransition then
        cancelRoundTransition()
    end
    isVictorySequenceActive = false
    removeOldHideout()
    removeOldGold()
    resetScore()
    resetTeamScore()
    repairAllCars()
    respawnAllPlayers()
	repairAllCars()
    resetRoundVars()
	scheduleNextGold(2)
end

function playerDied(player)
    --outputChatBox("playerDied")
    local posX, posY, posZ = getElementPosition(player)
    if player == getGoldCarrier() then
        clearGoldCarrier()
      -- outputChatBox("had position"..inspect(posX))
        spawnGoldAtTransform(posX, posY, posZ)
        refreshAllBlips()
    end
    -- No longer perform immediate spawn here to avoid double-spawn blip before rewind.
    -- The rewind/repair logic will handle spawning the player.
    
    -- Safety timer: if player is still dead after 4 seconds, spawn them normally
    setTimer(function(p)
        if isRoundTransitionLocked and isRoundTransitionLocked() then return end
        if isElement(p) and isPedDead(p) then
            local x, y, z = getElementPosition(p)
            local closestSpawn = positionCloseTo(spawnPoints, {x = x, y = y, z = z}, 0)
            spawnAtSpawnpointEdl(p, closestSpawn)
        end
    end, 4000, 1, player)
end

function onRepairCar(player)
    -- Fallback spawn if player is dead and rewind failed
    if isPedDead(player) then
        local posX, posY, posZ = getElementPosition(player)
        local closestSpawn = positionCloseTo(spawnPoints, {x = posX, y = posY, z = posZ}, 0)
        spawnAtSpawnpointEdl(player, closestSpawn)
    end
end
addEvent("repairCar", true)
addEventHandler("repairCar", getRootElement(), onRepairCar)

function playerWastedMain(ammo, attacker, weapon, bodypart)
    --outputChatBox("playerWastedMain")
    cleanStuffInWorld()
    playerDied(source)
end
addEventHandler("onPlayerWasted", getRootElement(), playerWastedMain)

-- listen for event from client called "reportTransform"
addEvent("reportTransform", true)
addEventHandler("reportTransform", resourceRoot, function(transform, param1, param2, param3, param4)
    --outputChatBox("reportTransform in main "..inspect(transform)..' '..inspect(param1)..' '..inspect(param2)..' '..inspect(param3))
    if param1 and param1 == "replaceGold" then
        spawnGoldAtTransform(transform.x, transform.y, transform.z)
        refreshAllBlips()
    elseif param1 and param1 == "teleportTo" then
        --outputChatBox(inspect(param2))
        teleportTo(param2, transform)
    elseif param1 and param1 == "teleportOr" then
        if not param2 or not param3 or not param4 then
            outputServerLog("Missing params in teleportOr: ["..inspect(param2)..", "..inspect(param3)..", "..inspect(param4).."]")
            return
        end
        --outputServerLog("Teleporting to or: ["..inspect(transform)..", "..inspect(param2)..", "..inspect(param3)..", "..inspect(param4).."]")
        teleportToOr(param2, transform, param3, param4)
    else
        outputConsole("Unknown param1 in reportTransform: ["..tostring(param1).."]")
    end
end)

function startSpectating(player)
    triggerClientEvent("startSpectating", player)
end

function coordsFromEdl(element)
    if element then 
        local posX = getElementData(element, "posX")
        local posY = getElementData(element, "posY")
        local posZ = getElementData(element, "posZ")
        return posX or 0, posY or 0, posZ or 0
    end
    return 0, 0, 0
end

function rotFromEdl(element)
    local posX = getElementData(element, "rotX")
    local posY = getElementData(element, "rotY")
    local posZ = getElementData(element, "rotZ")
    return posX or 0, posY or 0, posZ or 0
end

function quitPlayer(quitType)
    if (source == getGoldCarrier()) then
        removeOldHideout()
        local vechilce = getPedOccupiedVehicle(source)
        if (vechilce) then
            local playerX, playerY, playerZ = getElementPosition(vechilce)
            spawnGoldAtTransform(playerX, playerY, playerZ)
            destroyElement(vechilce)
        end
        goldCarrier = nil
    end
    refreshAllBlips()
end
addEventHandler("onPlayerQuit", getRootElement(), quitPlayer)

addEvent("onDisplayClientText", true)
addEventHandler("onDisplayClientText", resourceRoot, displayMessageForPlayer)

addEvent("onClearClientText", true)
addEventHandler("onClearClientText", getRootElement(), clearMessageForPlayer)

addEventHandler("onResourceStart", getResourceRootElement(getThisResource()), function()
    local players = getElementsByType("player")
    for k, v in ipairs(players) do
        setPlayerMoney(v, 10000)
    end
end)

addCommandHandler("fixit", function(thePlayer, command, newModel)
    local theVehicle = getPedOccupiedVehicle(thePlayer)
    if theVehicle then
        fixVehicle(theVehicle)
    end
end)

addCommandHandler("gather", function(thePlayer, command)
    testGather()
end)

-- Debug command: spawn player at 0,0,0 on foot to reproduce vehicle-less respawn bug
addCommandHandler("bug", function(thePlayer, command)
    --outputChatBox("Spawning at 0,0,0 without vehicle for bug reproduction", thePlayer)
    local pname = tostring(getPlayerName(thePlayer) or "unknown")
    outputServerLog("/bug invoked by "..pname)
    -- destroy any occupied vehicle first so player ends up on foot
    local veh = getPedOccupiedVehicle(thePlayer)
    if veh then
        outputServerLog("/bug destroying vehicle for "..pname)
        destroyElement(veh)
    end
    -- spawnPlayer will place the player on foot at the given coords
    spawnPlayer(thePlayer, 0, 0, 0, 0, 285)
    fadeCamera(thePlayer, true)
    setCameraTarget(thePlayer, thePlayer)
end)

addCommandHandler("fix", function(thePlayer, command)
    outputChatBox("Respawning you at a spawn point and requesting catch-up.", thePlayer)
    fixPlayer(thePlayer)
end)


addCommandHandler("score", function(thePlayer, command, targetName, scoreStr)
    -- Usage: /score <playerName> <score>
    if not scoreStr then
        -- allow old behavior: /score <score> to set your own score
        local newScore = tonumber(targetName)
        if newScore then
            setScoreDeug(thePlayer, newScore)
            outputChatBox("Your score set to "..newScore, thePlayer)
        else
            outputChatBox("Usage: /score <playerName> <score> or /score <score>", thePlayer)
        end
        return
    end
    local newScore = tonumber(scoreStr)
    if not newScore then
        outputChatBox("Invalid score: must be a number", thePlayer)
        return
    end

    local target = getPlayerFromName(targetName)
    if not target then
        outputChatBox("Player not found: "..tostring(targetName), thePlayer)
        return
    end

    setScoreDeug(target, newScore)
    outputChatBox("Set score of "..getPlayerName(target).." to "..newScore, thePlayer)
    outputServerLog("/score invoked by "..tostring(getPlayerName(thePlayer) or "unknown").." set "..tostring(getPlayerName(target)).." to "..tostring(newScore))
end)

addCommandHandler("param", function(source, command, paramName, paramValue)
    if (paramName == "coeff") then
        local newValue = tonumber(paramValue)
        local oldValue = getConst().goldHandlingCoeff
        getConst().goldHandlingCoeff = newValue
      -- outputChatBox("Gold handling coeff set to: "..getConst().goldHandlingCoeff.." (old was "..oldValue..")")
    end
    if (paramName == "height") then
        local newValue = tonumber(paramValue)
        local oldValue = getConst().goldHeight
        getConst().goldHeight = newValue
      -- outputChatBox("Gold height set to: "..getConst().goldHeight.." (old was "..oldValue..")")
    end
    if (paramName == "mass") then
        local newValue = tonumber(paramValue)
        local oldValue = getConst().goldMass
        getConst().goldMass = newValue
      -- outputChatBox("Gold mass set to: "..getConst().goldMass.." (old was "..oldValue..")")
    end
    if (paramName == "damage") then
        local newValue = tonumber(paramValue)
        local oldValue = getConst().damageMultiplierWeight
        getConst().damageMultiplierWeight = newValue
      -- outputChatBox("Damage multiplier set to: "..getConst().damageMultiplierWeight.." (old was "..oldValue..")")
    end
    local carrier = getGoldCarrier()
    if (carrier) then
        removeVechicleHandling(getGoldCarrier())
        setVechicleHandling(getGoldCarrier())
    end
end)
