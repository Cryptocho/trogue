-- RuleEngine composes focused rule groups while keeping its plugin-facing API stable.
local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local BuffDef = require("src.data.definitions.buff")
local cloneDefinition = require("src.core.definition_copy").clone
local AbilityRules = require("src.core.rules.ability")
local CombatRules = require("src.core.rules.combat")
local BuffRules = require("src.core.rules.buffs")
local MovementRules = require("src.core.rules.movement")

local function getAbilityComponent(self, entityId)
    local components = self.world.components.Ability
    return components and components[entityId] or nil
end

local function getBuffsComponent(self, entityId)
    local components = self.world.components.Buffs
    return components and components[entityId] or nil
end

local function getStatsComponent(self, entityId)
    local components = self.world.components.Stats
    return components and components[entityId] or nil
end

local function registerEvents(self, abilityRules, combatRules, buffRules, movementRules)
    if not self.events then return end
    self.events:on("AbilityUse", function(data)
        abilityRules.tryUseAbility(self, data.entity, data.abilityId, data.targetX, data.targetY, data.actionToken)
    end, 0)
    self.events:on("DamageRequest", function(data) combatRules.processDamage(self, data) end, 100)
    self.events:on("HealRequest", function(data) combatRules.processHeal(self, data) end, 100)
    self.events:on("EnergyRestoreRequest", function(data) combatRules.processEnergyRestore(self, data) end, 100)
    self.events:on("ConsumableEffectRequest", function(data) abilityRules.processConsumable(self, data) end, 100)
    self.events:on("BuffRemoveRequest", function(data)
        buffRules.removeBuff(self, data.target, data.buffId, data.reason)
    end, 100)
    self.events:on("BuffApplyRequest", function(data) buffRules.processBuffApply(self, data) end, 100)
    self.events:on("PlayerTurnEnd", function() self._buffTickProcessedThisProcessing = false end, -200)
    self.events:on("TurnEnd", function() buffRules.onTurnEnd(self) end, 100)
    self.events:on("BuffTickRequest", function(data) buffRules.processBuffTick(self, data) end, 100)
    self.events:on("KnockbackRequest", function(data) movementRules.processKnockback(self, data) end, 100)
    self.events:on("OpportunityAttack", function(data)
        if data.attacker and data.target then self:applyEffect("opportunity_attack", data.attacker, data.target) end
    end, 0)
end

local function createRuleEngine(world, eventBus)
    local instance = {
        world = world,
        events = eventBus,
        abilities = cloneDefinition(AbilityDef.builtin),
        effects = cloneDefinition(EffectDef.builtin),
        buffs = cloneDefinition(BuffDef.builtin),
        abilityHooks = {},
        _actionControlTokens = {},
        _nextCastId = 1,
        _buffTickProcessedThisProcessing = false,
    }
    local buffRules = BuffRules.create({getStatsComponent = getStatsComponent})
    local combatRules
    local movementRules = MovementRules.create({
        getStatsComponent = getStatsComponent,
        processDamage = function(engine, data) return combatRules.processDamage(engine, data) end,
        processBuffApply = buffRules.processBuffApply,
        getTweenSystem = function(engine)
            if not engine._tweenSystem then engine._tweenSystem = engine.world:getSystem("TweenSystem") end
            return engine._tweenSystem
        end,
    })
    combatRules = CombatRules.create({
        getStatsComponent = getStatsComponent,
        processBuffApply = buffRules.processBuffApply,
        processKnockback = movementRules.processKnockback,
    })
    local abilityRules = AbilityRules.create({
        getStatsComponent = getStatsComponent,
        processDamage = combatRules.processDamage,
        processHeal = combatRules.processHeal,
        processEnergyRestore = combatRules.processEnergyRestore,
        processBuffApply = buffRules.processBuffApply,
        processKnockback = movementRules.processKnockback,
        applyWeaponHitProcs = combatRules.applyWeaponHitProcs,
        evaluateChanceFormula = combatRules.evaluateChanceFormula,
    })

    instance.getAbilityComponent = getAbilityComponent
    instance.getBuffsComponent = getBuffsComponent
    instance.getAbilityDef = function(self, abilityId) return self.abilities[abilityId] end
    instance.canUse = abilityRules.canUse
    instance.canUseConsumable = abilityRules.canUseConsumable
    instance.tryUseAbility = abilityRules.tryUseAbility
    instance.applyAbility = abilityRules.applyAbility
    instance.applyEffect = abilityRules.applyEffect
    instance.onTurnEnd = buffRules.onTurnEnd
    instance.getAbilityInfo = abilityRules.getAbilityInfo
    instance.applyPassiveAbilities = abilityRules.applyPassiveAbilities
    instance.removePassiveAbilities = abilityRules.removePassiveAbilities
    instance.getResolvedWeaponStats = combatRules.getResolvedWeaponStats
    instance.getEnergyCost = abilityRules.getEnergyCost
    instance.damageLimb = combatRules.damageLimb
    instance.recalculateStats = buffRules.recalculateStats
    instance.checkActionControl = abilityRules.checkActionControl
    instance.resolveActionControl = abilityRules.checkActionControl
    instance.clearActionControl = function(self, actionToken)
        if actionToken ~= nil then self._actionControlTokens[actionToken] = nil end
    end
    instance.removeBuff = buffRules.removeBuff
    instance.relocateEntity = movementRules.relocateEntity
    instance.registerAbilityHooks = function(self, abilityId, hooks)
        self.abilityHooks[abilityId] = hooks
        return hooks
    end
    instance.setAbilityHooks = instance.registerAbilityHooks

    registerEvents(instance, abilityRules, combatRules, buffRules, movementRules)
    if world.components.Stats then
        for entityId in pairs(world.components.Stats) do instance:recalculateStats(entityId) end
    end
    return instance
end

return {createRuleEngine = createRuleEngine}
