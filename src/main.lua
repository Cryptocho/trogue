-- Trogue ECS Demo - Main Entry Point
local MapGenerator = require("src.utils.map_generator")
local MapRenderer = require("src.systems.map_renderer")
local RenderSystem = require("src.systems.render")
local InventoryUI = require("src.systems.inventory_ui")
local RunLifecycle = require("src.core.run_lifecycle")
local RuntimeInput = require("src.runtime.input")
local RuntimeDraw = require("src.runtime.draw")
local RuntimeStoryCommands = require("src.runtime.story_commands")
local RuntimeRunSetup = require("src.runtime.run_setup")
local RuntimeStoryInteraction = require("src.runtime.story_interaction")
local RuntimeState = require("src.runtime.game_state")
local AreaTransitions = require("src.runtime.area_transitions")
local RuntimeUpdate = require("src.runtime.update")
local Names = require("src.ui.names")
local GameHUD = require("src.ui.game_hud")
local CharacterModal = require("src.ui.character_modal")
local DevOverlay = require("src.ui.dev_overlay")
local DevScenarios = require("src.dev_scenarios")

-- Load configuration
local Viewport = require("src.ui.viewport")
local RuntimeSmoke
local StoryAreas = require("src.core.story_areas")
local StoryControls = require("src.core.story_controls")
local StoryForest = require("src.story.forest")
local ShopUI = require("src.ui.shop_ui")
local StoryAudio, StoryView

local function loadStoryModules()
    StoryAudio = StoryAudio or require("src.story.audio")
    StoryView = StoryView or require("src.ui.story_view")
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

local game = RuntimeState.create()

StoryControls.attach(game)
StoryAreas.attach(game)
AreaTransitions.install(game)
RuntimeStoryCommands.attach(game, love)
RuntimeStoryInteraction.install(game)
game.devOverlay = DevOverlay.create(DevScenarios.create())

function game:launchDevScenario(entry)
    if type(entry) ~= "table" or type(entry.activate) ~= "function" then
        return false, "开发场景无效"
    end
    local runtime, reason = self:initializeFreshRun()
    if not runtime then return false, reason or "无法初始化新场景" end
    self:attachRunLifecycle(runtime)

    local ok, activated = pcall(entry.activate, self)
    if not ok then
        print("开发场景加载失败: " .. tostring(activated))
        return false, activated
    end
    if activated == false then return false, "开发场景未能启动" end
    return true
end

function game:attachRunLifecycle(runtime)
    runtime = runtime or {}
    self.runLifecycle = RunLifecycle.createRunLifecycle(
        self, runtime.world or self.world, runtime.events or self.events,
        {
            playerId = runtime.playerId or self.playerId,
            snapshotRunState = RuntimeState.snapshotRunState,
            restoreRunState = RuntimeState.restoreRunState,
            initializeFreshRun = function(currentGame)
                return currentGame:initializeFreshRun()
            end,
        }
    )
    return self.runLifecycle
end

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

function game:failRuntimeSmoke(message)
    if self.runtimeSmokeFailed then return end
    self.runtimeSmokeFailed = true
    print("Runtime smoke failed: " .. tostring(message))
    love.event.quit(1)
end

function game:generateForestCandidate()
    return StoryForest.generateCandidate(self.smokeMode, MapGenerator)
end

function game:initializeFreshRun()
    loadStoryModules()
    return RuntimeRunSetup.initialize(self, MapRenderer, RenderSystem)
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
    game:attachRunLifecycle(runtime)

    print("Game ready!")
    if game.smokeMode then
        RuntimeSmoke = require("src.runtime_smoke")
        local ok, message = pcall(RuntimeSmoke.start, game)
        if not ok then game:failRuntimeSmoke(message) end
    end
end

function game:setInventoryVisible(visible)
    visible = visible == true
    if visible and not RuntimeInput.isGameplayAllowed(self) then return false end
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
    if not RuntimeInput.isGameplayAllowed(self) or not self.characterModal then return false end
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

    self.visibleBoss = nil
    local wolfBoss
    for _, result in ipairs(world:query({"Actor", "Position"})) do
        local actor = result.components.Actor
        local pos = result.components.Position
        local stats = result.components.Stats
        if actor and actor.isBoss and pos and
           (not stats or not stats.current or (stats.current.hp or 0) > 0) and
           fogOfWar:isVisible(pos.x, pos.y) then
            local name = Names.actorLabel(actor)
            if not self.bossSighted[result.id] then
                self.bossSighted[result.id] = true
                if self.events then
                    self.events:emit("BossSighted", {entity = result.id, name = name})
                end
            end
            if StoryForest.isWolfActor(actor) then
                wolfBoss = wolfBoss or {
                    id = result.id,
                    entity = result.id,
                    entityId = result.id,
                    name = name,
                }
            end
        end
    end

    self.visibleBoss = wolfBoss
    return wolfBoss
end

love.update = function(dt) RuntimeUpdate.update(game, love, dt) end

love.draw = function() RuntimeDraw.draw(game, love) end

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

function game:playStoryCue(cue, options)
    if self.storyAudio and self.storyAudio.play then return self.storyAudio:play(cue, options) end
    return false
end

function game:backStoryPanel()
    if not self.story or not self.story.panel or not self.story.back then return false end
    local kind = self.story.panel.kind
    if kind == "intro" or kind == "ending" then return false end
    self.story:back()
    self:refreshStoryScene()
    return true
end

function game:confirmStoryExit()
    if not self.exitConfirmation then return false end
    self.exitConfirmation = nil
    love.event.quit(0)
    return true
end

-- A click (or Enter/Space) during the opening choreography cuts straight to
-- the call from the ruins; the dialogue itself still needs its own click.
RuntimeInput.install(game, love)

-- Get system by name
function game:getSystem(systemName)
    return self.world and self.world:getSystem(systemName) or nil
end

return game