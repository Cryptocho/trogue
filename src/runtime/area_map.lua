local Clone = require("src.core.definition_copy")
local Terrain = require("src.core.terrain")
local TransitionCleanup = require("src.runtime.transition_cleanup")
local RothenforstInteriors = require("src.story.rothenforst_interiors")

local AreaMap = {}

function AreaMap.getTerrain(game)
    local terrain = Terrain.get(game.world)
    if terrain then return terrain end
    local renderer = game:getSystem("MapRenderer")
    if renderer then return Terrain.set(game.world, renderer.terrain) end
end

function AreaMap.load(game, renderer, area, mapData, state, ground)
    local rows = Clone.clone(mapData)
    local sceneGround = ground or (state and state.scene and state.scene.ground)
    renderer:loadMap(rows, area, sceneGround)
    renderer.savedMapData = rows
    if state then
        renderer.treeVariantMap = Clone.clone(state.treeVariantMap or renderer.treeVariantMap)
        renderer.grassVariantMap = Clone.clone(state.grassVariantMap or renderer.grassVariantMap)
        renderer.bushVariantMap = Clone.clone(state.bushVariantMap or renderer.bushVariantMap)
    end
    local terrain = Terrain.set(game.world, renderer.terrain)
    game.churchEntrancePos = terrain.entrancePos
    game.villageEntrancePos = terrain.villageEntrancePos
    return terrain
end

function AreaMap.restoreFog(game, explored, viewRange)
    local terrain = AreaMap.getTerrain(game)
    if not terrain then return end
    if game.currentMapType == "thorsby" then
        viewRange = math.max(terrain.width, terrain.height)
    elseif game.currentMapType == "church" then
        viewRange = math.max(terrain.width, terrain.height)
    elseif RothenforstInteriors.isInterior(game.currentMapType) then
        viewRange = math.max(terrain.width, terrain.height) + 2
    end
    local fog = game:getSystem("FogOfWar")
    if not fog then return end
    fog:loadMap(terrain.width, terrain.height)
    local story = game.story
    local oak = story and story.oak
    local doorOpened = story
        and (story.oakDoorOpened == true or oak and oak.opened == true)
    if game.currentMapType == "oak_hollow" and story and not doorOpened then
        local doorY = 14
        for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
            if object.id == "oak_hidden_door" and object.y then
                doorY = object.y
                break
            end
        end
        fog:setConcealedRect({x1 = 1, y1 = 1, x2 = fog.width, y2 = doorY - 1})
    else
        fog:clearConcealedRect()
    end
    if explored then fog.explored = Clone.clone(explored) end
    fog.viewRange = viewRange or fog.viewRange
    fog:update(game.world, 0)
end

function AreaMap.finishTransition(game, playerId, position, state)
    game.world:setComponent(playerId, "Position", Clone.clone(position))
    TransitionCleanup.clear(game)
    game:_resetPositionTween(playerId, position)
    AreaMap.restoreFog(game, state and state.explored, state and state.fogViewRange)
    game:updateVisibleBoss()
end

return AreaMap
