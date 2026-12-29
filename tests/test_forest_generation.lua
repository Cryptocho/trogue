local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local StoryForest = require("src.story.forest")

local function forestRows(tile)
    local rows = {}
    for y = 1, 60 do rows[y] = string.rep(tile, 60) end
    return rows
end

local function freshGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    env.love = {}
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

local function chooseStoryId(game, id)
    local panel = assert(game.story and game.story.panel, "expected a story panel")
    for index, choice in ipairs(panel.choices or {}) do
        if choice.id == id then return game:chooseStory(index) end
    end
    error("missing story choice " .. tostring(id), 2)
end

local function startVillageRun(game)
    assert(game:initializeFreshRun())
    assertEqual(game.currentMapType, "village", "the first story scene remains the village")
    assertEqual(game:getSystem("MapRenderer").forest.artActive, false,
        "forest atlases are not applied to the initial village")
    chooseStoryId(game, "continue")
    chooseStoryId(game, "sword")
    chooseStoryId(game, "confirm_survivor")
    chooseStoryId(game, "camp_leave")
    game.story.noteRead = true -- unlock the map's known four-cell forest route
end

local function confirmForestTrip(game)
    game:openStoryMap()
    chooseStoryId(game, "forest")
    assertEqual(game.story.panel.context, "travel_confirm")
    chooseStoryId(game, "travel_confirm")
end

return function(register)
    register("fresh forest retries an invalid entrance map then accepts the next candidate", function()
        local generator = require("src.utils.map_generator")
        local originalGenerate = generator.generateMap
        local calls, seeds = 0, {}
        generator.generateMap = function(_, _, _, options)
            calls = calls + 1
            seeds[calls] = options.poissonSeed
            if calls == 1 then return forestRows("#"), nil, nil end
            return forestRows("."), nil, nil
        end

        local ok, err = pcall(function()
            local game = freshGame()
            game.smokeMode = true
            local generator = require("src.utils.map_generator")
            local candidate, reason = StoryForest.generateCandidate(game.smokeMode, generator)
            assertEqual(reason, nil)
            assertEqual(calls, 2)
            assertEqual(seeds[1], 1337)
            assertEqual(seeds[2], 1338, "retries use reproducible distinct seeds")
            assertEqual(candidate.mapData[candidate.entrance.y]:sub(candidate.entrance.x, candidate.entrance.x),
                "E")
            assertEqual(candidate.playerX, 30)
            assertEqual(candidate.playerY, 30)
            assertEqual(candidate.bossSpawn ~= nil, true)
        end)
        generator.generateMap = originalGenerate
        if not ok then error(err, 0) end
    end)

    register("forest retry preserves loot-occupancy fallback for reachable boss placement", function()
        local generator = require("src.utils.map_generator")
        local boss = require("src.core.boss_placement")
        local originalGenerate, originalSelect = generator.generateMap, boss.select
        local selections = {}
        generator.generateMap = function()
            return forestRows("."), {{x = 5, y = 5}}, {{x = 6, y = 6, itemId = "consumable_bandage"}}
        end
        boss.select = function(_, _, options)
            local count = #(options.occupiedPositions or {})
            selections[#selections + 1] = count
            if count > 1 then return nil, "ground loot occupied the tile" end
            return {x = 45, y = 45, direction = "SE", distance = 30}, nil
        end

        local ok, err = pcall(function()
            local game = freshGame()
            local candidate, reason = StoryForest.generateCandidate(
                game.smokeMode, require("src.utils.map_generator"))
            assertEqual(reason, nil)
            assertEqual(candidate.bossSpawn.x, 45)
            assertEqual(#selections, 2)
            assertEqual(selections[1], 2, "first selection includes ground loot")
            assertEqual(selections[2], 1, "fallback retries with actor blockers only")
        end)
        generator.generateMap, boss.select = originalGenerate, originalSelect
        if not ok then error(err, 0) end
    end)

    register("forest snare spawns clear of actors and travels with the forest until spent", function()
        local game = freshGame()
        game.smokeMode = true
        startVillageRun(game)
        confirmForestTrip(game)
        assertEqual(game.currentMapType, "forest")
        local world, player = game.world, game:getPlayerId()
        local traps = world:query({"Position", "Trap"})
        assertEqual(#traps, 1)
        local pos = traps[1].components.Position
        local actors = world:getSpatialHash():getAt(pos.x, pos.y)
        assertEqual(#actors, 1, "the trap reserves a clear tile")
        local entrance = game.churchEntrancePos
        assert(math.max(math.abs(pos.x - entrance.x), math.abs(pos.y - entrance.y)) > 2)
        local renderer = game:getSystem("MapRenderer")
        assertEqual(renderer:isSolid(pos.x, pos.y), false)
        assert(game:arriveStoryArea("church"))
        assertEqual(#world:query({"Trap"}), 0)
        assert(game:arriveStoryArea("forest"))
        local restored = assert(world:query({"Position", "Trap"})[1]).components.Position
        assertEqual(restored.x, pos.x)
        assertEqual(restored.y, pos.y)
        local stats = world:getComponent(player, "Stats")
        local hp = stats.current.hp
        game:getSystem("MovementSystem"):triggerTrap(player, restored.x, restored.y)
        assertEqual(stats.current.hp, hp - 8)
        assert(game:arriveStoryArea("church"))
        assert(game:arriveStoryArea("forest"))
        assertEqual(#world:query({"Trap"}), 0, "a used trap stays gone across visits")
    end)

    register("exhausted forest generation reports reason without disturbing the old run", function()
        local generator = require("src.utils.map_generator")
        local originalGenerate = generator.generateMap
        local calls = 0
        generator.generateMap = function()
            calls = calls + 1
            return forestRows("#"), nil, nil
        end

        local ok, err = pcall(function()
            local game = freshGame()
            game.smokeMode = true
            startVillageRun(game)
            local world = game.world
            local playerId = game:getPlayerId()
            local playerPosition = game.world:getComponent(playerId, "Position")
            local renderer = game:getSystem("MapRenderer")
            local existingMap = renderer.savedMapData
            local existingRunId = game.runId
            local existingTime = game.story.timeMinutes

            confirmForestTrip(game)

            assertEqual(calls, 5, "attempt limit is bounded")
            assertEqual(game.story.panel.warning:find("5 attempts", 1, true) ~= nil, true)
            assertEqual(game.story.panel.warning:find("no safe church entrance", 1, true) ~= nil, true)
            assertEqual(game.world, world, "failed deferred travel retains the live village ECS")
            assertEqual(game.currentMapType, "overworld",
                "a failed forest trip must preserve the resident physical map")
            assertEqual(game.story.area, "village")
            assertEqual(game:getPlayerId(), playerId)
            assertEqual(game.world:getComponent(playerId, "Position"), playerPosition)
            assertEqual(renderer.savedMapData, existingMap, "failed travel does not replace the active map")
            assertEqual(game.story.timeMinutes, existingTime, "failed travel charges no time")
            assertEqual(game.story.pendingTravelArea, nil, "failed travel clears pending route state")
            assertEqual(game.story.pendingTravelCostMinutes, nil)
            assertEqual(game.runId, existingRunId)
        end)
        generator.generateMap = originalGenerate
        if not ok then error(err, 0) end
    end)

    register("forest generator programmer errors remain visible", function()
        local generator = require("src.utils.map_generator")
        local originalGenerate = generator.generateMap
        generator.generateMap = function() error("forest generator bug") end
        local ok, err = pcall(function()
            local game = freshGame()
            local candidate, reason = StoryForest.generateCandidate(
                game.smokeMode, require("src.utils.map_generator"))
            assertEqual(candidate, nil)
            assertEqual(reason, nil)
        end)
        generator.generateMap = originalGenerate
        assertEqual(ok, false, "generator errors must not be converted into retry results")
        assertEqual(tostring(err):find("forest generator bug", 1, true) ~= nil, true)
    end)
end
