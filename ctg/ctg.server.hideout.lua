local hideouts
local enemyHideoutAreas = {}

local function computeEnemyHideoutArea(posX, posY, posZ)
    local consts = getConst()
    local size = consts.enemyHideoutAreaSize
    local halfSize = size / 2
    local edgeMargin = consts.enemyHideoutAreaEdgeMargin
    local maxAxisOffset = math.max(0, halfSize - edgeMargin)
    local effectiveMaxOffset = math.min(consts.enemyHideoutAreaMaxOffset, maxAxisOffset)
    local effectiveMinOffset = math.min(consts.enemyHideoutAreaMinOffset, effectiveMaxOffset)
    local candidateCount = math.max(1, consts.enemyHideoutAreaCandidates)
    local queryRadius = halfSize * math.sqrt(2)

    local bestCx, bestCy = posX, posY
    local bestScore = -1

    for _ = 1, candidateCount do
        local angle = math.random() * 2 * math.pi
        local dist = effectiveMinOffset + math.random() * (effectiveMaxOffset - effectiveMinOffset)
        local dx = math.cos(angle) * dist
        local dy = math.sin(angle) * dist
        local cx = posX + dx
        local cy = posY + dy

        local score = 0
        if type(getLocations) == "function" then
            local nearby = getLocations(cx, cy, posZ, queryRadius)
            if nearby and #nearby > 0 then
                local q1, q2, q3, q4 = false, false, false, false
                local pointCount = 0
                for _, pt in ipairs(nearby) do
                    if pt.x and pt.y and math.abs(pt.x - cx) <= halfSize and math.abs(pt.y - cy) <= halfSize then
                        pointCount = pointCount + 1
                        if pt.x >= cx then
                            if pt.y >= cy then
                                q1 = true
                            else
                                q4 = true
                            end
                        else
                            if pt.y >= cy then
                                q2 = true
                            else
                                q3 = true
                            end
                        end
                    end
                end
                local quadrantsCovered = (q1 and 1 or 0) + (q2 and 1 or 0) + (q3 and 1 or 0) + (q4 and 1 or 0)
                score = (quadrantsCovered * 1000) + pointCount
            end
        end

        if score > bestScore then
            bestScore = score
            bestCx = cx
            bestCy = cy
        end
    end

    return {
        leftX = bestCx - halfSize,
        bottomY = bestCy - halfSize,
        sizeX = size,
        sizeY = size,
        centerX = bestCx,
        centerY = bestCy,
    }
end

function getEnemyHideoutArea(team)
    if not team or not team.team then
        return nil
    end
    local area = enemyHideoutAreas[team.team]
    if area then
        return area
    end
    local hideout = getTeamHideout(team)
    if hideout and hideout.pos then
        area = computeEnemyHideoutArea(hideout.pos.x, hideout.pos.y, hideout.pos.z)
        enemyHideoutAreas[team.team] = area
        return area
    end
    return nil
end

function clearEnemyHideoutArea(team)
    if team and team.team then
        enemyHideoutAreas[team.team] = nil
    end
end

function setHideouts(spawns)
    hideouts = spawns
end

function spawnNewHideoutForTeam(team, otherTeamsHideout)
    if isDynamicSpawnsEnabled and isDynamicSpawnsEnabled() then
        local excludeCellKey = otherTeamsHideout and otherTeamsHideout.cellKey or nil
        local pick = selectDynamicHideout and selectDynamicHideout(excludeCellKey)
        if pick then
            enemyHideoutAreas[team.team] = computeEnemyHideoutArea(pick.x, pick.y, pick.z)
            local hideoutObj = setTeamHideout(team, pick.edl, { x = pick.x, y = pick.y, z = pick.z }, createMarker(pick.x, pick.y, pick.z, "checkpoint", 2.0, 255, 0, 0), pick.desc)
            if hideoutObj then
                hideoutObj.cellKey = pick.cellKey
            end
            return hideoutObj
        end
    end

    local sourcePos
    if getGoldCarrier() then
        local x, y, z = getElementPosition(getGoldCarrier())
        sourcePos = { x = x, y = y, z = z }
    else
        sourcePos = meanPositionOfPlayers()
    end

    local hideout
    if otherTeamsHideout then
        local x1, y1, z1 = otherTeamsHideout.pos.x, otherTeamsHideout.pos.y, otherTeamsHideout.pos.z
        local distanceFromMean = getDistanceBetweenPoints3D(x1, y1, z1, sourcePos.x, sourcePos.y, sourcePos.z)
        --exlude other team's hideout from hideouts
        local filteredHideouts = {}
        for i, h in ipairs(hideouts) do
            if h ~= otherTeamsHideout.edl then
                table.insert(filteredHideouts, h)
            end
        end
        hideout = positionCloseTo(filteredHideouts, sourcePos, distanceFromMean, otherTeamsHideout.pos, 300, 0.4)
    else
        local distanceFromMean = getConst().hideoutSpawnDistance
        hideout = chooseRandomCloseToByLimits(hideouts, sourcePos , distanceFromMean, getConst().goldSpawnSafeDistance, getConst().goldSpawnMinDistance)
    end
    local posX, posY, posZ = coordsFromEdl(hideout)

    enemyHideoutAreas[team.team] = computeEnemyHideoutArea(posX, posY, posZ)

    return setTeamHideout(team, hideout, { x = posX, y = posY, z = posZ }, createMarker(posX, posY, posZ, "checkpoint", 2.0, 255, 0, 0), getElementData(hideout, "desc"))
end

function spawnNewHideout()
    local teams = getTeams()
    if getTeamHideout(teams[1]) then
        return
    end
    removeOldHideout()

    -- for each team create a new hideout
    local lastTeamHideout = nil
    if isTeamsActivated() then
        for i, team in ipairs(teams) do
            lastTeamHideout = spawnNewHideoutForTeam(team, lastTeamHideout)
        end
    else
        local hideout = spawnNewHideoutForTeam(teams[1])
        --for the rest of the teams, use the same hideout
        for i = 2, #teams do
            setTeamHideoutObj(teams[i], hideout)
        end
    end
    refreshAllBlips()
end

function removeOldHideout()
    local teams = getTeams()
    for i, team in ipairs(teams) do
        local hideout = getTeamHideout(team)
        if hideout and hideout.marker then
            if (isElement(hideout.marker)) then
                destroyElement(hideout.marker)
            end
        end
        setTeamHideoutObj(team, nil)
        clearEnemyHideoutArea(team)
    end
    refreshAllBlips()
end

function markerHit(markerHit, matchingDimension)
    local player = source
    if player == getGoldCarrier() then
        local team = getCtgTeam(player)
        local hideout = getTeamHideout(team)
        if hideout and hideout.marker and markerHit == hideout.marker then
            --removeOldHideout()
            goldDelivered(player)
        end
    end
end
addEventHandler("onPlayerMarkerHit", getRootElement(), markerHit)
