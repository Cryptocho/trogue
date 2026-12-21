-- Headless authority for active-map bounds, passability and transitions.
local Thorsby = require("src.data.thorsby")

local Terrain = {}

local function cellKey(x, y)
    return y .. "," .. x
end

local function validCoordinate(value)
    return type(value) == "number" and value == value and value % 1 == 0
end

local function hasChurchWalls(mapData)
    for _, row in ipairs(mapData) do
        if type(row) == "string" and row:find("#", 1, true) then return true end
    end
    return false
end

local function solidAt(mapData, width, height, isVillageMap, isChurchMap,
    villageFootprints, x, y)
    if not validCoordinate(x) or not validCoordinate(y)
        or x < 1 or x > width or y < 1 or y > height then
        return true
    end
    local row = mapData[y]
    if type(row) ~= "string" or x > #row then return true end
    local char = row:sub(x, x)
    if isVillageMap then
        local groundRow = Thorsby.ground[y]
        return char == "x" or char == "^" or (groundRow and groundRow:sub(x, x) == "x")
            or villageFootprints[cellKey(x, y)] == true
    end
    if isChurchMap then
        return char == "#" or char == "x" or (char ~= "." and char ~= "E")
    end
    return char == "#" or char == "^" or char == "+"
end

function Terrain.create(mapData, mapType)
    if type(mapData) ~= "table" then return nil end

    local height = #mapData
    local width = height > 0 and type(mapData[1]) == "string" and #mapData[1] or 0
    local isVillageMap = mapType == "thorsby"
    -- Explicit scene types take precedence; only legacy unnamed maps infer church.
    local isChurchMap = not isVillageMap
        and (mapType == "church" or (mapType == nil and hasChurchWalls(mapData)))
    local map = {
        mapData = mapData,
        mapType = mapType,
        width = width,
        height = height,
        isVillageMap = isVillageMap,
        isChurchMap = isChurchMap,
        villageFootprints = {},
        entrancePos = nil,
        villageEntrancePos = nil,
        exitPos = nil,
    }

    for y, row in ipairs(mapData) do
        if type(row) == "string" then
            for x = 1, #row do
                local char = row:sub(x, x)
                if isVillageMap then
                    local groundRow = Thorsby.ground[y]
                    local groundChar = groundRow and groundRow:sub(x, x) or "."
                    local object = Thorsby.objects[char]
                    if char ~= "x" and groundChar ~= "x" and object then
                        for _, offset in ipairs(object.solid or {}) do
                            map.villageFootprints[cellKey(x + offset[1], y + offset[2])] = true
                        end
                    end
                    if char == "E" and groundChar ~= "x" then
                        map.exitPos = {x = x, y = y}
                    end
                elseif isChurchMap then
                    if char == "E" then map.exitPos = {x = x, y = y} end
                elseif char == "E" then
                    map.entrancePos = {x = x, y = y}
                end
                if char == "V" and not isVillageMap and not isChurchMap then
                    map.villageEntrancePos = {x = x, y = y}
                end
            end
        end
    end

    function map:isSolid(x, y)
        return solidAt(self.mapData, self.width, self.height, self.isVillageMap,
            self.isChurchMap, self.villageFootprints, x, y)
    end

    function map:isExitTile(x, y)
        return (self.isChurchMap or self.isVillageMap) and self.exitPos ~= nil
            and self.exitPos.x == x and self.exitPos.y == y
    end

    function map:isEntranceTile(x, y)
        if not validCoordinate(x) or not validCoordinate(y)
            or x < 1 or x > self.width or y < 1 or y > self.height then
            return false
        end
        local row = self.mapData[y]
        return type(row) == "string" and x <= #row and row:sub(x, x) == "E"
    end

    return map
end

-- Lightweight lookup for legacy helpers that inspect many cells from one map.
function Terrain.isSolidAt(mapData, mapType, x, y)
    if type(mapData) ~= "table" then return true end
    if mapType == "thorsby" then
        local map = Terrain.create(mapData, mapType)
        return not map or map:isSolid(x, y)
    end
    local height = #mapData
    local width = height > 0 and type(mapData[1]) == "string" and #mapData[1] or 0
    local isChurchMap = mapType == "church"
        or (mapType == nil and hasChurchWalls(mapData))
    return solidAt(mapData, width, height, false, isChurchMap, {}, x, y)
end

-- The active map is a world-level resource, not a rendering-system dependency.
function Terrain.set(world, map)
    if world then world.terrain = map end
    return map
end

function Terrain.get(world)
    return world and world.terrain or nil
end

return Terrain
