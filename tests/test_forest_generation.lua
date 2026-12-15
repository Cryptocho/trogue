local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function forestRows(tile)
    local rows = {}
    for y = 1, 60 do rows[y] = string.rep(tile, 60) end
    return rows
end

local function freshGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    env.love = {}
    return assert(loadfile("src/main.lua", "t", env))()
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
            local candidate, reason = game:generateForestCandidate()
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
            local candidate, reason = freshGame():generateForestCandidate()
            assertEqual(reason, nil)
            assertEqual(candidate.bossSpawn.x, 45)
            assertEqual(#selections, 2)
            assertEqual(selections[1], 2, "first selection includes ground loot")
            assertEqual(selections[2], 1, "fallback retries with actor blockers only")
        end)
        generator.generateMap, boss.select = originalGenerate, originalSelect
        if not ok then error(err, 0) end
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
            local world = {sentinel = true}
            game.world, game.gameState, game.currentMapType = world, "gameover", "church"
            game.inventoryVisible, game.selectedAbility, game.runId = true, "basic_attack", 7
            game.smokeMode = true
            local result, reason = game:initializeFreshRun()
            assertEqual(result, false)
            assertEqual(calls, 5, "attempt limit is bounded")
            assertEqual(reason:find("5 attempts", 1, true) ~= nil, true)
            assertEqual(reason:find("no safe church entrance", 1, true) ~= nil, true)
            assertEqual(game.world, world, "no partial ECS replaces the old world")
            assertEqual(game.gameState, "gameover")
            assertEqual(game.currentMapType, "church")
            assertEqual(game.inventoryVisible, true)
            assertEqual(game.selectedAbility, "basic_attack")
            assertEqual(game.runId, 7)
        end)
        generator.generateMap = originalGenerate
        if not ok then error(err, 0) end
    end)

    register("forest generator programmer errors remain visible", function()
        local generator = require("src.utils.map_generator")
        local originalGenerate = generator.generateMap
        generator.generateMap = function() error("forest generator bug") end
        local ok, err = pcall(function()
            local candidate, reason = freshGame():generateForestCandidate()
            assertEqual(candidate, nil)
            assertEqual(reason, nil)
        end)
        generator.generateMap = originalGenerate
        assertEqual(ok, false, "generator errors must not be converted into retry results")
        assertEqual(tostring(err):find("forest generator bug", 1, true) ~= nil, true)
    end)
end
