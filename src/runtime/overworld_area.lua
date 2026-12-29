local Clone = require("src.core.definition_copy")
local StoryAreas = require("src.core.story_areas")
local StoryNeutralUnits = require("src.story.neutral_units")
local Overworld = require("src.story.overworld")
local SceneDiscovery = require("src.runtime.scene_discovery")
local AreaMap = require("src.runtime.area_map")
local AreaState = require("src.runtime.area_state")
local ScenePopulation = require("src.runtime.scene_population")

local OverworldArea = {}

function OverworldArea.buildScene(game)
    if not game.story then return nil end
    local sceneState = {}
    for key, value in pairs(game.story) do
        if key ~= "neutralUnits" then sceneState[key] = value end
    end
    local scene = Overworld.build(sceneState)
    game.story.overworldSeed = sceneState.overworldSeed
    if type(scene) ~= "table" or type(scene.mapData) ~= "table"
        or #scene.mapData == 0 or type(scene.objects) ~= "table" then
        return nil
    end
    local previousScene = game.storyAreaStates and game.storyAreaStates.overworld
        and game.storyAreaStates.overworld.scene
    if not previousScene and game.currentMapType == "overworld" then
        previousScene = game.storyScene
    end
    SceneDiscovery.preserveSearchReveals(scene, previousScene)
    StoryNeutralUnits.decorateScene(scene, game.story)
    return scene
end

function OverworldArea.findLanding(game, scene, state, preferred, area, includeLive)
    local mapData = state and state.mapData or scene.mapData
    local playerId = game:getPlayerId()
    local occupancy = state
    if includeLive and game.world then
        occupancy = {entities = {}}
        local storage = game.world:getEntities()
        for _, result in ipairs(game.world:query({"Position"})) do
            if result.id ~= playerId then
                local components = storage[result.id]
                if components then occupancy.entities[#occupancy.entities + 1] = components end
            end
        end
    end
    local searchMap = mapData
    local index = area and Overworld.index[area]
    if index ~= nil then
        local first = index * Overworld.chunkWidth + 1
        local last = first + Overworld.chunkWidth - 1
        searchMap = {}
        for y, row in ipairs(mapData) do
            searchMap[y] = ("#"):rep(first - 1) .. row:sub(first, last)
                .. ("#"):rep(Overworld.width - last)
        end
    end
    return StoryAreas.findSafePosition("overworld", searchMap, scene, occupancy, preferred)
end

function OverworldArea.activate(game, scene, playerId, state, position)
    local renderer = game:getSystem("MapRenderer")
    if not renderer or not playerId then return false end
    local mapData = state and state.mapData or scene.mapData
    if type(mapData) ~= "table" or #mapData == 0 then return false end
    local preferred = position or (game.overworldSpawns and game.overworldSpawns[game.story.area])
        or (scene.spawns and scene.spawns[game.story.area]) or scene.spawn
    local landingArea = position and Overworld.areaAt(position.x, position.y) or game.story.area
    local safe = OverworldArea.findLanding(game, scene, state, preferred, landingArea)
    if not safe then return false end

    AreaMap.load(game, renderer, "overworld", mapData, state, scene.ground)
    game.currentMapType = "overworld"
    game.storyScene = scene
    game.overworldSpawns = Clone.clone(scene.spawns or game.overworldSpawns or {})
    game.bossSpawn = nil
    game.lastEnemySpawns = Clone.clone(scene.enemies or {})
    if state then
        AreaState.restoreEntities(game, state)
        ScenePopulation.spawnStoryObjects(game.world, scene.objects)
    else
        ScenePopulation.spawnStoryObjects(game.world, scene.objects)
        ScenePopulation.spawnStoryActors(game.prototypes, scene.enemies)
        game.initialItemSpawnCount = ScenePopulation.spawnGroundItems(game.world, scene.items)
        AreaState.remapBuffSources(game, nil)
    end
    game.storyAreaStates.overworld = nil
    AreaMap.finishTransition(game, playerId, safe, state)
    game._storySceneSignature = nil
    return true
end

return OverworldArea
