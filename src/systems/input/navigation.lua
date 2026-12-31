local Coordinates = require("src.core.coordinates")
local Terrain = require("src.core.terrain")
local Hostility = require("src.core.hostility")
local ownerOf = require("src.core.occupancy").ownerOf

local Navigation = {}

function Navigation.initialize(input)
    input.autoMoveActive = false
    input.autoMovePath = nil
    input.autoMoveTarget = nil
    input.autoMoveIndex = 1
    input.autoMovePlayerId = nil
    input.autoMoveStopReason = nil
    input._pendingAutoMove = false
    input.moveMarker = nil
    input._moveHintCache = nil

    if input.events then
        input.events:on("TurnEnd", function()
            if input.autoMoveActive then input._pendingAutoMove = true end
        end, 200)
        input.events:on("KnockbackApplied", function(data)
            if data and data.target and input.world:hasComponent(data.target, "Player") then
                input:cancelHeldMovement()
                if input.autoMoveActive then Navigation.stopAutoMove(input, "displaced") end
            end
        end, 100)
    end
end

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
        local owner = ownerOf(world, entityId)
        if owner ~= excludeEntity and not world:hasComponent(owner, "ShouldDespawn")
            and (world:hasComponent(owner, "Actor")
                or world:hasComponent(owner, "Player")
                or world:hasComponent(entityId, "Solid")) then
            return owner
        end
    end
    return nil
end

function Navigation.findPath(input, startX, startY, goalX, goalY, excludeEntity)
    local terrain = Terrain.get(input.world)
    if not terrain then return nil end
    local movementSystem = input.world:getSystem("MovementSystem")
    local function isPassable(x, y)
        return not isPathBlocked(input.world, terrain, movementSystem, x, y)
    end
    local function getBlockingEntity(x, y)
        return getPathBlockingEntity(input.world, x, y, excludeEntity)
    end
    return Coordinates.findPath(startX, startY, goalX, goalY, isPassable, getBlockingEntity, true)
end

local function pathTieBreakers(path)
    local turns, diagonals = 0, 0
    local previousDx, previousDy
    for i = 2, #path do
        local dx = path[i].x - path[i - 1].x
        local dy = path[i].y - path[i - 1].y
        if dx ~= 0 and dy ~= 0 then diagonals = diagonals + 1 end
        if previousDx and (dx ~= previousDx or dy ~= previousDy) then
            turns = turns + 1
        end
        previousDx, previousDy = dx, dy
    end
    return turns, diagonals
end

function Navigation.findPathToAdjacent(input, startX, startY, targetX, targetY, excludeEntity)
    local offsets = {
        {x = 0, y = -1}, {x = 0, y = 1}, {x = -1, y = 0}, {x = 1, y = 0},
        {x = -1, y = -1}, {x = 1, y = -1}, {x = -1, y = 1}, {x = 1, y = 1},
    }
    local bestPath
    for _, offset in ipairs(offsets) do
        local path = Navigation.findPath(
            input, startX, startY, targetX + offset.x, targetY + offset.y, excludeEntity
        )
        if path and #path > 1 then
            local better = not bestPath or #path < #bestPath
            if bestPath and #path == #bestPath then
                local turns, diagonals = pathTieBreakers(path)
                local bestTurns, bestDiagonals = pathTieBreakers(bestPath)
                better = turns < bestTurns or (turns == bestTurns and diagonals < bestDiagonals)
            end
            if better then bestPath = path end
        end
    end
    return bestPath
end

function Navigation.getEntityAt(input, x, y, excludeEntity)
    local entities = input.world:getSpatialHash():getAt(x, y) or {}
    for _, entityId in ipairs(entities) do
        local owner = ownerOf(input.world, entityId)
        if owner ~= excludeEntity and not input.world:hasComponent(owner, "ShouldDespawn")
            and input.world:hasComponent(owner, "Actor") then
            return owner
        end
    end
    return nil
end

function Navigation.canMoveTo(input, tileX, tileY, playerId)
    if input.turnSystem and not input.turnSystem:isInputAllowed() then return false end
    local terrain = Terrain.get(input.world)
    if not terrain or type(tileX) ~= "number" or type(tileY) ~= "number"
        or not Coordinates.isInBounds(tileX, tileY, terrain.width, terrain.height) then
        return false
    end
    if terrain:isSolid(tileX, tileY) then return false end
    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return false end
    playerId = playerId or players[1].id
    local pos = players[1].components.Position
    if not pos or (pos.x == tileX and pos.y == tileY) then return false end
    if getPathBlockingEntity(input.world, tileX, tileY, playerId) then return false end
    local key = tostring(terrain) .. "|" .. tostring(playerId) .. "|"
        .. tostring(pos.x) .. "," .. tostring(pos.y) .. "|" .. tileX .. "," .. tileY
    local cache = input._moveHintCache
    if cache and cache.key == key then return cache.ok end
    local path = Navigation.findPath(input, pos.x, pos.y, tileX, tileY, playerId)
    local ok = path ~= nil and #path > 1
    input._moveHintCache = {key = key, ok = ok}
    return ok
end

function Navigation.setMoveMarker(input, x, y, kind, life)
    life = life or 1.1
    input.moveMarker = {x = x, y = y, kind = kind or "move", ttl = life, life = life, age = 0}
end

function Navigation.updateMoveMarker(input, dt)
    local marker = input.moveMarker
    if not marker then return end
    marker.age = (marker.age or 0) + (dt or 0)
    if input.autoMoveActive and marker.kind == "move" then
        marker.ttl = marker.life or 1.1
    else
        marker.ttl = (marker.ttl or 0) - (dt or 0)
    end
    if marker.ttl <= 0 then input.moveMarker = nil end
end

function Navigation.update(input, dt)
    Navigation.updateMoveMarker(input, dt)
    if input.turnSystem and not input.turnSystem:isInputAllowed() then return end
    if not input._pendingAutoMove or not input.autoMoveActive then return end

    local tweenSystem = input.world:getSystem("TweenSystem")
    if tweenSystem then
        local playerEntities = input.world:query({"Player", "PositionTween"})
        for _, player in ipairs(playerEntities) do
            local tween = player.components.PositionTween
            if tween and tween.active then return end
        end
    end
    input._pendingAutoMove = false
    Navigation.autoMoveStep(input)
end

local function emitMove(input, playerId, dx, dy)
    if input.events then
        input.events:emit("MoveAttempt", {
            entity = playerId, dx = dx, dy = dy, isPlayer = true,
        })
    end
end

function Navigation.handleClick(input, x, y)
    if not input.enabled then return end
    if input.turnSystem and not input.turnSystem:isInputAllowed() then return end
    if input.autoMoveActive then input:stopAutoMove()
    else input:cancelHeldMovement() end

    local worldX, worldY = input:_screenToWorldTile(x, y)
    if not worldX then return end
    local fog = input.world:getSystem("FogOfWar")
    local visible = not fog or fog:isVisible(worldX, worldY)
    if not visible and not fog:isExplored(worldX, worldY) then return end

    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return end
    local playerId = players[1].id
    local playerPos = players[1].components.Position
    local terrain = Terrain.get(input.world)
    if not terrain then return end
    if not Coordinates.isInBounds(worldX, worldY, terrain.width, terrain.height) then return end
    if terrain:isSolid(worldX, worldY) then
        Navigation.setMoveMarker(input, worldX, worldY, "blocked", 0.9)
        return
    end

    local dx, dy = worldX - playerPos.x, worldY - playerPos.y
    local distance = math.max(math.abs(dx), math.abs(dy))
    local targetEntity = visible and Navigation.getEntityAt(input, worldX, worldY, playerId)
    input.moveMarker = nil

    if targetEntity then
        if not Hostility.isHostileActor(input.world, targetEntity) then return end
        if distance <= 1 then return end
        local path = Navigation.findPathToAdjacent(
            input, playerPos.x, playerPos.y, worldX, worldY, playerId
        )
        if path and #path > 1 then
            local firstStep = path[2]
            emitMove(input, playerId, firstStep.x - playerPos.x, firstStep.y - playerPos.y)
        end
        return
    end
    if distance == 0 then return end

    local moveDx, moveDy
    local diagonal = dx ~= 0 and dy ~= 0
    if distance > 1 then
        local path = Navigation.findPath(input, playerPos.x, playerPos.y, worldX, worldY, playerId)
        if not path or #path <= 1 then
            Navigation.setMoveMarker(input, worldX, worldY, "blocked", 0.9)
            return
        end
        if input:hasEnemyInSight() then
            local firstStep = path[2]
            moveDx, moveDy = firstStep.x - playerPos.x, firstStep.y - playerPos.y
            Navigation.setMoveMarker(input, worldX, worldY, "move", 1.1)
        else
            Navigation.setMoveMarker(input, worldX, worldY, "move", 1.1)
            Navigation.startAutoMove(input, path, playerId)
            return
        end
    elseif diagonal then
        if Navigation.getEntityAt(input, worldX, worldY, playerId) then
            Navigation.setMoveMarker(input, worldX, worldY, "blocked", 0.9)
            return
        end
        if not Coordinates.canDiagonalMove(playerPos.x, playerPos.y, dx, dy, function(tileX, tileY)
            local movementSystem = input.world:getSystem("MovementSystem")
            return movementSystem and movementSystem:isBlocked(tileX, tileY)
        end) then
            Navigation.setMoveMarker(input, worldX, worldY, "blocked", 0.9)
            return
        end
        moveDx, moveDy = dx, dy
        Navigation.setMoveMarker(input, worldX, worldY, "move", 1.1)
    else
        moveDx, moveDy = dx, dy
        Navigation.setMoveMarker(input, worldX, worldY, "move", 1.1)
    end
    emitMove(input, playerId, moveDx, moveDy)
end

function Navigation.startAutoMove(input, path, playerId)
    input:cancelHeldMovement()
    if not path or #path < 2 then
        Navigation.stopAutoMove(input, "blocked")
        return
    end
    input.autoMoveActive = true
    input.autoMovePath = path
    input.autoMoveTarget = {x = path[#path].x, y = path[#path].y}
    input.autoMoveIndex = 2
    input.autoMovePlayerId = playerId
    input.autoMoveStopReason = nil
    Navigation.autoMoveStep(input)
end

function Navigation.autoMoveStep(input)
    if not input.autoMoveActive or not input.autoMovePath then return end
    if input.turnSystem and not input.turnSystem:isInputAllowed() then return end
    local players = input.world:query({"Player", "Position"})
    if #players == 0 then
        Navigation.stopAutoMove(input, "displaced")
        return
    end
    local playerPos = players[1].components.Position
    local fog = input.world:getSystem("FogOfWar")
    if fog and fog.update then fog:update(input.world, 0) end
    if input:hasEnemyInSight() then
        Navigation.stopAutoMove(input, "enemy")
        return
    end
    if playerPos.x == input.autoMoveTarget.x and playerPos.y == input.autoMoveTarget.y then
        Navigation.stopAutoMove(input, "arrived")
        return
    end

    local current = input.autoMovePath[input.autoMoveIndex - 1]
    local nextNode = input.autoMovePath[input.autoMoveIndex]
    if input.autoMoveIndex > #input.autoMovePath then
        Navigation.stopAutoMove(input, "blocked")
        return
    end
    if not current or not nextNode or playerPos.x ~= current.x or playerPos.y ~= current.y then
        Navigation.stopAutoMove(input, "displaced")
        return
    end

    local terrain = Terrain.get(input.world)
    if not terrain then
        Navigation.stopAutoMove(input, "blocked")
        return
    end
    local movementSystem = input.world:getSystem("MovementSystem")
    local dx, dy = nextNode.x - current.x, nextNode.y - current.y
    local blocked = false
    if dx ~= 0 and dy ~= 0 then
        local sideXBlocked = isPathBlocked(
            input.world, terrain, movementSystem, current.x + dx, current.y
        )
        local sideYBlocked = isPathBlocked(
            input.world, terrain, movementSystem, current.x, current.y + dy
        )
        blocked = sideXBlocked and sideYBlocked
    end
    blocked = blocked or isPathBlocked(input.world, terrain, movementSystem, nextNode.x, nextNode.y)
    local occupant = getPathBlockingEntity(
        input.world, nextNode.x, nextNode.y, input.autoMovePlayerId
    )
    if occupant then
        if input.world:hasComponent(occupant, "Actor")
            and not input.world:hasComponent(occupant, "Player") then
            Navigation.stopAutoMove(input, "tactical")
            return
        end
        blocked = true
    end
    if blocked then
        local replacement = Navigation.findPath(
            input, playerPos.x, playerPos.y,
            input.autoMoveTarget.x, input.autoMoveTarget.y, input.autoMovePlayerId
        )
        local replacementStep = replacement and replacement[2]
        if not replacementStep then
            Navigation.stopAutoMove(input, "blocked")
            return
        end
        input.autoMovePath = replacement
        input.autoMoveIndex = 2
        current, nextNode = replacement[1], replacementStep
        dx, dy = nextNode.x - current.x, nextNode.y - current.y
    end

    emitMove(input, input.autoMovePlayerId, dx, dy)
    if not input.autoMoveActive then return end
    local newPosition = input.world:getComponent(input.autoMovePlayerId, "Position")
    if newPosition and newPosition.x == nextNode.x and newPosition.y == nextNode.y then
        input.autoMoveIndex = input.autoMoveIndex + 1
    else
        Navigation.stopAutoMove(input, "tactical")
    end
end

function Navigation.stopAutoMove(input, reason)
    local wasActive = input.autoMoveActive
    input:cancelHeldMovement()
    input.autoMoveActive = false
    input.autoMovePath = nil
    input.autoMoveTarget = nil
    input.autoMoveIndex = 1
    input.autoMovePlayerId = nil
    input.autoMoveStopReason = reason or (wasActive and "cancelled" or nil)
    input._pendingAutoMove = false
end

function Navigation.hasEnemyInSight(input)
    local players = input.world:query({"Player", "Position"})
    if #players == 0 then return false end
    local fog = input.world:getSystem("FogOfWar")
    local actors = input.world:query({"Actor", "Position"})
    for _, actor in ipairs(actors) do
        if not actor.components.Player and Hostility.isHostileActor(input.world, actor.id) then
            local pos = actor.components.Position
            if not fog or fog:isVisible(pos.x, pos.y) then return true end
        end
    end
    return false
end

return Navigation
