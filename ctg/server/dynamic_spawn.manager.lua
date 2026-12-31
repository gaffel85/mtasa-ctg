-- Adaptive telemetry-based objective spawning (server-authoritative)
-- Drives both Gold Bar and Team Hideout selection when the loaded map
-- declares <dynamicSpawns enabled="true" />.

local active = false
local bounds = nil
local activeCellSize = 50
local mapCenter = nil
local grid = {}
local visitedCells = {}
local seenTelemetryIds = {}
local lastCapturePos = nil

local function getConfig()
    local consts = getConst and getConst() or {}
    return {
        bufferRatio = tonumber(consts.dynamicSpawnBufferRatio) or 0.10,
        gridCellsPerSide = math.max(2, math.floor(tonumber(consts.dynamicSpawnGridCellsPerSide) or 8)),
        cellSize = tonumber(consts.dynamicSpawnCellSize) or 50,
        beta = tonumber(consts.dynamicSpawnExplorationBeta) or 3.0,
        frontierRadius = math.max(1, math.floor(tonumber(consts.dynamicSpawnFrontierRadius) or 2)),
        frontierBeta = tonumber(consts.dynamicSpawnFrontierBeta) or 2.5,
        shortlistSize = math.max(1, math.floor(tonumber(consts.dynamicSpawnShortlistSize) or 20)),
        shortlistThreshold = math.max(1, math.floor(tonumber(consts.dynamicSpawnShortlistThreshold) or 200)),
        topK = math.max(1, math.floor(tonumber(consts.dynamicSpawnTopK) or 5)),
        defaultDesc = consts.dynamicSpawnDefaultDesc or "Uncharted Zone",
    }
end

local function getActiveCellSize()
    return activeCellSize
end

local function makeCellKey(gx, gy)
    return gx .. ":" .. gy
end

local function worldToCellCoords(x, y, cellSize)
    local gx = math.floor((x - bounds.xMin) / cellSize)
    local gy = math.floor((y - bounds.yMin) / cellSize)
    return gx, gy
end

local function isInsideBounds(x, y)
    x = tonumber(x)
    y = tonumber(y)
    if not bounds or not x or not y then
        return false
    end
    return x >= bounds.xMin and x <= bounds.xMax and y >= bounds.yMin and y <= bounds.yMax
end

local function getOrCreateCell(gx, gy, cellSize)
    local key = makeCellKey(gx, gy)
    local cell = grid[key]
    if not cell then
        cell = {
            key = key,
            gx = gx,
            gy = gy,
            cx = bounds.xMin + (gx + 0.5) * cellSize,
            cy = bounds.yMin + (gy + 0.5) * cellSize,
            visitCount = 0,
            spawnCount = 0,
            goldSpawnCount = 0,
            hideoutSpawnCount = 0,
            hasSeed = false,
            candidates = {},
        }
        grid[key] = cell
    end
    return cell
end

local function addPointToGrid(x, y, z, desc, edl, isSeed)
    x = tonumber(x)
    y = tonumber(y)
    z = tonumber(z) or 0
    if not bounds or not isInsideBounds(x, y) then
        return false
    end
    local cellSize = getActiveCellSize()
    local gx, gy = worldToCellCoords(x, y, cellSize)
    local cell = getOrCreateCell(gx, gy, cellSize)
    if cell.visitCount == 0 then
        table.insert(visitedCells, cell)
    end
    cell.visitCount = cell.visitCount + 1
    if isSeed then
        cell.hasSeed = true
    end
    table.insert(cell.candidates, {
        x = x,
        y = y,
        z = z,
        desc = desc,
        edl = edl,
        isSeed = isSeed == true,
    })
    return true
end

function resetDynamicSpawns()
    active = false
    bounds = nil
    activeCellSize = 50
    mapCenter = nil
    grid = {}
    visitedCells = {}
    seenTelemetryIds = {}
    lastCapturePos = nil
end

function isDynamicSpawnsEnabled()
    return active == true
end

function setLastDynamicCapturePos(x, y, z)
    if x and y then
        lastCapturePos = { x = x, y = y, z = z or 0 }
    end
end

local function isDynamicSpawnsFlagSet(mapRoot)
    if not mapRoot or not isElement(mapRoot) then
        return false
    end
    local elements = getElementsByType("dynamicSpawns", mapRoot)
    if not elements or #elements == 0 then
        return false
    end
    for _, el in ipairs(elements) do
        local enabled = getElementData(el, "enabled")
        if enabled == true or tostring(enabled):lower() == "true" then
            return true
        end
    end
    return false
end

function initDynamicSpawns(mapRoot, goldSpawnEdls, hideoutEdls)
    if not isDynamicSpawnsFlagSet(mapRoot) then
        resetDynamicSpawns()
        return false
    end

    resetDynamicSpawns()

    local cfg = getConfig()
    local seedPoints = {}
    local minX, maxX, minY, maxY = nil, nil, nil, nil

    local function collectSeeds(edlList)
        for _, edl in ipairs(edlList or {}) do
            if isElement(edl) then
                local x, y, z = coordsFromEdl(edl)
                x = tonumber(x)
                y = tonumber(y)
                z = tonumber(z) or 0
                if x and y then
                    local desc = getElementData(edl, "desc")
                    table.insert(seedPoints, {
                        x = x,
                        y = y,
                        z = z,
                        desc = desc,
                        edl = edl,
                    })
                    if not minX or x < minX then minX = x end
                    if not maxX or x > maxX then maxX = x end
                    if not minY or y < minY then minY = y end
                    if not maxY or y > maxY then maxY = y end
                end
            end
        end
    end

    collectSeeds(goldSpawnEdls)
    collectSeeds(hideoutEdls)

    if #seedPoints == 0 then
        outputServerLog("[CTG-DYNAMIC-SPAWN] enabled=true but no seed gold/hideout points found; disabling.")
        return false
    end

    local spanX = maxX - minX
    local spanY = maxY - minY
    if spanX < cfg.cellSize then
        local midX = (minX + maxX) * 0.5
        minX = midX - cfg.cellSize * 0.5
        maxX = midX + cfg.cellSize * 0.5
        spanX = cfg.cellSize
    end
    if spanY < cfg.cellSize then
        local midY = (minY + maxY) * 0.5
        minY = midY - cfg.cellSize * 0.5
        maxY = midY + cfg.cellSize * 0.5
        spanY = cfg.cellSize
    end

    local padX = spanX * cfg.bufferRatio
    local padY = spanY * cfg.bufferRatio

    bounds = {
        xMin = minX - padX,
        xMax = maxX + padX,
        yMin = minY - padY,
        yMax = maxY + padY,
    }
    local paddedSpanX = bounds.xMax - bounds.xMin
    local paddedSpanY = bounds.yMax - bounds.yMin
    activeCellSize = math.max(paddedSpanX, paddedSpanY) / cfg.gridCellsPerSide
    mapCenter = {
        x = (bounds.xMin + bounds.xMax) * 0.5,
        y = (bounds.yMin + bounds.yMax) * 0.5,
        z = seedPoints[1].z or 0,
    }

    active = true

    for _, seed in ipairs(seedPoints) do
        addPointToGrid(seed.x, seed.y, seed.z, seed.desc, seed.edl, true)
    end

    local cols = math.ceil(paddedSpanX / activeCellSize)
    local rows = math.ceil(paddedSpanY / activeCellSize)
    outputServerLog(string.format(
        "[CTG-DYNAMIC-SPAWN] Initialized with %d seeds across %d/%d cells (%dx%d, %.1fm). Bounds: [%.1f..%.1f, %.1f..%.1f]",
        #seedPoints, #visitedCells, cols * rows, cols, rows, activeCellSize, bounds.xMin, bounds.xMax, bounds.yMin, bounds.yMax
    ))
    return true
end

function onDynamicSpawnTelemetryAdded(location)
    if not active or not bounds or not location then
        return false
    end
    if location.speedMet ~= true then
        return false
    end
    if location.id ~= nil then
        if seenTelemetryIds[location.id] then
            return false
        end
        seenTelemetryIds[location.id] = true
    end
    return addPointToGrid(location.x, location.y, location.z, nil, nil, false)
end

function syncDynamicSpawnsFromRepo()
    if not active or not bounds or type(getLocationsInRange) ~= "function" then
        return 0
    end
    local points = getLocationsInRange(bounds.xMin, bounds.xMax, bounds.yMin, bounds.yMax, true)
    local added = 0
    for _, pt in ipairs(points) do
        if pt and pt.speedMet == true then
            local alreadySeen = (pt.id ~= nil) and seenTelemetryIds[pt.id]
            if not alreadySeen then
                if pt.id ~= nil then
                    seenTelemetryIds[pt.id] = true
                end
                if addPointToGrid(pt.x, pt.y, pt.z, nil, nil, false) then
                    added = added + 1
                end
            end
        end
    end
    outputServerLog(string.format(
        "[CTG-DYNAMIC-SPAWN] Synced %d speedMet telemetry points from repo (%d total visited cells).",
        added, #visitedCells
    ))
    return added
end

local function countUnvisitedCellsAlongLine(refX, refY, targetX, targetY)
    local cellSize = getActiveCellSize()
    local dx = targetX - refX
    local dy = targetY - refY
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < cellSize then
        return 0
    end

    local steps = math.floor(dist / cellSize)
    local unvisited = 0
    local checked = {}

    for i = 1, steps do
        local t = (i * cellSize) / dist
        if t > 1 then
            t = 1
        end
        local sx = refX + dx * t
        local sy = refY + dy * t
        local gx, gy = worldToCellCoords(sx, sy, cellSize)
        local key = makeCellKey(gx, gy)
        if not checked[key] then
            checked[key] = true
            local cell = grid[key]
            if not cell or cell.visitCount == 0 then
                unvisited = unvisited + 1
            end
        end
    end

    return unvisited
end

local function countUnvisitedNeighborRatio(cell, radius)
    if not bounds or not cell then
        return 0
    end
    local cellSize = getActiveCellSize()
    local maxGx = math.max(0, math.ceil((bounds.xMax - bounds.xMin) / cellSize) - 1)
    local maxGy = math.max(0, math.ceil((bounds.yMax - bounds.yMin) / cellSize) - 1)

    local unvisited = 0
    local total = 0
    for ox = -radius, radius do
        for oy = -radius, radius do
            if ox ~= 0 or oy ~= 0 then
                local nx = cell.gx + ox
                local ny = cell.gy + oy
                if nx >= 0 and nx <= maxGx and ny >= 0 and ny <= maxGy then
                    total = total + 1
                    local neighbor = grid[makeCellKey(nx, ny)]
                    if not neighbor or neighbor.visitCount == 0 then
                        unvisited = unvisited + 1
                    end
                end
            end
        end
    end

    if total == 0 then
        return 0
    end
    return unvisited / total
end

local function selectWeightedCell(refX, refY, excludeCellKey)
    if #visitedCells == 0 then
        return nil
    end

    local cfg = getConfig()
    local candidates = {}

    for _, cell in ipairs(visitedCells) do
        if cell.visitCount > 0 and #cell.candidates > 0 then
            if not excludeCellKey or cell.key ~= excludeCellKey then
                local dx = cell.cx - refX
                local dy = cell.cy - refY
                local dist = math.sqrt(dx * dx + dy * dy)
                local prelimScore = dist / (cell.spawnCount + 1)
                table.insert(candidates, {
                    cell = cell,
                    dist = dist,
                    prelimScore = prelimScore,
                })
            end
        end
    end

    -- Fallback: if excluding a cell left no candidates, allow all visited cells
    if #candidates == 0 and excludeCellKey then
        for _, cell in ipairs(visitedCells) do
            if cell.visitCount > 0 and #cell.candidates > 0 then
                local dx = cell.cx - refX
                local dy = cell.cy - refY
                local dist = math.sqrt(dx * dx + dy * dy)
                local prelimScore = dist / (cell.spawnCount + 1)
                table.insert(candidates, {
                    cell = cell,
                    dist = dist,
                    prelimScore = prelimScore,
                })
            end
        end
    end

    if #candidates == 0 then
        return nil
    end

    -- Only pre-shortlist on very large grids so frontier cells are never dropped before E & frontier checks
    local evalCount = #candidates
    if #candidates > cfg.shortlistThreshold then
        table.sort(candidates, function(a, b)
            return a.prelimScore > b.prelimScore
        end)
        evalCount = math.min(#candidates, cfg.shortlistSize)
    end

    local weighted = {}
    for i = 1, evalCount do
        local entry = candidates[i]
        local exploration = countUnvisitedCellsAlongLine(refX, refY, entry.cell.cx, entry.cell.cy)
        local frontierRatio = countUnvisitedNeighborRatio(entry.cell, cfg.frontierRadius)
        local weight = (entry.dist * (1 + exploration * cfg.beta) * (1 + frontierRatio * cfg.frontierBeta)) / (entry.cell.spawnCount + 1)
        if weight < 0 then
            weight = 0
        end
        table.insert(weighted, {
            cell = entry.cell,
            weight = weight,
        })
    end

    -- Sort by final weight and sample from the top K so high-exploration frontier cells aren't drowned out
    table.sort(weighted, function(a, b)
        return a.weight > b.weight
    end)

    local poolCount = math.min(#weighted, cfg.topK)
    local totalWeight = 0
    for i = 1, poolCount do
        totalWeight = totalWeight + weighted[i].weight
    end

    if totalWeight <= 0 then
        return weighted[math.random(poolCount)].cell
    end

    local roll = math.random() * totalWeight
    local acc = 0
    for i = 1, poolCount do
        acc = acc + weighted[i].weight
        if roll <= acc then
            return weighted[i].cell
        end
    end

    return weighted[poolCount].cell
end

local function pickCoordinateFromCell(cell, kind)
    if not cell or #cell.candidates == 0 then
        return nil
    end
    local cfg = getConfig()
    local candidate = cell.candidates[math.random(#cell.candidates)]
    cell.spawnCount = cell.spawnCount + 1
    if kind == "gold" then
        cell.goldSpawnCount = cell.goldSpawnCount + 1
    elseif kind == "hideout" then
        cell.hideoutSpawnCount = cell.hideoutSpawnCount + 1
    end
    return {
        x = candidate.x,
        y = candidate.y,
        z = candidate.z,
        desc = candidate.desc or cfg.defaultDesc,
        edl = candidate.edl,
        cellKey = cell.key,
    }
end

function selectDynamicGoldSpawn()
    if not active then
        return nil
    end
    local ref = lastCapturePos or mapCenter
    if not ref then
        return nil
    end
    local cell = selectWeightedCell(ref.x, ref.y, nil)
    return pickCoordinateFromCell(cell, "gold")
end

function selectDynamicHideout(excludeCellKey)
    if not active then
        return nil
    end
    local ref = nil
    if getLastGoldSpawn then
        local lastGold = getLastGoldSpawn()
        if lastGold and lastGold.x and lastGold.y then
            ref = { x = lastGold.x, y = lastGold.y, z = lastGold.z or 0 }
        end
    end
    if not ref and getGoldCarrier then
        local carrier = getGoldCarrier()
        if carrier and isElement(carrier) then
            local cx, cy, cz = getElementPosition(carrier)
            ref = { x = cx, y = cy, z = cz or 0 }
        end
    end
    ref = ref or mapCenter
    if not ref then
        return nil
    end
    local cell = selectWeightedCell(ref.x, ref.y, excludeCellKey)
    return pickCoordinateFromCell(cell, "hideout")
end

function getDynamicSpawnDebugSnapshot()
    local cellSize = getActiveCellSize()
    if not active or not bounds then
        return {
            enabled = false,
            cellSize = cellSize,
            cells = {},
        }
    end

    local cellsData = {}
    for _, cell in ipairs(visitedCells) do
        table.insert(cellsData, {
            gx = cell.gx,
            gy = cell.gy,
            visitCount = cell.visitCount,
            goldSpawnCount = cell.goldSpawnCount or 0,
            hideoutSpawnCount = cell.hideoutSpawnCount or 0,
            hasSeed = cell.hasSeed == true,
        })
    end

    local lastGoldPos = nil
    if getLastGoldSpawn then
        local g = getLastGoldSpawn()
        if g and g.x and g.y then
            lastGoldPos = { x = g.x, y = g.y, z = g.z or 0 }
        end
    end

    return {
        enabled = true,
        bounds = {
            xMin = bounds.xMin,
            xMax = bounds.xMax,
            yMin = bounds.yMin,
            yMax = bounds.yMax,
        },
        cellSize = cellSize,
        cells = cellsData,
        lastCapturePos = lastCapturePos and { x = lastCapturePos.x, y = lastCapturePos.y, z = lastCapturePos.z or 0 } or nil,
        lastGoldPos = lastGoldPos,
    }
end

addEvent("requestDynamicSpawnDebugSnapshot", true)
addEventHandler("requestDynamicSpawnDebugSnapshot", resourceRoot, function()
    if not client or not isElement(client) then
        return
    end
    triggerClientEvent(client, "onClientDynamicSpawnDebugSnapshot", resourceRoot, getDynamicSpawnDebugSnapshot())
end)

addEventHandler("onResourceStop", resourceRoot, function()
    resetDynamicSpawns()
end)
