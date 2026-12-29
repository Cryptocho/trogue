local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local WeaponDef = require("src.data.definitions.weapon")
local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Occupancy = require("src.core.occupancy")
local tileHasBlocker = Occupancy.tileHasBlocker
local ownerOf = Occupancy.ownerOf
local PERMANENT_BUFF_DURATION = -1

local function create(deps)
    local _ruleEngineAbilityActionType, _ruleEngineActionIsConfused, _ruleEngineActionLockReason, _ruleEngineApplyAbility
    local _ruleEngineApplyEffect, _ruleEngineApplyPassiveAbilities, _ruleEngineCanMoveTo, _ruleEngineCanUse
    local _ruleEngineCanUseConsumable, _ruleEngineCheckActionControl, _ruleEngineContainsTag, _ruleEngineEmitAbilityFailed
    local _ruleEngineGetAbilityInfo, _ruleEngineGetEnergyCost, _ruleEngineNormalizeAbilityTargets, _ruleEnginePassiveRequirementsMet
    local _ruleEngineProcessConsumable, _ruleEngineRemovePassiveAbilities, _ruleEngineResolveAbilityTargets, _ruleEngineTryUseAbility

    -- Check if ability can be used
    -- @param entityId number
    -- @param abilityId string
    -- @return boolean, string (canUse, reason)
    _ruleEngineCanUse = function(self, entityId, abilityId)
        local ability = self.abilities[abilityId]
        if not ability then
            return false, "Ability not found: " .. tostring(abilityId)
        end

        if ability.mode == AbilityDef.Mode.PASSIVE then
            return false, "Passive ability cannot be activated"
        end

        local comp = self:getAbilityComponent(entityId)
        if not comp then
            return false, "Entity has no Ability component"
        end

        -- Check if entity has this ability (O(1) lookup with Set)
        if not comp.abilities[abilityId] then
            return false, "Ability not learned"
        end

        local requiredTags = ability.requiresWeaponTags or ability.requiredWeaponTags
        if requiredTags and #requiredTags > 0 then
            local weapon = self:getResolvedWeaponStats(entityId)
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
        local stats = deps.getStatsComponent(self, entityId)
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

    _ruleEngineGetEnergyCost = function(self, entityId, abilityId)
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
    _ruleEngineActionIsConfused = function(actionType)
        return actionType == "move" or actionType == "movement" or actionType == "melee"
    end

    _ruleEngineCanMoveTo = function(self, entityId, x, y, context)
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

    _ruleEngineActionLockReason = function(self, activeBuffs)
        local buffIds = {}
        for buffId in pairs(activeBuffs) do
            local buff = self.buffs[buffId]
            if buff and buff.actionLockReason then buffIds[#buffIds + 1] = buffId end
        end
        table.sort(buffIds)
        local buff = buffIds[1] and self.buffs[buffIds[1]]
        return buff and buff.actionLockReason or nil
    end

    _ruleEngineCheckActionControl = function(self, entityId, actionType, context)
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
        local buffs = self:getBuffsComponent(entityId)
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
            local stats = deps.getStatsComponent(self, entityId)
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

    _ruleEngineEmitAbilityFailed = function(self, entityId, abilityId, reason, extra)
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

    _ruleEngineAbilityActionType = function(self, ability)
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

    _ruleEngineNormalizeAbilityTargets = function(self, entries)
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
                        local owner = ownerOf(self.world, nearbyId)
                        if self.world.components.Stats and self.world.components.Stats[owner] then
                            found[owner] = true
                        end
                    end
                end
            end
            if entityId then entityId = ownerOf(self.world, entityId) end
            if entityId and self.world.components.Stats and self.world.components.Stats[entityId] then
                found[entityId] = true
            end
        end
        local normalized = {}
        for entityId in pairs(found) do
            local stats = deps.getStatsComponent(self, entityId)
            if not self.world:hasComponent(entityId, "ShouldDespawn")
                and stats.current and (stats.current.hp or 0) > 0 then
                normalized[#normalized + 1] = entityId
            end
        end
        table.sort(normalized)
        return normalized
    end

    _ruleEngineTryUseAbility = function(self, entityId, abilityId, targetX, targetY, actionToken, isReaction)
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
                self:relocateEntity(entityId, control.stumbleX, control.stumbleY, {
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
        local stats = deps.getStatsComponent(self, entityId)
        local abilityComponent = self:getAbilityComponent(entityId)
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

    _ruleEngineResolveAbilityTargets = function(self, ability, context)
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
        local originX, originY = position.x, position.y
        if ability.rangeFunc then
            local function inRangeFrom(x, y)
                for _, tile in ipairs(ability.rangeFunc(x, y, targetX, targetY, mapW, mapH) or {}) do
                    if tile.x == targetX and tile.y == targetY then return true end
                end
                return false
            end
            local inRange = inRangeFrom(originX, originY)
            if not inRange then
                for _, cell in ipairs(Occupancy.occupiedCells(self.world, context.source)) do
                    if cell.x ~= position.x or cell.y ~= position.y then
                        if inRangeFrom(cell.x, cell.y) then
                            originX, originY, inRange = cell.x, cell.y, true
                            break
                        end
                    end
                end
            end
            if not inRange then return nil, "Target out of range" end
        end

        context.originX, context.originY = originX, originY
        local tiles
        if ability.effectAreaFunc then
            tiles = ability.effectAreaFunc(originX, originY, targetX, targetY, mapW, mapH)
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
                    local owner = ownerOf(self.world, targetId)
                    if self.world.components.Stats and self.world.components.Stats[owner]
                        and (owner ~= context.source or ability.targetType == AbilityDef.TargetType.SELF) then
                        targets[owner] = true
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

    _ruleEngineApplyAbility = function(self, sourceId, ability, targetX, targetY, context)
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
                                deps.applyWeaponHitProcs(self, sourceId, targetId, result, {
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

    _ruleEngineApplyEffect = function(self, effectId, sourceId, targetId, options)
        options = options or {}
        local effect = self.effects[effectId]
        if not effect then
            return {hit = false, success = false, reason = "unknown_effect"}
        end
        local result = options.result or {}
        local triggerChance = effect.chanceFormula
            and deps.evaluateChanceFormula(self, sourceId, effect.chanceFormula)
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
                deps.processDamage(self, request)
            end
            return result
        elseif effect.type == EffectDef.Type.HEAL then
            if self.events then self.events:emit("HealRequest", request)
            else deps.processHeal(self, request) end
            return result
        elseif effect.type == EffectDef.Type.RESTORE_ENERGY then
            if self.events then self.events:emit("EnergyRestoreRequest", request)
            else deps.processEnergyRestore(self, request) end
            return result
        elseif effect.type == EffectDef.Type.BUFF or effect.type == EffectDef.Type.DEBUFF then
            if effect.buffId then
                request.buffId = effect.buffId
                request.chance = triggerChance
                if self.events then self.events:emit("BuffApplyRequest", request)
                else deps.processBuffApply(self, request) end
            end
            return result
        elseif effect.type == EffectDef.Type.KNOCKBACK then
            request.distance = effect.value or 1
            if self.events then self.events:emit("KnockbackRequest", request)
            else deps.processKnockback(self, request) end
            return result
        elseif effect.type == EffectDef.Type.SEARCH then
            result.success = true
            request.target = targetId or sourceId
            if self.events then self.events:emit("SearchRequest", request) end
            return result
        end
        result.success = false
        result.reason = "unsupported_effect_type"
        return result
    end

    -- Inventory can check for an actual benefit before committing a controlled action.
    _ruleEngineCanUseConsumable = function(self, entityId, effectId, baseValue)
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
            local buffs = self:getBuffsComponent(entityId)
            if buffs and buffs.activeBuffs and buffs.activeBuffs[buffId] then return true end
        end
        local stats = deps.getStatsComponent(self, entityId)
        if not stats then return false, "no_target_stats" end
        if stats.current[resource] >= (stats.max[resource] or 0) then return false, "at_max" end
        if (baseValue or effect.value or 0) <= 0 then return false, "no_effect" end
        return true
    end

    _ruleEngineProcessConsumable = function(self, data)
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
            if self:removeBuff(targetId, buffId, "cleansed") then
                cured[#cured + 1] = buffId
            end
        end
        local applied = {success = false}
        if effect.type == EffectDef.Type.HEAL then
            deps.processHeal(self, {
                source = data.source, target = targetId, effectId = data.effectId,
                baseValue = baseValue, result = applied,
            })
        elseif effect.type == EffectDef.Type.RESTORE_ENERGY then
            deps.processEnergyRestore(self, {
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

    -- Get ability info
    _ruleEngineGetAbilityInfo = function(self, entityId, abilityId)
        local ability = self.abilities[abilityId]
        local comp = self:getAbilityComponent(entityId)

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

    _ruleEnginePassiveRequirementsMet = function(self, entityId, ability)
        local required = ability.requiresWeaponTags or ability.requiredWeaponTags
        if not required or #required == 0 then return true end
        local weapon = self:getResolvedWeaponStats(entityId)
        local definition = WeaponDef.builtin[weapon.weaponId] or WeaponDef.builtin.fists
        local tags = weapon.tags or definition.tags or {}
        for _, requiredTag in ipairs(required) do
            if not _ruleEngineContainsTag(tags, requiredTag) then return false end
        end
        return true
    end

    _ruleEngineApplyPassiveAbilities = function(self, entityId)
        local comp = self:getAbilityComponent(entityId)
        if not comp then return false end
        for abilityId in pairs(comp.abilities or {}) do
            local ability = self.abilities[abilityId]
            if ability and ability.mode == AbilityDef.Mode.PASSIVE and ability.passiveBuff then
                local buffs = self:getBuffsComponent(entityId)
                local active = buffs and buffs.activeBuffs and buffs.activeBuffs[ability.passiveBuff]
                if _ruleEnginePassiveRequirementsMet(self, entityId, ability) then
                    if not active then
                        local request = {
                            source = entityId, target = entityId, buffId = ability.passiveBuff,
                            duration = PERMANENT_BUFF_DURATION, permanent = true,
                        }
                        if self.events then self.events:emit("BuffApplyRequest", request)
                        else deps.processBuffApply(self, request) end
                    end
                elseif active and active.permanent then
                    self:removeBuff(entityId, ability.passiveBuff, "requirements_lost")
                end
            end
        end
        return true
    end

    _ruleEngineRemovePassiveAbilities = function(self, entityId)
        local comp = self:getAbilityComponent(entityId)
        if not comp then return false end
        for abilityId in pairs(comp.abilities or {}) do
            local ability = self.abilities[abilityId]
            if ability and ability.mode == AbilityDef.Mode.PASSIVE and ability.passiveBuff then
                local buffs = self:getBuffsComponent(entityId)
                local active = buffs and buffs.activeBuffs and buffs.activeBuffs[ability.passiveBuff]
                if active and active.permanent then
                    self:removeBuff(entityId, ability.passiveBuff, "passive_removed")
                end
            end
        end
        return true
    end


    return {
        canUse = _ruleEngineCanUse,
        canUseConsumable = _ruleEngineCanUseConsumable,
        tryUseAbility = _ruleEngineTryUseAbility,
        applyAbility = _ruleEngineApplyAbility,
        applyEffect = _ruleEngineApplyEffect,
        getEnergyCost = _ruleEngineGetEnergyCost,
        checkActionControl = _ruleEngineCheckActionControl,
        getAbilityInfo = _ruleEngineGetAbilityInfo,
        applyPassiveAbilities = _ruleEngineApplyPassiveAbilities,
        removePassiveAbilities = _ruleEngineRemovePassiveAbilities,
        processConsumable = _ruleEngineProcessConsumable
    }
end

return {create = create}
