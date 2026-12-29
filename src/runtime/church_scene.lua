local StoryAreas = require("src.core.story_areas")
local Clone = require("src.core.definition_copy")
local MapGenerator = require("src.utils.map_generator")
local Terrain = require("src.core.terrain")

local ChurchScene = {}

function ChurchScene.spawn(mapData)
    local terrain = Terrain.create(mapData, "church")
    if not terrain then return nil end
    local exit = terrain.exitPos
    return exit and {x = exit.x, y = exit.y - 1} or {x = 15, y = 28}
end

function ChurchScene.build(story, state)
    local mapData = state and Clone.clone(state.mapData)
        or MapGenerator.generateMap("church", 30, 32)
    local spawn = ChurchScene.spawn(mapData)
    local scene = {mapData = mapData, spawn = spawn, objects = ChurchScene.objects(), enemies = {}}
    ChurchScene.updateOmi(scene, mapData, story, spawn)
    return scene
end

function ChurchScene.objects()
    return {
        {id = "amanda", art = "church/amanda", x = 20, y = 7,
            solid = true, interactive = false, staticLabel = true, label = "阿曼达"},
        {id = "isobel", art = "church/isobel", x = 30, y = 7,
            solid = true, interactive = false, staticLabel = true, label = "伊索贝尔"},
    }
end

function ChurchScene.updateOmi(scene, mapData, story, playerPosition)
    scene.objects = scene.objects or {}
    local objects = {}
    for _, object in ipairs(scene.objects) do
        if object.id ~= "omi" then objects[#objects + 1] = object end
    end
    scene.objects = objects
    if not story or not story.omiAtChurch then return end
    playerPosition = playerPosition or scene.spawn or {x = 15, y = 28}
    local preferred = {x = playerPosition.x + 2, y = playerPosition.y}
    local position = StoryAreas.findSafePosition("church", mapData, scene, nil, preferred)
    if not position or (position.x == playerPosition.x and position.y == playerPosition.y) then
        preferred = {x = playerPosition.x, y = playerPosition.y + 2}
        position = StoryAreas.findSafePosition("church", mapData, scene, nil, preferred)
    end
    if not position or (position.x == playerPosition.x and position.y == playerPosition.y) then return end
    scene.objects[#scene.objects + 1] = {
        id = "omi", art = "omi", x = position.x, y = position.y,
        solid = true, interactive = true, label = "奥米乌斯",
    }
end

return ChurchScene
