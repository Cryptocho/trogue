-- Progression rules: XP, levels, attribute allocation, and skill unlocks.

local AbilityDef = require("src.data.definitions.ability")
local AbilityComponent = require("src.components.ability")

local ATTRIBUTE_STATS = {"strength", "agility", "sensing", "spirit", "magic"}
local ATTRIBUTE_SET = {}
for _, stat in ipairs(ATTRIBUTE_STATS) do ATTRIBUTE_SET[stat] = true end

local FALLBACK_XP_BY_KIND = {
    rat = 10,
    goblin = 25,
    orc = 45,
    mad_blue_wolf = 150,
}
local FALLBACK_XP_BY_TILE = {
    [4] = 10, -- rat
    [3] = 25, -- goblin
    [5] = 45, -- orc
}

local function isFiniteNumber(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function getComponent(world, entityId, name)
    if not world or entityId == nil then return nil end
    if world.getComponent then return world:getComponent(entityId, name) end
    local storage = world.components and world.components[name]
    return storage and storage[entityId] or nil
end

local function nextLevelThreshold(level)
    level = math.max(1, math.floor(isFiniteNumber(level) and level or 1))
    return math.ceil(level * level * 50)
end

local function emit(events, eventName, data)
    if events then events:emit(eventName, data) end
end

local function inferFallbackReward(world, entityId, actor)
    local candidates = {
        actor.prototypeId, actor.prototype, actor.enemyType, actor.type, actor.kind, actor.id,
    }
    for _, candidate in ipairs(candidates) do
        if type(candidate) == "string" then
            local normalized = string.lower(candidate)
            if FALLBACK_XP_BY_KIND[normalized] then return FALLBACK_XP_BY_KIND[normalized] end
        end
    end
    if actor.isBoss then return FALLBACK_XP_BY_KIND.mad_blue_wolf end
    local renderable = getComponent(world, entityId, "Renderable")
    if renderable and FALLBACK_XP_BY_TILE[renderable.tileIndex] then
        return FALLBACK_XP_BY_TILE[renderable.tileIndex]
    end
    return 0
end

local function resolveReward(world, entityId, actor)
    if isFiniteNumber(actor.xpReward) and actor.xpReward >= 0 then
        return math.floor(actor.xpReward)
    end
    return inferFallbackReward(world, entityId, actor)
end

local function copyTable(source)
    local result = {}
    for key, value in pairs(source or {}) do result[key] = value end
    return result
end

local function createProgression(world, eventBus, ruleEngine)
    local events = eventBus or (world and world.eventBus)
    local rewardedVictims = {}
    local instance = {
        world = world,
        events = events,
        ruleEngine = ruleEngine,
    }

    local function requestLevelUpRecovery(entityId, stats)
        if not stats then return end
        local hpAmount = math.ceil(math.max(0, stats.max.hp or 0) * 0.25)
        local energyAmount = math.ceil(math.max(0, stats.max.energy or 0) * 0.25)
        if hpAmount > 0 then
            emit(events, "HealRequest", {
                source = entityId,
                target = entityId,
                effectId = "level_up",
                baseValue = hpAmount,
                result = {},
            })
        end
        if energyAmount > 0 then
            emit(events, "EnergyRestoreRequest", {
                source = entityId,
                target = entityId,
                effectId = "level_up",
                baseValue = energyAmount,
                result = {},
            })
        end
    end

    local function processLevelUp(entityId, player)
        local oldLevel = math.max(1, math.floor(isFiniteNumber(player.level) and player.level or 1))
        local newLevel = oldLevel + 1
        player.level = newLevel
        player.attributePoints = (isFiniteNumber(player.attributePoints) and player.attributePoints or 0) + 1
        player.skillPoints = (isFiniteNumber(player.skillPoints) and player.skillPoints or 0) + 1

        local ability = getComponent(world, entityId, "Ability")
        if ability then ability.skillPoints = player.skillPoints end

        if ruleEngine and ruleEngine.recalculateStats then
            ruleEngine:recalculateStats(entityId, {maxHp = 10, maxEnergy = 5})
        end
        requestLevelUpRecovery(entityId, getComponent(world, entityId, "Stats"))

        player.nextLevelXP = nextLevelThreshold(newLevel)
        emit(events, "LevelUp", {entity = entityId, level = newLevel})
    end

    function instance:awardExperience(entityId, amount, source, target)
        local player = getComponent(world, entityId, "Player")
        if not player or not isFiniteNumber(amount) or amount <= 0 then
            return false, "invalid XP award"
        end

        amount = math.floor(amount)
        if amount <= 0 then return false, "XP award must be positive" end
        player.level = math.max(1, math.floor(isFiniteNumber(player.level) and player.level or 1))
        player.currentXP = (isFiniteNumber(player.currentXP) and player.currentXP or 0) + amount
        player.nextLevelXP = nextLevelThreshold(player.level)

        emit(events, "XPGained", {
            entity = entityId,
            amount = amount,
            source = source,
            target = target,
            currentXP = player.currentXP,
            nextLevelXP = player.nextLevelXP,
        })

        while player.currentXP >= player.nextLevelXP do
            player.currentXP = player.currentXP - player.nextLevelXP
            processLevelUp(entityId, player)
        end
        return true
    end

    function instance:handleEntityDied(data)
        if type(data) ~= "table" or data.entity == nil or data.killer == nil then
            return false, "missing death attribution"
        end
        local actor = getComponent(world, data.entity, "Actor")
        if not actor then return false, "victim is not an actor" end
        if not getComponent(world, data.killer, "Player") then
            return false, "killer is not a player"
        end
        if rewardedVictims[data.entity] then return false, "victim already rewarded" end
        local reward = resolveReward(world, data.entity, actor)
        if reward <= 0 then return false, "actor has no XP reward" end
        local awarded, reason = instance:awardExperience(data.killer, reward, data.killer, data.entity)
        if awarded then rewardedVictims[data.entity] = true end
        return awarded, reason
    end

    function instance:canAllocateAttribute(entityId, stat)
        if not ATTRIBUTE_SET[stat] then return false, "invalid attribute" end
        local player = getComponent(world, entityId, "Player")
        local stats = getComponent(world, entityId, "Stats")
        if not player or not stats or type(stats.base) ~= "table" then
            return false, "missing player stats"
        end
        if (player.attributePoints or 0) < 1 then return false, "not enough attribute points" end
        return true
    end

    function instance:allocateAttribute(entityId, stat)
        local allowed, reason = self:canAllocateAttribute(entityId, stat)
        if not allowed then return false, reason end
        local player = getComponent(world, entityId, "Player")
        local stats = getComponent(world, entityId, "Stats")
        stats.base[stat] = (isFiniteNumber(stats.base[stat]) and stats.base[stat] or 0) + 1
        player.attributePoints = player.attributePoints - 1
        if ruleEngine and ruleEngine.recalculateStats then
            ruleEngine:recalculateStats(entityId)
        end
        return true
    end

    function instance:canUnlockSkill(entityId, abilityId)
        if type(abilityId) ~= "string" or abilityId == "" then
            return false, "invalid skill"
        end
        local player = getComponent(world, entityId, "Player")
        local ability = getComponent(world, entityId, "Ability")
        if not player or not ability or type(ability.abilities) ~= "table" then
            return false, "missing player ability data"
        end
        local definition = ruleEngine and ruleEngine.getAbilityDef
            and ruleEngine:getAbilityDef(abilityId) or AbilityDef.builtin[abilityId]
        if not definition or not isFiniteNumber(definition.skillPointCost) or definition.skillPointCost < 0 then
            return false, "skill is not unlockable"
        end
        if ability.abilities[abilityId] then return false, "skill already unlocked" end
        local cost = definition.skillPointCost
        if (player.skillPoints or 0) < cost then return false, "not enough skill points" end
        if definition.hotbarSlot then
            local hotbar = ability.hotbar or {}
            local fixedHotbar = AbilityComponent.DEFAULT_HOTBAR or {}
            local slotValue = hotbar[definition.hotbarSlot] or fixedHotbar[definition.hotbarSlot]
            if slotValue and slotValue ~= abilityId then return false, "fixed hotbar slot conflict" end
        end
        return true
    end

    function instance:unlockSkill(entityId, abilityId)
        local allowed, reason = self:canUnlockSkill(entityId, abilityId)
        if not allowed then return false, reason end
        local player = getComponent(world, entityId, "Player")
        local ability = getComponent(world, entityId, "Ability")
        local definition = ruleEngine and ruleEngine.getAbilityDef
            and ruleEngine:getAbilityDef(abilityId) or AbilityDef.builtin[abilityId]
        local cost = definition.skillPointCost

        ability.abilities[abilityId] = true
        player.skillPoints = (player.skillPoints or 0) - cost
        ability.skillPoints = player.skillPoints
        if definition.hotbarSlot then
            local fixedHotbar = AbilityComponent.DEFAULT_HOTBAR or {}
            ability.hotbar = ability.hotbar or copyTable(fixedHotbar)
            for slot, fixedId in pairs(fixedHotbar) do
                if ability.hotbar[slot] == nil then ability.hotbar[slot] = fixedId end
            end
            ability.hotbar[definition.hotbarSlot] = abilityId
        end
        if definition.mode == AbilityDef.Mode.PASSIVE and ruleEngine and ruleEngine.applyPassiveAbilities then
            ruleEngine:applyPassiveAbilities(entityId)
        end
        return true
    end

    function instance:getState(entityId)
        local player = getComponent(world, entityId, "Player")
        local stats = getComponent(world, entityId, "Stats")
        if not player or not stats then return nil, "missing player state" end
        local base = copyTable(stats.base)
        return {
            level = player.level or 1,
            currentXP = player.currentXP or 0,
            nextLevelXP = player.nextLevelXP or nextLevelThreshold(player.level or 1),
            attributePoints = player.attributePoints or 0,
            skillPoints = player.skillPoints or 0,
            base = base,
            attributes = copyTable(base),
            computed = copyTable(stats.computed),
            current = copyTable(stats.current),
            max = copyTable(stats.max),
        }
    end

    function instance:getSkillOptions(entityId)
        local ability = getComponent(world, entityId, "Ability")
        local options = {}
        local definitions = ruleEngine and ruleEngine.abilities or AbilityDef.builtin
        for abilityId, definition in pairs(definitions or {}) do
            if isFiniteNumber(definition.skillPointCost) and definition.skillPointCost >= 0 then
                local slot = definition.hotbarSlot
                local canUnlock = self:canUnlockSkill(entityId, abilityId)
                options[#options + 1] = {
                    id = abilityId,
                    name = definition.name or abilityId,
                    description = definition.description or "",
                    cost = definition.skillPointCost,
                    unlocked = ability ~= nil and ability.abilities ~= nil and ability.abilities[abilityId] == true,
                    slot = slot,
                    mode = definition.mode,
                    hotbar = slot ~= nil and ability ~= nil and ability.hotbar ~= nil
                        and ability.hotbar[slot] == abilityId or false,
                    available = canUnlock == true,
                }
            end
        end
        table.sort(options, function(left, right)
            local leftSlot = left.slot or math.huge
            local rightSlot = right.slot or math.huge
            if leftSlot ~= rightSlot then return leftSlot < rightSlot end
            return left.id < right.id
        end)
        return options
    end

    function instance:getAttributeOptions()
        local result = {}
        for _, stat in ipairs(ATTRIBUTE_STATS) do result[#result + 1] = stat end
        return result
    end

    if events then
        events:on("EntityDied", function(data)
            instance:handleEntityDied(data)
        end)
    end

    return instance
end

return {
    create = createProgression,
    createProgression = createProgression,
    nextLevelThreshold = nextLevelThreshold,
    ATTRIBUTE_STATS = ATTRIBUTE_STATS,
}
