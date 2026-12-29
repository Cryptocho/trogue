-- Input System
-- Unified handling of all player input (movement, abilities)
-- Architecture: main.lua love.keypressed delegates to this system

local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Hostility = require("src.core.hostility")
local ownerOf = require("src.core.occupancy").ownerOf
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
        ["6"] = 6,
        ["7"] = 7,
        ["8"] = 8,
        ["9"] = 9,
    },

    enabled = true,
    pendingClickTarget = nil,
    keyBuffer = {},
    keyBufferWindow = 0.18,
    keyBufferTimer = 0,
    aimMode = false,
    pendingAbilityId = nil,
    showInventoryUI = false,

    -- 自动移动状态
    autoMoveActive = false,
    autoMovePath = nil,
    autoMoveTarget = nil,
    autoMoveIndex = 1,
    autoMovePlayerId = nil,
    moveMarker = nil,
    _moveHintCache = nil,
}

local function isPathBlocked(world, terrain, movementSystem, tileX, tileY)
    if not Coordinates.isInBounds(tileX, tileY, terrain.width, terrain.height) then
        return true
    end
    if movementSystem and movementSystem.isBlocked then
        return movementSystem:isBlocked(tileX, tileY)
    end
    if terrain:isSolid(tileX, tileY) then return true end
    local entities = world:getSpatialHash():getAt(tileX, tileY)
    if entities then
        for _, entityId in ipairs(entities) do
            if world:hasComponent(entityId, "Solid") then return true end
        end
    end
    return false
end

local function getPathBlockingEntity(world, tileX, tileY, excludeEntity)
    local entities = world:getSpatialHash():getAt(tileX, tileY)
    if not entities then return nil end
    for _, entityId in ipairs(entities) do
        if entityId ~= excludeEntity
            and (world:hasComponent(entityId, "Actor")
                or world:hasComponent(entityId, "Player")
                or world:hasComponent(entityId, "Solid")) then
            return entityId
        end
    end
    return nil
end

function InputSystem:init(world, config)
    self.world = world
    self.events = world.eventBus
    self.turnSystem = nil
    self.ruleEngine = nil
    self.recovery = nil
    self.autoMoveActive = false
    self.autoMovePath = nil
    self.autoMoveTarget = nil
    self.autoMoveIndex = 1
    self.autoMovePlayerId = nil
    self.autoMoveStopReason = nil
    self._pendingAutoMove = false
    self.pendingAbilityId = nil
    self.aimMode = false
    self.keyBuffer = {}
    self.keyBufferTimer = 0
    self.renderedCamera = nil
    self.moveMarker = nil
    self._moveHintCache = nil

    -- Enable system
    self.enabled = true

    if self.events then
        self.events:on("TurnEnd", function()
            if self.autoMoveActive then
                self._pendingAutoMove = true
            end
        end, 200)

        self.events:on("KnockbackApplied", function(data)
            if data and data.target and data.target == self.autoMovePlayerId
                and self.autoMoveActive then
                self:stopAutoMove("displaced")
            end
        end, 100)
    end
end

function InputSystem:update(world, dt)
    self:updateMoveMarker(dt)
    if self.turnSystem and not self.turnSystem:isInputAllowed() then
        self:flushKeyBuffer()
        return
    end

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
        if not isrepeat then self:handlePickup() end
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
    if self.turnSystem and not self.turnSystem:isInputAllowed() then
        self:flushKeyBuffer()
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
    if self.turnSystem and not self.turnSystem:isInputAllowed() then
        self:flushKeyBuffer()
        return false
    end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then
        return false
    end

    local playerId = players[1].id

    -- Emit move attempt event
    if self.events then
        self.events:emit("MoveAttempt", {
            entity = playerId,
            dx = movement.dx,
            dy = movement.dy,
            isPlayer = true
        })
    end
    return true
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

    if self.ruleEngine then
        local canUse, reason = self.ruleEngine:canUse(playerId, abilityId)
        if not canUse then
            print("无法使用技能: " .. tostring(reason))
            return
        end
    end

    local abilityDef = self.ruleEngine and self.ruleEngine:getAbilityDef(abilityId)
    if abilityDef and abilityDef.targetType == "self" then
        self:_emitAbilityUse(playerId, abilityId, playerPos.x, playerPos.y)
        return
    end

    self.aimMode = true
    self.pendingAbilityId = abilityId
end

-- Waiting and picking up share the non-movement control check.
-- Waiting and picking up both attempt a non-movement action.
function InputSystem:_checkWaitControl(playerId, actionType)
    if self.ruleEngine and playerId and self.ruleEngine.checkActionControl then
        local allowed, reason, result = self.ruleEngine:checkActionControl(
            playerId, actionType or "wait", {isPlayerTurn = true}
        )
        if not allowed then
            if result and result.consumesTurn then
                if self.turnSystem then
                    self.turnSystem:consumePlayerAction({entity = playerId, action = "skip", reason = reason})
                end
            end
            return false
        end
    end
    return true
end

-- Handle wait (skip turn)
function InputSystem:handleWait()
    self:flushKeyBuffer()
    local players = self.world:query({"Player"})
    local playerId = #players > 0 and players[1].id or nil
    if not self:_checkWaitControl(playerId) then return end
    if self.recovery and playerId then
        self.recovery:tryRest(playerId, self:hasEnemyInSight())
    end
    if self.turnSystem then
        self.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
    end
end

function InputSystem:_emitAbilityUse(playerId, abilityId, targetX, targetY)
    if self.events then
        self.events:emit("AbilityUse", {
            entity = playerId,
            abilityId = abilityId,
            targetX = targetX,
            targetY = targetY,
        })
    end
end



-- Handle mouse click for movement or an enemy target.
-- Handle mouse click for movement or approaching a hostile target. Attacks
-- require selecting an ability first; clicks alone never swing a weapon.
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

    local terrain = Terrain.get(self.world)
    if not terrain then return end
    if not Coordinates.isInBounds(worldX, worldY, terrain.width, terrain.height) then return end
    if terrain:isSolid(worldX, worldY) then
        self:setMoveMarker(worldX, worldY, "blocked", 0.9)
        return
    end
    local dx = worldX - playerPos.x
    local dy = worldY - playerPos.y
    local distance = math.max(math.abs(dx), math.abs(dy))
    local targetEntity = visible and self:getEntityAt(worldX, worldY, playerId)

    if self.autoMoveActive then
        self:stopAutoMove()
    end
    self.moveMarker = nil

    if targetEntity then
        if not Hostility.isHostileActor(self.world, targetEntity) then return end
        if distance == 0 then return end
        if distance == 1 then return end

        local path = self:findPathToAdjacent(
            playerPos.x, playerPos.y, worldX, worldY, playerId
        )
        if path and #path > 1 then
            local firstStep = path[2]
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
        local path = self:findPath(playerPos.x, playerPos.y, worldX, worldY, playerId)
        if not path or #path <= 1 then
            self:setMoveMarker(worldX, worldY, "blocked", 0.9)
            return
        end
        if self:hasEnemyInSight() then
            local firstStep = path[2]
            moveDx = firstStep.x - playerPos.x
            moveDy = firstStep.y - playerPos.y
            self:setMoveMarker(worldX, worldY, "move", 1.1)
        else
            self:setMoveMarker(worldX, worldY, "move", 1.1)
            self:startAutoMove(path, playerId)
            return
        end
    elseif isDiagonalMove then
        if self:getEntityAt(worldX, worldY, playerId) then
            self:setMoveMarker(worldX, worldY, "blocked", 0.9)
            return
        end
        if not Coordinates.canDiagonalMove(playerPos.x, playerPos.y, dx, dy, function(tx, ty)
            local movementSystem = self.world:getSystem("MovementSystem")
            return movementSystem and movementSystem:isBlocked(tx, ty)
        end) then
            self:setMoveMarker(worldX, worldY, "blocked", 0.9)
            return
        end
        moveDx, moveDy = dx, dy
        self:setMoveMarker(worldX, worldY, "move", 1.1)
    else
        moveDx, moveDy = dx, dy
        self:setMoveMarker(worldX, worldY, "move", 1.1)
    end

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
    local entities = self.world:getSpatialHash():getAt(x, y)
    if entities then
        for _, entityId in ipairs(entities) do
            local owner = ownerOf(self.world, entityId)
            if owner ~= excludeEntity and self.world:hasComponent(owner, "Actor") then
                return owner
            end
        end
    end
    return nil
end

function InputSystem:getHoveredEntityAt(x, y)
    local entities = self.world:getSpatialHash():getAt(x, y)
    if entities then
        for _, entityId in ipairs(entities) do
            local owner = ownerOf(self.world, entityId)
            if self.world:hasComponent(owner, "Actor")
                and not self.world:hasComponent(owner, "Player") then
                return owner
            end
        end
    end

    local actors = self.world:query({"Position", "Actor"})
    local npcs = self.world:query({"Position", "Npc"})
    for _, result in ipairs(npcs) do
        local pos = result.components.Position
        if pos and pos.x == x and pos.y == y then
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

-- Screen-space hover feedback asks this before showing “click to move”.
-- The A* result is cached for the current player cell and target tile so a
-- stationary pointer does not repath every frame.
function InputSystem:canMoveTo(tileX, tileY, playerId)
    if self.turnSystem and not self.turnSystem:isInputAllowed() then return false end
    local terrain = Terrain.get(self.world)
    if not terrain or type(tileX) ~= "number" or type(tileY) ~= "number"
        or not Coordinates.isInBounds(tileX, tileY, terrain.width, terrain.height) then
        return false
    end
    if terrain:isSolid(tileX, tileY) then return false end
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return false end
    playerId = playerId or players[1].id
    local pos = players[1].components.Position
    if not pos or (pos.x == tileX and pos.y == tileY) then return false end
    if getPathBlockingEntity(self.world, tileX, tileY, playerId) then return false end
    local key = tostring(terrain) .. "|" .. tostring(playerId) .. "|"
        .. tostring(pos.x) .. "," .. tostring(pos.y) .. "|" .. tileX .. "," .. tileY
    local cache = self._moveHintCache
    if cache and cache.key == key then return cache.ok end
    local path = self:findPath(pos.x, pos.y, tileX, tileY, playerId)
    local ok = path ~= nil and #path > 1
    self._moveHintCache = {key = key, ok = ok}
    return ok
end

function InputSystem:setMoveMarker(x, y, kind, life)
    life = life or 1.1
    self.moveMarker = {x = x, y = y, kind = kind or "move", ttl = life, life = life, age = 0}
end

function InputSystem:updateMoveMarker(dt)
    local marker = self.moveMarker
    if not marker then return end
    marker.age = (marker.age or 0) + (dt or 0)
    if self.autoMoveActive and marker.kind == "move" then
        marker.ttl = marker.life or 1.1
    else
        marker.ttl = (marker.ttl or 0) - (dt or 0)
    end
    if marker.ttl <= 0 then self.moveMarker = nil end
end

-- A* pathfinding. Actors and solid entities block the route.
function InputSystem:findPath(startX, startY, goalX, goalY, excludeEntity)
    local terrain = Terrain.get(self.world)
    if not terrain then return nil end

    local movementSystem = self.world:getSystem("MovementSystem")
    local function isPassable(tx, ty)
        return not isPathBlocked(self.world, terrain, movementSystem, tx, ty)
    end

    local function getBlockingEntity(tx, ty)
        return getPathBlockingEntity(self.world, tx, ty, excludeEntity)
    end

    return Coordinates.findPath(startX, startY, goalX, goalY, isPassable, getBlockingEntity)
end

function InputSystem:findPathToAdjacent(startX, startY, targetX, targetY, excludeEntity)
    local offsets = {
        {x = 0, y = -1}, {x = 0, y = 1}, {x = -1, y = 0}, {x = 1, y = 0},
        {x = -1, y = -1}, {x = 1, y = -1}, {x = -1, y = 1}, {x = 1, y = 1},
    }
    local bestPath = nil
    for _, offset in ipairs(offsets) do
        local path = self:findPath(
            startX, startY, targetX + offset.x, targetY + offset.y,
            excludeEntity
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

    local terrain = Terrain.get(self.world)
    if terrain and terrain:isSolid(tileX, tileY) then
        return
    end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerId = players[1].id
    local playerPos = players[1].components.Position
    local engine = self.ruleEngine
    local abilityId = self.pendingAbilityId
    local ability = engine and engine:getAbilityDef(abilityId)
    if not ability or ability.targetType == "self" or not engine:canUse(playerId, abilityId) then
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
        if not terrain or not Coordinates.hasLineOfSight(playerPos.x, playerPos.y,
            tileX, tileY, function(tx, ty) return terrain:isSolid(tx, ty) end) then
            return
        end
        local function tiles(fn)
            return fn(playerPos.x, playerPos.y, tileX, tileY, terrain.width, terrain.height)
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

    self:cancelAim()
    self:_emitAbilityUse(playerId, abilityId, tileX, tileY)
end

function InputSystem:cancelAim()
    self.aimMode = false
    self.pendingAbilityId = nil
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

function InputSystem:handlePickup()
    -- Both keypress and polling arrive here; neither may act during an enemy turn.
    if not self.enabled or self.showInventoryUI then return end
    if self.turnSystem and not self.turnSystem:isInputAllowed() then return end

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
        self:flushKeyBuffer()
        if self.autoMoveActive then self:stopAutoMove() end
        if not self:_checkWaitControl(playerId, "pickup") then return end
        self.events:emit("PickupRequest", {
            entity = playerId,
            targetX = playerPos.x,
            targetY = playerPos.y,
        })
    end
end

-- 开始自动移动
function InputSystem:startAutoMove(path, playerId)
    if not path or #path < 2 then
        self:stopAutoMove("blocked")
        return
    end

    self.autoMoveActive = true
    self.autoMovePath = path
    self.autoMoveTarget = {x = path[#path].x, y = path[#path].y}
    self.autoMoveIndex = 2  -- 从第二个节点开始（第一个是当前位置）
    self.autoMovePlayerId = playerId
    self.autoMoveStopReason = nil

    -- 立即移动第一步
    self:autoMoveStep()
end

-- 自动移动一步
function InputSystem:autoMoveStep()
    if not self.autoMoveActive or not self.autoMovePath then
        return
    end
    if self.turnSystem and not self.turnSystem:isInputAllowed() then
        return
    end

    local players = self.world:query({"Player", "Position"})
    if #players == 0 then
        self:stopAutoMove("displaced")
        return
    end
    local playerPos = players[1].components.Position

    -- FogOfWar updates after InputSystem in the normal system order, and enemy
    -- AI can move after that update. Refresh here before deciding whether the
    -- player's current view contains a threat.
    local fog = self.world:getSystem("FogOfWar")
    if fog and fog.update then fog:update(self.world, 0) end

    -- Interrupt only for enemies that are actually visible to the player.
    if self:hasEnemyInSight() then
        self:stopAutoMove("enemy")
        return
    end

    if playerPos.x == self.autoMoveTarget.x and playerPos.y == self.autoMoveTarget.y then
        self:stopAutoMove("arrived")
        return
    end

    local current = self.autoMovePath[self.autoMoveIndex - 1]
    local nextNode = self.autoMovePath[self.autoMoveIndex]
    if self.autoMoveIndex > #self.autoMovePath then
        self:stopAutoMove("blocked")
        return
    end
    if not current or not nextNode
        or playerPos.x ~= current.x or playerPos.y ~= current.y then
        self:stopAutoMove("displaced")
        return
    end

    local terrain = Terrain.get(self.world)
    if not terrain then
        self:stopAutoMove("blocked")
        return
    end
    local movementSystem = self.world:getSystem("MovementSystem")
    local dx, dy = nextNode.x - current.x, nextNode.y - current.y
    local blocked = false
    if dx ~= 0 and dy ~= 0 then
        local sideXBlocked = isPathBlocked(
            self.world, terrain, movementSystem, current.x + dx, current.y)
        local sideYBlocked = isPathBlocked(
            self.world, terrain, movementSystem, current.x, current.y + dy)
        blocked = sideXBlocked and sideYBlocked
    end
    blocked = blocked or isPathBlocked(
        self.world, terrain, movementSystem, nextNode.x, nextNode.y)

    local occupant = getPathBlockingEntity(
        self.world, nextNode.x, nextNode.y, self.autoMovePlayerId)
    if occupant then
        if self.world:hasComponent(occupant, "Actor")
            and not self.world:hasComponent(occupant, "Player") then
            self:stopAutoMove("tactical")
            return
        end
        blocked = true
    end

    if blocked then
        local replacement = self:findPath(
            playerPos.x, playerPos.y,
            self.autoMoveTarget.x, self.autoMoveTarget.y,
            self.autoMovePlayerId
        )
        local replacementStep = replacement and replacement[2]
        if not replacementStep then
            self:stopAutoMove("blocked")
            return
        end
        self.autoMovePath = replacement
        self.autoMoveIndex = 2
        current, nextNode = replacement[1], replacementStep
        dx, dy = nextNode.x - current.x, nextNode.y - current.y
    end

    if self.events then
        self.events:emit("MoveAttempt", {
            entity = self.autoMovePlayerId,
            dx = dx,
            dy = dy,
            isPlayer = true
        })
    end
    if not self.autoMoveActive then return end

    local newPosition = self.world:getComponent(self.autoMovePlayerId, "Position")
    if newPosition and newPosition.x == nextNode.x and newPosition.y == nextNode.y then
        self.autoMoveIndex = self.autoMoveIndex + 1
        return
    end

    -- A control effect or any other failed move is tactical, not a new route
    -- obstacle. Do not retry it automatically.
    self:stopAutoMove("tactical")
end

-- 检查是否有敌人在视野内
function InputSystem:hasEnemyInSight()
    local players = self.world:query({"Player", "Position"})
    if #players == 0 then return false end

    local playerPos = players[1].components.Position
    local fog = self.world:getSystem("FogOfWar")

    local actors = self.world:query({"Actor", "Position"})
    for _, actor in ipairs(actors) do
        if not actor.components.Player and Hostility.isHostileActor(self.world, actor.id) then
            local actorPos = actor.components.Position
            if fog then
                if fog:isVisible(actorPos.x, actorPos.y) then return true end
            else
                -- Without fog, click handling treats all actor tiles as visible.
                return true
            end
        end
    end

    return false
end

-- 停止自动移动
function InputSystem:stopAutoMove(reason)
    local wasActive = self.autoMoveActive
    self.autoMoveActive = false
    self.autoMovePath = nil
    self.autoMoveTarget = nil
    self.autoMoveIndex = 1
    self.autoMovePlayerId = nil
    self.autoMoveStopReason = reason or (wasActive and "cancelled" or nil)
    self._pendingAutoMove = false
end

return InputSystem
