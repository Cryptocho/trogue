local ECS = require("src.core.ecs")
local Events = require("src.core.events")
local RuleEngine = require("src.core.rule_engine")
local WeaponSystem = require("src.systems.weapon_system")
local MovementSystem = require("src.systems.movement")
local Terrain = require("src.core.terrain")
local Greatsword = require("src.content.weapons.greatsword.plugin")
local Dagger = require("src.content.weapons.dagger.plugin")
local TurnSystem = require("src.systems.turn")
local InputSystem = require("src.systems.input")
local AISystem = require("src.systems.ai")
local InventorySystem = require("src.systems.inventory_system")
local Occupancy = require("src.core.occupancy")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function truthy(value, message)
    if not value then error(message or "expected a truthy value", 2) end
end

local function addSystem(world, definition)
    local system = {}
    for key, value in pairs(definition) do system[key] = value end
    world:addSystem(system)
    return system
end

local function setTestTerrain(world, width, height)
    local rows = {}
    for y = 1, height do rows[y] = string.rep(".", width) end
    Terrain.set(world, Terrain.create(rows, "forest"))
end

local function fixture()
    local world = ECS.createWorld()
    local events = Events.createEventBus()
    world.eventBus = events
    setTestTerrain(world, 12, 12)
    local weaponSystem = {}
    for key, value in pairs(WeaponSystem) do weaponSystem[key] = value end
    world:addSystem(weaponSystem)
    local movementSystem = {}
    for key, value in pairs(MovementSystem) do movementSystem[key] = value end
    world:addSystem(movementSystem)

    local function actor(options)
        options = options or {}
        local components = {
            Position = {x = options.x or 2, y = options.y or 2},
            Weapon = {weaponId = options.weapon or "fists"},
            Stats = {
                base = {
                    strength = options.strength == nil and 10 or options.strength,
                    agility = options.agility == nil and 5 or options.agility,
                    sensing = options.sensing == nil and 5 or options.sensing,
                    spirit = 0, magic = 0, tenacity = 0,
                },
                current = {hp = options.hp or 100, energy = options.energy or 80},
                max = {hp = options.maxHp or options.hp or 100, energy = options.maxEnergy or 100},
                computed = {
                    hitRate = 0, dodge = 0, blockChance = options.blockChance or 0,
                    blockPower = 0, critChance = 0, critMultiplier = 1.5,
                    defense = 0, damageReduction = 0,
                },
                modifiers = {},
            },
            Ability = {
                abilities = options.abilities or {},
                cooldowns = {}, hotbar = {}, charges = {},
            },
            Buffs = {activeBuffs = {}},
        }
        if options.player then components.Player = {} else
            components.Actor = {prototypeId = "test_enemy"}
            components.AIState = {state = "idle"}
        end
        return world:spawn(components)
    end

    local engine = RuleEngine.createRuleEngine(world, events)
    Greatsword.install(engine)
    Dagger.install(engine)
    movementSystem:setRuleEngine(engine)
    return world, events, engine, actor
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
    return result
end

return function(register)
    register("Dagger mastery and Ambush apply equipment-bound stats, bleeding weakness, and aggro", function()
        local world, _, engine, actor = fixture()
        addSystem(world, AISystem)
        local player = actor({
            player = true, weapon = "dagger",
            abilities = {basic_attack = true, dg_mastery = true, dg_ambush = true},
        })
        local enemy = actor({x = 3, y = 2, strength = 0, hp = 100})
        engine:applyPassiveAbilities(player)
        local stats = world:getComponent(player, "Stats")
        truthy(stats.computed.critChance >= 0.10, "Dagger mastery adds critical chance")
        truthy(stats.computed.hitRate >= 8, "Dagger mastery adds hit rate")
        truthy(stats.computed.blockChance >= 3, "Dagger mastery adds block chance")

        local used, reason = withRandom({0, 0.99, 0.99, 0}, function()
            return engine:tryUseAbility(player, "dg_ambush", 3, 2)
        end)
        truthy(used, reason)
        local buffs = world:getComponent(enemy, "Buffs").activeBuffs
        truthy(buffs.bleeding, "Ambush applies bleeding on its successful proc roll")
        truthy(buffs.dg_bleed_weakness_buff, "Bleeding also reduces dodge and block")
        equal(world:getComponent(enemy, "AIState").state, "chasing",
            "a damaged idle enemy immediately becomes hostile")

        world:setComponent(player, "Weapon", {weaponId = "shortsword"})
        engine:applyPassiveAbilities(player)
        equal(stats.modifiers.dg_mastery_buff, nil, "Dagger passives turn off after changing weapons")
    end)

    register("Weakpoint adds exactly one unblocked secondary attack and Parry ripostes a block", function()
        local world, events, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "dagger", strength = 0, sensing = 0,
            abilities = {basic_attack = true, dg_weakness = true, dg_parry = true},
        })
        local enemy = actor({x = 3, y = 2, strength = 0, hp = 200})
        local hits = {}
        events:on("DamageDealt", function(data) if data.source == player then hits[#hits + 1] = data end end)
        local used, reason = withRandom({0, 0.99, 0.99, 0, 0.99, 0.99}, function()
            return engine:tryUseAbility(player, "dg_weakness", 3, 2)
        end)
        truthy(used, reason)
        equal(#hits, 2, "Weakpoint produces a primary hit and one follow-up")
        equal(hits[1].isSecondary, false)
        equal(hits[2].isSecondary, true)

        local parrier = actor({
            player = true, x = 2, y = 5, weapon = "dagger", strength = 10, agility = 10, sensing = 10,
            abilities = {dg_parry = true},
        })
        local attacker = actor({x = 3, y = 5, strength = 0, hp = 100})
        local parried, parryReason = withRandom({0.99}, function()
            return engine:tryUseAbility(parrier, "dg_parry", 2, 5)
        end)
        truthy(parried, parryReason)
        truthy(world:getComponent(parrier, "Buffs").activeBuffs.dg_parry_buff)
        local before = world:getComponent(attacker, "Stats").current.hp
        withRandom({0, 0, 0, 0.99}, function()
            engine:applyEffect("damage_physical", attacker, parrier, {baseValue = 10})
        end)
        truthy(world:getComponent(attacker, "Stats").current.hp < before, "Parry deals a riposte")
        equal(world:getComponent(parrier, "Buffs").activeBuffs.dg_parry_buff, nil,
            "the successful riposte consumes the prepared parry")
    end)

    register("Dagger Parry has a real fifty-percent reaction on an ordinary successful block", function()
        local world, _, engine, actor = fixture()
        local defender = actor({
            player = true, weapon = "dagger", strength = 0, agility = 0, sensing = 0,
            blockChance = 100, abilities = {dg_parry = true},
        })
        local attacker = actor({x = 3, y = 2, strength = 0, hp = 100})
        withRandom({0, 0, 0, 0, 0.99, 0.99}, function()
            engine:applyEffect("damage_physical", attacker, defender, {baseValue = 10})
        end)
        truthy(world:getComponent(attacker, "Stats").current.hp < 100,
            "a successful 50% passive parry applies the dagger counter")
    end)

    register("Dagger Stance refreshes armor bonuses and extends on defense; Escape counts its landing crowd", function()
        local world, events, engine, actor = fixture()
        local player = actor({
            player = true, x = 4, y = 4, weapon = "dagger",
            abilities = {dg_stance = true},
        })
        world:addComponent(player, "Equipment", {slots = {helmet = 1}})
        world:addComponent(player, "Inventory", {
            items = {[1] = {itemId = "equipment_iron_helmet"}},
        })
        local enemy = actor({x = 5, y = 4, strength = 0})
        local used, reason = engine:tryUseAbility(player, "dg_stance", 4, 4)
        truthy(used, reason)
        local stance = world:getComponent(player, "Buffs").activeBuffs.dg_stance_buff
        equal(stance.duration, 15)
        equal(world:getComponent(player, "Stats").modifiers.dg_stance_buff.blockPower, 5)
        events:emit("AttackBlocked", {source = enemy, target = player})
        equal(stance.duration, 16, "a successful block extends the stance")

        local world2, _, engine2, actor2 = fixture()
        local escape = actor2({
            player = true, x = 4, y = 4, weapon = "dagger", agility = 5, sensing = 4,
            abilities = {dg_escape = true},
        })
        actor2({x = 8, y = 4, strength = 0})
        used, reason = engine2:tryUseAbility(escape, "dg_escape", 7, 4)
        truthy(used, reason)
        equal(world2:getComponent(escape, "Position").x, 7)
        local escapeModifiers = world2:getComponent(escape, "Stats").modifiers.dg_escape_buff
        equal(escapeModifiers.dodge, 5)
        equal(escapeModifiers.blockChance, 2)
        equal(escapeModifiers.blockPower, 8)
    end)

    register("Dagger escape range, landing defense and Bloodlust count a footprint owner once", function()
        local world, _, engine, actor = fixture()
        local player = actor({
            player = true, x = 7, y = 7, weapon = "dagger", agility = 5, sensing = 4,
            abilities = {dg_escape = true, dg_bloodlust = true},
        })
        local boss = actor({x = 8, y = 6, strength = 0})
        world:setComponent(boss, "Actor", {
            prototypeId = "test_large_enemy",
            footprint = {width = 2, height = 2, anchorX = 1, anchorY = 1},
        })
        Occupancy.addFootprint(world, boss)
        local bossBuffs = world:getComponent(boss, "Buffs")
        bossBuffs.activeBuffs.bleeding = {duration = 2}

        local escape = engine.abilities.dg_escape
        local valid, reason = engine.abilityHooks.dg_escape.validate(engine, {
            source = player, abilityId = "dg_escape", ability = escape,
            targetX = 4, targetY = 7,
        })
        truthy(valid, reason)

        local used
        used, reason = engine:tryUseAbility(player, "dg_escape", 8, 7)
        truthy(used, reason)
        equal(world:getComponent(player, "Position").x, 8)
        equal(world:getComponent(player, "Position").y, 7)
        local escapeModifiers = world:getComponent(player, "Stats").modifiers.dg_escape_buff
        equal(escapeModifiers.blockChance, 2)
        equal(escapeModifiers.blockPower, 8)

        local context = {
            source = player,
            abilityId = "dg_ambush",
            ability = engine.abilities.dg_ambush,
            targets = {boss},
        }
        engine.abilityHooks.dg_ambush.prepare(engine, context)
        equal(context.weaponDamageScale, 1.02)
        equal(context.critBonus, 0.02,
            "one multi-cell bleeding actor contributes one Bloodlust stack")
    end)

    register("Dagger Step keeps two independent charges and Footwork lasts after the dash", function()
        local world, events, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "dagger",
            abilities = {dg_step = true, dg_footwork = true},
        })
        engine:applyPassiveAbilities(player)
        local used, reason = engine:tryUseAbility(player, "dg_step", 5, 2)
        truthy(used, reason)
        equal(world:getComponent(player, "Position").x, 5)
        equal(world:getComponent(player, "Ability").charges.dg_step, 1)
        equal(world:getComponent(player, "Ability").cooldowns.dg_step, 10)
        truthy(world:getComponent(player, "Buffs").activeBuffs.dg_footwork_buff,
            "Footwork grants dodge after Step")

        used, reason = engine:tryUseAbility(player, "dg_step", 5, 5)
        truthy(used, reason)
        equal(world:getComponent(player, "Ability").charges.dg_step, 0)
        for _ = 1, 10 do events:emit("TurnEnd", {}) end
        equal(world:getComponent(player, "Ability").charges.dg_step, 1,
            "the first spent charge recovers after ten turns")
        for _ = 1, 10 do events:emit("TurnEnd", {}) end
        equal(world:getComponent(player, "Ability").charges.dg_step, nil,
            "nil represents a full two-charge pool")
        equal(world:getComponent(player, "Ability").cooldowns.dg_step, nil)
    end)

    register("Greatsword Lunge locks actions, mitigates the channel, and adds damage taken on resolution", function()
        local world, events, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "greatsword", strength = 0, agility = 0, sensing = 0,
            abilities = {gs_lunge = true},
        })
        local enemy = actor({x = 4, y = 2, strength = 0, hp = 200})
        local used, reason = engine:tryUseAbility(player, "gs_lunge", 4, 2)
        truthy(used, reason)
        equal(world:getComponent(player, "Position").x, 3, "the cast advances one tile")
        local charge = world:getComponent(player, "Buffs").activeBuffs.gs_lunge_charge
        truthy(charge)
        truthy(world:getComponent(player, "Stats").computed.damageReduction >= 0.33)
        local allowed, controlReason, control = engine:checkActionControl(player, "move", {})
        equal(allowed, false)
        equal(controlReason, "charging")
        truthy(control.consumesTurn)

        withRandom({0, 0.99}, function()
            engine:applyEffect("damage_physical", enemy, player, {baseValue = 20})
        end)
        truthy(charge.storedDamage > 0, "damage received during the channel is recorded")
        local before = world:getComponent(enemy, "Stats").current.hp
        withRandom({0, 0.99}, function() events:emit("TurnEnd", {}) end)
        truthy(world:getComponent(enemy, "Stats").current.hp < before,
            "the deferred attack resolves at the next player-turn boundary")
        equal(world:getComponent(player, "Buffs").activeBuffs.gs_lunge_charge, nil)
    end)

    register("Greatsword Heavy Lunge advances on both rounds and resolves only after the second", function()
        local world, events, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "greatsword", strength = 0, agility = 0, sensing = 0,
            abilities = {gs_heavy_lunge = true},
        })
        local enemy = actor({x = 5, y = 2, strength = 0, hp = 200})
        local used, reason = engine:tryUseAbility(player, "gs_heavy_lunge", 5, 2)
        truthy(used, reason)
        equal(world:getComponent(player, "Position").x, 3)
        local charge = world:getComponent(player, "Buffs").activeBuffs.gs_heavy_lunge_charge
        truthy(charge)
        withRandom({0, 0.99, 0.99}, function() events:emit("TurnEnd", {}) end)
        equal(world:getComponent(player, "Position").x, 4, "the second charge step happens after round one")
        equal(world:getComponent(enemy, "Stats").current.hp, 200, "no hit occurs after the first round")
        local before = world:getComponent(enemy, "Stats").current.hp
        withRandom({0, 0.99, 0.99, 0.99}, function() events:emit("TurnEnd", {}) end)
        truthy(world:getComponent(enemy, "Stats").current.hp < before,
            "the heavy attack resolves after its second charge round")
        equal(world:getComponent(player, "Buffs").activeBuffs.gs_heavy_lunge_charge, nil)
    end)

    register("Wolf Slash targets an enemy, steps toward it, attacks, and retreats two tiles", function()
        local world, _, engine, actor = fixture()
        local player = actor({
            player = true, x = 2, y = 2, weapon = "greatsword", strength = 0,
            abilities = {gs_wolf_slash = true},
        })
        local enemy = actor({x = 4, y = 2, strength = 0, hp = 200})
        local before = world:getComponent(enemy, "Stats").current.hp
        local used, reason = withRandom({0, 0.99, 0.99, 0.99}, function()
            return engine:tryUseAbility(player, "gs_wolf_slash", 4, 2)
        end)
        truthy(used, reason)
        equal(world:getComponent(player, "Position").x, 1,
            "the attacker steps toward the target then retreats two tiles")
        truthy(world:getComponent(enemy, "Stats").current.hp < before)
        equal(world:getComponent(player, "Ability").cooldowns.gs_wolf_slash, 7,
            "the attack reduces its own and other Greatsword cooldowns by one")
    end)

    register("Greatsword stance third swing only reaches its five adjacent tiles", function()
        local world, _, engine, actor = fixture()
        local player = actor({
            player = true, x = 4, y = 4, weapon = "greatsword", strength = 0,
            abilities = {basic_attack = true, gs_stance = true},
        })
        local primary = actor({x = 5, y = 4, strength = 0, hp = 1000})
        local adjacent = actor({x = 4, y = 5, strength = 0, hp = 1000})
        local distant = actor({x = 6, y = 5, strength = 0, hp = 1000})
        truthy(engine:tryUseAbility(player, "gs_stance", 4, 4))
        local beforeAdjacent = world:getComponent(adjacent, "Stats").current.hp
        local beforeDistant = world:getComponent(distant, "Stats").current.hp
        for _ = 1, 3 do
            local used, reason = withRandom({0, 0.99, 0.99, 0.99, 0, 0.99, 0.99}, function()
                return engine:tryUseAbility(player, "basic_attack", 5, 4)
            end)
            truthy(used, reason)
        end
        truthy(world:getComponent(adjacent, "Stats").current.hp < beforeAdjacent,
            "the third swing cleaves a neighboring tile")
        equal(world:getComponent(distant, "Stats").current.hp, beforeDistant,
            "the sweep never reaches an enemy two tiles from the wielder")
        truthy(world:getComponent(primary, "Stats").current.hp < 1000)
    end)

    register("Wolf Leap trap reaction is triggered by movement and lands in a safe tile", function()
        local world, events, engine, actor = fixture()
        local turn = addSystem(world, TurnSystem)
        local input = addSystem(world, InputSystem)
        input:setTurnSystem(turn)
        input:setRuleEngine(engine)
        local player = actor({
            player = true, x = 2, y = 2, weapon = "greatsword",
            abilities = {gs_wolf_leap = true},
        })
        local trap = world:spawn({Position = {x = 3, y = 2}, Trap = {damage = 8}})
        local turns, resolved = 0
        events:on("PlayerTurnEnd", function() turns = turns + 1 end)
        events:on("TrapResolved", function(data) resolved = data end)
        withRandom({0}, function()
            events:emit("MoveAttempt", {entity = player, dx = 1, dy = 0, isPlayer = true})
        end)
        local pos = world:getComponent(player, "Position")
        truthy(pos.x ~= 3 or pos.y ~= 2, "the learned passive automatically releases Wolf Leap")
        equal(math.max(math.abs(pos.x - 3), math.abs(pos.y - 2)), 2,
            "the leap chooses the farthest safe landing")
        equal(world:getComponent(player, "Stats").current.hp, 100)
        equal(resolved.escaped, true)
        equal(resolved.escapeAbilityId, "gs_wolf_leap")
        equal(turns, 1, "trap reaction does not cost a second turn")
        truthy(world:hasComponent(trap, "ShouldDespawn"))
    end)

    register("Failed Wolf Leap takes one snare hit; the spent trap cannot trigger again", function()
        local world, events, _, actor = fixture()
        local player = actor({player = true, weapon = "greatsword", abilities = {gs_wolf_leap = true}})
        world:spawn({Position = {x = 3, y = 2}, Trap = {damage = 8}})
        local function move(dx)
            events:emit("MoveAttempt", {entity = player, dx = dx, dy = 0, isPlayer = true})
        end
        withRandom({0.99}, function() move(1) end)
        equal(world:getComponent(player, "Position").x, 3)
        equal(world:getComponent(player, "Stats").current.hp, 92)
        move(-1)
        move(1)
        equal(world:getComponent(player, "Stats").current.hp, 92)
    end)

    register("Heavy Lunge spends exactly two live player turns and mitigates bleeding", function()
        local world, events, engine, actor = fixture()
        local turn = addSystem(world, TurnSystem)
        local ai = addSystem(world, AISystem)
        local input = addSystem(world, InputSystem)
        ai:setRuleEngine(engine)
        input:setTurnSystem(turn)
        input:setRuleEngine(engine)
        input.recovery = {tryRest = function() error("charging cannot receive rest recovery") end}
        local player = actor({player = true, weapon = "greatsword", abilities = {gs_heavy_lunge = true}})
        local enemy = actor({x = 5, y = 2, strength = 0, hp = 200, abilities = {punch = true}})
        events:emit("BuffApplyRequest", {source = enemy, target = player, buffId = "bleeding", duration = 2})
        local ended, used, resolved, dealt = 0
        events:on("PlayerTurnEnd", function() ended = ended + 1 end)
        events:on("AbilityUsed", function(data) if data.entity == player then used = data end end)
        events:on("ChargeResolved", function(data) resolved = data end)
        events:on("DamageDealt", function(data) if data.abilityId == "gs_heavy_lunge" then dealt = data end end)
        events:emit("AbilityUse", {entity = player, abilityId = "gs_heavy_lunge", targetX = 5, targetY = 2})
        truthy(used)
        equal(ended, 1)
        equal(turn:isInputAllowed(), false)
        equal(world:getComponent(player, "Position").x, 3)
        ai:update(world, 0)
        equal(world:getComponent(player, "Position").x, 4)
        equal(world:getComponent(player, "Stats").current.hp, 98, "charge halves the 5 damage bleed tick")
        equal(resolved, nil)
        equal(world:getComponent(enemy, "Stats").current.hp, 200)
        input:handleWait()
        equal(ended, 2)
        equal(resolved, nil, "second-round enemies act before the heavy hit")
        withRandom({0, 0, 0.99, 0.99, 0, 0.99, 0.99}, function() ai:update(world, 0) end)
        truthy(resolved and resolved.hit)
        equal(resolved.castId, used.castId)
        equal(dealt.castId, used.castId)
        equal(turn:isInputAllowed(), true)
        equal(ended, 2, "the delayed attack does not emit a third turn")
    end)

    register("Greatsword rushes require their full path; a newly blocked second step interrupts", function()
        local world, events, engine, actor = fixture()
        local player = actor({player = true, weapon = "greatsword",
            abilities = {gs_lunge = true, gs_heavy_lunge = true, gs_wolf_slash = true}})
        local nearby = actor({x = 3, y = 2})
        for _, id in ipairs({"gs_lunge", "gs_heavy_lunge", "gs_wolf_slash"}) do
            equal(engine:tryUseAbility(player, id, 3, 2), false, id .. " needs space to advance")
        end
        local distant = actor({x = 5, y = 2})
        world:setComponent(nearby, "Position", {x = 4, y = 2})
        equal(engine:tryUseAbility(player, "gs_heavy_lunge", 5, 2), false)
        world:setComponent(nearby, "Position", {x = 4, y = 4})
        truthy(engine:tryUseAbility(player, "gs_heavy_lunge", 5, 2))
        world:setComponent(nearby, "Position", {x = 4, y = 2})
        local resolved
        events:on("ChargeResolved", function(data) resolved = data end)
        events:emit("TurnEnd", {})
        truthy(resolved and resolved.hit == false)
        equal(world:getComponent(distant, "Stats").current.hp, 100)
        equal(world:getComponent(player, "Position").x, 3)
    end)

    register("Taking equipment off updates stance armor and cancels incompatible charge", function()
        local world, events, engine, actor = fixture()
        local inventory = addSystem(world, InventorySystem)
        inventory:setRuleEngine(engine)
        local player = actor({player = true, weapon = "greatsword",
            abilities = {gs_stance = true, gs_lunge = true, dg_stance = true}})
        local pack = {gridRows = 8, gridCols = 10, slots = {}, items = {}, nextKey = 1}
        world:addComponent(player, "Inventory", pack)
        world:addComponent(player, "Equipment", {slots = {}})
        local sword = inventory:placeItem(pack, "weapon_greatsword", 1, 1, 2, 1)
        local dagger = inventory:placeItem(pack, "weapon_dagger", 2, 1, 1, 1)
        local helm = inventory:placeItem(pack, "equipment_iron_helmet", 3, 1, 2, 2)
        local function equip(key) events:emit("InventoryEquipItem", {entity = player, itemKey = key}) end
        local function unequip(slot) events:emit("InventoryUnequipItem", {entity = player, slot = slot}) end
        local buffs = world:getComponent(player, "Buffs").activeBuffs
        local mods = world:getComponent(player, "Stats").modifiers
        equip(sword)
        equip(helm)
        truthy(engine:tryUseAbility(player, "gs_stance", 2, 2))
        buffs.gs_stance_buff.greatswordAttackCount = 2
        unequip("helmet")
        equal(buffs.gs_stance_heavy_buff, nil)
        truthy(buffs.gs_stance_light_buff)
        equal(buffs.gs_stance_buff.greatswordAttackCount, 2)
        actor({x = 4, y = 2})
        truthy(engine:tryUseAbility(player, "gs_lunge", 4, 2))
        equip(dagger)
        equal(buffs.gs_stance_buff, nil)
        equal(buffs.gs_lunge_charge, nil)
        equip(helm)
        truthy(engine:tryUseAbility(player, "dg_stance", 3, 2))
        equal(mods.dg_stance_buff.blockPower, 5)
        unequip("helmet")
        equal(mods.dg_stance_buff.dodge, 15)
        unequip("main_hand")
        equal(buffs.dg_stance_buff, nil)
    end)

    register("A dagger bleed kill cannot stack Greatsword Edge after swapping", function()
        local world, events, engine, actor = fixture()
        local player = actor({player = true, weapon = "dagger", strength = 0, agility = 0, sensing = 0,
            abilities = {dg_ambush = true, gs_edge = true, gs_unstoppable = true}})
        local enemy = actor({x = 3, y = 2, hp = 5})
        local death
        events:on("EntityDied", function(data) death = data end)
        withRandom({0, 0.99, 0.99, 0}, function()
            truthy(engine:tryUseAbility(player, "dg_ambush", 3, 2))
        end)
        local stats = world:getComponent(player, "Stats")
        local energy = stats.current.energy
        world:setComponent(player, "Weapon", {weaponId = "greatsword"})
        engine:applyPassiveAbilities(player)
        events:emit("TurnEnd", {})
        truthy(death and death.entity == enemy)
        equal(death.attackWeaponId, "dagger")
        equal(world:getComponent(player, "Buffs").activeBuffs.gs_edge_kill_buff, nil)
        equal(stats.current.energy, energy)
    end)

    register("Dagger Hunt chains cripples with the starter dagger and eight sensing", function()
        local world, events, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "dagger", strength = 0, agility = 0, sensing = 8,
            abilities = {dg_hunt = true},
        })
        local enemy = actor({x = 3, y = 2, strength = 0, hp = 200})
        local hits = {}
        events:on("DamageDealt", function(data) if data.source == player then hits[#hits + 1] = data end end)
        local rolls = {}
        for _ = 1, 6 do
            rolls[#rolls + 1] = 0
            rolls[#rolls + 1] = 0.99
            rolls[#rolls + 1] = 0.99
        end
        local used, reason = withRandom(rolls, function()
            return engine:tryUseAbility(player, "dg_hunt", 3, 2)
        end)
        truthy(used, reason)
        equal(#hits, 6, "Hunt repeats until no uncrippled limb remains")
        equal(hits[2].isSecondary, true)
        local limbs = world:getComponent(enemy, "LimbDamage")
        truthy(limbs.parts.leftArm.crippled, "hunt chooses an uncrippled low-defense limb")
        truthy(math.abs(limbs.parts.leftArm.damage - 12.8) < 0.000001,
            "Hunt applies 4 base limb damage, its 20% bonus, and 8 sensing")
    end)

    register("A lethal Dagger Hunt follow-up stops the chain and reduces dagger cooldowns by five", function()
        local world, events, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "dagger", strength = 0, agility = 0, sensing = 8,
            abilities = {dg_hunt = true, dg_ambush = true},
        })
        local enemy = actor({x = 3, y = 2, strength = 0, hp = 10})
        local ability = world:getComponent(player, "Ability")
        ability.cooldowns.dg_ambush = 7
        local strikes = 0
        events:on("DamageRequest", function(data)
            if data.abilityId == "dg_hunt" then strikes = strikes + 1 end
        end)
        local used, reason = withRandom({0, 0.99, 0.99, 0, 0.99, 0.99}, function()
            return engine:tryUseAbility(player, "dg_hunt", 3, 2)
        end)
        truthy(used, reason)
        equal(world:getComponent(enemy, "Stats").current.hp, 0)
        equal(strikes, 2, "a dead target does not receive another damage request")
        equal(ability.cooldowns.dg_hunt, nil)
        equal(ability.cooldowns.dg_ambush, 2)
    end)

    register("Greatsword skill and kill Edge stacks affect separate rules", function()
        local world, _, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "greatsword", energy = 40,
            abilities = {basic_attack = true, gs_edge = true, gs_unstoppable = true},
        })
        local enemy = actor({x = 3, y = 2, strength = 0, hp = 1})
        engine:applyPassiveAbilities(player)
        equal(engine:getEnergyCost(player, "gs_heavy_cleave"), 12)
        local used, reason = withRandom({0, 0.99}, function()
            return engine:tryUseAbility(player, "basic_attack", 3, 2)
        end)
        truthy(used, reason)
        local buffs = world:getComponent(player, "Buffs").activeBuffs
        equal(buffs.gs_edge_buff.stacks, 1, "skill use stacks only the energy reduction")
        equal(buffs.gs_edge_kill_buff.stacks, 1, "a kill separately stacks the defensive bonus")
        equal(engine:getEnergyCost(player, "gs_heavy_cleave"), 11)
        equal(world:getComponent(player, "Stats").current.energy, 45,
            "所向披靡 restores five energy per greatsword kill")
    end)

    register("Greatsword Oath grants resistances and a one-time low-health heroic guard", function()
        local world, _, engine, actor = fixture()
        local player = actor({
            player = true, weapon = "greatsword", strength = 0, hp = 30, maxHp = 100,
            abilities = {gs_oath = true},
        })
        local enemy = actor({x = 3, y = 2, strength = 0})
        engine:applyPassiveAbilities(player)
        local stats = world:getComponent(player, "Stats")
        equal(stats.computed.tenacity, 5)
        equal(stats.computed.magicResistance, 0.05)
        equal(stats.computed.naturalResistance, 0.05)
        equal(stats.computed.darkResistance, 0.05)
        equal(stats.computed.heroicChance, 0.10)

        stats.current.hp = stats.max.hp
        local fire = engine:applyEffect("damage_fire", enemy, player, {baseValue = 20})
        equal(fire.actualDamage, 19, "five percentage points of magic resistance reduce elemental damage")
        stats.current.hp = 30
        withRandom({0, 0.99, 0.99, 0}, function()
            engine:applyEffect("damage_physical", enemy, player, {baseValue = 20})
        end)
        truthy(world:getComponent(player, "Buffs").activeBuffs.heroic,
            "a successful heroic roll below 25% health grants two turns of damage reduction")
        equal(stats.computed.damageReduction, 0.25)
        equal(stats._heroicTriggered, true, "the heroic trigger is one-time per run")
    end)

    register("Greatsword stance counter chance produces a short-range reactive strike", function()
        local world, events, engine, actor = fixture()
        local defender = actor({
            player = true, weapon = "greatsword", strength = 0,
            abilities = {gs_stance = true},
        })
        world:addComponent(defender, "Equipment", {slots = {helmet = 1}})
        world:addComponent(defender, "Inventory", {
            items = {[1] = {itemId = "equipment_iron_helmet"}},
        })
        local attacker = actor({x = 3, y = 2, strength = 0, hp = 100})
        truthy(engine:tryUseAbility(defender, "gs_stance", 2, 2))
        local counters = 0
        events:on("CounterAttackTriggered", function(data)
            if data.source == defender and data.target == attacker then counters = counters + 1 end
        end)
        withRandom({0, 0, 0, 0, 0.99, 0.99}, function()
            engine:applyEffect("damage_physical", attacker, defender, {baseValue = 10})
        end)
        equal(counters, 1)
        truthy(world:getComponent(attacker, "Stats").current.hp < 100)
    end)
end
