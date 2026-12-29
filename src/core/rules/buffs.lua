local BuffDef = require("src.data.definitions.buff")
local PERMANENT_BUFF_DURATION = -1

local function create(deps)
    local _ruleEngineCopyNumbers, _ruleEngineDeferNextTick, _ruleEngineOnTurnEnd, _ruleEngineProcessBuffApply
    local _ruleEngineProcessBuffTick, _ruleEngineProcessBuffTicks, _ruleEngineRecalculateStats, _ruleEngineReduceCooldowns
    local _ruleEngineRemoveBuff

    _ruleEngineCopyNumbers = function(source)
        local copy = {}
        for key, value in pairs(source or {}) do
            if type(value) == "number" then copy[key] = value end
        end
        return copy
    end

    _ruleEngineRecalculateStats = function(self, entityId, progressionDelta)
        local stats = deps.getStatsComponent(self, entityId)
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
    _ruleEngineRemoveBuff = function(self, entityId, buffId, reason)
        local buffs = self:getBuffsComponent(entityId)
        if not buffs or not buffs.activeBuffs or not buffs.activeBuffs[buffId] then return false end
        local removed = buffs.activeBuffs[buffId]
        buffs.activeBuffs[buffId] = nil
        local stats = deps.getStatsComponent(self, entityId)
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

    _ruleEngineDeferNextTick = function(self, entityId)
        local isPlayer = self.world.components.Player and self.world.components.Player[entityId] ~= nil
        local turnSystem = self.world:getSystem("TurnSystem")
        if not isPlayer or not turnSystem then return false end
        if turnSystem.currentPhase == "enemy" then return true end
        return turnSystem.currentPhase == "processing"
            and not self._buffTickProcessedThisProcessing or false
    end

    _ruleEngineProcessBuffApply = function(self, data)
        data.result = data.result or {}
        local buffDef = self.buffs[data.buffId]
        if not buffDef then
            data.result.success, data.result.reason = false, "unknown_buff"
            return
        end
        local chance = data.chance
        local controlledStatus = data.buffId == "stunned" or data.buffId == "confused"
        if controlledStatus then
            local stats = deps.getStatsComponent(self, data.target)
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

        local buffs = self:getBuffsComponent(data.target)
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

        local stats = deps.getStatsComponent(self, data.target)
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

    _ruleEngineProcessBuffTick = function(self, data)
        if not data.entity or not data.effectId then return end
        local buffs = self:getBuffsComponent(data.entity)
        local buffData = buffs and buffs.activeBuffs and buffs.activeBuffs[data.buffId]
        local isDot = buffData and buffData.definition and buffData.definition.type == BuffDef.Type.DOT
        self:applyEffect(data.effectId, data.source, data.entity, {
            isDot = isDot == true,
            cannotMiss = true,
            attackWeaponId = buffData and buffData.attackWeaponId,
            abilityId = buffData and buffData.abilityId,
            attackId = buffData and buffData.attackId,
            castId = buffData and buffData.castId,
        })
    end

    -- Turn end processing (Orchestrator, emit events only)
    _ruleEngineOnTurnEnd = function(self)
        _ruleEngineReduceCooldowns(self)
        _ruleEngineProcessBuffTicks(self)
        self._buffTickProcessedThisProcessing = true

        if self.events then
            self.events:emit("CooldownsUpdated", {})
        end
    end

    -- Private: Reduce cooldowns for all entities
    _ruleEngineReduceCooldowns = function(self)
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

    _ruleEngineProcessBuffTicks = function(self)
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


    return {
        recalculateStats = _ruleEngineRecalculateStats,
        removeBuff = _ruleEngineRemoveBuff,
        processBuffApply = _ruleEngineProcessBuffApply,
        processBuffTick = _ruleEngineProcessBuffTick,
        onTurnEnd = _ruleEngineOnTurnEnd
    }
end

return {create = create}
