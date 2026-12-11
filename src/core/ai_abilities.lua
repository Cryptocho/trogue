-- Data-driven AI ability choice. Selection is read-only: one chosen action is emitted
-- by AISystem, so failed candidates cannot consume another actor turn.

local Coordinates = require("src.core.coordinates")

local AIAbilities = {}

local function component(world, entityId, name)
    if world and world.getComponent then return world:getComponent(entityId, name) end
    local storage = world and world.components and world.components[name]
    return storage and storage[entityId] or nil
end

local function abilityDefinition(engine, abilityId)
    if engine.getAbilityDef then return engine:getAbilityDef(abilityId) end
    return engine.abilities and engine.abilities[abilityId]
end

local function activeRange(definition)
    local minRange = definition.aiMinRange
    if minRange == nil then minRange = definition.minRange end
    if minRange == nil then minRange = definition.range or 1 end
    local maxRange = definition.aiMaxRange
    if maxRange == nil then maxRange = definition.maxRange end
    if maxRange == nil then maxRange = definition.range or 1 end
    return minRange, maxRange
end

local function hasLineOfSight(engine, sourcePos, targetX, targetY)
    local world = engine.world
    local renderer = world and world.getSystem and world:getSystem("MapRenderer")
    if not renderer then return false end
    return Coordinates.hasLineOfSight(sourcePos.x, sourcePos.y, targetX, targetY, function(x, y)
        return renderer:isSolid(x, y)
    end)
end

local function candidateValid(engine, entityId, abilityId, definition, targetX, targetY)
    local canUse = engine:canUse(entityId, abilityId)
    if not canUse then return false end

    local hooks = engine.abilityHooks and engine.abilityHooks[abilityId]
    if hooks and hooks.validate then
        local pos = component(engine.world, entityId, "Position")
        if not pos then return false end
        local renderer = engine.world.getSystem and engine.world:getSystem("MapRenderer")
        local context = {
            source = entityId,
            sourceId = entityId,
            abilityId = abilityId,
            ability = definition,
            targetX = targetX,
            targetY = targetY,
            originX = pos.x,
            originY = pos.y,
            mapRenderer = renderer,
            mapWidth = renderer and renderer.width or 0,
            mapHeight = renderer and renderer.height or 0,
        }
        local valid = hooks.validate(engine, context)
        return valid ~= false
    end

    if definition.requiresLineOfSight then
        local pos = component(engine.world, entityId, "Position")
        if not pos or not hasLineOfSight(engine, pos, targetX, targetY) then return false end
    end
    return true
end

-- Return the highest-priority currently usable ability ID, or nil when AISystem
-- should keep its legacy adjacent attack / path-chase behavior.
function AIAbilities.select(engine, entityId, targetX, targetY)
    if not engine or type(engine.canUse) ~= "function"
        or type(targetX) ~= "number" or type(targetY) ~= "number" then
        return nil
    end
    local pos = component(engine.world, entityId, "Position")
    local abilities = component(engine.world, entityId, "Ability")
    if not pos or not abilities or type(abilities.abilities) ~= "table" then return nil end

    local distance = Coordinates.chebyshevDistance(pos.x, pos.y, targetX, targetY)
    local candidates = {}
    for abilityId, unlocked in pairs(abilities.abilities) do
        if unlocked then
            local definition = abilityDefinition(engine, abilityId)
            local priority = definition and definition.aiPriority
            if definition and definition.mode ~= "passive" and type(priority) == "number" then
                local minRange, maxRange = activeRange(definition)
                if distance >= minRange and distance <= maxRange then
                    candidates[#candidates + 1] = {
                        id = abilityId,
                        definition = definition,
                        priority = priority,
                    }
                end
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return tostring(a.id) < tostring(b.id)
    end)

    for _, candidate in ipairs(candidates) do
        if candidateValid(engine, entityId, candidate.id, candidate.definition, targetX, targetY) then
            return candidate.id
        end
    end
    return nil
end

AIAbilities.activeRange = activeRange

return AIAbilities
