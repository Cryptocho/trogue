local Geometry = {}

local function inBounds(x, y, width, height)
    return x >= 1 and x <= width and y >= 1 and y <= height
end

local function range(minRange, maxRange)
    return function(sx, sy, _, _, width, height)
        local tiles = {}
        for dy = -maxRange, maxRange do
            for dx = -maxRange, maxRange do
                local distance = math.max(math.abs(dx), math.abs(dy))
                local x, y = sx + dx, sy + dy
                if distance >= minRange and distance <= maxRange and inBounds(x, y, width, height) then
                    tiles[#tiles + 1] = {x = x, y = y}
                end
            end
        end
        return tiles
    end
end

local function straightRange(maxRange, minRange)
    local directions = {
        {-1, -1}, {0, -1}, {1, -1}, {-1, 0},
        {1, 0}, {-1, 1}, {0, 1}, {1, 1},
    }
    return function(sx, sy, _, _, width, height)
        local tiles = {}
        for _, direction in ipairs(directions) do
            for distance = minRange or 1, maxRange do
                local x, y = sx + direction[1] * distance, sy + direction[2] * distance
                if inBounds(x, y, width, height) then tiles[#tiles + 1] = {x = x, y = y} end
            end
        end
        return tiles
    end
end

local function singleTile(_, _, tx, ty, width, height)
    if inBounds(tx, ty, width, height) then return {{x = tx, y = ty}} end
    return {}
end

local function frontArc(sx, sy, tx, ty, width, height)
    local dx = tx > sx and 1 or (tx < sx and -1 or 0)
    local dy = ty > sy and 1 or (ty < sy and -1 or 0)
    if dx == 0 and dy == 0 then return {} end
    local flankX, flankY = -dy, dx
    local tiles = {}
    for _, offset in ipairs({-1, 0, 1}) do
        local x, y = tx + flankX * offset, ty + flankY * offset
        if inBounds(x, y, width, height) then tiles[#tiles + 1] = {x = x, y = y} end
    end
    return tiles
end

local function lungeArea(sx, sy, tx, ty, width, height)
    local dx = tx > sx and 1 or (tx < sx and -1 or 0)
    local dy = ty > sy and 1 or (ty < sy and -1 or 0)
    if dx == 0 and dy == 0 then return {} end
    local tiles = {}
    local function add(x, y)
        if inBounds(x, y, width, height) then tiles[#tiles + 1] = {x = x, y = y} end
    end
    add(tx, ty)
    if dx ~= 0 and dy ~= 0 then
        add(tx - dx, ty)
        add(tx, ty - dy)
    else
        for _, side in ipairs({-1, 1}) do
            add(tx - side * dy, ty + side * dx)
        end
    end
    return tiles
end

local function selfRange(sx, sy, _, _, width, height)
    if inBounds(sx, sy, width, height) then return {{x = sx, y = sy}} end
    return {}
end

Geometry.adjacentRange = range(1, 1)
Geometry.leapAimRange = range(1, 3)
Geometry.straightRangeFunc = straightRange
Geometry.daggerDashRange = straightRange(3)
Geometry.daggerEscapeRange = range(1, 4)
Geometry.singleTargetArea = singleTile
Geometry.stepSlashArea = frontArc
Geometry.lungeArea = lungeArea
Geometry.selfRange = selfRange

return Geometry
