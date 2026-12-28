-- Client-only debug visualizer for saved locations on the radar / F11 map.
-- Press TOGGLE_KEY to show/hide local-only blips clustered to stay safely under
-- MTA:SA's 175 blip cap without affecting gameplay state or other players.

local TOGGLE_KEY = "F5"
local MAX_DEBUG_BLIPS = 120
local CLUSTER_RADIUS = 15.0
local MIN_CLUSTER_MEMBERS = 2
local BLIP_VISIBLE_DISTANCE = 16383

-- Cluster color ramp: low intensity (warm yellow) -> high intensity (bright red)
local CLUSTER_COLOR_LOW = { r = 255, g = 220, b = 80, a = 180 }
local CLUSTER_COLOR_HIGH = { r = 255, g = 30, b = 0, a = 255 }

-- Individual fallback blip color (soft cyan)
local INDIVIDUAL_COLOR = { r = 100, g = 200, b = 255, a = 200 }

-- Keep debug blip ordering strictly below critical objective blips (ordering = 10)
local INDIVIDUAL_ORDERING = 0
local CLUSTER_ORDERING_MIN = 1
local CLUSTER_ORDERING_MAX = 5

local isVisible = false
local debugBlips = {}

local function clearDebugBlips()
    for i = 1, #debugBlips do
        local blip = debugBlips[i]
        if isElement(blip) then
            destroyElement(blip)
        end
    end
    debugBlips = {}
end

local function lerp(a, b, t)
    return math.floor(a + (b - a) * t + 0.5)
end

local function getClusterVisuals(count, maxCount)
    local t = (maxCount > 1) and math.min(1, math.log(count) / math.log(maxCount)) or 0
    local r = lerp(CLUSTER_COLOR_LOW.r, CLUSTER_COLOR_HIGH.r, t)
    local g = lerp(CLUSTER_COLOR_LOW.g, CLUSTER_COLOR_HIGH.g, t)
    local b = lerp(CLUSTER_COLOR_LOW.b, CLUSTER_COLOR_HIGH.b, t)
    local a = lerp(CLUSTER_COLOR_LOW.a, CLUSTER_COLOR_HIGH.a, t)
    local size = (t >= 0.5) and 2 or 1
    local ordering = math.min(
        CLUSTER_ORDERING_MAX,
        CLUSTER_ORDERING_MIN + math.floor(t * (CLUSTER_ORDERING_MAX - CLUSTER_ORDERING_MIN))
    )
    return r, g, b, a, size, ordering
end

-- Non-destructive spatial-hash greedy radius clustering (does not mutate repo points).
local function clusterLocations(points, radius)
    local grid = {}
    local clusters = {}
    local radiusSq = radius * radius

    for i = 1, #points do
        local p = points[i]
        if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" and type(p.z) == "number" then
            local gx = math.floor(p.x / radius)
            local gy = math.floor(p.y / radius)
            local matchedCluster = nil
            local bestDistSq = radiusSq

            for ox = -1, 1 do
                local cellX = gx + ox
                for oy = -1, 1 do
                    local key = cellX .. ":" .. (gy + oy)
                    local bucket = grid[key]
                    if bucket then
                        for j = 1, #bucket do
                            local c = bucket[j]
                            local cx = c.sumX / c.count
                            local cy = c.sumY / c.count
                            local dx = p.x - cx
                            local dy = p.y - cy
                            local distSq = dx * dx + dy * dy
                            if distSq <= bestDistSq then
                                bestDistSq = distSq
                                matchedCluster = c
                            end
                        end
                    end
                end
            end

            if matchedCluster then
                matchedCluster.sumX = matchedCluster.sumX + p.x
                matchedCluster.sumY = matchedCluster.sumY + p.y
                matchedCluster.sumZ = matchedCluster.sumZ + p.z
                matchedCluster.count = matchedCluster.count + 1
            else
                local cluster = {
                    sumX = p.x,
                    sumY = p.y,
                    sumZ = p.z,
                    count = 1,
                    point = p,
                }
                local key = gx .. ":" .. gy
                local bucket = grid[key]
                if not bucket then
                    bucket = {}
                    grid[key] = bucket
                end
                bucket[#bucket + 1] = cluster
                clusters[#clusters + 1] = cluster
            end
        end
    end

    local multiClusters = {}
    local singletons = {}
    for i = 1, #clusters do
        local c = clusters[i]
        if c.count >= MIN_CLUSTER_MEMBERS then
            multiClusters[#multiClusters + 1] = c
        else
            singletons[#singletons + 1] = c.point
        end
    end

    return multiClusters, singletons
end

local function createDebugBlip(x, y, z, size, r, g, b, a, ordering)
    local blip = createBlip(x, y, z, 0, size, r, g, b, a, ordering, BLIP_VISIBLE_DISTANCE)
    if isElement(blip) then
        debugBlips[#debugBlips + 1] = blip
        return true
    end
    return false
end

local function appendClosestIndividuals(candidates, px, py, maxToAdd)
    if maxToAdd <= 0 or #candidates == 0 then
        return 0
    end

    local ranked = {}
    for i = 1, #candidates do
        local p = candidates[i]
        if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" and type(p.z) == "number" then
            local dx = p.x - px
            local dy = p.y - py
            ranked[#ranked + 1] = { point = p, distSq = dx * dx + dy * dy }
        end
    end

    table.sort(ranked, function(a, b)
        return a.distSq < b.distSq
    end)

    local added = 0
    for i = 1, #ranked do
        if added >= maxToAdd then
            break
        end
        local p = ranked[i].point
        if createDebugBlip(
            p.x, p.y, p.z,
            1,
            INDIVIDUAL_COLOR.r, INDIVIDUAL_COLOR.g, INDIVIDUAL_COLOR.b, INDIVIDUAL_COLOR.a,
            INDIVIDUAL_ORDERING
        ) then
            added = added + 1
        end
    end
    return added
end

local function showDebugBlips()
    clearDebugBlips()

    local allLocations = getAllLocations and getAllLocations() or nil
    if not allLocations or #allLocations == 0 then
        outputChatBox("[CTG Debug] No saved locations loaded yet.", 255, 200, 80)
        return false
    end

    local multiClusters, singletons = clusterLocations(allLocations, CLUSTER_RADIUS)

    table.sort(multiClusters, function(a, b)
        return a.count > b.count
    end)

    local maxCount = (#multiClusters > 0) and multiClusters[1].count or 1
    local clusterCount = 0

    -- Step A: Render largest clusters first up to MAX_DEBUG_BLIPS
    for i = 1, #multiClusters do
        if #debugBlips >= MAX_DEBUG_BLIPS then
            break
        end
        local c = multiClusters[i]
        local cx = c.sumX / c.count
        local cy = c.sumY / c.count
        local cz = c.sumZ / c.count
        local r, g, b, a, size, ordering = getClusterVisuals(c.count, maxCount)
        if createDebugBlip(cx, cy, cz, size, r, g, b, a, ordering) then
            clusterCount = clusterCount + 1
        end
    end

    -- Step B: Fill remaining budget with closest individual locations to the player
    local individualCount = 0
    local remaining = MAX_DEBUG_BLIPS - #debugBlips
    if remaining > 0 then
        local px, py = getElementPosition(localPlayer)
        individualCount = individualCount + appendClosestIndividuals(singletons, px, py, remaining)
        remaining = MAX_DEBUG_BLIPS - #debugBlips

        if remaining > 0 then
            local singletonSet = {}
            for i = 1, #singletons do
                singletonSet[singletons[i]] = true
            end

            local extraCandidates = {}
            for i = 1, #allLocations do
                local p = allLocations[i]
                if not singletonSet[p] then
                    extraCandidates[#extraCandidates + 1] = p
                end
            end

            individualCount = individualCount + appendClosestIndividuals(extraCandidates, px, py, remaining)
        end
    end

    outputChatBox(
        string.format(
            "[CTG Debug] Location blips ON: %d clusters, %d individual (%d/%d budget, %d saved, r=%.0fm).",
            clusterCount, individualCount, #debugBlips, MAX_DEBUG_BLIPS, #allLocations, CLUSTER_RADIUS
        ),
        120, 220, 255
    )
    return true
end

local function toggleDebugLocationBlips()
    isVisible = not isVisible
    if isVisible then
        if not showDebugBlips() then
            isVisible = false
        end
    else
        clearDebugBlips()
        outputChatBox("[CTG Debug] Location blips OFF.", 180, 180, 180)
    end
end

addEventHandler("onClientResourceStart", resourceRoot, function()
    unbindKey(TOGGLE_KEY, "down", toggleDebugLocationBlips)
    bindKey(TOGGLE_KEY, "down", toggleDebugLocationBlips)
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    clearDebugBlips()
    unbindKey(TOGGLE_KEY, "down", toggleDebugLocationBlips)
    isVisible = false
end)
