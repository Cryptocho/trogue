local AbilityComponent = require("src.components.ability")
local AISystem = require("src.systems.ai")
local AIAbilities = require("src.core.ai_abilities")
local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local RuleEngine = require("src.core.rule_engine")
local Terrain = require("src.core.terrain")
local TurnSystem = require("src.systems.turn")
local WolfAbilities = require("src.content.enemies.wolves.abilities")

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

local function withRandom(values, callback)
    local original = math.random
    local index = 0
    math.random = function(lower, upper)
        index = index + 1
        local value = values[math.min(index, #values)] or 0
        if lower ~= nil then
            if upper ~= nil then
                return lower + math.floor(value * (upper - lower + 1))
            end
            return 1 + math.floor(value * lower)
        end
        return value
    end
    local ok, result = pcall(callback)
    math.random = original
    if not ok then error(result, 2) end
    return result
end

local function stats(hp, energy, fieldOfView)
    return {
        base = {strength = 10, agility = 0, sensing = 0, spirit = 0, magic = 0, tenacity = 0},
        computed = {
            fieldOfView = fieldOfView,
            critChance = 0,
            critMultiplier = 1.5,
            dodge = 0,
            blockChance = 0,
            blockPower = 0,
            defense = 0,
            damageReduction = 0,
        },
        current = {hp = hp, energy = energy},
        max = {hp = hp, energy = energy},
        modifiers = {},
    }
end
local function abilityComponent(abilities)
    local component = AbilityComponent.create()
    component.abilities = {}
    for abilityId, unlocked in pairs(abilities or {}) do
        component.abilities[abilityId] = unlocked
    end
    return component
end

local function testTerrain(world, width, height)
    local rows = {}
    for y = 1, height do rows[y] = string.rep(".", width) end
    local terrain = Terrain.create(rows, "forest")
    Terrain.set(world, terrain)
    return terrain
end

local function setSolid(terrain, x, y, solid)
    local row = terrain.mapData[y]
    local char = solid and "#" or "."
    terrain.mapData[y] = row:sub(1, x - 1) .. char .. row:sub(x + 1)
end

local function makeFixture(options)
    options = options or {}
    local world = ECS.createWorld()
    local events = EventBus.createEventBus()
    world.eventBus = events
    local terrain = testTerrain(world, options.width or 12, options.height or 10)
    local turn = {}
    for key, value in pairs(TurnSystem) do turn[key] = value end
    world:addSystem(turn)

    local abilityIds = options.abilityIds or {
        wolf_claw = true,
        wolf_pounce = true,
        wolf_howl = true,
    }
    local wolf = world:spawn({
        Actor = {},
        Position = {x = options.wolfX or 2, y = options.wolfY or 3},
        AIState = {state = options.aiState or "chasing", targetX = 7, targetY = 3},
        Ability = abilityComponent(abilityIds),
        Stats = stats(120, 80, options.wolfVision or 7),
        Weapon = {weaponId = "wolf_fangs"},
        Buffs = {activeBuffs = {}},
    })
    local player = world:spawn({
        Player = {},
        Position = {x = options.playerX or 7, y = options.playerY or 3},
        Stats = stats(200, 50, 5),
        Buffs = {activeBuffs = options.playerBuffs or {}},
        Ability = abilityComponent({}),
    })
    local engine = RuleEngine.createRuleEngine(world, events)
    WolfAbilities.register(engine)
    return {
        world = world,
        events = events,
        turn = turn,
        terrain = terrain,
        engine = engine,
        wolf = wolf,
        player = player,
    }
end

local function cloneAISystem(world, engine)
    local instance = {}
    for key, value in pairs(AISystem) do instance[key] = value end
    instance:init(world)
    instance:setRuleEngine(engine)
    return instance
end

local function startEnemyPhase(fixture)
    assertTrue(fixture.turn:consumePlayerAction({
        entity = fixture.player, action = "test",
    }))
end

local function listen(events, eventName)
    local seen = {}
    events:on(eventName, function(data) seen[#seen + 1] = data end)
    return seen
end

return function(register)
    register("Wolf abilities expose Chinese names, exact ranges, priority, and stat handoff", function()
        local defs = WolfAbilities.abilityDefinitions
        assertEqual(defs.wolf_claw.name, "爪击")
        assertEqual(defs.wolf_claw.cooldown, 0)
        assertEqual(defs.wolf_claw.aiPriority, 1)
        assertEqual(defs.wolf_claw.aiMinRange, 1)
        assertEqual(defs.wolf_claw.aiMaxRange, 1)
        assertEqual(defs.wolf_pounce.name, "狼突")
        assertEqual(defs.wolf_pounce.cooldown, 3)
        assertEqual(defs.wolf_pounce.aiPriority, 2)
        assertEqual(defs.wolf_pounce.aiMinRange, 2)
        assertEqual(defs.wolf_pounce.aiMaxRange, 3)
        assertEqual(defs.wolf_howl.name, "撕心尖嚎")
        assertEqual(defs.wolf_howl.cooldown, 4)
        assertEqual(defs.wolf_howl.aiPriority, 3)
        assertEqual(defs.wolf_howl.aiMinRange, 1)
        assertEqual(defs.wolf_howl.aiMaxRange, 7)
        assertEqual(WolfAbilities.statSpec.maxHp, 150)
        assertEqual(WolfAbilities.statSpec.maxEnergy, 80)
        assertEqual(WolfAbilities.statSpec.weaponId, "wolf_fangs")
        assertEqual(WolfAbilities.statSpec.weaponDamage, 13)
        assertEqual(WolfAbilities.statSpec.defense, 3)
        assertEqual(WolfAbilities.statSpec.fieldOfView, 7)
        assertEqual(WolfAbilities.statSpec.displayName, "狂怒蓝狼（The Mad Blue Wolf）")
        assertTrue(defs.wolf_claw.noWeaponHitProcs)
        assertTrue(defs.wolf_pounce.noWeaponHitProcs)
        assertEqual(defs.wolf_claw.storyAction.action, "claw")
        assertEqual(defs.wolf_claw.storyAction.duration, 0.82)
        assertEqual(defs.wolf_claw.storyAction.impactAt, 0.55)
        assertEqual(defs.wolf_pounce.storyAction.action, "pounce")
        assertEqual(defs.wolf_pounce.storyAction.duration, 0.82)
        assertEqual(defs.wolf_pounce.storyAction.impactAt, 0.70)
        assertEqual(defs.wolf_howl.storyAction.action, "howl")
        assertEqual(defs.wolf_howl.storyAction.duration, 0.90)
        assertEqual(defs.wolf_howl.storyAction.impactAt, nil)
        local wolfActor = require("src.core.content").get().prototypes.mad_blue_wolf.Actor
        assertEqual(wolfActor.storyArt, "wolf")
        assertEqual(wolfActor.displayName, "狂怒蓝狼")
        assertEqual(wolfActor.bossHint, "狼嚎")
        assertEqual(wolfActor.bossEmblem, "boss")
        local runtimeEngine = RuleEngine.createRuleEngine(ECS.createWorld(), EventBus.createEventBus())
        require("src.content.enemies.wolves.plugin").install(runtimeEngine)
        assertEqual(runtimeEngine:getAbilityDef("wolf_claw").storyAction.impactAt, 0.55,
            "runtime engine retains plugin-owned story metadata")
    end)

    register("AI vision uses per-entity field of view and falls back to five", function()
        local statsComponent
        local world = {
            getComponent = function() return statsComponent end,
        }
        testTerrain(world, 12, 10)
        local ai = {world = world}
        assertTrue(AISystem._canSeePlayer(ai, 1, 1, 6, 1, 10),
            "missing entity vision must use the five-tile default")
        assertFalse(AISystem._canSeePlayer(ai, 1, 1, 7, 1, 10),
            "default vision must reject distance six")
        statsComponent = {computed = {fieldOfView = 7}}
        assertTrue(AISystem._canSeePlayer(ai, 1, 1, 8, 1, 10),
            "a boss-specific seven-tile vision must be honored")
        assertFalse(AISystem._canSeePlayer(ai, 1, 1, 9, 1, 10))

        local replacement = Terrain.create({
            "...#........", "............", "............", "............",
            "............", "............", "............", "............",
            "............", "............",
        }, "forest")
        Terrain.set(world, replacement)
        assertFalse(AISystem._canSeePlayer(ai, 1, 1, 6, 1, 10),
            "AI line of sight must read replacement terrain instead of caching the old map")
    end)

    register("Howl works at range five and applies its 70 percent confusion and already-confused stun rolls", function()
        local f = makeFixture({wolfX = 2, wolfY = 3, playerX = 7, playerY = 3})
        local playerBuffs = f.world:getComponent(f.player, "Buffs").activeBuffs
        local cooldowns = f.world:getComponent(f.wolf, "Ability").cooldowns
        local ok = withRandom({0.69}, function()
            return f.engine:tryUseAbility(f.wolf, "wolf_howl", 7, 3)
        end)
        assertTrue(ok, "howl at Chebyshev distance five should succeed")
        assertEqual(playerBuffs.confused.duration, 3)

        -- A failed confusion roll does not block the independent stun roll when
        -- the target was already confused at cast start.
        playerBuffs.confused = {duration = 2, stacks = 1}
        cooldowns.wolf_howl = 0
        local stunned = withRandom({0.70, 0.49}, function()
            return f.engine:tryUseAbility(f.wolf, "wolf_howl", 7, 3)
        end)
        assertTrue(stunned)
        assertEqual(playerBuffs.confused.duration, 2, "failed 70 percent roll must not refresh confusion")
        assertEqual(playerBuffs.stunned.duration, 1, "already-confused target should receive the successful 50 percent stun roll")

        playerBuffs.stunned = nil
        playerBuffs.confused = nil
        cooldowns.wolf_howl = 0
        local failedRoll = withRandom({0.70}, function()
            return f.engine:tryUseAbility(f.wolf, "wolf_howl", 7, 3)
        end)
        assertTrue(failedRoll)
        assertEqual(playerBuffs.confused, nil, "a roll at exactly 70 percent must fail")
    end)

    register("AI ability selector checks engine usability, skips invalid landings, and tries the next candidate", function()
        local calls = {}
        local validated = {}
        local definitions = {
            blocked = {id = "blocked", mode = "activated", aiPriority = 4, aiMinRange = 1, aiMaxRange = 8},
            high = {id = "high", mode = "activated", aiPriority = 3, aiMinRange = 1, aiMaxRange = 8},
            low = {id = "low", mode = "activated", aiPriority = 2, minRange = 2, maxRange = 4},
            far = {id = "far", mode = "activated", aiPriority = 9, aiMinRange = 4, aiMaxRange = 5},
        }
        local world = {
            components = {
                Position = {[1] = {x = 1, y = 1}},
                Ability = {[1] = {abilities = {blocked = true, high = true, low = true, far = true}}},
            },
        }
        function world:getComponent(entityId, name)
            return self.components[name] and self.components[name][entityId]
        end
        local engine = {
            world = world,
            abilityHooks = {
                blocked = {validate = function() error("unusable candidate must not be validated") end},
                high = {validate = function()
                    validated[#validated + 1] = "high"
                    return false, "blocked landing"
                end},
                low = {validate = function()
                    validated[#validated + 1] = "low"
                    return true
                end},
                far = {validate = function() error("out-of-range candidate must not be validated") end},
            },
            getAbilityDef = function(_, id) return definitions[id] end,
            canUse = function(_, _, id)
                calls[#calls + 1] = id
                return id ~= "blocked"
            end,
        }
        assertEqual(AIAbilities.select(engine, 1, 4, 4), "low",
            "highest usable candidate may fail landing; next valid active-range skill must be selected")
        assertEqual(#calls, 3, "far ability must be range-filtered before RuleEngine usability is checked")
        assertEqual(calls[1], "blocked")
        assertEqual(calls[2], "high")
        assertEqual(calls[3], "low")
        assertEqual(validated[1], "high", "unusable candidate must not reach landing validation")
        assertEqual(validated[2], "low")
    end)

    register("Pounce at range three relocates adjacent before RuleEngine damage; claw hits at range one", function()
        local f = makeFixture({wolfX = 2, wolfY = 3, playerX = 5, playerY = 3})
        local buffRequests = listen(f.events, "BuffApplyRequest")
        local damages = listen(f.events, "DamageRequest")
        local relocations = listen(f.events, "EntityRelocated")
        local used = withRandom({0}, function()
            return f.engine:tryUseAbility(f.wolf, "wolf_pounce", 5, 3)
        end)
        assertTrue(used)
        local landing = f.world:getComponent(f.wolf, "Position")
        assertEqual(landing.x, 4)
        assertEqual(landing.y, 3)
        assertEqual(#damages, 1, "pounce must use one shared RuleEngine damage request")
        assertEqual(#buffRequests, 1, "pounce must use only its 38 percent bleed proc, not the weapon's generic proc")
        assertEqual(#relocations, 1)
        assertTrue(relocations[1].skipOpportunityAttack)

        local before = f.world:getComponent(f.player, "Stats").current.hp
        local clawUsed = withRandom({0}, function()
            return f.engine:tryUseAbility(f.wolf, "wolf_claw", 5, 3)
        end)
        assertTrue(clawUsed, "claw should work at adjacent range one")
        assertEqual(#damages, 2)
        assertTrue(f.world:getComponent(f.player, "Stats").current.hp < before)
        assertEqual(f.world:getComponent(f.player, "Buffs").activeBuffs.bleeding.duration, 3)
        assertEqual(#buffRequests, 2, "claw must use only its 25 percent bleed proc")
    end)

    register("pounce preflight and relocation share the only available loose-loot landing", function()
        local f = makeFixture({playerX = 5, abilityIds = {wolf_pounce = true}})
        local controls = listen(f.events, "ActionControlResolved")
        local damages = listen(f.events, "DamageRequest")
        f.world:spawn({Position = {x = 4, y = 2}, Actor = {}, InventoryItem = {}})
        f.world:spawn({Position = {x = 4, y = 4}, Solid = {}, InventoryItem = {}})
        local drop = f.world:spawn({
            Position = {x = 4, y = 3}, InventoryItem = {itemId = "consumable_bandage"}, Solid = {},
        })
        assertEqual(AIAbilities.select(f.engine, f.wolf, 5, 3), nil)
        assertFalse(f.engine:tryUseAbility(f.wolf, "wolf_pounce", 5, 3))
        assertEqual(#controls, 0)
        assertEqual(#damages, 0)
        f.world:removeComponent(drop, "Solid")
        assertEqual(AIAbilities.select(f.engine, f.wolf, 5, 3), "wolf_pounce")
        assertTrue(withRandom({0}, function()
            return f.engine:tryUseAbility(f.wolf, "wolf_pounce", 5, 3)
        end))
        assertEqual(#controls, 1)
        assertEqual(#damages, 1)
        local landing = f.world:getComponent(f.wolf, "Position")
        assertEqual(landing.x, 4)
        assertEqual(landing.y, 3)
        f.world:processDespawns()
        assertEqual(f.world:getComponent(drop, "InventoryItem").itemId, "consumable_bandage")
        assertEqual(#f.world:getSpatialHash():getAt(4, 3), 2)
    end)

    register("Blocked LOS and unavailable pounce landing fail before any damage or relocation", function()
        local f = makeFixture({wolfX = 2, wolfY = 3, playerX = 7, playerY = 3})
        local damages = listen(f.events, "DamageRequest")
        local failed = listen(f.events, "AbilityUseFailed")
        local relocations = listen(f.events, "EntityRelocated")

        setSolid(f.terrain, 4, 3, true)
        local howlUsed = f.engine:tryUseAbility(f.wolf, "wolf_howl", 7, 3)
        assertFalse(howlUsed, "solid terrain between wolf and player must block howl LOS")
        assertEqual(f.world:getComponent(f.player, "Buffs").activeBuffs.confused, nil)

        setSolid(f.terrain, 4, 3, false)
        f.world:setComponent(f.player, "Position", {x = 5, y = 3})
        -- The direct approach is clear, but every open landing tile that advances
        -- toward the player is occupied. Validation must reject before prepare.
        for _, pos in ipairs({{4, 2}, {4, 3}, {4, 4}}) do
            f.world:spawn({Actor = {}, Position = {x = pos[1], y = pos[2]}})
        end
        local hpBefore = f.world:getComponent(f.player, "Stats").current.hp
        local wolfBefore = f.world:getComponent(f.wolf, "Position")
        local pounceUsed = f.engine:tryUseAbility(f.wolf, "wolf_pounce", 5, 3)
        assertFalse(pounceUsed, "pounce must reject when no adjacent approach landing is open")
        assertEqual(f.world:getComponent(f.player, "Stats").current.hp, hpBefore)
        local wolfAfter = f.world:getComponent(f.wolf, "Position")
        assertEqual(wolfAfter.x, wolfBefore.x)
        assertEqual(wolfAfter.y, wolfBefore.y)
        assertEqual(#damages, 0, "invalid abilities must not emit damage")
        assertEqual(#relocations, 0, "invalid pounce must not teleport")
        assertEqual(#failed, 2)
    end)

    register("AI selects howl, pounce, and claw across ranges and ends each turn once", function()
        local f = makeFixture({wolfX = 2, wolfY = 3, playerX = 7, playerY = 3})
        local ai = cloneAISystem(f.world, f.engine)
        local abilityUses = listen(f.events, "AbilityUsed")
        local abilityRequests = listen(f.events, "AbilityUse")
        local turnEnds = listen(f.events, "TurnEnd")
        local moveAttempts = listen(f.events, "MoveAttempt")

        startEnemyPhase(f)
        withRandom({0}, function()
            ai:update(f.world, 0)
        end)
        assertEqual(abilityUses[1].abilityId, "wolf_howl", "AI must howl at distance five")
        assertEqual(#turnEnds, 1, "one actor update advances exactly one turn")

        f.world:setComponent(f.wolf, "Position", {x = 2, y = 3})
        f.world:setComponent(f.player, "Position", {x = 5, y = 3})
        local cooldowns = f.world:getComponent(f.wolf, "Ability").cooldowns
        cooldowns.wolf_howl = 2
        cooldowns.wolf_pounce = 0
        cooldowns.wolf_claw = 0
        startEnemyPhase(f)
        withRandom({0}, function()
            ai:update(f.world, 0)
        end)
        assertEqual(abilityUses[2].abilityId, "wolf_pounce", "AI must pounce at distance three when howl is cooling down")
        assertEqual(#turnEnds, 2)

        f.world:setComponent(f.wolf, "Position", {x = 4, y = 3})
        f.world:setComponent(f.player, "Position", {x = 5, y = 3})
        cooldowns.wolf_howl = 2
        cooldowns.wolf_pounce = 2
        cooldowns.wolf_claw = 0
        startEnemyPhase(f)
        withRandom({0}, function()
            ai:update(f.world, 0)
        end)
        assertEqual(abilityUses[3].abilityId, "wolf_claw", "AI must claw at distance one when longer-range abilities are cooling down")
        assertEqual(#turnEnds, 3)
        assertEqual(#abilityRequests, 3, "one RuleEngine ability request per actor turn")
        assertEqual(#moveAttempts, 0, "a valid ability must not also chase-move")

        -- At range three, a blocked landing is skipped and the normal A* chase is
        -- used instead of a failed cast followed by a second action.
        f.world:setComponent(f.wolf, "Position", {x = 2, y = 3})
        f.world:setComponent(f.player, "Position", {x = 5, y = 3})
        cooldowns.wolf_howl = 2
        cooldowns.wolf_pounce = 0
        cooldowns.wolf_claw = 0
        for _, pos in ipairs({{4, 2}, {4, 3}, {4, 4}}) do
            f.world:spawn({Actor = {}, Position = {x = pos[1], y = pos[2]}})
        end
        startEnemyPhase(f)
        withRandom({0}, function()
            ai:update(f.world, 0)
        end)
        assertEqual(#abilityUses, 3, "invalid pounce landing must not issue a cast")
        assertEqual(#abilityRequests, 3)
        assertEqual(#moveAttempts, 1, "invalid ability selection falls back to one chase step")
        assertEqual(#turnEnds, 4, "fallback path must not end an actor turn twice")
    end)

    register("Default AI retains legacy punch and path-chase fallback without a second turn", function()
        local f = makeFixture({
            wolfX = 2, wolfY = 3, playerX = 7, playerY = 3,
            abilityIds = {punch = true},
            wolfVision = 5,
        })
        local ai = cloneAISystem(f.world, f.engine)
        local abilityUses = listen(f.events, "AbilityUsed")
        local moveAttempts = listen(f.events, "MoveAttempt")
        local turnEnds = listen(f.events, "TurnEnd")

        startEnemyPhase(f)
        ai:update(f.world, 0)
        assertEqual(#abilityUses, 0)
        assertEqual(#moveAttempts, 1, "non-adjacent default actor must continue its path chase")
        assertEqual(#turnEnds, 1)

        f.world:setComponent(f.wolf, "Position", {x = 6, y = 3})
        f.world:setComponent(f.player, "Position", {x = 7, y = 3})
        startEnemyPhase(f)
        withRandom({0}, function()
            ai:update(f.world, 0)
        end)
        assertEqual(#abilityUses, 1, "legacy punch remains available at adjacent range")
        assertEqual(abilityUses[1].abilityId, "punch")
        assertEqual(#turnEnds, 2, "adjacent legacy attack still ends only one actor turn")
    end)
end
