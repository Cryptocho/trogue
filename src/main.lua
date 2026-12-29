-- Trogue ECS Demo - Main Entry Point
local ECS = require("src.core.ecs")
local EventBusModule = require("src.core.events")
local PrototypeManagerModule = require("src.utils.prototype")
local RuleEngineModule = require("src.core.rule_engine")
local MapRenderer = require("src.systems.map_renderer")
local RenderSystem = require("src.systems.render")
local MapGenerator = require("src.utils.map_generator")
local InventoryUI = require("src.systems.inventory_ui")
local BossPlacement = require("src.core.boss_placement")
local ForestPassage = require("src.core.forest_passage")
local tileHasBlocker = require("src.core.occupancy").tileHasBlocker
local Terrain = require("src.core.terrain")
local Content = require("src.core.content")
local RunSystems = require("src.core.run_systems")
local Progression = require("src.core.progression")
local Recovery = require("src.systems.recovery")
local CombatFeedback = require("src.systems.combat_feedback")
local RunLifecycle = require("src.core.run_lifecycle")
local GameHUD = require("src.ui.game_hud")
local CharacterModal = require("src.ui.character_modal")
local Thorsby = require("src.data.thorsby")

-- Load configuration
local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Viewport = require("src.ui.viewport")
local RuntimeSmoke
local Layout2K = require("src.ui.layout_2k")
local Skin = require("src.ui.skin")
local StoryAreas = require("src.core.story_areas")
local StoryControls = require("src.core.story_controls")
local RothenforstInteriors = require("src.story.rothenforst_interiors")
local ShopUI = require("src.ui.shop_ui")
local StoryPrologue, StoryScenes, Overworld, StoryAudio, StoryView, StoryArt, StoryCutscene, IntroCutscene, StoryNeutralUnits
local spawnStoryObjects, spawnStoryActors, setStoryPlayerEnergy

local function loadStoryModules()
    StoryPrologue = StoryPrologue or require("src.story.prologue")
    StoryScenes = StoryScenes or require("src.story.scenes")
    Overworld = Overworld or require("src.story.overworld")
    StoryNeutralUnits = StoryNeutralUnits or require("src.story.neutral_units")
    StoryAudio = StoryAudio or require("src.story.audio")
    StoryView = StoryView or require("src.ui.story_view")
    StoryArt = StoryArt or require("src.ui.story_art")
    StoryCutscene = StoryCutscene or require("src.ui.story_cutscene")
    IntroCutscene = IntroCutscene or require("src.story.intro_cutscene")
end

local FOREST_ITEM_TYPES = {
    "weapon_shortsword",
    "weapon_battle_axe",
    "equipment_leather_armor",
    "equipment_iron_helmet",
    "consumable_bandage",
    "consumable_health_potion",
    "consumable_energy_potion",
}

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

local function hasCommandLineFlag(flag, args)
    local function contains(source)
        if type(source) ~= "table" then return false end
        for _, value in pairs(source) do
            if value == flag then return true end
        end
        return false
    end
    return contains(args) or contains(arg)
end

local function validateNativeDisplayMode(smokeMode)
    if not smokeMode then return true end
    local width, height, flags = love.window.getMode()
    local drawableWidth, drawableHeight = love.graphics.getDimensions()
    if width ~= Viewport.WIDTH or height ~= Viewport.HEIGHT
        or drawableWidth ~= Viewport.WIDTH or drawableHeight ~= Viewport.HEIGHT then
        io.stderr:write(string.format(
            "隔离测试失败：需要 %d×%d 画布；当前窗口=%dx%d，绘图区域=%dx%d。\n",
            Viewport.WIDTH, Viewport.HEIGHT, width, height, drawableWidth, drawableHeight
        ))
    elseif type(flags) ~= "table" or not (flags.fullscreen and flags.fullscreentype == "desktop"
        and flags.resizable == false) then
        io.stderr:write(string.format(
            "隔离测试失败：需要无边框全屏；全屏=%s，类型=%s，可调整大小=%s。\n",
            tostring(flags and flags.fullscreen), tostring(flags and flags.fullscreentype),
            tostring(flags and flags.resizable)
        ))
    else
        return true
    end
    love.event.quit(1)
    return false
end

local function isWorldPointerBlocked(x, y)
    -- Inspect, objective and log are passive readouts, not input surfaces.
    -- In particular, moving off a target dismisses inspect in the same draw.
    return Layout2K.inside(Layout2K.CONSOLE, x, y)
end

local RUN_STATE_FIELDS = {
    "world", "events", "prototypes", "turnSystem", "inputSystem", "ruleEngine",
    "progression", "recovery", "combatFeedback", "weaponSystem", "selectedAbility",
    "inventoryVisible", "gameState", "runId", "enemiesKilled", "bossDefeated",
    "shopSession", "interiorReturn",
    "levelReached", "turnCount", "runSummary", "bossSpawn", "visibleBoss",
    "bossSighted", "currentMapType", "churchEntrancePos",
    "lastEnemySpawns", "initialItemSpawnCount",
    "lastCameraX", "lastCameraY", "lastWorldScale", "lastWorldWidth", "lastWorldHeight", "playerId",
    "hoveredTile", "hoveredEntity", "_blockedChurchEntry", "_blockedVillageEntry",
    "_blockedInteriorExit",
    "_storyAbilityStarts",
    "villageEntrancePos", "story", "storyScene",
    "overworldSpawns",
    "storyAreaStates", "storyClock", "storyIntro", "storyAction", "storyFocus",
    "pendingStoryInteraction", "storyVictoryUntil", "storyRunStarted", "_storySceneSignature",
}

local game = {
    world = nil,
    events = nil,
    prototypes = nil,
    turnSystem = nil,
    inputSystem = nil,
    ruleEngine = nil,
    progression = nil,
    recovery = nil,
    combatFeedback = nil,
    gameHUD = nil,
    characterModal = nil,
    runLifecycle = nil,
    selectedAbility = nil,
    inventoryVisible = false,
    shopSession = nil,
    interiorReturn = nil,
    hoveredTile = nil,
    hoveredEntity = nil,
    gameState = "playing",
    runId = 0,
    enemiesKilled = 0,
    levelReached = 1,
    turnCount = 1,
    runSummary = nil,
    bossDefeated = false,
    bossSpawn = nil,
    visibleBoss = nil,
    bossSighted = false,
    -- Map switching state
    currentMapType = "forest",
    churchEntrancePos = {x = 25, y = 25},
    villageEntrancePos = nil,
    lastEnemySpawns = nil,
    forestItemTypes = FOREST_ITEM_TYPES,
    initialItemSpawnCount = 0,
    smokeMode = false,
    runtimeSmoke = nil,
    lastWorldScale = nil,
    lastWorldWidth = nil,
    lastWorldHeight = nil,
    story = nil,
    storyScene = nil,
    storyAreaStates = {},
    overworldSpawns = nil,
    storyClock = 0,
    storyIntro = nil,
    storyAction = nil,
    storyFocus = nil,
    pendingStoryInteraction = nil,
    storyVictoryUntil = nil,
    storyRunStarted = false,
    _storySceneSignature = nil,
}

StoryControls.attach(game)
StoryAreas.attach(game, copyTable, copyMapData)

function game:spawnGroundItems(itemSpawns)
    local count = 0
    for _, spawn in ipairs(itemSpawns or {}) do
        if spawn.itemId and spawn.x and spawn.y then
            self.world:spawn({
                Position = {x = spawn.x, y = spawn.y},
                InventoryItem = {itemId = spawn.itemId, quantity = spawn.quantity or 1},
                Renderable = {tileIndex = 9},
            })
            count = count + 1
        end
    end
    return count
end

function game:_resetPositionTween(entityId, position)
    local tween = self.world:getComponent(entityId, "PositionTween")
    if not tween then return end
    tween.active = false
    tween.startX = position.x
    tween.startY = position.y
    tween.targetX = position.x
    tween.targetY = position.y
    tween.visualX = position.x
    tween.visualY = position.y
    tween.clock = 0
end

function game:cancelWorldInput()
    if self.inputSystem then
        self.inputSystem:cancelAim()
        self.inputSystem:stopAutoMove()
        self.inputSystem:flushKeyBuffer()
    end
    self.pendingStoryInteraction = nil
    self.selectedAbility = nil
    self.hoveredTile = nil
    self.hoveredEntity = nil
end

function game:_clearTransitionTransients()
    self:cancelWorldInput()
    if self.combatFeedback and self.combatFeedback.clearLabels then
        self.combatFeedback:clearLabels()
    end
    self.inventoryVisible = false
    self.shopSession = nil
    self._blockedChurchEntry = false
    self._blockedVillageEntry = false
    self._blockedInteriorExit = false
    self._down_p = false
    self._down_tab = false
    self._down_i = false
    self.lastCameraX = nil
    self.lastCameraY = nil
    self.lastWorldScale = nil
    self.lastWorldWidth = nil
    self.lastWorldHeight = nil
    if self.inputSystem then
        local input = self.inputSystem
        input.pendingClickTarget = nil
        input.showInventoryUI = false
        input:clearRenderedCamera()
    end
    if self.characterModal then self.characterModal:reset() end
    InventoryUI:resetCursor()
end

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
    if not Overworld then loadStoryModules() end
    if not Overworld or type(Overworld.build) ~= "function" then return nil end
    local scene = Overworld.build(self.story)
    if type(scene) ~= "table" or type(scene.mapData) ~= "table"
        or #scene.mapData == 0 or type(scene.objects) ~= "table" then
        return nil
    end
    if StoryNeutralUnits then StoryNeutralUnits.decorateScene(scene, self.story) end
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

-- Activate or restore the one continuous physical overworld. Logical story
-- areas only change the map label; this is the only place that loads its map.
function game:_activateOverworld(scene, playerId, state, position)
    local renderer = self:getSystem("MapRenderer")
    if not renderer or not playerId then return false end
    local mapData = state and state.mapData or scene.mapData
    if type(mapData) ~= "table" or #mapData == 0 then return false end
    local preferred = position or (self.overworldSpawns and self.overworldSpawns[self.story.area])
        or (scene.spawns and scene.spawns[self.story.area]) or scene.spawn
    local landingArea = position and Overworld.areaAt(position.x, position.y) or self.story.area
    local safe = self:_findOverworldLanding(
        mapData, scene, state, preferred, playerId, false, landingArea)
    if not safe then return false end

    self:_loadAreaMap(renderer, "overworld", mapData, state, scene.ground)
    self.currentMapType = "overworld"
    self.storyScene = scene
    self.overworldSpawns = copyTable(scene.spawns or self.overworldSpawns or {})
    self.bossSpawn = nil
    self.lastEnemySpawns = copyTable(scene.enemies or {})
    if state then
        self:_restoreAreaEntities(state)
        spawnStoryObjects(self.world, scene.objects)
    else
        spawnStoryObjects(self.world, scene.objects)
        spawnStoryActors(self.prototypes, scene.enemies)
        self.initialItemSpawnCount = self:spawnGroundItems(scene.items)
        self:_remapAreaBuffSources(nil)
    end
    self.storyAreaStates.overworld = nil
    self:_finishAreaTransition(playerId, safe, state)
    self._storySceneSignature = nil
    return true
end

local function findOakDoor(scene)
    for _, object in ipairs(scene and scene.objects or {}) do
        if object.id == "oak_hidden_door" then return object end
    end
    return nil
end

function game:_restoreAreaFog(explored, viewRange)
    local fog = self:getSystem("FogOfWar")
    if fog then
        local terrain = Terrain.get(self.world)
        fog:loadMap(terrain.width, terrain.height)
        if explored then fog.explored = copyTable(explored) end
        fog.viewRange = viewRange or fog.viewRange
        self:_updateFogConcealment(fog)
        fog:update(self.world, 0)
    end
end

function game:_updateFogConcealment(fog)
    if self.currentMapType == "oak_hollow" and self.story
        and not self.story.oakDoorOpened then
        local door = findOakDoor(self.storyScene)
        local doorY = door and door.y or 14
        fog:setConcealedRect({x1 = 1, y1 = 1, x2 = fog.width, y2 = doorY - 1})
    else
        fog:clearConcealedRect()
    end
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
        -- The church is one authored interior; keep its whole nave and
        -- sanctuary revealed as the camera moves instead of a 15x15 peephole.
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
    -- Reserve a landing while the live spatial index can still check blockers.
    return ForestPassage.findReturnTile(terrain.mapData, entrance,
        function(x, y) return tileHasBlocker(self.world, playerId, x, y) end)
end

local function passageSpawn(area, mapData)
    local terrain = Terrain.create(mapData, area)
    if not terrain then return nil end
    local exit = terrain.exitPos
    if exit then return {x = exit.x, y = exit.y - 1} end
    if area == "church" then return {x = 15, y = 28} end
end

function game:failRuntimeSmoke(message)
    if self.runtimeSmokeFailed then return end
    self.runtimeSmokeFailed = true
    print("Runtime smoke failed: " .. tostring(message))
    love.event.quit(1)
end

local function forestSnarePosition(mapData, spawnX, spawnY, entrance, boss, occupied)
    local reserved = {[boss.x .. "," .. boss.y] = true}
    for _, spawn in ipairs(occupied) do reserved[spawn.x .. "," .. spawn.y] = true end
    local function open(x, y)
        return mapData[y] and x >= 1 and mapData[y]:sub(x, x) == "." and not reserved[x .. "," .. y]
    end
    local function hasBypass(x, y)
        for _, dx in ipairs({-1, 1}) do
            for _, dy in ipairs({-1, 1}) do
                if open(x + dx, y) and open(x, y + dy) and open(x + dx, y + dy) then return true end
            end
        end
        return false
    end
    for radius = 3, 8 do
        for y = spawnY - radius, spawnY + radius do
            for x = spawnX - radius, spawnX + radius do
                if Coordinates.chebyshevDistance(spawnX, spawnY, x, y) == radius
                    and Coordinates.chebyshevDistance(entrance.x, entrance.y, x, y) > 2
                    and open(x, y) and hasBypass(x, y)
                    and Coordinates.hasLineOfSight(spawnX, spawnY, x, y, function(px, py)
                        local row = mapData[py]
                        return not row or px < 1 or px > #row or row:sub(px, px):find("[#%^+]") ~= nil
                    end) then
                    return {x = x, y = y}
                end
            end
        end
    end
end

local function spawnForestSnare(world, position)
    if position then world:spawn({Position = copyTable(position), Trap = {damage = 8}}) end
end

local function spawnStoryTraps(world, traps)
    for _, trap in ipairs(traps or {}) do
        world:spawn({
            Position = {x = trap.x, y = trap.y},
            Trap = {
                damage = trap.damage or 12, hidden = true, detected = false, art = "oak_trap",
            },
        })
    end
end

function game:generateForestCandidate()
    local FOREST_GENERATION_ATTEMPTS = 5
    local lastReason = "unknown generation failure"
    local basePoissonSeed = self.smokeMode and 1337 or math.random(1, 2147000000)
    for attempt = 1, FOREST_GENERATION_ATTEMPTS do
        local mapData, enemySpawns, itemSpawns = MapGenerator.generateMap("forest", 60, 60, {
            treeMinDist = 2.24,
            densityThreshold = 0.5,
            fbmOctaves = 6,
            fbmPersistence = 0.5,
            fbmScale = 4.0,
            poissonMaxAttempts = 5,
            itemTypes = FOREST_ITEM_TYPES,
            poissonSeed = basePoissonSeed + attempt - 1,
        })

        local entrance = ForestPassage.placeEntrance(mapData, enemySpawns)
        if not entrance then
            lastReason = "generated forest has no safe church entrance"
        else
            local centerX, centerY = 30, 30
            local bestX, bestY, bestDist = nil, nil, math.huge
            for y = 1, 60 do
                for x = 1, 60 do
                    if mapData[y]:sub(x, x) == "." then
                        local distance = math.abs(x - centerX) + math.abs(y - centerY)
                        if distance < bestDist then
                            bestDist, bestX, bestY = distance, x, y
                        end
                    end
                end
            end
            local villageEntrance = bestX and ForestPassage.placeVillageEntrance(
                mapData, enemySpawns, entrance, {x = bestX, y = bestY}) or nil
            if not bestX then
                lastReason = "generated forest has no passable player spawn tile"
            elseif not villageEntrance then
                lastReason = "generated forest has no safe Thorsby entrance"
            else
                local occupiedPositions = {}
                for _, spawn in ipairs(enemySpawns or {}) do
                    occupiedPositions[#occupiedPositions + 1] = {x = spawn.x, y = spawn.y}
                end
                for _, spawn in ipairs(itemSpawns or {}) do
                    occupiedPositions[#occupiedPositions + 1] = {x = spawn.x, y = spawn.y}
                end
                local bossSpawn, bossReason = BossPlacement.select(
                    mapData, {x = bestX, y = bestY}, {occupiedPositions = occupiedPositions})
                if not bossSpawn then
                    -- Ground items do not block movement, so retain only actor blockers
                    -- before treating this map as invalid.
                    bossSpawn, bossReason = BossPlacement.select(
                        mapData, {x = bestX, y = bestY}, {occupiedPositions = enemySpawns or {}})
                end
                if bossSpawn then
                    return {
                        mapData = mapData,
                        enemySpawns = enemySpawns,
                        itemSpawns = itemSpawns,
                        entrance = entrance,
                        villageEntrance = villageEntrance,
                        playerX = bestX,
                        playerY = bestY,
                        bossSpawn = bossSpawn,
                        snare = forestSnarePosition(mapData, bestX, bestY, entrance, bossSpawn, occupiedPositions),
                    }
                end
                lastReason = "generated forest cannot place a reachable Mad Blue Wolf: "
                    .. tostring(bossReason)
            end
        end
    end
    return nil, string.format("Unable to generate a valid forest after %d attempts: %s",
        FOREST_GENERATION_ATTEMPTS, lastReason)
end

function game:initializeFreshRun()
    local previous = {}
    for _, field in ipairs(RUN_STATE_FIELDS) do previous[field] = self[field] end
    local nextRunId = (self.runId or 0) + 1

    loadStoryModules()
    if self.smokeMode then
        math.randomseed(4122026 + nextRunId)
    else
        math.randomseed(os.time() + nextRunId)
    end

    local story = StoryPrologue.create()
    local initialScene = StoryScenes.build(story)
    if type(initialScene) ~= "table" or type(initialScene.mapData) ~= "table"
        or #initialScene.mapData == 0 then
        return false, "Story scene builder did not provide a village map"
    end
    if StoryNeutralUnits then StoryNeutralUnits.decorateScene(initialScene, story) end

    self:_clearTransitionTransients()
    if self.storyAudio and self.storyAudio.stop then self.storyAudio:stop() end
    self.story = story
    self.storyScene = initialScene
    self.storyAreaStates = {}
    self.overworldSpawns = nil
    self.storyClock = 0
    self.storyIntro = IntroCutscene.new()
    self.storyAction = nil
    self.storyFocus = nil
    self.pendingStoryInteraction = nil
    self.storyVictoryUntil = nil
    self.storyRunStarted = false
    self._storySceneSignature = nil
    self.currentMapType = story.area or "village"
    self.churchEntrancePos = nil
    self.villageEntrancePos = nil
    self.lastEnemySpawns = nil
    self.initialItemSpawnCount = 0
    self.lastCameraX = nil
    self.lastCameraY = nil
    self.lastWorldScale = nil
    self.lastWorldWidth = nil
    self.lastWorldHeight = nil
    self.selectedAbility = nil
    self.inventoryVisible = false
    self.shopSession = nil
    self.interiorReturn = nil
    self.visibleBoss = nil
    self.bossSighted = false
    self.bossSpawn = nil
    self.bossDefeated = false
    self.enemiesKilled = 0
    self.levelReached = 1
    self.turnCount = 1
    self.runSummary = nil
    self.gameState = "playing"
    self.weaponSystem = nil
    self.turnSystem = nil
    self.inputSystem = nil
    self.progression = nil
    self.recovery = nil
    self.combatFeedback = nil
    self.playerId = nil

    self.world = ECS.createWorld()
    self.events = EventBusModule.createEventBus()
    self.world.eventBus = self.events
    self.prototypes = PrototypeManagerModule.createPrototypeManager(self.world)
    self.ruleEngine = RuleEngineModule.createRuleEngine(self.world, self.events)
    self.world.ruleEngine = self.ruleEngine
    if StoryNeutralUnits then StoryNeutralUnits.attach(self) end

    local candidate = {
        storyArea = self.currentMapType,
        scene = initialScene,
        mapData = initialScene.mapData,
        enemySpawns = initialScene.enemies or {},
        itemSpawns = initialScene.items or {},
        playerX = initialScene.spawn and initialScene.spawn.x or 20,
        playerY = initialScene.spawn and initialScene.spawn.y or 13,
    }
    local ok, initError = pcall(function()
        local content = Content.get()
        self.prototypes:load("src.data.prototypes.entities")
        RunSystems.installContent(self.ruleEngine, content)
        initGameWorld(nextRunId, candidate)
    end)
    if not ok then
        for _, field in ipairs(RUN_STATE_FIELDS) do self[field] = previous[field] end
        error(initError, 0)
    end

    self.runId = nextRunId
    self.gameState = "playing"
    return {
        world = self.world,
        events = self.events,
        turnSystem = self.turnSystem,
        playerId = self.playerId,
    }
end

function love.load(args)
    game.smokeMode = hasCommandLineFlag("--smoke", args)
    if not validateNativeDisplayMode(game.smokeMode) then return end
    love.graphics.setDefaultFilter("nearest", "nearest")

    loadStoryModules()
    game.gameHUD = GameHUD.create()
    game.characterModal = CharacterModal.create()
    if StoryAudio and StoryAudio.create then game.storyAudio = StoryAudio.create() end

    local runtime, reason = game:initializeFreshRun()
    if not runtime then error("Unable to initialize a fresh run: " .. tostring(reason)) end
    game.runLifecycle = RunLifecycle.createRunLifecycle(
        game,
        game.world,
        game.events,
        {
            playerId = runtime.playerId,
            initializeFreshRun = function(currentGame)
                return currentGame:initializeFreshRun()
            end,
        }
    )

    print("Game ready!")
    if game.smokeMode then
        RuntimeSmoke = require("src.runtime_smoke")
        local ok, message = pcall(RuntimeSmoke.start, game)
        if not ok then game:failRuntimeSmoke(message) end
    end
end

local function isGameplayAllowed()
    if game.gameState ~= "playing" then return false end
    if game.runLifecycle then
        return game.runLifecycle:isGameplayActionAllowed() == true
    end
    return true
end

local function storyOverlayBlocksWorld()
    return game.story ~= nil and (
        game.story.panel ~= nil
        or game.shopSession ~= nil
        or (game.storyIntro and game.storyIntro.phase == "dispatch")
        or game.storyAction ~= nil
        or game.story.phase == "departed"
    )
end

local function canWorldInput()
    if not isGameplayAllowed() or storyOverlayBlocksWorld() then return false end
    if game.inventoryVisible or (game.characterModal and game.characterModal:isOpen()) then return false end
    if game.turnSystem and not game.turnSystem:isInputAllowed() then return false end
    return true
end

function game:setInventoryVisible(visible)
    visible = visible == true
    if visible and not isGameplayAllowed() then return false end
    if visible and self.characterModal and self.characterModal:isOpen() then
        self.characterModal:close()
    end
    if visible then self:cancelWorldInput() end
    self.inventoryVisible = visible
    if self.inputSystem then self.inputSystem.showInventoryUI = visible end
    if not visible then InventoryUI:resetCursor() end
    return true
end

function game:openCharacterModal()
    if not isGameplayAllowed() or not self.characterModal then return false end
    if self.inventoryVisible then self:setInventoryVisible(false) end
    self:cancelWorldInput()
    return self.characterModal:open()
end

function game:updateVisibleBoss()
    local world = self.world
    local fogOfWar = world and world:getSystem("FogOfWar")
    if not world or not fogOfWar then
        self.visibleBoss = nil
        return nil
    end

    for _, result in ipairs(world:query({"Actor", "Position"})) do
        local actor = result.components.Actor
        local pos = result.components.Position
        local stats = result.components.Stats
        if actor and actor.isBoss and pos and
           (not stats or not stats.current or (stats.current.hp or 0) > 0) and
           fogOfWar:isVisible(pos.x, pos.y) then
            local name = actor.displayName or "The Mad Blue Wolf"
            self.visibleBoss = {
                id = result.id,
                entity = result.id,
                entityId = result.id,
                name = name,
            }
            if not self.bossSighted then
                self.bossSighted = true
                if self.events then
                    self.events:emit("BossSighted", {entity = result.id, name = name})
                end
            end
            return self.visibleBoss
        end
    end

    self.visibleBoss = nil
    return nil
end

function love.update(dt)
    dt = math.max(0, tonumber(dt) or 0)
    game.storyClock = (game.storyClock or 0) + dt
    if game.storyIntro and game.storyIntro.phase == "dispatch" then
        IntroCutscene.update(game, dt)
    elseif game.storyIntro and game.storyIntro.phase == "ready" then
        game.storyIntro.dialogueT = (game.storyIntro.dialogueT or 0) + dt
    end
    if game.storyAction then
        local action = game.storyAction
        action.elapsed = math.min(action.duration, action.elapsed + dt)
        if action.elapsed >= action.duration then
            if action.action == "pounce" and action.entity then
                local landing = game.world and game.world:getComponent(action.entity, "Position")
                if landing then game:_resetPositionTween(action.entity, landing) end
            elseif action.action == "oak_door_open" then
                game:finishOakDoorOpen(action)
            end
            game.storyAction = nil
        end
    end
    if game.storyAudio and game.storyAudio.update then
        game.storyAudio:update(game, dt)
    end

    -- Keep polling as a fallback for window managers that miss text input callbacks.
    if storyOverlayBlocksWorld() then
        game._down_tab, game._down_i, game._down_p = false, false, false
    else
        for _, key in ipairs({"tab", "i"}) do
            if love.keyboard.isDown(key) then
                if not game["_down_" .. key] then
                    game["_down_" .. key] = true
                    if game.characterModal and game.characterModal:isOpen() then
                        if key == "tab" then game.characterModal:handleKey("tab") end
                    elseif isGameplayAllowed() then
                        game:setInventoryVisible(not game.inventoryVisible)
                    end
                end
            else
                game["_down_" .. key] = false
            end
        end

        if love.keyboard.isDown("p") then
            if not game._down_p then
                game._down_p = true
                if isGameplayAllowed() and not game.inventoryVisible and
                   not (game.characterModal and game.characterModal:isOpen()) and game.inputSystem then
                    game.inputSystem:handlePickup()
                end
            end
        else
            game._down_p = false
        end
    end

    if game.world then
        if isGameplayAllowed() and not storyOverlayBlocksWorld() then
            game.world:update(dt)
        end
        game.world:processDespawns()
        if StoryNeutralUnits then StoryNeutralUnits.sync(game) end

        if isGameplayAllowed() then
            if game.currentMapType == "overworld" then
                game:updateOverworldPosition()
            end
            local terrain = game:_getAreaTerrain()
            local players = game.world:query({"Player", "Position"})
            if #players > 0 and terrain then
                local pos = players[1].components.Position
                if game.currentMapType == "forest" then
                    if terrain.entrancePos and pos.x == terrain.entrancePos.x and
                       pos.y == terrain.entrancePos.y then
                        if not game._blockedChurchEntry then game:loadChurchMap() end
                    else
                        game._blockedChurchEntry = false
                    end
                    if terrain.villageEntrancePos and pos.x == terrain.villageEntrancePos.x and
                       pos.y == terrain.villageEntrancePos.y then
                        if not game._blockedVillageEntry then game:loadVillageMap() end
                    else
                        game._blockedVillageEntry = false
                    end
                elseif terrain:isExitTile(pos.x, pos.y) then
                    if game.currentMapType == "church" then
                        game:returnFromChurch()
                    elseif game.currentMapType == "thorsby" then
                        game:returnFromVillage()
                    end
                elseif RothenforstInteriors.isInterior(game.currentMapType) then
                    game:updateInteriorDoorway(terrain, pos)
                end
            end
            game:updateVisibleBoss()
        else
            game.visibleBoss = nil
        end
        game:updateStoryFocus()
        game:updatePendingStoryInteraction()
    end

    if not isGameplayAllowed() then
        game:setInventoryVisible(false)
        if game.characterModal and game.characterModal:isOpen() then
            game.characterModal:reset()
        end
    end
    if game.combatFeedback then game.combatFeedback:update(dt) end
    if game.smokeMode and game.runtimeSmoke then RuntimeSmoke.afterUpdate(game) end

    -- A late action can end the run in this update. Publish its existing
    -- lifecycle snapshot before the very first terminal frame.
    if game.runLifecycle and game.gameState ~= "playing" then
        local summary = game.runLifecycle:getTerminalSnapshot()
        if summary then
            game.runSummary = summary
            game.levelReached = summary.levelReached
            game.turnCount = summary.turnsSurvived
            game.enemiesKilled = summary.enemiesSlain
            game.bossDefeated = summary.bossDefeated
        end
    end
end

-- Thorsby villagers are harmless static townsfolk: Solid + Npc keep them
-- blocking and drawn with zero turn/AI involvement.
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
        -- Leave the forest intact and retry only after stepping off the entrance.
        if village then self._blockedVillageEntry = true else self._blockedChurchEntry = true end
        return false
    end

    local mapData = MapGenerator.generateMap(area, village and Thorsby.width or 30, village and Thorsby.height or 32)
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
    if state.scene then spawnStoryObjects(self.world, state.scene.objects) end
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

function love.draw()
    if game.world then
        local graphics = love.graphics
        local drawableWidth, drawableHeight = graphics.getDimensions()
        local presentation = Viewport.presentation(drawableWidth, drawableHeight)
        -- Clear the complete drawable (including letterbox bars), then scope
        -- every authored pixel to the fitted native canvas.
        graphics.push("all")
        graphics.origin()
        graphics.setScissor()
        graphics.clear(0.025, 0.035, 0.06, 1)
        graphics.setScissor(presentation.scissorX, presentation.scissorY,
            presentation.scissorWidth, presentation.scissorHeight)
        graphics.translate(presentation.x, presentation.y)
        graphics.scale(presentation.scale)

        -- Get camera position from player
        local cameraX, cameraY = nil, nil
        local mapRenderer = game:getSystem("MapRenderer")
        local players = game.world:query({"Player", "Position"})
        if #players > 0 then
            local pos = players[1].components.Position
            local tween = players[1].components.PositionTween
            cameraX, cameraY = Viewport.cameraPosition(pos, tween)
            if game.currentMapType == "thorsby" and mapRenderer then
                -- Thorsby is fully revealed, so clamp the 32x18 frame inside
                -- the authored map instead of showing the void past its edge.
                local halfWidth = (Viewport.WIDTH / Viewport.worldScale()) / (2 * Config.TILE_SIZE)
                local halfHeight = (Viewport.HEIGHT / Viewport.worldScale()) / (2 * Config.TILE_SIZE)
                cameraX = math.max(halfWidth + 0.5,
                    math.min(mapRenderer.width - halfWidth + 0.5, cameraX))
                cameraY = math.max(halfHeight + 0.5,
                    math.min(mapRenderer.height - halfHeight + 0.5, cameraY))
            elseif RothenforstInteriors.isInterior(game.currentMapType) and mapRenderer then
                -- Shop rooms are small dioramas; keep the whole painted room
                -- framed above the console instead of scrolling past its void.
                cameraX = (mapRenderer.width + 1) / 2
                cameraY = (mapRenderer.height + 1) / 2 + 0.75
            elseif game.currentMapType == "church" then
                -- Lift the camera toward the north wall in the sanctuary so
                -- the Three Saints murals stay framed from the altar rail.
                local t = math.max(0, math.min(1, (18 - cameraY) / 10))
                t = t * t * (3 - 2 * t)
                cameraY = math.max(3.25, cameraY - 5.5 * t)
            end
        else
            -- Player dead or not found, keep last rendered position.
            cameraX = game.lastCameraX or (mapRenderer and math.max(1, mapRenderer.width / 2) or 0)
            cameraY = game.lastCameraY or (game.storyScene and game.storyScene.spawn
                and game.storyScene.spawn.y) or (mapRenderer and mapRenderer.height / 2 or 0)
        end
        if game.story and game.storyIntro and game.storyIntro.phase == "dispatch"
            and IntroCutscene then
            local cutsceneX, cutsceneY = IntroCutscene.camera(game)
            if cutsceneX then cameraX, cameraY = cutsceneX, cutsceneY end
        end
        
        -- Unexplored tiles leave the native backdrop untouched.
        local screenWidth, screenHeight = Viewport.WIDTH, Viewport.HEIGHT
        Skin.drawTexture("texVoid", 0, 0, screenWidth, screenHeight, 1)
        local worldScale = Viewport.worldScale()
        if game.story and game.storyIntro and IntroCutscene then
            worldScale = worldScale * IntroCutscene.zoomScale(game)
        end
        local offsetX, offsetY = Coordinates.cameraOffsets(
            cameraX, cameraY, screenWidth, screenHeight, worldScale
        )
        local rawMouseX, rawMouseY = love.mouse.getPosition()
        local mouseX, mouseY =
            Viewport.mouseToLogical(rawMouseX, rawMouseY, love.graphics)
        local pointerBlocked = not isGameplayAllowed() or storyOverlayBlocksWorld() or game.inventoryVisible
            or (game.characterModal and game.characterModal:isOpen())
            or not mouseX or isWorldPointerBlocked(mouseX, mouseY)

        love.graphics.push()
        love.graphics.scale(worldScale)
        -- Draw map tiles
        local fogOfWar = game:getSystem("FogOfWar")
        local function visible(tileX, tileY)
            return not fogOfWar or fogOfWar:isVisible(tileX, tileY)
        end
        local areaDefinition = Content.get().areas[game.currentMapType]
        -- A plugin scene without authored ground keeps the standard tile and
        -- scenery renderer; only the village, convoy, and custom-ground areas
        -- replace that pass with StoryArt.
        local customGround = areaDefinition and StoryArt and StoryArt.hasCustomGround
            and StoryArt.hasCustomGround(areaDefinition)
        local sceneArea = game.story and (game.currentMapType == "village"
            or game.currentMapType == "convoy"
            or RothenforstInteriors.isInterior(game.currentMapType)
            or customGround)
        local safeVillage = game.story and game.currentMapType == "village"
        local function storyVisible(tileX, tileY)
            if safeVillage then return true end
            return visible(tileX, tileY)
        end
        if sceneArea and StoryArt and StoryArt.drawGround then
            StoryArt.drawGround(game, offsetX, offsetY, safeVillage and nil or fogOfWar)
        elseif mapRenderer then
            mapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar, game)
        end
        
        -- Draw trees and entities sorted by y coordinate
        local renderSystem = game:getSystem("RenderSystem")
        if mapRenderer and renderSystem then
            -- Floor hazards and loot are below all feet, including moving ones.
            local _, protected = renderSystem:drawGroundItems(
                game.world, offsetX, offsetY, safeVillage and nil or fogOfWar)
            local trees = sceneArea and {} or
                mapRenderer:getTreePositions(cameraX, cameraY, offsetX, offsetY, fogOfWar)
            local entities = renderSystem:getEntityPositions(game.world)
            local storyObjects = game.story and game.storyScene
                and game.storyScene.objects or {}
            
            local mx = mouseX and mouseX / worldScale or -1
            local my = mouseY and mouseY / worldScale or -1

            -- Only visible sprites can fade foreground foliage. Loot draws
            -- under every tree; actors draw over trees on their own row.
            local function protect(tx, ty, width, height, actorRow)
                local x, y = RenderSystem.getSpriteDrawPosition(tx, ty, width, height)
                protected[#protected + 1] = {
                    x = x + offsetX, y = y + offsetY, row = actorRow,
                    w = width or Config.TILE_SIZE, h = height or Config.TILE_SIZE,
                }
            end
            local function protectPassage(passage)
                if passage and storyVisible(passage.x, passage.y) then protect(passage.x, passage.y) end
            end
            protectPassage(mapRenderer.entrancePos)
            protectPassage(mapRenderer.villageEntrancePos)
            protectPassage(mapRenderer.exitPos)
            for _, item in ipairs(game.world:query({"Position", "InventoryItem"})) do
                local pos = item.components.Position
                if storyVisible(pos.x, pos.y) then protect(pos.x, pos.y) end
            end
            for _, object in ipairs(storyObjects) do
                if not object.hidden and object.interactive and object.x and object.y
                    and storyVisible(object.x, object.y) then
                    protect(object.x, object.y, object.drawWidth, object.drawHeight, object.y)
                end
            end
            
            -- Group by y: trees, authored objects, and ECS actors share one
            -- depth sort so the world art remains readable around its props.
            local treesByY = {}
            local entsByY = {}
            local objectsByY = {}
            local allY = {}
            
            for _, tree in ipairs(trees) do
                local y = tree.y
                if not treesByY[y] then treesByY[y] = {}; allY[y] = true end
                table.insert(treesByY[y], tree)
            end
            for _, object in ipairs(storyObjects) do
                if not object.hidden then
                    local y = object.sortY or object.y
                    if y then
                        if not objectsByY[y] then objectsByY[y] = {}; allY[y] = true end
                        table.insert(objectsByY[y], object)
                    end
                end
            end
            for _, entity in ipairs(entities) do
                -- Fog follows the logical cell. Depth and canopy clearance
                -- follow the displayed feet, including the wolf's flight.
                local animation = game.storyAction
                if animation and animation.entity == entity.entityId then
                    entity.action = animation.action
                    entity.progress = math.max(0, math.min(1, animation.elapsed / animation.duration))
                    if entity.action == "pounce" and animation.startX and animation.startY
                        and animation.landingX and animation.landingY then
                        local flight = math.min(1, entity.progress / 0.70)
                        entity.renderX = animation.startX + (animation.landingX - animation.startX) * flight
                        entity.renderY = animation.startY + (animation.landingY - animation.startY) * flight
                    end
                end
                local y = entity.renderY
                if entity.isPlayer or storyVisible(entity.logicX, entity.logicY) then
                    protect(entity.renderX, entity.renderY, entity.inkWidth or entity.drawWidth,
                        entity.inkHeight or entity.drawHeight, y)
                end
                if not entsByY[y] then entsByY[y] = {}; allY[y] = true end
                table.insert(entsByY[y], entity)
            end
            
            -- Sort y values ascending
            local yList = {}
            for y in pairs(allY) do table.insert(yList, y) end
            table.sort(yList)
            
            local function drawStoryActor(entity)
                -- Neutral story units are drawn by StoryArt from scene objects.
                -- Their ECS entry only carries combat/stats for AI and labels.
                if game.world:hasComponent(entity.entityId, "StoryObject") then return end
                local actorId, soulVariant
                if entity.isPlayer and game.story and game.story.survivor == "guard" then
                    actorId = "guard"
                else
                    local actor = game.world:getComponent(entity.entityId, "Actor")
                    if actor and actor.prototypeId == "soul" then
                        actorId, soulVariant = "soul", actor.soulVariant
                    elseif actor and actor.isBoss then actorId = "wolf" end
                end
                if not actorId or not StoryArt or not StoryArt.drawActor then
                    renderSystem:drawSingleEntity(entity, offsetX, offsetY, fogOfWar)
                    return
                end
                local drawn = StoryArt.drawActor(
                    game, actorId, entity.renderX, entity.renderY, offsetX, offsetY,
                    entity.action, entity.progress, soulVariant,
                    entity.faceRight)
                if drawn ~= true then
                    renderSystem:drawSingleEntity(entity, offsetX, offsetY, fogOfWar)
                end
            end

            -- Draw by y level: vegetation/props precede actors on their row.
            for _, y in ipairs(yList) do
                -- Draw trees at this y
                local treeGroup = treesByY[y]
                if treeGroup then
                    for _, tree in ipairs(treeGroup) do
                        -- Skip trees in unexplored areas
                        local treeFogAlpha = fogOfWar and fogOfWar:getFogAlpha(tree.x, tree.y) or 0
                        if treeFogAlpha < 1.0 then
                            local visibilityAlpha = 1 - treeFogAlpha
                            local alpha = visibilityAlpha
                            local right, bottom = tree.drawX + tree.w, tree.drawY + tree.h
                            local anchorTop = bottom - (tree.anchorH or 6)
                            local keepAnchor = true
                            if not tree.churchFixture then
                                for _, box in ipairs(protected) do
                                    if (not box.row or box.row < y)
                                        and box.x < right and box.x + box.w > tree.drawX
                                        and box.y < bottom and box.y + box.h > tree.drawY then
                                        if box.y + box.h > anchorTop then
                                            keepAnchor = false
                                        end
                                        -- Retain the canopy silhouette above a
                                        -- small trap; clear it further for faces.
                                        if box.row and tree.drawY < box.y + box.h / 2
                                            and tree.drawX < box.x + box.w * 0.75
                                            and right > box.x + box.w * 0.25 then
                                            alpha = math.min(alpha, 0.16)
                                            if not keepAnchor then break end
                                        else
                                            alpha = math.min(alpha, box.trap and 0.42 or 0.3)
                                        end
                                    end
                                end
                                if not pointerBlocked
                                    and mx >= tree.drawX and mx < right
                                    and my >= tree.drawY and my < bottom then
                                    alpha = math.min(alpha, 0.3)
                                end
                            end
                            
                            mapRenderer:drawSingleTree(tree, alpha, keepAnchor, visibilityAlpha)
                        end
                    end
                end

                local objectGroup = objectsByY[y]
                if objectGroup and StoryArt and StoryArt.drawObject then
                    for _, object in ipairs(objectGroup) do
                        StoryArt.drawObject(
                            game, object, offsetX, offsetY,
                            safeVillage and nil or fogOfWar, protected)
                    end
                end
                
                -- Draw entities at this y
                local entGroup = entsByY[y]
                if entGroup then
                    for _, entity in ipairs(entGroup) do
                        if entity.isPlayer or storyVisible(entity.logicX, entity.logicY) then
                            drawStoryActor(entity)
                        end
                    end
                end
            end
            if game.story and game.storyIntro and game.storyIntro.phase == "dispatch"
                and StoryCutscene and StoryCutscene.drawWorld then
                StoryCutscene.drawWorld(game, offsetX, offsetY)
            end
            if game.story and StoryArt and StoryArt.drawImpact then
                StoryArt.drawImpact(game, offsetX, offsetY)
            end
        end
        
        if renderSystem and not pointerBlocked then
            renderSystem:drawAimPreview(
                offsetX, offsetY, cameraX, cameraY, worldScale, screenWidth, screenHeight,
                mouseX, mouseY
            )
        end
        
        -- Pop transform and record the exact presented world transform for input.
        love.graphics.pop()
        game.lastCameraX = cameraX
        game.lastCameraY = cameraY
        game.lastWorldScale = worldScale
        game.lastWorldWidth = screenWidth
        game.lastWorldHeight = screenHeight
        if game.inputSystem and game.inputSystem.setRenderedCamera then
            game.inputSystem:setRenderedCamera(
                cameraX, cameraY, worldScale, screenWidth, screenHeight, offsetX, offsetY
            )
        end

        game.hoveredTile = nil
        game.hoveredEntity = nil
        if game.inputSystem and not pointerBlocked then
            local hoveredTile, hoveredEntityId =
                game.inputSystem:getHoveredTarget(mouseX, mouseY, fogOfWar)
            game.hoveredTile = hoveredTile
            if hoveredEntityId ~= nil then game.hoveredEntity = {id = hoveredEntityId} end
        end

        local function project(worldX, worldY)
            return Coordinates.projectWorldPoint(
                worldX, worldY, offsetX, offsetY, worldScale
            )
        end
        if isGameplayAllowed() then game.combatFeedback:drawScreen(project, visible) end

        -- Ground-movement feedback sits above the world but below every panel.
        if game.story and StoryView and StoryView.drawDoorwayHighlight then
            StoryView.drawDoorwayHighlight(game, mouseX, mouseY, pointerBlocked)
        end
        if game.story and StoryView and StoryView.drawMoveHints then
            StoryView.drawMoveHints(game, mouseX, mouseY, pointerBlocked)
        end

        -- Draw UI
        game:drawUI()

        -- Inventory UI
        if game.inventoryVisible then
            InventoryUI:draw(game.world)
            InventoryUI:handleMouseMoved(mouseX, mouseY)
        end

        graphics.pop()
    end
    
    if game.smokeMode and game.runtimeSmoke then RuntimeSmoke.afterDraw(game) end
end

function game:drawUI()
    if self.shopSession and ShopUI then
        ShopUI.draw(self)
        return
    end
    if self.story and StoryView and self.story.panel then
        StoryView.draw(self)
        return
    end
    if self.gameHUD then self.gameHUD:draw(self) end
    if self.characterModal and self.characterModal:isOpen() then
        self.characterModal:draw(self, self.progression)
    end
    if self.story and StoryView then StoryView.draw(self) end
end

function game:getPlayerId()
    if not self.world then return nil end
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return nil end
    return players[1].id
end

function game:playStoryCue(cue)
    if self.storyAudio and self.storyAudio.play then return self.storyAudio:play(cue) end
    return false
end

local function churchStoryObjects()
    return {
        {id = "amanda", art = "church/amanda", x = 20, y = 7,
            solid = true, interactive = true, label = "阿曼达"},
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
        if StoryNeutralUnits then StoryNeutralUnits.decorateScene(scene, self.story) end
        return scene, nil, state
    end
    local areaDefinition = Content.get().areas[area]
    if areaDefinition and areaDefinition.buildScene and not (state and state.scene) then
        local view = copyTable(self.story)
        view.area = area
        local scene = StoryScenes.build(view)
        if StoryNeutralUnits then StoryNeutralUnits.decorateScene(scene, self.story) end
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
            bossSpawn = candidate.bossSpawn,
        }, candidate, nil
    end

    if area == "church" then
        local mapData = state and copyMapData(state.mapData)
            or MapGenerator.generateMap("church", 30, 32)
        local spawn = passageSpawn(area, mapData)
        local scene = {
            mapData = mapData, spawn = spawn,
            objects = churchStoryObjects(), enemies = {},
        }
        updateChurchStoryObject(scene, mapData, self.story, spawn)
        return scene, nil, state
    end
    return nil, "Unknown story area: " .. tostring(area)
end

local STORY_SCENE_STATE_FIELDS = {
    "area", "phase", "survivor", "building", "omiPresent", "noteAvailable", "omiAtChurch",
    "invitationStatus", "timberStatus", "jobStatus", "shipmentFound", "hasTimber",
    "timberTaken", "timberHandedIn", "convoyReported", "churchReunion", "wolfDefeated",
}

local function storySceneSignature(story)
    local parts = {}
    for _, field in ipairs(STORY_SCENE_STATE_FIELDS) do
        parts[#parts + 1] = field .. "=" .. tostring(story[field])
    end
    return table.concat(parts, "|")
end

local function storySceneLayoutSignature(story)
    local parts = {}
    for _, field in ipairs(STORY_SCENE_STATE_FIELDS) do
        if field ~= "area" then
            parts[#parts + 1] = field .. "=" .. tostring(story[field])
        end
    end
    return table.concat(parts, "|")
end

function game:refreshStoryScene(force)
    if not self.story or not self.world then return false end
    local signature = storySceneSignature(self.story) .. "|map=" .. tostring(self.currentMapType)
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
    spawnStoryObjects(self.world, scene.objects)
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
    local safe = self:_findOverworldLanding(
        mapData, scene, state, preferred, playerId, not returning, area)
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
    safe = self:_findOverworldLanding(
        mapData, scene, state, preferred, playerId, not returning, area)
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
        spawnStoryObjects(self.world, scene.objects)
        self:_finishAreaTransition(playerId, safe, fogState)
    end
    self._storySceneSignature = storySceneSignature(self.story) .. "|map=overworld"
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
    if not Overworld and (self.currentMapType == "overworld"
        or (self.storyAreaStates and self.storyAreaStates.overworld)) then
        loadStoryModules()
    end
    if Overworld and Overworld.index and Overworld.index[area] ~= nil then
        return self:_arriveOverworldArea(area, options)
    end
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

    if self.story.arrive then
        local arrived = self.story:arrive(area)
        if arrived == false then
            self.story = priorStory
            return false, "故事状态拒绝前往该地点"
        end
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
        spawnStoryObjects(self.world, scene.objects)
    else
        spawnStoryObjects(self.world, scene.objects)
        spawnStoryActors(self.prototypes, scene.enemies)
        spawnStoryTraps(self.world, scene.traps)
        if generated then spawnForestSnare(self.world, generated.snare) end
        if scene.bossSpawn then
            local bossId = self.prototypes:spawn("mad_blue_wolf", {
                Position = {x = scene.bossSpawn.x, y = scene.bossSpawn.y},
            })
            if not bossId then return false, "狂怒蓝狼无法生成" end
            self.bossSpawn = copyTable(scene.bossSpawn)
            self.bossSpawn.entity, self.bossSpawn.entityId = bossId, bossId
        end
        self.initialItemSpawnCount = self:spawnGroundItems(scene.items)
        self:_remapAreaBuffSources(nil)
    end
    local areaState = state or {
        entryPos = copyTable(safe), entities = {}, entityIds = {},
    }
    areaState.scene = copyTable(scene)
    areaState.mapData = copyMapData(mapData)
    self.storyAreaStates[area] = areaState

    local playerPosition = safe
    if tileHasBlocker(self.world, playerId, safe.x, safe.y) then
        playerPosition = StoryAreas.findSafePosition(area, mapData, scene, areaState, safe)
    end
    if not playerPosition then return false, "目标地点落脚格已被占用" end
    self:_finishAreaTransition(playerId, playerPosition, state)
    self._storySceneSignature = storySceneSignature(self.story) .. "|map=" .. tostring(area)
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

function game:updateStoryFocus()
    self.storyFocus = nil
    if not self.story or not self.storyScene then return nil end
    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position then return nil end
    local best, bestDistance
    local fog = self:getSystem("FogOfWar")
    local safeVillage = self.currentMapType == "village"
    for _, object in ipairs(self.storyScene.objects or {}) do
        if object.hidden ~= true and object.interactive == true then
            local distance = math.max(math.abs(position.x - object.x), math.abs(position.y - object.y))
            local visible = safeVillage or not fog or fog:isVisible(object.x, object.y)
            if visible and distance <= 1 and (not best or distance < bestDistance
                or (distance == bestDistance and tostring(object.id) < tostring(best.id))) then
                best, bestDistance = object, distance
            end
        end
    end
    self.storyFocus = best
    return best
end

function game:handleStoryCommand(command)
    if type(command) ~= "table" then return false end
    if command.type == "survivor" then return self:startStorySurvivor(command.id) end
    if command.type == "enter_interior" then return self:enterInterior(command.area) end
    if command.type == "exit_interior" then return self:exitInterior() end
    if command.type == "open_shop" then return self:openMerchantShop(command.shopId) end
    if command.type == "rest" then return self:restAtStoryService(command) end
    if command.type == "drink_well" then return self:drinkStoryWell(command) end
    if command.type == "attack_story_unit" then return self:attackStoryUnit(command.id) end
    if command.type == "exit_oak_hollow" then return self:exitOakHollow() end
    if command.type == "oak_scroll_grant" then return self:grantOakScroll() end
    if command.type == "church_portal" then
        local story = self.story
        if not story or story.area ~= "village" then return false end
        story.pendingTravelArea = "church"
        story.pendingTravelCostMinutes = 0
        story.pendingTravelFrom = "forest"
        local arrived, reason = self:arriveStoryArea("church")
        if not arrived then
            story.pendingTravelArea = nil
            story.pendingTravelCostMinutes = nil
            story.pendingTravelFrom = nil
            print("教堂传送门失败: " .. tostring(reason))
        end
        return arrived
    end
    if command.type == "oak_body_loot" then return self:lootOakBody(command.bodyId) end
    if command.type == "travel" then
        local arrived, reason = self:arriveStoryArea(command.area)
        if arrived then return true end
        if self.story then
            if self.story.pendingTravelArea == command.area then
                self.story.pendingTravelCostMinutes = nil
                self.story.pendingTravelArea = nil
                self.story.pendingTravelFrom = nil
            end
            if self.story.openMap then
                self.story:openMap()
                if self.story.panel then
                    self.story.panel.warning = reason or "行程无法完成，当前地点没有改变。"
                    self.story.panel.text = "行程未能完成；你仍在原地，未扣除旅途时间。"
                end
            end
        end
        return false
    end
    if command.type == "depart" then
        self.storyRunStarted = false
        self:playStoryCue("depart")
        return true
    end
    if command.type == "restart" then
        if self.runLifecycle then
            self.gameState = "gameover"
            return self.runLifecycle:restartRun()
        end
        return self:initializeFreshRun()
    end
    if command.type == "quit" then
        love.event.quit(0)
        return true
    end
    return false
end

function game:openMerchantShop(shopId)
    if not self.story or self.story.panel or self.shopSession then return false end
    if self.inventoryVisible then self:setInventoryVisible(false) end
    self:cancelWorldInput()
    return ShopUI.open(self, shopId) ~= nil
end

function game:enterInterior(areaId)
    if not self.story or not RothenforstInteriors.isInterior(areaId) then return false end
    local def = RothenforstInteriors.areas[areaId]
    if self.story.area ~= def.parent then return false end
    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position then return false end
    local previous = self.interiorReturn
    self.interiorReturn = {area = def.parent, x = position.x, y = position.y}
    local arrived, reason = self:arriveStoryArea(areaId, {spawn = def.spawn})
    if not arrived then
        self.interiorReturn = previous
        return false, reason
    end
    return true
end

function game:exitInterior()
    if not self.story then return false end
    local areaId = self.currentMapType
    if not RothenforstInteriors.isInterior(areaId) then return false end
    local def = RothenforstInteriors.areas[areaId]
    local returnTo = self.interiorReturn
    local targetArea = returnTo and returnTo.area or def.parent
    local spawn = returnTo and {x = returnTo.x, y = returnTo.y}
        or {x = def.returnPos.x, y = def.returnPos.y}
    local arrived, reason = self:arriveStoryArea(targetArea, {spawn = spawn})
    if arrived then self.interiorReturn = nil end
    return arrived, reason
end

function game:updateInteriorDoorway(terrain, position)
    if not RothenforstInteriors.isInterior(self.currentMapType) then return false end
    if not RothenforstInteriors.isExitTile(self.currentMapType, position.x, position.y) then
        self._blockedInteriorExit = false
        return false
    end
    if self._blockedInteriorExit then return false end
    local exited = self:exitInterior()
    self._blockedInteriorExit = not exited
    return exited
end

function game:lootOakBody(bodyId)
    if not self.story or self.currentMapType ~= "oak_hollow" or not self.storyScene then
        return false
    end
    local body
    for _, object in ipairs(self.storyScene.objects or {}) do
        if object.id == bodyId then body = object; break end
    end
    local function result(text)
        self.story.panel = {
            kind = "inspect", title = "村民尸体", text = text,
            choices = {{id = "close", label = "离开"}},
            selected = 1, context = "oak_body_loot_result",
        }
        return true
    end
    if not body or not body.loot then return false end
    if body.lootClaimed then
        return result("这具尸体已经搜过，身上没有剩下的东西。")
    end

    local playerId = self:getPlayerId()
    local inventorySystem = self:getSystem("InventorySystem")
    local inventory = playerId and self.world:getComponent(playerId, "Inventory")
    if not inventory or not inventorySystem then
        return result("你一时无法收好遗物；尸体上的东西仍未被动过。")
    end

    -- Stage every item in a copy first. If any one cannot fit, neither gold
    -- nor the other item is awarded and the corpse remains searchable.
    local staged = copyTable(inventory)
    local itemIds = {body.loot.gear}
    if body.loot.letter then itemIds[#itemIds + 1] = "quest_solby_letter" end
    local definitions = {}
    for _, itemId in ipairs(itemIds) do
        local definition = inventorySystem:getItemDef(itemId)
        if not definition then
            return result("遗物的保存方式出了问题；尸体上的东西仍未被动过。")
        end
        local row, col = inventorySystem:findFreeSlot(staged, definition.gridWidth, definition.gridHeight)
        if not row then
            return result("背包放不下这些遗物。尸体上的物品和金币都还留着；腾出空间后可以再搜一次。")
        end
        local key = inventorySystem:placeItem(
            staged, itemId, row, col, definition.gridWidth, definition.gridHeight)
        if not key then
            return result("背包放不下这些遗物。尸体上的物品和金币都还留着；腾出空间后可以再搜一次。")
        end
        definitions[#definitions + 1] = definition
    end

    self.world:setComponent(playerId, "Inventory", staged)
    self.story.gold = (self.story.gold or 0) + (body.loot.gold or 0)
    body.lootClaimed = true
    local state = self.storyAreaStates and self.storyAreaStates.oak_hollow
    if state then state.scene = copyTable(self.storyScene) end

    local gear = definitions[1]
    local level = gear.level or body.loot.level or 1
    local gearName = require("src.ui.names").item(gear.id)
    local message = "你从尸体上找到" .. gearName .. "（Lv." .. tostring(level) .. "）和 "
        .. tostring(body.loot.gold or 0) .. " G。"
    if body.loot.letter then message = message .. " 还找到了一封索尔比的书信，已经放进背包。" end
    return result(message)
end

local function addStoryJournal(story, id, text)
    if not story or type(story.journalEntries) ~= "table" then return false end
    for _, entry in ipairs(story.journalEntries) do
        if entry.id == id then
            entry.text = text
            return false
        end
    end
    story.journalEntries[#story.journalEntries + 1] = {id = id, text = text}
    return true
end

function game:exitOakHollow()
    if not self.story or self.currentMapType ~= "oak_hollow" then return false end
    local target = self.story.sideReturnArea or "village"
    if target == self.story.area then return false end
    local setPending = self.story.sideReturnArea == nil and self.story.pendingTravelArea == nil
    if setPending then
        self.story.pendingTravelArea = target
        self.story.pendingTravelCostMinutes = 0
        self.story.pendingTravelFrom = self.story.area
    end
    local arrived, reason = self:arriveStoryArea(target)
    if not arrived then
        if setPending and self.story.pendingTravelArea == target then
            self.story.pendingTravelArea = nil
            self.story.pendingTravelCostMinutes = nil
            self.story.pendingTravelFrom = nil
        end
        return false, reason
    end
    return true
end

function game:grantOakScroll()
    if not self.story then return false end
    local function showPanel(title, text, context)
        self.story.panel = {
            kind = "inspect", title = title, text = text,
            choices = {{id = "close", label = "离开"}},
            selected = 1, context = context or "amanda_scroll_result",
        }
    end
    local playerId = self:getPlayerId()
    local inventorySystem = self:getSystem("InventorySystem")
    local inventory = playerId and self.world:getComponent(playerId, "Inventory")
    if not inventory or not inventorySystem then
        showPanel("破坏封印的卷轴", "你一时无法收好卷轴；阿曼达把卷轴留在手边，稍后再来。", "amanda_scroll_result")
        return false
    end
    for _, item in pairs(inventory.items or {}) do
        if item.itemId == "oak_seal_scroll" then
            showPanel("破坏封印的卷轴", "卷轴已经在你手里了。到橡木洞的石门前展开它。")
            return true
        end
    end
    local definition = inventorySystem:getItemDef("oak_seal_scroll")
    if not definition then return false end
    local staged = copyTable(inventory)
    local row, col = inventorySystem:findFreeSlot(staged, definition.gridWidth, definition.gridHeight)
    if not row then
        showPanel("背包已满", "背包里没有空位放卷轴。腾出一格后再来找阿曼达。", "amanda_scroll_result")
        return true
    end
    if not inventorySystem:placeItem(
        staged, "oak_seal_scroll", row, col, definition.gridWidth, definition.gridHeight) then
        showPanel("背包已满", "背包里没有空位放卷轴。腾出一格后再来找阿曼达。", "amanda_scroll_result")
        return true
    end
    self.world:setComponent(playerId, "Inventory", staged)
    self.story.oakScrollGranted = true
    addStoryJournal(self.story, "oak-seal-scroll",
        "阿曼达给了一张破坏封印的卷轴，可以让橡木洞的石门开启。")
    showPanel("破坏封印的卷轴",
        "阿曼达把一张绘着古老纹路的卷轴放进你手里。到橡木洞的石门前展开它，可以破坏封印。")
    if self.combatFeedback and self.combatFeedback.addLog then
        self.combatFeedback:addLog("获得：破坏封印的卷轴", {1, 0.83, 0.32, 1})
    end
    return true
end

function game:isOakDoorTarget(object)
    return object ~= nil and self.currentMapType == "oak_hollow"
        and object.id == "oak_hidden_door" and object.hidden ~= true
        and not object.opened and object.door == true
end

function game:startOakDoorOpening(door)
    if not door or door.opened or not self.story then return false end
    if self.storyAction then return false end
    self.storyAction = {
        action = "oak_door_open", elapsed = 0, duration = 0.9,
        doorId = door.id, doorX = door.x, doorY = door.y,
    }
    return true
end

function game:finishOakDoorOpen(action)
    if not self.story or not self.storyScene then return false end
    local door = findOakDoor(self.storyScene)
    if not door then return false end
    local mapData = self.storyScene.mapData
    if mapData and mapData[door.y] then
        local row = mapData[door.y]
        mapData[door.y] = row:sub(1, door.x - 1) .. "." .. row:sub(door.x + 1)
    end
    door.opened = true
    door.discovered = true
    door.hidden = false
    door.interactive = false
    self.story.oakDoorOpened = true
    self.story.oakDoorDiscovered = true
    self.story.oakDoorHits = door.hits or door.hitsRequired or 15
    addStoryJournal(self.story, "oak-seal-open", "石门已经开启，门后的石室中盘踞着神造物。")
    local state = self.storyAreaStates and self.storyAreaStates.oak_hollow
    if state then
        state.scene = copyTable(self.storyScene)
        state.mapData = copyMapData(mapData)
    end
    self:refreshStoryScene(true)
    if self.combatFeedback and self.combatFeedback.addLog then
        self.combatFeedback:addLog("石门轰然开启，后方的石室露了出来。", {1, 0.83, 0.32, 1})
    end
    return true
end

function game:attackOakDoor(object)
    if not self:isOakDoorTarget(object) then return false end
    if self.storyAction then return false end
    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) > 1 then
        return false
    end
    local turn = self.turnSystem
    if not turn or not turn:isInputAllowed() then return false end
    if self.ruleEngine and self.ruleEngine.checkActionControl then
        local allowed, reason, control = self.ruleEngine:checkActionControl(
            playerId, "melee", {isPlayerTurn = true})
        if not allowed then
            if control and control.consumesTurn then
                turn:consumePlayerAction({entity = playerId, action = "skip", reason = reason})
            end
            return false
        end
    end
    if not turn:consumePlayerAction({entity = playerId, action = "attack", target = object.id}) then
        return false
    end
    local needed = object.hitsRequired or 15
    object.hits = math.min(needed, (object.hits or 0) + 1)
    self.story.oakDoorHits = object.hits
    self.story.oakDoorDiscovered = true
    local state = self.storyAreaStates and self.storyAreaStates.oak_hollow
    if state then state.scene = copyTable(self.storyScene) end
    if object.hits >= needed then
        self:playStoryCue("hammer")
        self:startOakDoorOpening(object)
    else
        self:playStoryCue("hammer")
        if self.combatFeedback and self.combatFeedback.addLog then
            self.combatFeedback:addLog("你挥动武器劈向石门，石屑簌簌落下。")
        end
    end
    return true
end

function game:handleStoryItemUse(data)
    data.result = data.result or {}
    local result = data.result
    local function reject(reason)
        result.success = false
        result.reason = reason
        if self.combatFeedback and self.combatFeedback.addLog then
            self.combatFeedback:addLog(reason)
        end
    end
    if data.itemId ~= "oak_seal_scroll" then return reject("这个物品现在无法使用。") end
    if not self.story or self.currentMapType ~= "oak_hollow" or not self.storyScene then
        return reject("这里无法使用破坏封印的卷轴。")
    end
    local door = findOakDoor(self.storyScene)
    if not door or door.hidden == true then
        return reject("这里没有需要破坏的封印。")
    end
    if door.opened or self.story.oakDoorOpened then
        return reject("石门已经打开了。")
    end
    local playerId = data.entity
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position or math.max(math.abs(position.x - door.x), math.abs(position.y - door.y)) > 1 then
        return reject("需要站在石门前使用卷轴。")
    end
    if self.storyAction then return reject("现在无法使用卷轴。") end
    result.success = true
    result.reason = nil
    self.story.oakScrollUsed = true
    self:startOakDoorOpening(door)
    if self.combatFeedback and self.combatFeedback.addLog then
        self.combatFeedback:addLog("卷轴在石门前展开，封印开始崩解。", {1, 0.83, 0.32, 1})
    end
    return true
end

function game:reopenStoryService(serviceId, message)
    local story = self.story
    if not story then return false end
    local opened = false
    if serviceId then
        local services = require("src.story.road_services")
        opened = services.interact and services.interact(story, serviceId) == true or false
    end
    if opened and story.panel and message then
        story.panel.text = message
    end
    return opened
end

function game:restAtStoryService(command)
    local story = self.story
    if not story then return false end
    local playerId = self:getPlayerId()
    if not playerId then return false end
    local minutes = math.max(0, tonumber(command.minutes) or 0)
    if minutes > 0 and story.advanceTime then story:advanceTime(minutes) end
    local hp, energy = tonumber(command.hp) or 0, tonumber(command.energy) or 0
    local healed, restored = 0, 0
    if hp > 0 then
        local result = {}
        self.events:emit("HealRequest", {
            source = playerId, target = playerId, effectId = "service_rest",
            baseValue = hp, result = result,
        })
        healed = result.restored or result.actualHeal or 0
    end
    if energy > 0 then
        local result = {}
        self.events:emit("EnergyRestoreRequest", {
            source = playerId, target = playerId, effectId = "service_rest",
            baseValue = energy, result = result,
        })
        restored = result.restored or result.actualAmount or 0
    end
    local message = "你休息了 " .. minutes .. " 分钟。"
    if healed > 0 then message = message .. " 生命恢复 " .. healed .. " 点。" end
    if restored > 0 then message = message .. " 精力恢复 " .. restored .. " 点。" end
    self:reopenStoryService(command.serviceId, message)
    self:refreshStoryScene()
    return true
end

function game:attackStoryUnit(id)
    if not self.story or not self.storyScene or not self.events then return false end
    local object
    for _, candidate in ipairs(self.storyScene.objects or {}) do
        if candidate.id == id then object = candidate; break end
    end
    if not object or not object.interactive or not object.neutral
        or StoryNeutralUnits.isHostile(self.story, id) then
        return false
    end
    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) ~= 1 then
        return false
    end
    if self.turnSystem and not self.turnSystem:isInputAllowed() then return false end
    self.events:emit("AbilityUse", {
        entity = playerId,
        abilityId = "basic_attack",
        targetX = object.x,
        targetY = object.y,
    })
    return StoryNeutralUnits.isHostile(self.story, id)
end

function game:revealVisibleTrapsAndDoors(playerId)
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position then return {traps = 0, doors = 0} end
    local fog = self:getSystem("FogOfWar")
    local stats = self.world:getComponent(playerId, "Stats")
    local fallbackRange = stats and stats.computed and stats.computed.fieldOfView or 8
    local function inView(x, y)
        if fog and fog.isVisible then return fog:isVisible(x, y) end
        return math.max(math.abs(position.x - x), math.abs(position.y - y)) <= fallbackRange
    end

    local traps = {}
    for _, result in ipairs(self.world:query({"Position", "Trap"})) do
        local trap = result.components.Trap
        local trapPos = result.components.Position
        if trap and trap.hidden == true and trap.detected ~= true
            and inView(trapPos.x, trapPos.y) then
            traps[#traps + 1] = result.id
        end
    end
    local doors = {}
    for _, object in ipairs(self.storyScene and self.storyScene.objects or {}) do
        if object.door == true and object.hidden == true and inView(object.x, object.y) then
            doors[#doors + 1] = object
        end
    end

    for _, entityId in ipairs(traps) do
        local trap = self.world:getComponent(entityId, "Trap")
        if trap then trap.detected = true end
    end
    for _, door in ipairs(doors) do
        door.hidden = false
        door.discovered = true
        if door.id == "oak_hidden_door" and self.story then
            self.story.oakDoorDiscovered = true
        end
    end
    if #doors > 0 and self.storyScene then
        local state = self.storyAreaStates and self.storyAreaStates[self.currentMapType]
        if state then
            state.scene = copyTable(self.storyScene)
            state.mapData = copyMapData(self.storyScene.mapData)
        end
    end
    return {traps = #traps, doors = #doors}
end

function game:handleSearchRequest(data)
    data = data or {}
    local result = data.result or {}
    data.result = result
    local summary = self:revealVisibleTrapsAndDoors(data.source or data.target)
    result.success = true
    result.traps = summary.traps
    result.doors = summary.doors
    result.door = summary.doors > 0
    result.found = summary.traps + summary.doors
    local feedback = self.combatFeedback
    if feedback and feedback.addLog then
        if result.found == 0 then
            feedback:addLog("你仔细探查四周，没有发现新的踪迹。")
        else
            local details = {}
            if summary.traps > 0 then
                details[#details + 1] = "铁刺陷阱 " .. summary.traps .. " 处"
            end
            if summary.doors > 0 then
                details[#details + 1] = "石门 " .. summary.doors .. " 道"
            end
            feedback:addLog("探查：" .. table.concat(details, "、") .. "。")
        end
    end
    self:updateStoryFocus()
    return result
end

function game:drinkStoryWell(command)
    local playerId = self:getPlayerId()
    if not playerId then return false end
    local healed, restored = 0, 0
    if (command.hp or 0) > 0 then
        local result = {}
        self.events:emit("HealRequest", {
            source = playerId, target = playerId, effectId = "well_water",
            baseValue = command.hp, result = result,
        })
        healed = result.restored or result.actualHeal or 0
    end
    if (command.energy or 0) > 0 then
        local result = {}
        self.events:emit("EnergyRestoreRequest", {
            source = playerId, target = playerId, effectId = "well_water",
            baseValue = command.energy, result = result,
        })
        restored = result.restored or result.actualAmount or 0
    end
    local panel = self.story and self.story.panel
    if panel and panel.context == "well" then
        local parts = {}
        if healed > 0 then parts[#parts + 1] = "生命恢复 " .. healed .. " 点" end
        if restored > 0 then parts[#parts + 1] = "精力恢复 " .. restored .. " 点" end
        if #parts > 0 then
            panel.text = "你摇起辘轳，掬起一捧清凉的井水喝下。井水下肚，"
                .. table.concat(parts, "，") .. "。"
        else
            panel.text = "你摇起辘轳，掬起一捧清凉的井水喝下。生命与精力本已充盈。"
        end
    end
    return true
end

function game:startStorySurvivor(id)
    if not self.story or (id ~= "sword" and id ~= "guard") then return false end
    if self:getPlayerId() then return false end
    if self.story.walkInto then self.story:walkInto(self.story.area or "village") end
    local scene = self:_buildOverworldScene()
    if not scene then return false end
    local preferred = scene.spawn
        or (scene.spawns and scene.spawns[self.story.area or "village"])
        or {x = 20, y = 13}
    local position = self:_findOverworldLanding(
        scene.mapData, scene, nil, preferred, nil, false, self.story.area)
    if not position then return false end

    local playerId = self.prototypes:spawn("player", {Position = copyTable(position)})
    if not playerId then return false end
    self.playerId = playerId
    setStoryPlayerEnergy(self.world, playerId, id == "guard" and 40 or 50)
    local inventorySystem = self:getSystem("InventorySystem")
    if not inventorySystem:initializePlayerLoadout(playerId) then
        self.world:despawn(playerId, "invalid_story_survivor")
        self.world:processDespawns()
        self.playerId = nil
        return false
    end
    if id == "guard" then
        local ability = self.world:getComponent(playerId, "Ability")
        ability.abilities.passive_strength = true
        self.ruleEngine:applyPassiveAbilities(playerId)
    end
    self.ruleEngine:recalculateStats(playerId)
    self.storyRunStarted = true
    self.lastCameraX, self.lastCameraY = nil, nil

    for _, result in ipairs(self.world:query({"Position"})) do
        if result.id ~= playerId then
            local components = result.components
            if components.StoryObject or components.Actor or components.InventoryItem then
                self.world:despawn(result.id, "intro_dispatch_complete")
            end
        end
    end
    self.world:processDespawns()

    self.storyAreaStates = {}
    if not self:_activateOverworld(scene, playerId, nil, position) then
        self.world:despawn(playerId, "overworld_activation_failed")
        self.world:processDespawns()
        self.playerId = nil
        return false
    end
    local area = Overworld.areaAt(position.x, position.y)
    if area and self.story.walkInto then
        self.story:walkInto(area)
    end
    self._storySceneSignature = nil
    self:updateStoryFocus()
    return true
end

function game:_hasNearbyCombatThreat(position)
    if not position or not self.world then return false end
    for _, result in ipairs(self.world:query({"Actor", "Position", "AIState"})) do
        local state = result.components.AIState
        local target = result.components.Position
        if state and state.state ~= "idle" and target
            and math.max(math.abs(target.x - position.x), math.abs(target.y - position.y)) <= 8 then
            local stats = result.components.Stats
            if not stats or not stats.current or (stats.current.hp or 0) > 0 then
                return true
            end
        end
    end
    return false
end

function game:updateOverworldPosition()
    if not self.story or self.currentMapType ~= "overworld" then return false end
    if StoryNeutralUnits then StoryNeutralUnits.sync(self) end
    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position then return false end

    local area = Overworld.areaAt(position.x, position.y)
    if area and area ~= self.story.area and self.story.walkInto then
        local oldLayout = storySceneLayoutSignature(self.story)
        if self.story:walkInto(area) then
            if oldLayout ~= storySceneLayoutSignature(self.story) then
                self:refreshStoryScene()
            else
                self._storySceneSignature = storySceneSignature(self.story) .. "|map=overworld"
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
    if not francis or not francis.interactive
        or StoryNeutralUnits.isHostile(self.story, francis.id)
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

function game:interactStoryObject(id)
    if not self.story or not self.story.interact or not id then return false end
    local object
    for _, candidate in ipairs(self.storyScene and self.storyScene.objects or {}) do
        if candidate.id == id then object = candidate; break end
    end
    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not object or object.hidden == true or not object.interactive or not position
        or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) > 1 then
        return false
    end
    if object.neutral and StoryNeutralUnits.isHostile(self.story, object.id) then return false end
    local fog = self:getSystem("FogOfWar")
    if self.currentMapType ~= "village" and fog and not fog:isVisible(object.x, object.y) then
        return false
    end
    self.pendingStoryInteraction = nil
    local command = self.story:interact(id)
    if id == "note" then self:playStoryCue("page")
    elseif id == "fire" then self:playStoryCue("fire") end
    self:handleStoryCommand(command)
    self:refreshStoryScene()
    self:updateStoryFocus()
    return true
end

function game:approachStoryObject(id)
    if not self.story or not self.inputSystem or not id then return false end
    local object
    for _, candidate in ipairs(self.storyScene and self.storyScene.objects or {}) do
        if candidate.id == id and candidate.hidden ~= true and candidate.interactive then
            object = candidate
            break
        end
    end
    if not object then return false end
    if object.neutral and StoryNeutralUnits.isHostile(self.story, object.id) then return false end
    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    if not position then return false end
    if self.inputSystem then self.inputSystem.moveMarker = nil end
    local fog = self:getSystem("FogOfWar")
    if self.currentMapType ~= "village" and fog and not fog:isVisible(object.x, object.y) then
        return false
    end
    local distance = math.max(math.abs(position.x - object.x), math.abs(position.y - object.y))
    if distance <= 1 then
        if self:isOakDoorTarget(object) then return self:attackOakDoor(object) end
        return self:interactStoryObject(id)
    end
    local path = self.inputSystem:findPathToAdjacent(
        position.x, position.y, object.x, object.y, playerId)
    if not path or #path < 2 then return false end
    self.pendingStoryInteraction = id
    self.inputSystem:startAutoMove(path, playerId)
    return true
end

function game:updatePendingStoryInteraction()
    local pendingId = self.pendingStoryInteraction
    if not pendingId then return false end

    local input = self.inputSystem
    if input and not input.autoMoveActive and input.autoMoveStopReason ~= "arrived" then
        self.pendingStoryInteraction = nil
        return false
    end

    local playerId = self:getPlayerId()
    local position = playerId and self.world:getComponent(playerId, "Position")
    local object
    for _, candidate in ipairs(self.storyScene and self.storyScene.objects or {}) do
        if candidate.id == pendingId then object = candidate; break end
    end
    if not position or not object or object.hidden == true then
        self.pendingStoryInteraction = nil
        return false
    end
    if input and input.autoMoveActive then return false end

    if math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) <= 1
        and (not self.turnSystem or self.turnSystem:isInputAllowed()) then
        local interacted
        if self:isOakDoorTarget(object) then
            interacted = self:attackOakDoor(object)
        else
            interacted = self:interactStoryObject(pendingId)
        end
        if not interacted then self.pendingStoryInteraction = nil end
        return interacted
    end

    self.pendingStoryInteraction = nil
    return false
end

function game:openStoryJournal()
    if not self.story or not self.story.openJournal then return false end
    self:cancelWorldInput()
    self.story:openJournal()
    self:playStoryCue("page")
    return true
end

function game:chooseStory(index)
    if not self.story or not self.story.panel or not self.story.choose then return false end
    if index then self.story.panel.selected = index end
    local panel = self.story.panel
    local option = panel.choices and panel.choices[self.story.panel.selected or 1]
    local choiceId, context = option and option.id, panel.context
    local goldBefore, reputationBefore = self.story.gold or 0, self.story.reputation or 0
    local timberBefore = self.story.timberTaken == true
    local command = self.story:choose(self.story.panel.selected or 1)
    self:handleStoryCommand(command)
    if not timberBefore and self.story.timberTaken then self:playStoryCue("timber") end
    if (self.story.gold or 0) > goldBefore or (self.story.reputation or 0) > reputationBefore then
        self:playStoryCue("reward")
    end
    if context == "fire_rest" and choiceId == "rest_confirm" then self:playStoryCue("fire") end
    self:refreshStoryScene()
    self:updateStoryFocus()
    return true
end

function game:backStoryPanel()
    if not self.story or not self.story.panel or not self.story.back then return false end
    local kind = self.story.panel.kind
    if kind == "intro" or kind == "ending" then return false end
    self.story:back()
    self:refreshStoryScene()
    return true
end

-- A click (or Enter/Space) during the opening choreography cuts straight to
-- the call from the ruins; the dialogue itself still needs its own click.
function game:skipStoryIntro()
    if not self.storyIntro or self.storyIntro.phase ~= "dispatch" then return false end
    if not IntroCutscene then return false end
    return IntroCutscene.skip(self)
end

local function handleWorldKey(key, scancode, isrepeat)
    if game.inputSystem then
        game.inputSystem:handleKey(key, scancode, isrepeat)
        game.selectedAbility = game.inputSystem:getPendingAbility()
    end
end

function love.keypressed(key, scancode, isrepeat)
    if key == "escape" and isrepeat then return end
    if not isGameplayAllowed() then
        if isrepeat then return end
        if key == "escape" then
            love.event.quit(0)
            return
        end
        if game.runLifecycle and (key == "r" or key == "enter" or key == "return") then
            local lifecycleKey = key == "return" and "enter" or key
            local handled, reason = game.runLifecycle:handleKey(lifecycleKey)
            if not handled and reason then print(reason) end
        end
        return
    end

    if game.shopSession then
        if isrepeat then return end
        ShopUI.handleKey(key, game)
        return
    end

    if game.story and game.story.panel then
        local kind = game.story.panel.kind
        if key == "escape" and (kind == "intro" or kind == "ending") then
            love.event.quit(0)
            return
        end
        if key == "backspace" and kind == "ending" then return end
        local navigationKey = key == "up" or key == "down" or key == "left" or key == "right"
            or key == "w" or key == "a" or key == "s" or key == "d"
        if isrepeat and not navigationKey then return end
        game:handleStoryPanelKey(key)
        return
    end

    local toggleKey = key == "tab" or key == "i"
    local toggleLatch = toggleKey and ("_down_" .. key) or nil
    local toggleWasDown = toggleLatch and game[toggleLatch] or false
    if toggleLatch and not isrepeat then game[toggleLatch] = true end

    local characterOpen = game.characterModal and game.characterModal:isOpen()
    if key == "escape" then
        if game.gameState ~= "playing" then
            love.event.quit(0)
            return
        end
        if characterOpen then
            game.characterModal:close()
            return
        end
        if game.inventoryVisible then
            game:setInventoryVisible(false)
            return
        end
        if game.inputSystem and game.inputSystem:isInAimMode() then
            game.inputSystem:cancelAim()
            game.selectedAbility = nil
            return
        end
        love.event.quit(0)
        return
    end

    if characterOpen then
        if key == "k" then game.characterModal:close()
        else game.characterModal:handleKey(key) end
        return
    end

    if game.inventoryVisible and key == "k" then
        game:openCharacterModal()
        return
    end

    if game.inventoryVisible then
        if toggleKey then
            if not isrepeat and not toggleWasDown then game:setInventoryVisible(false) end
        else
            InventoryUI:handleKey(key, game.world)
        end
        return
    end

    if isrepeat then return end
    if toggleKey then
        if toggleWasDown then return end
        if canWorldInput() then game:setInventoryVisible(true) end
        return
    elseif key == "p" then
        local alreadyDown = game._down_p
        game._down_p = true
        if alreadyDown then return end
    end

    if game.story and canWorldInput() then
        if key == "m" then
            if game.currentMapType ~= "thorsby"
                and not RothenforstInteriors.isInterior(game.currentMapType) then
                game:openStoryMap()
            end
            return
        end
        if key == "j" then game:openStoryJournal(); return end
        if key == "f" then
            game:updateStoryFocus()
            if game.storyFocus then game:interactStoryObject(game.storyFocus.id) end
            return
        end
    end

    if game.story and not canWorldInput() then return end

    if key == "k" then
        game:openCharacterModal()
        return
    end

    handleWorldKey(key, scancode, isrepeat)
end

function love.keyreleased(key)
    if key == "tab" or key == "i" then
        game["_down_" .. key] = false
    elseif key == "p" then
        game._down_p = false
    end
end

function love.wheelmoved(x, y)
    if game.characterModal and game.characterModal:isOpen() then
        game.characterModal:handleWheel(y)
    end
end

function love.mousemoved(x, y)
    if isGameplayAllowed() and game.shopSession then
        local logicalX, logicalY = Viewport.mouseToLogical(x, y, love.graphics)
        if logicalX then ShopUI.handleMouseMoved(logicalX, logicalY, game) end
        return
    end
    if isGameplayAllowed() and game.inventoryVisible then
        local logicalX, logicalY = Viewport.mouseToLogical(x, y, love.graphics)
        InventoryUI:handleMouseMoved(logicalX, logicalY)
    end
end

function love.mousepressed(x, y, button)
    if not isGameplayAllowed() then return end
    x, y = Viewport.mouseToLogical(x, y, love.graphics)
    if not x then return end
    if game.shopSession then
        local shiftDown = love.keyboard and love.keyboard.isDown
            and (love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift"))
        ShopUI.handleMousePress(x, y, button, game, shiftDown == true)
        return
    end
    if game.story and game.story.panel then
        if game.storyIntro and game.storyIntro.phase == "dispatch" then
            if button == 1 then game:skipStoryIntro() end
            return
        end
        if StoryView and StoryView.hitTest and button == 1 then
            local kind, index = StoryView.hitTest(game, x, y)
            if kind then game:storyPanelMouse(kind, index) end
        end
        return
    end
    local characterOpen = game.characterModal and game.characterModal:isOpen()
    if game.story and storyOverlayBlocksWorld() then return end
    if game.story and StoryView and StoryView.hitTest and button == 1 then
        local kind, index = StoryView.hitTest(game, x, y)
        if kind then
            if canWorldInput() then game:storyPanelMouse(kind, index) end
            return
        end
    end
    -- The console stays visible below both docks. Consume even inert clicks
    -- here, before the backpack can treat an outside click as a held drop.
    if isWorldPointerBlocked(x, y) then
        if button ~= 1 then return end
        local kind, index = Layout2K.hitTest(x, y, "hud")
        if kind == "badge" then
            if characterOpen then game.characterModal:close() else game:openCharacterModal() end
        elseif kind == "bag_hint" then
            game:setInventoryVisible(not game.inventoryVisible)
        elseif kind == "hotbar" and not characterOpen and not game.inventoryVisible then
            handleWorldKey(tostring(index), nil, false)
        end
        return
    end
    if characterOpen then
        game.characterModal:handleMouse(x, y, button, game, game.progression)
        return
    end
    if game.inventoryVisible then
        InventoryUI:handleMouse(x, y, button, game.world)
        return
    end
    if game.story and button == 1 and game.inputSystem
        and not game.inputSystem:isInAimMode() and canWorldInput() then
        local picked = StoryView and StoryView.pickObject
            and StoryView.pickObject(game, x, y)
        if picked and game:approachStoryObject(picked) then return end
        local tileX, tileY = game.inputSystem:_screenToWorldTile(x, y)
        if tileX then
            for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
                if object.interactive and object.x == tileX and object.y == tileY then
                    if game:approachStoryObject(object.id) then return end
                end
            end
        end
    end
    if game.inputSystem then
        if button == 1 then
            if game.inputSystem:isInAimMode() then
                game.inputSystem:handleAimClick(x, y)
            else
                game.inputSystem:handleClick(x, y)
            end
        elseif button == 2 and game.inputSystem:isInAimMode() then
            game.inputSystem:cancelAim()
        end
        game.selectedAbility = game.inputSystem:getPendingAbility()
    end
end

function love.mousereleased(x, y, button)
    if not isGameplayAllowed() or not game.shopSession then return end
    x, y = Viewport.mouseToLogical(x, y, love.graphics)
    if not x then return end
    ShopUI.handleMouseRelease(x, y, button, game)
end

-- Get system by name
function game:getSystem(systemName)
    return self.world and self.world:getSystem(systemName) or nil
end

spawnStoryObjects = function(world, objects)
    local turnSystem = world.getSystem and world:getSystem("TurnSystem")
    local turnCount = turnSystem and turnSystem.getTurnCount and turnSystem:getTurnCount() or 1
    for _, object in ipairs(objects or {}) do
        if object.x and object.y and object.solid then
            local components = {
                Position = {x = object.x, y = object.y},
                StoryObject = {id = object.id},
            }
            components.Solid = {}
            local neutral = false
            if object.neutral and StoryNeutralUnits then
                local extra = StoryNeutralUnits.combatComponents(object, turnCount)
                if extra then
                    for name, data in pairs(extra) do components[name] = data end
                    neutral = true
                end
            end
            local entityId = world:spawn(components)
            if neutral and entityId and world.ruleEngine and world.ruleEngine.recalculateStats then
                world.ruleEngine:recalculateStats(entityId)
            end
        end
    end
end

spawnStoryActors = function(prototypes, spawns)
    local spawned = {}
    local soulIndex = 0
    local world = prototypes and prototypes.world
    for _, spawn in ipairs(spawns or {}) do
        local typeId = spawn.type or spawn.id
        if typeId and spawn.x and spawn.y then
            local entityId = prototypes:spawn(typeId, {Position = {x = spawn.x, y = spawn.y}})
            if not entityId then error("Unable to spawn story actor: " .. tostring(typeId)) end
            local actor = world and world:getComponent(entityId, "Actor")
            if typeId == "soul" then
                soulIndex = soulIndex + 1
                if actor then actor.soulVariant = (soulIndex - 1) % 3 + 1 end
            end
            local footprint = actor and actor.footprint
            if type(footprint) == "table" then
                local width = footprint.width or 1
                local height = footprint.height or 1
                local anchorX, anchorY = footprint.anchorX or 0, footprint.anchorY or 0
                for dy = 0, height - 1 do
                    for dx = 0, width - 1 do
                        local offsetX, offsetY = dx - anchorX, dy - anchorY
                        if offsetX ~= 0 or offsetY ~= 0 then
                            world:spawn({
                                Position = {x = spawn.x + offsetX, y = spawn.y + offsetY},
                                Solid = {},
                                FootprintBlocker = {owner = entityId},
                            })
                        end
                    end
                end
            end
            spawned[#spawned + 1] = entityId
        end
    end
    return spawned
end

setStoryPlayerEnergy = function(world, entityId, value)
    local stats = entityId and world:getComponent(entityId, "Stats")
    if not stats then return false end
    stats.max = stats.max or {}
    stats.current = stats.current or {}
    stats.max.energy = value
    stats.current.energy = value
    return true
end

function initGameWorld(runId, candidate)
    local mapData, enemySpawns, itemSpawns = candidate.mapData,
        candidate.enemySpawns, candidate.itemSpawns
    local bestX, bestY = candidate.playerX, candidate.playerY
    local bossSpawn = candidate.bossSpawn
    local isStoryArea = candidate.storyArea ~= nil
    local playerId, bossEntityId
    if isStoryArea then
        game.currentMapType = candidate.storyArea
        game.storyScene = candidate.scene
        game.bossSpawn = nil
        game.churchEntrancePos = candidate.entrance
        game.villageEntrancePos = candidate.villageEntrance
        game.lastEnemySpawns = copyTable(enemySpawns or {})
        spawnStoryObjects(game.world, candidate.scene.objects)
        spawnStoryActors(game.prototypes, enemySpawns)
        if candidate.bossSpawn then
            bossEntityId = game.prototypes:spawn("mad_blue_wolf", {
                Position = {x = candidate.bossSpawn.x, y = candidate.bossSpawn.y},
            })
            local bossActor = bossEntityId and game.world:getComponent(bossEntityId, "Actor")
            if not bossActor or bossActor.isBoss ~= true then
                error("Missing or invalid mad_blue_wolf boss prototype")
            end
            game.bossSpawn = copyTable(candidate.bossSpawn)
            game.bossSpawn.entity = bossEntityId
            game.bossSpawn.entityId = bossEntityId
        end
        if game.story and game.story.survivor then
            playerId = game.prototypes:spawn("player", {Position = {x = bestX, y = bestY}})
            game.playerId = playerId
        else
            game.playerId = nil
        end
        game.initialItemSpawnCount = game:spawnGroundItems(itemSpawns)
    else
        game.churchEntrancePos = candidate.entrance
        spawnForestSnare(game.world, candidate.snare)
        game.villageEntrancePos = candidate.villageEntrance
        game.bossSpawn = {
            x = bossSpawn.x,
            y = bossSpawn.y,
            direction = bossSpawn.direction,
            distance = bossSpawn.distance,
            hasClearing = bossSpawn.hasClearing,
            usedDistanceFallback = bossSpawn.usedDistanceFallback,
        }
        game.lastEnemySpawns = copyTable(enemySpawns or {})

        game.prototypes:spawn("player", {Position = {x = bestX, y = bestY}})
        playerId = game:getPlayerId()
        if not playerId then error("Unable to spawn player in the generated forest") end
        game.playerId = playerId

        for _, spawn in ipairs(enemySpawns or {}) do
            game.prototypes:spawn(spawn.type, {Position = {x = spawn.x, y = spawn.y}})
        end
        bossEntityId = game.prototypes:spawn("mad_blue_wolf", {
            Position = {x = bossSpawn.x, y = bossSpawn.y},
        })
        local bossActor = bossEntityId and game.world:getComponent(bossEntityId, "Actor")
        if not bossActor or bossActor.isBoss ~= true then
            error("Missing or invalid mad_blue_wolf boss prototype")
        end
        game.bossSpawn.entity = bossEntityId
        game.bossSpawn.entityId = bossEntityId
        game.initialItemSpawnCount = game:spawnGroundItems(itemSpawns)
    end

    for entityId in pairs(game.world.components.Stats or {}) do
        game.ruleEngine:recalculateStats(entityId)
    end

    local systems = RunSystems.installSystems(
        game.world, game.ruleEngine, Content.get(),
        {MapRenderer = MapRenderer, RenderSystem = RenderSystem}, copyTable)
    local terrain = game:_loadAreaMap(systems.MapRenderer, candidate.storyArea or "forest", mapData)

    local fogOfWar = systems.FogOfWar
    fogOfWar:loadMap(terrain.width, terrain.height)

    game.turnSystem = systems.TurnSystem
    game.inputSystem = systems.InputSystem
    game.weaponSystem = systems.WeaponSystem

    local inventorySystem = systems.InventorySystem
    if playerId then
        local initializedLoadout = inventorySystem:initializePlayerLoadout(playerId)
        if not initializedLoadout then error("Unable to initialize the player starter loadout") end
    end

    game.progression = Progression.create(game.world, game.events, game.ruleEngine)
    game.recovery = Recovery.create(game.world, game.events)
    game.inputSystem:setRecovery(game.recovery)
    game.combatFeedback = CombatFeedback.createCombatFeedback(game.world, game.events)
    game.events:on("StoryItemUseRequest", function(data)
        game:handleStoryItemUse(data)
    end, 0)
    game.events:on("SearchRequest", function(data)
        game:handleSearchRequest(data)
    end, 0)

    game.events:on("DamageDealt", function() end)
    game.events:on("HealingApplied", function() end)
    game.events:on("EntityDied", function(data)
        if not data or not data.entity then return end
        for _, result in ipairs(game.world:query({"FootprintBlocker"})) do
            local blocker = result.components.FootprintBlocker
            if blocker and blocker.owner == data.entity then
                game.world:despawn(result.id, "footprint_owner_died")
            end
        end
        game.ruleEngine:removePassiveAbilities(data.entity)
        game.world:despawn(data.entity, "death")
    end, 5000)
    game.events:on("EntityDied", function(data)
        if not game.story or not data or not data.entity then return end
        local actor = data.actor or game.world:getComponent(data.entity, "Actor")
        if actor and actor.isBoss then
            game.story.wolfDefeated = true
            game.bossDefeated = true
            game.storyVictoryUntil = (game.storyClock or 0) + 2.5
            if game.bossSpawn then
                game.bossSpawn.entity, game.bossSpawn.entityId = nil, nil
            end
        end
    end, 9000)
    game.events:on("AbilityUsed", function(data)
        if data and data.abilityId then print("Used ability: " .. data.abilityId) end
    end)
    game.events:on("AbilityUseFailed", function(data)
        if data and data.reason then print("Ability failed: " .. data.reason) end
    end)
    game.events:on("BuffAdded", function(data)
        if data and data.buffId then print("Buff added: " .. data.buffId) end
    end)

    if game.story then
        game._storyAbilityStarts = {}
        game.events:on("PlayerTurnEnd", function()
            if not game.story or not game.story.advanceTurn then return end
            local wasPresent = game.story.omiPresent
            game.story:advanceTurn()
            if wasPresent ~= game.story.omiPresent and game.refreshStoryScene then
                game:refreshStoryScene()
            end
        end, 10000)
        game.events:on("AbilityUse", function(data)
            local actor = data and game.world:getComponent(data.entity, "Actor")
            if actor and actor.isBoss and data.abilityId
                and data.abilityId:match("^wolf_") then
                local pos = game.world:getComponent(data.entity, "Position")
                if pos then
                    game._storyAbilityStarts[data.entity] = {
                        x = pos.x, y = pos.y, abilityId = data.abilityId,
                    }
                end
            end
        end, -100)
        game.events:on("AbilityUsed", function(data)
            local abilityId = data and data.abilityId
            local entityId = data and data.entity
            local actor = entityId and game.world:getComponent(entityId, "Actor")
            if not actor or not actor.isBoss or not abilityId or not abilityId:match("^wolf_") then
                return
            end
            local start = game._storyAbilityStarts[entityId]
            game._storyAbilityStarts[entityId] = nil
            local pos = game.world:getComponent(entityId, "Position")
            local action = abilityId == "wolf_howl" and "howl"
                or abilityId == "wolf_pounce" and "pounce" or "claw"
            local duration = action == "howl" and 0.90 or 0.82
            game.storyAction = {
                entity = entityId,
                action = action,
                elapsed = 0,
                duration = duration,
                startX = start and start.x or (pos and pos.x),
                startY = start and start.y or (pos and pos.y),
                targetX = data.targetX,
                targetY = data.targetY,
                landingX = pos and pos.x,
                landingY = pos and pos.y,
                impactAt = action == "pounce" and 0.70 or action == "claw" and 0.55 or nil,
            }
            game:playStoryCue(action)
        end, 100)
        game.events:on("AbilityUseFailed", function(data)
            if data and data.entity then game._storyAbilityStarts[data.entity] = nil end
        end, 100)
    end

    if game.bossSpawn and game.bossSpawn.direction then
        game.events:emit("BossHint", {
            entity = game.bossSpawn.entity,
            direction = game.bossSpawn.direction,
        })
    end
end

return game