-- Input System
-- Unified handling of all player input (movement, abilities)
-- Architecture: main.lua love.keypressed delegates to this system

local Coordinates = require("src.core.coordinates")
local Viewport = require("src.ui.viewport")

local InputSystem = {
    priority = 0,
    name = "InputSystem",

    KEY_MOVEMENTS = {
        left = {dx = -1, dy = 0},
        right = {dx = 1, dy = 0},
        up = {dx = 0, dy = -1},
        down = {dx = 0, dy = 1},
        a = {dx = -1, dy = 0},
        d = {dx = 1, dy = 0},
        w = {dx = 0, dy = -1},
        s = {dx = 0, dy = 1},
        q = {dx = -1, dy = -1},
        e = {dx = 1, dy = -1},
        z = {dx = -1, dy = 1},
        c = {dx = 1, dy = 1},
    },

    KEY_ABILITIES = {
        ["1"] = 1,
        ["2"] = 2,
        ["3"] = 3,
        ["4"] = 4,
        ["5"] = 5,
    },

    enabled = true,
    pendingClickTarget = nil,
    keyBuffer = {},
    keyBufferWindow = 0.18,
    keyBufferTimer = 0,
    aimMode = false,
    pendingAbilityId = nil,
    pendingActionToken = nil,
    _actionTokenCounter = 0,
    _playerTurnEndRequested = false,
    showInventoryUI = false,

    -- 自动移动状态
    autoMoveActive = false,
    autoMovePath = nil,
    autoMoveTarget = nil,
    autoMoveIndex = 1,
    autoMovePlayerId = nil,
}

function InputSystem:init(world, config)
    self.world = world
    self.events = world.eventBus
    self.turnSystem = nil
    self.ruleEngine = nil
    self.recovery = nil
    self.pendingAbilityId = nil
    self.pendingActionToken = nil
    self.aimMode = false
    self._actionTokenCounter = 0
    self._playerTurnEndRequested = false
    self.renderedCamera = nil

    -- Enable system
    self.enabled = true

    -- Successful abilities and control-blocked actions each consume one player turn.
    if self.events then
        self.events:on("AbilityUsed", function(data)
            if data and data.entity and self.world:hasComponent(data.entity, "Player") then
                self:_requestPlayerTurnEnd()
            end
        end)

        self.events:on("AbilityUseFailed", function(data)
            if data and data.entity and data.consumesTurn
                and self.world:hasComponent(data.entity, "Player") then
                self:_requestPlayerTurnEnd()
            end
        end)

        self.events:on("PlayerTurnEnd", function()
            self._playerTurnEndRequested = true
        end)

        -- Reset turn-end dedupe and continue auto-move after enemy turn.
        self.events:on("TurnEnd", function()
            self._playerTurnEndRequested = false
            if self.autoMoveActive then
                self._pendingAutoMove = true
            end
        end, 200)
    end
end

function InputSystem:update(world, dt)
    if self.keyBufferTimer > 0 then
        self.keyBufferTimer = self.keyBufferTimer - dt
        if self.keyBufferTimer <= 0 then
            self:processKeyBuffer()
        end
    end

    -- Check for pending auto-move after turn end
    if self._pendingAutoMove and self.autoMoveActive then
        -- Wait for move animation to complete
        local tweenSystem = self.world:getSystem("TweenSystem")
        local isAnimating = false
        if tweenSystem then
            local playerEntities = self.world:query({"Player", "PositionTween"})
            for _, player in ipairs(playerEntities) do
                local tween = player.components.PositionTween
                if tween and tween.active then
                    isAnimating = true
                    break
                end
            end
        end
        
        if not isAnimating then
            self._pendingAutoMove = false
            self:autoMoveStep()
        end
    end
end

-- Set system references (called by main.lua after initGameWorld)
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
end

function InputSystem:isEnabled()
    return self.enabled
end

-- Request one player-turn end per completed action.
function InputSystem:_requestPlayerTurnEnd()
    if self._playerTurnEndRequested then
        return false
    end
    self._playerTurnEndRequested = true
    if self.events then
        self.events:emit("PlayerTurnEnd", {})
    elseif self.turnSystem then
        self.turnSystem:endPlayerTurn()
    end
    return true
end

function InputSystem:_getPlayerAbilityComponent(playerId)
    if not playerId then
        local players = self.world:query({"Player"})
        if #players == 0 then return nil end
        playerId = players[1].id
    end
    return self.world:getComponent(playerId, "Ability")
end

function InputSystem:getHotbarAbility(slot)
    local abilityComp = self:_getPlayerAbilityComponent()
    if not abilityComp or not abilityComp.hotbar then return nil end
    local abilityId = abilityComp.hotbar[slot]
    if not abilityId or not abilityComp.abilities or not abilityComp.abilities[abilityId] then
        return nil
    end
    return abilityId
end

function InputSystem:_newActionToken()
    self._actionTokenCounter = self._actionTokenCounter + 1
    return "player-action-" .. tostring(self._actionTokenCounter)
end

function InputSystem:_abilityActionType(abilityId)
    local abilityDef = self.ruleEngine and self.ruleEngine:getAbilityDef(abilityId)
    if abilityDef and abilityDef.actionType then
        return abilityDef.actionType
    end
    if abilityId == "basic_attack" or abilityId == "gs_step_slash" or abilityId == "gs_heavy_cleave" then
        return "melee"
    end
    return "ability"
end

function InputSystem:_performControlStumble(playerId, result)
    if not result or not result.stumbleX or not result.stumbleY then
        if result and result.consumesTurn then
            self:_requestPlayerTurnEnd()
        end
        return
    end
    local pos = self.world:getComponent(playerId, "Position")
    if not pos then
        if result.consumesTurn then self:_requestPlayerTurnEnd() end
        return
    end
    if self.turnSystem then self.turnSystem:startTurn() end
    if self.events then
        self.events:emit("MoveAttempt", {
            entity = playerId,
            dx = result.stumbleX - pos.x,
            dy = result.stumbleY - pos.y,
            isPlayer = true,
            controlResolved = true,
            controlResult = result,
        })
    elseif result.consumesTurn then
        self:_requestPlayerTurnEnd()
    end
end

function InputSystem:_clearActionToken(token)
    if token and self.ruleEngine and self.ruleEngine.clearActionControl then
        self.ruleEngine:clearActionControl(token)
    end
end
function InputSystem:_canMoveTo(entityId, x, y)
    local mapRenderer = self:_getMapRenderer()
    if mapRenderer and not Coordinates.isInBounds(x, y, mapRenderer.width, mapRenderer.height) then
        return false
    end
    if mapRenderer and mapRenderer:isSolid(x, y) then
        return false
    end
    local movementSystem = self.world:getSystem("MovementSystem")
    if movementSystem and movementSystem:checkCollision(entityId, x, y) then
        return false
    end
    local occupant = self:getEntityAt(x, y, entityId)
    return not occupant
end


function InputSystem:_resolveAbilityControl(playerId, abilityId)
    if not self.ruleEngine or not self.ruleEngine.checkActionControl then
        return true, nil
    end
    local token = self:_newActionToken()
    local allowed, _, result = self.ruleEngine:checkActionControl(
        playerId,
        self:_abilityActionType(abilityId),
        {
            actionToken = token,
            isPlayerTurn = true,
            canMoveTo = function(x, y) return self:_canMoveTo(playerId, x, y) end,
        }
    )
    if result and result.outcome == "stumble" then
        self:_performControlStumble(playerId, result)
        self:_clearActionToken(token)
        return false, nil
    end
    if result and result.outcome == "whiff" then
        if result.consumesTurn then
            if self.turnSystem then self.turnSystem:startTurn() end
            self:_requestPlayerTurnEnd()
        end
        self:_clearActionToken(token)
        return false, nil
    end
    if not allowed then
        if result and result.consumesTurn then
            if self.turnSystem then self.turnSystem:startTurn() end
            self:_requestPlayerTurnEnd()
        end
        self:_clearActionToken(token)
        return false, nil
    end
    return true, token
end

-- Main entry point: called from main.lua love.keypressed
-- @param key string
-- @param scancode string
-- @param isrepeat boolean
function InputSystem:handleKey(key, scancode, isrepeat)
    if not self.enabled then
        return
    end

    if self.showInventoryUI then
        if key == "escape" or key == "i" then
            self:toggleInventoryUI()
        end
        return
    end

    if key == "i" then
        self:toggleInventoryUI()
        return
    end

    if key == "p" then
        local players = self.world:query({"Player"})
        local playerId = #players > 0 and players[1].id or nil
        if self.ruleEngine and playerId and self.ruleEngine.checkActionControl then
            local allowed, _, result = self.ruleEngine:checkActionControl(
                playerId, "wait", {isPlayerTurn = true}
            )
            if not allowed then
                if result and result.consumesTurn then
                    if self.turnSystem then self.turnSystem:startTurn() end
                    self:_requestPlayerTurnEnd()
                end
                return
            end
        end
        self:handlePickup()
        return
    end

    -- 按键时停止自动移动
    if self.autoMoveActive then
        self:stopAutoMove()
    end

    if self.turnSystem and not self.turnSystem:isInputAllowed() then
        return
    end

    local abilitySlot = self.KEY_ABILITIES[key]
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

    local movement = self.KEY_MOVEMENTS[key]
    if movement then
        self:addToKeyBuffer(movement)
        return
    end

    local abilityId = abilitySlot and self:getHotbarAbility(abilitySlot)
    if abilityId then
        self:handleAbility(abilityId)
        return
    end

    if key == "space" then
        self:handleWait()
        return
    end
end

function InputSystem:addToKeyBuffer(movement)
    local isDiagonal = (movement.dx ~= 0 and movement.dy ~= 0)

    if isDiagonal then
        self:flushKeyBuffer()
        self:handleMove(movement)
        return
    end

    table.insert(self.keyBuffer, movement)
    self.keyBufferTimer = self.keyBufferWindow

    if #self.keyBuffer >= 2 then
        self:processKeyBuffer()
    end
end

function InputSystem:flushKeyBuffer()
    self.keyBuffer = {}
    self.keyBufferTimer = 0
end

local function clampDiagonal(dx, dy)
    local clampedDx = math.max(-1, math.min(1, dx))
    local clampedDy = math.max(-1, math.min(1, dy))
    return clampedDx, clampedDy
end

function InputSystem:processKeyBuffer()
    if #self.keyBuffer == 0 then
        return
    end

    local first = self.keyBuffer[1]
    local second = self.keyBuffer[2]

    self:flushKeyBuffer()

    if first and second then
        local combinedDx = first.dx + second.dx
        local combinedDy = first.dy + second.dy
        combinedDx, combinedDy = clampDiagonal(combinedDx, combinedDy)

        if combinedDx ~= 0 or combinedDy ~= 0 then
            self:handleMove({dx = combinedDx, dy = combinedDy})
        elseif first then
            self:handleMove(first)
        end
    elseif first then
        self:handleMove(first)
    end
end

-- Handle movement input
-- @param movement table: {dx, dy}
function InputSystem:handleMove(movement)
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then
        return
    end

    local playerId = players[1].id

    -- Notify turn system to start turn
    if self.turnSystem then
        self.turnSystem:startTurn()
    end

    -- Emit move attempt event
    if self.events then
        self.events:emit("MoveAttempt", {
            entity = playerId,
            dx = movement.dx,
            dy = movement.dy,
            isPlayer = true
        })
    end
end

-- Handle ability usage: self-casts resolve now; targeted abilities enter aim mode.
function InputSystem:handleAbility(abilityId)
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end

    local playerId = players[1].id
    local playerPos = players[1].components.Position
    local abilityComp = self:_getPlayerAbilityComponent(playerId)
    if abilityComp and abilityComp.abilities and not abilityComp.abilities[abilityId] then
        return
    end

    local allowed, actionToken = self:_resolveAbilityControl(playerId, abilityId)
    if not allowed then return end

    if self.ruleEngine then
        local canUse, reason = self.ruleEngine:canUse(playerId, abilityId)
        if not canUse then
            self:_clearActionToken(actionToken)
            print("无法使用技能: " .. tostring(reason))
            return
        end
    end

    local abilityDef = self.ruleEngine and self.ruleEngine:getAbilityDef(abilityId)
    if abilityDef and abilityDef.targetType == "self" then
        self:_emitAbilityUse(playerId, abilityId, playerPos.x, playerPos.y, actionToken)
        return
    end

    self.aimMode = true
    self.pendingAbilityId = abilityId
    self.pendingActionToken = actionToken
end

-- Handle wait (skip turn)
function InputSystem:handleWait()
    local players = self.world:query({"Player"})
    local playerId = #players > 0 and players[1].id or nil
    if self.ruleEngine and playerId and self.ruleEngine.checkActionControl then
        local allowed, _, result = self.ruleEngine:checkActionControl(
            playerId, "wait", {isPlayerTurn = true}
        )
        if not allowed then
            if result and result.consumesTurn then
                if self.turnSystem then self.turnSystem:startTurn() end
                self:_requestPlayerTurnEnd()
            end
            return
        end
    end
    if self.recovery and playerId then
        self.recovery:tryRest(playerId, self:hasEnemyInSight())
    end
    if self.turnSystem then
        self.turnSystem:startTurn()
        self.turnSystem:endPlayerTurn()
    elseif self.events then
        self:_requestPlayerTurnEnd()
    end
end
function InputSystem:_emitAbilityUse(playerId, abilityId, targetX, targetY, actionToken)
    if self.turnSystem then self.turnSystem:startTurn() end
    if self.events then
        self.events:emit("AbilityUse", {
            entity = playerId,
            abilityId = abilityId,
            targetX = targetX,
            targetY = targetY,
            actionToken = actionToken,
        })
    end
end



-- Handle mouse click for movement or an enemy target.
function InputSystem:handleClick(x, y)
    if not self.enabled then return end
    if self.turnSystem and not self.turnSystem:isInputAllowed() then return end

    local worldX, worldY = self:_screenToWorldTile(x, y)
    if not worldX then return end
    -- Explored ground remains a navigation target, but fog is not a way
    -- to discover terrain or select an unseen actor.
    local fog = self.world:getSystem("FogOfWar")
    local visible = not fog or fog:isVisible(worldX, worldY)
    if not visible and not fog:isExplored(worldX, worldY) then return end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerId = players[1].id
    local playerPos = players[1].components.Position

    local mapRenderer = self:_getMapRenderer()
    if not mapRenderer or mapRenderer:isSolid(worldX, worldY) then return end
    local dx = worldX - playerPos.x
    local dy = worldY - playerPos.y
    local distance = math.max(math.abs(dx), math.abs(dy))
    local targetEntity = visible and self:getEntityAt(worldX, worldY, playerId)

    if self.autoMoveActive then
        self:stopAutoMove()
    end

    if targetEntity then
        local isHostile = self.world:hasComponent(targetEntity, "Actor")
            and not self.world:hasComponent(targetEntity, "Player")
        if not isHostile then return end

        if distance == 0 then return end
        if distance == 1 then
            self:_emitAbilityUse(playerId, "basic_attack", worldX, worldY)
            return
        end

        local path = self:findPathToAdjacent(
            playerPos.x, playerPos.y, worldX, worldY, playerId, mapRenderer
        )
        if path and #path > 1 then
            local firstStep = path[2]
            if self.turnSystem then self.turnSystem:startTurn() end
            if self.events then
                self.events:emit("MoveAttempt", {
                    entity = playerId,
                    dx = firstStep.x - playerPos.x,
                    dy = firstStep.y - playerPos.y,
                    isPlayer = true,
                })
            end
        end
        return
    end

    if distance == 0 then return end

    local moveDx, moveDy
    local isDiagonalMove = (dx ~= 0 and dy ~= 0)
    if distance > 1 then
        local path = self:findPath(playerPos.x, playerPos.y, worldX, worldY, playerId, mapRenderer)
        if not path or #path <= 1 then return end
        if self:hasEnemyInSight() then
            local firstStep = path[2]
            moveDx = firstStep.x - playerPos.x
            moveDy = firstStep.y - playerPos.y
        else
            self:startAutoMove(path, playerId)
            return
        end
    elseif isDiagonalMove then
        if self:getEntityAt(worldX, worldY, playerId) then return end
        if not Coordinates.canDiagonalMove(playerPos.x, playerPos.y, dx, dy, function(tx, ty)
            local movementSystem = self.world:getSystem("MovementSystem")
            return movementSystem and movementSystem:isBlocked(tx, ty)
        end) then
            return
        end
        moveDx, moveDy = dx, dy
    else
        moveDx, moveDy = dx, dy
    end

    if self.turnSystem then self.turnSystem:startTurn() end
    if self.events then
        self.events:emit("MoveAttempt", {
            entity = playerId,
            dx = moveDx,
            dy = moveDy,
            isPlayer = true,
        })
    end
end

-- Get entity at position (excluding player)
function InputSystem:getEntityAt(x, y, excludeEntity)
    local entities = self.world:query({"Position", "Actor"})
    for _, result in ipairs(entities) do
        if result.id ~= excludeEntity then
            local pos = result.components.Position
            if pos and pos.x == x and pos.y == y then
                return result.id
            end
        end
    end
    return nil
end

function InputSystem:getHoveredEntityAt(x, y)
    local actors = self.world:query({"Position", "Actor"})
    for _, result in ipairs(actors) do
        local pos = result.components.Position
        if not result.components.Player and pos and pos.x == x and pos.y == y then
            return result.id
        end
    end

    local items = self.world:query({"Position", "InventoryItem"})
    for _, result in ipairs(items) do
        local pos = result.components.Position
        if pos and pos.x == x and pos.y == y then
            return result.id
        end
    end

    for _, result in ipairs(actors) do
        local pos = result.components.Position
        if result.components.Player and pos and pos.x == x and pos.y == y then
            return result.id
        end
    end
    return nil
end

function InputSystem:getHoveredTarget(screenX, screenY, fogOfWar)
    local tileX, tileY = self:_screenToWorldTile(screenX, screenY)
    fogOfWar = fogOfWar or self.world:getSystem("FogOfWar")
    if not tileX or (fogOfWar and not fogOfWar:isVisible(tileX, tileY)) then
        return nil, nil
    end
    return {x = tileX, y = tileY}, self:getHoveredEntityAt(tileX, tileY)
end

-- A* pathfinding. Actors and solid entities block the route.
function InputSystem:findPath(startX, startY, goalX, goalY, excludeEntity, mapRenderer)
    local function isPassable(tx, ty)
        if not Coordinates.isInBounds(tx, ty, mapRenderer.width, mapRenderer.height) then
            return false
        end
        return not mapRenderer:isSolid(tx, ty)
    end

    local function getBlockingEntity(tx, ty)
        local entities = self.world:getSpatialHash():getAt(tx, ty)
        if not entities then return nil end
        for _, entityId in ipairs(entities) do
            if entityId ~= excludeEntity
                and (self.world:hasComponent(entityId, "Actor")
                    or self.world:hasComponent(entityId, "Player")
                    or self.world:hasComponent(entityId, "Solid")) then
                return entityId
            end
        end
        return nil
    end

    return Coordinates.findPath(startX, startY, goalX, goalY, isPassable, getBlockingEntity)
end

function InputSystem:findPathToAdjacent(startX, startY, targetX, targetY, excludeEntity, mapRenderer)
    local offsets = {
        {x = 0, y = -1}, {x = 0, y = 1}, {x = -1, y = 0}, {x = 1, y = 0},
        {x = -1, y = -1}, {x = 1, y = -1}, {x = -1, y = 1}, {x = 1, y = 1},
    }
    local bestPath = nil
    for _, offset in ipairs(offsets) do
        local path = self:findPath(
            startX, startY, targetX + offset.x, targetY + offset.y,
            excludeEntity, mapRenderer
        )
        if path and #path > 1 and (not bestPath or #path < #bestPath) then
            bestPath = path
        end
    end
    return bestPath
end

-- Handle aim click (release ability at target tile)
-- @param x number: screen x position
-- @param y number: screen y position
function InputSystem:handleAimClick(x, y)
    if not self.aimMode or not self.pendingAbilityId then
        return
    end

    if not self.enabled then return end
    if self.turnSystem and not self.turnSystem:isInputAllowed() then return end

    local tileX, tileY = self:_screenToWorldTile(x, y)
    if not tileX then
        self:cancelAim()
        return
    end
    local fog = self.world:getSystem("FogOfWar")
    if fog and not fog:isVisible(tileX, tileY) then return end

    local mapRenderer = self:_getMapRenderer()
    if mapRenderer and mapRenderer:isSolid(tileX, tileY) then
        return
    end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerId = players[1].id
    local playerPos = players[1].components.Position
    local engine = self.ruleEngine
    local abilityId = self.pendingAbilityId
    local ability = engine and engine:getAbilityDef(abilityId)
    if not ability or ability.targetType == "self" then
        self:cancelAim()
        return
    end

    local hooks = engine.abilityHooks and engine.abilityHooks[abilityId]
    if hooks and hooks.validate then
        -- The same read-only validator as the aim preview. The clicked tile
        -- can be an empty landing or the step *before* a shifted strike arc.
        local valid = hooks.validate(engine, {
            source = playerId, abilityId = abilityId, ability = ability,
            targetX = tileX, targetY = tileY,
        })
        if not valid then
            self:cancelAim()
            return
        end
    else
        -- Ordinary abilities without a custom targeting rule.
        if not mapRenderer or not Coordinates.hasLineOfSight(playerPos.x, playerPos.y,
            tileX, tileY, function(tx, ty) return mapRenderer:isSolid(tx, ty) end) then
            return
        end
        local function tiles(fn)
            return fn(playerPos.x, playerPos.y, tileX, tileY, mapRenderer.width, mapRenderer.height)
        end
        if ability.rangeFunc then
            local inRange = false
            for _, tile in ipairs(tiles(ability.rangeFunc)) do
                if tile.x == tileX and tile.y == tileY then inRange = true; break end
            end
            if not inRange then self:cancelAim(); return end
        end
        if not ability.allowEmptyTargets then
            local area = ability.effectAreaFunc and tiles(ability.effectAreaFunc) or {{x = tileX, y = tileY}}
            local hasTarget = false
            for _, tile in ipairs(area) do
                local entities = self.world:getSpatialHash():getAt(tile.x, tile.y)
                if entities and #entities > 0 then hasTarget = true; break end
            end
            if not hasTarget then self:cancelAim(); return end
        end
    end

    local actionToken = self.pendingActionToken
    self:cancelAim(true)
    self:_emitAbilityUse(playerId, abilityId, tileX, tileY, actionToken)
end

-- Cancel aim mode and release any action-control reservation.
function InputSystem:cancelAim(preserveActionToken)
    if self.pendingActionToken and not preserveActionToken
        and self.ruleEngine and self.ruleEngine.clearActionControl then
        self.ruleEngine:clearActionControl(self.pendingActionToken)
    end
    self.aimMode = false
    self.pendingAbilityId = nil
    self.pendingActionToken = nil
end

-- Check if currently in aim mode
function InputSystem:isInAimMode()
    return self.aimMode
end

-- Toggle inventory UI
function InputSystem:toggleInventoryUI()
    self.showInventoryUI = not self.showInventoryUI
end

-- Check if inventory UI is open
function InputSystem:isInventoryUIOpen()
    return self.showInventoryUI
end

-- Get pending ability in aim mode
function InputSystem:getPendingAbility()
    return self.pendingAbilityId
end

-- Store the exact transform used by the most recently completed world draw.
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

-- Use the completed draw transform, including the player's tweened camera.
function InputSystem:_screenToWorldTile(screenX, screenY)
    local transform = self.renderedCamera
    if not transform or screenX < 0 or screenY < 0
        or screenX >= transform.screenWidth or screenY >= transform.screenHeight then
        return nil, nil
    end
    local mapRenderer = self:_getMapRenderer()
    if not mapRenderer then return nil, nil end

    local tileX, tileY = Coordinates.screenToTile(
        screenX, screenY, transform.x, transform.y,
        transform.screenWidth, transform.screenHeight, transform.scale,
        transform.offsetX, transform.offsetY
    )

    if not Coordinates.isInBounds(tileX, tileY, mapRenderer.width, mapRenderer.height) then
        return nil, nil
    end

    return tileX, tileY
end

-- Get MapRenderer system (lazy cached)
function InputSystem:_getMapRenderer()
    if not self._mapRenderer then
        self._mapRenderer = self.world:getSystem("MapRenderer")
    end
    return self._mapRenderer
end

function InputSystem:handlePickup()
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end

    local playerId = players[1].id
    local playerPos = players[1].components.Position

    local spatialHash = self.world:getSpatialHash()
    local entities = spatialHash:getAt(playerPos.x, playerPos.y)
    if not entities or #entities == 0 then return end

    local hasItem = false
    for _, eid in ipairs(entities) do
        local invItem = self.world:getComponent(eid, "InventoryItem")
        if invItem then hasItem = true; break end
    end

    if hasItem and self.events then
        self.events:emit("PickupRequest", {
            entity = playerId,
            targetX = playerPos.x,
            targetY = playerPos.y,
        })
    end
end

-- 开始自动移动
function InputSystem:startAutoMove(path, playerId)
    self.autoMoveActive = true
    self.autoMovePath = path
    self.autoMoveTarget = {x = path[#path].x, y = path[#path].y}
    self.autoMoveIndex = 2  -- 从第二个节点开始（第一个是当前位置）
    self.autoMovePlayerId = playerId

    -- 立即移动第一步
    self:autoMoveStep()
end

-- 自动移动一步
function InputSystem:autoMoveStep()
    if not self.autoMoveActive or not self.autoMovePath then
        return
    end

    -- 检查是否已到达目标
    local players = self.world:query({"Player", "Position"})
    if #players > 0 then
        local playerPos = players[1].components.Position
        if playerPos.x == self.autoMoveTarget.x and playerPos.y == self.autoMoveTarget.y then
            self:stopAutoMove()
            return
        end
    end

    if self.autoMoveIndex > #self.autoMovePath then
        self:stopAutoMove()
        return
    end

    -- 检查是否有敌人在视野内，如果有则中断自动移动
    if self:hasEnemyInSight() then
        self:stopAutoMove()
        return
    end

    local current = self.autoMovePath[self.autoMoveIndex - 1]
    local nextNode = self.autoMovePath[self.autoMoveIndex]

    local dx = nextNode.x - current.x
    local dy = nextNode.y - current.y

    -- 通知回合系统开始回合
    if self.turnSystem then
        self.turnSystem:startTurn()
    end

    -- 发射移动事件
    if self.events then
        self.events:emit("MoveAttempt", {
            entity = self.autoMovePlayerId,
            dx = dx,
            dy = dy,
            isPlayer = true
        })
    end

    self.autoMoveIndex = self.autoMoveIndex + 1
end

-- 检查是否有敌人在视野内
function InputSystem:hasEnemyInSight()
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return false end

    local playerPos = players[1].components.Position
    local mapRenderer = self:_getMapRenderer()
    if not mapRenderer then return false end

    local viewRange = 6  -- 视野范围：13x13 区域，以人物为中心左右上下各 6 格

    local actors = self.world:query({"Actor", "Position"})
    for _, actor in ipairs(actors) do
        if not actor.components.Player then
            local actorPos = actor.components.Position
            local dist = Coordinates.chebyshevDistance(
                playerPos.x, playerPos.y,
                actorPos.x, actorPos.y
            )

            if dist <= viewRange then
                -- 检查是否有视线
                local hasLOS = Coordinates.hasLineOfSight(
                    playerPos.x, playerPos.y,
                    actorPos.x, actorPos.y,
                    function(x, y) return mapRenderer:isSolid(x, y) end
                )

                if hasLOS then
                    return true
                end
            end
        end
    end

    return false
end

-- 停止自动移动
function InputSystem:stopAutoMove()
    self.autoMoveActive = false
    self.autoMovePath = nil
    self.autoMoveTarget = nil
    self.autoMoveIndex = 1
    self.autoMovePlayerId = nil
    self._pendingAutoMove = false
end

return InputSystem
