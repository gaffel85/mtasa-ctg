local STEAL_MODE_DATA_KEY = "GOLD_STEAL_MODE"

STEAL_MODE_ALWAYS = "always"
STEAL_MODE_MOMENTUM = "momentum"

function getGoldStealModeDataKey()
    return STEAL_MODE_DATA_KEY
end

function getGoldStealMode()
    local mode = getElementData(resourceRoot, STEAL_MODE_DATA_KEY)
    if mode == STEAL_MODE_MOMENTUM then
        return STEAL_MODE_MOMENTUM
    end
    return STEAL_MODE_ALWAYS
end

function isMomentumStealMode()
    return getGoldStealMode() == STEAL_MODE_MOMENTUM
end

function isAlwaysStealMode()
    return getGoldStealMode() == STEAL_MODE_ALWAYS
end

function getGoldStealModeLabel(mode)
    if mode == STEAL_MODE_MOMENTUM then
        return "Momentum-Based"
    end
    return "Always Steal (Cooldown)"
end
