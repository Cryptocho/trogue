-- AbilityComponent: unlocked ability set, fixed hotbar positions, and cooldowns.
-- The factory returns fresh pure component data for prototypes and tests.
local function createAbilityComponent()
    return {
        abilities = {
            basic_attack = true,
            gs_step_slash = true,
        },
        cooldowns = {},
        hotbar = {
            "basic_attack",
            "gs_step_slash",
            "gs_heavy_cleave",
            "gs_stance",
            "gs_wolf_leap",
        },
    }
end

local component = createAbilityComponent()
component.create = createAbilityComponent
return component