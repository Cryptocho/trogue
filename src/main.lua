-- Trogue ECS Demo - Main Entry Point
local ECS = require("src.core.ecs")
local EventBusModule = require("src.core.events")
local PrototypeManagerModule = require("src.utils.prototype")
local RuleEngineModule = require("src.core.rule_engine")
local TurnSystem = require("src.systems.turn")
local MovementSystem = require("src.systems.movement")
local CombatSystem = require("src.systems.combat")
local AISystem = require("src.systems.ai")
local InputSystem = require("src.systems.input")
local MapRenderer = require("src.systems.map_renderer")
local RenderSystem = require("src.systems.render")
local WeaponSystem = require("src.systems.weapon_system")
local InventorySystemModule = require("src.systems.inventory_system")
local MapGenerator = require("src.utils.map_generator")
local TweenSystem = require("src.systems.tween_system")
local InventoryUI = require("src.systems.inventory_ui")
local FogOfWar = require("src.systems.fog_of_war")
local Greatsword = require("src.core.greatsword")
local WolfAbilities = require("src.core.wolf_abilities")
local BossPlacement = require("src.core.boss_placement")
local ForestPassage = require("src.core.forest_passage")
local tileHasBlocker = require("src.core.occupancy").tileHasBlocker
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

local function createSystemInstance(systemDefinition)
    return copyTable(systemDefinition)
end

local RUN_STATE_FIELDS = {
    "world", "events", "prototypes", "turnSystem", "inputSystem", "ruleEngine",
    "progression", "recovery", "combatFeedback", "weaponSystem", "selectedAbility",
    "inventoryVisible", "gameState", "runId", "enemiesKilled", "bossDefeated",
    "levelReached", "turnCount", "runSummary", "bossSpawn", "visibleBoss",
    "bossSighted", "currentMapType", "churchEntrancePos", "villageEntrancePos", "playerReturnPos",
    "lastMapData", "lastEnemySpawns", "forestState", "initialItemSpawnCount",
    "lastCameraX", "lastCameraY", "lastWorldScale", "lastWorldWidth", "lastWorldHeight", "playerId",
    "hoveredTile", "hoveredEntity", "_blockedChurchEntry", "_blockedVillageEntry",
    "savedFogViewRange",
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
    playerReturnPos = nil,
    lastMapData = nil,
    lastEnemySpawns = nil,
    forestState = nil,
    forestItemTypes = FOREST_ITEM_TYPES,
    initialItemSpawnCount = 0,
    smokeMode = false,
    runtimeSmoke = nil,
    lastWorldScale = nil,
    lastWorldWidth = nil,
    lastWorldHeight = nil,
}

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
    self.selectedAbility = nil
    self.hoveredTile = nil
    self.hoveredEntity = nil
end

function game:_clearTransitionTransients()
    self:cancelWorldInput()
    self.inventoryVisible = false
    self._blockedChurchEntry = false
    self._blockedVillageEntry = false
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
        input._playerTurnEndRequested = false
        input.showInventoryUI = false
        input:clearRenderedCamera()
    end
    if self.characterModal then self.characterModal:reset() end
    InventoryUI:resetCursor()
end

function game:_captureForestState(mapRenderer, fogOfWar, playerId)
    local state = {
        mapData = copyMapData(mapRenderer.savedMapData),
        treeVariantMap = copyTable(mapRenderer.treeVariantMap),
        grassVariantMap = copyTable(mapRenderer.grassVariantMap),
        bushVariantMap = copyTable(mapRenderer.bushVariantMap),
        explored = fogOfWar and copyTable(fogOfWar.explored) or nil,
        entities = {},
        entityIds = {}, -- Parallel array: entities stays a list of plain component tables.
        bossId = self.bossSpawn and (self.bossSpawn.entity or self.bossSpawn.entityId),
    }
    if not state.mapData then return nil end

    local entityStorage = self.world:getEntities()
    for _, result in ipairs(self.world:query({"Position"})) do
        if result.id ~= playerId then
            local components = entityStorage[result.id]
            if components and not components.ShouldDespawn then
                local snapshot = copyTable(components)
                snapshot.PositionTween = nil
                snapshot.ShouldDespawn = nil
                state.entities[#state.entities + 1] = snapshot
                state.entityIds[#state.entities] = result.id
                self.world:despawn(result.id, "map_switch")
            end
        end
    end
    self.world:processDespawns()
    return state
end

function game:_restoreForestEntities(state)
    local restored = {}
    for index, components in ipairs(state.entities) do
        restored[state.entityIds[index]] = self.world:spawn(copyTable(components))
    end
    if self.bossSpawn then
        self.bossSpawn.entity = restored[state.bossId]
        self.bossSpawn.entityId = restored[state.bossId]
    end

    -- Resolve references only once every source exists, including self-buffs,
    -- cross-actor buffs and effects still ticking on the persistent player.
    for _, buffs in pairs(self.world:getComponentStorage("Buffs") or {}) do
        for _, buff in pairs(buffs.activeBuffs or {}) do
            if restored[buff.source] then buff.source = restored[buff.source] end
        end
    end
end

function game:failRuntimeSmoke(message)
    if self.runtimeSmokeFailed then return end
    self.runtimeSmokeFailed = true
    print("Runtime smoke failed: " .. tostring(message))
    love.event.quit(1)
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
        local centerX, centerY = 30, 30
        local bestX, bestY, bestDist = nil, nil, math.huge
        if entrance then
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
        end
        -- The Thorsby trailhead is placed relative to the player's spawn tile.
        local villageEntrance = (entrance and bestX)
            and ForestPassage.placeVillageEntrance(mapData, enemySpawns, entrance,
                {x = bestX, y = bestY})
        if not entrance then
            lastReason = "generated forest has no safe church entrance"
        elseif not bestX then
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
                    }
                end
                lastReason = "generated forest cannot place a reachable Mad Blue Wolf: "
                    .. tostring(bossReason)
            end
        end
    return nil, string.format("Unable to generate a valid forest after %d attempts: %s",
        FOREST_GENERATION_ATTEMPTS, lastReason)
end

function game:initializeFreshRun()
    local previous = {}
    for _, field in ipairs(RUN_STATE_FIELDS) do previous[field] = self[field] end
    local nextRunId = (self.runId or 0) + 1

    if self.smokeMode then
        math.randomseed(4122026 + nextRunId)
    else
        math.randomseed(os.time() + nextRunId)
    end
    local forestCandidate, generationReason = self:generateForestCandidate()
    if not forestCandidate then return false, generationReason end

    self:_clearTransitionTransients()
    self.currentMapType = "forest"
    self.churchEntrancePos = {x = 25, y = 25}
    self.villageEntrancePos = nil
    self.playerReturnPos = nil
    self.lastMapData = nil
    self.lastEnemySpawns = nil
    self.forestState = nil
    self.initialItemSpawnCount = 0
    self.lastCameraX = nil
    self.lastCameraY = nil
    self.lastWorldScale = nil
    self.lastWorldWidth = nil
    self.lastWorldHeight = nil
    self.selectedAbility = nil
    self.inventoryVisible = false
    self.visibleBoss = nil
    self.bossSighted = false
    self.bossSpawn = nil
    self.bossDefeated = false
    self.enemiesKilled = 0
    self.levelReached = 1
    self.turnCount = 1
    self.runSummary = nil
    self.savedFogViewRange = nil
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
    self.prototypes:load("src.data.prototypes.entities")
    self.ruleEngine = RuleEngineModule.createRuleEngine(self.world, self.events)
    self.world.ruleEngine = self.ruleEngine
    Greatsword.register(self.ruleEngine)
    WolfAbilities.register(self.ruleEngine)

    local ok, initError = pcall(initGameWorld, nextRunId, forestCandidate)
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

    game.gameHUD = GameHUD.create()
    game.characterModal = CharacterModal.create()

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
    -- Keep polling as a fallback for window managers that miss text input callbacks.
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

    if game.world then
        if isGameplayAllowed() then
            game.world:update(dt)
        end
        game.world:processDespawns()

        if isGameplayAllowed() then
            local mapRenderer = game:getSystem("MapRenderer")
            local players = game.world:query({"Player", "Position"})
            if #players > 0 and mapRenderer then
                local pos = players[1].components.Position
                if game.currentMapType == "forest" then
                    if mapRenderer.entrancePos and pos.x == mapRenderer.entrancePos.x and
                       pos.y == mapRenderer.entrancePos.y then
                        if not game._blockedChurchEntry then game:loadChurchMap() end
                    else
                        game._blockedChurchEntry = false
                    end
                    if game.currentMapType == "forest" and mapRenderer.villageEntrancePos
                       and pos.x == mapRenderer.villageEntrancePos.x
                       and pos.y == mapRenderer.villageEntrancePos.y then
                        if not game._blockedVillageEntry then game:loadVillageMap() end
                    else
                        game._blockedVillageEntry = false
                    end
                elseif game.currentMapType == "church" then
                    local exitPos = mapRenderer.exitPos
                    if exitPos and pos.x == exitPos.x and pos.y == exitPos.y then
                        game:returnFromChurch()
                    end
                elseif game.currentMapType == "village" then
                    local exitPos = mapRenderer.exitPos
                    if exitPos and pos.x == exitPos.x and pos.y == exitPos.y then
                        game:returnFromVillage()
                    end
                end
            end
            game:updateVisibleBoss()
        else
            game.visibleBoss = nil
        end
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

function game:loadChurchMap()
    if self.currentMapType ~= "forest" then return end
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end

    local mapRenderer = self:getSystem("MapRenderer")
    if not mapRenderer then return end
    -- The forest is frozen inside the church. Reserve a landing before
    -- despawning anything, while the live spatial index can check blockers.
    local safeReturnPos = ForestPassage.findReturnTile(
        mapRenderer.savedMapData, mapRenderer.entrancePos or self.churchEntrancePos,
        function(x, y) return tileHasBlocker(self.world, players[1].id, x, y) end)
    if not safeReturnPos then
        -- Stay in the intact forest; retry only after stepping off and back on.
        self._blockedChurchEntry = true
        return false
    end

    local fogOfWar = self:getSystem("FogOfWar")
    local forestState = self:_captureForestState(mapRenderer, fogOfWar, players[1].id)
    if not forestState then return end

    self.playerReturnPos = safeReturnPos
    self.forestState = forestState
    self.lastMapData = copyMapData(forestState.mapData)
    self.visibleBoss = nil
    if self.bossSpawn then
        self.bossSpawn.entity, self.bossSpawn.entityId = nil, nil
    end

    local mapData = MapGenerator.generateMap("church", 30, 32)
    local spawnX, spawnY = 15, 28
    for y, row in ipairs(mapData) do
        for x = 1, #row do
            if row:sub(x, x) == "E" then
                spawnX = x
                spawnY = y - 1
                break
            end
        end
    end

    mapRenderer:loadMap(mapData)
    local churchPosition = {x = spawnX, y = spawnY}
    self.world:setComponent(players[1].id, "Position", churchPosition)
    self:_clearTransitionTransients()
    self:_resetPositionTween(players[1].id, churchPosition)

    if fogOfWar then
        fogOfWar:loadMap(mapRenderer.width, mapRenderer.height)
        fogOfWar:update(self.world, 0)
    end
    self.currentMapType = "church"
    self.lastCameraX = nil
    self.lastCameraY = nil
    print("Entered church")
end

function game:returnFromChurch()
    if self.currentMapType ~= "church" or not self.playerReturnPos or not self.forestState then return end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end
    local mapRenderer = self:getSystem("MapRenderer")
    if not mapRenderer then return end

    local state = self.forestState
    local mapData = copyMapData(state.mapData)
    local returnPos = copyTable(self.playerReturnPos)

    mapRenderer:loadMap(mapData)
    mapRenderer.savedMapData = copyMapData(mapData)
    mapRenderer.treeVariantMap = copyTable(state.treeVariantMap)
    mapRenderer.grassVariantMap = copyTable(state.grassVariantMap)
    mapRenderer.bushVariantMap = copyTable(state.bushVariantMap)

    self:_restoreForestEntities(state)

    self.world:setComponent(players[1].id, "Position", returnPos)
    self:_clearTransitionTransients()
    self:_resetPositionTween(players[1].id, returnPos)
    self.currentMapType = "forest"
    self.lastMapData = copyMapData(mapData)

    local fogOfWar = self:getSystem("FogOfWar")
    if fogOfWar then
        fogOfWar:loadMap(mapRenderer.width, mapRenderer.height)
        fogOfWar.explored = copyTable(state.explored or fogOfWar.explored)
        fogOfWar:update(self.world, 0)
    end
    self:updateVisibleBoss()

    self.forestState = nil
    self.playerReturnPos = nil
    self.lastCameraX = nil
    self.lastCameraY = nil
    print("Returned to forest")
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

function game:loadVillageMap()
    if self.currentMapType ~= "forest" then return end
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end

    local mapRenderer = self:getSystem("MapRenderer")
    if not mapRenderer then return end
    local entrance = mapRenderer.villageEntrancePos or self.villageEntrancePos
    if not entrance then return end
    -- Freeze the forest like the church does; reserve a landing next to the
    -- trailhead before despawning anything.
    local safeReturnPos = ForestPassage.findReturnTile(
        mapRenderer.savedMapData, entrance,
        function(x, y) return tileHasBlocker(self.world, players[1].id, x, y) end)
    if not safeReturnPos then
        self._blockedVillageEntry = true
        return false
    end

    local fogOfWar = self:getSystem("FogOfWar")
    local forestState = self:_captureForestState(mapRenderer, fogOfWar, players[1].id)
    if not forestState then return end

    self.playerReturnPos = safeReturnPos
    self.forestState = forestState
    self.lastMapData = copyMapData(forestState.mapData)
    self.visibleBoss = nil
    if self.bossSpawn then
        self.bossSpawn.entity, self.bossSpawn.entityId = nil, nil
    end

    local mapData = MapGenerator.generateMap("thorsby", Thorsby.width, Thorsby.height)
    local spawnX, spawnY = nil, nil
    for y, row in ipairs(mapData) do
        for x = 1, #row do
            if row:sub(x, x) == "E" then
                spawnX, spawnY = x, y - 1
                break
            end
        end
        if spawnX then break end
    end
    if not spawnX then return end

    mapRenderer:loadMap(mapData, "thorsby")
    local villagePosition = {x = spawnX, y = spawnY}
    self.world:setComponent(players[1].id, "Position", villagePosition)
    self:_clearTransitionTransients()
    self:_resetPositionTween(players[1].id, villagePosition)
    self:spawnVillageNpcs()

    if fogOfWar then
        -- Thorsby is a known, safe clearing: show the whole village instead of
        -- a 15x15 keyhole, and restore the forest's view range on the way out.
        self.savedFogViewRange = fogOfWar.viewRange
        fogOfWar:loadMap(mapRenderer.width, mapRenderer.height)
        fogOfWar.viewRange = math.max(mapRenderer.width, mapRenderer.height)
        fogOfWar:update(self.world, 0)
    end
    self.currentMapType = "village"
    self.lastCameraX = nil
    self.lastCameraY = nil
    print("Entered Thorsby")
end

function game:returnFromVillage()
    if self.currentMapType ~= "village" or not self.playerReturnPos or not self.forestState then return end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end
    local mapRenderer = self:getSystem("MapRenderer")
    if not mapRenderer then return end

    local state = self.forestState
    local mapData = copyMapData(state.mapData)
    local returnPos = copyTable(self.playerReturnPos)

    -- Drop the village's static villagers before restoring the forest snapshot.
    local playerId = players[1].id
    for _, result in ipairs(self.world:query({"Position"})) do
        if result.id ~= playerId then
            self.world:despawn(result.id, "map_switch")
        end
    end
    self.world:processDespawns()

    mapRenderer:loadMap(mapData)
    mapRenderer.savedMapData = copyMapData(mapData)
    mapRenderer.treeVariantMap = copyTable(state.treeVariantMap)
    mapRenderer.grassVariantMap = copyTable(state.grassVariantMap)
    mapRenderer.bushVariantMap = copyTable(state.bushVariantMap)

    self:_restoreForestEntities(state)

    self.world:setComponent(playerId, "Position", returnPos)
    self:_clearTransitionTransients()
    self:_resetPositionTween(playerId, returnPos)
    self.currentMapType = "forest"
    self.lastMapData = copyMapData(mapData)

    local fogOfWar = self:getSystem("FogOfWar")
    if fogOfWar then
        fogOfWar:loadMap(mapRenderer.width, mapRenderer.height)
        fogOfWar.explored = copyTable(state.explored or fogOfWar.explored)
        fogOfWar.viewRange = self.savedFogViewRange or fogOfWar.viewRange
        self.savedFogViewRange = nil
        fogOfWar:update(self.world, 0)
    end
    self:updateVisibleBoss()

    self.forestState = nil
    self.playerReturnPos = nil
    self.lastCameraX = nil
    self.lastCameraY = nil
    print("Returned to forest from Thorsby")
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
            if game.currentMapType == "village" and mapRenderer then
                -- Thorsby is fully revealed, so clamp the 32x18 frame inside
                -- the authored map instead of showing the void past its edge.
                local halfWidth = (Viewport.WIDTH / Viewport.worldScale()) / (2 * Config.TILE_SIZE)
                local halfHeight = (Viewport.HEIGHT / Viewport.worldScale()) / (2 * Config.TILE_SIZE)
                cameraX = math.max(halfWidth + 0.5,
                    math.min(mapRenderer.width - halfWidth + 0.5, cameraX))
                cameraY = math.max(halfHeight + 0.5,
                    math.min(mapRenderer.height - halfHeight + 0.5, cameraY))
            end
        else
            -- Player dead or not found, keep last rendered position.
            cameraX = game.lastCameraX or (mapRenderer and math.max(1, mapRenderer.width / 2) or 0)
            cameraY = game.lastCameraY or 0
        end
        
        -- Unexplored tiles leave the native backdrop untouched.
        local screenWidth, screenHeight = Viewport.WIDTH, Viewport.HEIGHT
        Skin.drawTexture("texVoid", 0, 0, screenWidth, screenHeight, 1)
        local worldScale = Viewport.worldScale()
        local offsetX, offsetY = Coordinates.cameraOffsets(
            cameraX, cameraY, screenWidth, screenHeight, worldScale
        )
        local rawMouseX, rawMouseY = love.mouse.getPosition()
        local mouseX, mouseY =
            Viewport.mouseToLogical(rawMouseX, rawMouseY, love.graphics)
        local pointerBlocked = not isGameplayAllowed() or game.inventoryVisible
            or (game.characterModal and game.characterModal:isOpen())
            or not mouseX or isWorldPointerBlocked(mouseX, mouseY)

        love.graphics.push()
        love.graphics.scale(worldScale)
        -- Draw map tiles
        local fogOfWar = game:getSystem("FogOfWar")
        local function visible(tileX, tileY)
            return not fogOfWar or fogOfWar:isVisible(tileX, tileY)
        end
        if mapRenderer then
            mapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar)
        end
        
        -- Draw trees and entities sorted by y coordinate
        local renderSystem = game:getSystem("RenderSystem")
        if mapRenderer and renderSystem then
            -- Ground loot stays above floor tiles but below trees and actors.
            renderSystem:drawGroundItems(game.world, offsetX, offsetY, fogOfWar)
            local trees = mapRenderer:getTreePositions(cameraX, cameraY, offsetX, offsetY)
            local entities = renderSystem:getEntityPositions(game.world)
            
            local mx = mouseX and mouseX / worldScale or -1
            local my = mouseY and mouseY / worldScale or -1

            -- Only visible sprites can fade foreground foliage. Loot draws
            -- under every tree; actors draw over trees on their own row.
            local protected = {}
            local function protect(tx, ty, width, height, actorRow)
                local x, y = RenderSystem.getSpriteDrawPosition(tx, ty, width, height)
                protected[#protected + 1] = {
                    x = x + offsetX, y = y + offsetY, row = actorRow,
                    w = width or Config.TILE_SIZE, h = height or Config.TILE_SIZE,
                }
            end
            local function protectPassage(passage)
                if passage and visible(passage.x, passage.y) then protect(passage.x, passage.y) end
            end
            protectPassage(mapRenderer.entrancePos)
            protectPassage(mapRenderer.villageEntrancePos)
            protectPassage(mapRenderer.exitPos)
            for _, item in ipairs(game.world:query({"Position", "InventoryItem"})) do
                local pos = item.components.Position
                if visible(pos.x, pos.y) then protect(pos.x, pos.y) end
            end
            
            -- Group by y: trees[y] and ents[y]
            local treesByY = {}
            local entsByY = {}
            local allY = {}
            
            for _, tree in ipairs(trees) do
                local y = tree.y
                if not treesByY[y] then treesByY[y] = {}; allY[y] = true end
                table.insert(treesByY[y], tree)
            end
            for _, entity in ipairs(entities) do
                local y = entity.logicY
                if entity.isPlayer or visible(entity.logicX, y) then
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
            
            -- Draw by y level: trees first, then entities (entities on top)
            for _, y in ipairs(yList) do
                -- Draw trees at this y
                local treeGroup = treesByY[y]
                if treeGroup then
                    for _, tree in ipairs(treeGroup) do
                        -- Skip trees in unexplored areas
                        local treeFogAlpha = fogOfWar and fogOfWar:getFogAlpha(tree.x, tree.y) or 0
                        if treeFogAlpha < 1.0 then
                            local alpha = 1 - treeFogAlpha
                            local right, bottom = tree.drawX + tree.w, tree.drawY + tree.h
                            for _, box in ipairs(protected) do
                                if (not box.row or box.row < y)
                                    and box.x < right and box.x + box.w > tree.drawX
                                    and box.y < bottom and box.y + box.h > tree.drawY then
                                    -- Extra clearance for the face, not just a
                                    -- clipped foot, a ground item or a hover.
                                    if box.row and tree.drawY < box.y + box.h / 2
                                        and tree.drawX < box.x + box.w * 0.75
                                        and right > box.x + box.w * 0.25 then
                                        alpha = math.min(alpha, 0.16)
                                        break
                                    end
                                    alpha = math.min(alpha, 0.3)
                                end
                            end
                            if not pointerBlocked and mx >= tree.drawX and mx < right
                                and my >= tree.drawY and my < bottom then
                                alpha = math.min(alpha, 0.3)
                            end
                            
                            mapRenderer:drawSingleTree(tree, alpha)
                        end
                    end
                end
                
                -- Draw entities at this y
                local entGroup = entsByY[y]
                if entGroup then
                    for _, entity in ipairs(entGroup) do
                        renderSystem:drawSingleEntity(entity, offsetX, offsetY, fogOfWar)
                    end
                end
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
    if self.gameHUD then self.gameHUD:draw(self) end
    if self.characterModal and self.characterModal:isOpen() then
        self.characterModal:draw(self, self.progression)
    end
end

function game:getPlayerId()
    if not self.world then return nil end
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return nil end
    return players[1].id
end

local function handleWorldKey(key, scancode, isrepeat)
    if game.inputSystem then
        game.inputSystem:handleKey(key, scancode, isrepeat)
        game.selectedAbility = game.inputSystem:getPendingAbility()
    end
end

function love.keypressed(key, scancode, isrepeat)
    if key == "tab" or key == "i" then
        local latch = "_down_" .. key
        local alreadyDown = game[latch]
        game[latch] = true
        if isrepeat or alreadyDown then return end
        if game.characterModal and game.characterModal:isOpen() then
            if key == "tab" then game.characterModal:handleKey("tab") end
            return
        end
        if isGameplayAllowed() then game:setInventoryVisible(not game.inventoryVisible) end
        return
    elseif key == "p" then
        local alreadyDown = game._down_p
        game._down_p = true
        if isrepeat or alreadyDown then return end
    elseif isrepeat then
        return
    end

    if key == "escape" then
        if game.gameState ~= "playing" then
            love.event.quit(0)
            return
        end
        if game.characterModal and game.characterModal:isOpen() then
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

    if not isGameplayAllowed() then
        if game.runLifecycle and (key == "r" or key == "enter" or key == "return") then
            local lifecycleKey = key == "return" and "enter" or key
            local handled, reason = game.runLifecycle:handleKey(lifecycleKey)
            if not handled and reason then print(reason) end
        end
        return
    end

    if game.characterModal and game.characterModal:isOpen() then
        if key == "k" then
            game.characterModal:close()
        else
            game.characterModal:handleKey(key)
        end
        return
    end

    if key == "k" then
        game:openCharacterModal()
        return
    end

    if game.inventoryVisible then
        InventoryUI:handleKey(key, game.world)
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
    if isGameplayAllowed() and game.inventoryVisible then
        local logicalX, logicalY = Viewport.mouseToLogical(x, y, love.graphics)
        InventoryUI:handleMouseMoved(logicalX, logicalY)
    end
end

function love.mousepressed(x, y, button)
    if not isGameplayAllowed() then return end
    x, y = Viewport.mouseToLogical(x, y, love.graphics)
    if not x then return end
    local characterOpen = game.characterModal and game.characterModal:isOpen()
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

-- Get system by name
function game:getSystem(systemName)
    return self.world and self.world:getSystem(systemName) or nil
end

function initGameWorld(runId, candidate)
    local mapData, enemySpawns, itemSpawns = candidate.mapData,
        candidate.enemySpawns, candidate.itemSpawns
    local bestX, bestY = candidate.playerX, candidate.playerY
    local bossSpawn = candidate.bossSpawn
    game.churchEntrancePos = candidate.entrance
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
    local playerId = game:getPlayerId()
    if not playerId then error("Unable to spawn player in the generated forest") end
    game.playerId = playerId

    for _, spawn in ipairs(enemySpawns or {}) do
        game.prototypes:spawn(spawn.type, {Position = {x = spawn.x, y = spawn.y}})
    end
    local bossEntityId = game.prototypes:spawn("mad_blue_wolf", {
        Position = {x = bossSpawn.x, y = bossSpawn.y},
    })
    local bossActor = bossEntityId and game.world:getComponent(bossEntityId, "Actor")
    if not bossActor or bossActor.isBoss ~= true then
        error("Missing or invalid mad_blue_wolf boss prototype")
    end
    game.bossSpawn.entity = bossEntityId
    game.bossSpawn.entityId = bossEntityId
    game.initialItemSpawnCount = game:spawnGroundItems(itemSpawns)

    for entityId in pairs(game.world.components.Stats or {}) do
        game.ruleEngine:recalculateStats(entityId)
    end

    -- Each run owns fresh system tables. These modules contain per-world state
    -- and event listeners, so adding their singleton tables would leak across R.
    -- At equal priority, resolve buffered movement before sampling the visible
    -- field. Otherwise the first frame of a step paints the previous outer row.
    for _, definition in ipairs({
        MapRenderer, TurnSystem, InventorySystemModule, TweenSystem,
        MovementSystem, CombatSystem, WeaponSystem, InputSystem, FogOfWar, AISystem, RenderSystem,
    }) do
        game.world:addSystem(createSystemInstance(definition))
    end

    local mapRenderer = game:getSystem("MapRenderer")
    mapRenderer:loadMap(mapData)
    mapRenderer.savedMapData = copyMapData(mapData)

    local fogOfWar = game:getSystem("FogOfWar")
    fogOfWar:loadMap(mapRenderer.width, mapRenderer.height)

    game.turnSystem = game:getSystem("TurnSystem")
    game.inputSystem = game:getSystem("InputSystem")
    game.weaponSystem = game:getSystem("WeaponSystem")
    game.inputSystem:setTurnSystem(game.turnSystem)
    game.inputSystem:setRuleEngine(game.ruleEngine)
    game:getSystem("MovementSystem"):setRuleEngine(game.ruleEngine)
    game:getSystem("InventorySystem"):setRuleEngine(game.ruleEngine)
    game:getSystem("AISystem"):setRuleEngine(game.ruleEngine)

    local inventorySystem = game:getSystem("InventorySystem")
    local initializedLoadout = inventorySystem:initializePlayerLoadout(playerId)
    if not initializedLoadout then error("Unable to initialize the player starter loadout") end

    game.progression = Progression.create(game.world, game.events, game.ruleEngine)
    game.recovery = Recovery.create(game.world, game.events)
    game.inputSystem:setRecovery(game.recovery)
    game.combatFeedback = CombatFeedback.createCombatFeedback(game.world, game.events)

    game.events:on("DamageDealt", function() end)
    game.events:on("HealingApplied", function() end)
    game.events:on("EntityDied", function(data)
        if not data or not data.entity then return end
        game.ruleEngine:removePassiveAbilities(data.entity)
        game.world:despawn(data.entity, "death")
    end, 5000)
    game.events:on("AbilityUsed", function(data)
        if data and data.abilityId then print("Used ability: " .. data.abilityId) end
    end)
    game.events:on("AbilityUseFailed", function(data)
        if data and data.reason then print("Ability failed: " .. data.reason) end
    end)
    game.events:on("BuffAdded", function(data)
        if data and data.buffId then print("Buff added: " .. data.buffId) end
    end)

    if game.bossSpawn.direction then
        game.events:emit("BossHint", {
            entity = game.bossSpawn.entity,
            direction = game.bossSpawn.direction,
        })
    end
end

return game