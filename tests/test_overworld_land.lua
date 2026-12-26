-- The continuous first journey: stable six-region geometry, open roads,
-- landmark approach tiles, village repairs and the river's single crossing.
local Overworld = require("src.story.overworld")
local Scenes = require("src.story.scenes")
local StoryAreas = require("src.core.story_areas")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertFalse(value, message)
    if value then error(message or "expected false", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function tileKey(x, y)
    return y * 1000 + x
end

local function objectById(scene, id)
    for _, object in ipairs(scene.objects) do
        if object.id == id then return object end
    end
end

local function mapBlocked(scene, x, y)
    return StoryAreas.mapIsSolid("overworld", scene.mapData, x, y)
end

local function blockedTiles(scene, includeActors)
    local blocked = {}
    for y, row in ipairs(scene.mapData) do
        for x = 1, #row do
            if mapBlocked(scene, x, y) then blocked[tileKey(x, y)] = true end
        end
    end
    for _, object in ipairs(scene.objects) do
        if object.solid then blocked[tileKey(object.x, object.y)] = true end
    end
    if includeActors then
        for _, enemy in ipairs(scene.enemies) do blocked[tileKey(enemy.x, enemy.y)] = true end
    end
    return blocked
end

local function reachableFrom(scene, blocked, start)
    local reach, queue = {}, {start}
    local head = 1
    if blocked[tileKey(start.x, start.y)] then return reach end
    reach[tileKey(start.x, start.y)] = true
    while head <= #queue do
        local current = queue[head]
        head = head + 1
        for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local x, y = current.x + delta[1], current.y + delta[2]
            local row = scene.mapData[y]
            local key = tileKey(x, y)
            if row and x >= 1 and x <= #row and not blocked[key] and not reach[key] then
                reach[key] = true
                queue[#queue + 1] = {x = x, y = y}
            end
        end
    end
    return reach
end

local function reachableGround(scene, start, kind)
    local startKey = tileKey(start.x, start.y)
    local reach = {[startKey] = true}
    local queue, head = {start}, 1
    while head <= #queue do
        local current = queue[head]
        head = head + 1
        for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local x, y = current.x + delta[1], current.y + delta[2]
            local row = scene.mapData[y]
            local key = tileKey(x, y)
            if row and x >= 1 and x <= #row and not mapBlocked(scene, x, y)
                and scene.ground[y][x] == kind and not reach[key] then
                reach[key] = true
                queue[#queue + 1] = {x = x, y = y}
            end
        end
    end
    return reach
end

local function objectHasReachableApproach(object, reach)
    if not object.solid and reach[tileKey(object.x, object.y)] then return true end
    for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
        if reach[tileKey(object.x + delta[1], object.y + delta[2])] then return true end
    end
    return false
end

local function sameScene(first, second)
    if #first.mapData ~= #second.mapData or #first.objects ~= #second.objects then return false end
    for y, row in ipairs(first.mapData) do
        if row ~= second.mapData[y] then return false end
        for x, kind in ipairs(first.ground[y]) do
            if kind ~= second.ground[y][x] then return false end
        end
    end
    for i, object in ipairs(first.objects) do
        local other = second.objects[i]
        if object.id ~= other.id or object.art ~= other.art or object.x ~= other.x
            or object.y ~= other.y or object.solid ~= other.solid
            or object.interactive ~= other.interactive or object.label ~= other.label
            or object.sortY ~= other.sortY then
            return false
        end
    end
    for id, spawn in pairs(first.spawns) do
        local other = second.spawns[id]
        if not other or spawn.x ~= other.x or spawn.y ~= other.y then return false end
    end
    if #first.enemies ~= #second.enemies then return false end
    for i, enemy in ipairs(first.enemies) do
        local other = second.enemies[i]
        if enemy.x ~= other.x or enemy.y ~= other.y or enemy.type ~= other.type then return false end
    end
    return true
end

local function countTerrain(scene, x1, x2, kind)
    local count = 0
    for _, row in ipairs(scene.mapData) do
        for x = x1, x2 do
            if row:sub(x, x) == kind then count = count + 1 end
        end
    end
    return count
end

local function countTreesNear(scene, centerX, centerY, radius)
    local count = 0
    for y = centerY - radius, centerY + radius do
        for x = centerX - radius, centerX + radius do
            if math.max(math.abs(x - centerX), math.abs(y - centerY)) > 1
                and scene.mapData[y]:sub(x, x) == "^" then
                count = count + 1
            end
        end
    end
    return count
end

local function makeStory()
    return {
        area = "village",
        phase = "camp",
        noteAvailable = true,
        building = true,
        omiPresent = true,
    }
end

return function(register)
    register("overworld exposes six exact 60-tile regions and stable ground layout", function()
        local expected = {
            {"village", 1, 60},
            {"village_woods", 61, 120},
            {"wooded_road", 121, 180},
            {"convoy", 181, 240},
            {"old_bridge", 241, 300},
            {"rothenforst", 301, 360},
        }
        for index, area in ipairs(expected) do
            assertEqual(Overworld.index[area[1]], index - 1, area[1] .. " zero-based index")
            assertEqual(Overworld.areaAt(area[2], 30), area[1], area[1] .. " west edge")
            assertEqual(Overworld.areaAt(area[3], 30), area[1], area[1] .. " east edge")
        end
        assertEqual(Overworld.areaAt(0, 30), nil)
        assertEqual(Overworld.areaAt(361, 30), nil)
        assertEqual(Overworld.areaAt(30, 0), nil)
        assertEqual(Overworld.areaAt(30, 61), nil)
        assertEqual(Overworld.areaAt(60.5, 30), nil)

        local scene, repeated = Overworld.build(makeStory()), Overworld.build(makeStory())
        assertEqual(#scene.mapData, 60, "overworld map height")
        assertEqual(#scene.ground, 60, "overworld ground height")
        for y, row in ipairs(scene.mapData) do
            assertEqual(#row, 360, "map row " .. y .. " width")
            assertEqual(#scene.ground[y], 360, "ground row " .. y .. " width")
            for x, kind in ipairs(scene.ground[y]) do
                assertTrue(kind == "grass" or kind == "road" or kind == "stone"
                    or kind == "water" or kind == "bridge" or kind == "crop",
                    "unknown ground at " .. x .. "," .. y .. ": " .. tostring(kind))
            end
        end
        for x = 1, 360 do
            assertTrue(mapBlocked(scene, x, 1), "north world edge stays sealed")
            assertTrue(mapBlocked(scene, x, 60), "south world edge stays sealed")
        end
        for y = 1, 60 do
            assertTrue(mapBlocked(scene, 1, y), "west world edge stays sealed")
            assertTrue(mapBlocked(scene, 360, y), "east world edge stays sealed")
        end
        for y = 13, 15 do
            for x = 38, 40 do
                assertFalse(mapBlocked(scene, x, y), "village exit remains open")
            end
        end
        local seenObjects = {}
        for _, object in ipairs(scene.objects) do
            assertFalse(seenObjects[object.id], "object IDs stay unique: " .. object.id)
            seenObjects[object.id] = true
        end
        for _, waypoint in ipairs({
            {36, 13, "road"}, {80, 16, "road"}, {145, 18, "road"},
            {210, 33, "road"}, {265, 30, "bridge"}, {327, 32, "stone"},
        }) do
            assertEqual(scene.ground[waypoint[2]][waypoint[1]], waypoint[3],
                "the meandering route reaches each region")
            assertFalse(mapBlocked(scene, waypoint[1], waypoint[2]),
                "the authored route cell is walkable")
        end
        assertTrue(countTerrain(scene, 61, 120, "^") >= 35,
            "the village woods should have a meaningful tree canopy")
        assertTrue(countTerrain(scene, 121, 180, "^") >= 60,
            "the old road woods should have a distinct tree canopy")
        local youngRoadTrees = countTreesNear(scene, 80, 16, 8)
        local oldRoadTrees = countTreesNear(scene, 145, 18, 8)
        assertTrue(youngRoadTrees >= 3,
            "young woodland should frame the road inside player view")
        assertTrue(oldRoadTrees >= 3,
            "old woodland should frame the road inside player view")
        assertTrue(oldRoadTrees > youngRoadTrees,
            "the old road should feel denser than the birch-edge path")
        assertTrue(countTreesNear(scene, 204, 33, 8) <= 2,
            "the convoy approach should stay open enough to read the wagon and souls")
        assertEqual(scene.ground[32][360], "grass", "road paint cannot enter the east sealed edge")
        assertTrue(sameScene(scene, repeated), "refreshing must not move or regenerate the authored scene")
    end)

    register("overworld keeps the village and translated wagon encounter, with reachable chunk spawns", function()
        local scene = Overworld.build(makeStory())
        assertEqual(scene.spawn.x, 20, "village spawn x stays local")
        assertEqual(scene.spawn.y, 13, "village spawn y stays local")
        assertEqual(scene.spawns.village.x, 20)
        assertEqual(scene.spawns.village.y, 13)
        local villageWell = objectById(scene, "well")
        assertTrue(villageWell and villageWell.x == 26 and villageWell.y == 13,
            "village objects retain their local positions")

        local cart = objectById(scene, "cart")
        assertTrue(cart and cart.x == 210 and cart.y == 29, "wagon uses the agreed +190,+18 offset")
        local collision = blockedTiles(scene, false)
        for y = 28, 29 do
            for x = 209, 211 do
                assertTrue(collision[tileKey(x, y)], "wagon collision must cover its 3x2 footing")
            end
        end
        assertEqual(scene.spawns.convoy.x, 205)
        assertEqual(scene.spawns.convoy.y, 31)
        local expectedSouls = {
            [tileKey(207, 29)] = true, [tileKey(209, 26)] = true,
            [tileKey(212, 32)] = true, [tileKey(211, 34)] = true,
        }
        for _, enemy in ipairs(scene.enemies) do
            if enemy.type == "soul" then expectedSouls[tileKey(enemy.x, enemy.y)] = nil end
        end
        assertTrue(next(expectedSouls) == nil, "all convoy souls should keep their translated encounter positions")

        local blocked = blockedTiles(scene, true)
        local reach = reachableFrom(scene, blocked, scene.spawn)
        for id, spawn in pairs(scene.spawns) do
            assertTrue(not blocked[tileKey(spawn.x, spawn.y)], id .. " spawn is collision-free")
            assertTrue(reach[tileKey(spawn.x, spawn.y)], id .. " spawn remains connected by the road")
        end
        for _, object in ipairs(scene.objects) do
            if object.interactive then
                assertTrue(objectHasReachableApproach(object, reach),
                    "no isolated interaction: " .. object.id .. " at " .. object.x .. "," .. object.y)
            end
        end
    end)

    register("overworld facilities, guards, the lord, farms, and the sole footbridge are reachable", function()
        local scene = Overworld.build(makeStory())
        local blocked = blockedTiles(scene, true)
        local reach = reachableFrom(scene, blocked, scene.spawn)
        local required = {
            "blacksmith", "tailor", "weapons", "tavern", "guild", "market", "market_vendor", "chapel",
            "town_guard_1", "town_guard_2", "lord", "francis", "bridge_rail",
        }
        for _, id in ipairs(required) do
            local object = objectById(scene, id)
            assertTrue(object ~= nil, "missing landmark " .. id)
            assertTrue(objectHasReachableApproach(object, reach), id .. " needs an open interaction/approach tile")
        end
        for _, id in ipairs({"blacksmith", "tailor", "weapons", "tavern", "guild", "market_vendor", "chapel", "lord"}) do
            local object = objectById(scene, id)
            assertTrue(object.interactive and object.label and object.label ~= "",
                id .. " must retain an interaction label")
            assertTrue(reach[tileKey(object.x, object.y + 1)],
                id .. " must be approachable from its south frontage")
        end
        assertFalse(objectById(scene, "market").interactive,
            "the market stall itself is scenery; its vendor is the interaction")
        for _, id in ipairs({"town_guard_1", "town_guard_2"}) do
            local guard = objectById(scene, id)
            assertEqual(guard.label, "守卫", id .. " displays its profession")
            assertTrue(guard.interactive, id .. " remains conversational")
            assertTrue(reach[tileKey(guard.x, guard.y + 1)],
                id .. " must be approachable from the town entrance")
        end
        for _, id in ipairs({"townsfolk_1", "townsfolk_2", "townsfolk_3"}) do
            local resident = objectById(scene, id)
            assertFalse(resident.interactive, id .. " has no false interaction prompt")
            assertEqual(resident.label, "村民", id .. " displays its profession")
            assertTrue(resident.staticLabel, id .. " shows a static nameplate")
        end

        for _, spec in ipairs({
            {"blacksmith", 5, 3}, {"tailor", 5, 3}, {"weapons", 5, 3},
            {"guild", 5, 3}, {"chapel", 5, 3}, {"market", 5, 2},
            {"tavern", 7, 4}, {"lord_hall", 7, 4},
        }) do
            local building = objectById(scene, spec[1])
            local halfWidth, height = math.floor((spec[2] - 1) / 2), spec[3]
            assertTrue(building ~= nil, "missing rendered building " .. spec[1])
            for y = building.y - height + 1, building.y do
                for x = building.x - halfWidth, building.x + halfWidth do
                    assertTrue(mapBlocked(scene, x, y),
                        spec[1] .. " footprint must include " .. x .. "," .. y)
                end
            end
            assertFalse(mapBlocked(scene, building.x, building.y - height),
                spec[1] .. " must not have an invisible blocker above its footprint")
            assertFalse(mapBlocked(scene, building.x - halfWidth - 1, building.y),
                spec[1] .. " must not have an invisible west blocker")
            assertFalse(mapBlocked(scene, building.x + halfWidth + 1, building.y),
                spec[1] .. " must not have an invisible east blocker")
            assertTrue(reach[tileKey(building.x, building.y + 1)],
                spec[1] .. " south tile must remain reachable")
        end
        for _, tower in ipairs({{"gate_tower_north", 311, 28}, {"gate_tower_south", 311, 37}}) do
            assertTrue(objectById(scene, tower[1]) ~= nil, "missing gate tower")
            for y = tower[3] - 2, tower[3] do
                for x = tower[2] - 1, tower[2] + 1 do
                    assertTrue(mapBlocked(scene, x, y), "gate tower collision must match its 3x3 facade")
                end
            end
        end

        assertEqual(scene.ground[10][285], "crop", "north farm uses cultivated ground")
        assertEqual(scene.ground[50][293], "crop", "south farm uses cultivated ground")
        assertEqual(scene.ground[27][285], "crop", "north frontage plots reach the road view")
        assertEqual(scene.ground[36][293], "crop", "south frontage plots reach the road view")
        assertEqual(scene.ground[10][290], "grass", "north plots keep a walkable dividing lane")
        assertEqual(scene.ground[50][291], "grass", "south plots keep a walkable dividing lane")
        assertFalse(mapBlocked(scene, 285, 10), "crop visuals never block walking")
        assertFalse(mapBlocked(scene, 293, 50), "southern crop visuals never block walking")
        assertTrue(reach[tileKey(285, 10)], "north farm remains accessible")
        assertTrue(reach[tileKey(293, 50)], "south farm remains accessible")
        assertTrue(reach[tileKey(285, 27)] and reach[tileKey(293, 36)],
            "roadside crop plots remain walkable")
        assertEqual(scene.ground[31][285], "road", "crops leave the main road intact")
        assertEqual(scene.ground[28][285], "grass", "north plot leaves a walkable verge")
        assertEqual(scene.ground[35][293], "grass", "south plot leaves a walkable verge")
        local gateStone = reachableGround(scene, {x = 310, y = 32}, "stone")
        for x = 310, 343 do
            for y = 31, 33 do
                assertEqual(scene.ground[y][x], "stone",
                    "wide paved high street joins the gate to the plaza")
                assertTrue(gateStone[tileKey(x, y)], "high street cannot have a dirt gap")
            end
        end
        for x = 347, 351 do
            for y = 32, 35 do
                assertEqual(scene.ground[y][x], "stone",
                    "east junction cannot leave mud strips inside the paved street")
                assertFalse(mapBlocked(scene, x, y),
                    "east street repaint cannot change collision")
            end
        end
        for _, frontage in ipairs({
            {322, 24}, {338, 24}, {354, 24},
            {322, 44}, {338, 44}, {354, 44},
            {322, 55}, {347, 56},
        }) do
            assertEqual(scene.ground[frontage[2]][frontage[1]], "stone",
                "a paved path reaches every south-facing door")
            assertTrue(gateStone[tileKey(frontage[1], frontage[2])],
                "all service paths connect to the gate and plaza")
        end

        for y = 2, 59 do
            local gateOpen = y >= 29 and y <= 34
            assertEqual(mapBlocked(scene, 311, y), not gateOpen,
                "town wall only opens at the gate row " .. y)
        end

        local rail, francis = objectById(scene, "bridge_rail"), objectById(scene, "francis")
        assertEqual(rail.x, 270)
        assertEqual(rail.y, 32)
        assertEqual(rail.sortY, 32)
        assertEqual(francis.x, 272)
        assertEqual(francis.y, 29)
        for y = 1, 60 do
            for x = 265, 276 do
                local shouldPass = y >= 29 and y <= 31
                assertEqual(mapBlocked(scene, x, y), not shouldPass,
                    "river collision at " .. x .. "," .. y)
                assertEqual(scene.ground[y][x], shouldPass and "bridge" or "water",
                    "river ground at " .. x .. "," .. y)
            end
        end
        assertFalse(mapBlocked(scene, 264, 30), "west river bank remains passable")
        assertFalse(mapBlocked(scene, 277, 30), "east river bank remains passable")
        for x = 265, 276 do
            assertTrue(reach[tileKey(x, 30)], "the bridge deck must carry the route at row 30")
        end
    end)

    register("the completed village keeps the well clear of a reachable carpenter", function()
        local scene = Scenes.build({
            area = "village", phase = "camp", noteAvailable = true,
            building = true, omiPresent = true,
        })
        local well, carpenter
        for _, object in ipairs(scene.objects) do
            if object.id == "well" then well = object end
            if object.id == "carpenter" then carpenter = object end
        end
        assertTrue(well and carpenter, "completed village has its well and carpenter")
        assertFalse(well.x == carpenter.x and well.y == carpenter.y,
            "the carpenter cannot overlap the well anchor")
        local blocked = blockedTiles(scene, false)
        local reach = reachableFrom(scene, blocked, scene.spawn)
        assertTrue(objectHasReachableApproach(well, reach), "well keeps an approach tile")
        assertTrue(objectHasReachableApproach(carpenter, reach), "carpenter is reachable after construction")
    end)

    register("non-functional village residents are named villagers without interaction prompts", function()
        local scene = Scenes.build(makeStory())
        local count = 0
        for _, object in ipairs(scene.objects) do
            if object.id:match("^refugee%d+$") then
                count = count + 1
                assertEqual(object.label, "村民", object.id .. " displays its profession")
                assertTrue(object.staticLabel, object.id .. " shows a static nameplate")
                assertFalse(object.interactive, object.id .. " is not interactive")
            end
        end
        assertEqual(count, 5, "all non-functional village residents remain in the scene")
    end)
end
