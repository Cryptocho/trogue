local floor = math.floor
local Coordinates = require("src.core.coordinates")
local bit = require("bit")
local band, bxor = bit.band, bit.bxor
local lshift, rshift, tobit = bit.lshift, bit.rshift, bit.tobit

local ForestEcology = {}

local function cellKey(x, y)
    return y .. "," .. x
end

local function hash(x, y, salt)
    local value = bxor(tobit(x * 374761393), tobit(y * 668265263))
    value = bxor(value, tobit((salt or 0) * 1442695041))
    value = bxor(value, lshift(value, 13))
    value = bxor(value, rshift(value, 17))
    value = bxor(value, lshift(value, 5))
    return band(value, 0x7fffffff) / 2147483648
end

local function smooth(value)
    return value * value * (3 - 2 * value)
end

local function valueNoise(x, y, salt)
    local x0, y0 = floor(x), floor(y)
    local tx, ty = smooth(x - x0), smooth(y - y0)
    local top = hash(x0, y0, salt) * (1 - tx) + hash(x0 + 1, y0, salt) * tx
    local bottom = hash(x0, y0 + 1, salt) * (1 - tx) + hash(x0 + 1, y0 + 1, salt) * tx
    return top * (1 - ty) + bottom * ty
end

local function isPassable(char)
    return char ~= nil and char ~= "#" and char ~= "^" and char ~= "+"
end

local function findPath(mapData, entrance)
    local height = #mapData
    local width = height > 0 and #mapData[1] or 0
    if width == 0 or height == 0 or not entrance then return {} end
    local function passable(x, y)
        local row = mapData[y]
        return row ~= nil and x >= 1 and x <= #row and isPassable(row:sub(x, x))
    end
    if not passable(entrance.x, entrance.y) then return {} end

    local targetX, targetY, bestDistance
    local centerX, centerY = (width + 1) / 2, (height + 1) / 2
    local function consider(x, y)
        local distance = (x - centerX) * (x - centerX) + (y - centerY) * (y - centerY)
        if not bestDistance or distance < bestDistance then
            targetX, targetY, bestDistance = x, y, distance
        end
    end
    for y = 1, height do
        for x = 1, #mapData[y] do
            if mapData[y]:sub(x, x) == "." then consider(x, y) end
        end
    end
    if not targetX then
        for y = 1, height do
            for x = 1, #mapData[y] do
                if passable(x, y) then consider(x, y) end
            end
        end
    end
    if not targetX then return {} end
    return Coordinates.findPath(entrance.x, entrance.y, targetX, targetY, passable) or {}
end

local function vegetationPrefix(mapData)
    local height = #mapData
    local width = height > 0 and #mapData[1] or 0
    local canopyPrefix, densityPrefix = {}, {}
    for y = 1, height do
        canopyPrefix[y], densityPrefix[y] = {}, {}
        local rowCanopy, rowDensity = 0, 0
        for x = 1, width do
            local char = mapData[y]:sub(x, x)
            if char == "^" then rowCanopy = rowCanopy + 1 end
            if char == "^" or char == "+" then rowDensity = rowDensity + 1 end
            canopyPrefix[y][x] = rowCanopy
                + (canopyPrefix[y - 1] and canopyPrefix[y - 1][x] or 0)
            densityPrefix[y][x] = rowDensity
                + (densityPrefix[y - 1] and densityPrefix[y - 1][x] or 0)
        end
    end
    return canopyPrefix, densityPrefix, width, height
end

local function localDensity(prefix, width, height, x, y)
    local left, right = math.max(1, x - 2), math.min(width, x + 2)
    local top, bottom = math.max(1, y - 2), math.min(height, y + 2)
    local count = prefix[bottom][right]
        - (left > 1 and prefix[bottom][left - 1] or 0)
        - (top > 1 and prefix[top - 1][right] or 0)
        + (top > 1 and left > 1 and prefix[top - 1][left - 1] or 0)
    return count / ((right - left + 1) * (bottom - top + 1))
end

local function layoutSeed(mapData)
    local seed = 17
    for y, row in ipairs(mapData) do
        for x = 1, #row do
            seed = (seed * 131 + string.byte(row, x) + x * 17 + y * 31) % 2147483
        end
    end
    return seed
end

local function fieldAt(x, y, width, height, density, canopy, seed)
    local nx = (x - 1) / math.max(width - 1, 1)
    local ny = (y - 1) / math.max(height - 1, 1)
    local moisture = valueNoise(nx * 4.3, ny * 4.3, 31 + seed) * 0.72
        + valueNoise(nx * 10.1, ny * 10.1, 43 + seed * 3) * 0.28
    local elevation = valueNoise((nx + 0.19) * 4.8, (ny + 0.37) * 4.8, 79 + seed * 5) * 0.70
        + valueNoise((nx + 0.19) * 11.3, (ny + 0.37) * 11.3, 83 + seed * 7) * 0.30
    return {moisture = moisture, elevation = elevation, density = density, canopy = canopy}
end

local function distanceSquared(x1, y1, x2, y2)
    local dx, dy = x1 - x2, y1 - y2
    return dx * dx + dy * dy
end

local function patchCenter(spec, fields, pathPoints, centers, width, height, seed)
    local bestX, bestY, bestScore
    local margin = spec.radius + 2
    for y = margin, height - margin do
        for x = margin, width - margin do
            local pathClear = true
            for _, point in ipairs(pathPoints) do
                if distanceSquared(x, y, point.x, point.y) <= (spec.radius + 2) ^ 2 then
                    pathClear = false
                    break
                end
            end
            if pathClear then
                local spaced = true
                for _, other in ipairs(centers) do
                    local minimumDistance = spec.radius + other.radius + 4
                    if distanceSquared(x, y, other.x, other.y) < minimumDistance * minimumDistance then
                        spaced = false
                        break
                    end
                end
                if spaced then
                    local score = spec.score(fields[y][x]) + hash(x, y, seed + spec.salt) * 0.02
                    if not bestScore or score > bestScore then
                        bestX, bestY, bestScore = x, y, score
                    end
                end
            end
        end
    end
    if bestX then return {x = bestX, y = bestY, radius = spec.radius} end
    return nil
end

local function fillPatch(kinds, width, height, center, kind, radius, seed, salt)
    local mask = {}
    for y = math.max(1, center.y - radius - 2), math.min(height, center.y + radius + 2) do
        mask[y] = {}
        for x = math.max(1, center.x - radius - 2), math.min(width, center.x + radius + 2) do
            local edge = radius + (valueNoise(x / 4, y / 4, seed + salt) - 0.5) * 1.2
            if distanceSquared(x, y, center.x, center.y) <= edge * edge and kinds[y][x] == "grass" then
                kinds[y][x] = kind
                mask[y][x] = true
            end
        end
    end
    return mask
end

local function placeChildPatch(kinds, parentMask, parentKind, childKind, center, radius, width, height, seed, salt)
    local childMask = {}
    local top, bottom = math.max(2, floor(center.y - radius - 2)),
        math.min(height - 1, math.ceil(center.y + radius + 2))
    local left, right = math.max(2, floor(center.x - radius - 2)),
        math.min(width - 1, math.ceil(center.x + radius + 2))
    for y = top, bottom do
        childMask[y] = {}
        for x = left, right do
            local insideParentBuffer = parentMask[y] and parentMask[y][x]
            if insideParentBuffer then
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        if not parentMask[y + dy] or not parentMask[y + dy][x + dx] then
                            insideParentBuffer = false
                            break
                        end
                    end
                    if not insideParentBuffer then break end
                end
            end
            local edge = radius + (valueNoise(x / 3, y / 3, seed + salt) - 0.5) * 0.6
            if insideParentBuffer and kinds[y][x] == parentKind
                and distanceSquared(x, y, center.x, center.y) <= edge * edge then
                kinds[y][x] = childKind
                childMask[y][x] = true
            end
        end
    end
    return childMask
end

local function addEntrancePath(kinds, pathCells, path, mapData, width, height)
    local pathPoints = {}
    local function mark(x, y)
        local key = cellKey(x, y)
        if not pathCells[key] then
            pathCells[key] = true
            pathPoints[#pathPoints + 1] = {x = x, y = y}
        end
        kinds[y][x] = "dirt"
    end
    local function markPassable(x, y)
        local row = mapData[y]
        if row and x >= 1 and x <= width and y >= 1 and y <= height
            and isPassable(row:sub(x, x)) then
            mark(x, y)
        end
    end
    local previous
    for index, point in ipairs(path) do
        if previous and point.x ~= previous.x and point.y ~= previous.y then
            markPassable(point.x, previous.y)
            markPassable(previous.x, point.y)
        end
        mark(point.x, point.y)
        if index <= 5 then
            for _, direction in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
                local x, y = point.x + direction[1], point.y + direction[2]
                local row = mapData[y]
                if row and x >= 1 and x <= width and y <= height and isPassable(row:sub(x, x)) then
                    mark(x, y)
                end
            end
        end
        previous = point
    end
    return pathPoints
end

function ForestEcology.build(mapData, entrance)
    local height = #mapData
    local width = height > 0 and #mapData[1] or 0
    local canopyPrefix, densityPrefix = vegetationPrefix(mapData)
    local seed = layoutSeed(mapData)
    local kinds, fields, pathCells = {}, {}, {}
    local path = findPath(mapData, entrance)

    for y = 1, height do
        kinds[y], fields[y] = {}, {}
        for x = 1, width do
            fields[y][x] = fieldAt(x, y, width, height,
                localDensity(densityPrefix, width, height, x, y),
                localDensity(canopyPrefix, width, height, x, y), seed)
            kinds[y][x] = "grass"
        end
    end

    local pathPoints = addEntrancePath(kinds, pathCells, path, mapData, width, height)
    local specs = {
        {kind = "deep", radius = 6, salt = 101,
            score = function(field) return field.moisture * 0.7 + (1 - math.abs(field.elevation - 0.5)) * 0.3 end},
        {kind = "dirt", radius = 9, salt = 211,
            score = function(field) return (1 - field.moisture) * 0.45 + (1 - field.elevation) * 0.55 end},
        {kind = "dry", radius = 5, salt = 307,
            score = function(field) return (1 - field.moisture) * 0.8 + field.elevation * 0.2 end},
        {kind = "leaf", radius = 6, salt = 401,
            score = function(field)
                return field.canopy * 1.3 + field.density * 0.4 + field.moisture * 0.3
            end},
        {kind = "stone", radius = 5, salt = 503,
            score = function(field) return field.elevation * 0.8 + (1 - field.moisture) * 0.2 end},
    }
    local centers, patches = {}, {}
    for _, spec in ipairs(specs) do
        local center = patchCenter(spec, fields, pathPoints, centers, width, height, seed)
        if center then
            centers[#centers + 1] = center
            patches[spec.kind] = fillPatch(kinds, width, height, center, spec.kind,
                spec.radius, seed, spec.salt)
            spec.center = center
        end
    end

    local dirtCenter, deepCenter
    for _, spec in ipairs(specs) do
        if spec.kind == "dirt" then dirtCenter = spec.center end
        if spec.kind == "deep" then deepCenter = spec.center end
    end
    if deepCenter then
        placeChildPatch(kinds, patches.deep, "deep", "moss", deepCenter, 2.3,
            width, height, seed, 601)
    end
    if dirtCenter then
        local gravelCenter = {x = floor(dirtCenter.x - 3.7 + 0.5), y = dirtCenter.y, radius = 2.5}
        local shallowCenter = {x = floor(dirtCenter.x + 3.7 + 0.5), y = dirtCenter.y, radius = 3.2}
        local gravel = placeChildPatch(kinds, patches.dirt, "dirt", "gravel", gravelCenter, 2.5,
            width, height, seed, 701)
        local shallow = placeChildPatch(kinds, patches.dirt, "dirt", "shallow", shallowCenter, 3.2,
            width, height, seed, 809)
        placeChildPatch(kinds, gravel, "gravel", "stone", gravelCenter, 1.15,
            width, height, seed, 907)
        placeChildPatch(kinds, shallow, "shallow", "water", shallowCenter, 1.25,
            width, height, seed, 1009)
    end

    return {kinds = kinds, fields = fields, path = path, pathCells = pathCells,
        width = width, height = height, seed = seed}
end

function ForestEcology.stableIndex(x, y, count, salt)
    if type(count) ~= "number" or count < 1 then return nil end
    return floor(hash(x, y, salt or 0) * count) + 1
end

function ForestEcology.transitionAt(kinds, x, y, width, height, sets, seed)
    local corners = {
        {x = math.max(1, x - 1), y = math.max(1, y - 1)},
        {x = math.min(width, x), y = math.max(1, y - 1)},
        {x = math.max(1, x - 1), y = math.min(height, y)},
        {x = math.min(width, x), y = math.min(height, y)},
    }
    local selectedPair, matchingSets
    for setIndex, pair in ipairs(sets or {}) do
        local lower, upper = pair.lower or pair[1], pair.upper or pair[2]
        if lower and upper and lower ~= upper then
            local mask, hasLower, hasUpper, valid = 0, false, false, true
            for index, point in ipairs(corners) do
                local kind = kinds[point.y] and kinds[point.y][point.x]
                if kind == lower then
                    hasLower = true
                elseif kind == upper then
                    hasUpper = true
                    mask = mask + ({1, 2, 4, 8})[index]
                else
                    valid = false
                    break
                end
            end
            if valid and hasLower and hasUpper and mask > 0 and mask < 15 then
                if selectedPair and (selectedPair[1] ~= lower or selectedPair[2] ~= upper) then
                    return nil
                end
                selectedPair = selectedPair or {lower, upper, mask}
                matchingSets = matchingSets or {}
                local rows = pair.rows or {setIndex}
                for _, rowIndex in ipairs(rows) do
                    matchingSets[#matchingSets + 1] = rowIndex
                end
            end
        end
    end
    if not selectedPair then return nil end
    local selectedIndex = ForestEcology.stableIndex(x, y, #matchingSets, 1901 + (seed or 0))
    return {lower = selectedPair[1], upper = selectedPair[2], mask = selectedPair[3],
        setIndex = matchingSets[selectedIndex]}
end

return ForestEcology
