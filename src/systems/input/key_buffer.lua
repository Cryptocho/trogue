local KeyBuffer = {}
local WALK_DURATION = require("src.config").WALK_DURATION

KeyBuffer.KEY_MOVEMENTS = {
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
}

KeyBuffer.KEY_ABILITIES = {
    ["1"] = 1,
    ["2"] = 2,
    ["3"] = 3,
    ["4"] = 4,
    ["5"] = 5,
    ["6"] = 6,
    ["7"] = 7,
    ["8"] = 8,
    ["9"] = 9,
}

local CHORD_WINDOW = 0.06
local DIAGONAL_RELEASE_GRACE = 0.04

local function inputAllowed(input)
    return input.enabled ~= false and not input.showInventoryUI and not input.aimMode
        and (not input.turnSystem or input.turnSystem:isInputAllowed())
end

local function directionFromKeys(input)
    for _, key in ipairs({"q", "e", "z", "c"}) do
        local diagonal = input.pressedMovementKeys[key]
        if diagonal then return diagonal end
    end

    local dx, dy = 0, 0
    for _, movement in pairs(input.pressedMovementKeys) do
        if movement.dx == 0 or movement.dy == 0 then
            dx = dx + movement.dx
            dy = dy + movement.dy
        end
    end
    dx = math.max(-1, math.min(1, dx))
    dy = math.max(-1, math.min(1, dy))
    if dx == 0 and dy == 0 then return nil end
    return {dx = dx, dy = dy}
end

local function playerPosition(input)
    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return nil end
    return players[1].id, players[1].components.Position
end

local function clearPending(input)
    input.keyBuffer = {}
    input.keyBufferTimer = 0
    input.pendingKey = nil
end

local function clearState(input)
    clearPending(input)
    input.pressedMovementKeys = {}
    input.queuedMovement = nil
    input.queuedChordKey = nil
    input.queuedChordTimer = 0
    input.repeatTimer = 0
    input.diagonalGraceTimer = 0
    input.repeatBlocked = false
    input.canQueueAfterMove = false
    input.actionPending = false
    input.actionSucceeded = false
    input.actionEntity = nil
end

local function visibleEnemy(input)
    return input.hasEnemyInSight and input:hasEnemyInSight() or false
end

local function refreshFog(input)
    local fog = input.world:getSystem("FogOfWar")
    if fog and fog.update then fog:update(input.world, 0) end
end

local function dispatch(input, movement)
    if not inputAllowed(input) then return false end

    local entity, before = playerPosition(input)
    local heldDirection = directionFromKeys(input)
    if visibleEnemy(input) and heldDirection then input.repeatBlocked = true end
    input.repeatTimer = heldDirection and not input.repeatBlocked and WALK_DURATION or 0
    input.canQueueAfterMove = false
    input.actionPending = true
    input.actionSucceeded = false
    input.actionEntity = entity
    input.actionDx, input.actionDy = movement.dx, movement.dy

    local accepted = input:handleMove(movement)
    if accepted == false then
        clearState(input)
        return false
    end

    -- Movement events resolve synchronously. A no-op that does not commit a
    -- turn must not leave an input armed for a later update.
    if input.actionPending and (not input.turnSystem or input.turnSystem:isInputAllowed()) then
        local _, after = playerPosition(input)
        if not before or not after or (before.x == after.x and before.y == after.y) then
            clearState(input)
        else
            input.actionPending = false
        end
    end
    return true
end

local function queueTap(input, key, movement, explicitDiagonal)
    if not input.canQueueAfterMove or input.queuedMovement or input.repeatBlocked then
        return false
    end
    if visibleEnemy(input) then
        if directionFromKeys(input) then input.repeatBlocked = true end
        return false
    end
    input.queuedMovement = explicitDiagonal and movement
        or (directionFromKeys(input) or movement)
    if not explicitDiagonal and (movement.dx == 0 or movement.dy == 0)
        and (input.queuedMovement.dx == 0 or input.queuedMovement.dy == 0) then
        input.queuedChordKey = key
        input.queuedChordTimer = CHORD_WINDOW
    end
    return true
end

local function addQueuedChord(input, key, movement)
    local firstKey = input.queuedChordKey
    if not firstKey or input.queuedChordTimer <= 0
        or not input.pressedMovementKeys[firstKey] then
        return false
    end
    local first = KeyBuffer.KEY_MOVEMENTS[firstKey]
    if first.dx ~= 0 and first.dy ~= 0
        or movement.dx ~= 0 and movement.dy ~= 0
        or first.dx * movement.dx + first.dy * movement.dy ~= 0 then
        return false
    end
    if visibleEnemy(input) then
        input.queuedMovement = nil
        input.queuedChordKey = nil
        input.queuedChordTimer = 0
        return false
    end

    input.pressedMovementKeys[key] = movement
    input.queuedMovement = {
        dx = math.max(-1, math.min(1, input.queuedMovement.dx + movement.dx)),
        dy = math.max(-1, math.min(1, input.queuedMovement.dy + movement.dy)),
    }
    input.queuedChordKey = nil
    input.queuedChordTimer = 0
    return true
end

local function resolvePending(input)
    local key = input.pendingKey
    if not key then return false end
    clearPending(input)
    return dispatch(input, KeyBuffer.KEY_MOVEMENTS[key])
end

local function hasActiveTween(input)
    for _, player in ipairs(input.world:query({"Player", "PositionTween"})) do
        if player.components.PositionTween.active then return true end
    end
    return false
end

local function actorAhead(input, movement)
    local playerId, position = playerPosition(input)
    return playerId and position and input.getEntityAt
        and input:getEntityAt(position.x + movement.dx, position.y + movement.dy, playerId)
end

local function stopAtActor(input, movement)
    if not actorAhead(input, movement) then return false end
    input.queuedMovement = nil
    input.repeatBlocked = next(input.pressedMovementKeys) ~= nil
    return true
end

function KeyBuffer.initialize(input)
    clearState(input)

    if input.events then
        input.events:on("MoveSucceeded", function(data)
            if not data or not data.isPlayer or not input.actionPending
                or (input.actionEntity and data.entity ~= input.actionEntity) then
                return
            end
            if data.dx ~= input.actionDx or data.dy ~= input.actionDy then
                clearState(input)
                return
            end
            input.actionPending = false
            input.actionSucceeded = true
            input.actionEntity = nil
        end, -100)

        input.events:on("PlayerTurnEnd", function()
            if input.actionSucceeded then
                input.actionSucceeded = false
                input.canQueueAfterMove = true
            else
                clearState(input)
            end
        end, 100)

        input.events:on("CollisionDetected", function(data)
            if data and data.isPlayer then clearState(input) end
        end, -100)
    end
end

function KeyBuffer.flush(input)
    clearState(input)
end

function KeyBuffer.process(input)
    return resolvePending(input)
end

function KeyBuffer.press(input, key, movement)
    if input.enabled == false or input.showInventoryUI or input.aimMode
        or input.pressedMovementKeys[key] then
        return false
    end
    if input.queuedMovement then return addQueuedChord(input, key, movement) end

    if input.turnSystem and not input.turnSystem:isInputAllowed() then
        input.pressedMovementKeys[key] = movement
        local queued = queueTap(
            input, key, movement, movement.dx ~= 0 and movement.dy ~= 0)
        if not queued then input.pressedMovementKeys[key] = nil end
        return queued
    end

    input.pressedMovementKeys[key] = movement
    local pendingKey = input.pendingKey
    if pendingKey then
        local first = KeyBuffer.KEY_MOVEMENTS[pendingKey]
        local orthogonal = first.dx * movement.dx + first.dy * movement.dy == 0
        local firstIsCardinal = first.dx == 0 or first.dy == 0
        local secondIsCardinal = movement.dx == 0 or movement.dy == 0
        if firstIsCardinal and secondIsCardinal and orthogonal
            and input.keyBufferTimer > 0 then
            clearPending(input)
            return dispatch(input, directionFromKeys(input))
        end

        resolvePending(input)
        if not inputAllowed(input) then
            local queued = queueTap(
                input, key, movement, movement.dx ~= 0 and movement.dy ~= 0)
            if not queued then input.pressedMovementKeys[key] = nil end
            return queued
        end
    end

    if movement.dx ~= 0 and movement.dy ~= 0 then
        return dispatch(input, movement)
    end

    local hasOtherKey = false
    for heldKey in pairs(input.pressedMovementKeys) do
        if heldKey ~= key then hasOtherKey = true; break end
    end
    if hasOtherKey then
        return dispatch(input, directionFromKeys(input) or movement)
    end
    input.pendingKey = key
    input.keyBuffer[1] = movement
    input.keyBufferTimer = input.keyBufferWindow or CHORD_WINDOW
    return true
end

function KeyBuffer.release(input, key)
    local movement = input.pressedMovementKeys[key]
    if not movement then return end
    local previousDirection = directionFromKeys(input)
    input.pressedMovementKeys[key] = nil
    if input.queuedChordKey == key then
        input.queuedChordKey = nil
        input.queuedChordTimer = 0
    end
    if previousDirection and previousDirection.dx ~= 0 and previousDirection.dy ~= 0 then
        input.diagonalGraceTimer = DIAGONAL_RELEASE_GRACE
    end
    if not next(input.pressedMovementKeys) then
        input.repeatBlocked = false
        input.repeatTimer = 0
    end

    if input.pendingKey == key then resolvePending(input) end
end

function KeyBuffer.update(input, dt)
    dt = math.max(0, tonumber(dt) or 0)
    input.diagonalGraceTimer = math.max(0, input.diagonalGraceTimer - dt)
    input.queuedChordTimer = math.max(0, input.queuedChordTimer - dt)
    if input.queuedChordTimer == 0 then input.queuedChordKey = nil end

    if input.pendingKey then
        input.keyBufferTimer = input.keyBufferTimer - dt
        if input.keyBufferTimer <= 0 then resolvePending(input) end
        return
    end

    if input.repeatTimer > 0 then input.repeatTimer = math.max(0, input.repeatTimer - dt) end
    if input.queuedMovement then
        if not inputAllowed(input) or input.autoMoveActive or hasActiveTween(input) then return end
        refreshFog(input)
        if visibleEnemy(input) then
            input.queuedMovement = nil
            input.repeatBlocked = next(input.pressedMovementKeys) ~= nil
            return
        end
        local movement = input.queuedMovement
        if stopAtActor(input, movement) then return end
        input.queuedMovement = nil
        input.queuedChordKey = nil
        input.queuedChordTimer = 0
        dispatch(input, movement)
        return
    end

    if input.repeatTimer > 0 or input.diagonalGraceTimer > 0 or input.repeatBlocked
        or not inputAllowed(input) or input.autoMoveActive or hasActiveTween(input) then
        return
    end
    local movement = directionFromKeys(input)
    if not movement then return end
    refreshFog(input)
    if visibleEnemy(input) then
        input.repeatBlocked = true
        return
    end
    local entity, position = playerPosition(input)
    local stats = entity and input.world:getComponent(entity, "Stats")
    if not position or (stats and stats.current and stats.current.hp <= 0) then
        clearState(input)
        return
    end
    if stopAtActor(input, movement) then return end
    dispatch(input, movement)
end

return KeyBuffer
