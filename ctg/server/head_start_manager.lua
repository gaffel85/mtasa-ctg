local headStartPercents = {}
local headStartAccumulators = {}

function setPlayerHeadStartPercent(player, percent)
    if not isElement(player) or getElementType(player) ~= "player" then
        return false, 0
    end

    local clamped = clampHeadStartPercent(percent)
    headStartPercents[player] = clamped
    headStartAccumulators[player] = 0
    setElementData(player, getPlayerHeadStartDataKey(), clamped)
    outputDebugString(string.format("[HEADSTART] Set %s percent=%d (raw=%s), accumulator reset to 0", getPlayerName(player), clamped, tostring(percent)))
    return true, clamped
end

function consumePlayerHeadStartForRound(player)
    if not isElement(player) or getElementType(player) ~= "player" then
        outputDebugString("[HEADSTART] consume skipped: invalid player element")
        return false
    end

    local name = getPlayerName(player)
    local percent = headStartPercents[player] or 0
    if percent <= 0 then
        outputDebugString(string.format("[HEADSTART] %s: percent=%d -> false", name, percent))
        return false
    end
    if percent >= 100 then
        outputDebugString(string.format("[HEADSTART] %s: percent=%d -> true", name, percent))
        return true
    end

    local prevAcc = headStartAccumulators[player] or 0
    local acc = prevAcc + percent
    if acc >= 100 then
        headStartAccumulators[player] = acc - 100
        outputDebugString(string.format("[HEADSTART] %s: percent=%d acc %d->%d (triggered, rem=%d) -> true", name, percent, prevAcc, acc, headStartAccumulators[player]))
        return true
    end

    headStartAccumulators[player] = acc
    outputDebugString(string.format("[HEADSTART] %s: percent=%d acc %d->%d -> false", name, percent, prevAcc, acc))
    return false
end

function findHeadStartLocation(sx, sy, sz, gx, gy, gz)
    local dx = gx - sx
    local dy = gy - sy
    local totalDist = getDistanceBetweenPoints2D(sx, sy, gx, gy)
    if not totalDist or totalDist <= 0 then
        outputDebugString(string.format("[HEADSTART] findHeadStartLocation: invalid totalDist=%s (start=%.1f,%.1f gold=%.1f,%.1f)", tostring(totalDist), sx or 0, sy or 0, gx or 0, gy or 0))
        return nil
    end

    local consts = getConst and getConst() or nil
    local minRatio = (consts and consts.headStartMinGoldDistanceRatio) or 0.50
    local maxRatio = (consts and consts.headStartMaxGoldDistanceRatio) or 0.75
    local corridorRatio = (consts and consts.headStartCorridorWidthRatio) or 0.35
    local minGoldDist = totalDist * minRatio
    local maxGoldDist = totalDist * maxRatio
    local maxCorridorDist = totalDist * corridorRatio
    local lenSq = dx * dx + dy * dy

    if not getLocations then
        outputDebugString("[HEADSTART] findHeadStartLocation: getLocations is nil!")
        return nil
    end

    local candidates = getLocations(gx, gy, gz, maxGoldDist)
    if not candidates or #candidates == 0 then
        outputDebugString(string.format("[HEADSTART] findHeadStartLocation: 0 raw candidates in radius %.1f around gold (%.1f,%.1f,%.1f), totalDist=%.1f", maxGoldDist, gx, gy, gz, totalDist))
        return nil
    end

    local invalidLocCount = 0
    local outsideTCount = 0
    local tooFarCount = 0
    local tooCloseCount = 0
    local corridorCandidates = {}
    local otherCandidates = {}

    for _, loc in ipairs(candidates) do
        if type(loc) == "table" and tonumber(loc.x) and tonumber(loc.y) and tonumber(loc.z) then
            local lx, ly = loc.x, loc.y
            local t = ((lx - sx) * dx + (ly - sy) * dy) / lenSq
            if t > 0 and t < 1 then
                local distToGold = getDistanceBetweenPoints2D(lx, ly, gx, gy)
                if distToGold < minGoldDist then
                    tooCloseCount = tooCloseCount + 1
                elseif distToGold < maxGoldDist then
                    local perpDist = math.abs((lx - sx) * (-dy) + (ly - sy) * dx) / totalDist
                    if perpDist <= maxCorridorDist then
                        table.insert(corridorCandidates, loc)
                    else
                        table.insert(otherCandidates, loc)
                    end
                else
                    tooFarCount = tooFarCount + 1
                end
            else
                outsideTCount = outsideTCount + 1
            end
        else
            invalidLocCount = invalidLocCount + 1
        end
    end

    outputDebugString(string.format(
        "[HEADSTART] findHeadStartLocation: start=(%.1f,%.1f,%.1f) gold=(%.1f,%.1f,%.1f) totalDist=%.1f goldDistRange=[%.1f(%.2f), %.1f(%.2f)) maxCorridor=%.1f(%.2f) | raw=%d invalid=%d outsideT=%d tooClose=%d tooFar=%d corridor=%d other=%d",
        sx, sy, sz, gx, gy, gz, totalDist, minGoldDist, minRatio, maxGoldDist, maxRatio, maxCorridorDist, corridorRatio,
        #candidates, invalidLocCount, outsideTCount, tooCloseCount, tooFarCount, #corridorCandidates, #otherCandidates
    ))

    local poolName = (#corridorCandidates > 0) and "corridor" or "other"
    local pool = (#corridorCandidates > 0) and corridorCandidates or otherCandidates
    if #pool == 0 then
        outputDebugString("[HEADSTART] findHeadStartLocation: no qualifying candidates -> nil")
        return nil
    end

    if getRotatedLocationsOrOther then
        local rotated = getRotatedLocationsOrOther(pool, 1, true)
        if rotated and #rotated > 0 then
            local chosen = rotated[1]
            local dGold = getDistanceBetweenPoints2D(chosen.x, chosen.y, gx, gy)
            outputDebugString(string.format("[HEADSTART] Selected (rotated, pool=%s) pos=(%.1f,%.1f,%.1f) distToGold=%.1f (%.2f of total)", poolName, chosen.x, chosen.y, chosen.z, dGold, dGold / totalDist))
            return chosen
        end
    end

    local chosen = pool[math.random(1, #pool)]
    local dGold = getDistanceBetweenPoints2D(chosen.x, chosen.y, gx, gy)
    outputDebugString(string.format("[HEADSTART] Selected (random, pool=%s) pos=(%.1f,%.1f,%.1f) distToGold=%.1f (%.2f of total)", poolName, chosen.x, chosen.y, chosen.z, dGold, dGold / totalDist))
    return chosen
end

addEventHandler("onPlayerJoin", root, function()
    headStartPercents[source] = nil
    headStartAccumulators[source] = nil
    setElementData(source, getPlayerHeadStartDataKey(), 0)
end)

addEventHandler("onPlayerQuit", root, function()
    headStartPercents[source] = nil
    headStartAccumulators[source] = nil
end)

addEventHandler("onResourceStop", resourceRoot, function()
    for player in pairs(headStartPercents) do
        if isElement(player) then
            setElementData(player, getPlayerHeadStartDataKey(), 0)
        end
    end
    headStartPercents = {}
    headStartAccumulators = {}
end)
