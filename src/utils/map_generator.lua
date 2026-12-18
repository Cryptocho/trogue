local Perlin = require("src.utils.perlin")
local FBM = require("src.utils.fbm")
local Poisson = require("src.utils.poisson_disk")
local Thorsby = require("src.data.thorsby")

--- Generate a procedural map based on type.
-- @param type string: Map type identifier ("forest" supported).
-- @param width number: Map width in tiles.
-- @param height number: Map height in tiles.
-- @param options table: Type-specific parameters.
--
-- Forest options:
--   - treeMinDist (number): Minimum distance between trees (default 2.0).
--   - densityThreshold (number): Minimum FBM density to place tree (default 0.3).
--   - bushMinDist (number): Minimum distance between bushes (default 4.0).
--   - bushDensityThreshold (number): Minimum FBM density to place bush (default 0.55).
--   - grassMinDist (number): Minimum distance between grass patches (default 2.5).
--   - grassDensityThreshold (number): Minimum FBM density to place grass (default 0.4).
--   - fbmOctaves (number): FBM octave count (default 6).
--   - fbmPersistence (number): FBM persistence/lacunarity (default 0.5).
--   - fbmScale (number): FBM frequency scale (default 4.0).
--   - poissonMaxAttempts (number): Poisson sampling max attempts (default 30).
--   - poissonSeed (number): Random seed for Poisson sampling (default nil/os.time).
--   - enemySpawnMinDist (number): Minimum distance from center for enemy spawn (default 8).
--   - enemyDensity (number): Enemy density per tile, ~enemyCount = width*height*density (default 0.008).
--   - itemSpawnMinDist (number): Minimum distance from center for item spawn (default 2).
--   - itemDensity (number): Item density per tile, ~itemCount = width*height*density (default 0.003).
--   - itemTypes (table): Array of item type strings (default includes weapons, armor, bandages, and potions).
--
-- @return table: 2D array of characters (e.g., "." for floor, "^" for tree).
-- @return table: Array of enemy spawns {x, y, type}, or nil if no enemies placed.
-- @return table: Array of item spawns {x, y, itemId}, or nil if no items placed.
local function generateMap(type, width, height, options)
    if type == "forest" then
        local perlinNoise = Perlin.new(0.5, 2.0, false)
        local minDist = (options and options.treeMinDist) or 2.0
        local densityThreshold = (options and options.densityThreshold) or 0.3
        local fbmOctaves = (options and options.fbmOctaves) or 6
        local fbmPersistence = (options and options.fbmPersistence) or 0.5
        local fbmScale = (options and options.fbmScale) or 4.0
        local poissonMaxAttempts = (options and options.poissonMaxAttempts) or 30
        local poissonSeed = (options and options.poissonSeed)

        local densityMap = {}
        for y = 1, height do
            densityMap[y] = {}
            for x = 1, width do
                local nx = x / width
                local ny = y / height
                local value = FBM.fbm(perlinNoise, nx * fbmScale, ny * fbmScale, fbmOctaves, fbmPersistence)
                densityMap[y][x] = (value + 1) / 2
            end
        end

        local treePoints = Poisson.sampleWithDensity(
            densityMap, width, height,
            minDist,
            poissonMaxAttempts,
            densityThreshold,
            poissonSeed
        )

        local mapData = {}
        for y = 1, height do
            mapData[y] = string.rep(".", width)
        end

        for _, point in ipairs(treePoints) do
            local tx = math.floor(point.x)
            local ty = math.floor(point.y)
            if tx >= 1 and tx <= width and ty >= 1 and ty <= height then
                mapData[ty] = mapData[ty]:sub(1, tx - 1) .. "^" .. mapData[ty]:sub(tx + 1)
            end
        end

        -- Bush placement (Poisson sampling)
        local bushMinDist = (options and options.bushMinDist) or 4.0
        local bushDensityThreshold = (options and options.bushDensityThreshold) or 0.55
        local bushPoints = Poisson.sampleWithDensity(
            densityMap, width, height,
            bushMinDist,
            poissonMaxAttempts,
            bushDensityThreshold,
            poissonSeed and poissonSeed + 1000
        )
        for _, point in ipairs(bushPoints) do
            local bx = math.floor(point.x)
            local by = math.floor(point.y)
            if bx >= 1 and bx <= width and by >= 1 and by <= height then
                if mapData[by]:sub(bx, bx) == "." then
                    mapData[by] = mapData[by]:sub(1, bx - 1) .. "+" .. mapData[by]:sub(bx + 1)
                end
            end
        end

        -- Grass/mushroom placement (Poisson sampling)
        local grassMinDist = (options and options.grassMinDist) or 2.5
        local grassDensityThreshold = (options and options.grassDensityThreshold) or 0.4
        local grassPoints = Poisson.sampleWithDensity(
            densityMap, width, height,
            grassMinDist,
            poissonMaxAttempts,
            grassDensityThreshold,
            poissonSeed and poissonSeed + 2000
        )
        for _, point in ipairs(grassPoints) do
            local gx = math.floor(point.x)
            local gy = math.floor(point.y)
            if gx >= 1 and gx <= width and gy >= 1 and gy <= height then
                if mapData[gy]:sub(gx, gx) == "." then
                    mapData[gy] = mapData[gy]:sub(1, gx - 1) .. "," .. mapData[gy]:sub(gx + 1)
                end
            end
        end

        local enemySpawnMinDist = (options and options.enemySpawnMinDist) or 8
        local enemyDensity = (options and options.enemyDensity) or 0.008
        local centerX = math.floor(width / 2)
        local centerY = math.floor(height / 2)

        local floorTiles = {}
        for y = 1, height do
            for x = 1, width do
                if mapData[y]:sub(x, x) == "." then
                    local dist = math.abs(x - centerX) + math.abs(y - centerY)
                    if dist >= enemySpawnMinDist then
                        floorTiles[#floorTiles + 1] = {x = x, y = y}
                    end
                end
            end
        end

        local enemyCount = math.floor(width * height * enemyDensity)
        enemyCount = math.min(enemyCount, #floorTiles)

        local enemySpawns = nil
        if enemyCount > 0 then
            for i = #floorTiles, 2, -1 do
                local j = math.random(i)
                floorTiles[i], floorTiles[j] = floorTiles[j], floorTiles[i]
            end

            local enemyTypes = {"goblin", "rat", "orc"}
            local enemyWeights = {5, 6, 3}
            local totalWeight = 14

            enemySpawns = {}
            for i = 1, enemyCount do
                local tile = floorTiles[i]
                local r = math.random(totalWeight)
                local cumulative = 0
                local enemyType
                for j, w in ipairs(enemyWeights) do
                    cumulative = cumulative + w
                    if r <= cumulative then
                        enemyType = enemyTypes[j]
                        break
                    end
                end
                enemySpawns[#enemySpawns + 1] = {x = tile.x, y = tile.y, type = enemyType}
            end
        end

        -- Item spawning
        local itemSpawnMinDist = (options and options.itemSpawnMinDist) or 2
        local itemDensity = (options and options.itemDensity) or 0.003
        local itemTypes = (options and options.itemTypes) or {
            "weapon_shortsword", "weapon_battle_axe",
            "equipment_leather_armor", "equipment_iron_helmet",
            "consumable_bandage", "consumable_health_potion", "consumable_energy_potion",
        }

        local itemTiles = {}
        for y = 1, height do
            for x = 1, width do
                if mapData[y]:sub(x, x) == "." then
                    local dist = math.abs(x - centerX) + math.abs(y - centerY)
                    if dist >= itemSpawnMinDist then
                        itemTiles[#itemTiles + 1] = {x = x, y = y}
                    end
                end
            end
        end

        local itemCount = math.floor(width * height * itemDensity)
        itemCount = math.min(itemCount, #itemTiles)

        local itemSpawns = nil
        if itemCount > 0 and #itemTypes > 0 then
            for i = #itemTiles, 2, -1 do
                local j = math.random(i)
                itemTiles[i], itemTiles[j] = itemTiles[j], itemTiles[i]
            end

            itemSpawns = {}
            for i = 1, itemCount do
                local tile = itemTiles[i]
                local itemType = itemTypes[math.random(#itemTypes)]
                itemSpawns[#itemSpawns + 1] = {x = tile.x, y = tile.y, itemId = itemType}
            end
        end

        return mapData, enemySpawns, itemSpawns
    elseif type == "church" then
        local mapData = {
            "#################################################",
            "#...............................................#",
            "#...............................................#",
            "#...............................................#",
            "#...............................................#",
            "#...............................................#",
            "#...............................................#",
            "#...............................................#",
            "#######................###................#######",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#..O.............................O..#xxxxxx",
            "xxxxxx#.................T.................#xxxxxx",
            "xxxxxx#..O.............................O..#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#..O.............................O..#xxxxxx",
            "xxxxxx#.......SSSS............SSSS........#xxxxxx",
            "xxxxxx#..O.............................O..#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#..O..[].[].[].[]...[].[].[].[]..O..#xxxxxx",
            "xxxxxx#..O..[].[].[].[]...[].[].[].[]..O..#xxxxxx",
            "xxxxxx#..O..[].[].[].[]...[].[].[].[]..O..#xxxxxx",
            "xxxxxx#..O..[].[].[].[]...[].[].[].[]..O..#xxxxxx",
            "xxxxxx#..O..[].[].[].[]...[].[].[].[]..O..#xxxxxx",
            "xxxxxx#..O..[].[].[].[]...[].[].[].[]..O..#xxxxxx",
            "xxxxxx#..O.............................O..#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#.....L..................L..........#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#.....L..................L..........#xxxxxx",
            "xxxxxx#...................................#xxxxxx",
            "xxxxxx#...............E...................#xxxxxx",
            "xxxxxx#####################################xxxxxx",
        }
        return mapData, nil, nil
    elseif type == "thorsby" then
        -- Fixed hand-authored village map (data/thorsby.lua). Strings are
        -- immutable, so a shallow copy keeps callers from mutating the source.
        local mapData = {}
        for index, row in ipairs(Thorsby.rows) do
            mapData[index] = row
        end
        return mapData, nil, nil
    end

    return "Not Implemented"
end

return { generateMap = generateMap }