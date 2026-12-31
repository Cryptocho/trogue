local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function copyMethods(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

local function loadGame(env)
    local baseRequire = require
    env.require = function(name)
        if name == "src.systems.map_renderer" or name == "src.systems.render" then
            local module = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
            module.init = nil
            return module
        end
        return baseRequire(name)
    end
    return assert(loadfile("src/main.lua", "t", env))()
end

local Terrain = require("src.core.terrain")
local StoryInteraction = require("src.runtime.story_interaction")

local function makeTerrain(width, height)
    local rows = {}
    for y = 1, height do rows[y] = string.rep(".", width) end
    return Terrain.create(rows, "forest")
end

local function setTerrainSolid(terrain, x, y)
    local row = terrain.mapData[y]
    terrain.mapData[y] = row:sub(1, x - 1) .. "#" .. row:sub(x + 1)
end

local function createFixture(options)
    options = options or {}
    local ECS = require("src.core.ecs")
    local EventBus = require("src.core.events")
    local world = ECS.createWorld()
    world.eventBus = EventBus.createEventBus()
    local terrain = makeTerrain(options.width or 8, options.height or 8)
    Terrain.set(world, terrain)

    local playerId = world:spawn({
        Player = {},
        Position = {x = options.playerX or 2, y = options.playerY or 2},
        Stats = {current = {hp = 20}},
    })
    local enemyId
    if options.enemyX then
        enemyId = world:spawn({
            Actor = {},
            Position = {x = options.enemyX, y = options.enemyY},
        })
    end

    local systems = {}
    local function addSystem(template)
        local system = copyMethods(template)
        world:addSystem(system)
        systems[system.name] = system
        return system
    end
    local turnSystem = addSystem(require("src.systems.turn"))
    if options.withMovement ~= false then addSystem(require("src.systems.movement")) end
    local inputSystem = addSystem(require("src.systems.input"))
    inputSystem:setTurnSystem(turnSystem)
    if options.withFog ~= false then
        local fog = addSystem(require("src.systems.fog_of_war"))
        fog:loadMap(terrain.width, terrain.height)
        if options.viewRange then fog.viewRange = options.viewRange end
        fog:update(world, 0)
    end

    return {
        world = world,
        terrain = terrain,
        playerId = playerId,
        enemyId = enemyId,
        turnSystem = turnSystem,
        inputSystem = inputSystem,
        fog = systems.FogOfWar,
    }
end

local function endEnemyTurn(fixture)
    assertTrue(fixture.turnSystem:endEnemyTurn(), "enemy phase should finish")
end

local function path(fixture, x, y)
    local player = fixture.world:getComponent(fixture.playerId, "Position")
    return fixture.inputSystem:findPath(player.x, player.y, x, y, fixture.playerId)
end

return function(register)
    register("auto-walk interruption follows current FogOfWar visibility", function()
        local f = createFixture({
            width = 10, height = 8, enemyX = 4, enemyY = 2, viewRange = 1,
        })
        local input = f.inputSystem
        assertTrue(not f.fog:isVisible(4, 2), "enemy starts outside the actual fog view")
        assertTrue(not input:hasEnemyInSight(),
            "nearby but unseen actors must not count as visible threats")

        local route = path(f, 6, 2)
        assertTrue(route and #route > 1, "click destination should be reachable")
        input:startAutoMove(route, f.playerId)
        local player = f.world:getComponent(f.playerId, "Position")
        assertEqual(player.x, 3)
        assertEqual(player.y, 3,
            "the player route prefers one direction change even when that uses extra diagonals")
        assertTrue(input.autoMoveActive)

        endEnemyTurn(f)
        input:update(f.world, 0)
        assertTrue(f.fog:isVisible(4, 2), "the updated player view now includes the enemy")
        assertEqual(input.autoMoveActive, false,
            "auto-walk stops before taking another step toward the visible enemy")
        assertEqual(input.autoMoveStopReason, "enemy")
        assertEqual(player.x, 3)
        assertEqual(player.y, 3)
    end)

    register("no-fog enemy visibility matches the all-visible click policy", function()
        local f = createFixture({
            width = 20, height = 20, enemyX = 15, enemyY = 15, withFog = false,
        })
        assertTrue(f.inputSystem:hasEnemyInSight(),
            "without a FogOfWar system, distant actors remain visible like click targets")
    end)

    register("auto-walk replans around a newly blocked tile without spending a failed step", function()
        local f = createFixture({withFog = false})
        local input = f.inputSystem
        local moveAttempts = 0
        f.world.eventBus:on("MoveAttempt", function() moveAttempts = moveAttempts + 1 end)
        input:startAutoMove(path(f, 6, 2), f.playerId)
        local player = f.world:getComponent(f.playerId, "Position")
        assertEqual(player.x, 3)
        assertEqual(player.y, 2)

        f.world:spawn({Position = {x = 4, y = 2}, Solid = {}})
        endEnemyTurn(f)
        input:update(f.world, 0)

        assertTrue(input.autoMoveActive, "a viable alternate route should remain active")
        player = f.world:getComponent(f.playerId, "Position")
        assertTrue(not (player.x == 4 and player.y == 2), "the new obstacle remains impassable")
        assertEqual(math.max(math.abs(player.x - 3), math.abs(player.y - 2)), 1,
            "replanned movement takes one alternate step")
        assertEqual(moveAttempts, 2,
            "only the initial successful step and one replanned step emit MoveAttempt")
        assertEqual(f.turnSystem:getPhase(), "enemy",
            "only the successful alternate move consumes the next turn")
    end)

    register("trap and forced displacement cancel the stored auto-walk route", function()
        do
            local f = createFixture({withFog = false})
            f.world:spawn({Position = {x = 3, y = 2}, Trap = {damage = 0}})
            f.inputSystem:startAutoMove(path(f, 6, 2), f.playerId)
            assertEqual(f.inputSystem.autoMoveActive, false,
                "stepping on a tactical trap must stop auto-walk immediately")
            assertTrue(f.inputSystem.autoMoveStopReason ~= "arrived",
                "a trap cannot be mistaken for normal route arrival")
        end

        do
            local f = createFixture({withFog = false})
            local input = f.inputSystem
            input:startAutoMove(path(f, 6, 2), f.playerId)
            f.world:setComponent(f.playerId, "Position", {x = 3, y = 3})
            f.world.eventBus:emit("KnockbackApplied", {
                target = f.playerId, fromX = 3, fromY = 2, toX = 3, toY = 3,
            })
            assertEqual(input.autoMoveActive, false,
                "forced movement invalidates the old route immediately")
            assertEqual(input.autoMoveStopReason, "displaced")
            endEnemyTurn(f)
            input:update(f.world, 0)
            local player = f.world:getComponent(f.playerId, "Position")
            assertEqual(player.x, 3)
            assertEqual(player.y, 3, "a stale path must not move after displacement")
        end
    end)

    register("A-star blocks diagonal corner cutting between wall and Solid, with detour", function()
        for _, withMovement in ipairs({true, false}) do
            local f = createFixture({
                width = 5, height = 5, playerX = 2, playerY = 2,
                withFog = false, withMovement = withMovement,
            })
            setTerrainSolid(f.terrain, 3, 2)
            f.world:spawn({Position = {x = 2, y = 3}, Solid = {}})

            local route = f.inputSystem:findPath(2, 2, 3, 3, f.playerId)
            assertTrue(route and #route > 2,
                "a longer route should be found with or without MovementSystem")
            assertTrue(not (route[2].x == 3 and route[2].y == 3),
                "the mixed wall/Solid corner cannot be crossed diagonally")
        end
    end)

    register("pending story interaction fires only after normal auto-walk arrival", function()
        local env = copyMethods(_G)
        env.love = {}
        local game = loadGame(env)
        local world = require("src.core.ecs").createWorld()
        local playerId = world:spawn({Player = {}, Position = {x = 4, y = 2}})
        game.world = world
        game.playerId = playerId
        game.storyScene = {objects = {{id = "cache", interactive = true, x = 5, y = 2}}}
        game.turnSystem = {isInputAllowed = function() return true end}
        game.inputSystem = {autoMoveActive = false, autoMoveStopReason = "enemy"}
        game.pendingStoryInteraction = "cache"
        local interactions = {}
        local interactionSucceeds = true
        function game:interactStoryObject(id)
            interactions[#interactions + 1] = id
            if interactionSucceeds then
                self.pendingStoryInteraction = nil
                return true
            end
            return false
        end

        StoryInteraction.updatePending(game)
        assertEqual(#interactions, 0,
            "an interrupted route must not trigger a nearby pending interaction")
        assertEqual(game.pendingStoryInteraction, nil, "aborted interaction request is cleared")

        game.inputSystem.autoMoveStopReason = "arrived"
        game.pendingStoryInteraction = "cache"
        StoryInteraction.updatePending(game)
        assertEqual(#interactions, 1, "successful arrival still opens the intended object")
        assertEqual(interactions[1], "cache")

        interactionSucceeds = false
        game.pendingStoryInteraction = "cache"
        StoryInteraction.updatePending(game)
        assertEqual(game.pendingStoryInteraction, nil,
            "a rejected arrival must not leave a request that retries indefinitely")
    end)

    register("pending interaction survives a sightless detour and checks visibility on arrival", function()
        local env = copyMethods(_G)
        env.love = {}
        local game = loadGame(env)
        local world = require("src.core.ecs").createWorld()
        local playerId = world:spawn({Player = {}, Position = {x = 2, y = 3}})
        game.world = world
        game.playerId = playerId
        game.currentMapType = "overworld"
        game.storyScene = {objects = {{id = "cache", interactive = true, x = 9, y = 3}}}
        game.turnSystem = {isInputAllowed = function() return true end}
        game.inputSystem = {autoMoveActive = true}
        game.pendingStoryInteraction = "cache"
        game.getSystem = function(_, name)
            if name == "FogOfWar" then
                return {
                    isVisible = function(_, x, y)
                        local position = world:getComponent(playerId, "Position")
                        return math.max(math.abs(position.x - x), math.abs(position.y - y)) <= 7
                    end,
                }
            end
        end
        local interacted = 0
        function game:interactStoryObject(id)
            assertEqual(id, "cache")
            interacted = interacted + 1
            self.pendingStoryInteraction = nil
            return true
        end

        world:setComponent(playerId, "Position", {x = 1, y = 3})
        StoryInteraction.updatePending(game)
        assertEqual(game.pendingStoryInteraction, "cache",
            "a legal detour can briefly move outside the seven-tile sight radius")
        assertEqual(interacted, 0, "the target waits until normal auto-walk arrival")

        world:setComponent(playerId, "Position", {x = 8, y = 3})
        game.inputSystem.autoMoveActive = false
        game.inputSystem.autoMoveStopReason = "arrived"
        StoryInteraction.updatePending(game)
        assertEqual(interacted, 1, "visibility is checked again when the route arrives")
        assertEqual(game.pendingStoryInteraction, nil)
    end)
end
