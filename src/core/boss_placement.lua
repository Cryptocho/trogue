-- Select a reachable, distant boss tile from a forest character map.
-- Forest movement treats '.', ',' and the 'E'/'V' passages as walkable.
-- Trees and bushes are solid.
local Coordinates = require("src.core.coordinates")

local MINIMUM_DISTANCE = 22
local DIRECTIONS = {
    {dx = 0, dy = -1},
    {dx = 0, dy = 1},
    {dx = -1, dy = 0},
    {dx = 1, dy = 0},
    {dx = -1, dy = -1},
    {dx = 1, dy = -1},
    {dx = -1, dy = 1},
    {dx = 1, dy = 1},
}

local function getCompassDirection(from, to)
    local dx = to.x - from.x
    local dy = to.y - from.y
    if dx == 0 and dy == 0 then return nil end

    local horizontal = dx < 0 and "w" or (dx > 0 and "e" or "")
    local vertical = dy < 0 and "n" or (dy > 0 and "s" or "")
    if horizontal ~= "" and vertical ~= "" then return vertical .. horizontal end
    return vertical ~= "" and vertical or horizontal
end

local function isWalkable(mapData, x, y)
    if y < 1 or y > #mapData then return false end
    local row = mapData[y]
    if type(row) ~= "string" or x < 1 or x > #row then return false end
    local tile = row:sub(x, x)
    return tile == "." or tile == "," or tile == "E" or tile == "V"
end

local function markPosition(positions, x, y)
    if type(x) == "number" and type(y) == "number" then
        positions[x .. "," .. y] = true
    end
end

local function normalizeOccupiedPositions(input)
    local occupied = {}
    if type(input) ~= "table" then return occupied end

    for key, value in pairs(input) do
        if type(value) == "table" then
            markPosition(occupied, value.x, value.y)
        elseif type(key) == "string" and value then
            -- Also accept a set keyed by "x,y" for callers with spatial hashes.
            if key:match("^-?%d+,-?%d+$") then occupied[key] = true end
        end
    end
    return occupied
end

local function findEntrances(mapData, explicitEntrance)
    local entrances = {}
    if type(explicitEntrance) == "table" then
        markPosition(entrances, explicitEntrance.x, explicitEntrance.y)
    end
    for y, row in ipairs(mapData) do
        if type(row) == "string" then
            for x = 1, #row do
                local tile = row:sub(x, x)
                if tile == "E" or tile == "V" then markPosition(entrances, x, y) end
            end
        end
    end
    return entrances
end

local function isOpenClearing(mapData, x, y, occupied, entrances)
    for dy = -1, 1 do
        for dx = -1, 1 do
            local nx, ny = x + dx, y + dy
            local key = nx .. "," .. ny
            if not isWalkable(mapData, nx, ny) or occupied[key] or entrances[key] then
                return false
            end
        end
    end
    return true
end

local function findReachable(mapData, player, occupied)
    local startKey = player.x .. "," .. player.y
    if not isWalkable(mapData, player.x, player.y) then
        return nil, "player_spawn_not_walkable"
    end

    local reachable = {[startKey] = true}
    local queue = {{x = player.x, y = player.y}}
    local head = 1
    while head <= #queue do
        local current = queue[head]
        head = head + 1
        for _, direction in ipairs(DIRECTIONS) do
            local nx, ny = current.x + direction.dx, current.y + direction.dy
            local key = nx .. "," .. ny
            if not reachable[key] and not occupied[key] and isWalkable(mapData, nx, ny) then
                if direction.dx == 0 or direction.dy == 0 or
                    Coordinates.canDiagonalMove(current.x, current.y, direction.dx, direction.dy,
                        function(tx, ty) return not isWalkable(mapData, tx, ty) end) then
                    reachable[key] = true
                    queue[#queue + 1] = {x = nx, y = ny}
                end
            end
        end
    end
    return reachable
end

local function selectBossSpawn(mapData, playerPosition, options)
    options = options or {}
    if type(mapData) ~= "table" or #mapData == 0 then
        return nil, "map_is_empty"
    end
    if type(playerPosition) ~= "table" or
        type(playerPosition.x) ~= "number" or type(playerPosition.y) ~= "number" then
        return nil, "invalid_player_spawn"
    end

    local minimumDistance = options.minimumDistance
    if type(minimumDistance) ~= "number" or minimumDistance < 0 then
        minimumDistance = MINIMUM_DISTANCE
    end

    local occupied = normalizeOccupiedPositions(options.occupiedPositions or options.occupied)
    local entrances = findEntrances(mapData, options.entrancePos or options.entrance)
    local reachable, err = findReachable(mapData, playerPosition, occupied)
    if not reachable then return nil, err end

    local distanceCandidates = {}
    local fallbackCandidates = {}
    for y, row in ipairs(mapData) do
        for x = 1, #row do
            local key = x .. "," .. y
            if reachable[key] and key ~= (playerPosition.x .. "," .. playerPosition.y)
                and not occupied[key] and not entrances[key] and isWalkable(mapData, x, y) then
                local distance = math.abs(x - playerPosition.x) + math.abs(y - playerPosition.y)
                local candidate = {
                    x = x,
                    y = y,
                    distance = distance,
                    hasClearing = isOpenClearing(mapData, x, y, occupied, entrances),
                }
                fallbackCandidates[#fallbackCandidates + 1] = candidate
                if distance >= minimumDistance then
                    distanceCandidates[#distanceCandidates + 1] = candidate
                end
            end
        end
    end

    local usedDistanceFallback = #distanceCandidates == 0
    local candidates = usedDistanceFallback and fallbackCandidates or distanceCandidates
    if #candidates == 0 then return nil, "no_reachable_boss_tile" end

    if not usedDistanceFallback then
        local hasAnyClearing = false
        for _, candidate in ipairs(candidates) do
            if candidate.hasClearing then hasAnyClearing = true; break end
        end
        if hasAnyClearing then
            local clearCandidates = {}
            for _, candidate in ipairs(candidates) do
                if candidate.hasClearing then clearCandidates[#clearCandidates + 1] = candidate end
            end
            candidates = clearCandidates
        end
    end

    local best = nil
    for _, candidate in ipairs(candidates) do
        if not best or candidate.distance > best.distance or
            (usedDistanceFallback and candidate.distance == best.distance and candidate.hasClearing and not best.hasClearing) then
            best = candidate
        end
    end

    return {
        x = best.x,
        y = best.y,
        direction = getCompassDirection(playerPosition, best),
        distance = best.distance,
        hasClearing = best.hasClearing,
        usedDistanceFallback = usedDistanceFallback,
    }
end

return {
    MINIMUM_DISTANCE = MINIMUM_DISTANCE,
    getCompassDirection = getCompassDirection,
    select = selectBossSpawn,
    selectBossSpawn = selectBossSpawn,
}
