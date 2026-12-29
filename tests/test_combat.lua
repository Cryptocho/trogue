local ECS = require("src.core.ecs")
local Events = require("src.core.events")
local RuleEngine = require("src.core.rule_engine")
local WeaponSystem = require("src.systems.weapon_system")
local TurnSystem = require("src.systems.turn")
local Terrain = require("src.core.terrain")
local Content = require("src.core.content")
local AbilityDef = require("src.data.definitions.ability")
local EffectDef = require("src.data.definitions.effect")
local Occupancy = require("src.core.occupancy")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertFalse(value, message)
    if value then error(message or "expected false", 2) end
end

local function addTurnSystem(world)
    local system = {}
    for key, value in pairs(TurnSystem) do system[key] = value end
    world:addSystem(system)
    return system
end

local function assertNear(actual, expected, message)
    if math.abs(actual - expected) > 0.000001 then
        error((message or "values differ") .. ": expected approximately "
            .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end


local function withRandom(values, run)
    local original = math.random
    local index = 0
    math.random = function(maxValue)
        index = index + 1
        local value = values[index]
        if value == nil then value = 0.99 end
        if maxValue then
            return math.max(1, math.min(maxValue, math.floor(value * maxValue) + 1))
        end
        return value
    end
    local ok, result = pcall(run)
    math.random = original
    if not ok then error(result, 0) end
    return index, result
end

local function setSolid(terrain, x, y, solid)
    local row = terrain.mapData[y]
    local char = solid and "#" or "."
    terrain.mapData[y] = row:sub(1, x - 1) .. char .. row:sub(x + 1)
end

local function makeFixture()
    local world = ECS.createWorld()
    local events = Events.createEventBus()
    world.eventBus = events
    local rows = {}
    for y = 1, 10 do rows[y] = string.rep(".", 10) end
    local map = Terrain.create(rows, "forest")
    Terrain.set(world, map)
    local weaponSystem = {}
    for key, value in pairs(WeaponSystem) do weaponSystem[key] = value end
    world:addSystem(weaponSystem)

    local function addActor(options)
        options = options or {}
        local base = {
            strength = options.strength == nil and 10 or options.strength,
            agility = options.agility == nil and 0 or options.agility,
            sensing = options.sensing or 0,
            spirit = options.spirit or 0,
            magic = options.magic or 0,
            tenacity = options.tenacity or 0,
        }
        local computed = {
            weaponDamagePercent = 0,
            physicalDamageBonus = 0,
            blockChance = 0,
            blockPower = 0,
            dodge = 0,
            hitRate = 0,
            handsPower = 0,
            critChance = options.critChance == nil and 0 or options.critChance,
            critMultiplier = options.critMultiplier or 1.5,
            fieldOfView = 0,
            naturalResistance = 0,
            controlResistance = 0,
            magicPower = 0,
            damageAbsorb = 0,
            armorPenetration = 0,
            damageReduction = options.damageReduction or 0,
            defense = options.defense or 0,
        }
        local components = {
            Position = {x = options.x or 2, y = options.y or 2},
            Stats = {
                base = base,
                current = {hp = options.hp or 100, energy = options.energy or 50},
                max = {hp = options.maxHp or 100, energy = options.maxEnergy or 50},
                computed = computed,
                modifiers = {},
            },
            Buffs = {activeBuffs = {}},
        }
        if options.player then components.Player = {} end
        if options.weapon then
            local weapon = {weaponId = options.weaponId or "fists"}
            for key, value in pairs(options.weapon) do weapon[key] = value end
            components.Weapon = weapon
        elseif options.weaponId then
            components.Weapon = {weaponId = options.weaponId}
        end
        if options.ability then components.Ability = options.ability end
        return world:spawn(components)
    end

    local function installEngine()
        return RuleEngine.createRuleEngine(world, events)
    end
    return world, events, map, addActor, installEngine
end

local function track(events, eventName)
    local seen = {}
    events:on(eventName, function(data) seen[#seen + 1] = data end, 1000)
    return seen
end

local function greatswordOverrides()
    return {
        baseDamage = 18,
        physicalDamageBonus = 5,
        armorPenetration = 0,
        critChance = 0,
        critDamageBonus = 0,
        hitRate = 0,
        blockChance = 0,
        blockPower = 0,
        bleedChance = 0,
        staggerRate = 0,
    }
end

local function addTestAttack(engine)
    engine.abilities.test_attack = {
        id = "test_attack",
        name = "Test Attack",
        mode = AbilityDef.Mode.ACTIVATED,
        cooldown = 0,
        cost = {},
        targetType = AbilityDef.TargetType.SINGLE,
        range = 1,
        effects = {"weapon_attack_damage"},
        rangeFunc = function(_, _, tx, ty) return {{x = tx, y = ty}} end,
        effectAreaFunc = function(_, _, tx, ty) return {{x = tx, y = ty}} end,
    }
end

return function(register)
    register("Greatsword damage formulas resolve to 23 and 24 after ordered Strength math", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local weapon = greatswordOverrides()
        local source = addActor({x = 2, y = 2, strength = 10, weapon = weapon})
        local target = addActor({x = 3, y = 2, strength = 0})
        local engine = installEngine()
        Content.get().install(engine)
        local dealt = track(events, "DamageDealt")
        local outcome
        withRandom({0, 0.99, 0.99}, function()
            outcome = engine:applyEffect("weapon_attack_damage", source, target)
        end)
        assertEqual(outcome.actualDamage, 23, "basic attack damage")
        assertEqual(dealt[#dealt].actualDamage, 23)
        assertEqual(dealt[#dealt].newHealth, 77)

        local source2 = addActor({x = 2, y = 4, strength = 4, weapon = greatswordOverrides()})
        local target2 = addActor({x = 3, y = 4, strength = 0})
        engine:recalculateStats(source2)
        engine:recalculateStats(target2)
        local heavy
        withRandom({0, 0.99, 0.99}, function()
            heavy = engine:applyEffect("gs_heavy_cleave_damage", source2, target2)
        end)
        assertEqual(heavy.actualDamage, 24, "heavy cleave damage")
    end)

    register("Physical attack misses skip DamageDealt and all on-hit callbacks", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local ability = {abilities = {test_attack = true}, cooldowns = {}}
        local source = addActor({x = 2, y = 2, strength = 10, weapon = greatswordOverrides(), ability = ability})
        local target = addActor({x = 3, y = 2, strength = 0})
        local engine = installEngine()
        addTestAttack(engine)
        engine.abilities.test_attack.effects = {"weapon_attack_damage", "bleeding"}
        local onHitCount = 0
        local castCount = 0
        engine:registerAbilityHooks("test_attack", {
            onHit = function() onHitCount = onHitCount + 1 end,
            onCastComplete = function() castCount = castCount + 1 end,
        })
        local missed = track(events, "AttackMissed")
        local dealt = track(events, "DamageDealt")
        local ok
        withRandom({0.99}, function()
            ok = engine:tryUseAbility(source, "test_attack", 3, 2)
        end)
        assertTrue(ok, "a valid cast still succeeds when its attack misses")
        assertEqual(#missed, 1)
        assertEqual(#dealt, 0)
        assertEqual(onHitCount, 0)
        assertEqual(castCount, 1)
        assertEqual(world:getComponent(target, "Stats").current.hp, 100)
        assertEqual(world:getComponent(target, "Buffs").activeBuffs.bleeding, nil)
        engine.effects.bleeding.applyOnMiss = true
        withRandom({0.99}, function()
            ok = engine:tryUseAbility(source, "test_attack", 3, 2)
        end)
        assertTrue(ok)
        assertEqual(#missed, 2)
        assertEqual(#dealt, 0)
        assertEqual(onHitCount, 0)
        assertEqual(castCount, 2)
        assertTrue(world:getComponent(target, "Buffs").activeBuffs.bleeding ~= nil)
    end)

    register("A successful block prevents a critical roll", function()
        local _, events, _, addActor, installEngine = makeFixture()
        local source = addActor({x = 2, y = 2, weapon = greatswordOverrides()})
        local target = addActor({
            x = 3, y = 2, strength = 0,
            weapon = {blockChance = 1.0, blockPower = 4, critChance = 0},
        })
        local engine = installEngine()
        local dealt = track(events, "DamageDealt")
        local calls, outcome = withRandom({0, 0}, function()
            return engine:applyEffect("weapon_attack_damage", source, target)
        end)
        assertEqual(calls, 2, "hit and block should be the only random checks")
        assertTrue(outcome.wasBlocked)
        assertFalse(outcome.wasCrit)
        assertEqual(outcome.actualDamage, 19)
        assertTrue(dealt[1].wasBlocked)
        assertFalse(dealt[1].wasCrit)
    end)

    register("Damage reduction is applied before shield absorption", function()
        local _, events, _, addActor, installEngine = makeFixture()
        local source = addActor({x = 2, y = 2, weapon = greatswordOverrides()})
        local target = addActor({x = 3, y = 2, strength = 0, damageReduction = 0.5})
        local engine = installEngine()
        engine.effects.test_raw_20 = {
            id = "test_raw_20", type = "damage", value = 20, damageType = "physical",
        }
        events:emit("BuffApplyRequest", {source = target, target = target, buffId = "shield", duration = 3})
        local dealt = track(events, "DamageDealt")
        local outcome
        withRandom({0, 0.99, 0.99}, function()
            outcome = engine:applyEffect("test_raw_20", source, target)
        end)
        assertEqual(outcome.amount, 10, "post-DR damage before shield")
        assertEqual(outcome.blocked, 10, "shield absorption")
        assertEqual(outcome.actualDamage, 0)
        assertFalse(outcome.wasBlocked, "shield absorption is not a combat block")
        assertEqual(dealt[1].actualDamage, 0)
        assertEqual(dealt[1].newHealth, 100)
    end)

    register("Bleeding deals exactly three max-HP-scaled DOT ticks", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local source = addActor({x = 2, y = 2, strength = 10})
        local target = addActor({x = 3, y = 2, strength = 0, maxHp = 100})
        local engine = installEngine()
        local dealt = track(events, "DamageDealt")
        local expired = track(events, "BuffExpired")
        events:emit("BuffApplyRequest", {source = source, target = target, buffId = "bleeding"})
        for _ = 1, 3 do engine:onTurnEnd() end
        assertEqual(#dealt, 3)
        for _, event in ipairs(dealt) do
            assertEqual(event.actualDamage, 5)
            assertTrue(event.isDot)
            assertFalse(event.isCollision)
        end
        assertEqual(world:getComponent(target, "Stats").current.hp, 85)
        assertEqual(#expired, 1)
        assertEqual(world:getComponent(target, "Buffs").activeBuffs.bleeding, nil)
    end)

    register("Player stun applied during enemy phase survives through the next action", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local turnSystem = addTurnSystem(world)
        local ability = {abilities = {test_attack = true}, cooldowns = {}}
        local player = addActor({x = 2, y = 2, player = true, ability = ability})
        local enemy = addActor({x = 3, y = 2, strength = 0})
        turnSystem:consumePlayerAction({entity = player, action = "test"})
        local engine = installEngine()
        addTestAttack(engine)
        local failures = track(events, "AbilityUseFailed")
        withRandom({0.5}, function()
            events:emit("BuffApplyRequest", {source = enemy, target = player, buffId = "stunned", duration = 1})
        end)
        assertTrue(turnSystem:endEnemyTurn())
        assertTrue(world:getComponent(player, "Buffs").activeBuffs.stunned ~= nil)
        local allowed, reason, result = engine:checkActionControl(player, "wait", {isPlayerTurn = true})
        assertFalse(allowed)
        assertEqual(reason, "stunned")
        assertEqual(result.outcome, "skip")
        local used
        withRandom({}, function()
            used = engine:tryUseAbility(player, "test_attack", 3, 2)
        end)
        assertFalse(used)
        assertTrue(failures[#failures].consumesTurn)
        assertTrue(turnSystem:endEnemyTurn())
        assertEqual(world:getComponent(player, "Buffs").activeBuffs.stunned, nil)
    end)

    register("direct casts validate usability, hooks and live targets before resolving control", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local ability = {abilities = {test_attack = true, heal = true}, cooldowns = {}}
        local actor = addActor({player = true, ability = ability})
        local enemy = addActor({x = 3, y = 2})
        local engine = installEngine()
        addTestAttack(engine)
        engine.abilities.test_attack.cost = {energy = 5}
        local stats = world:getComponent(actor, "Stats")
        local active = world:getComponent(actor, "Buffs").activeBuffs
        active.confused = {duration = 3}
        local resolved = track(events, "ActionControlResolved")
        local failures = track(events, "AbilityUseFailed")
        local relocated = track(events, "EntityRelocated")
        local function reject(id, x, y)
            local used, reason = engine:tryUseAbility(actor, id, x, y)
            assertFalse(used)
            assertTrue(reason)
            assertFalse(failures[#failures].consumesTurn)
        end
        local draws = withRandom({0}, function()
            reject("missing", 3, 2)
            reject("punch", 3, 2) -- not learned
            ability.cooldowns.test_attack = 2
            reject("test_attack", 3, 2)
            ability.cooldowns.test_attack = 0
            stats.current.energy = 4
            reject("test_attack", 3, 2)
            stats.current.energy = 50
            reject("test_attack", 2, 3) -- empty tile
            reject("test_attack", nil, nil)
            reject("heal", 3, 2) -- wrong self target
            engine:registerAbilityHooks("heal", {validate = function() return false, "invalid" end})
            reject("heal", 2, 2)
            engine:registerAbilityHooks("test_attack", {resolveTargets = function() return {} end})
            reject("test_attack", 3, 2)
            engine:registerAbilityHooks("test_attack", {})
            world:despawn(enemy)
            reject("test_attack", 3, 2) -- pending removal, still in spatial hash
        end)
        assertEqual(draws, 0)
        assertEqual(#resolved, 0)
        assertEqual(#relocated, 0)
        assertEqual(stats.current.energy, 50)
        assertEqual(ability.cooldowns.test_attack, 0)
        assertEqual(ability.cooldowns.heal, nil)
        assertEqual(engine._nextCastId, 1)
    end)

    register("Confusion resolves one stumble or a boxed-in whiff", function()
        local _, events, _, addActor, installEngine = makeFixture()
        local actor = addActor({x = 2, y = 2, strength = 0})
        local engine = installEngine()
        withRandom({0.5}, function()
            events:emit("BuffApplyRequest", {source = actor, target = actor, buffId = "confused"})
        end)
        local allowed, reason, stumbled
        withRandom({0, 0.5}, function()
            allowed, reason, stumbled = engine:checkActionControl(actor, "melee", {
                canMoveTo = function(x, y) return x == 2 and y == 1 end,
            })
        end)
        assertFalse(allowed)
        assertEqual(reason, "confused")
        assertEqual(stumbled.outcome, "stumble")
        assertEqual(stumbled.stumbleX, 2)
        assertEqual(stumbled.stumbleY, 1)
        assertTrue(stumbled.consumesTurn)

        local boxedAllowed, boxedReason, boxed
        withRandom({0}, function()
            boxedAllowed, boxedReason, boxed = engine:checkActionControl(actor, "move", {
                canMoveTo = function() return false end,
            })
        end)
        assertFalse(boxedAllowed)
        assertEqual(boxedReason, "confused_boxed_in")
        assertEqual(boxed.outcome, "whiff")
        assertTrue(boxed.consumesTurn)
    end)

    register("a confused cast can stumble diagonally onto loot but not through two real blockers", function()
        for _, blocked in ipairs({false, true}) do
            local world, events, map, addActor, installEngine = makeFixture()
            local actor = addActor({ability = {abilities = {test_attack = true}, cooldowns = {}}})
            addActor({x = 3, y = 2})
            local landing = world:spawn({Position = {x = 1, y = 1}, InventoryItem = {itemId = "bandage"}})
            world:spawn({Position = {x = 1, y = 2}, InventoryItem = {}, Solid = blocked and {} or nil})
            for _, key in ipairs({"2,1", "3,1", "1,3", "2,3", "3,3"}) do
                local x, y = key:match("^(%d+),(%d+)$")
                setSolid(map, tonumber(x), tonumber(y), true)
            end
            local engine = installEngine()
            addTestAttack(engine)
            world:getComponent(actor, "Buffs").activeBuffs.confused = {duration = 3}
            local relocated = track(events, "EntityRelocated")
            local damage = track(events, "DamageRequest")
            local draws = withRandom({0, 0}, function()
                local ok, _, result = engine:tryUseAbility(actor, "test_attack", 3, 2)
                assertFalse(ok)
                assertEqual(result.outcome, blocked and "whiff" or "stumble")
                assertTrue(result.consumesTurn)
            end)
            assertEqual(draws, blocked and 1 or 2)
            assertEqual(#damage, 0)
            assertEqual(#relocated, blocked and 0 or 1)
            local pos = world:getComponent(actor, "Position")
            assertEqual(pos.x, blocked and 2 or 1)
            assertEqual(pos.y, blocked and 2 or 1)
            assertEqual(world:getComponent(landing, "InventoryItem").itemId, "bandage")
            assertEqual(#world:getSpatialHash():getAt(1, 1), blocked and 1 or 2)
        end
    end)

    register("knockback crosses and lands on loose loot without collision damage or stun", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local source, target = addActor(), addActor({x = 3, y = 2})
        local drops = {}
        for x = 4, 5 do
            drops[x] = world:spawn({Position = {x = x, y = 2}, InventoryItem = {itemId = "bandage"}})
        end
        installEngine()
        local collisions = track(events, "KnockbackCollision")
        local damage = track(events, "DamageRequest")
        local moved = track(events, "KnockbackApplied")
        local result = {}
        local draws = withRandom({0}, function()
            events:emit("KnockbackRequest", {source = source, target = target, distance = 2, result = result})
        end)
        assertTrue(result.success)
        assertEqual(draws, 1, "no collision stun roll")
        assertEqual(#collisions, 0)
        assertEqual(#damage, 0)
        assertEqual(#moved, 1)
        assertEqual(world:getComponent(target, "Position").x, 5)
        assertEqual(world:getComponent(target, "Stats").current.hp, 100)
        assertEqual(world:getComponent(target, "Buffs").activeBuffs.stunned, nil)
        world:processDespawns()
        for x, id in pairs(drops) do
            assertEqual(world:getComponent(id, "InventoryItem").itemId, "bandage")
            assertEqual(world:getComponent(id, "Position").x, x)
        end
    end)

    register("solid, actor and player items and other non-loot occupants still cause knockback collision", function()
        for _, kind in ipairs({"Solid", "Actor", "Player", "bare"}) do
            local world, events, _, addActor, installEngine = makeFixture()
            local source, target = addActor(), addActor({x = 3, y = 2})
            world:spawn({Position = {x = 4, y = 2}, InventoryItem = {}})
            local blocker = {Position = {x = 4, y = 2}}
            if kind ~= "bare" then blocker.InventoryItem, blocker[kind] = {}, {} end
            world:spawn(blocker)
            installEngine()
            local collisions = track(events, "KnockbackCollision")
            withRandom({0, 0.99}, function()
                events:emit("KnockbackRequest", {source = source, target = target, attackDamage = 28})
            end)
            assertEqual(#collisions, 1)
            assertEqual(collisions[1].collisionType, "entity")
            assertEqual(world:getComponent(target, "Position").x, 3)
            assertTrue(world:getComponent(target, "Stats").current.hp < 100)
        end
    end)

    register("Wall knockback collision deals seven damage and can stun", function()
        local world, events, map, addActor, installEngine = makeFixture()
        setSolid(map, 4, 2, true)
        local source = addActor({x = 2, y = 2, strength = 10, agility = 10})
        local target = addActor({x = 3, y = 2, strength = 0})
        local engine = installEngine()
        local dealt = track(events, "DamageDealt")
        local collisions = track(events, "KnockbackCollision")
        withRandom({0.5, 0.1}, function()
            events:emit("KnockbackRequest", {
                source = source, target = target, distance = 1, attackDamage = 28, result = {},
            })
        end)
        assertEqual(#collisions, 1)
        assertEqual(collisions[1].collisionDamage, 7)
        assertEqual(#dealt, 1)
        assertEqual(dealt[1].actualDamage, 7)
        assertTrue(dealt[1].isCollision)
        assertFalse(dealt[1].isDot)
        assertEqual(world:getComponent(target, "Position").x, 3)
        assertTrue(world:getComponent(target, "Buffs").activeBuffs.stunned ~= nil)
    end)

    register("consumable preflight is read-only and recognizes an active cure at full health", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local actor = addActor()
        local engine = installEngine()
        local stats = world:getComponent(actor, "Stats")
        local heals = track(events, "HealingApplied")
        local energy = track(events, "EnergyRestored")
        local removals = track(events, "BuffRemoved")
        local function rejected(id, expected, amount)
            local allowed, reason = engine:canUseConsumable(actor, id, amount)
            assertFalse(allowed)
            assertEqual(reason, expected)
        end
        rejected("missing", "unknown_effect")
        rejected("weapon_attack_damage", "unsupported_consumable_effect")
        rejected("heal_potion", "at_max")
        rejected("restore_energy_minor", "at_max")
        rejected("bandage", "at_max")
        events:emit("BuffApplyRequest", {source = actor, target = actor, buffId = "bleeding"})
        assertTrue(engine:canUseConsumable(actor, "bandage", 0))
        assertTrue(engine:getBuffsComponent(actor).activeBuffs.bleeding)
        stats.current.hp, stats.current.energy = 99, 49
        rejected("heal_potion", "no_effect", 0)
        assertTrue(engine:canUseConsumable(actor, "heal_potion"))
        assertTrue(engine:canUseConsumable(actor, "restore_energy_minor"))
        assertEqual(stats.current.hp, 99)
        assertEqual(stats.current.energy, 49)
        assertEqual(#heals + #energy + #removals, 0)
    end)

    register("Consumable requests resolve synchronously and bandage cures bleed plus heals", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local actor = addActor({x = 2, y = 2, strength = 0, hp = 50, maxHp = 100, energy = 10})
        local engine = installEngine()
        events:emit("BuffApplyRequest", {source = actor, target = actor, buffId = "bleeding"})
        local potionResult = {}
        events:emit("ConsumableEffectRequest", {
            source = actor, target = actor, effectId = "heal_potion", baseValue = 35, result = potionResult,
        })
        assertTrue(potionResult.success)
        assertEqual(potionResult.restored, 35)
        assertEqual(world:getComponent(actor, "Stats").current.hp, 85)

        local energyResult = {}
        events:emit("EnergyRestoreRequest", {
            source = actor, target = actor, effectId = "restore_energy_minor", baseValue = 25,
            result = energyResult,
        })
        assertTrue(energyResult.success)
        assertEqual(energyResult.actualAmount, 25)
        assertEqual(world:getComponent(actor, "Stats").current.energy, 35)

        local bandageResult = {}
        events:emit("ConsumableEffectRequest", {
            source = actor, target = actor, effectId = "bandage", baseValue = 10, result = bandageResult,
        })
        assertTrue(bandageResult.success)
        assertEqual(bandageResult.actualHeal, 10)
        assertEqual(bandageResult.cured[1], "bleeding")
        assertEqual(world:getComponent(actor, "Stats").current.hp, 95)
        assertEqual(world:getComponent(actor, "Buffs").activeBuffs.bleeding, nil)
    end)

    register("Stats recalculation uses immutable baselines and cumulative progression deltas", function()
        local world, _, _, addActor, installEngine = makeFixture()
        local actor = addActor({strength = 10, agility = 5, sensing = 5, spirit = 5, magic = 5})
        local engine = installEngine()
        local stats = world:getComponent(actor, "Stats")
        local baselineBlock = stats.computed.blockChance
        engine:recalculateStats(actor, {maxHp = 10, maxEnergy = 5})
        stats.modifiers.test_gear = {blockChance = 10, defense = 4}
        engine:recalculateStats(actor)
        engine:recalculateStats(actor)
        assertEqual(stats.computed.blockChance, baselineBlock + 10)
        assertEqual(stats.computed.defense, 4)
        assertEqual(stats.max.hp, 110)
        assertEqual(stats.max.energy, 55)
        stats.base.spirit = 6
        engine:recalculateStats(actor)
        assertEqual(stats.max.hp, 112)
    end)

    register("Successful primary hits dispatch weapon procs and hit callbacks once", function()
        local _, events, _, addActor, installEngine = makeFixture()
        local weapon = greatswordOverrides()
        weapon.bleedChance = 1
        local source = addActor({
            x = 2, y = 2, strength = 10, weapon = weapon,
            ability = {abilities = {test_attack = true}, cooldowns = {}},
        })
        local target = addActor({x = 3, y = 2, strength = 0})
        local engine = installEngine()
        addTestAttack(engine)
        local onHitCount = 0
        engine:registerAbilityHooks("test_attack", {
            onHit = function() onHitCount = onHitCount + 1 end,
        })
        local procs = track(events, "WeaponHitProc")
        local ok
        withRandom({0, 0.99, 0.99, 0}, function()
            ok = engine:tryUseAbility(source, "test_attack", 3, 2)
        end)
        assertTrue(ok)
        assertEqual(onHitCount, 1)
        assertEqual(#procs, 1)
        assertEqual(procs[1].proc, "bleed")
        assertTrue(engine:getBuffsComponent(target).activeBuffs.bleeding ~= nil)
        engine:removeBuff(target, "bleeding", "test_reset")
        engine.abilities.test_attack.noWeaponHitProcs = true
        withRandom({0, 0.99, 0.99}, function()
            ok = engine:tryUseAbility(source, "test_attack", 3, 2)
        end)
        assertTrue(ok)
        assertEqual(onHitCount, 2)
        assertEqual(#procs, 1)
        assertEqual(engine:getBuffsComponent(target).activeBuffs.bleeding, nil)
    end)

    register("Stance modifiers and weapon-tagged passive recalculate without drift", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local ability = {abilities = {gs_brutal_training = true}, cooldowns = {}}
        local actor = addActor({
            player = true, strength = 10, agility = 0, sensing = 0, tenacity = 3,
            weaponId = "greatsword", ability = ability,
        })
        local stats = world:getComponent(actor, "Stats")
        stats.computed.controlResistance = 0.02
        stats.modifiers.charm = {controlResistance = 0.04}
        local engine = installEngine()
        Content.get().install(engine)
        engine.abilities.gs_brutal_training = {
            id = "gs_brutal_training",
            mode = AbilityDef.Mode.PASSIVE,
            passiveBuff = "gs_brutal_training_buff",
            requiresWeaponTags = {"two-handed", "sword"},
        }
        local function checkTenacity(expected)
            assertEqual(stats.base.tenacity, 3)
            assertEqual(stats.computed.tenacity, expected)
            assertNear(stats.computed.controlResistance, 0.06 + expected * 0.01)
        end
        checkTenacity(3)
        assertTrue(engine:applyPassiveAbilities(actor))
        engine:applyPassiveAbilities(actor)
        checkTenacity(8)
        assertEqual(stats.max.energy, 55)
        assertEqual(stats.current.energy, 55)
        assertEqual(stats.computed.critChance, 0.04)
        events:emit("BuffApplyRequest", {source = actor, target = actor, buffId = "gs_stance_buff", duration = 10})
        checkTenacity(13)
        engine:recalculateStats(actor)
        engine:recalculateStats(actor)
        checkTenacity(13)
        local resisted = {}
        withRandom({0.83}, function()
            events:emit("BuffApplyRequest", {target = actor, buffId = "stunned", result = resisted})
        end)
        assertEqual(resisted.reason, "resisted", "both +5 bonuses must reduce the status chance to 81%")
        events:emit("BuffApplyRequest", {
            source = actor, target = actor, buffId = "gs_stance_heavy_buff", duration = 10,
        })
        assertEqual(stats.computed.blockChance, 25)
        assertEqual(stats.computed.blockPower, 22)
        engine:removeBuff(actor, "gs_stance_heavy_buff", "stance_switch")
        events:emit("BuffApplyRequest", {
            source = actor, target = actor, buffId = "gs_stance_light_buff", duration = 10,
        })
        assertEqual(stats.computed.dodge, 7)
        assertNear(stats.computed.critChance, 0.11)
        world:setComponent(actor, "Weapon", {weaponId = "fists"})
        engine:applyPassiveAbilities(actor)
        assertEqual(engine:getBuffsComponent(actor).activeBuffs.gs_brutal_training_buff, nil)
        assertEqual(stats.max.energy, 50)
        assertEqual(stats.current.energy, 50)
        checkTenacity(8)
        engine:removeBuff(actor, "gs_stance_buff")
        checkTenacity(3)
    end)

    register("Tenacity resists control statuses and knockback by explicit chance points", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local source = addActor({x = 2, y = 2, strength = 10})
        local target = addActor({x = 3, y = 2, strength = 0, tenacity = 10})
        local engine = installEngine()
        assertEqual(world:getComponent(target, "Stats").computed.controlResistance, 0.1)
        local resistedStatus = {result = {}}
        withRandom({0.47}, function()
            events:emit("BuffApplyRequest", {
                source = source, target = target, buffId = "stunned", duration = 1,
                chance = 0.5, result = resistedStatus.result,
            })
        end)
        assertFalse(resistedStatus.result.success)
        assertEqual(resistedStatus.result.reason, "resisted")
        assertEqual(engine:getBuffsComponent(target).activeBuffs.stunned, nil)

        local resistedKnockback = {success = true}
        withRandom({0.47}, function()
            events:emit("KnockbackRequest", {
                source = source, target = target, chance = 0.5, distance = 1,
                result = resistedKnockback,
            })
        end)
        assertFalse(resistedKnockback.success)
        assertEqual(resistedKnockback.reason, "resisted")
        assertEqual(world:getComponent(target, "Position").x, 3)
    end)

    register("Control-effect chance and resistance roll once through RuleEngine", function()
        local world, _, _, addActor, installEngine = makeFixture()
        local source = addActor({x = 2, y = 2})
        local target = addActor({x = 3, y = 2, tenacity = 10})
        local engine = installEngine()
        assertNear(world:getComponent(target, "Stats").computed.controlResistance, 0.1)

        engine.effects.control_resistance_probe = EffectDef.create({
            id = "control_resistance_probe",
            type = EffectDef.Type.BUFF,
            buffId = "stunned",
            chance = 0.5,
            duration = 1,
        })
        local draws, result = withRandom({0.43}, function()
            return engine:applyEffect("control_resistance_probe", source, target)
        end)
        assertEqual(draws, 1, "effect chance and control resistance must share one roll")
        assertTrue(result.success)
        assertTrue(engine:getBuffsComponent(target).activeBuffs.stunned,
            "0.43 should pass the once-adjusted 0.45 chance")
    end)

    register("Generic target resolution honors empty-target opt-in", function()
        local _, _, _, addActor, installEngine = makeFixture()
        local source = addActor({x = 2, y = 2})
        local engine = installEngine()
        local accepted, outcomes = engine:applyAbility(source, {
            id = "empty_target_opt_in",
            targetType = AbilityDef.TargetType.SINGLE,
            effects = {},
            allowEmptyTargets = true,
        }, 4, 2, {})
        assertTrue(accepted, "allowEmptyTargets should permit an empty resolved target list")
        assertEqual(#outcomes, 0)

        local rejected, _, reason = engine:applyAbility(source, {
            id = "empty_target_default",
            targetType = AbilityDef.TargetType.SINGLE,
            effects = {},
        }, 4, 2, {})
        assertFalse(rejected)
        assertEqual(reason, "No valid targets")
    end)

    register("Action tokens prevent repeated confusion rolls across a bump-to-melee handoff", function()
        local _, events, _, addActor, installEngine = makeFixture()
        local actor = addActor({x = 2, y = 2, strength = 0})
        local engine = installEngine()
        withRandom({0.5}, function()
            events:emit("BuffApplyRequest", {source = actor, target = actor, buffId = "confused"})
        end)
        local first, second, firstReason, secondReason, firstResult, secondResult
        local calls = withRandom({0.99}, function()
            first, firstReason, firstResult = engine:checkActionControl(actor, "move", {actionToken = "bump-1"})
            second, secondReason, secondResult = engine:checkActionControl(actor, "melee", {actionToken = "bump-1"})
        end)
        assertEqual(calls, 1)
        assertTrue(first)
        assertTrue(second)
        assertEqual(firstResult, secondResult)
        engine:clearActionControl("bump-1")
    end)

    register("RuleEngine helper names stay local", function()
        for name in pairs(_G) do
            assertFalse(type(name) == "string" and name:match("^_ruleEngine"),
                "leaked global rule helper " .. tostring(name))
        end
    end)

    register("RuleEngine effect fallbacks work without an event bus", function()
        local world, _, _, addActor = makeFixture()
        local source = addActor({x = 2, y = 2})
        local target = addActor({x = 3, y = 2})
        local engine = RuleEngine.createRuleEngine(world, nil)

        engine.effects.no_bus_damage = EffectDef.create({
            id = "no_bus_damage",
            type = EffectDef.Type.DAMAGE,
            damageType = EffectDef.DamageType.PHYSICAL,
            value = 7,
        })
        engine.effects.no_bus_buff = EffectDef.create({
            id = "no_bus_buff",
            type = EffectDef.Type.BUFF,
            buffId = "shield",
            duration = 2,
        })
        local damage = engine:applyEffect("no_bus_damage", source, target, {isDot = true})
        assertTrue(damage.success)
        assertEqual(damage.actualDamage, 7)
        local buff = engine:applyEffect("no_bus_buff", source, target)
        assertTrue(buff.success)
        assertTrue(engine:getBuffsComponent(target).activeBuffs.shield)
    end)

    register("Search resolves through the common ability effect and consumes exactly one turn", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local ability = {
            abilities = {search = true},
            cooldowns = {},
            charges = {},
            hotbar = {"basic_attack", "search"},
        }
        local player = addActor({x = 2, y = 2, player = true, ability = ability})
        local turn = addTurnSystem(world)
        local engine = installEngine()
        local energy = world:getComponent(player, "Stats").current.energy
        local requests, used, turnStarts, turnEnds = {}, track(events, "AbilityUsed"), 0, 0
        events:on("SearchRequest", function(data)
            requests[#requests + 1] = data
            data.result.traps = 2
            data.result.doors = 1
            data.result.door = true
            data.result.found = 3
            data.result.success = true
        end, 1000)
        events:on("PlayerTurnStart", function() turnStarts = turnStarts + 1 end)
        events:on("PlayerTurnEnd", function() turnEnds = turnEnds + 1 end)

        events:emit("AbilityUse", {entity = player, abilityId = "search"})
        assertEqual(#requests, 1)
        assertEqual(requests[1].source, player)
        assertEqual(requests[1].target, player)
        assertEqual(requests[1].effectId, "search_area")
        assertEqual(requests[1].result.found, 3)
        assertEqual(#used, 1)
        assertEqual(turnStarts, 1)
        assertEqual(turnEnds, 1)
        assertEqual(turn:getPhase(), "enemy")
        assertEqual(world:getComponent(player, "Stats").current.energy, energy)
        assertEqual(ability.cooldowns.search, nil)
    end)

    register("greatsword and dagger melee resolve every footprint square to one owner", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local ability = {
            abilities = {basic_attack = true, gs_step_slash = true, dg_ambush = true},
            cooldowns = {},
            charges = {},
        }
        local player = addActor({
            x = 3, y = 3, player = true, weaponId = "greatsword", ability = ability,
        })
        local boss = addActor({x = 5, y = 4, strength = 0, hp = 1000000, maxHp = 1000000})
        world:addComponent(boss, "Actor", {
            immobile = true,
            footprint = {width = 2, height = 2, anchorX = 1, anchorY = 1},
        })
        local blockers = Occupancy.addFootprint(world, boss)
        assertEqual(#blockers, 3)
        local engine = installEngine()
        Content.get().install(engine)
        local turn = addTurnSystem(world)
        local fog = {}
        for key, value in pairs(require("src.systems.fog_of_war")) do fog[key] = value end
        world:addSystem(fog)
        fog:loadMap(10, 10)
        fog.viewRange = 7
        local input = {}
        for key, value in pairs(require("src.systems.input")) do input[key] = value end
        world:addSystem(input)
        input:setTurnSystem(turn)
        input:setRuleEngine(engine)
        function input:_screenToWorldTile(x, y) return x, y end
        local movement = {}
        for key, value in pairs(require("src.systems.movement")) do movement[key] = value end
        world:addSystem(movement)
        movement:setRuleEngine(engine)
        local requests = track(events, "DamageRequest")
        local cells = {
            {x = 4, y = 3, px = 3, py = 3},
            {x = 5, y = 3, px = 5, py = 2},
            {x = 4, y = 4, px = 3, py = 4},
            {x = 5, y = 4, px = 5, py = 5},
        }

        for _, weaponId in ipairs({"greatsword", "dagger"}) do
            world:setComponent(player, "Weapon", {weaponId = weaponId})
            local abilityId = weaponId == "greatsword" and "basic_attack" or "dg_ambush"
            for _, cell in ipairs(cells) do
                world:setComponent(player, "Position", {x = cell.px, y = cell.py})
                fog:update(world, 0)
                ability.cooldowns[abilityId] = nil
                local hoverTile, hovered = input:getHoveredTarget(cell.x, cell.y)
                assertEqual(hoverTile.x, cell.x)
                assertEqual(hoverTile.y, cell.y)
                assertEqual(hovered, boss, "hovering any footprint square resolves to its owner")
                local before = #requests
                withRandom({0, 0.99, 0.99, 0.99}, function()
                    input:handleAbility(abilityId)
                    assertTrue(input:isInAimMode(), abilityId .. " should enter aim mode")
                    input:handleAimClick(cell.x, cell.y)
                end)
                assertEqual(#requests, before + 1,
                    string.format("%s at %d,%d hits exactly once", abilityId, cell.x, cell.y))
                assertEqual(requests[#requests].target, boss)
                assertEqual(turn:getPhase(), "enemy", "a valid aim consumes one action")
                assertTrue(turn:endEnemyTurn())
            end
        end

        world:setComponent(player, "Weapon", {weaponId = "greatsword"})
        world:setComponent(player, "Position", {x = 3, y = 3})
        fog:update(world, 0)
        local beforeHidden = #requests
        fog.visible[3][4] = false
        input:handleAbility("basic_attack")
        input:handleAimClick(4, 3)
        assertEqual(#requests, beforeHidden, "unseen footprint cells cannot be targeted")
        assertTrue(input:isInAimMode(), "clicking an unseen tile leaves aim available")
        fog.visible[3][4] = true
        withRandom({0, 0.99, 0.99, 0.99}, function() input:handleAimClick(4, 3) end)
        assertEqual(#requests, beforeHidden + 1, "the same tile is targetable once visible")
        assertTrue(turn:endEnemyTurn())

        world:setComponent(player, "Position", {x = 2, y = 2})
        fog:update(world, 0)
        local beforeRange = #requests
        input:handleAbility("basic_attack")
        input:handleAimClick(5, 4)
        assertEqual(#requests, beforeRange, "an out-of-range footprint square cannot be targeted")
        assertFalse(input:isInAimMode(), "an out-of-range selection cancels aim")

        world:setComponent(player, "Weapon", {weaponId = "greatsword"})
        world:setComponent(player, "Position", {x = 3, y = 3})
        local beforeBump = #requests
        withRandom({0, 0.99, 0.99, 0.99}, function()
            events:emit("MoveAttempt", {entity = player, dx = 1, dy = 0, isPlayer = true})
        end)
        assertEqual(#requests, beforeBump + 1, "bumping a non-anchor footprint tile should attack")
        assertEqual(requests[#requests].target, boss)
        assertEqual(world:getComponent(player, "Position").x, 3,
            "a bump attack leaves the player in place")
        assertEqual(world:getComponent(player, "Position").y, 3)
        assertTrue(turn:endEnemyTurn())

        world:setComponent(player, "Weapon", {weaponId = "greatsword"})
        world:setComponent(player, "Position", {x = 3, y = 4})
        local beforeArea = #requests
        withRandom({0, 0.99, 0.99, 0.99}, function()
            local ok, reason = engine:tryUseAbility(player, "gs_step_slash", 4, 4)
            assertTrue(ok, reason)
        end)
        assertEqual(#requests, beforeArea + 1,
            "one cleave covering two footprint cells must apply one attack")
        assertEqual(requests[#requests].target, boss)

        local bossPos = world:getComponent(boss, "Position")
        local x, y = bossPos.x, bossPos.y
        events:emit("MoveAttempt", {entity = boss, dx = 1, dy = 0, isPlayer = false})
        assertEqual(world:getComponent(boss, "Position").x, x, "an immobile actor ignores MoveAttempt")
        assertEqual(world:getComponent(boss, "Position").y, y)
        world:addComponent(boss, "AIState", {
            state = "chasing", alertedTurn = 0, targetX = 3, targetY = 4,
        })
        local ai = {}
        for key, value in pairs(require("src.systems.ai")) do ai[key] = value end
        world:addSystem(ai)
        ai:setRuleEngine(engine)
        ai:update(world, 0)
        assertEqual(world:getComponent(boss, "Position").x, x, "immobile AI cannot chase")
        assertEqual(world:getComponent(boss, "Position").y, y)
        local knockback = engine:applyEffect("knockback_1", player, boss)
        assertFalse(knockback.success)
        assertEqual(knockback.reason, "immobile")
        local relocated, relocationReason = engine:relocateEntity(boss, 6, 4)
        assertFalse(relocated)
        assertEqual(relocationReason, "Target is immobile")
        assertEqual(world:getComponent(boss, "Position").x, x)
        assertEqual(world:getComponent(boss, "Position").y, y)

        assertEqual(Occupancy.removeFootprint(world, boss), 3)
        for _, result in ipairs(world:query({"FootprintBlocker"})) do
            if result.components.FootprintBlocker.owner == boss then
                assert(world:hasComponent(result.id, "ShouldDespawn"))
                assertEqual(world:getComponent(result.id, "Position"), nil,
                    "death cleanup immediately removes each blocker from occupied space")
            end
        end
    end)

    register("ordinary movement can step onto a trap and trigger it", function()
        local world, events, _, addActor = makeFixture()
        local player = addActor({x = 2, y = 2, player = true})
        local trap = world:spawn({
            Position = {x = 3, y = 2},
            Trap = {damage = 8, detected = true},
        })
        local movement = {}
        for key, value in pairs(require("src.systems.movement")) do movement[key] = value end
        world:addSystem(movement)
        local triggered = 0
        events:on("TrapTriggered", function(data)
            assertEqual(data.entity, player)
            assertEqual(data.trap, trap)
            triggered = triggered + 1
        end)

        events:emit("MoveAttempt", {entity = player, dx = 1, dy = 0, isPlayer = true})
        assertEqual(world:getComponent(player, "Position").x, 3)
        assertEqual(world:getComponent(player, "Position").y, 2)
        assertEqual(triggered, 1)
        assertTrue(world:hasComponent(trap, "ShouldDespawn"))
    end)

    register("immobile footprint AI can punch a player beside a non-anchor cell", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local player = addActor({x = 4, y = 4, player = true})
        local boss = addActor({
            x = 6, y = 5,
            ability = {abilities = {punch = true}, cooldowns = {}},
        })
        world:addComponent(boss, "Actor", {
            prototypeId = "footprint_puncher",
            immobile = true,
            footprint = {width = 2, height = 2, anchorX = 1, anchorY = 1},
        })
        world:addComponent(boss, "AIState", {
            state = "chasing", alertedTurn = 0, targetX = 4, targetY = 4,
        })
        Occupancy.addFootprint(world, boss)
        local engine = installEngine()
        world:getComponent(boss, "Stats").computed.fieldOfView = 6
        local turn = addTurnSystem(world)
        local ai = {}
        for key, value in pairs(require("src.systems.ai")) do ai[key] = value end
        world:addSystem(ai)
        ai:setRuleEngine(engine)
        local used, dealt = track(events, "AbilityUsed"), track(events, "DamageDealt")
        local bossPos = world:getComponent(boss, "Position")
        turn:consumePlayerAction({entity = player, action = "wait"})
        withRandom({0, 0, 0.99, 0.99, 0.99}, function() ai:update(world, 0) end)

        assertEqual(#used, 1)
        assertEqual(used[1].abilityId, "punch")
        assertEqual(used[1].targetX, 4)
        assertEqual(used[1].targetY, 4)
        assertEqual(#dealt, 1, "the existing punch should resolve through the non-anchor cell")
        assertEqual(dealt[1].target, player)
        assert(world:getComponent(player, "Stats").current.hp < 100)
        assertEqual(world:getComponent(boss, "Position").x, bossPos.x)
        assertEqual(world:getComponent(boss, "Position").y, bossPos.y)
        assertEqual(turn:getPhase(), "player")
    end)

    register("leaving threat range from a non-anchor footprint cell triggers one opportunity attack", function()
        local world, events, _, addActor, installEngine = makeFixture()
        local player = addActor({x = 3, y = 3, player = true})
        local boss = addActor({x = 5, y = 4, strength = 0})
        world:addComponent(boss, "Actor", {
            immobile = true,
            footprint = {width = 2, height = 2, anchorX = 1, anchorY = 1},
        })
        Occupancy.addFootprint(world, boss)
        local engine = installEngine()
        local movement = {}
        for key, value in pairs(require("src.systems.movement")) do movement[key] = value end
        world:addSystem(movement)
        movement:setRuleEngine(engine)
        local attacks = track(events, "OpportunityAttack")

        events:emit("MoveAttempt", {entity = player, dx = 0, dy = 1, isPlayer = true})
        assertEqual(#attacks, 0, "moving between adjacent footprint cells stays in threat range")
        events:emit("MoveAttempt", {entity = player, dx = 0, dy = 1, isPlayer = true})
        assertEqual(#attacks, 1)
        assertEqual(attacks[1].attacker, boss)
        assertEqual(attacks[1].target, player)
    end)
end
