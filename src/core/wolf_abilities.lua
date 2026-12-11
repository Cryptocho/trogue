-- Mad Blue Wolf ability definitions and RuleEngine hooks.
-- All damage is resolved by RuleEngine effects; hooks only validate, move, and proc buffs.

local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local Coordinates = require("src.core.coordinates")

local WolfAbilities = {}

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

local clawDamage = EffectDef.create({
    id = "wolf_claw_damage",
    name = "狼爪伤害",
    description = "造成相当于武器伤害的物理伤害。",
    type = EffectDef.Type.DAMAGE,
    valueFormula = {basePercent = 1.0},
    damageType = EffectDef.DamageType.PHYSICAL,
})

local pounceDamage = EffectDef.create({
    id = "wolf_pounce_damage",
    name = "狼突伤害",
    description = "造成相当于 110% 武器伤害的物理伤害。",
    type = EffectDef.Type.DAMAGE,
    valueFormula = {basePercent = 1.1},
    damageType = EffectDef.DamageType.PHYSICAL,
})

local claw = ability({
    id = "wolf_claw",
    name = "爪击",
    description = "攻击相邻目标，造成 100% 武器伤害；命中后有 25% 几率造成 3 回合流血。",
    mode = AbilityDef.Mode.ACTIVATED,
    cooldown = 0,
    cost = {},
    targetType = AbilityDef.TargetType.SINGLE,
    range = 1,
    minRange = 1,
    maxRange = 1,
    effects = {"wolf_claw_damage"},
    tags = {"attack", "melee", "boss", "wolf"},
    requiresLineOfSight = true,
    requiresHostileTarget = true,
    attackMetadata = {
        damageFormula = {basePercent = 1.0},
        bleedChance = {base = 0.25},
        bleedDuration = 3,
    },
    rangeFunc = makeRange(1, 1),
    effectAreaFunc = singleTargetArea,
}, 1, 1, 1, "melee")
claw.noWeaponHitProcs = true

local pounce = ability({
    id = "wolf_pounce",
    name = "狼突",
    description = "向 2 至 3 格内的目标跃击，造成 110% 武器伤害；命中后有 38% 几率造成 3 回合流血。",
    mode = AbilityDef.Mode.ACTIVATED,
    cooldown = 3,
    cost = {},
    targetType = AbilityDef.TargetType.SINGLE,
    range = 3,
    minRange = 2,
    maxRange = 3,
    effects = {"wolf_pounce_damage"},
    tags = {"attack", "melee", "movement", "boss", "wolf"},
    requiresLineOfSight = true,
    requiresHostileTarget = true,
    attackMetadata = {
        damageFormula = {basePercent = 1.1},
        bleedChance = {base = 0.38},
        bleedDuration = 3,
    },
    rangeFunc = makeRange(2, 3),
    effectAreaFunc = singleTargetArea,
}, 2, 2, 3, "melee")
pounce.noWeaponHitProcs = true

local howl = ability({
    id = "wolf_howl",
    name = "撕心尖嚎",
    description = "对视线内 7 格范围的目标施加 3 回合困惑的几率为 70%；目标已困惑时，另有 50% 几率晕眩 1 回合。",
    mode = AbilityDef.Mode.ACTIVATED,
    cooldown = 4,
    cost = {},
    targetType = AbilityDef.TargetType.SINGLE,
    range = 7,
    minRange = 1,
    maxRange = 7,
    effects = {},
    tags = {"boss", "wolf", "sound"},
    requiresLineOfSight = true,
    requiresHostileTarget = true,
    rangeFunc = makeRange(1, 7),
    effectAreaFunc = singleTargetArea,
}, 3, 1, 7, "ability")

local abilityDefinitions = {
    wolf_claw = claw,
    wolf_pounce = pounce,
    wolf_howl = howl,
}
local effectDefinitions = {
    wolf_claw_damage = clawDamage,
    wolf_pounce_damage = pounceDamage,
}

local statSpec = {
    displayName = "狂怒蓝狼（The Mad Blue Wolf）",
    maxHp = 150,
    maxEnergy = 80,
    weaponId = "wolf_fangs",
    weaponDamage = 13,
    weaponBleedChance = 0.25,
    weaponCritChance = 0.10,
    defense = 3,
    experience = 150,
    fieldOfView = 7,
}

local function component(world, entityId, componentName)
    if world and world.getComponent then return world:getComponent(entityId, componentName) end
    local storage = world and world.components and world.components[componentName]
    return storage and storage[entityId] or nil
end

local function getPosition(world, entityId)
    return component(world, entityId, "Position")
end

local function getRenderer(world)
    if world and world.getSystem then return world:getSystem("MapRenderer") end
    return world and world.systems and world.systems.MapRenderer or nil
end

local function inBounds(renderer, x, y)
    return type(x) == "number" and type(y) == "number"
        and x % 1 == 0 and y % 1 == 0
        and renderer ~= nil and x >= 1 and y >= 1
        and x <= renderer.width and y <= renderer.height
end

local function isSolid(renderer, x, y)
    return renderer and renderer.isSolid and renderer:isSolid(x, y) or false
end

local function hasLOS(renderer, x1, y1, x2, y2)
    return Coordinates.hasLineOfSight(x1, y1, x2, y2, function(x, y)
        return isSolid(renderer, x, y)
    end)
end

local function hostile(world, sourceId, targetId)
    if sourceId == targetId then return false end
    if component(world, sourceId, "Player") then
        return component(world, targetId, "Actor") ~= nil
    end
    return component(world, targetId, "Player") ~= nil
end

local function entitiesAt(world, x, y)
    local spatialHash = world and world.getSpatialHash and world:getSpatialHash()
    if not spatialHash or not spatialHash.getAt then return {} end
    return spatialHash:getAt(x, y) or {}
end

local function sortedHostiles(world, sourceId, x, y)
    local targets = {}
    for _, entityId in ipairs(entitiesAt(world, x, y)) do
        if hostile(world, sourceId, entityId)
            and component(world, entityId, "Position")
            and component(world, entityId, "Stats") then
            targets[#targets + 1] = entityId
        end
    end
    table.sort(targets, function(a, b)
        if type(a) == "number" and type(b) == "number" then return a < b end
        return tostring(a) < tostring(b)
    end)
    return targets
end

local function targetCoordinates(ctx)
    return ctx.targetX, ctx.targetY
end

local function validTarget(engine, ctx, minRange, maxRange)
    local world = engine.world
    local source = ctx.source or ctx.sourceId or ctx.entity
    local sourcePos = getPosition(world, source)
    local tx, ty = targetCoordinates(ctx)
    local renderer = getRenderer(world)
    if not sourcePos or not inBounds(renderer, tx, ty) then
        return false, "Target is outside the map"
    end
    local distance = Coordinates.chebyshevDistance(sourcePos.x, sourcePos.y, tx, ty)
    if distance < minRange or distance > maxRange then
        return false, "Target is out of range"
    end
    if isSolid(renderer, tx, ty) then return false, "Target is blocked" end
    if not hasLOS(renderer, sourcePos.x, sourcePos.y, tx, ty) then
        return false, "Target is not in line of sight"
    end
    if #sortedHostiles(world, source, tx, ty) == 0 then
        return false, "No hostile target there"
    end
    return true
end

local function resolveTarget(engine, ctx)
    local source = ctx.source or ctx.sourceId or ctx.entity
    local tx, ty = targetCoordinates(ctx)
    local targets = sortedHostiles(engine.world, source, tx, ty)
    if #targets == 0 then return nil, "No hostile target there" end
    return targets
end

local function tileHasBlocker(world, sourceId, x, y)
    -- RuleEngine relocation rejects any occupied tile. Match that contract here
    -- so AI preflight never selects a landing prepare() cannot enter.
    for _, entityId in ipairs(entitiesAt(world, x, y)) do
        if entityId ~= sourceId then return true end
    end
    return false
end

local function tileIsOpen(world, renderer, sourceId, x, y)
    return inBounds(renderer, x, y) and not isSolid(renderer, x, y)
        and not tileHasBlocker(world, sourceId, x, y)
end

local APPROACH_DIRECTIONS = {
    {0, -1}, {-1, 0}, {1, 0}, {0, 1},
    {-1, -1}, {1, -1}, {-1, 1}, {1, 1},
}

local function findPounceLanding(engine, ctx)
    local world = engine.world
    local sourceId = ctx.source or ctx.sourceId or ctx.entity
    local sourcePos = getPosition(world, sourceId)
    local tx, ty = targetCoordinates(ctx)
    local renderer = getRenderer(world)
    if not sourcePos or not inBounds(renderer, tx, ty) then return nil end

    local targetDistance = Coordinates.chebyshevDistance(sourcePos.x, sourcePos.y, tx, ty)
    local candidates = {}
    for _, dir in ipairs(APPROACH_DIRECTIONS) do
        local x, y = tx + dir[1], ty + dir[2]
        local sourceDistance = Coordinates.chebyshevDistance(sourcePos.x, sourcePos.y, x, y)
        if sourceDistance < targetDistance and tileIsOpen(world, renderer, sourceId, x, y) then
            local dx = x - sourcePos.x
            local dy = y - sourcePos.y
            local targetDx = tx - sourcePos.x
            local targetDy = ty - sourcePos.y
            candidates[#candidates + 1] = {
                x = x,
                y = y,
                distance = sourceDistance,
                forward = dx * targetDx + dy * targetDy,
                preferred = x == tx - (targetDx > 0 and 1 or (targetDx < 0 and -1 or 0))
                    and y == ty - (targetDy > 0 and 1 or (targetDy < 0 and -1 or 0)),
            }
        end
    end
    table.sort(candidates, function(a, b)
        if a.preferred ~= b.preferred then return a.preferred end
        if a.distance ~= b.distance then return a.distance < b.distance end
        if a.forward ~= b.forward then return a.forward > b.forward end
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    return candidates[1]
end

local function validateClaw(engine, ctx)
    return validTarget(engine, ctx, 1, 1)
end

local function validatePounce(engine, ctx)
    local valid, reason = validTarget(engine, ctx, 2, 3)
    if not valid then return false, reason end
    local landing = findPounceLanding(engine, ctx)
    if not landing then return false, "No open pounce landing tile" end
    ctx.landingX, ctx.landingY = landing.x, landing.y
    return true
end

local function validateHowl(engine, ctx)
    return validTarget(engine, ctx, 1, 7)
end

local function preparePounce(engine, ctx)
    -- Revalidate immediately before movement so a stale/blocked landing never deals damage.
    local landing = findPounceLanding(engine, ctx)
    if not landing then return false, "No open pounce landing tile" end
    if not engine.relocateEntity then return false, "RuleEngine relocation is unavailable" end
    local source = ctx.source or ctx.sourceId or ctx.entity
    local moved, reason = engine:relocateEntity(source, landing.x, landing.y, {
        skipOpportunityAttack = true,
    })
    if moved == false then return false, reason or "Could not pounce to landing tile" end
    ctx.landingX, ctx.landingY = landing.x, landing.y
    return true
end

local function emitBuff(engine, effectId, sourceId, targetId, buffId, duration)
    local data = {
        source = sourceId,
        target = targetId,
        effectId = effectId,
        buffId = buffId,
        duration = duration,
    }
    if engine.events and engine.events.emit then
        engine.events:emit("BuffApplyRequest", data)
    elseif engine.applyEffect then
        -- RuleEngine applies the corresponding built-in Buff/DEBUFF effect synchronously
        -- when it has no EventBus.
        engine:applyEffect(effectId, sourceId, targetId, {duration = duration})
    end
end

local function bleedOnHit(chance, duration)
    return function(engine, ctx, outcome)
        if not outcome or outcome.hit ~= true then return end
        if math.random() >= chance then return end
        emitBuff(engine, "bleeding", ctx.source or ctx.sourceId or ctx.entity,
            outcome.target or ctx.target, "bleeding", duration)
    end
end

local function howlOnCastComplete(engine, ctx)
    local world = engine.world
    local source = ctx.source or ctx.sourceId or ctx.entity
    for _, targetId in ipairs(ctx.targets or {}) do
        local buffs = component(world, targetId, "Buffs")
        local activeBuffs = buffs and buffs.activeBuffs or {}
        local wasConfused = activeBuffs.confused ~= nil
        if math.random() < 0.70 then
            emitBuff(engine, "confused", source, targetId, "confused", 3)
        end
        if wasConfused and math.random() < 0.50 then
            emitBuff(engine, "stunned", source, targetId, "stunned", 1)
        end
    end
end

local hooksByAbility = {
    wolf_claw = {
        validate = validateClaw,
        resolveTargets = resolveTarget,
        onHit = bleedOnHit(0.25, 3),
    },
    wolf_pounce = {
        validate = validatePounce,
        prepare = preparePounce,
        resolveTargets = resolveTarget,
        onHit = bleedOnHit(0.38, 3),
    },
    wolf_howl = {
        validate = validateHowl,
        resolveTargets = resolveTarget,
        onCastComplete = howlOnCastComplete,
    },
}

function WolfAbilities.register(engine)
    assert(engine and engine.registerAbilityHooks, "RuleEngine must expose registerAbilityHooks")
    engine.abilities = engine.abilities or {}
    engine.effects = engine.effects or {}
    for id, definition in pairs(abilityDefinitions) do
        engine.abilities[id] = definition
    end
    for id, definition in pairs(effectDefinitions) do
        engine.effects[id] = definition
    end
    for id, hooks in pairs(hooksByAbility) do
        engine:registerAbilityHooks(id, hooks)
    end
    return {abilities = abilityDefinitions, effects = effectDefinitions, hooks = hooksByAbility}
end

WolfAbilities.abilityDefinitions = abilityDefinitions
WolfAbilities.effectDefinitions = effectDefinitions
WolfAbilities.hooks = hooksByAbility
WolfAbilities.statSpec = statSpec
WolfAbilities.definitions = {
    abilities = abilityDefinitions,
    effects = effectDefinitions,
}
WolfAbilities.findPounceLanding = findPounceLanding

return WolfAbilities
