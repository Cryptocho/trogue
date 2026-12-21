-- The forest entrance is placed after ordinary monster spawns are chosen.
local Coordinates = require("src.core.coordinates")
local ForestPassage = {}
local DIRECTIONS = {{0, -1}, {1, 0}, {0, 1}, {-1, 0}}

local function freeFloor(mapData, x, y, isBlocked)
    local row = mapData[y]
    local tile = row and x >= 1 and row:sub(x, x)
    return (tile == "." or tile == ",") and not (isBlocked and isBlocked(x, y))
end

local function adjacentFloor(mapData, x, y, isBlocked)
    for _, direction in ipairs(DIRECTIONS) do
        local nx, ny = x + direction[1], y + direction[2]
        if freeFloor(mapData, nx, ny, isBlocked) then return {x = nx, y = ny} end
    end
end

function ForestPassage.placeEntrance(mapData, enemySpawns)
    local occupied = {}
    for _, spawn in ipairs(enemySpawns or {}) do
        occupied[spawn.x .. "," .. spawn.y] = true
    end
    local function placeIn(minimum, maximum)
        for y = minimum, math.min(maximum, #mapData) do
            local row = mapData[y]
            for x = minimum, math.min(maximum, #row) do
                if row:sub(x, x) == "." and not occupied[x .. "," .. y] and adjacentFloor(mapData, x, y) then
                    mapData[y] = row:sub(1, x - 1) .. "E" .. row:sub(x + 1)
                    return {x = x, y = y}
                end
            end
        end
    end
    return placeIn(20, 40) or placeIn(1, math.huge)
end

-- Walkable tiles for pathing between the forest spawn and a passage tile.
local PATHABLE = { ["."] = true, [","] = true, ["E"] = true }

local function walkingDistances(mapData, start, isBlocked)
    if type(start) ~= "table" then return nil end
    local startRow = mapData[start.y]
    local startTile = startRow and startRow:sub(start.x, start.x)
    if not startTile or (startTile ~= "." and startTile ~= ",") then return nil end
    local distances = {[start.y] = {[start.x] = 0}}
    local queue = {{x = start.x, y = start.y}}
    local head = 1
    while head <= #queue do
        local current = queue[head]
        head = head + 1
        local nextDistance = distances[current.y][current.x] + 1
        for _, direction in ipairs(DIRECTIONS) do
            local nx, ny = current.x + direction[1], current.y + direction[2]
            local row = mapData[ny]
            local tile = row and nx >= 1 and row:sub(nx, nx)
            if PATHABLE[tile] and not (isBlocked and isBlocked(nx, ny))
                and not (distances[ny] and distances[ny][nx]) then
                distances[ny] = distances[ny] or {}
                distances[ny][nx] = nextDistance
                queue[#queue + 1] = {x = nx, y = ny}
            end
        end
    end
    return distances
end

-- Place the Thorsby trailhead about six walking tiles from the player's spawn
-- point, on open floor away from enemy spawns and the church entrance.
ForestPassage.VILLAGE_ENTRANCE_WALK = 6

function ForestPassage.placeVillageEntrance(mapData, enemySpawns, churchEntrance, playerSpawn)
    if type(mapData) ~= "table" or type(churchEntrance) ~= "table" then return nil end
    local occupied = {}
    for _, spawn in ipairs(enemySpawns or {}) do
        occupied[spawn.x .. "," .. spawn.y] = true
    end
    occupied[churchEntrance.x .. "," .. churchEntrance.y] = true
    local function isOccupied(x, y)
        return occupied[x .. "," .. y] == true
    end

    local distances = walkingDistances(mapData, playerSpawn, isOccupied)
    if not distances then return nil end
    local target = ForestPassage.VILLAGE_ENTRANCE_WALK
    local function countOpenNeighbors(x, y)
        local open = 0
        for _, direction in ipairs(DIRECTIONS) do
            if freeFloor(mapData, x + direction[1], y + direction[2], isOccupied) then
                open = open + 1
            end
        end
        return open
    end

    local function pick(minimumWalk, maximumWalk)
        local best, bestScore = nil, math.huge
        for y = 1, #mapData do
            local row = mapData[y]
            local distRow = distances[y]
            if distRow then
                for x = 1, #row do
                    local walk = distRow[x]
                    if walk and walk >= minimumWalk and walk <= maximumWalk
                        and row:sub(x, x) == "." and not isOccupied(x, y)
                        and Coordinates.manhattanDistance(x, y, churchEntrance.x, churchEntrance.y) >= 4 then
                        -- Closest to six tiles first, then prefer tiles with more
                        -- open neighbours so the trailhead never plugs a corridor.
                        local score = math.abs(walk - target) * 10
                            - math.min(countOpenNeighbors(x, y), 4)
                        if score < bestScore then
                            best, bestScore = {x = x, y = y}, score
                        end
                    end
                end
            end
        end
        return best
    end

    -- Relax the window if the forest around the spawn is too dense to offer a
    -- clean spot at six tiles.
    local position = pick(4, 9) or pick(2, 14) or pick(1, math.huge)
    if not position then return nil end
    local row = mapData[position.y]
    mapData[position.y] = row:sub(1, position.x - 1) .. "V" .. row:sub(position.x + 1)
    return position
end

function ForestPassage.findReturnTile(mapData, entrance, isBlocked)
    if not mapData or not entrance then return nil end
    local adjacent = adjacentFloor(mapData, entrance.x, entrance.y, isBlocked)
    if adjacent then return adjacent end

    -- Enemies can surround the entrance after generation. Prefer the closest
    -- open floor, breaking ties in row order without moving any occupants.
    local best, shortest = nil, math.huge
    for y, row in ipairs(mapData) do
        for x = 1, #row do
            local distance = Coordinates.euclideanDistance(x, y, entrance.x, entrance.y)
            if distance > 0 and distance < shortest and freeFloor(mapData, x, y, isBlocked) then
                best, shortest = {x = x, y = y}, distance
            end
        end
    end
    return best
end

return ForestPassage
