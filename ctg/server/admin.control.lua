-- client events and funtions for setting money, score and rank
addEvent("fromClientSetPlayerMoney", true)
addEvent("fromClientSetPlayerScore", true)
addEvent("fromClientSetPlayerRank", true)
addEvent("savePropsFromServer", true)
addEvent("adminSetGoldStealMode", true)
addEvent("adminTogglePlayerInvulnerable", true)
addEvent("adminSetPlayerHeadStart", true)
addEvent("adminSetHeadStartDistanceRange", true)
addEvent("adminSetStealShieldSeconds", true)
addEvent("adminSetHandicapMinPercentages", true)
addEvent("adminSetPlayerToddlerFollow", true)

-- handler for money. first parameter is the player nick, second is the money
addEventHandler("fromClientSetPlayerMoney", getRootElement(),
    function(playerNick, money)
        local player = getPlayerFromName(playerNick)
        if player then
            setPlayerMoney(player, money)
        end
    end
)

-- handler for score. first parameter is the player nick, second is the score
addEventHandler("fromClientSetPlayerScore", getRootElement(),
    function(playerNick, score)
        local player = getPlayerFromName(playerNick)
        if player then
            setPlayerScore(player, score)
            outputChatBox("Admin set score for " .. playerNick .. " to " .. score, client, 0, 255, 0)
        end
    end
)

addEvent("adminSpawnGoldAt10sAgo", true)
addEventHandler("adminSpawnGoldAt10sAgo", getRootElement(),
    function()
        local carrier = getGoldCarrier()
        if carrier then
            triggerClientEvent(carrier, "reportLastTransformTimeAgo", resourceRoot, 10000, "replaceGold")
            outputChatBox("Requesting historical location from carrier " .. getPlayerName(carrier), client, 0, 255, 0)
        else
            outputChatBox("No current gold carrier to track history from.", client, 255, 0, 0)
        end
    end
)

addEvent("adminRespawnGoldClosest", true)
addEventHandler("adminRespawnGoldClosest", getRootElement(),
    function()
        if respawnGoldCloseToCurrent() then
            outputChatBox("Gold respawned at closest spawn point.", client, 0, 255, 0)
        else
            outputChatBox("Failed to find closest spawn point.", client, 255, 0, 0)
        end
    end
)

addEvent("adminRespawnGoldLast", true)
addEventHandler("adminRespawnGoldLast", getRootElement(),
    function()
        if respawnGoldAtLastSpawn() then
            outputChatBox("Gold respawned at its last spawn point.", client, 0, 255, 0)
        else
            outputChatBox("No last spawn point recorded.", client, 255, 0, 0)
        end
    end
)

addEvent("adminRespawnGoldRandomNearby", true)
addEventHandler("adminRespawnGoldRandomNearby", getRootElement(),
    function()
        if respawnGoldRandomNearby() then
            outputChatBox("Gold respawned at a random nearby location (100m).", client, 0, 255, 0)
        else
            outputChatBox("Failed to find any nearby locations.", client, 255, 0, 0)
        end
    end
)

addEvent("adminFixPlayer", true)
addEventHandler("adminFixPlayer", getRootElement(),
    function(playerName)
        local targetPlayer = getPlayerFromName(playerName)
        if not targetPlayer then return end

        outputServerLog("Admin " .. getPlayerName(client) .. " fixing player " .. playerName)
        
        -- Call shared fix logic from ctg.server.main.lua
        if type(fixPlayer) == "function" then
            fixPlayer(targetPlayer)
        end

        outputChatBox("Admin fixed player " .. playerName, client, 0, 255, 0)
        outputChatBox("An admin fixed and respawned you.", targetPlayer, 0, 255, 0)
    end
)

function fixPlayer(targetPlayer)
    if not isElement(targetPlayer) then return end

    local pname = tostring(getPlayerName(targetPlayer) or "unknown")
    outputServerLog("Fixing player " .. pname)

    -- Drop gold if carrier
    local currentCarrier = getGoldCarrier()
    if targetPlayer == currentCarrier then
        outputServerLog("[FIX] Player " .. pname .. " is carrier, dropping gold.")
        local px, py, pz = getElementPosition(targetPlayer)
        clearGoldCarrier()
        spawnGoldAtTransform(px, py, pz)
        refreshAllBlips()
    end

    -- destroy any occupied vehicle first to avoid orphan vehicles
    local veh = getPedOccupiedVehicle(targetPlayer)
    if veh then
        outputServerLog("Destroying vehicle for " .. pname)
        destroyElement(veh)
    end

    -- Spawn like a new player (uses current vehicle model from map)
    spawn(targetPlayer, false)

    -- Give the spawn logic time to create/warp into the vehicle, then trigger catch-up
    setTimer(function(p)
        if isElement(p) and type(useCatchUpForce) == "function" then
            useCatchUpForce(p)
        end
    end, 1000, 1, targetPlayer)
end

-- handler for rank. first parameter is the player nick, second is the rank
addEventHandler("fromClientSetPlayerRank", getRootElement(),
    function(playerNick, rank)
        local player = getPlayerFromName(playerNick)
        if player then
            setUsedRang(player, rank)
            setCompleteRank(player, rank)
        end
    end
)

addEvent("adminTeleportPlayerToPlayer", true)
addEventHandler("adminTeleportPlayerToPlayer", getRootElement(),
    function(targetName, destName)
        local target = getPlayerFromName(targetName)
        local dest = getPlayerFromName(destName)
        
        if target and dest then
            outputServerLog("Admin " .. getPlayerName(client) .. " teleporting " .. targetName .. " to " .. destName)
            triggerClientEvent(target, "startSuperCatchupSequence", resourceRoot, dest)
            outputChatBox("Teleporting " .. targetName .. " to " .. destName .. "...", client, 0, 255, 0)
        else
            outputChatBox("Failed to find one of the players.", client, 255, 0, 0)
        end
    end
)

addEvent("saveGameState", true)
addEvent("loadGameState", true)

addEventHandler("saveGameState", getRootElement(),
    function()
        local data = {}
        data.players = {}
        for _, player in ipairs(getElementsByType("player")) do
            local name = getPlayerName(player)
            local score = getElementData(player, "Score") or 0
            data.players[name] = {
                score = score
            }
        end

        local teams = getTeams()
        data.teams = {}
        for i, team in ipairs(teams) do
            data.teams[i] = {
                score = team.score,
                members = team.members
            }
        end

        data.totalScore = getElementData(resourceRoot, "TotalScore") or 0

        local json = toJSON(data)
        local file = fileCreate("gamestate.json")
        if file then
            fileWrite(file, json)
            fileClose(file)
            outputChatBox("Game state saved to gamestate.json", client, 0, 255, 0)
        else
            outputChatBox("Failed to save game state", client, 255, 0, 0)
        end
    end
)

addEventHandler("loadGameState", getRootElement(),
    function()
        if not fileExists("gamestate.json") then
            outputChatBox("No saved game state found", client, 255, 0, 0)
            return
        end

        local file = fileOpen("gamestate.json")
        if not file then
            outputChatBox("Failed to open gamestate.json", client, 255, 0, 0)
            return
        end

        local json = fileRead(file, fileGetSize(file))
        fileClose(file)

        local data = fromJSON(json)
        if not data then
            outputChatBox("Failed to parse gamestate.json", client, 255, 0, 0)
            return
        end

        -- Restore player scores and teams
        local teams = getTeams()
        
        -- Clear existing team members first
        for _, team in ipairs(teams) do
            clearTeamMembers(team)
        end

        for _, player in ipairs(getElementsByType("player")) do
            local name = getPlayerName(player)
            if data.players[name] then
                setElementData(player, "Score", data.players[name].score)
            end

            -- Restore team assignment
            for i, teamData in ipairs(data.teams) do
                for _, memberName in ipairs(teamData.members) do
                    if memberName == name then
                        switchToTeam(teams[i], player, false)
                    end
                end
            end
        end

        -- Restore team scores
        for i, teamData in ipairs(data.teams) do
            if teams[i] then
                setTeamScore(teams[i], teamData.score)
            end
        end

        -- Restore total score
        setElementData(resourceRoot, "TotalScore", data.totalScore)

        outputChatBox("Game state loaded from gamestate.json", client, 0, 255, 0)
    end
)

addEventHandler("savePropsFromServer", getRootElement(),
    function(props)
        setElementData(resourceRoot, "props", props)

        -- Logging for backup/debugging
        local timestamp = getRealTime().timestamp
        local filename = "props_backup_"..timestamp..".txt"
        local file = fileCreate(filename)
        if file then
            fileWrite(file, inspect(props))
            fileClose(file)
        end
    end
)

local function isAuthorizedAdmin(player)
    if not isElement(player) then
        return false
    end

    local acc = getPlayerAccount(player)
    if acc and not isGuestAccount(acc) then
        local adminGroup = aclGetGroup("Admin")
        if adminGroup and isObjectInACLGroup("user." .. getAccountName(acc), adminGroup) then
            return true
        end
    end

    return hasObjectPermissionTo(player, "command.ban", false)
end

addEventHandler("adminSetGoldStealMode", resourceRoot,
    function(targetMode)
        if not isAuthorizedAdmin(client) then
            outputChatBox("#FF4444[CTG] #FFFFFFYou are not authorized to change the gold stealing mode.", client, 255, 255, 255, true)
            return
        end

        if targetMode ~= STEAL_MODE_ALWAYS and targetMode ~= STEAL_MODE_MOMENTUM then
            return
        end

        if targetMode == getGoldStealMode() then
            return
        end

        if setGoldStealMode(targetMode) then
            if targetMode == STEAL_MODE_MOMENTUM and clearGoldCarrierCooldown then
                clearGoldCarrierCooldown()
            end
            outputChatBox("#FFD700[CTG] #FFFFFFGold stealing mode changed to: " .. getGoldStealModeLabel(targetMode), root, 255, 255, 255, true)
        end
    end
)

addEventHandler("adminTogglePlayerInvulnerable", resourceRoot,
    function(targetPlayer, enabled)
        if not isElement(targetPlayer) or getElementType(targetPlayer) ~= "player" then
            outputChatBox("#FF4444[CTG] #FFFFFFInvalid target player.", client, 255, 255, 255, true)
            return
        end

        enabled = (enabled == true)
        if setPlayerInvulnerable(targetPlayer, enabled) then
            local stateText = enabled and "ENABLED" or "DISABLED"
            local targetName = getPlayerName(targetPlayer)
            outputChatBox("#FFD700[CTG] #FFFFFFInvulnerable mode " .. stateText .. " for " .. targetName .. ".", root, 255, 255, 255, true)
        end
    end
)

addEventHandler("adminSetPlayerHeadStart", resourceRoot,
    function(targetPlayer, percent)
        if not isElement(targetPlayer) or getElementType(targetPlayer) ~= "player" then
            outputChatBox("#FF4444[CTG] #FFFFFFInvalid target player.", client, 255, 255, 255, true)
            return
        end

        if tonumber(percent) == nil then
            outputChatBox("#FF4444[CTG] #FFFFFFInvalid head start percentage.", client, 255, 255, 255, true)
            return
        end

        local ok, applied = setPlayerHeadStartPercent(targetPlayer, percent)
        if ok then
            local targetName = getPlayerName(targetPlayer)
            outputChatBox("#FFD700[CTG] #FFFFFFHead start for " .. targetName .. " set to " .. tostring(applied) .. "%.", root, 255, 255, 255, true)
        end
    end
)

addEventHandler("adminSetHeadStartDistanceRange", resourceRoot,
    function(minPercent, maxPercent)
        local minP = tonumber(minPercent)
        local maxP = tonumber(maxPercent)
        if minP == nil or maxP == nil or minP ~= minP or maxP ~= maxP then
            outputChatBox("#FF4444[CTG] #FFFFFFInvalid head start distance percentages.", client, 255, 255, 255, true)
            return
        end

        minP = math.max(0, math.min(100, math.floor(minP + 0.5)))
        maxP = math.max(0, math.min(100, math.floor(maxP + 0.5)))
        if minP > maxP then
            outputChatBox("#FF4444[CTG] #FFFFFFMin distance % cannot be greater than Max distance %.", client, 255, 255, 255, true)
            return
        end

        updateProps("consts.headStartMinGoldDistanceRatio", minP / 100)
        updateProps("consts.headStartMaxGoldDistanceRatio", maxP / 100)
        outputDebugString(string.format("[HEADSTART] Global gold distance range set to %d%% - %d%%", minP, maxP))
        outputChatBox("#FFD700[CTG] #FFFFFFHead start gold distance range set to " .. minP .. "% - " .. maxP .. "%.", root, 255, 255, 255, true)
    end
)

addEventHandler("adminSetStealShieldSeconds", resourceRoot,
    function(seconds)
        local s = tonumber(seconds)
        if s == nil or s ~= s then
            outputChatBox("#FF4444[CTG] #FFFFFFInvalid steal shield duration.", client, 255, 255, 255, true)
            return
        end

        s = math.max(0, math.min(60, s))
        local ms = math.floor(s * 1000 + 0.5)
        updateProps("consts.tillbakaKakatime", ms)
        outputDebugString(string.format("[CTG] Steal gold shield duration set to %.2fs (%dms)", ms / 1000, ms))
        outputChatBox("#FFD700[CTG] #FFFFFFSteal gold shield duration set to " .. string.format("%.2g", ms / 1000) .. "s.", root, 255, 255, 255, true)
    end
)

addEventHandler("adminSetHandicapMinPercentages", resourceRoot,
    function(scoreMinPercent, totalMinPercent)
        local scoreMinP = tonumber(scoreMinPercent)
        local totalMinP = tonumber(totalMinPercent)
        if scoreMinP == nil or totalMinP == nil or scoreMinP ~= scoreMinP or totalMinP ~= totalMinP then
            outputChatBox("#FF4444[CTG] #FFFFFFInvalid handicap min speed percentages.", client, 255, 255, 255, true)
            return
        end

        scoreMinP = math.max(1, math.min(100, math.floor(scoreMinP + 0.5)))
        totalMinP = math.max(1, math.min(100, math.floor(totalMinP + 0.5)))

        updateProps("consts.handicapHandlingMinPercentage", scoreMinP / 100)
        updateProps("consts.handicapTotalMinPercentage", totalMinP / 100)
        outputDebugString(string.format("[CTG] Handicap min speed set to score=%d%%, total=%d%%", scoreMinP, totalMinP))
        outputChatBox("#FFD700[CTG] #FFFFFFHandicap min speed set to Score: " .. scoreMinP .. "%, Total: " .. totalMinP .. "%.", root, 255, 255, 255, true)
    end
)

addEventHandler("adminSetPlayerToddlerFollow", resourceRoot,
    function(toddlerPlayer, targetPlayer)
        -- Temporarily disabled auth check (matches other admin handlers)
        -- if not isAuthorizedAdmin(client) then
        --     outputChatBox("#FF4444[CTG] #FFFFFFYou are not authorized to change Toddler Mode.", client, 255, 255, 255, true)
        --     return
        -- end

        local ok, resultOrErr = setPlayerToddlerTarget(toddlerPlayer, targetPlayer)
        if not ok then
            if resultOrErr == "self_follow" then
                outputChatBox("#FF4444[CTG] #FFFFFFA player cannot follow themselves.", client, 255, 255, 255, true)
            else
                outputChatBox("#FF4444[CTG] #FFFFFFInvalid player selection for Toddler Mode.", client, 255, 255, 255, true)
            end
            return
        end

        local toddlerName = getPlayerName(toddlerPlayer)
        if resultOrErr then
            local targetName = getPlayerName(resultOrErr)
            outputChatBox("#FFD700[CTG] #FFFFFFToddler mode ENABLED for " .. toddlerName .. " (following " .. targetName .. ").", root, 255, 255, 255, true)
        else
            outputChatBox("#FFD700[CTG] #FFFFFFToddler mode DISABLED for " .. toddlerName .. ".", root, 255, 255, 255, true)
        end
    end
)