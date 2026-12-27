local screenWidth, screenHeight = guiGetScreenSize()
local isCountdownActive = false
local countdownStartTick = 0
local countdownDurationMs = 3000
local goDisplayMs = 800
local lastStep = nil
local renderAttached = false

local function stopCountdownHud()
    isCountdownActive = false
    lastStep = nil
    if renderAttached then
        removeEventHandler("onClientHUDRender", root, renderRoundCountdown)
        renderAttached = false
    end
end

function renderRoundCountdown()
    if not isCountdownActive then
        stopCountdownHud()
        return
    end

    local elapsed = getTickCount() - countdownStartTick
    if elapsed >= countdownDurationMs + goDisplayMs then
        stopCountdownHud()
        return
    end

    local text
    local stepProgress
    local color

    if elapsed < countdownDurationMs then
        local remainingMs = countdownDurationMs - elapsed
        local step = math.ceil(remainingMs / 1000)
        text = tostring(step)
        stepProgress = ((elapsed % 1000) / 1000)
        if step ~= lastStep then
            lastStep = step
        end
        if step == 1 then
            color = { 255, 180, 60 }
        else
            color = { 255, 255, 255 }
        end
    else
        text = "GO!"
        stepProgress = (elapsed - countdownDurationMs) / goDisplayMs
        color = { 88, 255, 120 }
    end

    local pulseScale = 5.0 - (stepProgress * 1.4)
    local alpha = math.max(0, math.min(255, math.floor(255 * (1.0 - stepProgress * 0.35))))
    if text == "GO!" then
        pulseScale = 5.4 - (stepProgress * 0.8)
        alpha = math.max(0, math.min(255, math.floor(255 * (1.0 - stepProgress))))
    end

    local shadowAlpha = math.floor(alpha * 0.85)
    local top = screenHeight * 0.2
    local bottom = screenHeight * 0.6

    dxDrawText(text, 4, top + 4, screenWidth + 4, bottom + 4, tocolor(0, 0, 0, shadowAlpha), pulseScale, "bankgothic", "center", "center", false, false, true, false)
    dxDrawText(text, 0, top, screenWidth, bottom, tocolor(color[1], color[2], color[3], alpha), pulseScale, "bankgothic", "center", "center", false, false, true, false)
end

addEventHandler("onClientRoundCountdownStart", resourceRoot, function(durationSeconds)
    local seconds = tonumber(durationSeconds) or 3
    if seconds <= 0 then
        stopCountdownHud()
        return
    end

    countdownStartTick = getTickCount()
    countdownDurationMs = seconds * 1000
    lastStep = nil
    isCountdownActive = true

    if not renderAttached then
        addEventHandler("onClientHUDRender", root, renderRoundCountdown)
        renderAttached = true
    end
end)

addEventHandler("onClientRoundCountdownStop", resourceRoot, function()
    stopCountdownHud()
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    stopCountdownHud()
end)
