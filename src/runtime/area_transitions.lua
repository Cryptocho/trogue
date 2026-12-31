local MapGenerator = require("src.utils.map_generator")
local ForestPassage = require("src.core.forest_passage")
local tileHasBlocker = require("src.core.occupancy").tileHasBlocker
local Terrain = require("src.core.terrain")
local Content = require("src.core.content")
local StoryAreas = require("src.core.story_areas")
local Clone = require("src.core.definition_copy")
local RuntimeInput = require("src.runtime.input")
local AreaMap = require("src.runtime.area_map")
local AreaState = require("src.runtime.area_state")
local SceneDiscovery = require("src.runtime.scene_discovery")
local ScenePopulation = require("src.runtime.scene_population")
local OverworldArea = require("src.runtime.overworld_area")
local OverworldWalking = require("src.runtime.overworld_walking")
local InteriorTransitions = require("src.runtime.interior_transitions")
local RothenforstInteriors = require("src.story.rothenforst_interiors")
local Overworld = require("src.story.overworld")
local StoryScenes = require("src.story.scenes")
local StoryNeutralUnits = require("src.story.neutral_units")
local StoryForest = require("src.story.forest")
local StoryPrologue = require("src.story.prologue")
local ChurchScene = require("src.runtime.church_scene")
local Thorsby = require("src.data.thorsby")

local AreaTransitions = {}

local function passageSpawn(area, mapData)
    if area == "church" then return ChurchScene.spawn(mapData) end
    local terrain = Terrain.create(mapData, area)
    if not terrain then return nil end
    local exit = terrain.exitPos
    if exit then return {x = exit.x, y = exit.y - 1} end
end

local function findForestReturn(terrain, entrance, playerId, world)
    if not terrain or not entrance then return nil end
    return ForestPassage.findReturnTile(terrain.mapData, entrance,
        function(x, y) return tileHasBlocker(world, playerId, x, y) end)
end

local function buildStoryArea(game, area)
    local state = game.storyAreaStates and game.storyAreaStates[area]
    if area == "overworld" then
        local scene = OverworldArea.buildScene(game)
        if not scene then return nil, "Overworld scene builder returned invalid data" end
        if state and state.mapData then scene.mapData = Clone.clone(state.mapData) end
        return scene, nil, state
    end
    if RothenforstInteriors.isInterior(area) then
        local scene = RothenforstInteriors.buildScene(area)
        if not scene then return nil, "Unknown interior: " .. tostring(area) end
        return scene, nil, state
    end
    local areaDefinition = Content.get().areas[area]
    if area == "village" or area == "convoy"
        or (areaDefinition and areaDefinition.buildScene and not (state and state.scene)) then
        local view = Clone.clone(game.story)
        view.area = area
        local scene = StoryScenes.build(view)
        StoryNeutralUnits.decorateScene(scene, game.story)
        return scene, nil, state
    end
    if state and state.scene and area ~= "church" then
        local scene = Clone.clone(state.scene)
        scene.mapData = Clone.clone(state.mapData or scene.mapData)
        return scene, nil, state
    end
    if area == "forest" then
        return StoryForest.buildScene(game.smokeMode, MapGenerator)
    end
    if area == "church" then
        local scene = ChurchScene.build(game.story, state)
        SceneDiscovery.preserveSearchReveals(scene, state and state.scene)
        return scene, nil, state
    end
    return nil, "Unknown story area: " .. tostring(area)
end

local function restoreAreaScene(game, scene, state, mapData)
    local renderer = game:getSystem("MapRenderer")
    if renderer then
        local oldMap = renderer.savedMapData
        local changed = not oldMap or #oldMap ~= #mapData
        if not changed then
            for y, row in ipairs(mapData) do
                if oldMap[y] ~= row then changed = true; break end
            end
        end
        if changed then
            local fog = game:getSystem("FogOfWar")
            AreaMap.load(game, renderer, game.currentMapType, mapData, state, scene.ground)
            AreaMap.restoreFog(game, fog and fog.explored)
        end
    end
    for _, result in ipairs(game.world:query({"StoryObject"})) do
        game.world:despawn(result.id, "story_scene_refresh")
    end
    game.world:processDespawns()
    ScenePopulation.spawnStoryObjects(game.world, scene.objects)
    scene.mapData = Clone.clone(mapData)
    game.storyScene = scene
    if state then
        state.scene = Clone.clone(scene)
        state.mapData = Clone.clone(mapData)
    end
end

function AreaTransitions.refreshStoryScene(game, force)
    if not game.story or not game.world then return false end
    local signature = StoryPrologue.sceneSignature(game.story) .. "|map=" .. tostring(game.currentMapType)
    if not force and game._storySceneSignature == signature then return false end
    local area = game.currentMapType
    if area ~= "overworld" and area ~= "village" and area ~= "convoy"
        and area ~= "forest" and area ~= "church"
        and not RothenforstInteriors.isInterior(area)
        and not Content.get().areas[area] then
        return false
    end
    local scene, reason = buildStoryArea(game, area)
    if not scene then
        if reason then print("故事场景更新失败: " .. tostring(reason)) end
        return false
    end
    local state = game.storyAreaStates[area]
    local mapData = scene.mapData or (state and state.mapData)
    if not mapData then return false end
    restoreAreaScene(game, scene, state, mapData)
    game._storySceneSignature = signature
    game:updateStoryFocus()
    return true
end

local function arriveOverworldArea(game, area, options)
    local playerId = game:getPlayerId()
    local renderer = game:getSystem("MapRenderer")
    if not game.story or not playerId or not renderer then return false, "地图系统不可用" end
    local returning = game.currentMapType ~= "overworld"
    local state = game.storyAreaStates.overworld
    if returning and not state then return false, "连续世界快照不可用" end
    local scene = OverworldArea.buildScene(game)
    if not scene then return false, "连续世界场景不可用" end
    local mapData = state and state.mapData or renderer.savedMapData or scene.mapData
    scene.mapData = Clone.clone(mapData)
    options = options or {}
    local preferred = options.spawn
        or (game.overworldSpawns and game.overworldSpawns[area])
        or (scene.spawns and scene.spawns[area]) or scene.spawn
    local safe = OverworldArea.findLanding(game, scene, state, preferred, area, not returning)
    if not safe then return false, "目标地点没有安全落脚处" end

    local priorStory = Clone.clone(game.story)
    if game.story.arrive then
        if game.story:arrive(area) == false then
            game.story = priorStory
            return false, "故事状态拒绝前往该地点"
        end
    elseif game.story.walkInto then
        if game.story:walkInto(area) == false then
            game.story = priorStory
            return false, "故事状态拒绝前往该地点"
        end
    else
        return false, "故事状态不支持区域到达"
    end
    scene = OverworldArea.buildScene(game)
    if not scene then
        game.story = priorStory
        return false, "故事状态更新后连续世界不可用"
    end
    scene.mapData = Clone.clone(mapData)
    safe = OverworldArea.findLanding(game, scene, state, preferred, area, not returning)
    if not safe then
        game.story = priorStory
        return false, "故事状态更新后没有安全落脚处"
    end
    if returning then
        if not AreaState.capture(game) then
            game.story = priorStory
            return false, "当前地点地图不可用"
        end
        state = game.storyAreaStates.overworld
        if not OverworldArea.activate(game, scene, playerId, state, safe) then
            game.story = priorStory
            return false, "无法恢复连续世界"
        end
    else
        local fog = game:getSystem("FogOfWar")
        local fogState = fog and {
            explored = Clone.clone(fog.explored),
            fogViewRange = fog.viewRange,
        } or nil
        game.storyScene = scene
        for _, result in ipairs(game.world:query({"StoryObject"})) do
            game.world:despawn(result.id, "overworld_story_refresh")
        end
        game.world:processDespawns()
        ScenePopulation.spawnStoryObjects(game.world, scene.objects)
        AreaMap.finishTransition(game, playerId, safe, fogState)
    end
    game._storySceneSignature = StoryPrologue.sceneSignature(game.story) .. "|map=overworld"
    game:updateStoryFocus()
    game:playStoryCue("depart")
    return true
end

function AreaTransitions.arriveStoryArea(game, area, options)
    local playerId = game:getPlayerId()
    if not game.story or not playerId then return false, "玩家尚未出发" end
    if type(area) ~= "string" or area == game.currentMapType then return false, "目标地点无效" end
    local renderer = game:getSystem("MapRenderer")
    if not renderer then return false, "地图系统不可用" end
    if Overworld.index[area] ~= nil then return arriveOverworldArea(game, area, options) end
    options = options or {}
    local scene, generated, state = buildStoryArea(game, area)
    if not scene then return false, generated end
    state = state or game.storyAreaStates[area]
    local mapData = state and state.mapData or scene.mapData
    if not mapData then return false, "目标地点地图不可用" end
    scene.mapData = Clone.clone(mapData)
    local preferred = options.spawn or (state and state.entryPos) or scene.spawn
    local safe = StoryAreas.findSafePosition(area, mapData, scene, state, preferred)
    if not safe then return false, "目标地点没有安全落脚处" end

    local priorStory = Clone.clone(game.story)
    local returnPosition
    if area == "church" and game.currentMapType == "forest" then
        local terrain = AreaMap.getTerrain(game)
        returnPosition = terrain and findForestReturn(
            terrain, terrain.entrancePos or game.churchEntrancePos, playerId, game.world)
        if not returnPosition then return false, "森林教堂入口旁没有安全返回格" end
    end
    if game.story.arrive and game.story:arrive(area) == false then
        game.story = priorStory
        return false, "故事状态拒绝前往该地点"
    end
    if area == "village" or area == "convoy" then
        local arrivedScene = buildStoryArea(game, area)
        if arrivedScene then scene, mapData = arrivedScene, arrivedScene.mapData end
    elseif area == "church" then
        ChurchScene.updateOmi(scene, mapData, game.story, safe)
    end
    safe = StoryAreas.findSafePosition(area, mapData, scene, state, safe)
    if not safe then
        game.story = priorStory
        return false, "故事状态更新后没有安全落脚处"
    end
    if not AreaState.capture(game, returnPosition) then
        game.story = priorStory
        return false, "当前地点地图不可用"
    end

    AreaMap.load(game, renderer, area, mapData, state)
    game.currentMapType = area
    game.storyScene = scene
    game.bossSpawn = nil
    game.lastEnemySpawns = Clone.clone(scene.enemies or {})
    if state then
        AreaState.restoreEntities(game, state)
        ScenePopulation.spawnStoryObjects(game.world, scene.objects)
    else
        ScenePopulation.spawnStoryObjects(game.world, scene.objects)
        ScenePopulation.spawnStoryActors(game.prototypes, scene.enemies)
        ScenePopulation.spawnStoryTraps(game.world, scene.traps)
        if generated then ScenePopulation.spawnForestSnare(game.world, generated.snare) end
        if scene.bossSpawn then
            local bossType = scene.bossSpawn.type or scene.bossSpawn.prototypeId
            if type(bossType) ~= "string" or bossType == "" then
                return false, "首领场景缺少角色原型"
            end
            local bossId = game.prototypes:spawn(bossType, {
                Position = {x = scene.bossSpawn.x, y = scene.bossSpawn.y},
            })
            if not bossId then return false, "首领无法生成" end
            game.bossSpawn = Clone.clone(scene.bossSpawn)
            game.bossSpawn.entity, game.bossSpawn.entityId = bossId, bossId
        end
        game.initialItemSpawnCount = ScenePopulation.spawnGroundItems(game.world, scene.items)
        AreaState.remapBuffSources(game, nil)
    end
    local areaState = state or {entryPos = Clone.clone(safe), entities = {}, entityIds = {}}
    areaState.scene = Clone.clone(scene)
    areaState.mapData = Clone.clone(mapData)
    game.storyAreaStates[area] = areaState
    local playerPosition = safe
    if tileHasBlocker(game.world, playerId, safe.x, safe.y) then
        playerPosition = StoryAreas.findSafePosition(area, mapData, scene, areaState, safe)
    end
    if not playerPosition then return false, "目标地点落脚格已被占用" end
    AreaMap.finishTransition(game, playerId, playerPosition, state)
    require("src.runtime.story_runtime").resumeObjectAction(game)
    game._storySceneSignature = StoryPrologue.sceneSignature(game.story) .. "|map=" .. tostring(area)
    game:updateStoryFocus()
    game:playStoryCue("depart")
    if area == "forest" and generated then
        game.events:emit("BossHint", {
            entity = game.bossSpawn.entity,
            direction = game.bossSpawn.direction,
        })
    end
    return true
end

function AreaTransitions.enterChurchPortal(game)
    local story = game.story
    if not story or story.area ~= "village" then return false end
    story.pendingTravelArea = "church"
    story.pendingTravelCostMinutes = 0
    story.pendingTravelFrom = "forest"
    local arrived, reason = game:arriveStoryArea("church")
    if not arrived then
        story.pendingTravelArea = nil
        story.pendingTravelCostMinutes = nil
        story.pendingTravelFrom = nil
        print("教堂传送门失败: " .. tostring(reason))
    end
    return arrived
end

local function enterForestPassage(game, area)
    local playerId = game:getPlayerId()
    local renderer = game:getSystem("MapRenderer")
    local terrain = AreaMap.getTerrain(game)
    if not playerId or not renderer or not terrain then return false end
    local village = area == "thorsby"
    local entrance = terrain.entrancePos or game.churchEntrancePos
    if village then entrance = terrain.villageEntrancePos or game.villageEntrancePos end
    if not entrance then return false end
    local returnPosition = findForestReturn(terrain, entrance, playerId, game.world)
    if not returnPosition then
        if village then game._blockedVillageEntry = true else game._blockedChurchEntry = true end
        return false
    end
    local mapData = MapGenerator.generateMap(
        area, village and Thorsby.width or 30, village and Thorsby.height or 32)
    local position = passageSpawn(area, mapData)
    if not position or not AreaState.capture(game, returnPosition) then return false end
    AreaMap.load(game, renderer, area, mapData)
    game.currentMapType = area
    game.bossSpawn = nil
    if village then ScenePopulation.spawnVillageNpcs(game.world) end
    AreaMap.finishTransition(game, playerId, position)
    return true
end

local function returnFromForestPassage(game)
    local state = game.storyAreaStates.forest
    local playerId = game:getPlayerId()
    local renderer = game:getSystem("MapRenderer")
    if not state or not state.entryPos or not playerId or not renderer then return false end
    if game.currentMapType == "thorsby" then AreaState.removeEntities(game, playerId) end
    AreaMap.load(game, renderer, "forest", state.mapData, state)
    game.currentMapType = "forest"
    AreaState.restoreEntities(game, state)
    if state.scene then ScenePopulation.spawnStoryObjects(game.world, state.scene.objects) end
    AreaMap.finishTransition(game, playerId, state.entryPos, state)
    if not game.story then game.storyAreaStates.forest = nil end
    return true
end

local function loadChurchMap(game)
    if game.currentMapType ~= "forest" then return false end
    if game.story then
        local arrived = game:arriveStoryArea("church")
        game._blockedChurchEntry = not arrived
        return arrived
    end
    return enterForestPassage(game, "church")
end

local function returnFromChurch(game)
    if game.currentMapType ~= "church" then return false end
    if game.story then
        local arrived = game:arriveStoryArea("forest")
        game._blockedChurchEntry = false
        return arrived
    end
    return returnFromForestPassage(game)
end

local function loadVillageMap(game)
    if game.currentMapType ~= "forest" then return false end
    return enterForestPassage(game, "thorsby")
end

local function returnFromVillage(game)
    if game.currentMapType ~= "thorsby" then return false end
    return returnFromForestPassage(game)
end

function AreaTransitions.update(game)
    if not game.world then return end
    if RuntimeInput.isGameplayAllowed(game) and game.currentMapType == "overworld" then
        OverworldWalking.update(game)
    end
    if not RuntimeInput.isGameplayAllowed(game) then return end
    local terrain = AreaMap.getTerrain(game)
    local players = game.world:query({"Player", "Position"})
    if #players == 0 or not terrain then return end
    local position = players[1].components.Position
    if game.currentMapType == "forest" then
        if terrain.entrancePos and position.x == terrain.entrancePos.x and position.y == terrain.entrancePos.y then
            if not game._blockedChurchEntry then loadChurchMap(game) end
        else
            game._blockedChurchEntry = false
        end
        if terrain.villageEntrancePos and position.x == terrain.villageEntrancePos.x
            and position.y == terrain.villageEntrancePos.y then
            if not game._blockedVillageEntry then loadVillageMap(game) end
        else
            game._blockedVillageEntry = false
        end
    elseif terrain:isExitTile(position.x, position.y) then
        if game.currentMapType == "church" then returnFromChurch(game)
        elseif game.currentMapType == "thorsby" then returnFromVillage(game) end
    elseif RothenforstInteriors.isInterior(game.currentMapType) then
        InteriorTransitions.updateDoorway(game, position)
    end
end

return AreaTransitions
