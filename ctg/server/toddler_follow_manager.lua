local toddlerTargets = {}

function setPlayerToddlerTarget(toddlerPlayer, targetPlayer)
    if not isElement(toddlerPlayer) or getElementType(toddlerPlayer) ~= "player" then
        return false, "invalid_toddler"
    end

    if targetPlayer == nil or targetPlayer == false then
        toddlerTargets[toddlerPlayer] = nil
        setElementData(toddlerPlayer, PLAYER_TODDLER_TARGET_DATA_KEY, false)
        return true, false
    end

    if not isElement(targetPlayer) or getElementType(targetPlayer) ~= "player" then
        return false, "invalid_target"
    end

    if targetPlayer == toddlerPlayer then
        return false, "self_follow"
    end

    toddlerTargets[toddlerPlayer] = targetPlayer
    setElementData(toddlerPlayer, PLAYER_TODDLER_TARGET_DATA_KEY, targetPlayer)
    return true, targetPlayer
end

addEventHandler("onPlayerJoin", root, function()
    setElementData(source, PLAYER_TODDLER_TARGET_DATA_KEY, false)
end)

addEventHandler("onPlayerQuit", root, function()
    local quittingPlayer = source
    toddlerTargets[quittingPlayer] = nil

    local affectedToddlers = {}
    for toddler, target in pairs(toddlerTargets) do
        if target == quittingPlayer then
            table.insert(affectedToddlers, toddler)
        end
    end

    for _, toddler in ipairs(affectedToddlers) do
        if isElement(toddler) then
            setPlayerToddlerTarget(toddler, false)
            outputChatBox("#FFD700[CTG] #FFFFFFToddler mode disabled because your followed player left.", toddler, 255, 255, 255, true)
        else
            toddlerTargets[toddler] = nil
        end
    end
end)

addEventHandler("onResourceStop", resourceRoot, function()
    toddlerTargets = {}
    for _, player in ipairs(getElementsByType("player")) do
        if isElement(player) then
            setElementData(player, PLAYER_TODDLER_TARGET_DATA_KEY, false)
        end
    end
end)
