-- AbilityComponent: unlocked ability set, fixed hotbar positions, and cooldowns.
-- The factory returns fresh pure component data for prototypes and tests.
local function createAbilityComponent()
    return {
        abilities = {basic_attack = true, search = true},
        cooldowns = {},
        charges = {},
        hotbar = {"basic_attack", "search"},
        skillPoints = 0,
    }
end

local component = createAbilityComponent()
component.create = createAbilityComponent
return component