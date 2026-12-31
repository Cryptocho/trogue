-- Player input facade used by the ECS system and runtime callbacks.
local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Viewport = require("src.ui.viewport")
local Actions = require("src.systems.input.actions")
local KeyBuffer = require("src.systems.input.key_buffer")
local Navigation = require("src.systems.input.navigation")
local Targeting = require("src.systems.input.targeting")

local InputSystem = {
    priority = 0,
    name = "InputSystem",
    KEY_MOVEMENTS = KeyBuffer.KEY_MOVEMENTS,
    KEY_ABILITIES = KeyBuffer.KEY_ABILITIES,
    keyBufferWindow = 0.06,
    getHotbarAbility = Actions.getHotbarAbility,
    flushKeyBuffer = KeyBuffer.flush,
    processKeyBuffer = KeyBuffer.process,
    handleKeyReleased = KeyBuffer.release,
    cancelHeldMovement = KeyBuffer.flush,
    handleMove = Actions.handleMove,
    handleAbility = Targeting.handleAbility,
    _checkWaitControl = Actions.checkWaitControl,
    handleWait = Actions.handleWait,
    handleClick = Navigation.handleClick,
    getEntityAt = Navigation.getEntityAt,
    getHoveredEntityAt = Targeting.getHoveredEntityAt,
    getHoveredTarget = Targeting.getHoveredTarget,
    canMoveTo = Navigation.canMoveTo,
    findPath = Navigation.findPath,
    findPathToAdjacent = Navigation.findPathToAdjacent,
    handleAimClick = Targeting.handleAimClick,
    cancelAim = Targeting.cancel,
    handlePickup = Actions.handlePickup,
    startAutoMove = Navigation.startAutoMove,
    autoMoveStep = Navigation.autoMoveStep,
    hasEnemyInSight = Navigation.hasEnemyInSight,
    stopAutoMove = Navigation.stopAutoMove,
}

function InputSystem:init(world)
    self.world = world
    self.events = world.eventBus
    self.turnSystem = nil
    self.ruleEngine = nil
    self.recovery = nil
    self.renderedCamera = nil
    self.enabled = true
    self.showInventoryUI = false
    KeyBuffer.initialize(self)
    Targeting.initialize(self)
    Navigation.initialize(self)
end

function InputSystem:update(world, dt)
    KeyBuffer.update(self, dt)
    Navigation.update(self, dt)
end

function InputSystem:setTurnSystem(turnSystem)
    self.turnSystem = turnSystem
end

function InputSystem:setRuleEngine(ruleEngine)
    self.ruleEngine = ruleEngine
end

function InputSystem:setRecovery(recovery)
    self.recovery = recovery
end

function InputSystem:setEnabled(enabled)
    self.enabled = enabled
    if not enabled then self:stopAutoMove() end
end

function InputSystem:isEnabled()
    return self.enabled
end

function InputSystem:handleKey(key, scancode, isrepeat)
    if not self.enabled or isrepeat then return end
    if self.showInventoryUI then
        if key == "escape" or key == "i" then
            KeyBuffer.flush(self)
            self:toggleInventoryUI()
        end
        return
    end
    if key == "i" then
        KeyBuffer.flush(self)
        self:toggleInventoryUI()
        return
    end
    if key == "p" then
        if not isrepeat then self:handlePickup() end
        return
    end

    local movement = self.KEY_MOVEMENTS[key]
    if movement and not self.aimMode then
        if self.autoMoveActive then
            self:stopAutoMove()
            self.canQueueAfterMove = true
        end
        KeyBuffer.press(self, key, movement)
        return
    end

    local abilitySlot = self.KEY_ABILITIES[key]
    local requestedAbility = abilitySlot and self:getHotbarAbility(abilitySlot)
    local requestedDefinition = requestedAbility and self.ruleEngine
        and type(self.ruleEngine.getAbilityDef) == "function"
        and self.ruleEngine:getAbilityDef(requestedAbility)
    if requestedDefinition
        and ((self.autoMoveActive and requestedDefinition.allowDuringAutoMove == false)
            or (self.aimMode and requestedDefinition.allowDuringAim == false)) then
        return
    end

    if self.autoMoveActive then self:stopAutoMove()
    else KeyBuffer.flush(self) end
    if self.turnSystem and not self.turnSystem:isInputAllowed() then return end

    if self.aimMode then
        local abilityId = abilitySlot and self:getHotbarAbility(abilitySlot)
        if abilityId then
            if abilityId == self.pendingAbilityId then
                self:cancelAim()
            else
                self:cancelAim()
                self:handleAbility(abilityId)
            end
        end
        return
    end

    local abilityId = abilitySlot and self:getHotbarAbility(abilitySlot)
    if abilityId then
        self:handleAbility(abilityId)
        return
    end
    if key == "space" then self:handleWait() end
end

function InputSystem:isInAimMode()
    return self.aimMode
end

function InputSystem:toggleInventoryUI()
    self.showInventoryUI = not self.showInventoryUI
end

function InputSystem:isInventoryUIOpen()
    return self.showInventoryUI
end

function InputSystem:getPendingAbility()
    return self.pendingAbilityId
end

function InputSystem:setRenderedCamera(
    cameraX, cameraY, scale, screenWidth, screenHeight, offsetX, offsetY
)
    if type(cameraX) ~= "number" or type(cameraY) ~= "number"
        or scale ~= Viewport.WORLD_SCALE
        or screenWidth ~= Viewport.WIDTH or screenHeight ~= Viewport.HEIGHT then
        self.renderedCamera = nil
        return
    end
    if type(offsetX) ~= "number" or type(offsetY) ~= "number" then
        offsetX, offsetY = Coordinates.cameraOffsets(
            cameraX, cameraY, screenWidth, screenHeight, scale
        )
    end
    self.renderedCamera = {
        x = cameraX,
        y = cameraY,
        scale = scale,
        screenWidth = screenWidth,
        screenHeight = screenHeight,
        offsetX = offsetX,
        offsetY = offsetY,
    }
end

function InputSystem:clearRenderedCamera()
    self.renderedCamera = nil
end

function InputSystem:_screenToWorldTile(screenX, screenY)
    local transform = self.renderedCamera
    if not transform or screenX < 0 or screenY < 0
        or screenX >= transform.screenWidth or screenY >= transform.screenHeight then
        return nil, nil
    end
    local terrain = Terrain.get(self.world)
    if not terrain then return nil, nil end
    local tileX, tileY = Coordinates.screenToTile(
        screenX, screenY, transform.x, transform.y,
        transform.screenWidth, transform.screenHeight, transform.scale,
        transform.offsetX, transform.offsetY
    )
    if not Coordinates.isInBounds(tileX, tileY, terrain.width, terrain.height) then
        return nil, nil
    end
    return tileX, tileY
end

return InputSystem
