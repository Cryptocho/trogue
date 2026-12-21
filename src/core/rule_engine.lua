-- RuleEngine: Rule and Effect Application Engine
-- Gameplay Rule Pipeline Layer Core
-- MVP: Effect processing logic is temporarily kept inside RuleEngine, driven by events

local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local BuffDef = require("src.data.definitions.buff")
local WeaponDef = require("src.data.definitions.weapon")
local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local tileHasBlocker = require("src.core.occupancy").tileHasBlocker
local LimbDamage = require("src.components.limb_damage")

local DEBUG = false
local function debugPrint(...)
    if DEBUG then print(...) end
end

local PERMANENT_BUFF_DURATION = -1
local _ruleEngineContainsTag

local function createRuleEngine(world, eventBus)
    local instance = {
        world = world,
        events = eventBus,
        abilities = {},
        effects = {},
        buffs = {},
        abilityHooks = {},
        _actionControlTokens = {},
        _nextCastId = 1,
        -- Tracks the buff-tick callback boundary only; TurnSystem owns turn phase.
        _buffTickProcessedThisProcessing = false,
    }

    for id, ability in pairs(AbilityDef.builtin) do instance.abilities[id] = ability end
    for id, effect in pairs(EffectDef.builtin) do instance.effects[id] = effect end
    for id, buff in pairs(BuffDef.builtin) do instance.buffs[id] = buff end

    _ruleEngineRegisterEvents(instance)

    instance.canUse = function(self, entityId, abilityId)
        return _ruleEngineCanUse(self, entityId, abilityId)
    end
    instance.canUseConsumable = function(self, entityId, effectId, baseValue)
        return _ruleEngineCanUseConsumable(self, entityId, effectId, baseValue)
    end
    instance.tryUseAbility = function(self, entityId, abilityId, targetX, targetY, actionToken, isReaction)
        return _ruleEngineTryUseAbility(self, entityId, abilityId, targetX, targetY, actionToken, isReaction)
    end
    instance.applyAbility = function(self, sourceId, ability, targetX, targetY, context)
        return _ruleEngineApplyAbility(self, sourceId, ability, targetX, targetY, context)
    end
    instance.applyEffect = function(self, effectId, sourceId, targetId, options)
        return _ruleEngineApplyEffect(self, effectId, sourceId, targetId, options)
    end
    instance.onTurnEnd = function(self)
        _ruleEngineOnTurnEnd(self)
    end
    instance.getAbilityInfo = function(self, entityId, abilityId)
        return _ruleEngineGetAbilityInfo(self, entityId, abilityId)
    end
    instance.getAbilityComponent = function(self, entityId)
        return _ruleEngineGetAbilityComponent(self, entityId)
    end
    instance.getBuffsComponent = function(self, entityId)
        return _ruleEngineGetBuffsComponent(self, entityId)
    end
    instance.applyPassiveAbilities = function(self, entityId)
        return _ruleEngineApplyPassiveAbilities(self, entityId)
    end
    instance.removePassiveAbilities = function(self, entityId)
        return _ruleEngineRemovePassiveAbilities(self, entityId)
    end
    instance.getAbilityDef = function(self, abilityId)
        return _ruleEngineGetAbilityDef(self, abilityId)
    end
    instance.getResolvedWeaponStats = function(self, entityId)
        return _ruleEngineGetResolvedWeaponStats(self, entityId)
    end
    instance.getEnergyCost = function(self, entityId, abilityId)
        return _ruleEngineGetEnergyCost(self, entityId, abilityId)
    end
    instance.damageLimb = function(self, targetId, amount, preferredPart, sourceId)
        return _ruleEngineDamageLimb(self, targetId, amount, preferredPart, sourceId)
    end
    instance.registerAbilityHooks = function(self, abilityId, hooks)
        self.abilityHooks[abilityId] = hooks
        return hooks
    end
    instance.setAbilityHooks = instance.registerAbilityHooks
    instance.recalculateStats = function(self, entityId, progressionDelta)
        return _ruleEngineRecalculateStats(self, entityId, progressionDelta)
    end
    instance.checkActionControl = function(self, entityId, actionType, context)
        return _ruleEngineCheckActionControl(self, entityId, actionType, context)
    end
    instance.resolveActionControl = instance.checkActionControl
    instance.clearActionControl = function(self, actionToken)
        if actionToken ~= nil then self._actionControlTokens[actionToken] = nil end
    end
    instance.removeBuff = function(self, entityId, buffId, reason)
        return _ruleEngineRemoveBuff(self, entityId, buffId, reason)
    end
    instance.relocateEntity = function(self, entityId, x, y, options)
        return _ruleEngineRelocateEntity(self, entityId, x, y, options)
    end

    if world.components.Stats then
        for entityId in pairs(world.components.Stats) do
            _ruleEngineRecalculateStats(instance, entityId)
        end
    end
    return instance
end


-- Register event handlers
function _ruleEngineRegisterEvents(self)
    if not self.events then return end

    -- Listen for ability use request
    self.events:on("AbilityUse", function(data)
        _ruleEngineTryUseAbility(self, data.entity, data.abilityId, data.targetX, data.targetY,
            data.actionToken)
    end, 0)

    -- Listen for damage request (processed internally)
    self.events:on("DamageRequest", function(data)
        _ruleEngineProcessDamage(self, data)
    end, 100)

    -- Listen for heal request
    self.events:on("HealRequest", function(data)
        _ruleEngineProcessHeal(self, data)
    end, 100)

    self.events:on("EnergyRestoreRequest", function(data)
        _ruleEngineProcessEnergyRestore(self, data)
    end, 100)

    self.events:on("ConsumableEffectRequest", function(data)
        _ruleEngineProcessConsumable(self, data)
    end, 100)

    self.events:on("BuffRemoveRequest", function(data)
        _ruleEngineRemoveBuff(self, data.target, data.buffId, data.reason)
    end, 100)

    -- Listen for buff apply request
    self.events:on("BuffApplyRequest", function(data)
        _ruleEngineProcessBuffApply(self, data)
    end, 100)

    self.events:on("PlayerTurnEnd", function()
        self._buffTickProcessedThisProcessing = false
    end, -200)

    -- Listen for turn end
    self.events:on("TurnEnd", function()
        _ruleEngineOnTurnEnd(self)
    end, 100)

    -- Listen for buff tick (DOT/HOT damage)
    self.events:on("BuffTickRequest", function(data)
        _ruleEngineProcessBuffTick(self, data)
    end, 100)

    -- Listen for knockback request
    self.events:on("KnockbackRequest", function(data)
        _ruleEngineProcessKnockback(self, data)
    end, 100)

    -- Listen for opportunity attack
    self.events:on("OpportunityAttack", function(data)
        _ruleEngineProcessOpportunityAttack(self, data)
    end, 0)
end

-- Private: Process opportunity attack
function _ruleEngineProcessOpportunityAttack(self, data)
    if not data.attacker or not data.target then return end
    _ruleEngineApplyEffect(self, "opportunity_attack", data.attacker, data.target)
end

-- Get ability definition by ID
-- @param abilityId string
-- @return AbilityDefinition or nil
function _ruleEngineGetAbilityDef(self, abilityId)
    return self.abilities[abilityId]
end

-- Get entity ability component from ECS
-- @param entityId number
-- @return AbilityComponent or nil if not defined
function _ruleEngineGetAbilityComponent(self, entityId)
    if not self.world.components.Ability then
        return nil
    end
    return self.world.components.Ability[entityId]
end

-- Get entity buffs component from ECS
-- @param entityId number
-- @return BuffsComponent or nil if not defined
function _ruleEngineGetBuffsComponent(self, entityId)
    if not self.world.components.Buffs then
        return nil
    end
    return self.world.components.Buffs[entityId]
end

-- Get entity Stats component from ECS
-- @param entityId number
-- @return StatsComponent or nil if not defined
function _ruleEngineGetStatsComponent(self, entityId)
    if not self.world.components.Stats then
        return nil
    end
    return self.world.components.Stats[entityId]
end

-- Check if ability can be used
-- @param entityId number
-- @param abilityId string
-- @return boolean, string (canUse, reason)
function _ruleEngineCanUse(self, entityId, abilityId)
    local ability = self.abilities[abilityId]
    if not ability then
        return false, "Ability not found: " .. tostring(abilityId)
    end

    if ability.mode == AbilityDef.Mode.PASSIVE then
        return false, "Passive ability cannot be activated"
    end

    local comp = _ruleEngineGetAbilityComponent(self, entityId)
    if not comp then
        return false, "Entity has no Ability component"
    end

    -- Check if entity has this ability (O(1) lookup with Set)
    if not comp.abilities[abilityId] then
        return false, "Ability not learned"
    end

    local requiredTags = ability.requiresWeaponTags or ability.requiredWeaponTags
    if requiredTags and #requiredTags > 0 then
        local weapon = _ruleEngineGetResolvedWeaponStats(self, entityId)
        local definition = WeaponDef.builtin[weapon.weaponId] or WeaponDef.builtin.fists
        local tags = weapon.tags or definition.tags or {}
        for _, requiredTag in ipairs(requiredTags) do
            if not _ruleEngineContainsTag(tags, requiredTag) then
                return false, "Required weapon is not equipped"
            end
        end
    end

    -- Charged abilities remain usable while at least one charge is ready.
    local availableCharges = ability.maxCharges and ability.maxCharges > 0
        and comp.charges and comp.charges[abilityId] or nil
    local hasCharge = ability.maxCharges and ability.maxCharges > 0
        and (availableCharges == nil or availableCharges > 0) or false
    -- Check cooldown
    local cd = comp.cooldowns[abilityId] or 0
    if cd > 0 and not hasCharge then
        return false, "On cooldown (" .. cd .. ")"
    end

    -- Check resource cost
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    local costTable = ability.cost or {}
    for resource, cost in pairs(costTable) do
        if resource == "energy" then cost = _ruleEngineGetEnergyCost(self, entityId, abilityId) end
        local current = stats and stats.current[resource] or 0
        if current < cost then
            return false, "Not enough " .. resource
        end
    end

    return true, "Can use"
end

function _ruleEngineGetEnergyCost(self, entityId, abilityId)
    local ability = self.abilities[abilityId]
    local baseCost = ability and ability.cost and ability.cost.energy or 0
    if baseCost <= 0 or not entityId then return baseCost end

    local hooks = self.abilityHooks[abilityId]
    if hooks and hooks.getEnergyCost then
        return hooks.getEnergyCost(self, entityId, abilityId, baseCost)
    end
    return baseCost
end

-- Try to use ability
-- @param entityId number
-- @param abilityId string
-- @param targetX number
-- @param targetY number
-- @return boolean, string
local function _ruleEngineActionIsConfused(actionType)
    return actionType == "move" or actionType == "movement" or actionType == "melee"
end

local function _ruleEngineCanMoveTo(self, entityId, x, y, context)
    -- A movement-system veto is additional to the landing and corner rules.
    if context and context.canMoveTo and not context.canMoveTo(x, y) then return false end
    if x < 1 or y < 1 then return false end
    local terrain = context and context.terrain or Terrain.get(self.world)
    if terrain then
        if (terrain.width and x > terrain.width) or (terrain.height and y > terrain.height) then
            return false
        end
        if terrain:isSolid(x, y) then return false end
    end
    if tileHasBlocker(self.world, entityId, x, y) then return false end
    local position = self.world.components.Position and self.world.components.Position[entityId]
    if position and x ~= position.x and y ~= position.y then
        local function isBlocked(px, py)
            if terrain and terrain:isSolid(px, py) then return true end
            return tileHasBlocker(self.world, entityId, px, py)
        end
        if isBlocked(x, position.y) and isBlocked(position.x, y) then return false end
    end
    return true
end

local function _ruleEngineActionLockReason(self, activeBuffs)
    local buffIds = {}
    for buffId in pairs(activeBuffs) do
        local buff = self.buffs[buffId]
        if buff and buff.actionLockReason then buffIds[#buffIds + 1] = buffId end
    end
    table.sort(buffIds)
    local buff = buffIds[1] and self.buffs[buffIds[1]]
    return buff and buff.actionLockReason or nil
end

function _ruleEngineCheckActionControl(self, entityId, actionType, context)
    context = context or {}
    context.terrain = context.terrain or Terrain.get(self.world)
    local token = context.actionToken
    if token and self._actionControlTokens[token] then
        local cached = self._actionControlTokens[token]
        return cached.allowed, cached.reason, cached
    end

    local result = {
        allowed = true,
        outcome = "continue",
        consumesTurn = false,
        actionType = actionType,
        entity = entityId,
        actionToken = token,
    }
    local buffs = _ruleEngineGetBuffsComponent(self, entityId)
    local active = buffs and buffs.activeBuffs or {}
    local lockReason = _ruleEngineActionLockReason(self, active)
    if active.stunned then
        result.allowed = false
        result.outcome = "skip"
        result.control = "stunned"
        result.reason = "stunned"
        result.consumesTurn = true
    elseif lockReason then
        result.allowed = false
        result.outcome = "skip"
        result.control = lockReason
        result.reason = lockReason
        result.consumesTurn = true
    elseif active.confused and _ruleEngineActionIsConfused(actionType) then
        local stats = _ruleEngineGetStatsComponent(self, entityId)
        local resistance = stats and stats.computed.controlResistance or 0
        local stumbleChance = 0.5 * (1 - math.max(0, math.min(1, resistance)))
        if math.random() < stumbleChance then
            local position = self.world.components.Position and self.world.components.Position[entityId]
            local candidates = {}
            if position then
                local directions = {
                    {-1,-1},{0,-1},{1,-1},{-1,0},{1,0},{-1,1},{0,1},{1,1},
                }
                for _, dir in ipairs(directions) do
                    local x, y = position.x + dir[1], position.y + dir[2]
                    if _ruleEngineCanMoveTo(self, entityId, x, y, context) then
                        candidates[#candidates + 1] = {x = x, y = y}
                    end
                end
            end
            result.allowed = false
            result.control = "confused"
            result.consumesTurn = true
            if #candidates > 0 then
                local index = math.floor(math.random() * #candidates) + 1
                result.outcome = "stumble"
                result.reason = "confused"
                result.stumbleX = candidates[index].x
                result.stumbleY = candidates[index].y
            else
                result.outcome = "whiff"
                result.reason = "confused_boxed_in"
            end
        end
    end

    if token and result.allowed then
        self._actionControlTokens[token] = result
    end
    if self.events then
        local eventData = {
            entity = entityId,
            actionType = actionType,
            abilityId = context.abilityId,
            allowed = result.allowed,
            outcome = result.outcome,
            reason = result.reason,
            control = result.control,
            consumesTurn = result.consumesTurn,
            stumbleX = result.stumbleX,
            stumbleY = result.stumbleY,
            actionToken = token,
            isPlayerTurn = context.isPlayerTurn,
        }
        self.events:emit("ActionControlResolved", eventData)
        if not result.allowed then self.events:emit("ActionControlBlocked", eventData) end
    end
    return result.allowed, result.reason, result
end

local function _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, extra)
    if not self.events then return end
    local data = {entity = entityId, abilityId = abilityId, reason = reason}
    for key, value in pairs(extra or {}) do data[key] = value end
    self.events:emit("AbilityUseFailed", data)
end

_ruleEngineContainsTag = function(tags, wanted)
    for _, tag in ipairs(tags or {}) do
        if tag == wanted then return true end
    end
    return false
end

local function _ruleEngineAbilityActionType(self, ability)
    if ability.actionType then return ability.actionType end
    if ability.isMelee or _ruleEngineContainsTag(ability.tags, "melee") then return "melee" end
    if (ability.range or 0) <= 1 then
        for _, effectId in ipairs(ability.effects or {}) do
            local effect = self.effects[effectId]
            if effect and effect.type == EffectDef.Type.DAMAGE
                and effect.damageType == EffectDef.DamageType.PHYSICAL then
                return "melee"
            end
        end
    end
    return "ability"
end

local function _ruleEngineNormalizeAbilityTargets(self, entries)
    local found = {}
    local spatialHash = self.world:getSpatialHash()
    for _, entry in ipairs(entries or {}) do
        local entityId
        if type(entry) == "number" then
            entityId = entry
        elseif type(entry) == "table" then
            entityId = entry.entity or entry.id or entry.target
            if not entityId and entry.x and entry.y then
                for _, nearbyId in ipairs(spatialHash:getAt(entry.x, entry.y) or {}) do
                    if self.world.components.Stats and self.world.components.Stats[nearbyId] then
                        found[nearbyId] = true
                    end
                end
            end
        end
        if entityId and self.world.components.Stats and self.world.components.Stats[entityId] then
            found[entityId] = true
        end
    end
    local normalized = {}
    for entityId in pairs(found) do
        local stats = _ruleEngineGetStatsComponent(self, entityId)
        if not self.world:hasComponent(entityId, "ShouldDespawn")
            and stats.current and (stats.current.hp or 0) > 0 then
            normalized[#normalized + 1] = entityId
        end
    end
    table.sort(normalized)
    return normalized
end

function _ruleEngineTryUseAbility(self, entityId, abilityId, targetX, targetY, actionToken, isReaction)
    local canUse, reason = self:canUse(entityId, abilityId)
    if not canUse then
        _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, {consumesTurn = false})
        if actionToken then self._actionControlTokens[actionToken] = nil end
        return false, reason
    end

    local ability = self.abilities[abilityId]
    local actionType = _ruleEngineAbilityActionType(self, ability)
    local hooks = self.abilityHooks[abilityId] or {}
    local position = self.world.components.Position and self.world.components.Position[entityId]
    if not position then
        reason = "Entity has no Position component"
        _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, {consumesTurn = false})
        if actionToken then self._actionControlTokens[actionToken] = nil end
        return false, reason
    end

    local terrain = Terrain.get(self.world)
    local context = {
        engine = self,
        abilityId = abilityId,
        ability = ability,
        source = entityId,
        sourceId = entityId,
        targetX = targetX,
        targetY = targetY,
        originX = position.x,
        originY = position.y,
        actionType = actionType,
        terrain = terrain,
        mapWidth = terrain and terrain.width or 0,
        mapHeight = terrain and terrain.height or 0,
        allowEmptyTargets = ability.allowEmptyTargets == true,
        outcomes = {},
    }

    if hooks.validate then
        local valid, validationReason = hooks.validate(self, context)
        if valid == false then
            reason = validationReason or "Invalid target"
            _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, {consumesTurn = false})
            if actionToken then self._actionControlTokens[actionToken] = nil end
            return false, reason
        end
    end

    local targets
    if hooks.resolveTargets then
        targets, reason = hooks.resolveTargets(self, context)
        if targets == nil then
            _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason or "No valid targets", {consumesTurn = false})
            if actionToken then self._actionControlTokens[actionToken] = nil end
            return false, reason or "No valid targets"
        end
    else
        targets, reason = _ruleEngineResolveAbilityTargets(self, ability, context)
        if not targets then
            _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, {consumesTurn = false})
            if actionToken then self._actionControlTokens[actionToken] = nil end
            return false, reason
        end
    end
    targets = _ruleEngineNormalizeAbilityTargets(self, targets)
    if #targets == 0 and not ability.allowEmptyTargets and not context.allowEmptyTargets then
        reason = "No valid targets"
        _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, {consumesTurn = false})
        if actionToken then self._actionControlTokens[actionToken] = nil end
        return false, reason
    end

    -- Only a legal cast is an action. Resolve control once, before any costs,
    -- cooldowns, preparation (which can relocate the caster), or effects.
    local isPlayer = self.world.components.Player and self.world.components.Player[entityId] ~= nil
    local allowed, controlReason, control = self:checkActionControl(entityId, actionType, {
        abilityId = abilityId,
        actionToken = actionToken,
        isPlayerTurn = isPlayer and not isReaction,
        terrain = context.terrain,
    })
    if not allowed then
        if control and control.outcome == "stumble" and control.stumbleX and control.stumbleY then
            _ruleEngineRelocateEntity(self, entityId, control.stumbleX, control.stumbleY, {
                skipOpportunityAttack = true,
            })
        end
        _ruleEngineEmitAbilityFailed(self, entityId, abilityId, controlReason, {
            consumesTurn = not isReaction and control and control.consumesTurn or false,
            outcome = control and control.outcome,
            control = control and control.control,
        })
        if actionToken then self._actionControlTokens[actionToken] = nil end
        return false, controlReason, control
    end

    local castId = self._nextCastId
    self._nextCastId = castId + 1
    context.castId = castId
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    local abilityComponent = _ruleEngineGetAbilityComponent(self, entityId)
    local previousCooldown = abilityComponent and abilityComponent.cooldowns[abilityId]
    local previousCharges = abilityComponent and abilityComponent.charges
        and abilityComponent.charges[abilityId] or nil
    local paidCosts = {}
    for resource, cost in pairs(ability.cost or {}) do
        if resource == "energy" then cost = _ruleEngineGetEnergyCost(self, entityId, abilityId) end
        paidCosts[resource] = cost
        if stats then stats.current[resource] = stats.current[resource] - cost end
    end
    context.energyCost = paidCosts.energy or 0
    if abilityComponent and ability.maxCharges and ability.maxCharges > 0 then
        abilityComponent.charges = abilityComponent.charges or {}
        local available = previousCharges == nil and ability.maxCharges or previousCharges
        abilityComponent.charges[abilityId] = math.max(0, available - 1)
        if available == ability.maxCharges or not previousCooldown or previousCooldown <= 0 then
            abilityComponent.cooldowns[abilityId] = ability.chargeCooldown or ability.cooldown
        end
    elseif ability.cooldown > 0 and abilityComponent then
        abilityComponent.cooldowns[abilityId] = ability.cooldown
    end

    context.targets = targets
    if hooks.prepare then
        local prepared, prepareReason = hooks.prepare(self, context)
        if prepared == false then
            for resource, cost in pairs(paidCosts) do
                if stats then stats.current[resource] = stats.current[resource] + cost end
            end
            if abilityComponent then
                abilityComponent.cooldowns[abilityId] = previousCooldown
                if ability.maxCharges and ability.maxCharges > 0 then
                    abilityComponent.charges = abilityComponent.charges or {}
                    abilityComponent.charges[abilityId] = previousCharges
                end
            end
            reason = prepareReason or "Ability preparation failed"
            _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, {consumesTurn = false})
            if actionToken then self._actionControlTokens[actionToken] = nil end
            return false, reason
        end
    end

    local success, outcomes = _ruleEngineApplyAbility(self, entityId, ability, targetX, targetY, context)
    if hooks.onCastComplete then hooks.onCastComplete(self, context, outcomes or {}) end
    if actionToken then self._actionControlTokens[actionToken] = nil end

    if not success then
        for resource, cost in pairs(paidCosts) do
            if stats then stats.current[resource] = stats.current[resource] + cost end
        end
        if abilityComponent then
            abilityComponent.cooldowns[abilityId] = previousCooldown
            if ability.maxCharges and ability.maxCharges > 0 then
                abilityComponent.charges = abilityComponent.charges or {}
                abilityComponent.charges[abilityId] = previousCharges
            end
        end
        reason = "No valid targets"
        _ruleEngineEmitAbilityFailed(self, entityId, abilityId, reason, {consumesTurn = false})
        return false, reason
    end
    if self.events then
        self.events:emit("AbilityUsed", {
            entity = entityId,
            abilityId = abilityId,
            targetX = context.targetX,
            targetY = context.targetY,
            castId = castId,
            isReaction = isReaction == true,
        })
    end
    return true, "Success", {castId = castId, outcomes = outcomes}
end

function _ruleEngineResolveAbilityTargets(self, ability, context)
    local position = self.world.components.Position and self.world.components.Position[context.source]
    if not position then return nil, "Entity has no Position component" end
    local targetX, targetY = context.targetX, context.targetY
    if targetX == nil or targetY == nil then
        if ability.targetType == AbilityDef.TargetType.SELF then
            targetX, targetY = position.x, position.y
            context.targetX, context.targetY = targetX, targetY
        else
            return nil, "Target coordinates required"
        end
    end

    local terrain = context.terrain or Terrain.get(self.world)
    context.terrain = terrain
    local mapW = terrain and terrain.width or context.mapWidth or 0
    local mapH = terrain and terrain.height or context.mapHeight or 0
    if ability.rangeFunc then
        local validTiles = ability.rangeFunc(position.x, position.y, targetX, targetY, mapW, mapH)
        local inRange = false
        for _, tile in ipairs(validTiles or {}) do
            if tile.x == targetX and tile.y == targetY then inRange = true break end
        end
        if not inRange then return nil, "Target out of range" end
    end

    local tiles
    if ability.effectAreaFunc then
        tiles = ability.effectAreaFunc(position.x, position.y, targetX, targetY, mapW, mapH)
    else
        tiles = {{x = targetX, y = targetY}}
    end
    local targets = {}
    local spatialHash = self.world:getSpatialHash()
    local isSolid = function(x, y)
        return terrain and terrain:isSolid(x, y) or false
    end
    for _, tile in ipairs(tiles or {}) do
        if Coordinates.hasLineOfSight(targetX, targetY, tile.x, tile.y, isSolid) then
            for _, targetId in ipairs(spatialHash:getAt(tile.x, tile.y) or {}) do
                if self.world.components.Stats and self.world.components.Stats[targetId]
                    and (targetId ~= context.source or ability.targetType == AbilityDef.TargetType.SELF) then
                    targets[targetId] = true
                end
            end
        end
    end
    local targetList = {}
    for targetId in pairs(targets) do targetList[#targetList + 1] = targetId end
    table.sort(targetList)
    if #targetList == 0 and not ability.allowEmptyTargets and not context.allowEmptyTargets then
        return nil, "No valid targets"
    end
    return targetList
end

local _ruleEngineApplyWeaponHitProcs
function _ruleEngineApplyAbility(self, sourceId, ability, targetX, targetY, context)
    context = context or {}
    context.terrain = context.terrain or Terrain.get(self.world)
    if not context.targets then
        context.source = sourceId
        context.sourceId = sourceId
        context.targetX = targetX
        context.targetY = targetY
        context.mapWidth = context.terrain and context.terrain.width or 0
        context.mapHeight = context.terrain and context.terrain.height or 0
        local targets, reason = _ruleEngineResolveAbilityTargets(self, ability, context)
        if not targets then return false, {}, reason end
        context.targets = targets
    end

    local hooks = self.abilityHooks[ability.id] or {}
    local outcomes = {}
    for _, targetId in ipairs(context.targets) do
        context.target = targetId
        context.targetId = targetId
        local lastDamageHit = nil
        local attackWeaponId
        for _, effectId in ipairs(ability.effects or {}) do
            local effect = self.effects[effectId]
            context.effectId = effectId
            context.effect = effect
            if not (lastDamageHit == false and effect and not effect.applyOnMiss) then
                local result = _ruleEngineApplyEffect(self, effectId, sourceId, targetId, {
                    abilityId = ability.id, castId = context.castId, attackId = context.castId,
                    armorPenBonus = context.armorPenBonus, armorPenPercent = context.armorPenPercent,
                    damageScale = context.damageScale, weaponDamageScale = context.weaponDamageScale,
                    finalDamageScale = context.finalDamageScale,
                    hitBonus = context.hitBonus, critBonus = context.critBonus,
                    flatDamageBonus = context.flatDamageBonus,
                    limbDamageBonus = context.limbDamageBonus,
                    isSecondary = context.isSecondary,
                    attackWeaponId = attackWeaponId,
                })
                if effect and effect.type == EffectDef.Type.DAMAGE then
                    lastDamageHit = result and result.hit == true
                    if lastDamageHit then
                        attackWeaponId = result.attackWeaponId
                        result.target = targetId
                        result.source = sourceId
                        result.abilityId = ability.id
                        result.castId = context.castId
                        result.effectId = effectId
                        outcomes[#outcomes + 1] = result
                        if not result.isSecondary and not ability.noWeaponHitProcs and not effect.noWeaponHitProcs then
                            _ruleEngineApplyWeaponHitProcs(self, sourceId, targetId, result, {
                                limbDamageBonus = context.limbDamageBonus,
                                staggerRate = context.staggerRate,
                            })
                        end
                        if not result.isSecondary or context.repeatAbilityHooks then
                            if hooks.onHit then hooks.onHit(self, context, result) end
                        end
                    end
                end
            end
        end
    end
    context.outcomes = outcomes
    return (#context.targets > 0 or ability.allowEmptyTargets == true or context.allowEmptyTargets == true), outcomes
end

function _ruleEngineApplyEffect(self, effectId, sourceId, targetId, options)
    options = options or {}
    local effect = self.effects[effectId]
    if not effect then
        return {hit = false, success = false, reason = "unknown_effect"}
    end
    local result = options.result or {}
    local triggerChance = effect.chanceFormula
        and _ruleEngineEvaluateChanceFormula(self, sourceId, effect.chanceFormula)
        or effect.chance
    if triggerChance ~= nil and effect.type ~= EffectDef.Type.BUFF
        and effect.type ~= EffectDef.Type.DEBUFF and effect.type ~= EffectDef.Type.KNOCKBACK then
        if math.random() >= triggerChance then
            result.hit = false
            result.success = false
            result.reason = "proc_chance"
            return result
        end
    end

    local request = {
        source = sourceId,
        target = targetId,
        effectId = effectId,
        abilityId = options.abilityId,
        castId = options.castId,
        attackId = options.attackId,
        attackWeaponId = options.attackWeaponId,
        baseValue = options.baseValue ~= nil and options.baseValue or effect.value,
        damageType = options.damageType or effect.damageType,
        duration = options.duration ~= nil and options.duration or effect.duration,
        result = result,
        damageScale = options.damageScale,
        weaponDamageScale = options.weaponDamageScale,
        finalDamageScale = options.finalDamageScale,
        flatDamageBonus = options.flatDamageBonus,
        limbDamageBonus = options.limbDamageBonus,
        hitBonus = (effect.hitBonus or 0) + (options.hitBonus or 0),
        critBonus = (effect.critBonus or 0) + (options.critBonus or 0),
        armorPenBonus = (effect.armorPenBonus or 0) + (options.armorPenBonus or 0),
        armorPenPercent = options.armorPenPercent,
        isDot = options.isDot or false,
        cannotMiss = options.cannotMiss or false,
        isCollision = options.isCollision or false,
        isSecondary = options.isSecondary or false,
        attackDamage = options.attackDamage,
        chance = options.chance ~= nil and options.chance or triggerChance,
    }

    if effect.type == EffectDef.Type.DAMAGE then
        if self.events then
            self.events:emit("DamageRequest", request)
        else
            _ruleEngineProcessDamage(self, request)
        end
        return result
    elseif effect.type == EffectDef.Type.HEAL then
        if self.events then self.events:emit("HealRequest", request)
        else _ruleEngineProcessHeal(self, request) end
        return result
    elseif effect.type == EffectDef.Type.RESTORE_ENERGY then
        if self.events then self.events:emit("EnergyRestoreRequest", request)
        else _ruleEngineProcessEnergyRestore(self, request) end
        return result
    elseif effect.type == EffectDef.Type.BUFF or effect.type == EffectDef.Type.DEBUFF then
        if effect.buffId then
            request.buffId = effect.buffId
            request.chance = triggerChance
            if self.events then self.events:emit("BuffApplyRequest", request)
            else _ruleEngineProcessBuffApply(self, request) end
        end
        return result
    elseif effect.type == EffectDef.Type.KNOCKBACK then
        request.distance = effect.value or 1
        if self.events then self.events:emit("KnockbackRequest", request)
        else _ruleEngineProcessKnockback(self, request) end
        return result
    end
    result.success = false
    result.reason = "unsupported_effect_type"
    return result
end

-- Get WeaponSystem reference from world (lazy cache)
-- @param self RuleEngine instance
-- @return WeaponSystem table or nil
function _ruleEngineGetWeaponSystem(self)
    if not self._weaponSystem then
        self._weaponSystem = self.world:getSystem("WeaponSystem")
    end
    return self._weaponSystem
end

-- Get TweenSystem reference from world (lazy cache)
function _ruleEngineGetTweenSystem(self)
    if not self._tweenSystem then
        self._tweenSystem = self.world:getSystem("TweenSystem")
    end
    return self._tweenSystem
end

function _ruleEngineGetResolvedWeaponStats(self, entityId)
    local system = _ruleEngineGetWeaponSystem(self)
    if system and system.getResolvedStats then
        local resolved = system:getResolvedStats(entityId)
        local definition = system.getDefinition and system:getDefinition(resolved.weaponId)
            or WeaponDef.builtin[resolved.weaponId] or WeaponDef.builtin.fists
        resolved.tags = resolved.tags or (definition and definition.tags) or {}
        return resolved
    end
    local component = self.world.components.Weapon and self.world.components.Weapon[entityId]
    local weaponId = component and component.weaponId or "fists"
    local definition = WeaponDef.builtin[weaponId] or WeaponDef.builtin.fists
    local resolved = {weaponId = weaponId, tags = definition.tags or {}}
    for field, fallback in pairs(definition) do
        if field ~= "id" and field ~= "name" and field ~= "description" and field ~= "tags" then
            resolved[field] = component and component[field] ~= nil and component[field] or fallback
        end
    end
    return resolved
end

local function _ruleEngineHasBuff(self, entityId, buffId)
    local buffs = _ruleEngineGetBuffsComponent(self, entityId)
    return buffs and buffs.activeBuffs and buffs.activeBuffs[buffId] ~= nil
end

local function _ruleEngineIsWeakened(self, entityId)
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    return _ruleEngineHasBuff(self, entityId, "weakened")
        or (stats and stats.modifiers and stats.modifiers.weakened ~= nil) or false
end

local function _ruleEngineRefreshLimbModifiers(self, targetId, limbs)
    local counts = {head = 0, arm = 0, leg = 0}
    for part, state in pairs((limbs and limbs.parts) or {}) do
        if state.crippled then
            if part == "head" then counts.head = counts.head + 1
            elseif part:find("Arm") then counts.arm = counts.arm + 1
            elseif part:find("Leg") then counts.leg = counts.leg + 1 end
        end
    end
    local stats = _ruleEngineGetStatsComponent(self, targetId)
    if not stats then return end
    stats.modifiers = stats.modifiers or {}
    local modifiers = {
        hitRate = counts.head * -5 + counts.arm * -4,
        controlResistance = counts.head * -0.1,
        blockChance = counts.arm * -2,
        blockPower = counts.arm * -2,
        dodge = counts.leg * -5,
    }
    if counts.head + counts.arm + counts.leg > 0 then
        stats.modifiers.limb_damage = modifiers
    else
        stats.modifiers.limb_damage = nil
    end
    _ruleEngineRecalculateStats(self, targetId)
end

function _ruleEngineDamageLimb(self, targetId, amount, preferredPart, sourceId)
    if (amount or 0) <= 0 then return nil end
    local limbs = self.world.components.LimbDamage and self.world.components.LimbDamage[targetId]
    if not limbs then
        limbs = LimbDamage.create()
        self.world:addComponent(targetId, "LimbDamage", limbs)
    end
    limbs.parts = limbs.parts or {}
    for _, part in ipairs(LimbDamage.parts) do
        if not limbs.parts[part] then limbs.parts[part] = {damage = 0, crippled = false} end
    end
    local selected = preferredPart and limbs.parts[preferredPart] and not limbs.parts[preferredPart].crippled
        and preferredPart or nil
    if not selected then
        local lowestDefense
        for _, part in ipairs(LimbDamage.parts) do
            local state = limbs.parts[part]
            local defense = state and state.defense or 0
            if state and not state.crippled and (lowestDefense == nil or defense < lowestDefense) then
                selected, lowestDefense = part, defense
            end
        end
    end
    if not selected then return {part = nil, crippled = false, damage = 0} end
    local state = limbs.parts[selected]
    state.damage = (state.damage or 0) + amount
    state.lastSource = sourceId or state.lastSource
    local wasCrippled = state.crippled == true
    if state.damage >= LimbDamage.threshold then state.crippled = true end
    local result = {
        part = selected, damage = amount, totalDamage = state.damage,
        crippled = state.crippled and not wasCrippled,
    }
    if result.crippled then
        _ruleEngineRefreshLimbModifiers(self, targetId, limbs)
        if self.events then
            self.events:emit("LimbCrippled", {
                entity = targetId, part = selected, source = sourceId or state.lastSource,
            })
        end
    end
    return result
end

_ruleEngineApplyWeaponHitProcs = function(self, sourceId, targetId, outcome, options)
    if not outcome or not outcome.hit or outcome.isSecondary then return end
    local targetStats = _ruleEngineGetStatsComponent(self, targetId)
    if not targetStats or targetStats.current.hp <= 0 then return end
    local weapon = _ruleEngineGetResolvedWeaponStats(self, sourceId)
    local limbDamage = (weapon.limbDamage or 0) + ((options and options.limbDamageBonus) or 0)
    if limbDamage > 0 and not outcome.wasBlocked then
        local limb = _ruleEngineDamageLimb(self, targetId, limbDamage, nil, sourceId)
        if limb then
            outcome.limbPart = limb.part
            outcome.limbDamage = limb.damage
            outcome.crippledLimb = limb.crippled and limb.part or nil
        end
    end
    local function applyStatus(buffId, chance, procName)
        if not chance or chance <= 0 then return end
        local request = {
            source = sourceId, target = targetId, buffId = buffId,
            duration = buffId == "bleeding" and 3 or 1,
            attackWeaponId = outcome.attackWeaponId, abilityId = outcome.abilityId,
            attackId = outcome.attackId, castId = outcome.castId,
            chance = chance, result = {},
        }
        if self.events then self.events:emit("BuffApplyRequest", request)
        else _ruleEngineProcessBuffApply(self, request) end
        if request.result.success and self.events then
            self.events:emit("WeaponHitProc", {
                source = sourceId, target = targetId, weaponId = weapon.weaponId,
                proc = procName, buffId = buffId,
                abilityId = outcome.abilityId, attackId = outcome.attackId,
            })
        end
    end
    applyStatus("bleeding", weapon.bleedChance, "bleed")
    local stats = _ruleEngineGetStatsComponent(self, sourceId)
    local computed = stats and stats.computed or {}
    local staggerRate = options and options.staggerRate or weapon.staggerRate
    applyStatus("stunned", staggerRate + weapon.stunRate + (computed.stunRate or 0), "stagger")
    local knockbackRate = weapon.knockbackRate + (computed.knockbackRate or 0)
    if knockbackRate > 0 and math.random() < knockbackRate then
        local request = {
            source = sourceId, target = targetId, distance = 1,
            attackDamage = outcome.actualDamage, abilityId = outcome.abilityId,
            attackId = outcome.attackId, castId = outcome.castId,
            attackWeaponId = outcome.attackWeaponId,
        }
        if self.events then self.events:emit("KnockbackRequest", request)
        else _ruleEngineProcessKnockback(self, request) end
    end
end

function _ruleEngineEvaluateFormula(self, sourceId, formula, targetId, weaponDamageScale)
    local damage = 0
    local stats = _ruleEngineGetStatsComponent(self, sourceId)
    local weapon = sourceId and _ruleEngineGetResolvedWeaponStats(self, sourceId) or nil
    if formula.targetMaxHpPercent then
        local targetStats = _ruleEngineGetStatsComponent(self, targetId)
        damage = damage + ((targetStats and targetStats.max.hp or 0) * formula.targetMaxHpPercent)
    end
    local weaponDamage = (weapon and weapon.baseDamage or 2) * (formula.basePercent or 0)
    if weapon and formula.targetMaxHpPercent == nil then
        weaponDamage = weaponDamage + (weapon.physicalDamageBonus or 0)
    end
    damage = damage + weaponDamage * (weaponDamageScale or 1)
    for _, scale in ipairs(formula.statScaling or {}) do
        damage = damage + ((stats and stats.base[scale.stat]) or 0) * (scale.multiplier or 1)
    end
    damage = damage + (formula.flatBonus or 0)
    return math.floor(damage)
end

function _ruleEngineEvaluateChanceFormula(self, entityId, formula)
    local chance = formula.basePercent or 0
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    for _, scale in ipairs(formula.statScaling or {}) do
        chance = chance + ((stats and stats.base[scale.stat]) or 0) * (scale.multiplier or 0)
    end
    return math.max(0, math.min(chance, 1.0))
end

local function _ruleEngineResolveRawDamage(self, data, effect)
    if effect and effect.valueFormula then
        return _ruleEngineEvaluateFormula(self, data.source, effect.valueFormula, data.target, data.weaponDamageScale)
    end
    if data.baseValue ~= nil then return data.baseValue end
    if effect then return effect.value or 0 end
    return 0
end

local function _ruleEngineGetDamageResistance(targetStats, damageType)
    local field
    if damageType == EffectDef.DamageType.FIRE or damageType == EffectDef.DamageType.ICE
        or damageType == EffectDef.DamageType.LIGHTNING or damageType == EffectDef.DamageType.ARCANE then
        field = "magicResistance"
    elseif damageType == EffectDef.DamageType.POISON then
        field = "naturalResistance"
    elseif damageType == EffectDef.DamageType.DARK then
        field = "darkResistance"
    end
    if not field then return 0 end
    return math.max(0, math.min(0.75, (targetStats.computed and targetStats.computed[field]) or 0))
end

function _ruleEngineProcessDamage(self, data)
    data.result = data.result or {}
    local result = data.result
    local targetStats = _ruleEngineGetStatsComponent(self, data.target)
    if not targetStats then
        result.hit, result.success, result.reason = false, false, "no_target_stats"
        return
    end
    if targetStats.current.hp <= 0 then
        result.hit, result.success, result.reason = false, false, "target_dead"
        return
    end

    local sourceStats = data.source and _ruleEngineGetStatsComponent(self, data.source) or nil
    local effect = self.effects[data.effectId]
    local weapon = data.source and _ruleEngineGetResolvedWeaponStats(self, data.source) or nil
    local damageType = data.damageType or (effect and effect.damageType) or EffectDef.DamageType.PHYSICAL
    local bypassCombatChecks = data.isDot or data.cannotMiss or data.isCollision
    local isPhysical = damageType == EffectDef.DamageType.PHYSICAL
    local attackWeaponId = data.attackWeaponId
        or (isPhysical and not bypassCombatChecks and weapon and weapon.weaponId or nil)
    local wasBlocked, blockPower = false, nil
    local wasCrit = false
    local damage = _ruleEngineResolveRawDamage(self, data, effect)
    if isPhysical and not bypassCombatChecks then
        local hitChance = 80
            + ((sourceStats and sourceStats.computed.hitRate) or 0)
            + ((weapon and weapon.hitRate) or 0)
            + (data.hitBonus or (effect and effect.hitBonus) or 0)
            - (targetStats.computed.dodge or 0)
        hitChance = math.max(15, math.min(98, hitChance))
        local hitRoll = math.random() * 100
        if hitRoll >= hitChance then
            result.hit = false
            result.success = false
            result.reason = "dodge"
            result.hitChance = hitChance
            result.weaponId = weapon and weapon.weaponId
            if self.events then
                self.events:emit("AttackMissed", {
                    source = data.source,
                    target = data.target,
                    reason = "dodge",
                    abilityId = data.abilityId,
                    effectId = data.effectId,
                    hitChance = hitChance,
                    attackId = data.attackId,
                    castId = data.castId,
                    isSecondary = data.isSecondary == true,
                })
            end
            return
        end

        local strength = (sourceStats and sourceStats.base.strength) or 10
        local strengthMultiplier = math.max(0.5, 1 + (strength - 10) * 0.01)
        damage = damage * strengthMultiplier
            + ((sourceStats and sourceStats.computed.physicalDamageBonus) or 0)
            + (data.flatDamageBonus or 0)
        if data.damageScale then damage = damage * data.damageScale end
        if data.source and _ruleEngineIsWeakened(self, data.source) then
            damage = damage * 0.91
        end
        if _ruleEngineIsWeakened(self, data.target) then
            damage = damage * 1.06
        end

        local defense = (targetStats.computed.defense or 0)
            * (1 - math.max(0, math.min(1, data.armorPenPercent or 0)))
        local armorPen = (weapon and weapon.armorPenetration or 0)
            + (sourceStats and sourceStats.computed.armorPenetration or 0)
            + (data.armorPenBonus or (effect and effect.armorPenBonus) or 0)
        damage = math.max(1, math.floor(damage - math.max(0, defense - armorPen)))

        -- WeaponDefinition.blockChance is fractional; computed/stat modifier values are points.
        local defenderWeapon = _ruleEngineGetResolvedWeaponStats(self, data.target)
        local blockChance = (targetStats.computed.blockChance or 0)
            + ((defenderWeapon and defenderWeapon.blockChance) or 0) * 100
        blockChance = math.max(0, math.min(75, blockChance))
        if math.random() * 100 < blockChance then
            wasBlocked = true
            blockPower = (targetStats.computed.blockPower or 0)
                + ((defenderWeapon and defenderWeapon.blockPower) or 0)
            damage = math.max(1, damage - math.max(1, blockPower))
        else
            local critChance = (sourceStats and sourceStats.computed.critChance) or 0.05
            critChance = critChance + ((weapon and weapon.critChance) or 0)
                + (data.critBonus or (effect and effect.critBonus) or 0)
            critChance = math.max(0, math.min(0.85, critChance))
            if math.random() < critChance then
                wasCrit = true
                local critMultiplier = ((sourceStats and sourceStats.computed.critMultiplier) or 1.5)
                    + ((weapon and weapon.critDamageBonus) or 0)
                damage = math.floor(damage * critMultiplier)
            end
        end

        local damageReduction = math.max(0, math.min(0.75, targetStats.computed.damageReduction or 0))
        damage = math.max(1, math.floor(damage * (1 - damageReduction)))
        if data.finalDamageScale then damage = math.max(1, math.floor(damage * data.finalDamageScale)) end
    elseif not bypassCombatChecks then
        if data.flatDamageBonus then damage = damage + data.flatDamageBonus end
        if data.damageScale then damage = damage * data.damageScale end
        local damageReduction = math.max(0, math.min(0.75, targetStats.computed.damageReduction or 0))
        damage = math.max(1, math.floor(damage * (1 - damageReduction)))
        local resistance = _ruleEngineGetDamageResistance(targetStats, damageType)
        damage = math.max(1, math.floor(damage * (1 - resistance)))
        if data.finalDamageScale then damage = math.max(1, math.floor(damage * data.finalDamageScale)) end
    else
        if data.damageScale then damage = damage * data.damageScale end
        if data.isDot then
            local reduction = math.max(0, math.min(0.75, targetStats.computed.damageReduction or 0))
            local resistance = _ruleEngineGetDamageResistance(targetStats, damageType)
            damage = damage * (1 - reduction) * (1 - resistance)
        end
        damage = math.max(1, math.floor(damage))
    end

    -- Shield absorption follows the resolved attack, defense, block, crit, and DR stages.
    local shield = targetStats.modifiers and targetStats.modifiers.shield
    local shieldAvailable = shield and shield.damageAbsorb or 0
    local shieldAbsorbed = math.min(math.max(0, damage), math.max(0, shieldAvailable))
    if shieldAbsorbed > 0 then
        damage = damage - shieldAbsorbed
        local remaining = shieldAvailable - shieldAbsorbed
        if remaining <= 0 then
            _ruleEngineRemoveBuff(self, data.target, "shield", "absorbed")
        else
            shield.damageAbsorb = remaining
            local shieldData = self.world.components.Buffs
                and self.world.components.Buffs[data.target]
                and self.world.components.Buffs[data.target].activeBuffs.shield
            if shieldData then
                local perStack = self.buffs.shield and self.buffs.shield.statModifiers.damageAbsorb or 10
                shieldData.stacks = math.ceil(remaining / perStack)
            end
            _ruleEngineRecalculateStats(self, data.target)
        end
    end

    local oldHealth = targetStats.current.hp
    targetStats.current.hp = math.max(0, oldHealth - damage)
    local actualDamage = oldHealth - targetStats.current.hp
    result.hit = true
    result.success = true
    result.amount = damage + shieldAbsorbed
    result.actualDamage = actualDamage
    result.newHealth = targetStats.current.hp
    result.wasBlocked = wasBlocked
    result.blocked = shieldAbsorbed
    result.wasCrit = wasCrit
    result.isDot = data.isDot or false
    result.isCollision = data.isCollision or false
    result.isSecondary = data.isSecondary or false
    result.damageType = damageType
    result.weaponId = weapon and weapon.weaponId
    result.attackWeaponId = attackWeaponId
    result.attackDamage = data.attackDamage or actualDamage
    result.abilityId = data.abilityId
    result.attackId = data.attackId
    local activeBuffs = _ruleEngineGetBuffsComponent(self, data.target)
    activeBuffs = activeBuffs and activeBuffs.activeBuffs or nil
    for buffId, activeBuff in pairs(activeBuffs or {}) do
        local buff = self.buffs[buffId]
        if buff and buff.accumulatesIncomingDamage then
            activeBuff.storedDamage = (activeBuff.storedDamage or 0) + actualDamage
        end
    end
    local heroicChance = targetStats.computed.heroicChance or 0
    if not targetStats._heroicTriggered and targetStats.current.hp > 0
        and (targetStats.max.hp or 0) > 0
        and targetStats.current.hp <= targetStats.max.hp * 0.25
        and heroicChance > 0 and math.random() < math.min(1, heroicChance) then
        targetStats._heroicTriggered = true
        local request = {
            source = data.target, target = data.target, buffId = "heroic",
            duration = 2, result = {},
        }
        if self.events then self.events:emit("BuffApplyRequest", request)
        else _ruleEngineProcessBuffApply(self, request) end
    end

    local targetAI = self.world.components.AIState and self.world.components.AIState[data.target]
    local sourceIsPlayer = data.source and self.world.components.Player and self.world.components.Player[data.source]
    local sourcePos = data.source and self.world.components.Position and self.world.components.Position[data.source]
    if targetAI and sourceIsPlayer and sourcePos then
        targetAI.state = "chasing"
        targetAI.targetX = sourcePos.x
        targetAI.targetY = sourcePos.y
    end
    local blockEvent
    if self.events then
        self.events:emit("DamageDealt", {
            source = data.source,
            target = data.target,
            amount = result.amount,
            actualDamage = actualDamage,
            damageType = damageType,
            blocked = shieldAbsorbed,
            wasBlocked = wasBlocked,
            wasCrit = wasCrit,
            isDot = result.isDot,
            isCollision = result.isCollision,
            isSecondary = result.isSecondary,
            attackId = data.attackId,
            castId = data.castId,
            attackWeaponId = attackWeaponId,
            abilityId = data.abilityId,
            effectId = data.effectId,
            newHealth = targetStats.current.hp,
            attackDamage = result.attackDamage,
        })
        if wasBlocked then
            blockEvent = {
                source = data.source, target = data.target, abilityId = data.abilityId,
                effectId = data.effectId, attackId = data.attackId, castId = data.castId,
                actualDamage = actualDamage, blockPower = blockPower,
                isSecondary = data.isSecondary == true,
            }
            self.events:emit("AttackBlocked", blockEvent)
        end
    end
    local counterChance = targetStats.computed.counterChance or 0
    local defenderPos = self.world.components.Position and self.world.components.Position[data.target]
    local attackerPos = data.source and self.world.components.Position and self.world.components.Position[data.source]
    local attackerStats = data.source and _ruleEngineGetStatsComponent(self, data.source) or nil
    if wasBlocked and not data.isSecondary and not (blockEvent and blockEvent.riposte)
        and targetStats.current.hp > 0
        and counterChance > 0 and defenderPos and attackerPos
        and attackerStats and attackerStats.current.hp > 0
        and math.max(math.abs(defenderPos.x - attackerPos.x), math.abs(defenderPos.y - attackerPos.y)) <= 1
        and math.random() < math.min(1, counterChance) then
        local counter = _ruleEngineApplyEffect(self, "counter_attack", data.target, data.source, {
            abilityId = "counter_attack", attackId = data.attackId, castId = data.castId, isSecondary = true,
        })
        if self.events and counter and counter.hit then
            self.events:emit("CounterAttackTriggered", {
                source = data.target, target = data.source, attackId = data.attackId, castId = data.castId,
            })
        end
    end
    _ruleEngineCheckDeath(self, data.target, data.source, data.abilityId, data.attackId, data.castId, attackWeaponId)
end

function _ruleEngineProcessHeal(self, data)
    data.result = data.result or {}
    local stats = _ruleEngineGetStatsComponent(self, data.target)
    if not stats then
        data.result.success, data.result.reason = false, "no_target_stats"
        return
    end
    local amount = math.max(0, data.baseValue or 0)
    local heal = math.max(0, math.min(amount, (stats.max.hp or 0) - stats.current.hp))
    stats.current.hp = stats.current.hp + heal
    data.result.success = heal > 0
    data.result.restored = heal
    data.result.actualHeal = heal
    data.result.newHealth = stats.current.hp
    if heal <= 0 then data.result.reason = "at_max" end
    if heal > 0 and self.events then
        self.events:emit("HealingApplied", {
            source = data.source,
            target = data.target,
            effectId = data.effectId,
            amount = heal,
            actualHeal = heal,
            newHealth = stats.current.hp,
        })
    end
end

function _ruleEngineProcessEnergyRestore(self, data)
    data.result = data.result or {}
    local stats = _ruleEngineGetStatsComponent(self, data.target)
    if not stats then
        data.result.success, data.result.reason = false, "no_target_stats"
        return
    end
    local amount = math.max(0, data.baseValue or 0)
    local restored = math.max(0, math.min(amount, (stats.max.energy or 0) - stats.current.energy))
    stats.current.energy = stats.current.energy + restored
    data.result.success = restored > 0
    data.result.restored = restored
    data.result.actualAmount = restored
    data.result.newEnergy = stats.current.energy
    if restored <= 0 then data.result.reason = "at_max" end
    if restored > 0 and self.events then
        self.events:emit("EnergyRestored", {
            source = data.source,
            target = data.target,
            effectId = data.effectId,
            amount = restored,
            actualAmount = restored,
            newEnergy = stats.current.energy,
        })
    end
end

local function _ruleEngineCopyNumbers(source)
    local copy = {}
    for key, value in pairs(source or {}) do
        if type(value) == "number" then copy[key] = value end
    end
    return copy
end

function _ruleEngineRecalculateStats(self, entityId, progressionDelta)
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    if not stats then return false, "Entity has no Stats component" end
    stats.base = stats.base or {}
    stats.current = stats.current or {}
    stats.max = stats.max or {}
    stats.computed = stats.computed or {}
    stats.modifiers = stats.modifiers or {}

    local computedDefaults = {
        weaponDamagePercent = 0, physicalDamageBonus = 0, blockChance = 0, blockPower = 0,
        dodge = 0, hitRate = 0, handsPower = 0, critChance = 0.05, critMultiplier = 1.5,
        fieldOfView = 8, naturalResistance = 0, controlResistance = 0, magicPower = 0,
        magicResistance = 0, darkResistance = 0, heroicChance = 0, counterChance = 0,
        stunRate = 0, knockbackRate = 0, damageAbsorb = 0, armorPenetration = 0,
        damageReduction = 0, defense = 0,
    }
    for key, value in pairs(computedDefaults) do
        if stats.computed[key] == nil then stats.computed[key] = value end
    end
    if not stats._baseComputed then stats._baseComputed = _ruleEngineCopyNumbers(stats.computed) end
    if not stats._baseAttributes then stats._baseAttributes = _ruleEngineCopyNumbers(stats.base) end
    if stats._baseMaxHp == nil then stats._baseMaxHp = stats.max.hp or 0 end
    if stats._baseMaxEnergy == nil then stats._baseMaxEnergy = stats.max.energy or 0 end
    stats._progressionDeltas = stats._progressionDeltas or {maxHp = 0, maxEnergy = 0}
    if progressionDelta then
        stats._progressionDeltas.maxHp = stats._progressionDeltas.maxHp + (progressionDelta.maxHp or 0)
        stats._progressionDeltas.maxEnergy = stats._progressionDeltas.maxEnergy + (progressionDelta.maxEnergy or 0)
    end

    stats.computed = _ruleEngineCopyNumbers(stats._baseComputed)
    local strength = math.max(0, stats.base.strength or 0)
    local agility = math.max(0, stats.base.agility or 0)
    local sensing = math.max(0, stats.base.sensing or 0)
    local spirit = math.max(0, stats.base.spirit or 0)
    local magic = math.max(0, stats.base.magic or 0)
    stats.computed.tenacity = stats.base.tenacity or 0
    stats.computed.weaponDamagePercent = (stats.computed.weaponDamagePercent or 0) + strength * 0.01
    stats.computed.blockChance = (stats.computed.blockChance or 0) + strength * 1.5
    stats.computed.blockPower = (stats.computed.blockPower or 0) + strength
    stats.computed.dodge = (stats.computed.dodge or 0) + agility
    stats.computed.hitRate = (stats.computed.hitRate or 0) + agility
    stats.computed.handsPower = (stats.computed.handsPower or 0) + agility * 0.006
    stats.computed.critChance = (stats.computed.critChance or 0.05) + sensing * 0.01
    stats.computed.critMultiplier = (stats.computed.critMultiplier or 1.5) + sensing * 0.02
    stats.computed.fieldOfView = math.min(20, (stats.computed.fieldOfView or 0) + math.floor(sensing * 0.1))
    stats.computed.naturalResistance = (stats.computed.naturalResistance or 0) + spirit * 0.01
    stats.computed.magicPower = (stats.computed.magicPower or 0) + magic * 0.01

    local maxHp = stats._baseMaxHp + ((stats.base.spirit or 0) - (stats._baseAttributes.spirit or 0)) * 2
        + stats._progressionDeltas.maxHp
    local maxEnergy = stats._baseMaxEnergy + stats._progressionDeltas.maxEnergy
    for _, modifier in pairs(stats.modifiers) do
        for field, value in pairs(modifier) do
            if type(value) == "number" then
                if field == "maxHp" or field == "max.hp" then
                    maxHp = maxHp + value
                elseif field == "maxEnergy" or field == "max.energy" then
                    maxEnergy = maxEnergy + value
                elseif stats.computed[field] ~= nil then
                    stats.computed[field] = stats.computed[field] + value
                end
            end
        end
    end
    stats.computed.tenacity = math.max(0, stats.computed.tenacity)
    stats.computed.controlResistance = (stats.computed.controlResistance or 0) + stats.computed.tenacity * 0.01
    stats.max.hp = math.max(1, maxHp)
    stats.max.energy = math.max(0, maxEnergy)
    stats.current.hp = math.min(stats.current.hp or 0, stats.max.hp)
    stats.current.energy = math.min(stats.current.energy or 0, stats.max.energy)
    return true, stats
end

-- Private: Process buff apply
function _ruleEngineRemoveBuff(self, entityId, buffId, reason)
    local buffs = _ruleEngineGetBuffsComponent(self, entityId)
    if not buffs or not buffs.activeBuffs or not buffs.activeBuffs[buffId] then return false end
    local removed = buffs.activeBuffs[buffId]
    buffs.activeBuffs[buffId] = nil
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    if stats and stats.modifiers then
        stats.modifiers[buffId] = nil
        _ruleEngineRecalculateStats(self, entityId)
    end
    if self.events then
        local data = {entity = entityId, buffId = buffId, reason = reason or "removed"}
        self.events:emit("BuffRemoved", data)
        self.events:emit("StatusChanged", {
            entity = entityId, buffId = buffId, active = false,
            duration = removed.duration, reason = data.reason,
        })
        if reason == "expired" or reason == "absorbed" then
            self.events:emit("BuffExpired", data)
        end
    end
    return true, removed
end

local function _ruleEngineDeferNextTick(self, entityId)
    local isPlayer = self.world.components.Player and self.world.components.Player[entityId] ~= nil
    local turnSystem = self.world:getSystem("TurnSystem")
    if not isPlayer or not turnSystem then return false end
    if turnSystem.currentPhase == "enemy" then return true end
    return turnSystem.currentPhase == "processing"
        and not self._buffTickProcessedThisProcessing or false
end

function _ruleEngineProcessBuffApply(self, data)
    data.result = data.result or {}
    local buffDef = self.buffs[data.buffId]
    if not buffDef then
        data.result.success, data.result.reason = false, "unknown_buff"
        return
    end
    local chance = data.chance
    local controlledStatus = data.buffId == "stunned" or data.buffId == "confused"
    if controlledStatus then
        local stats = _ruleEngineGetStatsComponent(self, data.target)
        local resistance = stats and stats.computed.controlResistance or 0
        chance = (chance == nil and 1 or chance)
            * (1 - math.max(0, math.min(1, resistance)))
    end
    if chance ~= nil and (data.chance ~= nil or controlledStatus) then
        if math.random() >= chance then
            data.result.success, data.result.reason = false, "resisted"
            if self.events then
                self.events:emit("StatusResisted", {
                    source = data.source, target = data.target, buffId = data.buffId, chance = chance,
                })
            end
            return
        end
    end

    local buffs = _ruleEngineGetBuffsComponent(self, data.target)
    if not buffs then
        buffs = {activeBuffs = {}}
        self.world:addComponent(data.target, "Buffs", buffs)
    end
    buffs.activeBuffs = buffs.activeBuffs or {}
    local duration = data.duration
    if duration == nil then duration = buffDef.defaultDuration end
    local existing = buffs.activeBuffs[data.buffId]
    local isNew = existing == nil
    local deferTick = _ruleEngineDeferNextTick(self, data.target)
    local active
    if existing then
        if buffDef.stackType == BuffDef.StackType.STACK then
            existing.stacks = math.min(buffDef.maxStack, (existing.stacks or 1) + 1)
        else
            existing.stacks = 1
        end
        existing.duration = duration
        existing.source = data.source or existing.source
        existing.definition = buffDef
        existing.permanent = data.permanent or existing.permanent or false
        existing.freshTick = deferTick
        active = existing
    else
        active = {
            duration = duration,
            stacks = 1,
            source = data.source,
            definition = buffDef,
            permanent = data.permanent or false,
            freshTick = deferTick,
        }
        buffs.activeBuffs[data.buffId] = active
    end
    active.attackWeaponId = data.attackWeaponId
    active.abilityId, active.attackId, active.castId = data.abilityId, data.attackId, data.castId

    local stats = _ruleEngineGetStatsComponent(self, data.target)
    if stats then
        stats.modifiers = stats.modifiers or {}
        local suppliedModifiers = data.statModifiers or buffDef.statModifiers
        if suppliedModifiers and next(suppliedModifiers) then
            local effective = {}
            for field, value in pairs(suppliedModifiers) do
                effective[field] = value * (active.stacks or 1)
            end
            stats.modifiers[data.buffId] = effective
        else
            stats.modifiers[data.buffId] = nil
        end
        _ruleEngineRecalculateStats(self, data.target)
        if isNew and buffDef.resourceOnApply and next(buffDef.resourceOnApply) then
            stats._passiveResourceGrants = stats._passiveResourceGrants or {}
            for resource, amount in pairs(buffDef.resourceOnApply) do
                local maxValue = resource == "hp" and stats.max.hp or stats.max.energy
                if not active.permanent or not stats._passiveResourceGrants[data.buffId] then
                    stats.current[resource] = math.min(maxValue, (stats.current[resource] or 0) + amount)
                end
            end
            if active.permanent then stats._passiveResourceGrants[data.buffId] = true end
        end
    end

    data.result.success = true
    data.result.duration = active.duration
    data.result.stacks = active.stacks
    if self.events then
        local eventData = {
            source = data.source,
            entity = data.target,
            target = data.target,
            buffId = data.buffId,
            stacks = active.stacks,
            duration = active.duration,
            permanent = active.permanent,
        }
        self.events:emit("BuffAdded", eventData)
        self.events:emit("StatusApplied", eventData)
        self.events:emit("StatusChanged", {
            entity = data.target, buffId = data.buffId, active = true,
            duration = active.duration, stacks = active.stacks,
        })
    end
end

-- Inventory can check for an actual benefit before committing a controlled action.
function _ruleEngineCanUseConsumable(self, entityId, effectId, baseValue)
    local effect = self.effects[effectId]
    if not effect then return false, "unknown_effect" end
    local resource
    if effect.type == EffectDef.Type.HEAL then
        resource = "hp"
    elseif effect.type == EffectDef.Type.RESTORE_ENERGY then
        resource = "energy"
    else
        return false, "unsupported_consumable_effect"
    end
    for _, buffId in ipairs(effect.cures or {}) do
        if _ruleEngineHasBuff(self, entityId, buffId) then return true end
    end
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    if not stats then return false, "no_target_stats" end
    if stats.current[resource] >= (stats.max[resource] or 0) then return false, "at_max" end
    if (baseValue or effect.value or 0) <= 0 then return false, "no_effect" end
    return true
end

function _ruleEngineProcessConsumable(self, data)
    data.result = data.result or {}
    local effect = self.effects[data.effectId]
    local targetId = data.target or data.source
    if not effect then
        data.result.success, data.result.reason = false, "unknown_effect"
        return
    end
    local baseValue = data.baseValue
    if baseValue == nil then baseValue = effect.value or 0 end
    local cured = {}
    for _, buffId in ipairs(effect.cures or {}) do
        if _ruleEngineRemoveBuff(self, targetId, buffId, "cleansed") then
            cured[#cured + 1] = buffId
        end
    end
    local applied = {success = false}
    if effect.type == EffectDef.Type.HEAL then
        _ruleEngineProcessHeal(self, {
            source = data.source, target = targetId, effectId = data.effectId,
            baseValue = baseValue, result = applied,
        })
    elseif effect.type == EffectDef.Type.RESTORE_ENERGY then
        _ruleEngineProcessEnergyRestore(self, {
            source = data.source, target = targetId, effectId = data.effectId,
            baseValue = baseValue, result = applied,
        })
    else
        data.result.success, data.result.reason = false, "unsupported_consumable_effect"
        return
    end
    data.result.success = applied.success == true or #cured > 0
    data.result.restored = applied.restored or 0
    data.result.actualHeal = applied.actualHeal or 0
    data.result.actualAmount = applied.actualAmount or 0
    data.result.newHealth = applied.newHealth
    data.result.newEnergy = applied.newEnergy
    data.result.cured = cured
    if not data.result.success then data.result.reason = applied.reason or "no_effect" end
    if self.events then
        self.events:emit("ConsumableEffectResolved", {
            source = data.source, target = targetId, effectId = data.effectId,
            success = data.result.success, result = data.result,
        })
    end
end

-- Private: Check and handle death
function _ruleEngineCheckDeath(self, entityId, killerId, abilityId, attackId, castId, attackWeaponId)
    local stats = _ruleEngineGetStatsComponent(self, entityId)
    if not stats then return end

    if stats.current.hp <= 0 then
        if self.events then
            self.events:emit("EntityDied", {
                entity = entityId,
                killer = killerId,
                abilityId = abilityId,
                attackId = attackId,
                castId = castId,
                attackWeaponId = attackWeaponId,
            })
        end
    end
end

function _ruleEngineProcessBuffTick(self, data)
    if not data.entity or not data.effectId then return end
    local buffs = _ruleEngineGetBuffsComponent(self, data.entity)
    local buffData = buffs and buffs.activeBuffs and buffs.activeBuffs[data.buffId]
    local isDot = buffData and buffData.definition and buffData.definition.type == BuffDef.Type.DOT
    _ruleEngineApplyEffect(self, data.effectId, data.source, data.entity, {
        isDot = isDot == true,
        cannotMiss = true,
        attackWeaponId = buffData and buffData.attackWeaponId,
        abilityId = buffData and buffData.abilityId,
        attackId = buffData and buffData.attackId,
        castId = buffData and buffData.castId,
    })
end

function _ruleEngineRelocateEntity(self, entityId, x, y, options)
    options = options or {}
    local position = self.world.components.Position and self.world.components.Position[entityId]
    if not position then return false, "Entity has no Position component" end
    if x < 1 or y < 1 then return false, "Target out of bounds" end
    local terrain = Terrain.get(self.world)
    if terrain then
        if terrain.width and x > terrain.width then return false, "Target out of bounds" end
        if terrain.height and y > terrain.height then return false, "Target out of bounds" end
        if terrain:isSolid(x, y) then return false, "Target is blocked" end
    end
    if tileHasBlocker(self.world, entityId, x, y) then return false, "Target is occupied" end
    local oldX, oldY = position.x, position.y
    self.world:setComponent(entityId, "Position", {x = x, y = y})
    local tweenSystem = _ruleEngineGetTweenSystem(self)
    if tweenSystem then tweenSystem:startTween(entityId, oldX, oldY) end
    if self.events then
        self.events:emit("EntityRelocated", {
            entity = entityId, fromX = oldX, fromY = oldY, toX = x, toY = y,
            skipOpportunityAttack = options.skipOpportunityAttack == true,
        })
    end
    return true
end

function _ruleEngineProcessKnockback(self, data)
    data.result = data.result or {}
    local targetId = data.target
    local targetStats = _ruleEngineGetStatsComponent(self, targetId)
    if not targetId or (targetStats and targetStats.current.hp <= 0) then return end
    local targetPos = self.world.components.Position and self.world.components.Position[targetId]
    local sourcePos = self.world.components.Position and self.world.components.Position[data.source]
    if not targetPos or not sourcePos then return end

    local resistance = targetStats and targetStats.computed.controlResistance or 0
    local chance = (data.chance == nil and 1 or data.chance)
        * (1 - math.max(0, math.min(1, resistance)))
    if math.random() >= chance then
        data.result.success, data.result.reason = false, "resisted"
        if self.events then
            self.events:emit("KnockbackResisted", {
                source = data.source, target = targetId, chance = chance,
            })
        end
        return
    end

    local dx = targetPos.x > sourcePos.x and 1 or (targetPos.x < sourcePos.x and -1 or 0)
    local dy = targetPos.y > sourcePos.y and 1 or (targetPos.y < sourcePos.y and -1 or 0)
    if dx == 0 and dy == 0 then return end
    local terrain = Terrain.get(self.world)
    local mapW, mapH = terrain and terrain.width or 0, terrain and terrain.height or 0
    local currentX, currentY = targetPos.x, targetPos.y
    local collision
    for _ = 1, math.max(1, data.distance or 1) do
        local nextX, nextY = currentX + dx, currentY + dy
        if nextX < 1 or nextY < 1 or (mapW > 0 and nextX > mapW) or (mapH > 0 and nextY > mapH) then
            collision = {x = nextX, y = nextY, kind = "bounds"}
            break
        end
        if terrain and terrain:isSolid(nextX, nextY) then
            collision = {x = nextX, y = nextY, kind = "wall"}
            break
        end
        if tileHasBlocker(self.world, targetId, nextX, nextY) then
            collision = {x = nextX, y = nextY, kind = "entity"}
            break
        end
        currentX, currentY = nextX, nextY
    end

    local moved = currentX ~= targetPos.x or currentY ~= targetPos.y
    if moved then
        _ruleEngineRelocateEntity(self, targetId, currentX, currentY, {skipOpportunityAttack = true})
        if self.events then
            self.events:emit("KnockbackApplied", {
                source = data.source, target = targetId,
                fromX = targetPos.x, fromY = targetPos.y, toX = currentX, toY = currentY,
                abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
            })
        end
    end
    data.result.success = moved

    if collision then
        local attackerStats = _ruleEngineGetStatsComponent(self, data.source)
        local strength = attackerStats and attackerStats.base.strength or 10
        local agility = attackerStats and attackerStats.base.agility or 10
        local attackDamage = data.attackDamage or 0
        local collisionDamage = math.max(1, math.floor(attackDamage * 0.25
            * (1 + (strength - 10) * 0.02 + (agility - 10) * 0.01)))
        data.result.collision = collision
        data.result.collisionDamage = collisionDamage
        if self.events then
            self.events:emit("KnockbackCollision", {
                source = data.source, target = targetId,
                x = collision.x, y = collision.y, collisionType = collision.kind,
                collisionDamage = collisionDamage,
                abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
            })
            self.events:emit("DamageRequest", {
                source = data.source, target = targetId,
                baseValue = collisionDamage, damageType = EffectDef.DamageType.PHYSICAL,
                abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
                attackWeaponId = data.attackWeaponId,
                cannotMiss = true, isCollision = true, result = {},
            })
        else
            _ruleEngineProcessDamage(self, {
                source = data.source, target = targetId,
                baseValue = collisionDamage, damageType = EffectDef.DamageType.PHYSICAL,
                abilityId = data.abilityId, attackId = data.attackId, castId = data.castId,
                attackWeaponId = data.attackWeaponId,
                cannotMiss = true, isCollision = true, result = {},
            })
        end
        if collision.kind == "wall" then
            local stunRequest = {
                source = data.source, target = targetId, buffId = "stunned", duration = 1, chance = 0.5,
            }
            if self.events then self.events:emit("BuffApplyRequest", stunRequest)
            else _ruleEngineProcessBuffApply(self, stunRequest) end
        end
    end
end

-- Turn end processing (Orchestrator, emit events only)
function _ruleEngineOnTurnEnd(self)
    _ruleEngineReduceCooldowns(self)
    _ruleEngineProcessBuffTicks(self)
    self._buffTickProcessedThisProcessing = true

    if self.events then
        self.events:emit("CooldownsUpdated", {})
    end
end

-- Private: Reduce cooldowns for all entities
function _ruleEngineReduceCooldowns(self)
    if not self.world.components.Ability then return end

    for entityId, comp in pairs(self.world.components.Ability) do
        for abilityId, cd in pairs(comp.cooldowns) do
            if cd > 0 then
                local newCd = cd - 1
                local ability = self.abilities[abilityId]
                if ability and ability.maxCharges and ability.maxCharges > 0 then
                    local current = comp.charges and comp.charges[abilityId] or ability.maxCharges
                    if newCd <= 0 then
                        current = math.min(ability.maxCharges, current + 1)
                        comp.charges = comp.charges or {}
                        if current >= ability.maxCharges then
                            comp.charges[abilityId] = nil
                            comp.cooldowns[abilityId] = nil
                        else
                            comp.charges[abilityId] = current
                            comp.cooldowns[abilityId] = ability.chargeCooldown or ability.cooldown
                        end
                        if self.events then
                            self.events:emit("ChargeRecovered", {
                                entity = entityId, abilityId = abilityId,
                                charges = current, maxCharges = ability.maxCharges,
                            })
                        end
                    else
                        comp.cooldowns[abilityId] = newCd
                    end
                else
                    comp.cooldowns[abilityId] = newCd
                end
                if newCd == 0 and self.events then
                    self.events:emit("CooldownFinished", {
                        entity = entityId,
                        abilityId = abilityId,
                    })
                end
            end
        end
    end
end

function _ruleEngineProcessBuffTicks(self)
    if not self.world.components.Buffs then return end
    for entityId, buffs in pairs(self.world.components.Buffs) do
        local buffIds = {}
        for buffId in pairs((buffs and buffs.activeBuffs) or {}) do buffIds[#buffIds + 1] = buffId end
        table.sort(buffIds)
        for _, buffId in ipairs(buffIds) do
            local buffData = buffs.activeBuffs[buffId]
            if buffData and not buffData.permanent and buffData.duration ~= PERMANENT_BUFF_DURATION then
                if buffData.freshTick then
                    buffData.freshTick = false
                else
                    if buffData.duration > 0 and buffData.definition and buffData.definition.tickEffect then
                        local remaining = buffData.duration
                        if self.events then
                            self.events:emit("BuffTickRequest", {
                                entity = entityId, buffId = buffId,
                                effectId = buffData.definition.tickEffect,
                                source = buffData.source, stacks = buffData.stacks,
                            })
                        else
                            _ruleEngineProcessBuffTick(self, {
                                entity = entityId, buffId = buffId,
                                effectId = buffData.definition.tickEffect,
                                source = buffData.source, stacks = buffData.stacks,
                            })
                        end
                        if self.events then
                            self.events:emit("BuffTicked", {
                                entity = entityId, buffId = buffId,
                                duration = remaining, stacks = buffData.stacks,
                            })
                        end
                    end
                    buffData.duration = (buffData.duration or 0) - 1
                    if buffData.duration <= 0 then
                        _ruleEngineRemoveBuff(self, entityId, buffId, "expired")
                    else
                        if self.events then
                            self.events:emit("StatusChanged", {
                                entity = entityId, buffId = buffId, active = true,
                                duration = buffData.duration, stacks = buffData.stacks,
                            })
                        end
                    end
                end
            end
        end
    end
end

-- Get ability info
function _ruleEngineGetAbilityInfo(self, entityId, abilityId)
    local ability = self.abilities[abilityId]
    local comp = _ruleEngineGetAbilityComponent(self, entityId)

    -- Handle missing Ability component
    if not comp then
        return {
            definition = ability,
            currentCooldown = 0,
            canUse = false,
            reason = "Entity has no Ability component",
        }
    end

    -- Check if can use (already handles nil comp internally)
    local canUse, reason = _ruleEngineCanUse(self, entityId, abilityId)

    return {
        definition = ability,
        currentCooldown = comp.cooldowns[abilityId] or 0,
        availableCharges = ability and ability.maxCharges and ability.maxCharges > 0
            and ((comp.charges and comp.charges[abilityId]) or ability.maxCharges) or nil,
        maxCharges = ability and ability.maxCharges or nil,
        energyCost = _ruleEngineGetEnergyCost(self, entityId, abilityId),
        canUse = canUse,
        reason = reason,
    }
end

local function _ruleEnginePassiveRequirementsMet(self, entityId, ability)
    local required = ability.requiresWeaponTags or ability.requiredWeaponTags
    if not required or #required == 0 then return true end
    local weapon = _ruleEngineGetResolvedWeaponStats(self, entityId)
    local definition = WeaponDef.builtin[weapon.weaponId] or WeaponDef.builtin.fists
    local tags = weapon.tags or definition.tags or {}
    for _, requiredTag in ipairs(required) do
        if not _ruleEngineContainsTag(tags, requiredTag) then return false end
    end
    return true
end

function _ruleEngineApplyPassiveAbilities(self, entityId)
    local comp = _ruleEngineGetAbilityComponent(self, entityId)
    if not comp then return false end
    for abilityId in pairs(comp.abilities or {}) do
        local ability = self.abilities[abilityId]
        if ability and ability.mode == AbilityDef.Mode.PASSIVE and ability.passiveBuff then
            local buffs = _ruleEngineGetBuffsComponent(self, entityId)
            local active = buffs and buffs.activeBuffs and buffs.activeBuffs[ability.passiveBuff]
            if _ruleEnginePassiveRequirementsMet(self, entityId, ability) then
                if not active then
                    local request = {
                        source = entityId, target = entityId, buffId = ability.passiveBuff,
                        duration = PERMANENT_BUFF_DURATION, permanent = true,
                    }
                    if self.events then self.events:emit("BuffApplyRequest", request)
                    else _ruleEngineProcessBuffApply(self, request) end
                end
            elseif active and active.permanent then
                _ruleEngineRemoveBuff(self, entityId, ability.passiveBuff, "requirements_lost")
            end
        end
    end
    return true
end

function _ruleEngineRemovePassiveAbilities(self, entityId)
    local comp = _ruleEngineGetAbilityComponent(self, entityId)
    if not comp then return false end
    for abilityId in pairs(comp.abilities or {}) do
        local ability = self.abilities[abilityId]
        if ability and ability.mode == AbilityDef.Mode.PASSIVE and ability.passiveBuff then
            local buffs = _ruleEngineGetBuffsComponent(self, entityId)
            local active = buffs and buffs.activeBuffs and buffs.activeBuffs[ability.passiveBuff]
            if active and active.permanent then
                _ruleEngineRemoveBuff(self, entityId, ability.passiveBuff, "passive_removed")
            end
        end
    end
    return true
end

return {createRuleEngine = createRuleEngine}