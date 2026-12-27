function setGoldStealMode(mode)
    if mode ~= STEAL_MODE_ALWAYS and mode ~= STEAL_MODE_MOMENTUM then
        return false
    end
    setElementData(resourceRoot, getGoldStealModeDataKey(), mode)
    return true
end

addEventHandler("onResourceStart", resourceRoot, function()
    setGoldStealMode(STEAL_MODE_ALWAYS)
end)
