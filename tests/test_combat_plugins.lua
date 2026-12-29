local Content = require("src.core.content")
local Prototype = require("src.utils.prototype")
local ECS = require("src.core.ecs")
local BuffDef = require("src.data.definitions.buff")
local RuleEngine = require("src.core.rule_engine")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertFalse(value, message)
    if value then error(message or "expected false", 2) end
end

local function newEngine()
    local engine = {abilities = {}, effects = {}, buffs = {}, abilityHooks = {}}
    function engine:registerAbilityHooks(id, hooks)
        self.abilityHooks[id] = hooks
    end
    return engine
end

return function(register)
    register("combat plugin catalog merges headless entity prototypes", function()
        local content = Content.get()
        local entities = require("src.data.prototypes.entities")
        local manager = Prototype.createPrototypeManager()
        local loaded = manager:load("src.data.prototypes.entities")
        local ids = {
            "mad_blue_wolf",
            "bandit_spear_a", "bandit_spear_b",
            "bandit_blade_a", "bandit_blade_b",
            "bandit_archer_a", "bandit_archer_b",
            "bandit_barha", "bandit_babo",
        }

        for _, id in ipairs(ids) do
            assertTrue(content.prototypes[id], "catalog is missing prototype " .. id)
            assertTrue(content.origins.prototypes[id], "prototype has no plugin origin: " .. id)
            assertEqual(entities[id], content.prototypes[id], "entities must merge " .. id)
            assertEqual(loaded[id], content.prototypes[id], "PrototypeManager must load " .. id)
        end
        assertEqual(entities.goblin.Actor.prototypeId, "goblin")
        assertEqual(entities.rat.Actor.xpReward, 10)
        assertEqual(entities.goblin.Actor.xpReward, 25)
        assertEqual(entities.orc.Actor.xpReward, 45)
        assertEqual(entities.bandit_archer_a.Weapon.weaponId, "shortbow")
        assertEqual(entities.bandit_barha.Stats.max.hp, 140)
        assertEqual(entities.mad_blue_wolf.Actor.isBoss, true)
        assertEqual(entities.mad_blue_wolf.Actor.xpReward, 150)
    end)

    register("combat plugins expose raw weapon gear and install on fresh engines", function()
        local content = Content.get()
        assertEqual(content.weapons.greatsword.id, "greatsword")
        assertEqual(content.weapons.dagger.id, "dagger")
        assertEqual(content.items.weapon_greatsword.id, "weapon_greatsword")
        assertEqual(content.items.weapon_dagger.id, "weapon_dagger")

        for _ = 1, 2 do
            local engine = newEngine()
            content.install(engine)

            assertTrue(engine.abilityHooks.basic_attack, "greatsword/dagger attack hook was not installed")
            assertTrue(engine.abilityHooks.gs_step_slash, "greatsword hook was not installed")
            assertTrue(engine.abilityHooks.gs_heavy_cleave.getEnergyCost,
                "greatsword energy-cost hook was not installed")
            assertTrue(engine.abilityHooks.dg_ambush, "dagger hook was not installed")
            assertTrue(engine.abilityHooks.wolf_claw, "wolf hook was not installed")
            assertTrue(engine.abilities.wolf_pounce, "wolf ability definition was not installed")
            assertTrue(engine.abilities.bandit_strike, "bandit ability definition was not installed")
            assertTrue(engine.abilities.bandit_bow_shot, "bandit ability definition was not installed")
            assertTrue(engine.effects.bandit_arrow_damage, "bandit effect definition was not installed")
        end
    end)

    register("rule engine honors generic ability-cost and buff behavior metadata", function()
        local world = ECS.createWorld()
        local entity = world:spawn({
            Stats = {
                current = {hp = 50},
                max = {hp = 100},
                computed = {damageReduction = 0, heroicChance = 0},
                modifiers = {},
            },
            Buffs = {activeBuffs = {generic_charge = {storedDamage = 0}}},
        })
        local engine = RuleEngine.createRuleEngine(world)
        engine.abilities.cost_probe = {id = "cost_probe", cost = {energy = 10}}
        engine:registerAbilityHooks("cost_probe", {
            getEnergyCost = function(_, _, _, baseCost) return baseCost - 4 end,
        })
        assertEqual(engine:getEnergyCost(entity, "cost_probe"), 6)

        engine.buffs.generic_charge = BuffDef.create({
            id = "generic_charge",
            actionLockReason = "charging",
            accumulatesIncomingDamage = true,
        })
        local allowed, reason = engine:checkActionControl(entity, "move")
        assertFalse(allowed)
        assertEqual(reason, "charging")

        engine.buffs.alpha_charge = BuffDef.create({
            id = "alpha_charge", actionLockReason = "alpha_lock",
        })
        engine.buffs.zeta_charge = BuffDef.create({
            id = "zeta_charge", actionLockReason = "zeta_lock",
        })
        world:setComponent(entity, "Buffs", {
            activeBuffs = {zeta_charge = {}, alpha_charge = {}},
        })
        local _, firstLock = engine:checkActionControl(entity, "move")
        local _, repeatedLock = engine:checkActionControl(entity, "move")
        assertEqual(firstLock, "alpha_lock")
        assertEqual(repeatedLock, firstLock, "concurrent action locks resolve deterministically")

        world:setComponent(entity, "Buffs", {
            activeBuffs = {generic_charge = {storedDamage = 0}},
        })
        engine:applyEffect("damage_physical", nil, entity, {baseValue = 7, cannotMiss = true})
        assertEqual(world:getComponent(entity, "Buffs").activeBuffs.generic_charge.storedDamage, 7)
    end)
end
