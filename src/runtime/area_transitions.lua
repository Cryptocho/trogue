-- Map, scene, and area-state transitions for the persistent world and interiors.
local MapGenerator = require("src.utils.map_generator")
local ForestPassage = require("src.core.forest_passage")
local tileHasBlocker = require("src.core.occupancy").tileHasBlocker
local Terrain = require("src.core.terrain")
local Content = require("src.core.content")
local StoryAreas = require("src.core.story_areas")
local RunSetup = require("src.runtime.run_setup")
local RuntimeInput = require("src.runtime.input")
local RothenforstInteriors = require("src.story.rothenforst_interiors")
local Overworld = require("src.story.overworld")
local StoryScenes = require("src.story.scenes")
local StoryNeutralUnits = require("src.story.neutral_units")
local StoryForest = require("src.story.forest")
local StoryPrologue = require("src.story.prologue")
local Thorsby = require("src.data.thorsby")
local Viewport = require("src.ui.viewport")

local AreaTransitions = {}

local function copyTable(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, child in pairs(value) do
        result[copyTable(key, seen)] = copyTable(child, seen)
    end
    return result
end

local function copyMapData(mapData)
    if not mapData then return nil end
    local result = {}
    for y, row in ipairs(mapData) do result[y] = row end
    return result
end

local function passageSpawn(area, mapData)
    local terrain = Terrain.create(mapData, area)
    if not terrain then return nil end
    local exit = terrain.exitPos
    if exit then return {x = exit.x, y = exit.y - 1} end
    if area == "church" then return {x = 15, y = 28} end
end

local function churchStoryObjects()
    return {
        {id = "amanda", art = "church/amanda", x = 20, y = 7,
            solid = true, interactive = false, staticLabel = true, label = "阿曼达"},
        {id = "isobel", art = "church/isobel", x = 30, y = 7,
            solid = true, interactive = false, staticLabel = true, label = "伊索贝尔"},
    }
end

local function updateChurchStoryObject(scene, mapData, story, playerPosition)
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

local function sceneSignature(story)
    return StoryPrologue.sceneSignature(story)
end

local function layoutSignature(story)
    return StoryPrologue.layoutSignature(story)
end

function AreaTransitions.install(game)
    function game:_getAreaTerrain()
        local terrain = Terrain.get(self.world)
        if terrain then return terrain end
        local renderer = self:getSystem("MapRenderer")
        if renderer then return Terrain.set(self.world, renderer.terrain) end
    end

    function game:_loadAreaMap(renderer, area, mapData, state, ground)
        local rows = copyMapData(mapData)
        local sceneGround = ground or (state and state.scene and state.scene.ground)
        renderer:loadMap(rows, area, sceneGround)
        renderer.savedMapData = rows
        if state then
            renderer.treeVariantMap = copyTable(state.treeVariantMap or renderer.treeVariantMap)
            renderer.grassVariantMap = copyTable(state.grassVariantMap or renderer.grassVariantMap)
            renderer.bushVariantMap = copyTable(state.bushVariantMap or renderer.bushVariantMap)
        end
        local terrain = Terrain.set(self.world, renderer.terrain)
        self.churchEntrancePos = terrain.entrancePos
        self.villageEntrancePos = terrain.villageEntrancePos
        return terrain
    end

    function game:_buildOverworldScene()
        if not self.story then return nil end
        local sceneState = {}
        for key, value in pairs(self.story) do
            if key ~= "neutralUnits" then sceneState[key] = value end
        end
        local scene = Overworld.build(sceneState)
        self.story.overworldSeed = sceneState.overworldSeed
        if type(scene) ~= "table" or type(scene.mapData) ~= "table"
            or #scene.mapData == 0 or type(scene.objects) ~= "table" then
            return nil
        end
        StoryNeutralUnits.decorateScene(scene, self.story)
        return scene
    end

    function game:_findOverworldLanding(mapData, scene, state, preferred, playerId, includeLive, area)
        local occupancy = state
        if includeLive and self.world then
            occupancy = {entities = {}}
            local storage = self.world:getEntities()
            for _, result in ipairs(self.world:query({"Position"})) do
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

    function game:_activateOverworld(scene, playerId, state, position)
        local renderer = self:getSystem("MapRenderer")
        if not renderer or not playerId then return false end
        local mapData = state and state.mapData or scene.mapData
        if type(mapData) ~= "table" or #mapData == 0 then return false end
        local preferred = position or (self.overworldSpawns and self.overworldSpawns[self.story.area])
            or (scene.spawns and scene.spawns[self.story.area]) or scene.spawn
        local landingArea = position and Overworld.areaAt(position.x, position.y) or self.story.area
        local safe = self:_findOverworldLanding(mapData, scene, state, preferred, playerId, false, landingArea)
        if not safe then return false end

        self:_loadAreaMap(renderer, "overworld", mapData, state, scene.ground)
        self.currentMapType = "overworld"
        self.storyScene = scene
        self.overworldSpawns = copyTable(scene.spawns or self.overworldSpawns or {})
        self.bossSpawn = nil
        self.lastEnemySpawns = copyTable(scene.enemies or {})
        if state then
            self:_restoreAreaEntities(state)
            RunSetup.spawnStoryObjects(self.world, scene.objects)
        else
            RunSetup.spawnStoryObjects(self.world, scene.objects)
            RunSetup.spawnStoryActors(self.prototypes, scene.enemies)
            self.initialItemSpawnCount = self:spawnGroundItems(scene.items)
            self:_remapAreaBuffSources(nil)
        end
        self.storyAreaStates.overworld = nil
        self:_finishAreaTransition(playerId, safe, state)
        self._storySceneSignature = nil
        return true
    end

    function game:_restoreAreaFog(explored, viewRange)
        local fog = self:getSystem("FogOfWar")
        if not fog then return end
        local terrain = Terrain.get(self.world)
        fog:loadMap(terrain.width, terrain.height)
        if explored then fog.explored = copyTable(explored) end
        fog.viewRange = viewRange or fog.viewRange
        fog:update(self.world, 0)
    end

    function game:_finishAreaTransition(playerId, position, state)
        self.world:setComponent(playerId, "Position", copyTable(position))
        self:_clearTransitionTransients()
        self:_resetPositionTween(playerId, position)
        local viewRange = state and state.fogViewRange
        if self.currentMapType == "thorsby" then
            local terrain = Terrain.get(self.world)
            viewRange = math.max(terrain.width, terrain.height)
        elseif self.currentMapType == "church" then
            local terrain = Terrain.get(self.world)
            viewRange = terrain and math.max(terrain.width, terrain.height) or viewRange
        elseif RothenforstInteriors.isInterior(self.currentMapType) then
            local terrain = Terrain.get(self.world)
            viewRange = terrain and (math.max(terrain.width, terrain.height) + 2) or viewRange
        end
        self:_restoreAreaFog(state and state.explored, viewRange)
        self:updateVisibleBoss()
    end

    function game:_findForestReturn(terrain, entrance, playerId)
        return ForestPassage.findReturnTile(terrain.mapData, entrance,
            function(x, y) return tileHasBlocker(self.world, playerId, x, y) end)
    end

    function game:spawnVillageNpcs()
        local units = 3 / Viewport.WORLD_SCALE
        for _, npc in ipairs(Thorsby.npcs) do
            self.world:spawn({
                Position = {x = npc.x, y = npc.y},
                Solid = {},
                Renderable = {
                    sprite = "assets/thorsby/npcs/" .. npc.sprite .. ".png",
                    drawWidth = 32 * units,
                    drawHeight = 32 * units,
                    inkWidth = npc.inkW * units,
                    inkHeight = npc.inkH * units,
                },
                Npc = {id = npc.id, name = npc.name, title = npc.title},
            })
        end
    end

    function game:_enterForestPassage(area)
        local playerId = self:getPlayerId()
        local renderer = self:getSystem("MapRenderer")
        local terrain = self:_getAreaTerrain()
        if not playerId or not renderer or not terrain then return false end
        local village = area == "thorsby"
        local entrance = terrain.entrancePos or self.churchEntrancePos
        if village then entrance = terrain.villageEntrancePos or self.villageEntrancePos end
        if not entrance then return false end
        local returnPosition = self:_findForestReturn(terrain, entrance, playerId)
        if not returnPosition then
            if village then self._blockedVillageEntry = true else self._blockedChurchEntry = true end
            return false
        end
        local mapData = MapGenerator.generateMap(
            area, village and Thorsby.width or 30, village and Thorsby.height or 32)
        local position = passageSpawn(area, mapData)
        if not position or not self:_captureArea(returnPosition) then return false end
        self:_loadAreaMap(renderer, area, mapData)
        self.currentMapType = area
        self.bossSpawn = nil
        if village then self:spawnVillageNpcs() end
        self:_finishAreaTransition(playerId, position)
        return true
    end

    function game:_returnFromForestPassage()
        local state = self.storyAreaStates.forest
        local playerId = self:getPlayerId()
        local renderer = self:getSystem("MapRenderer")
        if not state or not state.entryPos or not playerId or not renderer then return false end
        if self.currentMapType == "thorsby" then self:_removeAreaEntities(playerId) end
        self:_loadAreaMap(renderer, "forest", state.mapData, state)
        self.currentMapType = "forest"
        self:_restoreAreaEntities(state)
        if state.scene then RunSetup.spawnStoryObjects(self.world, state.scene.objects) end
        self:_finishAreaTransition(playerId, state.entryPos, state)
        if not self.story then self.storyAreaStates.forest = nil end
        return true
    end

    function game:loadChurchMap()
        if self.currentMapType ~= "forest" then return false end
        if self.story then
            local arrived = self:arriveStoryArea("church")
            self._blockedChurchEntry = not arrived
            return arrived
        end
        return self:_enterForestPassage("church")
    end

    function game:returnFromChurch()
        if self.currentMapType ~= "church" then return false end
        if self.story then
            local arrived = self:arriveStoryArea("forest")
            self._blockedChurchEntry = false
            return arrived
        end
        return self:_returnFromForestPassage()
    end

    function game:loadVillageMap()
        if self.currentMapType ~= "forest" then return false end
        return self:_enterForestPassage("thorsby")
    end

    function game:returnFromVillage()
        if self.currentMapType ~= "thorsby" then return false end
        return self:_returnFromForestPassage()
    end

    function game:_buildStoryArea(area)
        local state = self.storyAreaStates and self.storyAreaStates[area]
        if area == "overworld" then
            local scene = self:_buildOverworldScene()
            if not scene then return nil, "Overworld scene builder returned invalid data" end
            if state and state.mapData then scene.mapData = copyMapData(state.mapData) end
            return scene, nil, state
        end
        if RothenforstInteriors.isInterior(area) then
            local scene = RothenforstInteriors.buildScene(area)
            if not scene then return nil, "Unknown interior: " .. tostring(area) end
            return scene, nil, state
        end
        if area == "village" or area == "convoy" then
            local view = copyTable(self.story)
            view.area = area
            local scene = StoryScenes.build(view)
            StoryNeutralUnits.decorateScene(scene, self.story)
            return scene, nil, state
        end
        local areaDefinition = Content.get().areas[area]
        if areaDefinition and areaDefinition.buildScene and not (state and state.scene) then
            local view = copyTable(self.story)
            view.area = area
            local scene = StoryScenes.build(view)
            StoryNeutralUnits.decorateScene(scene, self.story)
            return scene, nil, state
        end
        if state and state.scene and area ~= "church" then
            local scene = copyTable(state.scene)
            scene.mapData = copyMapData(state.mapData or scene.mapData)
            return scene, nil, state
        end
        if area == "forest" then
            local candidate, reason = self:generateForestCandidate()
            if not candidate then return nil, reason end
            return {
                mapData = candidate.mapData,
                spawn = {x = candidate.playerX, y = candidate.playerY},
                objects = {},
                enemies = candidate.enemySpawns or {},
                items = candidate.itemSpawns or {},
                entrance = candidate.entrance,
                villageEntrance = candidate.villageEntrance,
                bossSpawn = copyTable(candidate.bossSpawn),
            }, candidate, nil
        end
        if area == "church" then
            local mapData = state and copyMapData(state.mapData)
                or MapGenerator.generateMap("church", 30, 32)
            local spawn = passageSpawn(area, mapData)
            local scene = {mapData = mapData, spawn = spawn, objects = churchStoryObjects(), enemies = {}}
            updateChurchStoryObject(scene, mapData, self.story, spawn)
            return scene, nil, state
        end
        return nil, "Unknown story area: " .. tostring(area)
    end

    function game:refreshStoryScene(force)
        if not self.story or not self.world then return false end
        local signature = sceneSignature(self.story) .. "|map=" .. tostring(self.currentMapType)
        if not force and self._storySceneSignature == signature then return false end
        local area = self.currentMapType
        if area ~= "overworld" and area ~= "village" and area ~= "convoy"
            and area ~= "forest" and area ~= "church"
            and not RothenforstInteriors.isInterior(area)
            and not Content.get().areas[area] then
            return false
        end
        local scene, reason = self:_buildStoryArea(area)
        if not scene then
            if reason then print("故事场景更新失败: " .. tostring(reason)) end
            return false
        end
        local state = self.storyAreaStates[area]
        local mapData = scene.mapData or (state and state.mapData)
        if not mapData then return false end
        local renderer = self:getSystem("MapRenderer")
        if renderer then
            local oldMap = renderer.savedMapData
            local changed = not oldMap or #oldMap ~= #mapData
            if not changed then
                for y, row in ipairs(mapData) do
                    if oldMap[y] ~= row then changed = true; break end
                end
            end
            if changed then
                local fog = self:getSystem("FogOfWar")
                self:_loadAreaMap(renderer, area, mapData, state, scene.ground)
                self:_restoreAreaFog(fog and fog.explored)
            end
        end
        for _, result in ipairs(self.world:query({"StoryObject"})) do
            self.world:despawn(result.id, "story_scene_refresh")
        end
        self.world:processDespawns()
        RunSetup.spawnStoryObjects(self.world, scene.objects)
        scene.mapData = copyMapData(mapData)
        self.storyScene = scene
        if state then
            state.scene = copyTable(scene)
            state.mapData = copyMapData(mapData)
        end
        self._storySceneSignature = signature
        self:updateStoryFocus()
        return true
    end

    function game:_arriveOverworldArea(area, options)
        local playerId = self:getPlayerId()
        local renderer = self:getSystem("MapRenderer")
        if not self.story or not playerId or not renderer then return false, "地图系统不可用" end
        local returning = self.currentMapType ~= "overworld"
        local state = self.storyAreaStates.overworld
        if returning and not state then return false, "连续世界快照不可用" end
        local scene = self:_buildOverworldScene()
        if not scene then return false, "连续世界场景不可用" end
        local mapData = state and state.mapData or renderer.savedMapData or scene.mapData
        scene.mapData = copyMapData(mapData)
        options = options or {}
        local preferred = options.spawn
            or (self.overworldSpawns and self.overworldSpawns[area])
            or (scene.spawns and scene.spawns[area]) or scene.spawn
        local safe = self:_findOverworldLanding(mapData, scene, state, preferred, playerId, not returning, area)
        if not safe then return false, "目标地点没有安全落脚处" end

        local priorStory = copyTable(self.story)
        if self.story.arrive then
            if self.story:arrive(area) == false then
                self.story = priorStory
                return false, "故事状态拒绝前往该地点"
            end
        elseif self.story.walkInto then
            if self.story:walkInto(area) == false then
                self.story = priorStory
                return false, "故事状态拒绝前往该地点"
            end
        else
            return false, "故事状态不支持区域到达"
        end
        scene = self:_buildOverworldScene()
        if not scene then
            self.story = priorStory
            return false, "故事状态更新后连续世界不可用"
        end
        scene.mapData = copyMapData(mapData)
        safe = self:_findOverworldLanding(mapData, scene, state, preferred, playerId, not returning, area)
        if not safe then
            self.story = priorStory
            return false, "故事状态更新后没有安全落脚处"
        end
        if returning then
            if not self:_captureArea() then
                self.story = priorStory
                return false, "当前地点地图不可用"
            end
            state = self.storyAreaStates.overworld
            if not self:_activateOverworld(scene, playerId, state, safe) then
                self.story = priorStory
                return false, "无法恢复连续世界"
            end
        else
            local fog = self:getSystem("FogOfWar")
            local fogState = fog and {
                explored = copyTable(fog.explored),
                fogViewRange = fog.viewRange,
            } or nil
            self.storyScene = scene
            for _, result in ipairs(self.world:query({"StoryObject"})) do
                self.world:despawn(result.id, "overworld_story_refresh")
            end
            self.world:processDespawns()
            RunSetup.spawnStoryObjects(self.world, scene.objects)
            self:_finishAreaTransition(playerId, safe, fogState)
        end
        self._storySceneSignature = sceneSignature(self.story) .. "|map=overworld"
        self:updateStoryFocus()
        self:playStoryCue("depart")
        return true
    end

    function game:arriveStoryArea(area, options)
        local playerId = self:getPlayerId()
        if not self.story or not playerId then return false, "玩家尚未出发" end
        if type(area) ~= "string" or area == self.currentMapType then return false, "目标地点无效" end
        local renderer = self:getSystem("MapRenderer")
        if not renderer then return false, "地图系统不可用" end
        if Overworld.index[area] ~= nil then return self:_arriveOverworldArea(area, options) end
        options = options or {}
        local scene, generated, state = self:_buildStoryArea(area)
        if not scene then return false, generated end
        state = state or self.storyAreaStates[area]
        local mapData = state and state.mapData or scene.mapData
        if not mapData then return false, "目标地点地图不可用" end
        scene.mapData = copyMapData(mapData)
        local preferred = options.spawn or (state and state.entryPos) or scene.spawn
        local safe = StoryAreas.findSafePosition(area, mapData, scene, state, preferred)
        if not safe then return false, "目标地点没有安全落脚处" end

        local priorStory = copyTable(self.story)
        local returnPosition
        if area == "church" and self.currentMapType == "forest" then
            local terrain = self:_getAreaTerrain()
            returnPosition = terrain and self:_findForestReturn(
                terrain, terrain.entrancePos or self.churchEntrancePos, playerId)
            if not returnPosition then return false, "森林教堂入口旁没有安全返回格" end
        end
        if self.story.arrive and self.story:arrive(area) == false then
            self.story = priorStory
            return false, "故事状态拒绝前往该地点"
        end
        if area == "village" or area == "convoy" then
            local arrivedScene = self:_buildStoryArea(area)
            if arrivedScene then scene, mapData = arrivedScene, arrivedScene.mapData end
        elseif area == "church" then
            updateChurchStoryObject(scene, mapData, self.story, safe)
        end
        safe = StoryAreas.findSafePosition(area, mapData, scene, state, safe)
        if not safe then
            self.story = priorStory
            return false, "故事状态更新后没有安全落脚处"
        end
        if not self:_captureArea(returnPosition) then
            self.story = priorStory
            return false, "当前地点地图不可用"
        end

        self:_loadAreaMap(renderer, area, mapData, state)
        self.currentMapType = area
        self.storyScene = scene
        self.bossSpawn = nil
        self.lastEnemySpawns = copyTable(scene.enemies or {})
        if state then
            self:_restoreAreaEntities(state)
            RunSetup.spawnStoryObjects(self.world, scene.objects)
        else
            RunSetup.spawnStoryObjects(self.world, scene.objects)
            RunSetup.spawnStoryActors(self.prototypes, scene.enemies)
            RunSetup.spawnStoryTraps(self.world, scene.traps)
            if generated then RunSetup.spawnForestSnare(self.world, generated.snare) end
            if scene.bossSpawn then
                local bossType = scene.bossSpawn.type or scene.bossSpawn.prototypeId
                if type(bossType) ~= "string" or bossType == "" then
                    return false, "首领场景缺少角色原型"
                end
                local bossId = self.prototypes:spawn(bossType, {
                    Position = {x = scene.bossSpawn.x, y = scene.bossSpawn.y},
                })
                if not bossId then return false, "首领无法生成" end
                self.bossSpawn = copyTable(scene.bossSpawn)
                self.bossSpawn.entity, self.bossSpawn.entityId = bossId, bossId
            end
            self.initialItemSpawnCount = self:spawnGroundItems(scene.items)
            self:_remapAreaBuffSources(nil)
        end
        local areaState = state or {entryPos = copyTable(safe), entities = {}, entityIds = {}}
        areaState.scene = copyTable(scene)
        areaState.mapData = copyMapData(mapData)
        self.storyAreaStates[area] = areaState
        local playerPosition = safe
        if tileHasBlocker(self.world, playerId, safe.x, safe.y) then
            playerPosition = StoryAreas.findSafePosition(area, mapData, scene, areaState, safe)
        end
        if not playerPosition then return false, "目标地点落脚格已被占用" end
        self:_finishAreaTransition(playerId, playerPosition, state)
        self._storySceneSignature = sceneSignature(self.story) .. "|map=" .. tostring(area)
        self:updateStoryFocus()
        self:playStoryCue("depart")
        if area == "forest" and generated then
            self.events:emit("BossHint", {
                entity = self.bossSpawn.entity,
                direction = self.bossSpawn.direction,
            })
        end
        return true
    end

    function game:updateOverworldPosition()
        if not self.story or self.currentMapType ~= "overworld" then return false end
        StoryNeutralUnits.sync(self)
        local playerId = self:getPlayerId()
        local position = playerId and self.world:getComponent(playerId, "Position")
        if not position then return false end
        local area = Overworld.areaAt(position.x, position.y)
        if area and area ~= self.story.area and self.story.walkInto then
            local oldLayout = layoutSignature(self.story)
            if self.story:walkInto(area) then
                if oldLayout ~= layoutSignature(self.story) then
                    self:refreshStoryScene()
                else
                    self._storySceneSignature = sceneSignature(self.story) .. "|map=overworld"
                end
                self:updateStoryFocus()
            end
        end
        if self.story.francisMet or self.story.panel or self:_hasNearbyCombatThreat(position) then
            return area ~= nil
        end
        local francis
        for _, object in ipairs(self.storyScene and self.storyScene.objects or {}) do
            if object.id == "francis" then francis = object; break end
        end
        if not francis or not francis.interactive or StoryNeutralUnits.isHostile(self.story, francis.id)
            or math.max(math.abs(position.x - francis.x), math.abs(position.y - francis.y)) > 1 then
            return area ~= nil
        end
        if self.inputSystem then
            self.inputSystem:cancelAim()
            self.inputSystem:stopAutoMove("francis_encounter")
        end
        self.pendingStoryInteraction = nil
        local tween = self.world:getComponent(playerId, "PositionTween")
        if tween and tween.active then return true end
        self:interactStoryObject("francis")
        return true
    end
end

function AreaTransitions.update(game)
    if not game.world then return end
    if RuntimeInput.isGameplayAllowed(game) and game.currentMapType == "overworld" then
        game:updateOverworldPosition()
    end
    if not RuntimeInput.isGameplayAllowed(game) then return end
    local terrain = game:_getAreaTerrain()
    local players = game.world:query({"Player", "Position"})
    if #players == 0 or not terrain then return end
    local position = players[1].components.Position
    if game.currentMapType == "forest" then
        if terrain.entrancePos and position.x == terrain.entrancePos.x and position.y == terrain.entrancePos.y then
            if not game._blockedChurchEntry then game:loadChurchMap() end
        else
            game._blockedChurchEntry = false
        end
        if terrain.villageEntrancePos and position.x == terrain.villageEntrancePos.x
            and position.y == terrain.villageEntrancePos.y then
            if not game._blockedVillageEntry then game:loadVillageMap() end
        else
            game._blockedVillageEntry = false
        end
    elseif terrain:isExitTile(position.x, position.y) then
        if game.currentMapType == "church" then game:returnFromChurch()
        elseif game.currentMapType == "thorsby" then game:returnFromVillage() end
    elseif RothenforstInteriors.isInterior(game.currentMapType) then
        game:updateInteriorDoorway(terrain, position)
    end
end

return AreaTransitions
