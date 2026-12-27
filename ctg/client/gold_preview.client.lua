local isPreviewActive = false
local previewStartTick = 0
local previewDurationMs = 8000
local targetX = 0
local targetY = 0
local targetZ = 0

local updateGoldPreviewCamera

local function stopGoldPreview()
    if not isPreviewActive then return end

    removeEventHandler("onClientPreRender", root, updateGoldPreviewCamera)
    isPreviewActive = false
    setCameraTarget(localPlayer)
end

updateGoldPreviewCamera = function()
    if not isPreviewActive then return end

    local elapsed = math.max(0, getTickCount() - previewStartTick)
    local progress = math.min(elapsed / previewDurationMs, 1.0)

    -- Match the Matrix Freeze orbit motion for one full 360-degree lap
    local angle = progress * math.pi * 2

    local startDist = 12
    local endDist = 20
    local camDist = startDist + (endDist - startDist) * progress

    local startHeight = 3
    local endHeight = 15
    local camHeight = startHeight + (endHeight - startHeight) * progress

    local cx = targetX + math.cos(angle) * camDist
    local cy = targetY + math.sin(angle) * camDist
    local cz = targetZ + camHeight

    setCameraMatrix(cx, cy, cz, targetX, targetY, targetZ)

    if progress >= 1.0 then
        stopGoldPreview()
    end
end

addEventHandler("onClientGoldPreviewStart", resourceRoot, function(gx, gy, gz, durationMs, elapsedMs)
    local x = tonumber(gx)
    local y = tonumber(gy)
    local z = tonumber(gz)
    if not x or not y or not z then
        return
    end

    stopGoldPreview()

    targetX = x
    targetY = y
    targetZ = z + 1.5 -- Matches gold bar object height in createGold()
    previewDurationMs = math.max(100, tonumber(durationMs) or 8000)
    previewStartTick = getTickCount() - math.max(0, tonumber(elapsedMs) or 0)
    isPreviewActive = true

    addEventHandler("onClientPreRender", root, updateGoldPreviewCamera)
    updateGoldPreviewCamera()
end)

addEventHandler("onClientGoldPreviewStop", resourceRoot, function()
    stopGoldPreview()
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    stopGoldPreview()
    fadeCamera(true, 0)
end)
