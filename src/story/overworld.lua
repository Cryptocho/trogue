-- The first continuous journey: six 60-tile regions on one resident map.
local Scenes = require("src.story.scenes")

local Overworld = {
    width = 360,
    height = 60,
    chunkWidth = 60,
    index = {
        village = 0,
        village_woods = 1,
        wooded_road = 2,
        convoy = 3,
        old_bridge = 4,
        rothenforst = 5,
    },
}

local AREA_ORDER = {
    "village", "village_woods", "wooded_road",
    "convoy", "old_bridge", "rothenforst",
}

local function inBounds(x, y)
    return x >= 1 and x <= Overworld.width and y >= 1 and y <= Overworld.height
end

function Overworld.areaAt(x, y)
    if type(x) ~= "number" or type(y) ~= "number"
        or x % 1 ~= 0 or y % 1 ~= 0 or not inBounds(x, y) then
        return nil
    end
    return AREA_ORDER[math.floor((x - 1) / Overworld.chunkWidth) + 1]
end

local function setCell(scene, x, y, value)
    if inBounds(x, y) then scene._cells[y][x] = value end
end

local function setGround(scene, x, y, value)
    if inBounds(x, y) then scene.ground[y][x] = value end
end

local function addObject(scene, id, art, x, y, solid, label)
    scene.objects[#scene.objects + 1] = {
        id = id,
        art = art,
        x = x,
        y = y,
        solid = solid == true,
        interactive = label ~= nil,
        label = label,
    }
end

local function addStaticResident(scene, id, art, x, y, label)
    addObject(scene, id, art, x, y, true, label)
    local object = scene.objects[#scene.objects]
    object.interactive = false
    object.staticLabel = true
end

local function copySceneObjects(target, source, dx, dy)
    for _, object in ipairs(source.objects or {}) do
        local copy = {}
        for key, value in pairs(object) do copy[key] = value end
        copy.x, copy.y = object.x + dx, object.y + dy
        target.objects[#target.objects + 1] = copy
    end
end

local function line(x1, y1, x2, y2, visit)
    local dx, dy = math.abs(x2 - x1), math.abs(y2 - y1)
    local sx = x1 < x2 and 1 or -1
    local sy = y1 < y2 and 1 or -1
    local errorTerm = dx - dy
    while true do
        visit(x1, y1)
        if x1 == x2 and y1 == y2 then break end
        local twice = 2 * errorTerm
        if twice > -dy then errorTerm, x1 = errorTerm - dy, x1 + sx end
        if twice < dx then errorTerm, y1 = errorTerm + dx, y1 + sy end
    end
end

local function paintRoad(scene, points, radius, groundKind, preserveLake)
    for index = 1, #points - 1 do
        local first, last = points[index], points[index + 1]
        line(first[1], first[2], last[1], last[2], function(x, y)
            for dy = -radius, radius do
                for dx = -radius, radius do
                    local tx, ty = x + dx, y + dy
                    -- Roads are a visual layer only. Do not paint through the
                    -- sealed map edge and, critically, never edit collision.
                    if tx > 1 and tx < Overworld.width
                        and ty > 1 and ty < Overworld.height then
                        local surface = scene.ground[ty][tx]
                        if not preserveLake or (surface ~= "water"
                            and surface ~= "shallows" and surface ~= "shore") then
                            setGround(scene, tx, ty, groundKind or "road")
                        end
                    end
                end
            end
        end)
    end
end

local function paintPlaza(scene, x1, y1, x2, y2)
    for y = y1, y2 do
        for x = x1, x2 do
            setGround(scene, x, y, "stone")
        end
    end
end

local function naturalCellAvailable(scene, x, y)
    -- Preserve pre-authored architecture, roadside props and arrivals.
    if not inBounds(x, y) or scene.ground[y][x] ~= "grass"
        or scene._cells[y][x] ~= "." then
        return false
    end
    if scene.spawn
        and math.max(math.abs(scene.spawn.x - x), math.abs(scene.spawn.y - y)) <= 1 then
        return false
    end
    for _, spawn in pairs(scene.spawns or {}) do
        if math.max(math.abs(spawn.x - x), math.abs(spawn.y - y)) <= 1 then return false end
    end
    for _, object in ipairs(scene.objects) do
        if math.max(math.abs(object.x - x), math.abs(object.y - y)) <= 1 then return false end
    end
    for dy = -1, 1 do
        for dx = -1, 1 do
            local tx, ty = x + dx, y + dy
            if inBounds(tx, ty) and scene.ground[ty][tx] == "road" then return false end
        end
    end
    return true
end

local function addNatural(scene, x, y, kind)
    if not naturalCellAvailable(scene, x, y) then return false end
    setCell(scene, x, y, kind == "tree" and "^" or "+")
    return true
end

local function addNaturalProp(scene, id, art, x, y)
    if not naturalCellAvailable(scene, x, y) then return false end
    setCell(scene, x, y, "#")
    addObject(scene, id, art, x, y, false)
    return true
end

local function stableNoise(x, y, seed)
    return ((x * 73856093 + y * 19349663 + seed * 83492791) * 31 + 17) % 1000003
end

local function getRunSeed(story)
    local seed = story and story.overworldSeed
    if type(seed) ~= "number" or seed ~= seed or math.abs(seed) == math.huge then
        seed = story and math.random(1, 999983) or 1
    end
    seed = math.floor(math.abs(seed)) % 999983
    if seed == 0 then seed = 1 end
    if story then story.overworldSeed = seed end
    return seed
end

local function addLake(scene, seed)
    local lake = {
        x = 90 + stableNoise(0, 0, seed + 17) % 7 - 3,
        y = 35 + stableNoise(0, 0, seed + 19) % 3 - 1,
        radiusX = 14 + stableNoise(0, 0, seed + 23) % 3,
        radiusY = 9 + stableNoise(0, 0, seed + 29) % 2,
    }
    local x1, x2 = lake.x - lake.radiusX - 5, lake.x + lake.radiusX + 5
    local y1, y2 = lake.y - lake.radiusY - 4, lake.y + lake.radiusY + 4
    local radii, deep, shallow = {}, {}, {}

    for y = y1, y2 do
        radii[y], deep[y], shallow[y] = {}, {}, {}
        for x = x1, x2 do
            local radial = math.sqrt(
                ((x - lake.x) / lake.radiusX) ^ 2 + ((y - lake.y) / lake.radiusY) ^ 2)
            radial = radial
                + (stableNoise(math.floor(x / 3), math.floor(y / 3), seed + 31) % 101 - 50) / 500
            radii[y][x] = radial
            if radial <= 0.72 then
                deep[y][x] = true
            elseif radial <= 0.98 then
                shallow[y][x] = true
            end
        end
    end

    -- Dilation leaves a full shallow ring around deep water and a walkable
    -- shore ring around all blocked water, even where the noisy edge is steep.
    for y = y1, y2 do
        for x = x1, x2 do
            if not deep[y][x] then
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        if deep[y + dy] and deep[y + dy][x + dx] then shallow[y][x] = true end
                    end
                end
            end
        end
    end
    for y = y1, y2 do
        for x = x1, x2 do
            if deep[y][x] then
                setGround(scene, x, y, "water")
                setCell(scene, x, y, "#")
            elseif shallow[y][x] then
                setGround(scene, x, y, "shallows")
                setCell(scene, x, y, "#")
            else
                local nearShallow = false
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        if shallow[y + dy] and shallow[y + dy][x + dx] then nearShallow = true end
                    end
                end
                if radii[y][x] <= 1.22 or nearShallow then setGround(scene, x, y, "shore") end
            end
        end
    end
    return lake
end

local function roadYAt(points, x)
    for index = 1, #points - 1 do
        local first, last = points[index], points[index + 1]
        if x >= first[1] and x <= last[1] then
            local ratio = (x - first[1]) / (last[1] - first[1])
            return math.floor(first[2] + (last[2] - first[2]) * ratio + 0.5)
        end
    end
    return points[#points][2]
end

local function addLakeRoutes(scene, mainRoad, lake)
    local outerX = math.ceil(lake.radiusX * 1.25) + 3
    local outerY = math.ceil(lake.radiusY * 1.25) + 2
    local westX, eastX = lake.x - outerX, lake.x + outerX
    local southY = lake.y + outerY
    local westJoin, eastJoin = 72, 120
    local westRoadY = roadYAt(mainRoad, westJoin)
    local eastRoadY = roadYAt(mainRoad, eastJoin)

    -- The main road skirts the visible north bank; this lower arc is a
    -- walkable detour around the lake's south end.
    paintRoad(scene, {
        {westJoin, westRoadY}, {westX + 2, westRoadY + 4},
        {westX, lake.y + 4}, {lake.x - 7, southY},
        {lake.x, southY + 1}, {lake.x + 7, southY},
        {eastX, lake.y + 4}, {eastX - 2, eastRoadY + 4},
        {eastJoin, eastRoadY},
    }, 1, "road", true)
end

local function canPlaceLakeProp(scene, x, y, nearReeds)
    if not inBounds(x, y) or scene.ground[y][x] ~= "shore"
        or scene._cells[y][x] ~= "." then
        return false
    end
    for _, spawn in pairs(scene.spawns) do
        if math.max(math.abs(spawn.x - x), math.abs(spawn.y - y)) <= 1 then return false end
    end
    if math.max(math.abs(scene.spawn.x - x), math.abs(scene.spawn.y - y)) <= 1 then return false end
    for _, object in ipairs(scene.objects) do
        if math.max(math.abs(object.x - x), math.abs(object.y - y)) <= 1
            and not (nearReeds and object.art == "wild_reeds") then
            return false
        end
    end
    return true
end

local function addLakeProps(scene, lake, seed)
    local used = {}
    local function nearestShore(target, nearReeds)
        local nearest, nearestDistance, nearestScore
        for y = lake.y - lake.radiusY - 5, lake.y + lake.radiusY + 5 do
            for x = lake.x - lake.radiusX - 6, lake.x + lake.radiusX + 6 do
                local key = y * 1000 + x
                if not used[key] and canPlaceLakeProp(scene, x, y, nearReeds) then
                    local distance = (x - target[1]) ^ 2 + (y - target[2]) ^ 2
                    local score = stableNoise(x, y, seed + 37)
                    if not nearest or distance < nearestDistance
                        or (distance == nearestDistance and score > nearestScore) then
                        nearest = {x = x, y = y}
                        nearestDistance, nearestScore = distance, score
                    end
                end
            end
        end
        return nearest
    end

    local reeds = 0
    for _, offset in ipairs({{-7, 0}, {-6, 0}, {-7, 1}, {6, 0}, {7, 0}, {7, 1}}) do
        local target = {lake.x + offset[1], lake.y - lake.radiusY - 1 + offset[2]}
        local candidate = nearestShore(target, true)
        if candidate then
            reeds = reeds + 1
            used[candidate.y * 1000 + candidate.x] = true
            addObject(scene, "lake_reeds_" .. reeds, "wild_reeds", candidate.x, candidate.y, false)
        end
    end

    local rocks = 0
    for _, target in ipairs({
        {lake.x - lake.radiusX + 3, lake.y - lake.radiusY - 2},
        {lake.x + lake.radiusX - 3, lake.y - lake.radiusY - 2},
        {lake.x - lake.radiusX - 2, lake.y + 3},
        {lake.x + lake.radiusX + 2, lake.y + 4},
    }) do
        local candidate = nearestShore(target, false)
        if candidate then
            rocks = rocks + 1
            used[candidate.y * 1000 + candidate.x] = true
            setCell(scene, candidate.x, candidate.y, "#")
            addObject(scene, "lake_rock_" .. rocks, "wild_rock", candidate.x, candidate.y, true)
        end
    end
end

local function roadDistance(scene, x, y, radius)
    for distance = 0, radius do
        for dy = -distance, distance do
            for dx = -distance, distance do
                if math.max(math.abs(dx), math.abs(dy)) == distance then
                    local tx, ty = x + dx, y + dy
                    if inBounds(tx, ty) and scene.ground[ty][tx] == "road" then
                        return distance
                    end
                end
            end
        end
    end
    return radius + 1
end

local function addWoodland(scene, x1, x2, y1, y2, seed, clearingChance, clusterSize)
    local cellWidth, cellHeight = 8, 8
    local cellY = 0
    for top = y1, y2, cellHeight do
        local cellX = 0
        for left = x1, x2, cellWidth do
            local width = math.min(cellWidth, x2 - left + 1)
            local height = math.min(cellHeight, y2 - top + 1)
            local noise = stableNoise(cellX, cellY, seed)
            local centerX = left + stableNoise(cellX, cellY, seed + 1) % width
            local centerY = top + stableNoise(cellX, cellY, seed + 2) % height
            local roadGap = roadDistance(scene, centerX, centerY, 6)
            local clearChance = clearingChance
            if roadGap <= 2 then
                clearChance = clearChance + 22
            elseif roadGap <= 5 then
                clearChance = clearChance + 10
            end

            local count = 0
            local roll = noise % 100
            if roll >= clearChance then
                count = roll < clearChance + 30 and 1
                    or clusterSize + (roll % 4 == 0 and 1 or 0)
                if roadGap <= 2 then
                    count = math.min(count, 1)
                elseif roadGap <= 5 then
                    count = math.min(count, clusterSize)
                end
            end

            for plant = 1, count do
                local offsetX = stableNoise(cellX * 5 + plant, cellY, seed + 3) % 5 - 2
                local offsetY = stableNoise(cellX, cellY * 7 + plant, seed + 4) % 5 - 2
                local x = math.max(left, math.min(left + width - 1, centerX + offsetX))
                local y = math.max(top, math.min(top + height - 1, centerY + offsetY))
                addNatural(scene, x, y, "tree")
            end

            if count >= 2 and roll % 3 == 0 then
                addNatural(scene, centerX, centerY, "shrub")
            end
            cellX = cellX + 1
        end
        cellY = cellY + 1
    end
end

local function addRoadsideGrowth(scene, points, seed)
    for segment = 1, #points - 1 do
        local first, last = points[segment], points[segment + 1]
        local dx, dy = last[1] - first[1], last[2] - first[2]
        local normalX, normalY
        if math.abs(dx) >= math.abs(dy) then normalX, normalY = 0, 1
        else normalX, normalY = 1, 0 end
        local sample = 0
        line(first[1], first[2], last[1], last[2], function(x, y)
            sample = sample + 1
            if sample % 2 ~= 0 or x < 41 or x > 263 then return end
            local chance = x <= 120 and 34 or (x <= 180 and 48 or (x <= 240 and 24 or 9))
            for _, side in ipairs({-1, 1}) do
                local noise = stableNoise(x + segment, y + side, seed)
                if noise % 100 < chance then
                    local offset = 3 + math.floor(noise / 101) % 3
                    local tx, ty = x + normalX * side * offset, y + normalY * side * offset
                    local plant = noise % 5 == 0 and "shrub" or "tree"
                    addNatural(scene, tx, ty, plant)
                end
            end
        end)
    end
end

local function distanceField(scene, includeRoad, points)
    local dist, queue = {}, {}
    for y = 1, Overworld.height do
        dist[y] = {}
    end
    local function seed(x, y)
        if inBounds(x, y) and dist[y][x] == nil then
            dist[y][x] = 0
            queue[#queue + 1] = {x = x, y = y}
        end
    end
    if includeRoad then
        for y = 1, Overworld.height do
            for x = 1, Overworld.width do
                if scene.ground[y][x] == "road" then seed(x, y) end
            end
        end
    end
    for _, point in ipairs(points or {}) do seed(point.x, point.y) end
    local head = 1
    while head <= #queue do
        local cell = queue[head]
        head = head + 1
        local nextDistance = dist[cell.y][cell.x] + 1
        for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local nx, ny = cell.x + delta[1], cell.y + delta[2]
            if inBounds(nx, ny) and dist[ny][nx] == nil then
                dist[ny][nx] = nextDistance
                queue[#queue + 1] = {x = nx, y = ny}
            end
        end
    end
    return dist
end

local function wildlifeNearbyTrees(scene, x, y, radius)
    local count = 0
    for dy = -radius, radius do
        for dx = -radius, radius do
            local tx, ty = x + dx, y + dy
            if inBounds(tx, ty) and scene._cells[ty][tx] == "^" then
                count = count + 1
            end
        end
    end
    return count
end

local function wildlifeNearbyShore(scene, x, y, radius)
    for dy = -radius, radius do
        for dx = -radius, radius do
            local tx, ty = x + dx, y + dy
            if inBounds(tx, ty) and scene.ground[ty][tx] == "shore" then
                return true
            end
        end
    end
    return false
end

local function addWildlife(scene, seed)
    local roadDist = distanceField(scene, true)
    local obstacleSeeds = {{x = scene.spawn.x, y = scene.spawn.y}}
    for _, object in ipairs(scene.objects) do
        obstacleSeeds[#obstacleSeeds + 1] = {x = object.x, y = object.y}
    end
    for _, spawn in pairs(scene.spawns or {}) do
        obstacleSeeds[#obstacleSeeds + 1] = {x = spawn.x, y = spawn.y}
    end
    for _, enemy in ipairs(scene.enemies or {}) do
        obstacleSeeds[#obstacleSeeds + 1] = {x = enemy.x, y = enemy.y}
    end
    local objectDist = distanceField(scene, false, obstacleSeeds)
    local animals = {}

    local function place(spec)
        local candidates = {}
        local seen = {}
        local clearance = math.max(spec.spacing or 2, 3)
        for _, box in ipairs(spec.bounds) do
            for y = box.y1, box.y2 do
                for x = box.x1, box.x2 do
                    local key = y * 1000 + x
                    if not seen[key] then
                        seen[key] = true
                        local ground = scene.ground[y] and scene.ground[y][x]
                        if scene._cells[y][x] == "."
                            and spec.grounds[ground]
                            and (objectDist[y][x] or 999) > clearance then
                            local score = spec.score(x, y, ground)
                            if score then
                                candidates[#candidates + 1] = {x = x, y = y, score = score}
                            end
                        end
                    end
                end
            end
        end
        table.sort(candidates, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            if a.y ~= b.y then return a.y < b.y end
            return a.x < b.x
        end)
        local placed = 0
        for _, candidate in ipairs(candidates) do
            if placed >= spec.count then break end
            local free = true
            for _, other in ipairs(animals) do
                local distance = math.max(math.abs(other.x - candidate.x),
                    math.abs(other.y - candidate.y))
                if distance <= math.max(spec.spacing or 2, 2) then
                    free = false
                    break
                end
            end
            if free then
                placed = placed + 1
                local id = spec.prefix .. "_" .. tostring(placed)
                addObject(scene, id, spec.art, candidate.x, candidate.y, false)
                local object = scene.objects[#scene.objects]
                object.facingRight = stableNoise(candidate.x, candidate.y, seed + 113) % 2 == 0
                animals[#animals + 1] = {x = candidate.x, y = candidate.y}
            end
        end
        return placed
    end

    local grass = {grass = true}
    local grassOrShore = {grass = true, shore = true}
    local noise = function(x, y, salt) return stableNoise(x, y, seed + salt) / 1000003 end

    place({
        art = "wild_hare", prefix = "wildlife_hare", count = 5, spacing = 2,
        grounds = grassOrShore,
        bounds = {{x1 = 44, x2 = 178, y1 = 8, y2 = 52}},
        score = function(x, y)
            local rd = roadDist[y][x]
            if not rd or rd < 2 or rd > 7 then return nil end
            return 1 - math.abs(rd - 4) * 0.12 + noise(x, y, 201) * 0.5
        end,
    })

    place({
        art = "wild_squirrel", prefix = "wildlife_squirrel", count = 5, spacing = 3,
        grounds = grass,
        bounds = {{x1 = 44, x2 = 178, y1 = 6, y2 = 52}},
        score = function(x, y)
            local rd = roadDist[y][x]
            if not rd or rd < 1 or rd > 9 then return nil end
            local trees = wildlifeNearbyTrees(scene, x, y, 2)
            if trees < 2 then return nil end
            return 1 - math.abs(rd - 4) * 0.08 + math.min(trees, 5) * 0.04
                + noise(x, y, 211) * 0.5
        end,
    })

    place({
        art = "wild_fox", prefix = "wildlife_fox", count = 3, spacing = 5,
        grounds = grass,
        bounds = {{x1 = 62, x2 = 180, y1 = 8, y2 = 52}},
        score = function(x, y)
            local rd = roadDist[y][x]
            if not rd or rd < 2 or rd > 9 then return nil end
            return 1 - math.abs(rd - 5) * 0.09 + noise(x, y, 221) * 0.6
        end,
    })

    place({
        art = "wild_stag", prefix = "wildlife_stag_lake", count = 2, spacing = 6,
        grounds = grassOrShore,
        bounds = {{x1 = 60, x2 = 128, y1 = 10, y2 = 56}},
        score = function(x, y)
            if not wildlifeNearbyShore(scene, x, y, 4) then return nil end
            return (scene.ground[y][x] == "shore" and 0.15 or 0)
                + noise(x, y, 231) * 0.8
        end,
    })

    place({
        art = "wild_stag", prefix = "wildlife_stag_old", count = 1, spacing = 6,
        grounds = grass,
        bounds = {{x1 = 138, x2 = 180, y1 = 10, y2 = 50}},
        score = function(x, y)
            local rd = roadDist[y][x]
            if not rd or rd < 2 or rd > 9 then return nil end
            local trees = wildlifeNearbyTrees(scene, x, y, 2)
            if trees < 2 then return nil end
            return 1 - math.abs(rd - 5) * 0.08 + noise(x, y, 241) * 0.6
        end,
    })

    place({
        art = "wild_stag_ancient", prefix = "wildlife_ancient_stag", count = 1, spacing = 8,
        grounds = grass,
        bounds = {{x1 = 120, x2 = 240, y1 = 8, y2 = 52}},
        score = function(x, y)
            local rd = roadDist[y][x]
            if not rd or rd < 5 then return nil end
            local trees = wildlifeNearbyTrees(scene, x, y, 3)
            if trees < 3 then return nil end
            return noise(x, y, 251) + math.min(trees, 8) * 0.015
        end,
    })

    place({
        art = "wild_wolf", prefix = "wildlife_wolf", count = 2, spacing = 8,
        grounds = grass,
        bounds = {{x1 = 130, x2 = 240, y1 = 8, y2 = 52}},
        score = function(x, y)
            local rd = roadDist[y][x]
            if not rd or rd < 5 then return nil end
            local trees = wildlifeNearbyTrees(scene, x, y, 3)
            if trees < 1 then return nil end
            return noise(x, y, 261) + math.min(trees, 6) * 0.02
        end,
    })
end

local function addFarm(scene, x1, y1, x2, y2)
    -- The dedicated crop ground kind is visual-only, so walking through a
    -- field remains possible and the painter can draw continuous furrows.
    for y = y1, y2 do
        for x = x1, x2 do setGround(scene, x, y, "crop") end
    end
end

local function blockFootprint(scene, x, y, width, height)
    local halfWidth = math.floor(width / 2)
    for ty = y - height + 1, y do
        for tx = x - halfWidth, x + halfWidth do setCell(scene, tx, ty, "#") end
    end
end

local BUILDING_FOOTPRINTS = {
    blacksmith = {5, 3}, tailor = {5, 3}, weapons = {5, 3},
    guild = {5, 3}, chapel = {5, 3},
    market = {5, 2},
    tavern = {7, 4}, lord_hall = {7, 4},
}

local function addBuilding(scene, id, art, x, y, label, entrance)
    local footprint = assert(BUILDING_FOOTPRINTS[art], "missing footprint for " .. art)
    blockFootprint(scene, x, y, footprint[1], footprint[2])
    addObject(scene, id, art, x, y, true, label)
    if entrance then
        local object = scene.objects[#scene.objects]
        object.entrance = true
        -- Doorway art occupies a screen-space region, not the building's tile footprint.
        object.visual = {pick = {x = -65, y = -110, w = 145, h = 155}}
    end
end

local function addTown(scene)
    -- A timber gatehouse interrupts the town's west wall; the road stays
    -- open through its middle and the guard posts remain approachable.
    for y = 2, 59 do
        if y < 28 or y > 37 then setCell(scene, 311, y, "#") end
    end
    for y = 2, 25 do
        addObject(scene, "town_wall_n" .. y, "wall", 311, y, false)
    end
    for y = 38, 59 do
        addObject(scene, "town_wall_s" .. y, "wall", 311, y, false)
    end
    blockFootprint(scene, 311, 28, 3, 3)
    addObject(scene, "gate_tower_north", "gate_tower", 311, 28, false)
    blockFootprint(scene, 311, 37, 3, 3)
    addObject(scene, "gate_tower_south", "gate_tower", 311, 37, false)

    addObject(scene, "town_guard_1", "town_guard", 314, 29, true, "守卫")
    addObject(scene, "town_guard_2", "town_guard", 314, 35, true, "守卫")

    -- Seven public facilities face the streets, with the lord's hall beyond
    -- the lower square. Object IDs are the interaction keys used by Story;
    -- labels are the nameplates shown above each frontage.
    addBuilding(scene, "blacksmith", "blacksmith", 322, 23, "铁匠铺", true)
    addBuilding(scene, "tailor", "tailor", 338, 23, "裁缝铺", true)
    addBuilding(scene, "weapons", "weapons", 354, 23, "武器店", true)
    addBuilding(scene, "tavern", "tavern", 322, 43, "酒馆")
    addBuilding(scene, "guild", "guild", 338, 43, "刺客公会")
    addBuilding(scene, "market", "market", 354, 43, nil)
    -- The market is an open stall: its goods are sold by the vendor standing
    -- at the corner beside it instead of behind an enterable doorway.
    addObject(scene, "market_vendor", "shop_market", 351, 43, true, "集市商贩")
    addBuilding(scene, "chapel", "chapel", 322, 54, "小教堂")
    addBuilding(scene, "lord_hall", "lord_hall", 347, 53, nil)
    addObject(scene, "lord", "lord", 347, 55, true, "领主")

    paintPlaza(scene, 330, 29, 343, 37)
    -- A broad paved high street connects the gate mouth directly to the
    -- plaza; its north and south approaches remain inside the clear tower gap.
    paintRoad(scene, {
        {310, 32}, {330, 32},
    }, 1, "stone")
    paintRoad(scene, {
        {322, 32}, {322, 24},
    }, 0, "stone")
    paintRoad(scene, {
        {338, 32}, {338, 24},
    }, 0, "stone")
    paintRoad(scene, {
        {343, 32}, {354, 32}, {354, 24},
    }, 0, "stone")
    -- Repaint the main road's eastern run over its full width as stone;
    -- the market and lord lanes branch south from this broad surface.
    paintRoad(scene, {
        {337, 34}, {348, 34}, {359, 32},
    }, 1, "stone")
    paintRoad(scene, {
        {318, 33}, {318, 44}, {322, 44},
    }, 0, "stone")
    paintRoad(scene, {
        {341, 37}, {341, 44}, {338, 44},
    }, 0, "stone")
    paintRoad(scene, {
        {351, 34}, {351, 44}, {354, 44},
    }, 0, "stone")
    paintRoad(scene, {
        {318, 44}, {318, 55}, {322, 55},
    }, 0, "stone")
    paintRoad(scene, {
        {351, 44}, {351, 56}, {347, 56},
    }, 0, "stone")

    -- Ordinary villagers share the old refugee sprites but are deliberately
    -- non-interactive: they add life without implying a new named character.
    addStaticResident(scene, "townsfolk_1", "refugee1", 330, 28, "村民")
    addStaticResident(scene, "townsfolk_2", "refugee2", 357, 44, "村民")
    addStaticResident(scene, "townsfolk_3", "refugee3", 347, 29, "村民")
end

local function buildVillage(story, scene)
    local source = {}
    for key, value in pairs(story or {}) do source[key] = value end
    source.area = "village"
    source.phase = story and story.phase or "camp"
    local village = Scenes.build(source)
    for y, row in ipairs(village.mapData) do
        for x = 1, #row do setCell(scene, x, y, row:sub(x, x)) end
    end
    copySceneObjects(scene, village, 0, 0)
    scene.spawn = {x = village.spawn.x, y = village.spawn.y}
    scene.spawns.village = {x = village.spawn.x, y = village.spawn.y}
    -- The local scene's east wall is opened only where the road leaves town.
    for x = 38, 40 do
        for y = 13, 15 do setCell(scene, x, y, ".") end
    end
end

local function buildConvoy(scene)
    local convoy = Scenes.build({area = "convoy"})
    local dx, dy = 190, 18
    -- Carry the fixed encounter and scenery as authored in the local scene.
    -- Its rectangular outer walls are local-map edges, not walls in the
    -- seamless world, so only its interior collision tiles are copied.
    for y = 5, 21 do
        for x = 5, 37 do
            local char = convoy.mapData[y]:sub(x, x)
            if char == "#" then setCell(scene, x + dx, y + dy, char) end
        end
    end
    copySceneObjects(scene, convoy, dx, dy)
    for _, enemy in ipairs(convoy.enemies or {}) do
        scene.enemies[#scene.enemies + 1] = {
            x = enemy.x + dx,
            y = enemy.y + dy,
            type = enemy.type,
        }
    end
    scene.spawns.convoy = {x = convoy.spawn.x + dx, y = convoy.spawn.y + dy}
end

function Overworld.build(story)
    local runSeed = getRunSeed(story)
    local scene = {
        mapData = {},
        objects = {},
        enemies = {},
        items = {},
        spawn = {x = 20, y = 13},
        spawns = {},
        ground = {},
        _cells = {},
    }

    for y = 1, Overworld.height do
        local cells, ground = {}, {}
        for x = 1, Overworld.width do
            cells[x], ground[x] = ".", "grass"
        end
        scene._cells[y], scene.ground[y] = cells, ground
    end
    for x = 1, Overworld.width do
        setCell(scene, x, 1, "#")
        setCell(scene, x, Overworld.height, "#")
    end
    for y = 1, Overworld.height do
        setCell(scene, 1, y, "#")
        setCell(scene, Overworld.width, y, "#")
    end

    buildVillage(story, scene)
    buildConvoy(scene)
    scene.spawns.village_woods = {x = 63, y = 21}
    scene.spawns.wooded_road = {x = 123, y = 20}
    scene.spawns.old_bridge = {x = 250, y = 28}
    scene.spawns.rothenforst = {x = 303, y = 32}

    -- The travelled road winds through a young birch edge, old dark pines,
    -- the wagon wreck, a single narrow bridge, then the town gate.
    local mainRoad = {
        {36, 13}, {43, 13}, {49, 17}, {57, 20},
        {65, 21}, {72, 19}, {80, 16}, {89, 17}, {97, 20}, {106, 22}, {117, 20},
        {127, 20}, {136, 17}, {145, 18}, {153, 22}, {162, 22}, {171, 19}, {180, 21},
        {188, 23}, {195, 27}, {199, 31}, {204, 33}, {213, 33}, {220, 31}, {232, 30},
        {243, 28}, {252, 28}, {260, 30}, {263, 30}, {276, 30},
        {285, 31}, {300, 32}, {307, 32}, {318, 32}, {328, 32}, {337, 34}, {348, 34}, {359, 32},
    }
    local fixedRoadY = {
        [36] = true, [43] = true, [80] = true, [117] = true, [127] = true,
        [145] = true, [204] = true, [213] = true, [252] = true, [260] = true, [263] = true,
    }
    for index, point in ipairs(mainRoad) do
        if point[1] > 43 and point[1] < 264 and not fixedRoadY[point[1]] then
            point[2] = point[2] + stableNoise(point[1], index, runSeed + 41) % 5 - 2
        end
    end
    paintRoad(scene, mainRoad, 1, "road")
    local lake = addLake(scene, runSeed)
    addLakeRoutes(scene, mainRoad, lake)
    addLakeProps(scene, lake, runSeed)

    -- The river is a real continuous barrier: only the three central tiles
    -- are walkable. Deck graphics cover the rails' seven-row footprint.
    for y = 1, Overworld.height do
        for x = 265, 276 do
            setGround(scene, x, y, "water")
            setCell(scene, x, y, "#")
        end
    end
    for y = 29, 31 do
        for x = 265, 276 do
            setGround(scene, x, y, "bridge")
            setCell(scene, x, y, ".")
        end
    end
    addObject(scene, "bridge_rail", "bridge_rail", 270, 32, false)
    scene.objects[#scene.objects].sortY = 32
    addObject(scene, "francis", "francis", 272, 29, true, "深红")

    -- Seeded clusters cover the wild regions rather than placing a few trees
    -- at fixed coordinates. Dense old growth, lighter birch edge, and open
    -- wagon and river approaches create clearings around the same winding road.
    addWoodland(scene, 41, 120, 4, 56, runSeed + 10, 34, 2)
    addWoodland(scene, 121, 180, 4, 56, runSeed + 28, 16, 3)
    addWoodland(scene, 181, 240, 4, 56, runSeed + 52, 46, 2)
    addWoodland(scene, 241, 263, 4, 56, runSeed + 70, 66, 1)
    addRoadsideGrowth(scene, mainRoad, runSeed + 82)

    -- A few larger weathered rocks and stumps punctuate the verge.
    for _, marker in ipairs({
        {"roadside_stump_a", "stump", 59, 24},
        {"roadside_boulder_a", "boulder", 84, 30},
        {"roadside_stump_b", "stump2", 119, 28},
        {"roadside_boulder_b", "boulder", 133, 31},
        {"roadside_stump_c", "stump", 156, 10},
        {"roadside_boulder_c", "boulder", 179, 31},
    }) do
        addNaturalProp(scene, marker[1], marker[2], marker[3], marker[4])
    end

    -- Furrows sit beyond the bridge approach and outside the town's streets.
    addFarm(scene, 282, 8, 289, 19)
    addFarm(scene, 291, 8, 299, 19)
    addFarm(scene, 282, 24, 289, 27)
    addFarm(scene, 291, 24, 299, 27)
    addFarm(scene, 282, 36, 290, 39)
    addFarm(scene, 292, 36, 299, 39)
    addFarm(scene, 282, 43, 290, 54)
    addFarm(scene, 292, 43, 299, 54)

    -- The plaza and continuous frontage streets, rather than stray paving,
    -- make the destination read as a connected town.
    addTown(scene)
    addWildlife(scene, runSeed)

    for y = 1, Overworld.height do
        scene.mapData[y] = table.concat(scene._cells[y])
    end
    scene._cells = nil
    return scene
end

return Overworld
