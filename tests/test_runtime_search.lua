local Clone = require("src.core.definition_copy")
local Overworld = require("src.story.overworld")

local function withSearchFixtures(run, includeFixtures)
    local originalBuild = Overworld.build
    Overworld.build = function(story)
        local scene = originalBuild(story)
        for _, object in ipairs({
            {
                id = "test_search_manifest", art = "note", x = 211, y = 32,
                hidden = true, label = "半张清单",
                searchReveal = {label = "半张清单", unit = "张", cue = "page"},
            },
            {
                id = "test_search_seal", art = "note", x = 213, y = 32,
                hidden = true, label = "散落的封蜡",
                searchReveal = {label = "封蜡", unit = "块", cue = "page"},
            },
            {
                id = "test_search_scrap", art = "note", x = 221, y = 32,
                hidden = true, label = "远处的纸片",
                searchReveal = {label = "纸片", unit = "张", cue = "page"},
            },
        }) do
            if not includeFixtures or includeFixtures(story, object) then
                scene.objects[#scene.objects + 1] = object
            end
        end
        return scene
    end
    local ok, result = pcall(run)
    Overworld.build = originalBuild
    if not ok then error(result, 0) end
    return result
end

local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function() end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
    local baseRequire = require
    env.require = function(name)
        if name == "src.systems.map_renderer" or name == "src.systems.render" then
            local module = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
            module.init = nil
            return module
        end
        return baseRequire(name)
    end
    local game = assert(loadfile("src/main.lua", "t", env))()
    game.smokeMode = true
    assert(game:initializeFreshRun())
    game.storyIntro.phase = "ready"
    game.storyIntro.elapsed = game.storyIntro.duration
    game.story.phase = "camp"
    game.story.survivor = "sword"
    game.story.panel = nil
    game.story.area = "village"
    game.story.omiPresent = true
    assert(game:startStorySurvivor("sword"))
    return game
end

local function setTravel(game, area, from, minutes)
    game.story.pendingTravelArea = area
    game.story.pendingTravelCostMinutes = minutes
    game.story.pendingTravelFrom = from
    local arrived, reason = game:arriveStoryArea(area)
    assert(arrived, reason)
end

local function findObject(scene, id)
    for _, object in ipairs(scene.objects or {}) do
        if object.id == id then return object end
    end
end

local function castSearch(game)
    local result
    local remove = game.events:on("SearchRequest", function(data)
        result = data.result
    end, -1)
    local playerId = game:getPlayerId()
    local position = game.world:getComponent(playerId, "Position")
    local casted = game.ruleEngine:tryUseAbility(
        playerId, "search", position.x, position.y)
    remove()
    return casted and result ~= nil and result.success == true, result
end

return function(register)
    register("generic search reveal survives overworld travel and side-area snapshot restore", function()
        withSearchFixtures(function()
            local game = makeGame()
            setTravel(game, "convoy", "village", 180)
            assert(game.currentMapType == "overworld")
            local object = assert(findObject(game.storyScene, "test_search_manifest"))
            local seal = assert(findObject(game.storyScene, "test_search_seal"))
            local farScrap = assert(findObject(game.storyScene, "test_search_scrap"))
            assert(object.hidden and object.searchReveal.label == "半张清单",
                "the test fixture enters through the real Overworld scene builder")

            local playerId = game:getPlayerId()
            local position = {x = object.x - 1, y = object.y}
            game.world:setComponent(playerId, "Position", Clone.clone(position))
            game:_resetPositionTween(playerId, position)
            game:getSystem("FogOfWar"):update(game.world, 0)
            local cues = {}
            game.storyAudio = {play = function(_, cue) cues[#cues + 1] = cue; return true end}
            local searched, result = castSearch(game)
            assert(searched and result.discoveries == 2,
                "one shared search reveals every currently visible object")
            assert(not object.hidden and object.discovered and not seal.hidden and seal.discovered,
                "each visible scene object stores its own discovery state")
            assert(farScrap.hidden, "a search does not reveal an object outside current vision")
            assert(#cues == 1 and cues[1] == "page", "a shared cue plays once for multiple reveals")
            local logs = game.combatFeedback:getLog()
            assert(logs[#logs].text:find("半张清单 1 张", 1, true)
                and logs[#logs].text:find("封蜡 1 块", 1, true),
                "each reveal metadata entry supplies a Chinese search report")
            local unavailable = castSearch(game)
            assert(not unavailable and farScrap.hidden,
                "a search outside the player's turn cannot reveal an unavailable clue")
            assert(game.turnSystem:endEnemyTurn(), "the first search turn should complete")
            local repeated, repeatResult = castSearch(game)
            assert(repeated and repeatResult.discoveries == 0,
                "repeating a search does not rediscover already revealed objects")

            setTravel(game, "village", "convoy", 180)
            local regionCopy = assert(findObject(game.storyScene, "test_search_manifest"))
            assert(not regionCopy.hidden and regionCopy.discovered,
                "walking to another overworld area keeps the same scene discovery")
            setTravel(game, "oak_hollow", "village", 120)
            assert(game.storyAreaStates.overworld.scene,
                "leaving the continuous map snapshots its discovered scene object")
            setTravel(game, "village", "oak_hollow", 120)
            setTravel(game, "convoy", "village", 180)
            local restored = assert(findObject(game.storyScene, "test_search_manifest"))
            local restoredSeal = assert(findObject(game.storyScene, "test_search_seal"))
            local restoredScrap = assert(findObject(game.storyScene, "test_search_scrap"))
            assert(not restored.hidden and restored.discovered
                and not restoredSeal.hidden and restoredSeal.discovered,
                "returning to the continuous map restores generic search discovery")
            assert(restoredScrap.hidden, "the unavailable distant object remains hidden after restore")
        end)
    end)

    register("search revalidates scene objects after real deadline relayout", function()
        withSearchFixtures(function()
            local game = makeGame()
            setTravel(game, "convoy", "village", 180)
            local object = assert(findObject(game.storyScene, "test_search_manifest"))
            local playerId = game:getPlayerId()
            local position = {x = object.x - 1, y = object.y}
            game.world:setComponent(playerId, "Position", Clone.clone(position))
            game:_resetPositionTween(playerId, position)
            game:getSystem("FogOfWar"):update(game.world, 0)
            game.story.deadlineMinutes = 72 * 60
            game.story.timeMinutes = game.story.deadlineMinutes - 3
            game.story.invitationStatus = "offered"
            game.story.omiPresent = true
            game.story.panel = nil
            local priorScene = game.storyScene
            local beforeLogs = #game.combatFeedback:getLog()
            local searched, result = castSearch(game)
            assert(searched and result.discoveries == 0,
                "the search turn crossing the deadline revalidates the rebuilt scene")
            assert(game.story.invitationStatus == "missed" and not game.story.omiPresent,
                "the real player-turn event expires the invitation")
            assert(game.storyScene ~= priorScene, "expiry refreshes the active scene synchronously")
            assert(not findObject(game.storyScene, "test_search_manifest"),
                "the invitation refresh replaces the current scene before search resolves")
            local logs = game.combatFeedback:getLog()
            assert(#logs == beforeLogs + 1
                and logs[#logs].text == "你仔细探查四周，没有发现新的踪迹。",
                "removed stale candidates cannot produce a discovery report")
        end, function(story)
            return story.invitationStatus ~= "missed"
        end)
    end)

    register("search reveals a new same-ID instance produced by the expiry relayout once", function()
        withSearchFixtures(function()
            local game = makeGame()
            setTravel(game, "convoy", "village", 180)
            local oldObject = assert(findObject(game.storyScene, "test_search_manifest"))
            local playerId = game:getPlayerId()
            local position = {x = oldObject.x - 1, y = oldObject.y}
            game.world:setComponent(playerId, "Position", Clone.clone(position))
            game:_resetPositionTween(playerId, position)
            game:getSystem("FogOfWar"):update(game.world, 0)
            game.story.deadlineMinutes = 72 * 60
            game.story.timeMinutes = game.story.deadlineMinutes - 3
            game.story.invitationStatus = "offered"
            game.story.omiPresent = true
            game.story.panel = nil
            local cues = {}
            game.storyAudio = {play = function(_, cue) cues[#cues + 1] = cue; return true end}

            local searched, result = castSearch(game)
            local newObject = assert(findObject(game.storyScene, "test_search_manifest"))
            assert(game.story.invitationStatus == "missed" and game.storyScene ~= nil,
                "the real turn expiry runs before discovery is applied")
            assert(newObject ~= oldObject and not newObject.hidden and newObject.discovered,
                "the rebuilt same-ID object is revealed, not the stale scene instance")
            assert(searched and result.discoveries == 1,
                "the action reports the current scene object exactly once")
            assert(#cues == 1 and cues[1] == "page")

            assert(game.turnSystem:endEnemyTurn())
            local again, repeated = castSearch(game)
            assert(again and repeated.discoveries == 0 and not newObject.hidden,
                "a repeated action cannot reveal the replacement object twice")
        end, function(story, object)
            return story.invitationStatus ~= "missed" or object.id == "test_search_manifest"
        end)
    end)
end
