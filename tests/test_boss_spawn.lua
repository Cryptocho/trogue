local BossPlacement = require("src.core.boss_placement")
local Coordinates = require("src.core.coordinates")
local ForestPassage = require("src.core.forest_passage")
local MapGenerator = require("src.utils.map_generator")
local StoryForest = require("src.story.forest")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function setTile(mapData, x, y, tile)
    mapData[y] = mapData[y]:sub(1, x - 1) .. tile .. mapData[y]:sub(x + 1)
end

local function makeMap(width, height, tile)
    local rows = {}
    for y = 1, height do rows[y] = string.rep(tile, width) end
    return rows
end

local function mapWalkable(mapData, x, y)
    local row = mapData[y]
    if not row or x < 1 or x > #row then return false end
    local tile = row:sub(x, x)
    return tile == "." or tile == "," or tile == "E"
end

local function findPlayerSpawn(mapData)
    local bestX, bestY, bestDistance = nil, nil, math.huge
    local centerX, centerY = 30, 30
    for y = 1, #mapData do
        for x = 1, #mapData[y] do
            if mapData[y]:sub(x, x) == "." then
                local distance = math.abs(x - centerX) + math.abs(y - centerY)
                if distance < bestDistance then
                    bestX, bestY, bestDistance = x, y, distance
                end
            end
        end
    end
    return {x = bestX, y = bestY}
end

local function assertAStarReachable(mapData, player, result, enemySpawns)
    local blockers = {}
    for _, spawn in ipairs(enemySpawns or {}) do
        blockers[spawn.x .. "," .. spawn.y] = true
    end
    local path = Coordinates.findPath(player.x, player.y, result.x, result.y,
        function(x, y) return mapWalkable(mapData, x, y) end,
        function(x, y) return blockers[x .. "," .. y] and true or nil end)
    assertTrue(path ~= nil, "Coordinates.findPath must reach selected boss tile")
end

local function assertNoOverlap(result, enemySpawns, entrance)
    assertTrue(result.x ~= entrance.x or result.y ~= entrance.y, "boss tile must not be the entrance")
    for _, spawn in ipairs(enemySpawns or {}) do
        assertTrue(spawn.x ~= entrance.x or spawn.y ~= entrance.y, "ordinary monster spawned on the entrance")
        assertTrue(result.x ~= spawn.x or result.y ~= spawn.y, "boss tile overlaps an actor spawn")
    end
end

local function withForestGenerator(generator, run)
    local originalBuildScene = StoryForest.buildScene
    StoryForest.buildScene = function(smokeMode)
        return originalBuildScene(smokeMode, generator)
    end
    local ok, result = pcall(run)
    StoryForest.buildScene = originalBuildScene
    if not ok then error(result, 0) end
    return result
end

return function(register)
    register("boss selector matches reachable forest floor on generated seeds", function()
        local options = {
            treeMinDist = 2.24,
            densityThreshold = 0.5,
            fbmOctaves = 6,
            fbmPersistence = 0.5,
            fbmScale = 4.0,
            poissonMaxAttempts = 5,
            itemTypes = {
                "weapon_shortsword", "weapon_battle_axe", "equipment_leather_armor",
                "equipment_iron_helmet", "consumable_bandage", "consumable_health_potion",
                "consumable_energy_potion",
            },
        }
        for seed = 1, 8 do
            math.randomseed(seed)
            options.poissonSeed = seed * 7919
            local mapData, enemySpawns = MapGenerator.generateMap("forest", 60, 60, options)
            local entrance = assert(ForestPassage.placeEntrance(mapData, enemySpawns))
            local player = findPlayerSpawn(mapData)
            local result, err = BossPlacement.select(mapData, player, {occupiedPositions = enemySpawns})
            assertTrue(result ~= nil, "seed " .. seed .. " has no boss tile: " .. tostring(err))
            assertTrue(mapWalkable(mapData, result.x, result.y), "selected tile must be walkable")
            assertTrue(result.distance >= 22, "generated map should satisfy minimum distance")
            assertTrue(not result.usedDistanceFallback, "generated map should not need distance fallback")
            assertNoOverlap(result, enemySpawns, entrance)
            assertAStarReachable(mapData, player, result, enemySpawns)
            assertTrue(type(result.direction) == "string" and #result.direction >= 1 and #result.direction <= 2,
                "selector must provide an eight-way compass hint")
            if result.hasClearing then
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        assertTrue(mapWalkable(mapData, result.x + dx, result.y + dy),
                            "reported clearing must be open")
                    end
                end
            end
        end
    end)

    register("deferred forest trip reserves an entrance without losing monster spawns", function()
        local mapData = makeMap(60, 60, ".")
        local spawns = {
            {x = 20, y = 20, type = "rat"}, {x = 21, y = 20, type = "goblin"},
            {x = 22, y = 20, type = "orc"},
        }
        local calls = 0
        withForestGenerator({
            generateMap = function()
                calls = calls + 1
                return mapData, spawns
            end,
        }, function()
            -- Start in the village, then use the confirmed world-map trip to
            -- generate the forest, supplying entrance collisions and no graphics.
            local env = {}
            for key, value in pairs(_G) do env[key] = value end
            env.love = {}
            local baseRequire = require
            env.require = function(name)
                if name == "src.systems.map_renderer" or name == "src.systems.render" then
                    local system = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
                    system.init = nil
                    return system
                end
                return baseRequire(name)
            end
            local game = assert(loadfile("src/main.lua", "t", env))()
            game.smokeMode = true
            assert(game:initializeFreshRun())
            assertEqual(calls, 0, "the fresh village must not generate the forest")
            assertEqual(game.currentMapType, "village", "a fresh run begins in Thorsby")
            game:chooseStory(1) -- respond to Omi's opening call
            game:chooseStory(1) -- select the existing greatsword survivor
            game:chooseStory(3) -- confirm and spawn the player
            game:chooseStory(1) -- leave the camp introduction
            game.story.noteRead = true -- unlock the independently reachable eastern route
            game:openStoryMap()
            local forestChoice
            for index, option in ipairs(game.story.panel.choices) do
                if option.id == "forest" then forestChoice = index; break end
            end
            assertTrue(forestChoice ~= nil, "the known eastern forest route is listed")
            game:chooseStory(forestChoice)
            assertEqual(game.story.panel.context, "travel_confirm")
            assertEqual(calls, 0, "selecting the route does not yet generate the forest")
            game:chooseStory(1) -- confirm travel; generation is deferred until now
            assertEqual(calls, 1, "confirming travel generates the forest once")
            assertEqual(game.currentMapType, "forest")
            local entrance = game.churchEntrancePos
            assertEqual(mapData[entrance.y]:sub(entrance.x, entrance.x), "E")
            assertEqual(#game.lastEnemySpawns, 3)
            assertNoOverlap(game.bossSpawn, game.lastEnemySpawns, entrance)
            local actors = game.world:query({"Actor", "Position"})
            assertEqual(#actors, 4)
            local at = {}
            for _, actor in ipairs(actors) do
                local pos = actor.components.Position
                local key = pos.x .. "," .. pos.y
                assertEqual(at[key], nil, "actor spawns overlap")
                at[key] = actor.components.Actor.prototypeId
            end
            assertEqual(at[entrance.x .. "," .. entrance.y], nil)
            assertEqual(at[game.bossSpawn.x .. "," .. game.bossSpawn.y], "mad_blue_wolf")
            for _, spawn in ipairs(game.lastEnemySpawns) do
                assertEqual(at[spawn.x .. "," .. spawn.y], spawn.type, "spawn record differs from ECS")
            end
        end)
    end)

    register("boss selector prefers distant clearings and excludes actors and entrance", function()
        local mapData = makeMap(60, 60, ".")
        local player = {x = 30, y = 30}
        local entrance = {x = 1, y = 1}
        setTile(mapData, entrance.x, entrance.y, "E")
        local occupied = {{x = 60, y = 1}, {x = 60, y = 60}, {x = 1, y = 60}}
        local result = BossPlacement.select(mapData, player, {occupiedPositions = occupied})
        assertTrue(result ~= nil)
        assertTrue(result.distance >= 22)
        assertTrue(result.hasClearing, "prefer an open 3x3 clearing when one qualifies")
        assertNoOverlap(result, occupied, entrance)
        assertAStarReachable(mapData, player, result, occupied)
    end)

    register("boss selector returns the furthest reachable tile when distance threshold is impossible", function()
        local mapData = makeMap(20, 20, ".")
        local player = {x = 10, y = 10}
        local result = BossPlacement.select(mapData, player)
        assertTrue(result ~= nil)
        assertTrue(result.usedDistanceFallback, "small map must use distance fallback")
        assertEqual(result.distance, 20, "fallback must maximize reachable Manhattan distance")
        assertEqual(result.x, 20, "row-major scan gives deterministic tie-break")
        assertEqual(result.y, 20)
        assertEqual(result.direction, "se")
        assertTrue(not result.hasClearing, "a corner tile cannot have an in-bounds 3x3 clearing")
    end)

    register("boss selector prefers a 3x3 clearing over a farther narrow corridor", function()
        local mapData = makeMap(60, 30, "#")
        local player = {x = 10, y = 15}
        for x = 10, 30 do setTile(mapData, x, 15, ".") end
        for y = 8, 22 do
            for x = 30, 44 do setTile(mapData, x, y, ".") end
        end
        for x = 44, 59 do setTile(mapData, x, 15, ".") end

        local result = BossPlacement.select(mapData, player)
        assertTrue(result ~= nil)
        assertTrue(result.distance >= 22)
        assertTrue(result.hasClearing, "choose an available open clearing")
        assertTrue(result.x <= 44, "do not prefer a farther but narrow corridor tile")
    end)

    register("boss selector applies the A* diagonal corner rule and excludes the player tile", function()
        local mapData = makeMap(5, 5, "#")
        local player = {x = 2, y = 2}
        setTile(mapData, 2, 2, ".")
        setTile(mapData, 3, 3, ".")
        setTile(mapData, 3, 2, ".")
        local result = BossPlacement.select(mapData, player)
        assertTrue(result ~= nil, "one open orthogonal side permits the diagonal")
        assertEqual(result.x, 3)
        assertEqual(result.y, 3)
        assertEqual(result.direction, "se")
        assertTrue(result.x ~= player.x or result.y ~= player.y, "boss must not occupy the player spawn")

        setTile(mapData, 3, 2, "#")
        result = BossPlacement.select(mapData, player)
        assertEqual(result, nil, "two blocked orthogonal sides must prevent diagonal reachability")
    end)

    register("boss selector ignores remote islands and avoids all eight-way hint ambiguities", function()
        local mapData = makeMap(50, 30, "#")
        local player = {x = 3, y = 10}
        for y = 8, 12 do
            for x = 1, 5 do setTile(mapData, x, y, ".") end
        end
        for y = 5, 15 do
            for x = 25, 40 do setTile(mapData, x, y, ".") end
        end
        setTile(mapData, 40, 10, "E")
        local result = BossPlacement.select(mapData, player)
        assertTrue(result ~= nil)
        assertTrue(result.usedDistanceFallback)
        assertTrue(result.x <= 5 and result.y >= 8 and result.y <= 12,
            "an unreachable remote island must not be selected")

        local expected = {
            {-1, -1, "nw"}, {0, -1, "n"}, {1, -1, "ne"},
            {-1, 0, "w"}, {1, 0, "e"},
            {-1, 1, "sw"}, {0, 1, "s"}, {1, 1, "se"},
        }
        for _, direction in ipairs(expected) do
            assertEqual(BossPlacement.getCompassDirection({x = 10, y = 10},
                {x = 10 + direction[1], y = 10 + direction[2]}), direction[3])
        end
        assertEqual(BossPlacement.getCompassDirection({x = 1, y = 1}, {x = 1, y = 1}), nil)
    end)
end
