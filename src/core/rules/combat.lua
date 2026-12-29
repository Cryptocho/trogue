local EffectDef = require("src.data.definitions.effect")
local WeaponDef = require("src.data.definitions.weapon")
local LimbDamage = require("src.components.limb_damage")

local function create(deps)
    local _ruleEngineApplyWeaponHitProcs, _ruleEngineCheckDeath, _ruleEngineDamageLimb, _ruleEngineEvaluateChanceFormula
    local _ruleEngineEvaluateFormula, _ruleEngineGetDamageResistance, _ruleEngineGetResolvedWeaponStats, _ruleEngineGetWeaponSystem
    local _ruleEngineHasBuff, _ruleEngineIsWeakened, _ruleEngineProcessDamage, _ruleEngineProcessEnergyRestore
    local _ruleEngineProcessHeal, _ruleEngineRefreshLimbModifiers, _ruleEngineResolveRawDamage

    -- Get WeaponSystem reference from world (lazy cache)
    -- @param self RuleEngine instance
    -- @return WeaponSystem table or nil
    _ruleEngineGetWeaponSystem = function(self)
        if not self._weaponSystem then
            self._weaponSystem = self.world:getSystem("WeaponSystem")
        end
        return self._weaponSystem
    end

    _ruleEngineGetResolvedWeaponStats = function(self, entityId)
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

    _ruleEngineHasBuff = function(self, entityId, buffId)
        local buffs = self:getBuffsComponent(entityId)
        return buffs and buffs.activeBuffs and buffs.activeBuffs[buffId] ~= nil
    end

    _ruleEngineIsWeakened = function(self, entityId)
        local stats = deps.getStatsComponent(self, entityId)
        return _ruleEngineHasBuff(self, entityId, "weakened")
            or (stats and stats.modifiers and stats.modifiers.weakened ~= nil) or false
    end

    _ruleEngineRefreshLimbModifiers = function(self, targetId, limbs)
        local counts = {head = 0, arm = 0, leg = 0}
        for part, state in pairs((limbs and limbs.parts) or {}) do
            if state.crippled then
                if part == "head" then counts.head = counts.head + 1
                elseif part:find("Arm") then counts.arm = counts.arm + 1
                elseif part:find("Leg") then counts.leg = counts.leg + 1 end
            end
        end
        local stats = deps.getStatsComponent(self, targetId)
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
        self:recalculateStats(targetId)
    end

    _ruleEngineDamageLimb = function(self, targetId, amount, preferredPart, sourceId)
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
        local targetStats = deps.getStatsComponent(self, targetId)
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
            else deps.processBuffApply(self, request) end
            if request.result.success and self.events then
                self.events:emit("WeaponHitProc", {
                    source = sourceId, target = targetId, weaponId = weapon.weaponId,
                    proc = procName, buffId = buffId,
                    abilityId = outcome.abilityId, attackId = outcome.attackId,
                })
            end
        end
        applyStatus("bleeding", weapon.bleedChance, "bleed")
        local stats = deps.getStatsComponent(self, sourceId)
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
            else deps.processKnockback(self, request) end
        end
    end

    _ruleEngineEvaluateFormula = function(self, sourceId, formula, targetId, weaponDamageScale)
        local damage = 0
        local stats = deps.getStatsComponent(self, sourceId)
        local weapon = sourceId and _ruleEngineGetResolvedWeaponStats(self, sourceId) or nil
        if formula.targetMaxHpPercent then
            local targetStats = deps.getStatsComponent(self, targetId)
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

    _ruleEngineEvaluateChanceFormula = function(self, entityId, formula)
        local chance = formula.basePercent or 0
        local stats = deps.getStatsComponent(self, entityId)
        for _, scale in ipairs(formula.statScaling or {}) do
            chance = chance + ((stats and stats.base[scale.stat]) or 0) * (scale.multiplier or 0)
        end
        return math.max(0, math.min(chance, 1.0))
    end

    _ruleEngineResolveRawDamage = function(self, data, effect)
        if effect and effect.valueFormula then
            return _ruleEngineEvaluateFormula(self, data.source, effect.valueFormula, data.target, data.weaponDamageScale)
        end
        if data.baseValue ~= nil then return data.baseValue end
        if effect then return effect.value or 0 end
        return 0
    end

    _ruleEngineGetDamageResistance = function(targetStats, damageType)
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

    _ruleEngineProcessDamage = function(self, data)
        data.result = data.result or {}
        local result = data.result
        local targetStats = deps.getStatsComponent(self, data.target)
        if not targetStats then
            result.hit, result.success, result.reason = false, false, "no_target_stats"
            return
        end
        if targetStats.current.hp <= 0 then
            result.hit, result.success, result.reason = false, false, "target_dead"
            return
        end

        local sourceStats = data.source and deps.getStatsComponent(self, data.source) or nil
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
                self:removeBuff(data.target, "shield", "absorbed")
            else
                shield.damageAbsorb = remaining
                local shieldData = self.world.components.Buffs
                    and self.world.components.Buffs[data.target]
                    and self.world.components.Buffs[data.target].activeBuffs.shield
                if shieldData then
                    local perStack = self.buffs.shield and self.buffs.shield.statModifiers.damageAbsorb or 10
                    shieldData.stacks = math.ceil(remaining / perStack)
                end
                self:recalculateStats(data.target)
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
        local activeBuffs = self:getBuffsComponent(data.target)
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
            else deps.processBuffApply(self, request) end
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
        local attackerStats = data.source and deps.getStatsComponent(self, data.source) or nil
        if wasBlocked and not data.isSecondary and not (blockEvent and blockEvent.riposte)
            and targetStats.current.hp > 0
            and counterChance > 0 and defenderPos and attackerPos
            and attackerStats and attackerStats.current.hp > 0
            and math.max(math.abs(defenderPos.x - attackerPos.x), math.abs(defenderPos.y - attackerPos.y)) <= 1
            and math.random() < math.min(1, counterChance) then
            local counter = self:applyEffect("counter_attack", data.target, data.source, {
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

    _ruleEngineProcessHeal = function(self, data)
        data.result = data.result or {}
        local stats = deps.getStatsComponent(self, data.target)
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

    _ruleEngineProcessEnergyRestore = function(self, data)
        data.result = data.result or {}
        local stats = deps.getStatsComponent(self, data.target)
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

    -- Private: Check and handle death
    _ruleEngineCheckDeath = function(self, entityId, killerId, abilityId, attackId, castId, attackWeaponId)
        local stats = deps.getStatsComponent(self, entityId)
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


    return {
        getResolvedWeaponStats = _ruleEngineGetResolvedWeaponStats,
        damageLimb = _ruleEngineDamageLimb,
        processDamage = _ruleEngineProcessDamage,
        processHeal = _ruleEngineProcessHeal,
        processEnergyRestore = _ruleEngineProcessEnergyRestore,
        applyWeaponHitProcs = _ruleEngineApplyWeaponHitProcs,
        evaluateChanceFormula = _ruleEngineEvaluateChanceFormula,
    }
end

return {create = create}
