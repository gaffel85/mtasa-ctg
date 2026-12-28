local PLAYER_HEAD_START_DATA_KEY = "headStartPercent"

function getPlayerHeadStartDataKey()
    return PLAYER_HEAD_START_DATA_KEY
end

function clampHeadStartPercent(value)
    local num = tonumber(value)
    if not num or num ~= num then
        return 0
    end
    local rounded = math.floor(num + 0.5)
    if rounded < 0 then
        return 0
    end
    if rounded > 100 then
        return 100
    end
    return rounded
end

function getPlayerHeadStartPercent(player)
    if not isElement(player) then
        return 0
    end
    return clampHeadStartPercent(getElementData(player, PLAYER_HEAD_START_DATA_KEY))
end
