-- Coordinates Module
-- Unified coordinate system for tile/pixel conversions and distance calculations
-- 1-based tile coordinates (consistent with Lua tables)

local Config = require("src.config")
local TILE_SIZE = Config.TILE_SIZE
local MinHeap = require("src.utils.minheap")

local function tileToWorld(tx, ty)
    return (tx - 1) * TILE_SIZE, (ty - 1) * TILE_SIZE
end

local function worldToTile(wx, wy)
    return math.floor(wx / TILE_SIZE) + 1,
           math.floor(wy / TILE_SIZE) + 1
end

local function cameraOffsets(cameraX, cameraY, screenWidth, screenHeight, scale)
    -- cameraX/Y point to 1-based tile centres, matching tileToWorld().
    local offsetX = screenWidth / 2 / scale - (cameraX - 1) * TILE_SIZE - TILE_SIZE / 2
    local offsetY = screenHeight / 2 / scale - (cameraY - 1) * TILE_SIZE - TILE_SIZE / 2
    return offsetX, offsetY
end

local function screenToTile(
    screenX, screenY, cameraX, cameraY, screenWidth, screenHeight, scale, offsetX, offsetY
)
    if offsetX == nil or offsetY == nil then
        offsetX, offsetY = cameraOffsets(cameraX, cameraY, screenWidth, screenHeight, scale)
    end
    return worldToTile(screenX / scale - offsetX, screenY / scale - offsetY)
end

local function tileToScreen(
    tx, ty, cameraX, cameraY, screenWidth, screenHeight, scale, offsetX, offsetY
)
    if offsetX == nil or offsetY == nil then
        offsetX, offsetY = cameraOffsets(cameraX, cameraY, screenWidth, screenHeight, scale)
    end
    local wx, wy = tileToWorld(tx, ty)
    return wx + offsetX, wy + offsetY
end

local function projectWorldPoint(worldX, worldY, offsetX, offsetY, scale)
    return (worldX + offsetX) * scale, (worldY + offsetY) * scale
end

local function isInBounds(tx, ty, width, height)
    return tx >= 1 and tx <= width and ty >= 1 and ty <= height
end

local function manhattanDistance(tx1, ty1, tx2, ty2)
    return math.abs(tx2 - tx1) + math.abs(ty2 - ty1)
end

local function chebyshevDistance(tx1, ty1, tx2, ty2)
    return math.max(math.abs(tx2 - tx1), math.abs(ty2 - ty1))
end

local function euclideanDistance(tx1, ty1, tx2, ty2)
    return math.sqrt((tx2 - tx1)^2 + (ty2 - ty1)^2)
end

local function isInRange(tx1, ty1, tx2, ty2, range)
    return manhattanDistance(tx1, ty1, tx2, ty2) <= range
end



local function getNeighbors(tx, ty, width, height, diagonal)
    local neighbors = {}
    local dirs
    if diagonal then
        dirs = {{-1,-1},{0,-1},{1,-1},{-1,0},{1,0},{-1,1},{0,1},{1,1}}
    else
        dirs = {{0,-1},{0,1},{-1,0},{1,0}}
    end
    for _, d in ipairs(dirs) do
        local nx, ny = tx + d[1], ty + d[2]
        if isInBounds(nx, ny, width, height) then
            table.insert(neighbors, {x = nx, y = ny})
        end
    end
    return neighbors
end

local function canDiagonalMove(x, y, dx, dy, isObstacle)
    local adj1 = isObstacle(x + dx, y)
    local adj2 = isObstacle(x, y + dy)
    return not (adj1 and adj2)
end

local function diagonalCost(dx, dy)
    return 1
end

local function findPath(startX, startY, goalX, goalY, isPassable, getBlockingEntity, preferTurns)
    local openSet = MinHeap.createMinHeap()
    local closedSet = {}
    local cameFrom = {}
    local gScore = {}
    local turnScore = {}
    local diagonalScore = {}

    local directions = {
        {dx = 0, dy = -1},
        {dx = 0, dy = 1},
        {dx = -1, dy = 0},
        {dx = 1, dy = 0},
        {dx = -1, dy = -1},
        {dx = 1, dy = -1},
        {dx = -1, dy = 1},
        {dx = 1, dy = 1},
    }

    local function heuristic(x1, y1, x2, y2)
        return chebyshevDistance(x1, y1, x2, y2)
    end

    local function getMoveCost(dx, dy)
        return diagonalCost(dx, dy)
    end

    local function nodeKey(x, y, direction)
        if preferTurns then return x .. "," .. y .. "," .. direction end
        return x .. "," .. y
    end

    local startKey = nodeKey(startX, startY, 0)
    local start = {
        x = startX, y = startY, direction = 0, turns = 0,
        diagonals = 0, key = startKey, g = 0,
    }
    gScore[startKey] = 0
    turnScore[startKey] = 0
    diagonalScore[startKey] = 0
    openSet:push(start, heuristic(startX, startY, goalX, goalY))

    local iterations = 0
    local maxIterations = 1000

    while not openSet:isEmpty() and iterations < maxIterations do
        local current = openSet:pop()
        local currentKey = nodeKey(current.x, current.y, current.direction)
        local stale = preferTurns and (current.g ~= gScore[currentKey]
            or current.turns ~= turnScore[currentKey]
            or current.diagonals ~= diagonalScore[currentKey])
        if not stale then
            iterations = iterations + 1

            if current.x == goalX and current.y == goalY then
                local path = {}
                local curr = current
                while curr do
                    table.insert(path, 1, {x = curr.x, y = curr.y})
                    curr = cameFrom[curr.key]
                end
                return path
            end

            closedSet[currentKey] = true

            for direction, dir in ipairs(directions) do
                local neighborX = current.x + dir.dx
                local neighborY = current.y + dir.dy
                local neighborKey = nodeKey(neighborX, neighborY, direction)

                if closedSet[neighborKey] then
                    goto continue
                end

                if not isPassable(neighborX, neighborY) then
                    goto continue
                end

                if dir.dx ~= 0 and dir.dy ~= 0 then
                    if not canDiagonalMove(current.x, current.y, dir.dx, dir.dy, function(tx, ty)
                        return not isPassable(tx, ty)
                    end) then
                        goto continue
                    end
                end

                local blockingEntity = getBlockingEntity and getBlockingEntity(neighborX, neighborY)
                if blockingEntity then
                    goto continue
                end

                local moveCost = getMoveCost(dir.dx, dir.dy)
                local tentativeG = (gScore[currentKey] or math.huge) + moveCost
                local tentativeTurns = current.turns
                local tentativeDiagonals = current.diagonals
                if preferTurns then
                    if current.direction ~= 0 and current.direction ~= direction then
                        tentativeTurns = tentativeTurns + 1
                    end
                    if dir.dx ~= 0 and dir.dy ~= 0 then
                        tentativeDiagonals = tentativeDiagonals + 1
                    end
                end
                local oldG = gScore[neighborKey] or math.huge
                local betterTie = preferTurns and tentativeG == oldG
                    and (tentativeTurns < (turnScore[neighborKey] or math.huge)
                        or (tentativeTurns == turnScore[neighborKey]
                            and tentativeDiagonals < (diagonalScore[neighborKey] or math.huge)))
                if tentativeG < oldG or betterTie then
                    local neighbor = {
                        x = neighborX, y = neighborY, direction = direction,
                        turns = tentativeTurns, diagonals = tentativeDiagonals,
                        key = neighborKey, g = tentativeG,
                    }
                    local tiePriority = preferTurns
                        and tentativeTurns * 0.0001 + tentativeDiagonals * 0.00000001 or 0
                    cameFrom[neighborKey] = current
                    gScore[neighborKey] = tentativeG
                    turnScore[neighborKey] = tentativeTurns
                    diagonalScore[neighborKey] = tentativeDiagonals
                    openSet:push(neighbor,
                        tentativeG + heuristic(neighborX, neighborY, goalX, goalY) + tiePriority)
                end

                ::continue::
            end
        end
    end

    if preferTurns and not openSet:isEmpty() then
        return findPath(startX, startY, goalX, goalY, isPassable, getBlockingEntity, false)
    end
    return nil
end

-- Check if there is a clear line of sight between two tiles (Bresenham)
-- @param x1, y1 number: start tile
-- @param x2, y2 number: end tile
-- @param isSolid function(x, y) -> boolean: returns true if tile is solid
-- @return boolean: true if no solid tiles block the line (excluding start)
local function hasLineOfSight(x1, y1, x2, y2, isSolid)
    local dx = math.abs(x2 - x1)
    local dy = math.abs(y2 - y1)
    local sx = x1 < x2 and 1 or -1
    local sy = y1 < y2 and 1 or -1
    local err = dx - dy

    local x, y = x1, y1
    while x ~= x2 or y ~= y2 do
        local e2 = 2 * err
        if e2 > -dy then
            err = err - dy
            x = x + sx
        end
        if e2 < dx then
            err = err + dx
            y = y + sy
        end
        if (x ~= x2 or y ~= y2) and isSolid(x, y) then
            return false
        end
    end
    return true
end

return {
    TILE_SIZE = TILE_SIZE,
    tileToWorld = tileToWorld,
    worldToTile = worldToTile,
    cameraOffsets = cameraOffsets,
    screenToTile = screenToTile,
    tileToScreen = tileToScreen,
    projectWorldPoint = projectWorldPoint,
    isInBounds = isInBounds,
    manhattanDistance = manhattanDistance,
    chebyshevDistance = chebyshevDistance,
    euclideanDistance = euclideanDistance,
    isInRange = isInRange,
    hasLineOfSight = hasLineOfSight,
    getNeighbors = getNeighbors,
    canDiagonalMove = canDiagonalMove,
    findPath = findPath,
    diagonalCost = diagonalCost,
}