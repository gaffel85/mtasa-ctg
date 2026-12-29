PLAYER_TODDLER_TARGET_DATA_KEY = "toddlerFollowTarget"
TODDLER_FOLLOW_DELAY_MS = 2000
TODDLER_FOLLOW_MIN_DISTANCE_M = 5.0
TODDLER_FOLLOW_SAMPLE_INTERVAL_MS = 50

function getPlayerToddlerTargetDataKey()
    return PLAYER_TODDLER_TARGET_DATA_KEY
end

function getPlayerToddlerTarget(player)
    if not isElement(player) then
        return false
    end

    local target = getElementData(player, PLAYER_TODDLER_TARGET_DATA_KEY)
    if isElement(target) and getElementType(target) == "player" and target ~= player then
        return target
    end

    return false
end

function isPlayerToddlerFollowing(player)
    return getPlayerToddlerTarget(player) ~= false
end

function isToddlerFollowCollisionPair(playerA, playerB)
    if not isElement(playerA) or not isElement(playerB) or playerA == playerB then
        return false
    end

    return getPlayerToddlerTarget(playerA) == playerB or getPlayerToddlerTarget(playerB) == playerA
end
