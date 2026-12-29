function refreshAllBlips()
    updateDescriptionOnBlipsChange()
    destroyElementsByType("blip")
    destroyElementsByType("radararea")

    local players = getElementsByType("player")
    for k, player in ipairs(players) do
        local team = getPlayerTeam(player)
        local blip = nil
        if player == getGoldCarrier() then
            blip = createBlipAttachedTo ( player, 0 )
        else
            if not team then
                blip = createBlipAttachedTo(player, 0, 2, 128, 128, 128)
            else 
                local r,g,b = getTeamColor(team)
                blip = createBlipAttachedTo(player, 0, 2, r, g, b)
            end
        end
        setElementVisibleTo(blip, player, false)
    end

    if not getGoldCarrier() then
        -- fix so that it points to last gold
        local goldSpawn = getLastGoldSpawn()
        if (goldSpawn) then
            local posX, posY, posZ = goldSpawn.x, goldSpawn.y, goldSpawn.z
            local goldSpawnBlip = createBlip(posX, posY, posZ, 52)

            local extraBlip = createBlip(posX, posY, posZ, 0, 1, 255, 0, 0, 255, 10)
        end
    else 
        if isTeamsActivated() then
            local teams = getTeams()
            local goldCarrierNativeTeam = getPlayerTeam(getGoldCarrier())
            -- loop over teams
            for i, team in ipairs(teams) do
                local hideout = getTeamHideout(team)
                if hideout then
                    local posX, posY, posZ = hideout.pos.x, hideout.pos.y, hideout.pos.z
                    
                    local ownTeamHideoutBlip = createBlip(posX, posY, posZ, 31, 1, 255, 0, 0, 255, 5)
                    setElementVisibleTo(ownTeamHideoutBlip, root, false)
                    for k, member in ipairs(getPlayersInTeam(team.team)) do
                        setElementVisibleTo(ownTeamHideoutBlip, member, true)    
                    end

                    local area = getEnemyHideoutArea(team)
                    local areaColor = getConst().enemyHideoutAreaColor
                    if area then
                        local enemyArea = createRadarArea(area.leftX, area.bottomY, area.sizeX, area.sizeY, areaColor.r, areaColor.g, areaColor.b, areaColor.a, root)
                        local otherTeamHideoutBlip = createBlip(area.centerX, area.centerY, posZ, 23, 1, 255, 0, 0, 255, 5)
                        setElementVisibleTo(enemyArea, root, false)
                        setElementVisibleTo(otherTeamHideoutBlip, root, false)
                        for k, member in ipairs(getPlayersInTeam(team.otherTeam.team)) do
                            setElementVisibleTo(enemyArea, member, true)
                            setElementVisibleTo(otherTeamHideoutBlip, member, true)
                        end
                    end

                    if (team.team == goldCarrierNativeTeam) then
                        local extraBlip = createBlip(posX, posY, posZ, 0, 2, 255, 0, 0, 255, 10)
                        setElementVisibleTo(extraBlip, root, false)
                        setElementVisibleTo(extraBlip, getGoldCarrier(), true)
                    end
                end
            end
        else 
            local team = getTeams()[1] -- same hideout for non team members
            local hideout = getTeamHideout(team)
            if hideout then
                local posX, posY, posZ = hideout.pos.x, hideout.pos.y, hideout.pos.z
                createBlip(posX, posY, posZ, 31, 2, 255, 0, 0, 255, 5)

                local extraBlip = createBlip(posX, posY, posZ, 0, 2, 255, 0, 0, 255, 10)
                setElementVisibleTo(extraBlip, root, false)
                setElementVisibleTo(extraBlip, getGoldCarrier(), true)
            end
        end
    end

    for k, player in ipairs(players) do
        local target = getPlayerCurrentTarget(player)
        if target then
            if target.isStatic then
                --createBlip(target.x, target.y, target.z, 0, 4, 255, 255, 0, 255, 100, 16383.0, player)
            else
                --createBlipAttachedTo(target.element, 0, 4, 255, 255, 0, 255, 100, 16383.0, player)
            end
        end
    end
end