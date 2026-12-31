local WorldModule = require("src.core.ecs")
local Events = require("src.core.events")
local AbilityComponent = require("src.components.ability")
local AbilityDef = require("src.data.definitions.ability")
local cloneDefinition = require("src.core.definition_copy").clone
local GreatswordDefs = require("src.content.weapons.greatsword.definitions")
local DaggerDefs = require("src.content.weapons.dagger.definitions")
local StarterLoadout = require("src.story.starter_loadout")
local SkillTrees = require("src.data.skill_trees")
local Progression = require("src.core.progression")
local RuleEngineModule = require("src.core.rule_engine")
local Recovery = require("src.systems.recovery")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function near(actual, expected, message)
    if math.abs(actual - expected) > 0.000001 then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function createWorld()
    local world = WorldModule.createWorld()
    local events = Events.createEventBus()
    world.eventBus = events
    return world, events
end

local function createStats(hp, maxHp, energy, maxEnergy)
    return {
        base = {strength = 10, agility = 5, sensing = 5, spirit = 5, magic = 5, tenacity = 0},
        current = {hp = hp, energy = energy},
        max = {hp = maxHp, energy = maxEnergy},
        computed = {physicalDamageBonus = 0, blockChance = 0, blockPower = 0, dodge = 0,
            hitRate = 0, handsPower = 0, critChance = 0.05, critMultiplier = 1.5,
            fieldOfView = 5, naturalResistance = 0, controlResistance = 0, magicPower = 0,
            armorPenetration = 0, damageReduction = 0, defense = 0},
        modifiers = {},
    }
end

local function createPlayerComponents(options)
    options = options or {}
    local ability = AbilityComponent.create()
    ability.abilities = cloneDefinition(StarterLoadout.abilities)
    local weaponId = options.weaponId or "greatsword"
    ability.hotbar = SkillTrees.hotbar(weaponId, ability.abilities)
    return {
        Player = {
            level = options.level or 1,
            currentXP = options.currentXP or 0,
            nextLevelXP = options.nextLevelXP or Progression.nextLevelThreshold(options.level or 1),
            attributePoints = options.attributePoints or 0,
            skillPoints = options.skillPoints or 0,
        },
        Stats = createStats(options.hp or 50, options.maxHp or 100,
            options.energy or 20, options.maxEnergy or 50),
        Weapon = {weaponId = weaponId},
        Ability = ability,
        Buffs = {activeBuffs = {}},
    }
end

-- A deterministic RuleEngine contract double. It recalculates from immutable
-- starting values and accumulates explicit one-time max-resource deltas.
local function createRuleEngine(world)
    local abilities = cloneDefinition(AbilityDef.builtin)
    for id, definition in pairs(GreatswordDefs.abilities) do abilities[id] = cloneDefinition(definition) end
    for id, definition in pairs(DaggerDefs.abilities) do abilities[id] = cloneDefinition(definition) end
    local engine = {abilities = abilities, passiveApplications = 0, recalcCalls = 0}
    local baselines = {}
    local deltas = {}
    for entityId, stats in pairs(world.components.Stats or {}) do
        baselines[entityId] = {
            hp = stats.max.hp,
            energy = stats.max.energy,
            spirit = stats.base.spirit,
            strength = stats.base.strength,
            computed = {
                physicalDamageBonus = stats.computed.physicalDamageBonus or 0,
                blockPower = stats.computed.blockPower or 0,
            },
        }
        deltas[entityId] = {maxHp = 0, maxEnergy = 0}
    end
    function engine:getAbilityDef(abilityId)
        return self.abilities[abilityId]
    end
    function engine:recalculateStats(entityId, progressionDelta)
        self.recalcCalls = self.recalcCalls + 1
        local stats = world:getComponent(entityId, "Stats")
        local base = baselines[entityId]
        if progressionDelta then
            deltas[entityId].maxHp = deltas[entityId].maxHp + (progressionDelta.maxHp or 0)
            deltas[entityId].maxEnergy = deltas[entityId].maxEnergy + (progressionDelta.maxEnergy or 0)
        end
        stats.max.hp = base.hp + deltas[entityId].maxHp + (stats.base.spirit - base.spirit) * 2
        stats.max.energy = base.energy + deltas[entityId].maxEnergy
        stats.computed.physicalDamageBonus = base.computed.physicalDamageBonus
            + (stats.base.strength - base.strength)
        stats.computed.blockPower = base.computed.blockPower
            + (stats.base.strength - base.strength)
    end
    function engine:applyPassiveAbilities()
        self.passiveApplications = self.passiveApplications + 1
    end
    return engine
end

local function installResourceRules(events, world)
    events:on("HealRequest", function(data)
        local stats = world:getComponent(data.target, "Stats")
        local applied = math.min(data.baseValue, math.max(0, stats.max.hp - stats.current.hp))
        stats.current.hp = stats.current.hp + applied
        data.result.actualHeal = applied
        events:emit("HealingApplied", {
            source = data.source, target = data.target, amount = applied,
            actualHeal = applied, newHealth = stats.current.hp,
        })
    end, 100)
    events:on("EnergyRestoreRequest", function(data)
        local stats = world:getComponent(data.target, "Stats")
        local applied = math.min(data.baseValue, math.max(0, stats.max.energy - stats.current.energy))
        stats.current.energy = stats.current.energy + applied
        data.result.actualAmount = applied
        events:emit("EnergyRestored", {
            source = data.source, target = data.target, amount = data.baseValue,
            actualAmount = applied, newEnergy = stats.current.energy,
        })
    end, 100)
end

return function(register)
    register("XP thresholds roll over deterministically across multiple levels", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({currentXP = 45}))
        local ruleEngine = createRuleEngine(world)
        local progression = Progression.create(world, events, ruleEngine)
        local levels = {}
        events:on("LevelUp", function(data) levels[#levels + 1] = data.level end)
        local gained
        events:on("XPGained", function(data) gained = data end)

        equal(Progression.nextLevelThreshold(1), 30)
        equal(Progression.nextLevelThreshold(2), 60)
        equal(Progression.nextLevelThreshold(3), 90)
        equal(progression:awardExperience(playerId, 705, 9, 10), true)

        local player = world:getComponent(playerId, "Player")
        equal(player.level, 7)
        equal(player.currentXP, 120)
        equal(player.nextLevelXP, 210)
        equal(player.attributePoints, 6)
        equal(player.skillPoints, 12)
        equal(world:getComponent(playerId, "Ability").skillPoints, 12)
        equal(table.concat(levels, ","), "2,3,4,5,6,7")
        equal(gained.entity, playerId)
        equal(gained.amount, 705)
        equal(gained.source, 9)
        equal(gained.target, 10)
    end)

    register("ordinary prologue kills provide enough points to reach the late tree", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents())
        local progression = Progression.create(world, events, createRuleEngine(world))
        -- Four souls and the 150-XP wolf total 182 XP in the normal route.
        progression:awardExperience(playerId, 182)
        local player = world:getComponent(playerId, "Player")
        equal(player.level, 4)
        equal(player.currentXP, 2)
        equal(player.skillPoints, 6,
            "three earned levels fund a Greatsword path through GS12 without repeat farming")
    end)

    register("level-ups increase max resources and apply capped partial healing", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({hp = 50, maxHp = 100, energy = 20, maxEnergy = 50}))
        local ruleEngine = createRuleEngine(world)
        installResourceRules(events, world)
        local progression = Progression.create(world, events, ruleEngine)

        progression:awardExperience(playerId, 50)
        local stats = world:getComponent(playerId, "Stats")
        equal(stats.max.hp, 110)
        equal(stats.max.energy, 55)
        equal(stats.current.hp, 78, "level-up should restore only 25% of new max HP")
        equal(stats.current.energy, 34, "level-up should restore only 25% of new max Energy")

        local cappedWorld, cappedEvents = createWorld()
        local cappedPlayerId = cappedWorld:spawn(createPlayerComponents({
            hp = 109, maxHp = 100, energy = 54, maxEnergy = 50,
        }))
        local cappedEngine = createRuleEngine(cappedWorld)
        installResourceRules(cappedEvents, cappedWorld)
        Progression.create(cappedWorld, cappedEvents, cappedEngine):awardExperience(cappedPlayerId, 50)
        local capped = cappedWorld:getComponent(cappedPlayerId, "Stats")
        equal(capped.current.hp, 110)
        equal(capped.current.energy, 55)
        equal(capped.current.hp <= capped.max.hp, true)
        equal(capped.current.energy <= capped.max.energy, true)
    end)
    register("progression integrates level recovery and spirit with RuleEngine baselines", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({
            hp = 50, maxHp = 100, energy = 20, maxEnergy = 50, attributePoints = 1,
        }))
        local ruleEngine = RuleEngineModule.createRuleEngine(world, events)
        local progression = Progression.create(world, events, ruleEngine)

        progression:awardExperience(playerId, 50)
        local stats = world:getComponent(playerId, "Stats")
        equal(stats.max.hp, 110)
        equal(stats.max.energy, 55)
        equal(stats.current.hp, 78)
        equal(stats.current.energy, 34)

        equal(progression:allocateAttribute(playerId, "spirit"), true)
        equal(stats.max.hp, 112)
        ruleEngine:recalculateStats(playerId)
        ruleEngine:recalculateStats(playerId)
        equal(stats.max.hp, 112, "real RuleEngine baseline must not drift")
        equal(stats._progressionDeltas.maxHp, 10)
        equal(stats._progressionDeltas.maxEnergy, 5)
    end)

    register("attribute allocation recalculates without max-stat drift", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({attributePoints = 3}))
        local ruleEngine = createRuleEngine(world)
        local progression = Progression.create(world, events, ruleEngine)
        local stats = world:getComponent(playerId, "Stats")

        equal(progression:allocateAttribute(playerId, "spirit"), true)
        equal(stats.max.hp, 102)
        equal(progression:allocateAttribute(playerId, "spirit"), true)
        equal(stats.max.hp, 104)
        ruleEngine:recalculateStats(playerId)
        ruleEngine:recalculateStats(playerId)
        equal(stats.max.hp, 104, "recalculating must not reapply earlier spirit gains")
        equal(stats.base.spirit, 7)
        equal(ruleEngine.recalcCalls, 4)
        equal(world:getComponent(playerId, "Player").attributePoints, 1)
        local before = stats.base.strength
        equal(progression:allocateAttribute(playerId, "luck"), false)
        equal(stats.base.strength, before, "invalid attribute must not spend or mutate stats")
    end)

    register("skill unlocks preserve fixed slots and validate points", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({skillPoints = 1}))
        local ruleEngine = createRuleEngine(world)
        local progression = Progression.create(world, events, ruleEngine)
        local ability = world:getComponent(playerId, "Ability")
        local fixedBefore = table.concat(ability.hotbar, ",")

        equal(ability.abilities.gs_heavy_cleave, nil, "skill begins locked")
        equal(ability.hotbar[3], "gs_heavy_cleave", "locked slot keeps its assigned skill id")
        local options = progression:getSkillOptions(playerId)
        local heavy
        for _, option in ipairs(options) do
            if option.id == "gs_heavy_cleave" then heavy = option end
        end
        equal(heavy.slot, 3)
        equal(heavy.cost, 1)
        equal(heavy.unlocked, false)
        equal(heavy.available, true)
        equal(progression:unlockSkill(playerId, "gs_heavy_cleave"), true)
        equal(ability.abilities.gs_heavy_cleave, true)
        equal(table.concat(ability.hotbar, ","), fixedBefore, "unlock must not shift fixed slots")
        equal(ability.hotbar[3], "gs_heavy_cleave")
        equal(ability.hotbar[8], "search", "skill unlocks leave Search in the final slot")
        equal(world:getComponent(playerId, "Player").skillPoints, 0)
        equal(progression:unlockSkill(playerId, "gs_heavy_cleave"), false, "duplicate unlock is rejected")
        equal(progression:unlockSkill(playerId, "gs_stance"), false, "insufficient points are rejected")

        world:getComponent(playerId, "Player").skillPoints = 1
        equal(progression:unlockSkill(playerId, "gs_brutal_training"), true)
        equal(ruleEngine.passiveApplications, 1, "passive unlock applies RuleEngine passives")
        equal(ability.hotbar[4], "gs_stance", "passive unlock does not occupy an active hotbar slot")
    end)

    register("weapon skill graphs use AND prerequisites and expose all ordered options", function()
        local trees = SkillTrees
        local definitions = {}
        for _, treeId in ipairs({"greatsword", "dagger"}) do
            for _, abilityId in ipairs(trees[treeId]) do
                definitions[abilityId] = {id = abilityId, mode = AbilityDef.Mode.ACTIVATED}
            end
        end
        local engine = {
            abilities = definitions,
            getAbilityDef = function(self, abilityId) return self.abilities[abilityId] end,
        }
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({skillPoints = 6}))
        local progression = Progression.create(world, events, engine)
        local options = progression:getSkillOptions(playerId)
        equal(#options, 22)
        equal(options[1].id, "gs_step_slash")
        equal(options[1].unlocked, true)
        equal(options[1].available, false, "an already learned free skill is not offered twice")
        equal(options[1].reason, "已习得")

        local optionById = {}
        for _, option in ipairs(options) do optionById[option.id] = option end
        equal(optionById.gs_grip.requires[1], "gs_oath")
        equal(optionById.gs_grip.requires[2], "gs_unstoppable")
        equal(optionById.dg_parry.requires[1], "dg_weakness")
        equal(optionById.dg_parry.requires[2], "dg_bloodlust")
        equal(optionById.gs_wolf_slash.exclusiveGroup, "gs_lunge_upgrade")
        equal(optionById.gs_heavy_lunge.exclusiveGroup, "gs_lunge_upgrade")
        equal(optionById.gs_step_slash.cost, 0)
        equal(optionById.dg_ambush.cost, 0)
        equal(optionById.gs_heavy_cleave.cost, 1)

        equal(progression:canUnlockSkill(playerId, "gs_lunge"), false,
            "every parent arrow must be learned before a node is available")
        equal(progression:unlockSkill(playerId, "gs_heavy_cleave"), true)
        equal(progression:unlockSkill(playerId, "gs_edge"), true)
        equal(progression:unlockSkill(playerId, "gs_lunge"), true)
        equal(progression:unlockSkill(playerId, "gs_wolf_leap"), true)
        local ability = world:getComponent(playerId, "Ability")
        ability.cooldowns.gs_lunge = 3
        equal(progression:unlockSkill(playerId, "gs_wolf_slash"), true)
        equal(ability.hotbar[6], "gs_wolf_slash", "the learned upgrade replaces the lunge slot")
        equal(ability.cooldowns.gs_lunge, 3, "replacing the slot leaves the old cooldown untouched")
        equal(ability.cooldowns.gs_wolf_slash, 3, "the upgrade inherits the remaining slot cooldown")
        equal(progression:canUnlockSkill(playerId, "gs_heavy_lunge"), false,
            "the alternate lunge upgrade is mutually exclusive")
        equal(progression:unlockSkill(playerId, "gs_heavy_lunge"), false)

        local firstHotbar = trees.hotbar("greatsword", ability.abilities)
        firstHotbar[1] = "changed"
        equal(trees.hotbar("greatsword", ability.abilities)[1], "basic_attack",
            "hotbar templates must be copied per call")
    end)

    register("dagger unlocks require the equipped weapon and every incoming graph edge", function()
        local definitions = {}
        for _, treeId in ipairs({"greatsword", "dagger"}) do
            for _, abilityId in ipairs(SkillTrees[treeId]) do
                definitions[abilityId] = {id = abilityId, mode = AbilityDef.Mode.ACTIVATED}
            end
        end
        local engine = {
            abilities = definitions,
            getAbilityDef = function(self, abilityId) return self.abilities[abilityId] end,
        }
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({skillPoints = 4, weaponId = "dagger"}))
        local progression = Progression.create(world, events, engine)
        local ability = world:getComponent(playerId, "Ability")

        equal(ability.abilities.dg_ambush, true, "dagger attack starts learned")
        equal(progression:canUnlockSkill(playerId, "gs_heavy_cleave"), false,
            "skills from another weapon tree cannot be learned")
        equal(progression:canUnlockSkill(playerId, "dg_parry"), false,
            "both weakness attack and bloodlust are required")
        equal(progression:unlockSkill(playerId, "dg_mastery"), true)
        equal(progression:unlockSkill(playerId, "dg_bloodlust"), true)
        equal(progression:canUnlockSkill(playerId, "dg_parry"), false,
            "the second parent is not enough without weakness attack")
        equal(progression:unlockSkill(playerId, "dg_weakness"), true)
        equal(progression:canUnlockSkill(playerId, "dg_parry"), true)
        equal(progression:unlockSkill(playerId, "dg_parry"), true)
        equal(ability.hotbar[2], "dg_ambush",
            "learning daggers updates the equipped dagger loadout without shifting its slots")
        equal(ability.hotbar[9], "search", "dagger skill unlocks preserve Search in slot nine")
    end)

    register("death XP attribution uses prototype rewards and gives unknown actors nothing", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents())
        local ratId = world:spawn({Actor = {prototypeId = "rat", xpReward = 10}})
        local rewardedId = world:spawn({Actor = {xpReward = 17}, Renderable = {tileIndex = 3}})
        local npcId = world:spawn({Actor = {}, Renderable = {tileIndex = 3}})
        local bossWithoutRewardId = world:spawn({
            Actor = {isBoss = true, prototypeId = "mad_blue_wolf"},
        })
        local progression = Progression.create(world, events, createRuleEngine(world))
        local rewards = {}
        events:on("XPGained", function(data) rewards[#rewards + 1] = data.amount end)

        events:emit("EntityDied", {entity = ratId, killer = playerId})
        events:emit("EntityDied", {entity = rewardedId, killer = playerId})
        events:emit("EntityDied", {entity = ratId, killer = playerId})
        events:emit("EntityDied", {entity = npcId, killer = ratId})
        events:emit("EntityDied", {entity = bossWithoutRewardId, killer = playerId})
        equal(table.concat(rewards, ","), "10,17")
        equal(world:getComponent(playerId, "Player").level, 1)
        equal(world:getComponent(playerId, "Player").currentXP, 27)
        equal(progression:handleEntityDied({entity = ratId}), false)
    end)

    register("TurnEnd restores living combatants and caps energy", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({hp = 10, energy = 0, maxEnergy = 50}))
        local actorId = world:spawn({
            Actor = {}, Stats = createStats(10, 10, 9, 10), Buffs = {activeBuffs = {}},
        })
        local deadActorId = world:spawn({Actor = {}, Stats = createStats(0, 10, 0, 10)})
        installResourceRules(events, world)
        Recovery.create(world, events)

        events:emit("TurnEnd", {})
        equal(world:getComponent(playerId, "Stats").current.energy, 2,
            "player regenerates even without an Actor marker or status")
        equal(world:getComponent(actorId, "Stats").current.energy, 10, "energy regeneration is capped")
        equal(world:getComponent(deadActorId, "Stats").current.energy, 0, "dead actors do not regenerate")
    end)

    register("rest sight variants and bleeding suppression use request events only", function()
        local world, events = createWorld()
        local playerId = world:spawn(createPlayerComponents({hp = 5, maxHp = 20, energy = 2, maxEnergy = 20}))
        installResourceRules(events, world)
        local recovery = Recovery.create(world, events)
        local playerTurnEnds = 0
        events:on("PlayerTurnEnd", function() playerTurnEnds = playerTurnEnds + 1 end)

        equal(recovery:tryRest(playerId, false), true)
        local stats = world:getComponent(playerId, "Stats")
        equal(stats.current.hp, 10)
        equal(stats.current.energy, 7)

        stats.current.hp, stats.current.energy = 5, 2
        equal(recovery:tryRest(playerId, true), true)
        equal(stats.current.hp, 5, "an enemy in sight blocks HP rest")
        equal(stats.current.energy, 5, "an enemy in sight permits only +3 Energy")

        stats.current.hp, stats.current.energy = 5, 2
        world:getComponent(playerId, "Buffs").activeBuffs.bleeding = {duration = 2}
        local ok, reason = recovery:tryRest(playerId, false)
        equal(ok, false, "bleeding suppresses rest recovery")
        equal(reason, "bleeding suppresses rest recovery")
        equal(stats.current.hp, 5)
        equal(stats.current.energy, 2)
        equal(playerTurnEnds, 0, "Recovery never emits a turn-end action")
    end)
end
