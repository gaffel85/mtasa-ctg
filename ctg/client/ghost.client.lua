local ghosts = {}
local defaultAlpha = 150
local cameraClipDisabled = false
local previousVehicleClip = true

local function updateGhostCameraClip()
    local hasGhost = next(ghosts) ~= nil
    if hasGhost and not cameraClipDisabled then
        local objectsClip, vehiclesClip = getCameraClip()
        previousVehicleClip = vehiclesClip
        setCameraClip(objectsClip, false)
        cameraClipDisabled = true
    elseif not hasGhost and cameraClipDisabled then
        local objectsClip = getCameraClip()
        setCameraClip(objectsClip, previousVehicleClip)
        cameraClipDisabled = false
    end
end

function setPlayerAsGhost(player, isGhost, invisible)
    if isGhost then
        ghosts[player] = { invisible = invisible }
    else
        ghosts[player] = nil
    end
    updateGhostCameraClip()
end

function isPlayerGhost(player)
    return ghosts[player] ~= nil
end

function isInvisibleGhost(player)
    return ghosts[player] and ghosts[player].invisible
end

function makeMeGhostForMyself(player, vehicle)
    if not isElement(player) or not isElement(vehicle) then return end
    setElementAlpha( vehicle, defaultAlpha )
    setElementAlpha( player, defaultAlpha )
    
    for i, otherPlayer in ipairs(getElementsByType("player")) do
        if otherPlayer ~= player then
            local otherVehicle = getPedOccupiedVehicle( otherPlayer )
            if isElement(otherVehicle) then
                setElementCollidableWith( vehicle, otherVehicle , false)
            end
        end
    end
end

function makeOtherPlayerGhostForMe(player, vehicle, invisible)
    if not isElement(player) or not isElement(vehicle) then return end
    local alpha = defaultAlpha
    if (invisible) then
        alpha = 0
    end
    setElementAlpha( vehicle, alpha )
    setElementAlpha( player, alpha )
    if (invisible) then
        setVehicleOverrideLights ( vehicle, 1 ) 
	    setPlayerNametagShowing ( player, false )
    end

    local otherVehicle = getPedOccupiedVehicle( getLocalPlayer() )
    if isElement(otherVehicle) then
        setElementCollidableWith( vehicle, otherVehicle , false)
    end
end

function onMakeGhostFromServer(player, invisible)
    if isPlayerGhost(player) then
        return
    end

    setPlayerAsGhost(player, true, invisible)
    local vehicle = getPedOccupiedVehicle( player )
    if ( getLocalPlayer() == player ) then
        makeMeGhostForMyself(player, vehicle)
    else 
        makeOtherPlayerGhostForMe(player, vehicle, invisible)
    end	
end
addEventHandler("makeGhostFromServer", getRootElement(), onMakeGhostFromServer)

function unmakeMeGhostForMyself(player, vehicle)
    if not isElement(player) or not isElement(vehicle) then return end
    setElementAlpha( vehicle, 255 )
    setElementAlpha( player, 255 )
    setVehicleOverrideLights ( vehicle, 0 ) 
	setPlayerNametagShowing ( player, true )
    
    for i, otherPlayer in ipairs(getElementsByType("player")) do
        if not isPlayerGhost(otherPlayer) and not isToddlerFollowCollisionPair(player, otherPlayer) then
            local otherVehicle = getPedOccupiedVehicle( otherPlayer )
            if isElement(otherVehicle) then
                setElementCollidableWith( vehicle, otherVehicle , true)
            end
        end
    end
end

function unmakeOtherPlayerGhostForMe(player, vehicle)
    if not isElement(player) or not isElement(vehicle) then return end
    setElementAlpha( vehicle, 255 )
    setElementAlpha( player, 255 )

    local otherVehicle = getPedOccupiedVehicle( getLocalPlayer() )
    if isElement(otherVehicle) and not isToddlerFollowCollisionPair(player, getLocalPlayer()) then
        setElementCollidableWith( vehicle, otherVehicle , true)
    end
end

function onUnmakeGhostFromServer(player)
    if not isPlayerGhost(player) then
        return
    end

    setPlayerAsGhost(player, false, false)
    local vehicle = getPedOccupiedVehicle( player )
    if ( getLocalPlayer() == player ) then
        unmakeMeGhostForMyself(player, vehicle)
    else 
        unmakeOtherPlayerGhostForMe(player, vehicle)
    end	
end
addEventHandler("unmakeGhostFromServer", getRootElement(), onUnmakeGhostFromServer)

addEventHandler("onClientVehicleEnter", getRootElement(),
    function(thePlayer, seat)
        --outputChatBox("Someone entered the vehicle")
        if thePlayer == getLocalPlayer() then
            --outputChatBox("You entered the vehicle")
            if isPlayerGhost(thePlayer) then
                makeMeGhostForMyself(thePlayer, source)
            end
        else 
            --outputChatBox("Someone else entered the vehicle")
            -- loop over all ghosts and apply
            if (isPlayerGhost(thePlayer)) then
                makeOtherPlayerGhostForMe(thePlayer, source, isInvisibleGhost(thePlayer))
            end
        end 
    end
)

addEventHandler("onClientPlayerQuit", getRootElement(), function()
    if ghosts[source] ~= nil then
        setPlayerAsGhost(source, false, false)
    end
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    ghosts = {}
    updateGhostCameraClip()
end)