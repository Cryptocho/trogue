local AISystem = require("src.systems.ai")
local ECS = require("src.core.ecs")
local Events = require("src.core.events")
local MovementSystem = require("src.systems.movement")
local RuleEngine = require("src.core.rule_engine")
local Terrain = require("src.core.terrain")
local TurnSystem = require("src.systems.turn")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function copySystem(template)
    local instance = {}
    for key, value in pairs(template) do instance[key] = value end
    return instance
end

local function fixture(options)
    options = options or {}
    local world = ECS.createWorld()
    local events = Events.createEventBus()
    world.eventBus = events

    local width, height = options.width or 12, options.height or 10
    local rows = {}
    for y = 1, height do rows[y] = string.rep(".", width) end
    local terrain = Terrain.create(rows, "forest")
    Terrain.set(world, terrain)

    local turn = copySystem(TurnSystem)
    world:addSystem(turn)
    world:addSystem(copySystem(MovementSystem))

    local enemy = world:spawn({
        Actor = {},
        Position = {x = options.enemyX or 2, y = options.enemyY or 3},
        AIState = {
            state = options.state or "chasing",
            alertedTurn = options.alertedTurn or 0,
            targetX = options.targetX,
            targetY = options.targetY,
        },
        Stats = {computed = {fieldOfView = options.vision or 5}},
        Ability = {abilities = options.abilities or {}},
    })
    local player = world:spawn({
        Player = {},
        Position = {x = options.playerX or 10, y = options.playerY or 3},
    })

    local ai = copySystem(AISystem)
    ai:init(world)
    return {
        world = world,
        events = events,
        turn = turn,
        terrain = terrain,
        enemy = enemy,
        player = player,
        ai = ai,
    }
end

local function listen(events, eventName)
    local seen = {}
    events:on(eventName, function(data) seen[#seen + 1] = data end)
    return seen
end

local function enemyTurn(fixture)
    assertTrue(fixture.turn:consumePlayerAction({
        entity = fixture.player,
        action = "test",
    }))
    fixture.ai:update(fixture.world, 0)
end

local function setSolid(terrain, x, y)
    local row = terrain.mapData[y]
    terrain.mapData[y] = row:sub(1, x - 1) .. "#" .. row:sub(x + 1)
end

local function damageStats(vision)
    return {
        base = {strength = 0, agility = 0, sensing = 0, spirit = 0, magic = 0, tenacity = 0},
        current = {hp = 100, energy = 10},
        max = {hp = 100, energy = 10},
        computed = {fieldOfView = vision},
        modifiers = {},
    }
end

return function(register)
    register("lost-sight AI follows only its last sighting and resumes on reacquisition", function()
        local f = fixture({
            enemyX = 2, enemyY = 3,
            playerX = 10, playerY = 3,
            targetX = 2, targetY = 6,
            vision = 5,
            abilities = {test_shot = true},
        })
        local abilityUses = listen(f.events, "AbilityUse")
        local moves = listen(f.events, "MoveAttempt")
        f.ai:setRuleEngine({
            world = f.world,
            getAbilityDef = function()
                return {
                    mode = "activated",
                    aiPriority = 1,
                    aiMinRange = 1,
                    aiMaxRange = 10,
                }
            end,
            canUse = function() return true end,
        })

        enemyTurn(f)
        local state = f.world:getComponent(f.enemy, "AIState")
        assertEqual(state.state, "chasing")
        assertEqual(state.targetX, 2, "out-of-sight player movement must not update the target")
        assertEqual(state.targetY, 6)
        assertEqual(#abilityUses, 0, "AI must not target an unseen player with an ability")
        assertEqual(#moves, 1)
        assertEqual(moves[1].dx, 0)
        assertEqual(moves[1].dy, 1, "movement should head toward the remembered location")

        f.world:setComponent(f.player, "Position", {x = 7, y = 4})
        enemyTurn(f)
        assertEqual(state.targetX, 7, "reacquisition should replace the remembered location")
        assertEqual(state.targetY, 4)
        assertEqual(#abilityUses, 1)
        assertEqual(abilityUses[1].targetX, 7)
        assertEqual(abilityUses[1].targetY, 4,
            "an ability may target the player's position again after reacquisition")
    end)

    register("lost-sight chase ends at its last sighting without wandering that turn", function()
        local f = fixture({
            enemyX = 5, enemyY = 3,
            playerX = 10, playerY = 3,
            targetX = 5, targetY = 3,
            vision = 1,
        })
        local moves = listen(f.events, "MoveAttempt")
        local randomMoves = 0
        f.ai._randomMove = function()
            randomMoves = randomMoves + 1
        end

        enemyTurn(f)
        local state = f.world:getComponent(f.enemy, "AIState")
        assertEqual(state.state, "idle")
        assertEqual(state.targetX, nil)
        assertEqual(state.targetY, nil)
        assertEqual(#moves, 0)
        assertEqual(randomMoves, 0,
            "reaching the remembered tile must not trigger an idle move in the same turn")
    end)

    register("last-sighting pathfinding respects wall and Solid diagonal blockers", function()
        local f = fixture({
            width = 8, height = 8,
            enemyX = 3, enemyY = 3,
            playerX = 8, playerY = 8,
            targetX = 4, targetY = 4,
            vision = 1,
        })
        setSolid(f.terrain, 4, 3)
        f.world:spawn({Position = {x = 3, y = 4}, Solid = {}})
        local moves = listen(f.events, "MoveAttempt")

        enemyTurn(f)
        assertEqual(#moves, 1, "AI should still find a route around the blocked corner")
        assertTrue(moves[1].dx ~= 1 or moves[1].dy ~= 1,
            "path must not cut diagonally between a wall and a Solid entity")
    end)

    register("player damage only updates AI memory when the source is visible", function()
        local world = ECS.createWorld()
        local events = Events.createEventBus()
        world.eventBus = events
        local rows = {}
        for y = 1, 6 do rows[y] = string.rep(".", 12) end
        Terrain.set(world, Terrain.create(rows, "forest"))

        local enemy = world:spawn({
            Actor = {},
            Position = {x = 2, y = 3},
            AIState = {state = "chasing", targetX = 2, targetY = 6},
            Stats = damageStats(3),
            Buffs = {activeBuffs = {}},
        })
        local player = world:spawn({
            Player = {},
            Position = {x = 10, y = 3},
            Stats = damageStats(3),
            Buffs = {activeBuffs = {}},
        })
        local ai = copySystem(AISystem)
        world:addSystem(ai)
        local engine = RuleEngine.createRuleEngine(world, events)
        ai:setRuleEngine(engine)

        local function dealPlayerDamage()
            local result = {}
            events:emit("DamageRequest", {
                source = player,
                target = enemy,
                baseValue = 1,
                isDot = true,
                result = result,
            })
            assertTrue(result.success, "the real RuleEngine should resolve the damage")
        end

        dealPlayerDamage()
        local state = world:getComponent(enemy, "AIState")
        assertEqual(state.state, "chasing")
        assertEqual(state.targetX, 2, "out-of-sight damage must not replace last-seen X")
        assertEqual(state.targetY, 6, "out-of-sight damage must not replace last-seen Y")

        world:setComponent(player, "Position", {x = 4, y = 3})
        dealPlayerDamage()
        assertEqual(state.state, "chasing")
        assertEqual(state.targetX, 4, "visible damage should still update the player position")
        assertEqual(state.targetY, 3)
    end)
end
