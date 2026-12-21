-- Ordered weapon skill trees. The graph is data-only; progression owns the
-- unlock rules while equipment asks hotbar() for the active weapon's slots.
local Trees = {
    greatsword = {
        "gs_step_slash",
        "gs_heavy_cleave",
        "gs_brutal_training",
        "gs_edge",
        "gs_stance",
        "gs_lunge",
        "gs_wolf_leap",
        "gs_oath",
        "gs_unstoppable",
        "gs_wolf_slash",
        "gs_heavy_lunge",
        "gs_grip",
    },
    dagger = {
        "dg_mastery",
        "dg_ambush",
        "dg_weakness",
        "dg_bloodlust",
        "dg_step",
        "dg_stance",
        "dg_parry",
        "dg_escape",
        "dg_hunt",
        "dg_footwork",
    },
    requires = {
        gs_step_slash = {},
        gs_heavy_cleave = {},
        gs_brutal_training = {},
        gs_edge = {"gs_step_slash", "gs_heavy_cleave"},
        gs_stance = {"gs_heavy_cleave", "gs_brutal_training"},
        gs_lunge = {"gs_edge"},
        gs_wolf_leap = {"gs_edge"},
        gs_oath = {"gs_stance"},
        gs_unstoppable = {"gs_stance"},
        gs_wolf_slash = {"gs_lunge", "gs_wolf_leap"},
        gs_heavy_lunge = {"gs_lunge", "gs_oath"},
        gs_grip = {"gs_oath", "gs_unstoppable"},
        dg_mastery = {},
        dg_ambush = {},
        dg_weakness = {"dg_mastery"},
        dg_bloodlust = {"dg_mastery", "dg_ambush"},
        dg_step = {"dg_ambush"},
        dg_stance = {"dg_weakness"},
        dg_parry = {"dg_weakness", "dg_bloodlust"},
        dg_escape = {"dg_stance"},
        dg_hunt = {"dg_stance", "dg_parry"},
        dg_footwork = {"dg_step"},
    },
    names = {
        gs_step_slash = "前踏斩",
        gs_heavy_cleave = "狠劈",
        gs_brutal_training = "残酷训练",
        gs_edge = "锐锋之势",
        gs_stance = "大剑架势",
        gs_lunge = "箭步斩",
        gs_wolf_leap = "狼跃",
        gs_oath = "无畏誓言",
        gs_unstoppable = "所向披靡",
        gs_wolf_slash = "狼跃斩",
        gs_heavy_lunge = "箭步重斩",
        gs_grip = "重持",
        dg_mastery = "匕首掌握",
        dg_ambush = "攻其不备",
        dg_weakness = "弱点攻击",
        dg_bloodlust = "嗜血",
        dg_step = "碎步",
        dg_stance = "刺客架势",
        dg_parry = "挡反",
        dg_escape = "转危为安",
        dg_hunt = "狩猎",
        dg_footwork = "刺客步伐",
    },
    hotbars = {
        greatsword = {
            "basic_attack",
            "gs_step_slash",
            "gs_heavy_cleave",
            "gs_stance",
            "gs_wolf_leap",
            "gs_lunge",
            "gs_grip",
        },
        dagger = {
            "basic_attack",
            "dg_ambush",
            "dg_weakness",
            "dg_step",
            "dg_stance",
            "dg_parry",
            "dg_escape",
            "dg_hunt",
        },
    },
    costs = {
        gs_step_slash = 0,
        dg_ambush = 0,
    },
    exclusiveGroups = {
        gs_wolf_slash = "gs_lunge_upgrade",
        gs_heavy_lunge = "gs_lunge_upgrade",
    },
    exclusiveWith = {
        gs_wolf_slash = {"gs_heavy_lunge"},
        gs_heavy_lunge = {"gs_wolf_slash"},
    },
    weaponTrees = {
        greatsword = "greatsword",
        dagger = "dagger",
    },
}

local GS_LUNGE_SLOT = 6

-- Every caller receives a new array so changing the equipped weapon or a
-- learned upgrade cannot mutate the shared templates.
function Trees.hotbar(weaponId, learnedSet)
    local template = Trees.hotbars[Trees.weaponTrees[weaponId] or ""]
    if not template then return nil end

    local hotbar = {}
    for index, abilityId in ipairs(template) do hotbar[index] = abilityId end
    learnedSet = learnedSet or {}

    if weaponId == "greatsword" then
        if learnedSet.gs_wolf_slash then
            hotbar[GS_LUNGE_SLOT] = "gs_wolf_slash"
        elseif learnedSet.gs_heavy_lunge then
            hotbar[GS_LUNGE_SLOT] = "gs_heavy_lunge"
        end
    end
    return hotbar
end

return Trees
