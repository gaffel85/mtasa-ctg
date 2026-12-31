-- Client-only debug visualizer for the adaptive dynamic spawn grid.
-- Toggle with F6 or /dyngrid.
-- Renders radar areas on the minimap/F11 map and 3D grid lines nearby in the world.

local TOGGLE_KEY = "F6"
local REFRESH_INTERVAL_MS = 2000
local WORLD_DRAW_RADIUS = 250

-- Color legend (R, G, B, A)
local COLOR_BOUNDS  = { r = 255, g = 255, b = 255, a = 180 }
local COLOR_BOTH    = { r = 200, g = 80,  b = 255, a = 165 } -- Gold + Hideout
local COLOR_GOLD    = { r = 255, g = 210, b = 40,  a = 165 } -- Gold spawned
local COLOR_HIDEOUT = { r = 255, g = 80,  b = 60,  a = 165 } -- Hideout spawned
local COLOR_VISITED = { r = 60,  g = 210, b = 100, a = 105 } -- Visited (speedMet)
local COLOR_SEED    = { r = 60,  g = 190, b = 255, a = 120 } -- Seed only (unused)

local isVisible = false
local isRenderBound = false
local refreshTimer = nil
local radarAreas = {}
local latestSnapshot = nil
local cellLookup = {}

local function clearRadarAreas()
    for i = 1, #radarAreas do
        local area = radarAreas[i]
        if isElement(area) then
            destroyElement(area)
        end
    end
    radarAreas = {}
end

local function stopRefreshTimer()
    if isTimer(refreshTimer) then
        killTimer(refreshTimer)
    end
    refreshTimer = nil
end

local function getCellColor(cell)
    local g = cell.goldSpawnCount or 0
    local h = cell.hideoutSpawnCount or 0
    if g > 0 and h > 0 then
        return COLOR_BOTH
    elseif g > 0 then
        return COLOR_GOLD
    elseif h > 0 then
        return COLOR_HIDEOUT
    elseif cell.hasSeed then
        return COLOR_SEED
    end
    return COLOR_VISITED
end

local function rebuildRadarAreas(snapshot)
    clearRadarAreas()
    cellLookup = {}

    if not snapshot or not snapshot.enabled or not snapshot.bounds then
        return
    end

    local b = snapshot.bounds
    local cs = snapshot.cellSize or 50

    -- Subtle bounding box outline using thin radar areas
    local t = 3
    local bx = b.xMin
    local by = b.yMin
    local bw = b.xMax - b.xMin
    local bh = b.yMax - b.yMin
    local borders = {
        { bx, by, bw, t },
        { bx, b.yMax - t, bw, t },
        { bx, by, t, bh },
        { b.xMax - t, by, t, bh },
    }
    for i = 1, #borders do
        local r = borders[i]
        local area = createRadarArea(r[1], r[2], r[3], r[4], COLOR_BOUNDS.r, COLOR_BOUNDS.g, COLOR_BOUNDS.b, COLOR_BOUNDS.a)
        if isElement(area) then
            radarAreas[#radarAreas + 1] = area
        end
    end

    for i = 1, #snapshot.cells do
        local c = snapshot.cells[i]
        cellLookup[c.gx .. ":" .. c.gy] = c
        local col = getCellColor(c)
        local x = b.xMin + c.gx * cs
        local y = b.yMin + c.gy * cs
        local area = createRadarArea(x, y, cs, cs, col.r, col.g, col.b, col.a)
        if isElement(area) then
            radarAreas[#radarAreas + 1] = area
        end
    end
end

local function renderWorldGrid()
    if not isVisible or not latestSnapshot or not latestSnapshot.enabled or not latestSnapshot.bounds then
        return
    end

    local px, py, pz = getElementPosition(localPlayer)
    local b = latestSnapshot.bounds
    local cs = latestSnapshot.cellSize or 50
    local drawZ = pz - 0.5

    local minGx = math.floor((px - WORLD_DRAW_RADIUS - b.xMin) / cs)
    local maxGx = math.floor((px + WORLD_DRAW_RADIUS - b.xMin) / cs)
    local minGy = math.floor((py - WORLD_DRAW_RADIUS - b.yMin) / cs)
    local maxGy = math.floor((py + WORLD_DRAW_RADIUS - b.yMin) / cs)

    for gx = minGx, maxGx do
        for gy = minGy, maxGy do
            local x1 = b.xMin + gx * cs
            local y1 = b.yMin + gy * cs
            local x2 = x1 + cs
            local y2 = y1 + cs

            if x2 >= b.xMin and x1 <= b.xMax and y2 >= b.yMin and y1 <= b.yMax then
                local c = cellLookup[gx .. ":" .. gy]
                local lineColor
                if c then
                    local col = getCellColor(c)
                    lineColor = tocolor(col.r, col.g, col.b, 220)
                else
                    lineColor = tocolor(255, 255, 255, 45)
                end

                dxDrawLine3D(x1, y1, drawZ, x2, y1, drawZ, lineColor, c and 2 or 1)
                dxDrawLine3D(x2, y1, drawZ, x2, y2, drawZ, lineColor, c and 2 or 1)
                dxDrawLine3D(x2, y2, drawZ, x1, y2, drawZ, lineColor, c and 2 or 1)
                dxDrawLine3D(x1, y2, drawZ, x1, y1, drawZ, lineColor, c and 2 or 1)

                if c then
                    local cx = (x1 + x2) * 0.5
                    local cy = (y1 + y2) * 0.5
                    local sx, sy = getScreenFromWorldPosition(cx, cy, drawZ + 1.5, 0.2)
                    if sx and sy then
                        local dist = getDistanceBetweenPoints2D(px, py, cx, cy)
                        if dist <= 180 then
                            local label = string.format("v:%d  g:%d  h:%d", c.visitCount or 0, c.goldSpawnCount or 0, c.hideoutSpawnCount or 0)
                            dxDrawText(label, sx + 1, sy + 1, sx + 1, sy + 1, tocolor(0, 0, 0, 200), 1.0, "default-bold", "center", "center")
                            dxDrawText(label, sx, sy, sx, sy, tocolor(255, 255, 255, 240), 1.0, "default-bold", "center", "center")
                        end
                    end
                end
            end
        end
    end
end

local function setRenderActive(shouldRender)
    if shouldRender and not isRenderBound then
        addEventHandler("onClientRender", root, renderWorldGrid)
        isRenderBound = true
    elseif not shouldRender and isRenderBound then
        removeEventHandler("onClientRender", root, renderWorldGrid)
        isRenderBound = false
    end
end

local function requestSnapshot()
    triggerServerEvent("requestDynamicSpawnDebugSnapshot", resourceRoot)
end

local function onDebugSnapshot(snapshot)
    if not isVisible then
        return
    end
    local firstUpdate = (latestSnapshot == nil)
    latestSnapshot = snapshot

    if not snapshot or not snapshot.enabled then
        clearRadarAreas()
        cellLookup = {}
        if firstUpdate then
            outputChatBox("[CTG Grid] Dynamic spawns are not enabled on this map.", 255, 200, 80)
        end
        return
    end

    rebuildRadarAreas(snapshot)

    if firstUpdate then
        local b = snapshot.bounds
        local cs = snapshot.cellSize or 50
        local cols = math.ceil((b.xMax - b.xMin) / cs)
        local rows = math.ceil((b.yMax - b.yMin) / cs)
        local goldCells, hideoutCells = 0, 0
        for i = 1, #snapshot.cells do
            local c = snapshot.cells[i]
            if (c.goldSpawnCount or 0) > 0 then goldCells = goldCells + 1 end
            if (c.hideoutSpawnCount or 0) > 0 then hideoutCells = hideoutCells + 1 end
        end
        outputChatBox(
            string.format(
                "[CTG Grid] ON (%dx%d cells, %.0fm). Visited: %d | Gold cells: %d | Hideout cells: %d",
                cols, rows, cs, #snapshot.cells, goldCells, hideoutCells
            ),
            120, 220, 255
        )
        outputChatBox(
            "[CTG Grid] Green=visited  Cyan=seed  Yellow=gold  Red=hideout  Purple=both",
            200, 200, 200
        )
    end
end

addEvent("onClientDynamicSpawnDebugSnapshot", true)
addEventHandler("onClientDynamicSpawnDebugSnapshot", resourceRoot, onDebugSnapshot)

local function toggleDynamicGridDebug()
    isVisible = not isVisible
    if isVisible then
        latestSnapshot = nil
        setRenderActive(true)
        requestSnapshot()
        stopRefreshTimer()
        refreshTimer = setTimer(requestSnapshot, REFRESH_INTERVAL_MS, 0)
    else
        stopRefreshTimer()
        setRenderActive(false)
        clearRadarAreas()
        cellLookup = {}
        latestSnapshot = nil
        outputChatBox("[CTG Grid] OFF.", 180, 180, 180)
    end
end

addCommandHandler("dyngrid", toggleDynamicGridDebug)

addEventHandler("onClientResourceStart", resourceRoot, function()
    unbindKey(TOGGLE_KEY, "down", toggleDynamicGridDebug)
    bindKey(TOGGLE_KEY, "down", toggleDynamicGridDebug)
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    stopRefreshTimer()
    setRenderActive(false)
    clearRadarAreas()
    unbindKey(TOGGLE_KEY, "down", toggleDynamicGridDebug)
    isVisible = false
end)
