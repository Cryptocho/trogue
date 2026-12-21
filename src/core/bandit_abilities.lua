-- Bandit camp enemy abilities (doc/Story/story.md): melee strikes for the
-- foot soldiers and a shortbow shot for the archers. Damage resolves through
-- RuleEngine effects using the wielder's resolved weapon; these definitions
-- only describe range, targeting and AI intent.
local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local Coordinates = require("src.core.coordinates")

local BanditAbilities = {}

local function makeRange(minRange, maxRange)
    return function(sx, sy, tx, ty, mapW, mapH)
        local distance = Coordinates.chebyshevDistance(sx, sy, tx, ty)
        if distance < minRange or distance > maxRange
            or tx < 1 or ty < 1 or tx > mapW or ty > mapH then
            return {}
        end
        return {{x = tx, y = ty}}
    end
end

local function singleTargetArea(_, _, tx, ty, mapW, mapH)
    if tx < 1 or ty < 1 or tx > mapW or ty > mapH then return {} end
    return {{x = tx, y = ty}}
end

local function ability(definition, priority, minRange, maxRange, actionType)
    local result = AbilityDef.create(definition)
    result.aiPriority = priority
    result.aiMinRange = minRange
    result.aiMaxRange = maxRange
    result.actionType = actionType
    return result
end

local strikeDamage = EffectDef.create({
    id = "bandit_strike_damage",
    name = "匪徒攻击",
    description = "造成相当于武器伤害的物理伤害。",
    type = EffectDef.Type.DAMAGE,
    valueFormula = {basePercent = 1.0},
    damageType = EffectDef.DamageType.PHYSICAL,
})

local arrowDamage = EffectDef.create({
    id = "bandit_arrow_damage",
    name = "弓箭射击",
    description = "造成相当于短弓伤害的物理伤害。",
    type = EffectDef.Type.DAMAGE,
    valueFormula = {basePercent = 1.0},
    damageType = EffectDef.DamageType.PHYSICAL,
})

local strike = ability({
    id = "bandit_strike",
    name = "匪徒攻击",
    description = "攻击相邻目标，造成 100% 武器伤害。",
    mode = AbilityDef.Mode.ACTIVATED,
    cooldown = 0,
    cost = {},
    targetType = AbilityDef.TargetType.SINGLE,
    range = 1,
    minRange = 1,
    maxRange = 1,
    effects = {"bandit_strike_damage"},
    tags = {"attack", "melee"},
    requiresLineOfSight = true,
    rangeFunc = makeRange(1, 1),
    effectAreaFunc = singleTargetArea,
}, 1, 1, 1, "melee")

local bowShot = ability({
    id = "bandit_bow_shot",
    name = "放箭",
    description = "向 2 至 5 格内视线可见的目标射出一箭，造成 100% 武器伤害。",
    mode = AbilityDef.Mode.ACTIVATED,
    cooldown = 1,
    cost = {},
    targetType = AbilityDef.TargetType.SINGLE,
    range = 5,
    minRange = 2,
    maxRange = 5,
    effects = {"bandit_arrow_damage"},
    tags = {"attack", "ranged", "bow"},
    requiresLineOfSight = true,
    rangeFunc = makeRange(2, 5),
    effectAreaFunc = singleTargetArea,
}, 2, 2, 5, "ability")

local abilityDefinitions = {
    bandit_strike = strike,
    bandit_bow_shot = bowShot,
}
local effectDefinitions = {
    bandit_strike_damage = strikeDamage,
    bandit_arrow_damage = arrowDamage,
}

function BanditAbilities.register(engine)
    assert(engine and engine.abilities and engine.effects,
        "RuleEngine must expose abilities and effects")
    for id, definition in pairs(abilityDefinitions) do
        engine.abilities[id] = definition
    end
    for id, definition in pairs(effectDefinitions) do
        engine.effects[id] = definition
    end
    return {abilities = abilityDefinitions, effects = effectDefinitions}
end

BanditAbilities.abilityDefinitions = abilityDefinitions
BanditAbilities.effectDefinitions = effectDefinitions

return BanditAbilities
