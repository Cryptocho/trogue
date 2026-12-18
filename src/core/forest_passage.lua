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

-- Place the Thorsby trailhead on open forest floor, spread apart from the
-- church entrance so both passages read as separate destinations.
function ForestPassage.placeVillageEntrance(mapData, enemySpawns, churchEntrance)
    if type(mapData) ~= "table" or type(churchEntrance) ~= "table" then return nil end
    local occupied = {}
    for _, spawn in ipairs(enemySpawns or {}) do
        occupied[spawn.x .. "," .. spawn.y] = true
    end
    occupied[churchEntrance.x .. "," .. churchEntrance.y] = true
    local function isOccupied(x, y)
        return occupied[x .. "," .. y] == true
    end

    local function find(minimumDistance)
        local best, bestScore = nil, math.huge
        for y = 1, #mapData do
            local row = mapData[y]
            for x = 1, #row do
                if row:sub(x, x) == "." and not isOccupied(x, y)
                    and adjacentFloor(mapData, x, y, isOccupied) then
                    local distance = Coordinates.manhattanDistance(
                        x, y, churchEntrance.x, churchEntrance.y)
                    if distance >= minimumDistance then
                        local score = math.abs(distance - 16)
                        if score < bestScore then
                            best, bestScore = {x = x, y = y}, score
                        end
                    end
                end
            end
        end
        return best
    end

    local position = find(10) or find(4)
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
