local Clone = require("src.core.definition_copy")
local AreaMap = require("src.runtime.area_map")
local StoryAreas = require("src.core.story_areas")

local AreaState = {}

function AreaState.capture(game, entryPosition)
    local terrain = AreaMap.getTerrain(game)
    local player = game:getPlayerId()
    if not terrain or not player then return nil end
    local renderer = game:getSystem("MapRenderer")
    local fog = game:getSystem("FogOfWar")
    local position = entryPosition or game.world:getComponent(player, "Position")
    local entryPos
    local onExit = position and terrain.isExitTile and terrain:isExitTile(position.x, position.y)
    if position and not onExit then entryPos = Clone.clone(position) end
    local state = {
        mapData = Clone.clone(terrain.mapData),
        treeVariantMap = Clone.clone(renderer and renderer.treeVariantMap),
        grassVariantMap = Clone.clone(renderer and renderer.grassVariantMap),
        bushVariantMap = Clone.clone(renderer and renderer.bushVariantMap),
        explored = Clone.clone(fog and fog.explored),
        fogViewRange = fog and fog.viewRange,
        entities = {},
        entityIds = {},
        entryPos = entryPos,
        scene = Clone.clone(game.storyScene),
        bossSpawn = Clone.clone(game.bossSpawn),
    }
    AreaState.removeEntities(game, player, state)
    game.storyAreaStates[game.currentMapType] = state
    return state
end

function AreaState.removeEntities(game, player, state)
    local storage = game.world:getEntities()
    for _, result in ipairs(game.world:query({"Position"})) do
        if result.id ~= player then
            local components = storage[result.id]
            if components and not components.ShouldDespawn then
                if state and not (game.story and components.StoryObject) then
                    local snapshot = Clone.clone(components)
                    snapshot.PositionTween = nil
                    state.entities[#state.entities + 1] = snapshot
                    state.entityIds[#state.entities] = result.id
                end
                game.world:despawn(result.id, "story_area_leave")
            end
        end
    end
    game.world:processDespawns()
end

function AreaState.restoreEntities(game, state)
    local remapped = {}
    for index, components in ipairs(state.entities or {}) do
        local spawned = game.world:spawn(Clone.clone(components))
        remapped[state.entityIds[index]] = spawned
    end
    for _, result in ipairs(game.world:query({"FootprintBlocker"})) do
        local blocker = game.world:getComponent(result.id, "FootprintBlocker")
        if blocker and blocker.owner ~= nil then
            local mapped = remapped[blocker.owner]
            if mapped then
                blocker.owner = mapped
            else
                game.world:despawn(result.id, "orphan_footprint_blocker")
            end
        end
    end
    game.world:processDespawns()
    AreaState.remapBuffSources(game, remapped)
    game.bossSpawn = Clone.clone(state.bossSpawn)
    if game.bossSpawn then
        local bossId = remapped[game.bossSpawn.entity or game.bossSpawn.entityId]
        game.bossSpawn.entity, game.bossSpawn.entityId = bossId, bossId
    end
end

function AreaState.remapBuffSources(game, remapped)
    StoryAreas.remapBuffSources(
        game.world:getComponentStorage("Buffs"), remapped, game.world:getEntities())
end

return AreaState
