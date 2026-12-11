-- Recovery rules. RuleEngine owns all resource mutations through request events.

local function getComponent(world, entityId, name)
    if not world or entityId == nil then return nil end
    if world.getComponent then return world:getComponent(entityId, name) end
    local storage = world.components and world.components[name]
    return storage and storage[entityId] or nil
end

local function emitRecovery(events, eventName, source, target, effectId, amount)
    if not events then return end
    events:emit(eventName, {
        source = source,
        target = target,
        effectId = effectId,
        baseValue = amount,
        result = {},
    })
end

local function createRecovery(world, eventBus)
    local events = eventBus or (world and world.eventBus)
    local instance = {
        world = world,
        events = events,
    }

    function instance:regenerateEnergy()
        if not world or not world.components or not world.components.Stats then return 0 end
        local affected = 0
        for entityId, stats in pairs(world.components.Stats) do
            local isCombatant = getComponent(world, entityId, "Actor") ~= nil
                or getComponent(world, entityId, "Player") ~= nil
            local isAlive = stats and stats.current and type(stats.current.hp) == "number"
                and stats.current.hp > 0
            local energyMissing = stats and stats.current and stats.max
                and type(stats.current.energy) == "number"
                and type(stats.max.energy) == "number"
                and stats.current.energy < stats.max.energy
            if isCombatant and isAlive and energyMissing
                and not getComponent(world, entityId, "ShouldDespawn") then
                emitRecovery(events, "EnergyRestoreRequest", entityId, entityId, "turn_end_regen", 2)
                affected = affected + 1
            end
        end
        return affected
    end

    function instance:tryRest(entityId, hasEnemyInSight)
        local player = getComponent(world, entityId, "Player")
        local stats = getComponent(world, entityId, "Stats")
        if not player or not stats or not stats.current
            or type(stats.current.hp) ~= "number" or stats.current.hp <= 0 then
            return false, "not a living player"
        end

        if hasEnemyInSight == true then
            emitRecovery(events, "EnergyRestoreRequest", entityId, entityId, "rest_under_threat", 3)
            return true
        end

        local buffs = getComponent(world, entityId, "Buffs")
        local activeBuffs = buffs and buffs.activeBuffs or {}
        if activeBuffs.bleeding then
            -- A safe rest still consumes the caller's turn, but bleeding suppresses
            -- both rest bonuses. TurnEnd's ordinary energy regeneration is separate.
            return false, "bleeding suppresses rest recovery"
        end

        emitRecovery(events, "HealRequest", entityId, entityId, "rest", 5)
        emitRecovery(events, "EnergyRestoreRequest", entityId, entityId, "rest", 5)
        return true
    end

    if events then
        events:on("TurnEnd", function()
            instance:regenerateEnergy()
        end, 50)
    end

    return instance
end

return {
    create = createRecovery,
    createRecovery = createRecovery,
}
