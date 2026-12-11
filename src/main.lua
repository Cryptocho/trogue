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
local Progression = require("src.core.progression")
local Recovery = require("src.systems.recovery")
local CombatFeedback = require("src.systems.combat_feedback")
local RunLifecycle = require("src.core.run_lifecycle")
local GameHUD = require("src.ui.game_hud")
local CharacterModal = require("src.ui.character_modal")


local TILE_BUSH = 10

-- Load configuration
local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Viewport = require("src.ui.viewport")
local RuntimeSmoke = require("src.runtime_smoke")

local FOREST_ITEM_TYPES = {
    "weapon_shortsword",
    "weapon_battle_axe",
    "equipment_leather_armor",
    "equipment_iron_helmet",
    "consumable_bandage",
    "consumable_health_potion",
    "consumable_energy_potion",
}

local ADJACENT_FOREST_DIRECTIONS = {
    {dx = 0, dy = -1},
    {dx = 1, dy = 0},
    {dx = 0, dy = 1},
    {dx = -1, dy = 0},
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

local function findAdjacentForestReturnTile(mapData, entrancePos, blockedPositions)
    if not mapData or not entrancePos then return nil end
    for _, direction in ipairs(ADJACENT_FOREST_DIRECTIONS) do
        local x = entrancePos.x + direction.dx
        local y = entrancePos.y + direction.dy
        local row = mapData[y]
        local key = x .. "," .. y
        if row and (row:sub(x, x) == "." or row:sub(x, x) == ",") and
           not (blockedPositions and blockedPositions[key]) then
            return {x = x, y = y}
        end
    end
    return nil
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
-- Resize normal launches to a useful window without changing the display mode.
-- The smoke startup option uses this exact path; ordinary --smoke stays 640x480.
local function applyStartupWindowSize()
    local window = love and love.window
    if not window or type(window.setMode) ~= "function"
        or type(window.getDesktopDimensions) ~= "function" then
        return false
    end

    local display = type(window.getDisplayIndex) == "function"
        and window.getDisplayIndex() or 1
    local ok, desktopWidth, desktopHeight = pcall(window.getDesktopDimensions, display)
    if not ok then return false end

    local width, height = Viewport.startupSize(desktopWidth, desktopHeight)
    local modeOK, result = pcall(window.setMode, width, height, {
        resizable = true,
        minwidth = 320,
        minheight = 240,
    })
    if not modeOK or result == false then return false end

    if type(desktopWidth) == "number" and type(desktopHeight) == "number"
        and type(window.setPosition) == "function" then
        pcall(window.setPosition,
            math.floor((desktopWidth - width) / 2),
            math.floor((desktopHeight - height) / 2),
            display
        )
    end
    return true
end

local function createSystemInstance(systemDefinition)
    return copyTable(systemDefinition)
end

local RUN_STATE_FIELDS = {
    "world", "events", "prototypes", "turnSystem", "inputSystem", "ruleEngine",
    "progression", "recovery", "combatFeedback", "weaponSystem", "selectedAbility",
    "inventoryVisible", "gameState", "runId", "enemiesKilled", "bossDefeated",
    "levelReached", "turnCount", "runSummary", "bossSpawn", "visibleBoss",
    "bossSighted", "currentMapType", "churchEntrancePos", "playerReturnPos",
    "lastMapData", "lastEnemySpawns", "forestState", "initialItemSpawnCount",
    "lastCameraX", "lastCameraY", "lastWorldScale", "lastWorldWidth", "lastWorldHeight", "playerId",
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
    startupWindowSmokeMode = false,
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

function game:_clearTransitionTransients()
    self.selectedAbility = nil
    self.inventoryVisible = false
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
        if input.cancelAim then input:cancelAim() end
        if input.stopAutoMove then input:stopAutoMove() end
        if input.flushKeyBuffer then input:flushKeyBuffer() end
        input.pendingClickTarget = nil
        input.keyBuffer = {}
        input.keyBufferTimer = 0
        input.aimMode = false
        input.pendingAbilityId = nil
        input.pendingActionToken = nil
        input._playerTurnEndRequested = false
        input.showInventoryUI = false
        input.autoMoveActive = false
        input.autoMovePath = nil
        input.autoMoveTarget = nil
        input.autoMoveIndex = 1
        input.autoMovePlayerId = nil
        input._pendingAutoMove = nil
        if input.clearRenderedCamera then input:clearRenderedCamera() end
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
                self.world:despawn(result.id, "map_switch")
            end
        end
    end
    self.world:processDespawns()
    return state
end

function game:failRuntimeSmoke(message)
    if self.runtimeSmokeFailed then return end
    self.runtimeSmokeFailed = true
    print("Runtime smoke failed: " .. tostring(message))
    love.event.quit(1)
end

function game:initializeFreshRun()
    local previous = {}
    for _, field in ipairs(RUN_STATE_FIELDS) do previous[field] = self[field] end
    local nextRunId = (self.runId or 0) + 1

    self:_clearTransitionTransients()
    self.currentMapType = "forest"
    self.churchEntrancePos = {x = 25, y = 25}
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
    self.gameState = "playing"
    self.weaponSystem = nil
    self.turnSystem = nil
    self.inputSystem = nil
    self.progression = nil
    self.recovery = nil
    self.combatFeedback = nil
    self.playerId = nil

    if self.smokeMode then
        math.randomseed(4122026 + nextRunId)
    else
        math.randomseed(os.time() + nextRunId)
    end

    self.world = ECS.createWorld()
    self.events = EventBusModule.createEventBus()
    self.world.eventBus = self.events
    self.prototypes = PrototypeManagerModule.createPrototypeManager(self.world)
    self.prototypes:load("src.data.prototypes.entities")
    self.ruleEngine = RuleEngineModule.createRuleEngine(self.world, self.events)
    self.world.ruleEngine = self.ruleEngine
    Greatsword.register(self.ruleEngine)
    WolfAbilities.register(self.ruleEngine)

    local ok, result = pcall(initGameWorld, nextRunId)
    if not ok then
        for _, field in ipairs(RUN_STATE_FIELDS) do self[field] = previous[field] end
        return false, tostring(result)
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
    game.startupWindowSmokeMode = game.smokeMode
        and hasCommandLineFlag("--smoke-startup-window", args)
    if not game.smokeMode or game.startupWindowSmokeMode then
        applyStartupWindowSize()
    end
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
    if visible and (not isGameplayAllowed() or
        (self.characterModal and self.characterModal:isOpen())) then
        return false
    end
    self.inventoryVisible = visible
    if self.inputSystem then self.inputSystem.showInventoryUI = visible end
    if not visible then InventoryUI:resetCursor() end
    return true
end

function game:openCharacterModal()
    if not isGameplayAllowed() or not self.characterModal then return false end
    if self.inventoryVisible then self:setInventoryVisible(false) end
    if self.inputSystem then
        if self.inputSystem.cancelAim then self.inputSystem:cancelAim() end
        if self.inputSystem.stopAutoMove then self.inputSystem:stopAutoMove() end
        if self.inputSystem.flushKeyBuffer then self.inputSystem:flushKeyBuffer() end
    end
    self.selectedAbility = nil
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
                        game:loadChurchMap()
                    end
                elseif game.currentMapType == "church" then
                    local exitPos = mapRenderer.exitPos
                    if exitPos and pos.x == exitPos.x and pos.y == exitPos.y then
                        game:returnFromChurch()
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

    if game.combatFeedback then game.combatFeedback:update(dt) end
    if game.smokeMode and game.runtimeSmoke then RuntimeSmoke.afterUpdate(game) end
end

function game:loadChurchMap()
    if self.currentMapType ~= "forest" then return end
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end

    local mapRenderer = self:getSystem("MapRenderer")
    if not mapRenderer then return end
    local fogOfWar = self:getSystem("FogOfWar")
    local forestState = self:_captureForestState(mapRenderer, fogOfWar, players[1].id)
    if not forestState then return end
    local blockedReturnTiles = {}
    for _, components in ipairs(forestState.entities) do
        local position = components.Position
        if position and (components.Actor or components.Solid) then
            blockedReturnTiles[position.x .. "," .. position.y] = true
        end
    end
    local safeReturnPos = findAdjacentForestReturnTile(
        forestState.mapData, self.churchEntrancePos, blockedReturnTiles)
    if not safeReturnPos then
        for _, components in ipairs(forestState.entities) do
            self.world:spawn(copyTable(components))
        end
        error("Forest church entrance has no safe adjacent return tile")
    end

    self.playerReturnPos = safeReturnPos
    self.forestState = forestState
    self.lastMapData = copyMapData(forestState.mapData)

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

    if fogOfWar then fogOfWar:loadMap(mapRenderer.width, mapRenderer.height) end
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
    local returnRow = mapData[returnPos.y]
    if not returnRow or (returnRow:sub(returnPos.x, returnPos.x) ~= "." and
                         returnRow:sub(returnPos.x, returnPos.x) ~= ",") then
        error("Saved forest return tile is no longer passable")
    end

    mapRenderer:loadMap(mapData)
    mapRenderer.savedMapData = copyMapData(mapData)
    mapRenderer.treeVariantMap = copyTable(state.treeVariantMap)
    mapRenderer.grassVariantMap = copyTable(state.grassVariantMap)
    mapRenderer.bushVariantMap = copyTable(state.bushVariantMap)

    for _, components in ipairs(state.entities) do
        self.world:spawn(copyTable(components))
    end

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

    self.forestState = nil
    self.playerReturnPos = nil
    self.lastCameraX = nil
    self.lastCameraY = nil
    print("Returned to forest")
end


function love.draw()
    if game.world then
        -- Get camera position from player
        local cameraX, cameraY = nil, nil
        local mapRenderer = game:getSystem("MapRenderer")
        local players = game.world:query({"Player", "Position"})
        if #players > 0 then
            local pos = players[1].components.Position
            local tween = players[1].components.PositionTween
            -- Use tweened visual position if currently moving, else logic position
            if tween and tween.active then
                cameraX = tween.visualX
                cameraY = tween.visualY
            else
                cameraX = pos.x
                cameraY = pos.y
            end
        else
            -- Player dead or not found, keep last rendered position.
            cameraX = game.lastCameraX or (mapRenderer and math.max(1, mapRenderer.width / 2) or 0)
            cameraY = game.lastCameraY or 0
        end
        
        -- Clear screen with black
        love.graphics.clear(0, 0, 0, 1)
        
        local screenWidth = love.graphics.getWidth()
        local screenHeight = love.graphics.getHeight()
        local worldScale = Viewport.worldScale(screenWidth, screenHeight)

        -- Center the logical world transform using the same scale used to draw it.
        local offsetX = screenWidth / 2 / worldScale - cameraX * Config.TILE_SIZE - Config.TILE_SIZE / 2
        local offsetY = screenHeight / 2 / worldScale - cameraY * Config.TILE_SIZE - Config.TILE_SIZE / 2

        love.graphics.push()
        love.graphics.scale(worldScale)
        -- Draw map tiles
        local fogOfWar = game:getSystem("FogOfWar")
        if mapRenderer then
            mapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar, worldScale)
        end
        
        -- Draw trees and entities sorted by y coordinate
        local renderSystem = game:getSystem("RenderSystem")
        if mapRenderer and renderSystem then
            -- Ground loot stays above floor tiles but below trees and actors.
            renderSystem:drawGroundItems(game.world, offsetX, offsetY, fogOfWar)
            local trees = mapRenderer:getTreePositions(cameraX, cameraY, worldScale)
            local entities = renderSystem:getEntityPositions(game.world)
            
            -- Get mouse screen position for hover transparency
            local mx, my = love.mouse.getPosition()
            mx = mx / worldScale
            my = my / worldScale
            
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
                            -- Check if player is behind this tree
                            local alpha = 1.0
                            for _, entity in ipairs(entities) do
                                if entity.isPlayer then
                                    local treeScreenX = tree.drawX
                                    local treeScreenY = tree.drawY
                                    local playerWx, playerWy = Coordinates.tileToWorld(entity.renderX, entity.renderY)
                                    local playerScreenX = playerWx + offsetX
                                    local playerScreenY = playerWy + offsetY
                                    
                                    local tv
                                    if tree.tileType == TILE_BUSH then
                                        tv = mapRenderer.bushVariants[tree.variant] or mapRenderer.bushVariants[1]
                                    else
                                        tv = mapRenderer.treeVariants[tree.variant] or mapRenderer.treeVariants[1]
                                    end
                                    if playerScreenX + Config.TILE_SIZE > treeScreenX and
                                       playerScreenX < treeScreenX + tv.regionW and
                                       playerScreenY + Config.TILE_SIZE > treeScreenY and
                                       playerScreenY < treeScreenY + tv.regionH then
                                            if entity.logicY < y then
                                                alpha = 0.3
                                                break
                                            end
                                    end
                                end
                            end
                            
                            -- Mouse hover transparency (check entire tree draw area)
                            local tvh
                            if tree.tileType == TILE_BUSH then
                                tvh = mapRenderer.bushVariants[tree.variant] or mapRenderer.bushVariants[1]
                            else
                                tvh = mapRenderer.treeVariants[tree.variant] or mapRenderer.treeVariants[1]
                            end
                            if mx >= tree.drawX and mx <= tree.drawX + tvh.regionW and
                               my >= tree.drawY and my <= tree.drawY + tvh.regionH then
                                alpha = 0.3
                            end

                            -- Apply fog dimming for explored but not visible
                            if treeFogAlpha > 0 then
                                alpha = math.min(alpha, 1 - treeFogAlpha)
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
        
        if renderSystem then
            renderSystem:drawHealthBars(game.world, offsetX, offsetY, fogOfWar)
            renderSystem:drawAimPreview(
                offsetX, offsetY, cameraX, cameraY, worldScale, screenWidth, screenHeight
            )
        end
        if game.combatFeedback then game.combatFeedback:drawWorld(offsetX, offsetY) end
        
        -- Pop transform and record the exact presented world transform for input.
        love.graphics.pop()
        game.lastCameraX = cameraX
        game.lastCameraY = cameraY
        game.lastWorldScale = worldScale
        game.lastWorldWidth = screenWidth
        game.lastWorldHeight = screenHeight
        if game.inputSystem and game.inputSystem.setRenderedCamera then
            game.inputSystem:setRenderedCamera(
                cameraX, cameraY, worldScale, screenWidth, screenHeight
            )
        end

        -- Draw UI
        game:drawUI()

        -- Inventory UI
        if game.inventoryVisible then
            InventoryUI:draw(game.world)
        end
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

    if not isGameplayAllowed() then
        if game.runLifecycle and (key == "r" or key == "enter" or key == "return") then
            local lifecycleKey = key == "return" and "enter" or key
            local handled, reason = game.runLifecycle:handleKey(lifecycleKey)
            if not handled and reason then print(reason) end
        end
        return
    end

    if game.characterModal and game.characterModal:isOpen() then
        if key == "escape" or key == "k" then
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
        if key == "escape" then
            game:setInventoryVisible(false)
        else
            InventoryUI:handleKey(key, game.world)
        end
        return
    end

    if key == "escape" and game.inputSystem and game.inputSystem:isInAimMode() then
        game.inputSystem:cancelAim()
        game.selectedAbility = nil
        return
    end
    if game.inputSystem then
        local slot = tonumber(key)
        if slot then
            local abilityId = game.inputSystem:getHotbarAbility(slot)
            if abilityId then game.selectedAbility = abilityId end
        end
        game.inputSystem:handleKey(key, scancode, isrepeat)
    end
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

function love.mousepressed(x, y, button)
    if game.characterModal and game.characterModal:isOpen() then
        game.characterModal:handleMouse(x, y, button, game, game.progression)
        return
    end
    if not isGameplayAllowed() then return end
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
    end
end

-- Get system by name
function game:getSystem(systemName)
    return self.world and self.world:getSystem(systemName) or nil
end

function initGameWorld(runId)
    local mapData, enemySpawns, itemSpawns = MapGenerator.generateMap("forest", 60, 60, {
        treeMinDist = 2.24,
        densityThreshold = 0.5,
        fbmOctaves = 6,
        fbmPersistence = 0.5,
        fbmScale = 4.0,
        poissonMaxAttempts = 5,
        itemTypes = FOREST_ITEM_TYPES,
        poissonSeed = game.smokeMode and 1337 or nil,
    })

    -- Choose an entrance with a safe adjacent forest tile so a return cannot trap the player.
    local entranceX, entranceY = nil, nil
    for y = 20, 40 do
        for x = 20, 40 do
            if mapData[y]:sub(x, x) == "." and
               findAdjacentForestReturnTile(mapData, {x = x, y = y}) then
                entranceX, entranceY = x, y
                break
            end
        end
        if entranceX then break end
    end
    if not entranceX then
        for y = 1, #mapData do
            for x = 1, #mapData[y] do
                if mapData[y]:sub(x, x) == "." and
                   findAdjacentForestReturnTile(mapData, {x = x, y = y}) then
                    entranceX, entranceY = x, y
                    break
                end
            end
            if entranceX then break end
        end
    end
    if not entranceX then error("Generated forest has no safe church entrance") end
    game.churchEntrancePos = {x = entranceX, y = entranceY}
    mapData[entranceY] = mapData[entranceY]:sub(1, entranceX - 1) ..
        "E" .. mapData[entranceY]:sub(entranceX + 1)

    -- Select the actual player tile before choosing the distant boss tile.
    local centerX, centerY = 30, 30
    local bestX, bestY = centerX, centerY
    local bestDist = math.huge
    for y = 1, 60 do
        for x = 1, 60 do
            if mapData[y]:sub(x, x) == "." then
                local distance = math.abs(x - centerX) + math.abs(y - centerY)
                if distance < bestDist then
                    bestDist = distance
                    bestX, bestY = x, y
                end
            end
        end
    end

    local occupiedPositions = {}
    for _, spawn in ipairs(enemySpawns or {}) do
        occupiedPositions[#occupiedPositions + 1] = {x = spawn.x, y = spawn.y}
    end
    for _, spawn in ipairs(itemSpawns or {}) do
        occupiedPositions[#occupiedPositions + 1] = {x = spawn.x, y = spawn.y}
    end
    local bossSpawn, bossReason = BossPlacement.select(mapData, {x = bestX, y = bestY}, {
        occupiedPositions = occupiedPositions,
    })
    if not bossSpawn then
        -- Ground items do not block movement, so retain only actor blockers for
        -- the selector's reachability pass before treating this map as invalid.
        bossSpawn, bossReason = BossPlacement.select(mapData, {x = bestX, y = bestY}, {
            occupiedPositions = enemySpawns or {},
        })
    end
    if not bossSpawn then
        error("Generated forest cannot place a reachable Mad Blue Wolf: " .. tostring(bossReason))
    end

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
    for _, definition in ipairs({
        MapRenderer, FogOfWar, TurnSystem, InventorySystemModule, TweenSystem,
        MovementSystem, CombatSystem, WeaponSystem, InputSystem, AISystem, RenderSystem,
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