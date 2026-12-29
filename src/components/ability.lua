-- AbilityComponent: unlocked ability set, fixed hotbar positions, and cooldowns.
-- The factory returns fresh pure component data for prototypes and tests.
local SkillTrees = require("src.data.skill_trees")

local function createAbilityComponent()
    local abilities = {
        basic_attack = true,
        gs_step_slash = true,
        dg_ambush = true,
        search = true,
    }
    return {
        abilities = abilities,
        cooldowns = {},
        charges = {},
        hotbar = SkillTrees.hotbar("greatsword", abilities),
        skillPoints = 0,
    }
end

local component = createAbilityComponent()
component.create = createAbilityComponent
return component