outputDebugString("[ADMIN] client/admin_dgs.lua loaded")
local DGS = exports.dgs
local adminWindow = nil
local playerList = nil
local destCombo = nil
local toddlerTargetCombo = nil
local headStartEdit = nil
local hsMinDistEdit = nil
local hsMaxDistEdit = nil
local stealShieldEdit = nil
local handicapScoreMinEdit = nil
local handicapTotalMinEdit = nil
local momentumRows = {}
local stealModeLabel = nil
local stealModeToggleBtn = nil
local localConsts = nil

-- Temp Power UI elements
local powerListPane = nil
local powerRows = {} -- { [id] = {label, edit} }

-- PRE-REGISTER EVENTS TO AVOID "EVENT NOT ADDED" ERRORS
addEvent("onSyncTempPowerQuota", true)
addEvent("onSyncTemporaryPowerupsMetadata", true)

local function refreshPowerListUI()
    if not isElement(powerListPane) then 
        return 
    end
    
    -- Clear existing rows
    for id, row in pairs(powerRows) do
        if isElement(row.label) then destroyElement(row.label) end
        if isElement(row.edit) then destroyElement(row.edit) end
    end
    powerRows = {}

    local index = 0
    
    -- Use the shared TemporaryPowerups table from metadata sync
    local allPowers = {}
    if TemporaryPowerups then
        for id, config in pairs(TemporaryPowerups) do
            table.insert(allPowers, {id = id, name = config.name or id})
        end
    else
        outputDebugString("[ADMIN] refreshPowerListUI: TemporaryPowerups global table is missing!")
    end
    
    table.sort(allPowers, function(a, b) return a.name < b.name end)

    for _, p in ipairs(allPowers) do
        local yPos = 5 + (index * 35)
        local label = DGS:dgsCreateLabel(10, yPos, 200, 30, p.name .. " (" .. p.id .. "):", false, powerListPane)
        DGS:dgsSetProperty(label, "alignment", {"left", "center"})
        
        local edit = DGS:dgsCreateEdit(220, yPos, 100, 30, "1", false, powerListPane)
        
        powerRows[p.id] = {label = label, edit = edit}
        index = index + 1
    end
    
    DGS:dgsSetProperty(powerListPane, "canvasSize", {0, 10 + (index * 35)})
end

-- EVENT HANDLERS
addEventHandler("onSyncTempPowerQuota", root, function(quotas)
    if quotas and type(quotas) == "table" then
        for id, quota in pairs(quotas) do
            if powerRows[id] and isElement(powerRows[id].edit) and DGS:dgsGetFocused() ~= powerRows[id].edit then
                DGS:dgsSetText(powerRows[id].edit, tostring(quota))
            end
        end
    end
end)

addEventHandler("onSyncTemporaryPowerupsMetadata", root, function(metadata)
    if not metadata then return end
    
    for id, config in pairs(metadata) do
        TemporaryPowerups[id] = config
    end

    if isElement(adminWindow) then
        refreshPowerListUI()
        triggerServerEvent("onSetTempPowerQuota", resourceRoot, nil)
    end
end)

local function updatePlayerList()
    if not playerList then return end
    DGS:dgsGridListClear(playerList)
    if destCombo then DGS:dgsComboBoxClear(destCombo) end
    if toddlerTargetCombo then DGS:dgsComboBoxClear(toddlerTargetCombo) end
    
    for _, player in ipairs(getElementsByType("player")) do
        local playerName = getPlayerName(player)
        local row = DGS:dgsGridListAddRow(playerList)
        DGS:dgsGridListSetItemText(playerList, row, 1, playerName)
        local hasPower = getElementData(player, "hasSuperCatchup")
        DGS:dgsGridListSetItemText(playerList, row, 2, hasPower and "Yes" or "No")
        DGS:dgsGridListSetItemColor(playerList, row, 2, hasPower and tocolor(0, 255, 0) or tocolor(255, 0, 0))
        local invuln = isPlayerInvulnerable(player)
        DGS:dgsGridListSetItemText(playerList, row, 3, invuln and "Yes" or "No")
        DGS:dgsGridListSetItemColor(playerList, row, 3, invuln and tocolor(0, 255, 0) or tocolor(255, 0, 0))
        local headStartPct = getPlayerHeadStartPercent(player)
        DGS:dgsGridListSetItemText(playerList, row, 4, tostring(headStartPct) .. "%")
        local followTarget = getPlayerToddlerTarget(player)
        DGS:dgsGridListSetItemText(playerList, row, 5, followTarget and getPlayerName(followTarget) or "No")
        DGS:dgsGridListSetItemColor(playerList, row, 5, followTarget and tocolor(0, 255, 0) or tocolor(255, 0, 0))
        if destCombo then DGS:dgsComboBoxAddItem(destCombo, playerName) end
        if toddlerTargetCombo then DGS:dgsComboBoxAddItem(toddlerTargetCombo, playerName) end
    end
end

local function updateStealModeUI()
    local mode = getGoldStealMode()
    if isElement(stealModeLabel) then
        DGS:dgsSetText(stealModeLabel, "Steal Mode: " .. getGoldStealModeLabel(mode))
    end
    if isElement(stealModeToggleBtn) then
        local btnText = (mode == STEAL_MODE_ALWAYS)
            and "Switch to Momentum-Based"
            or "Switch to Always Steal (Cooldown)"
        DGS:dgsSetText(stealModeToggleBtn, btnText)
    end
end

local function updatePropsFieldsUI()
    local props = getElementData(resourceRoot, "props")
    local consts = props and props.consts
    if not consts then return end

    if isElement(hsMinDistEdit) and DGS:dgsGetFocused() ~= hsMinDistEdit then
        local minPct = math.floor(((consts.headStartMinGoldDistanceRatio or 0.50) * 100) + 0.5)
        DGS:dgsSetText(hsMinDistEdit, tostring(minPct))
    end
    if isElement(hsMaxDistEdit) and DGS:dgsGetFocused() ~= hsMaxDistEdit then
        local maxPct = math.floor(((consts.headStartMaxGoldDistanceRatio or 0.75) * 100) + 0.5)
        DGS:dgsSetText(hsMaxDistEdit, tostring(maxPct))
    end
    if isElement(stealShieldEdit) and DGS:dgsGetFocused() ~= stealShieldEdit then
        local sec = (consts.tillbakaKakatime or 5000) / 1000
        DGS:dgsSetText(stealShieldEdit, string.format("%.2g", sec))
    end
    if isElement(handicapScoreMinEdit) and DGS:dgsGetFocused() ~= handicapScoreMinEdit then
        local scoreMinPct = math.floor(((consts.handicapHandlingMinPercentage or 0.8) * 100) + 0.5)
        DGS:dgsSetText(handicapScoreMinEdit, tostring(scoreMinPct))
    end
    if isElement(handicapTotalMinEdit) and DGS:dgsGetFocused() ~= handicapTotalMinEdit then
        local totalMinPct = math.floor(((consts.handicapTotalMinPercentage or 0.7) * 100) + 0.5)
        DGS:dgsSetText(handicapTotalMinEdit, tostring(totalMinPct))
    end
end

addEventHandler("onClientElementDataChange", resourceRoot, function(dataName)
    if dataName == getGoldStealModeDataKey() then
        updateStealModeUI()
    elseif dataName == "props" and isElement(adminWindow) then
        updatePropsFieldsUI()
    end
end)

addEventHandler("onClientElementDataChange", root, function(dataName)
    if isElement(adminWindow) and (dataName == getPlayerInvulnerableDataKey() or dataName == "hasSuperCatchup" or dataName == getPlayerHeadStartDataKey() or dataName == getPlayerToddlerTargetDataKey()) then
        updatePlayerList()
    end
end)

local function refreshMomentumTab(tab)
    if isElement(stealModeLabel) then destroyElement(stealModeLabel) end
    if isElement(stealModeToggleBtn) then destroyElement(stealModeToggleBtn) end
    stealModeLabel = nil
    stealModeToggleBtn = nil

    for _, row in ipairs(momentumRows) do
        if isElement(row.label) then destroyElement(row.label) end
        if isElement(row.edit) then destroyElement(row.edit) end
    end
    momentumRows = {}

    stealModeLabel = DGS:dgsCreateLabel(10, 10, 440, 25, "", false, tab)
    DGS:dgsSetProperty(stealModeLabel, "alignment", {"left", "center"})
    stealModeToggleBtn = DGS:dgsCreateButton(10, 38, 440, 30, "", false, tab)
    updateStealModeUI()

    addEventHandler("onDgsMouseClickUp", stealModeToggleBtn, function()
        local nextMode = isMomentumStealMode() and STEAL_MODE_ALWAYS or STEAL_MODE_MOMENTUM
        triggerServerEvent("adminSetGoldStealMode", resourceRoot, nextMode)
    end, false)

    localConsts = getElementData(resourceRoot, "props")
    if not localConsts or not localConsts.momentum then return end

    local index = 0
    for key, value in pairs(localConsts.momentum) do
        local yPos = 80 + (index * 35)
        local label = DGS:dgsCreateLabel(10, yPos, 150, 30, key, false, tab)
        DGS:dgsSetProperty(label, "alignment", {"right", "center"})
        local edit = DGS:dgsCreateEdit(170, yPos, 100, 30, tostring(value), false, tab)
        table.insert(momentumRows, {label = label, edit = edit, key = key})
        index = index + 1
    end
end

local function closeAdminWindow()
    if not adminWindow then return end
    DGS:dgsCloseWindow(adminWindow)
    adminWindow = nil
    showCursor(false)
    guiSetInputEnabled(false)
    powerListPane = nil
    powerRows = {}
    stealModeLabel = nil
    stealModeToggleBtn = nil
    toddlerTargetCombo = nil
    headStartEdit = nil
    hsMinDistEdit = nil
    hsMaxDistEdit = nil
    stealShieldEdit = nil
    handicapScoreMinEdit = nil
    handicapTotalMinEdit = nil
end

local function toggleAdminWindow()
    if adminWindow then
        closeAdminWindow()
    else
        local screenW, screenH = guiGetScreenSize()
        local width, height = 500, 700
        adminWindow = DGS:dgsCreateWindow((screenW - width) / 2, (screenH - height) / 2, width, height, "Admin Panel", false)
        DGS:dgsWindowSetCloseButtonEnabled(adminWindow, false)
        addEventHandler("onDgsFocus", adminWindow, function()
            if DGS:dgsGetType(source) == "dgs-dxedit" then
                guiSetInputEnabled(true)
            end
        end, true)
        addEventHandler("onDgsBlur", adminWindow, function()
            if DGS:dgsGetType(source) == "dgs-dxedit" then
                guiSetInputEnabled(false)
            end
        end, true)
        local tabPanel = DGS:dgsCreateTabPanel(0, 0, width, height - 80, false, adminWindow)
        
        local playerTab = DGS:dgsCreateTab("Players", tabPanel)
        playerList = DGS:dgsCreateGridList(10, 10, width - 20, height - 420, false, playerTab)
        DGS:dgsGridListAddColumn(playerList, "Player", 0.34)
        DGS:dgsGridListAddColumn(playerList, "Power", 0.13)
        DGS:dgsGridListAddColumn(playerList, "Invuln", 0.13)
        DGS:dgsGridListAddColumn(playerList, "HS", 0.14)
        DGS:dgsGridListAddColumn(playerList, "Follow", 0.26)
        
        local grantBtn = DGS:dgsCreateButton(10, height - 400, (width - 30) / 2, 30, "Toggle Super Catchup", false, playerTab)
        addEventHandler("onDgsMouseClickUp", grantBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            if selectedRow ~= -1 then
                local playerName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
                local targetPlayer = getPlayerFromName(playerName)
                if targetPlayer then
                    local currentStatus = getElementData(targetPlayer, "hasSuperCatchup")
                    triggerServerEvent("onSuperCatchupToggle", resourceRoot, targetPlayer, not currentStatus)
                    setTimer(updatePlayerList, 200, 1)
                end
            end
        end, false)

        local scoreEdit = DGS:dgsCreateEdit(width / 2 + 5, height - 400, 60, 30, "0", false, playerTab)
        local setScoreBtn = DGS:dgsCreateButton(width / 2 + 70, height - 400, width / 2 - 80, 30, "Set Score", false, playerTab)
        addEventHandler("onDgsMouseClickUp", setScoreBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            if selectedRow ~= -1 then
                local playerName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
                local score = tonumber(DGS:dgsGetText(scoreEdit))
                if score then triggerServerEvent("fromClientSetPlayerScore", resourceRoot, playerName, score) end
            end
        end, false)

        local fixBtn = DGS:dgsCreateButton(10, height - 360, (width - 30) / 2, 30, "Fix & Respawn Player", false, playerTab)
        addEventHandler("onDgsMouseClickUp", fixBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            if selectedRow ~= -1 then
                local playerName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
                triggerServerEvent("adminFixPlayer", resourceRoot, playerName)
            end
        end, false)

        local invulnBtn = DGS:dgsCreateButton(width / 2 + 5, height - 360, (width - 30) / 2, 30, "Toggle Invulnerable", false, playerTab)
        addEventHandler("onDgsMouseClickUp", invulnBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            if selectedRow ~= -1 then
                local playerName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
                local targetPlayer = getPlayerFromName(playerName)
                if targetPlayer then
                    triggerServerEvent("adminTogglePlayerInvulnerable", resourceRoot, targetPlayer, not isPlayerInvulnerable(targetPlayer))
                end
            end
        end, false)

        DGS:dgsCreateLabel(10, height - 320, 100, 30, "Teleport to:", false, playerTab)
        destCombo = DGS:dgsCreateComboBox(110, height - 325, width - 120, 30, "Select Player", false, playerTab)
        local teleportBtn = DGS:dgsCreateButton(10, height - 285, width - 20, 30, "Teleport Selected to Destination", false, playerTab)
        addEventHandler("onDgsMouseClickUp", teleportBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            local destItem = DGS:dgsComboBoxGetSelectedItem(destCombo)
            if selectedRow ~= -1 and destItem ~= -1 then
                local targetName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
                local destName = DGS:dgsComboBoxGetItemText(destCombo, destItem)
                triggerServerEvent("adminTeleportPlayerToPlayer", resourceRoot, targetName, destName)
            else
                outputChatBox("Select both a target player and a destination player.", 255, 0, 0)
            end
        end, false)

        DGS:dgsCreateLabel(10, height - 245, 110, 30, "Head Start %:", false, playerTab)
        headStartEdit = DGS:dgsCreateEdit(120, height - 245, 80, 30, "0", false, playerTab)
        local setHeadStartBtn = DGS:dgsCreateButton(210, height - 245, width - 220, 30, "Set Head Start %", false, playerTab)
        addEventHandler("onDgsMouseClickUp", setHeadStartBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            if selectedRow ~= -1 then
                local playerName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
                local targetPlayer = getPlayerFromName(playerName)
                local val = tonumber(DGS:dgsGetText(headStartEdit))
                if targetPlayer and val ~= nil then
                    triggerServerEvent("adminSetPlayerHeadStart", resourceRoot, targetPlayer, val)
                else
                    outputChatBox("Enter a valid numeric head start percentage (0-100).", 255, 0, 0)
                end
            end
        end, false)

        DGS:dgsCreateLabel(10, height - 205, 130, 30, "HS Gold Dist %:", false, playerTab)
        hsMinDistEdit = DGS:dgsCreateEdit(140, height - 205, 55, 30, "50", false, playerTab)
        DGS:dgsCreateLabel(200, height - 205, 15, 30, "-", false, playerTab)
        hsMaxDistEdit = DGS:dgsCreateEdit(215, height - 205, 55, 30, "75", false, playerTab)
        local setHsDistBtn = DGS:dgsCreateButton(280, height - 205, width - 290, 30, "Set Global Dist %", false, playerTab)
        addEventHandler("onDgsMouseClickUp", setHsDistBtn, function()
            local minVal = tonumber(DGS:dgsGetText(hsMinDistEdit))
            local maxVal = tonumber(DGS:dgsGetText(hsMaxDistEdit))
            if minVal ~= nil and maxVal ~= nil then
                triggerServerEvent("adminSetHeadStartDistanceRange", resourceRoot, minVal, maxVal)
            else
                outputChatBox("Enter valid numeric min and max distance percentages (0-100).", 255, 0, 0)
            end
        end, false)

        DGS:dgsCreateLabel(10, height - 165, 100, 30, "Toddler Follow:", false, playerTab)
        toddlerTargetCombo = DGS:dgsCreateComboBox(110, height - 165, width - 260, 30, "Select Target", false, playerTab)
        local followBtn = DGS:dgsCreateButton(width - 145, height - 165, 70, 30, "Follow", false, playerTab)
        local stopFollowBtn = DGS:dgsCreateButton(width - 70, height - 165, 60, 30, "Stop", false, playerTab)
        addEventHandler("onDgsMouseClickUp", followBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            local targetItem = DGS:dgsComboBoxGetSelectedItem(toddlerTargetCombo)
            if selectedRow == -1 or targetItem == -1 then
                outputChatBox("Select both a toddler player and a target player to follow.", 255, 0, 0)
                return
            end
            local toddlerName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
            local targetName = DGS:dgsComboBoxGetItemText(toddlerTargetCombo, targetItem)
            local toddlerPlayer = getPlayerFromName(toddlerName)
            local targetPlayer = getPlayerFromName(targetName)
            if not toddlerPlayer or not targetPlayer then
                outputChatBox("Selected player is no longer online.", 255, 0, 0)
                return
            end
            if toddlerPlayer == targetPlayer then
                outputChatBox("A player cannot follow themselves.", 255, 0, 0)
                return
            end
            triggerServerEvent("adminSetPlayerToddlerFollow", resourceRoot, toddlerPlayer, targetPlayer)
        end, false)
        addEventHandler("onDgsMouseClickUp", stopFollowBtn, function()
            local selectedRow = DGS:dgsGridListGetSelectedItem(playerList)
            if selectedRow == -1 then
                outputChatBox("Select a player to stop following.", 255, 0, 0)
                return
            end
            local toddlerName = DGS:dgsGridListGetItemText(playerList, selectedRow, 1)
            local toddlerPlayer = getPlayerFromName(toddlerName)
            if not toddlerPlayer then
                outputChatBox("Selected player is no longer online.", 255, 0, 0)
                return
            end
            triggerServerEvent("adminSetPlayerToddlerFollow", resourceRoot, toddlerPlayer, false)
        end, false)

        addEventHandler("onDgsGridListSelect", playerList, function(newRow)
            if newRow ~= -1 and isElement(headStartEdit) then
                local playerName = DGS:dgsGridListGetItemText(playerList, newRow, 1)
                local targetPlayer = getPlayerFromName(playerName)
                if targetPlayer then
                    DGS:dgsSetText(headStartEdit, tostring(getPlayerHeadStartPercent(targetPlayer)))
                end
            end
        end, false)

        updatePlayerList()

        local goldTab = DGS:dgsCreateTab("Gold", tabPanel)
        local spawnGold10sBtn = DGS:dgsCreateButton(10, 10, width - 20, 30, "Spawn Gold @ Carrier 10s Ago", false, goldTab)
        local respawnClosestBtn = DGS:dgsCreateButton(10, 50, width - 20, 30, "Respawn Gold (Closest Spawn)", false, goldTab)
        local respawnLastBtn = DGS:dgsCreateButton(10, 90, width - 20, 30, "Respawn Gold (Last Spawn)", false, goldTab)
        local respawnRandomBtn = DGS:dgsCreateButton(10, 130, width - 20, 30, "Respawn Gold (Random Nearby 100m)", false, goldTab)

        addEventHandler("onDgsMouseClickUp", spawnGold10sBtn, function() triggerServerEvent("adminSpawnGoldAt10sAgo", resourceRoot) end, false)
        addEventHandler("onDgsMouseClickUp", respawnClosestBtn, function() triggerServerEvent("adminRespawnGoldClosest", resourceRoot) end, false)
        addEventHandler("onDgsMouseClickUp", respawnLastBtn, function() triggerServerEvent("adminRespawnGoldLast", resourceRoot) end, false)
        addEventHandler("onDgsMouseClickUp", respawnRandomBtn, function() triggerServerEvent("adminRespawnGoldRandomNearby", resourceRoot) end, false)

        DGS:dgsCreateLabel(10, 180, 190, 30, "Steal Shield Duration (s):", false, goldTab)
        stealShieldEdit = DGS:dgsCreateEdit(205, 180, 80, 30, "5", false, goldTab)
        local setStealShieldBtn = DGS:dgsCreateButton(295, 180, width - 305, 30, "Set Shield Time", false, goldTab)
        addEventHandler("onDgsMouseClickUp", setStealShieldBtn, function()
            local val = tonumber(DGS:dgsGetText(stealShieldEdit))
            if val ~= nil then
                triggerServerEvent("adminSetStealShieldSeconds", resourceRoot, val)
            else
                outputChatBox("Enter a valid numeric shield duration in seconds (0-60).", 255, 0, 0)
            end
        end, false)

        updatePropsFieldsUI()

        local momentumTab = DGS:dgsCreateTab("Momentum", tabPanel)
        local scrollPane = DGS:dgsCreateScrollPane(0, 0, width, height - 120, false, momentumTab)
        refreshMomentumTab(scrollPane)

        local gameStateTab = DGS:dgsCreateTab("Game State", tabPanel)
        local saveStateBtn = DGS:dgsCreateButton(10, 10, width - 20, 30, "Save Score & Teams", false, gameStateTab)
        local loadStateBtn = DGS:dgsCreateButton(10, 50, width - 20, 30, "Load Score & Teams", false, gameStateTab)
        addEventHandler("onDgsMouseClickUp", saveStateBtn, function() triggerServerEvent("saveGameState", resourceRoot) end, false)
        addEventHandler("onDgsMouseClickUp", loadStateBtn, function() triggerServerEvent("loadGameState", resourceRoot) end, false)

        DGS:dgsCreateLabel(10, 100, 190, 30, "Handicap Min Speed %:", false, gameStateTab)
        DGS:dgsCreateLabel(10, 135, 50, 30, "Score:", false, gameStateTab)
        handicapScoreMinEdit = DGS:dgsCreateEdit(60, 135, 65, 30, "80", false, gameStateTab)
        DGS:dgsCreateLabel(140, 135, 50, 30, "Total:", false, gameStateTab)
        handicapTotalMinEdit = DGS:dgsCreateEdit(190, 135, 65, 30, "70", false, gameStateTab)
        local setHandicapBtn = DGS:dgsCreateButton(270, 135, width - 280, 30, "Set Handicap %", false, gameStateTab)
        DGS:dgsCreateLabel(10, 170, width - 20, 22, "1-100% (lower = stronger slowdown)", false, gameStateTab)
        addEventHandler("onDgsMouseClickUp", setHandicapBtn, function()
            local scoreVal = tonumber(DGS:dgsGetText(handicapScoreMinEdit))
            local totalVal = tonumber(DGS:dgsGetText(handicapTotalMinEdit))
            if scoreVal ~= nil and totalVal ~= nil then
                triggerServerEvent("adminSetHandicapMinPercentages", resourceRoot, scoreVal, totalVal)
            else
                outputChatBox("Enter valid numeric handicap min speed percentages (1-100).", 255, 0, 0)
            end
        end, false)
        updatePropsFieldsUI()

        local tempPowerTab = DGS:dgsCreateTab("Temp Powers", tabPanel)
        DGS:dgsCreateLabel(10, 10, width - 20, 30, "Power Quotas (Used for steering randomness):", false, tempPowerTab)
        powerListPane = DGS:dgsCreateScrollPane(10, 40, width - 20, height - 180, false, tempPowerTab)
        refreshPowerListUI()
        local updateAllBtn = DGS:dgsCreateButton(10, height - 130, width - 20, 35, "Update All Quotas", false, tempPowerTab)
        addEventHandler("onDgsMouseClickUp", updateAllBtn, function()
            local quotas = {}
            for id, row in pairs(powerRows) do
                local q = tonumber(DGS:dgsGetText(row.edit))
                if q then quotas[id] = math.floor(q) end
            end
            triggerServerEvent("onSetTempPowerQuota", resourceRoot, quotas)
        end, false)
        
        local saveBtn = DGS:dgsCreateButton(10, height - 40, (width - 30) / 2, 30, "Save Props", false, adminWindow)
        local closeBtn = DGS:dgsCreateButton(width / 2 + 5, height - 40, (width - 30) / 2, 30, "Close", false, adminWindow)
        addEventHandler("onDgsMouseClickUp", saveBtn, function()
            local latestProps = getElementData(resourceRoot, "props") or localConsts
            if latestProps and latestProps.momentum then
                for _, row in ipairs(momentumRows) do
                    local valStr = DGS:dgsGetText(row.edit)
                    local valNum = tonumber(valStr)
                    if valNum then latestProps.momentum[row.key] = valNum end
                end
            end
            localConsts = latestProps
            triggerServerEvent("savePropsFromServer", resourceRoot, latestProps)
            outputChatBox("Properties saved and synced to server.", 0, 255, 0)
        end, false)
        addEventHandler("onDgsMouseClickUp", closeBtn, closeAdminWindow, false)
        triggerServerEvent("onSetTempPowerQuota", resourceRoot, nil)
        showCursor(true)
    end
end

bindKey("F6", "down", toggleAdminWindow)

addEventHandler("onClientResourceStop", resourceRoot, function()
    if adminWindow then
        guiSetInputEnabled(false)
    end
end)

addCommandHandler("checktemp", function()
    local count = 0
    if TemporaryPowerups then
        for id, _ in pairs(TemporaryPowerups) do
            count = count + 1
            outputChatBox("Power known by client: " .. tostring(id))
        end
    else
        outputChatBox("TemporaryPowerups table IS MISSING on client!")
    end
    outputChatBox("Total Temporary Powerups known by client: " .. tostring(count))
    if adminWindow then
        outputChatBox("Admin Window is open.")
    else
        outputChatBox("Admin Window is closed.")
    end
end)
