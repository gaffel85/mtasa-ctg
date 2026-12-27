local PLAYER_INVULNERABLE_DATA_KEY = "isInvulnerable"

function getPlayerInvulnerableDataKey()
    return PLAYER_INVULNERABLE_DATA_KEY
end

function isPlayerInvulnerable(player)
    return isElement(player) and getElementData(player, PLAYER_INVULNERABLE_DATA_KEY) == true
end

function isVehicleUpsideDown(vehicle)
    if not isElement(vehicle) then
        return false
    end
    local rx, ry = getElementRotation(vehicle)
    return (rx > 90 and rx < 270) or (ry > 90 and ry < 270)
end
