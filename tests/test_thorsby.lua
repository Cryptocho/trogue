local Events = require("src.core.events")
local Coordinates = require("src.core.coordinates")
local ForestPassage = require("src.core.forest_passage")
local Terrain = require("src.core.terrain")
local Timber = require("src.story.timber")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function check(condition, message)
    if not condition then error(message, 2) end
end

-- Real main.lua / MapRenderer / FogOfWar callbacks without graphics.
local function makeForest(rows, storyMode)
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    env.love = {keyboard = {isDown = function() return false end}}
    local game = assert(loadfile("src/main.lua", "t", env))()
    local map = assert(loadfile("src/systems/map_renderer.lua", "t", env))()
    local fog = assert(loadfile("src/systems/fog_of_war.lua", "t", env))()
    map.init = nil
    map:loadMap(rows, "forest")
    map.savedMapData = rows
    local world = require("src.core.ecs").createWorld()
    world.eventBus = Events.createEventBus()
    world:addSystem(map)
    world:addSystem(fog)
    fog.viewRange = 2
    fog:loadMap(map.width, map.height)
    game.world, game.events = world, world.eventBus
    game.churchEntrancePos = assert(map.entrancePos)
    game.villageEntrancePos = assert(map.villageEntrancePos)
    if storyMode then
        game.story = {area = "forest", phase = "camp", panel = nil, timber = Timber.create()}
        game.storyScene = {objects = {}}
    end
    game.playerId = world:spawn({
        Player = {level = 3}, Position = {x = map.villageEntrancePos.x, y = map.villageEntrancePos.y},
        Stats = {current = {hp = 42}}, Buffs = {activeBuffs = {}}, PositionTween = {active = true},
    })
    fog:update(world, 0)
    return game, env.love, map, fog
end

return function(register)
    register("Thorsby map data and the real renderer agree on terrain, props and exits", function()
        local MapGenerator = require("src.utils.map_generator")
        local Thorsby = require("src.data.thorsby")
        local mapData = MapGenerator.generateMap("thorsby", Thorsby.width, Thorsby.height)
        equal(#mapData, Thorsby.height)
        equal(#mapData[1], Thorsby.width)
        equal(#Thorsby.ground, Thorsby.height)
        for y = 1, #mapData do
            equal(#mapData[y], Thorsby.width, "row " .. y)
            equal(#Thorsby.ground[y], Thorsby.width, "ground row " .. y)
        end

        local env = {}
        for key, value in pairs(_G) do env[key] = value end
        local map = assert(loadfile("src/systems/map_renderer.lua", "t", env))()
        map.init = nil
        map:loadMap(mapData, "thorsby")
        check(map.isVillageMap and not map.isChurchMap, "village map detection failed")
        equal(map.width, Thorsby.width)
        equal(map.height, Thorsby.height)
        local exitX, exitY
        local anchors = 0
        for y = 1, Thorsby.height do
            for x = 1, Thorsby.width do
                local char = mapData[y]:sub(x, x)
                if char == "E" then
                    exitX, exitY = x, y
                elseif char == "^" then
                    check(map:isSolid(x, y), "forest-edge tree is not solid at " .. x .. "," .. y)
                elseif Thorsby.objects[char] then
                    anchors = anchors + 1
                    check(Thorsby.objects[char].sprite ~= nil, "prop without sprite: " .. char)
                end
            end
        end
        check(exitX and exitY, "Thorsby has no forest exit")
        equal(map.exitPos.x, exitX)
        equal(map.exitPos.y, exitY)
        check(map:isExitTile(exitX, exitY), "exit tile was not recognized")
        check(not map:isSolid(exitX, exitY), "exit tile must be walkable")
        equal(#map.village.glows, 1, "Thorsby should have exactly one campfire glow")

        -- The campfire and prop footprints are solid; the path around them is not.
        local fire = map.village.glows[1]
        check(map:isSolid(fire.x, fire.y), "campfire tile is walkable")
        check(map:isSolid(fire.x - 1, fire.y), "campfire ring is walkable")
        check(not map:isSolid(fire.x, fire.y - 2), "ground north of the fire was blocked")
        check(map:isSolid(27, 15), "big tent anchor is walkable")
        check(map:isSolid(25, 14), "big tent footprint is walkable")
        check(not map:isSolid(27, 16), "ground in front of the big tent was blocked")
        -- The shabby wooden hut by the blacksmith blocks its 5x3 footprint and
        -- leaves the ground in front of the door walkable.
        check(map:isSolid(31, 25), "hut anchor is walkable")
        check(map:isSolid(29, 23) and map:isSolid(33, 25), "hut footprint corners are walkable")
        check(map:isSolid(31, 23), "hut footprint top row is walkable")
        check(not map:isSolid(31, 26), "ground in front of the hut was blocked")
        check(not map:isSolid(30, 26), "blacksmith spot in front of the hut was blocked")
        check(anchors >= 30, "expected the authored village props, found " .. anchors)

        -- Spawn tile above the exit and the camp are connected by walking.
        local spawnX, spawnY = exitX, exitY - 1
        check(not map:isSolid(spawnX, spawnY), "village spawn tile is solid")
        local seen = {[spawnY] = {[spawnX] = true}}
        local queue = {{x = spawnX, y = spawnY}}
        local head = 1
        while head <= #queue do
            local current = queue[head]
            head = head + 1
            for _, direction in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
                local nx, ny = current.x + direction[1], current.y + direction[2]
                if Coordinates.isInBounds(nx, ny, map.width, map.height)
                    and not map:isSolid(nx, ny)
                    and not (seen[ny] and seen[ny][nx]) then
                    seen[ny] = seen[ny] or {}
                    seen[ny][nx] = true
                    queue[#queue + 1] = {x = nx, y = ny}
                end
            end
        end
        check(seen[fire.y] and seen[fire.y][fire.x - 2], "west camp edge is unreachable from the exit")
        check(seen[fire.y + 2] and seen[fire.y + 2][fire.x], "ground south of the fire is unreachable")
        check(seen[26] and seen[26][30], "the blacksmith's doorstep is unreachable")
        for _, npc in ipairs(Thorsby.npcs) do
            check(not map:isSolid(npc.x, npc.y), "villager stands in a solid tile: " .. npc.id)
            local adjacent = false
            for _, direction in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
                local nx, ny = npc.x + direction[1], npc.y + direction[2]
                if seen[ny] and seen[ny][nx] then adjacent = true end
            end
            check(adjacent, "player cannot reach villager " .. npc.id)
        end
    end)

    register("forest trailhead is placed about six walking tiles from the spawn", function()
        local rows = {}
        for y = 1, 30 do rows[y] = string.rep(".", 30) end
        local church = ForestPassage.placeEntrance(rows, {{x = 4, y = 4}})
        check(church, "church entrance was not placed")
        local spawn = {x = 20, y = 18}
        local village = ForestPassage.placeVillageEntrance(rows, {{x = 17, y = 18}}, church, spawn)
        check(village, "village entrance was not placed")
        equal(rows[village.y]:sub(village.x, village.x), "V")
        local walk = math.abs(village.x - spawn.x) + math.abs(village.y - spawn.y)
        equal(walk, 6, "trailhead should sit six walking tiles from the spawn")
        check(Coordinates.manhattanDistance(village.x, village.y, church.x, church.y) >= 4,
            "village trailhead too close to the church")

        -- A wall splits the map: a floor tile at Manhattan 6 on the far side is
        -- unreachable, so the trailhead must stay on the spawn's side and be
        -- measured by walking distance.
        local split = {}
        for y = 1, 13 do
            if y <= 6 or y >= 8 then
                split[y] = string.rep(".", 6) .. "^" .. string.rep(".", 6)
            else
                split[y] = string.rep(".", 13)
            end
        end
        local church2 = ForestPassage.placeEntrance(split, {})
        local spawn2 = {x = 3, y = 4}
        local village2 = ForestPassage.placeVillageEntrance(split, {}, church2, spawn2)
        check(village2, "trailhead was not placed near a split map's spawn")
        check(village2.x <= 6, "trailhead crossed the wall to a disconnected tile")
        local walk2 = math.abs(village2.x - spawn2.x) + math.abs(village2.y - spawn2.y)
        check(walk2 >= 5 and walk2 <= 7, "trailhead walking distance drifted: " .. walk2)

        local crowded = {"^^^", "^E^", "^^^"}
        equal(ForestPassage.placeVillageEntrance(crowded, {}, {x = 2, y = 2}, {x = 2, y = 2}), nil,
            "crowded map must not produce an unreachable village entrance")

        local MapGenerator = require("src.utils.map_generator")
        local realMap, realEnemies = MapGenerator.generateMap("forest", 60, 60, {
            treeMinDist = 2.24, densityThreshold = 0.5, fbmOctaves = 6,
            fbmPersistence = 0.5, fbmScale = 4.0, poissonMaxAttempts = 5, poissonSeed = 1337,
        })
        local realChurch = ForestPassage.placeEntrance(realMap, realEnemies)
        local realSpawn = {x = 30, y = 30}
        while realMap[realSpawn.y]:sub(realSpawn.x, realSpawn.x) ~= "." do
            -- walk outward from the centre until an open floor tile is found
            local found = false
            for r = 1, 12 do
                for dy = -r, r do
                    for dx = -r, r do
                        local x, y = 30 + dx, 30 + dy
                        if realMap[y] and realMap[y]:sub(x, x) == "." then
                            realSpawn = {x = x, y = y}
                            found = true
                            break
                        end
                    end
                    if found then break end
                end
                if found then break end
            end
        end
        local realVillage = ForestPassage.placeVillageEntrance(realMap, realEnemies, realChurch, realSpawn)
        check(realVillage, "trailhead was not placed on a real generated forest")
        local realWalk = math.abs(realVillage.x - realSpawn.x) + math.abs(realVillage.y - realSpawn.y)
        check(realWalk >= 4 and realWalk <= 9, "generated forest trailhead is not near the spawn: " .. realWalk)
    end)

    register("village entry spawns solid peaceful villagers and leaving restores the forest", function()
        local rows = {
            ".........",
            ".........",
            "....^....",
            "....E....",
            "....,....",
            "...,V,...",
            ".........",
            ".........",
            ".........",
        }
        local game, callbacks, map, fog = makeForest(rows)
        local world, player = game.world, game.playerId
        -- A live enemy, a ground item and a boss represent the frozen forest.
        local rat = world:spawn({
            Position = {x = 5, y = 4}, Actor = {prototypeId = "rat"}, AIState = {state = "idle"},
            Buffs = {activeBuffs = {}}, Stats = {current = {hp = 12}},
        })
        local item = world:spawn({
            Position = {x = 6, y = 5}, InventoryItem = {itemId = "consumable_bandage", quantity = 1},
        })
        local boss = world:spawn({
            Position = {x = 7, y = 6}, Actor = {isBoss = true, prototypeId = "mad_blue_wolf"},
            Stats = {current = {hp = 90}},
        })
        game.bossSpawn = {entity = boss, entityId = boss}
        fog.explored[9][1] = true
        local forestMap = table.concat(map.savedMapData)

        callbacks.update(0)
        equal(game.currentMapType, "thorsby", "trailhead did not enter Thorsby")
        equal(Terrain.get(world), map.terrain, "the headless transition must activate terrain")
        equal(Terrain.get(world).mapType, "thorsby")
        check(map.isVillageMap, "village renderer was not loaded")
        equal(#world:query({"Npc"}), 10, "all villagers should be spawned")
        equal(#world:query({"Actor"}), 0, "forest actors leaked into Thorsby")
        equal(#world:query({"InventoryItem"}), 0, "forest loot leaked into Thorsby")
        for _, result in ipairs(world:query({"Npc"})) do
            check(result.components.Solid, "villager must block its tile")
            check(result.components.Renderable and result.components.Renderable.sprite, "villager sprite")
            check(not result.components.Actor, "villager must not be a hostile Actor")
        end
        local pos = world:getComponent(player, "Position")
        equal(pos.x, map.exitPos.x)
        equal(pos.y, map.exitPos.y - 1)
        local saved = assert(game.storyAreaStates.forest, "forest state was not stashed")
        equal(saved.explored[9][1], true, "forest exploration was not snapshotted")
        equal(saved.fogViewRange, 2)
        check(fog.viewRange >= map.width, "village should be fully revealed")
        check(fog:isVisible(1, 1) and fog:isVisible(map.width, map.height), "village corners hidden")
        check(map:isSolid(27, 23), "village campfire is not solid")

        -- Walk onto the exit tile to go back.
        world:setComponent(player, "Position", {x = map.exitPos.x, y = map.exitPos.y})
        callbacks.update(0)
        equal(game.currentMapType, "forest", "village exit did not restore the forest")
        equal(Terrain.get(world), map.terrain)
        equal(Terrain.get(world).mapType, "forest")
        equal(game.storyAreaStates.forest, nil, "the non-story return has thawed the forest")
        check(not map.isVillageMap, "village renderer leaked back into the forest")
        equal(#world:query({"Npc"}), 0, "villagers leaked into the forest")
        equal(#world:query({"Actor"}), 2, "forest actors were not restored")
        equal(#world:query({"InventoryItem"}), 1, "forest ground items were not restored")
        equal(table.concat(map.savedMapData), forestMap, "forest map changed on the round trip")
        check(game.bossSpawn.entity and world:getComponent(game.bossSpawn.entity, "Actor"),
            "boss reference was not restored")
        check(world:getComponent(game.bossSpawn.entityId, "Stats").current.hp == 90,
            "boss state changed")
        local back = world:getComponent(player, "Position")
        equal(back.x, saved.entryPos.x)
        equal(back.y, saved.entryPos.y)
        equal(math.abs(back.x - game.villageEntrancePos.x)
            + math.abs(back.y - game.villageEntrancePos.y), 1,
            "player should return beside the trailhead")
        check(not map:isSolid(back.x, back.y), "return tile is solid")
        equal(fog.viewRange, 2, "forest fog view range was not restored")
        equal(fog.explored[9][1], true, "forest explored memory was lost")
        check(rat and item and boss, "fixture entities were dropped")
        callbacks.update(0)
        equal(game.currentMapType, "forest", "return must not immediately re-enter Thorsby")
    end)

    register("story-mode Thorsby round trip stashes the forest in storyAreaStates", function()
        local rows = {
            ".........",
            ".........",
            "....^....",
            "....E....",
            "....,....",
            "...,V,...",
            ".........",
            ".........",
            ".........",
        }
        local game, callbacks, map, fog = makeForest(rows, true)
        local world, player = game.world, game.playerId
        local rat = world:spawn({
            Position = {x = 5, y = 4}, Actor = {prototypeId = "rat"},
            Stats = {current = {hp = 12}},
        })
        local item = world:spawn({
            Position = {x = 6, y = 5}, InventoryItem = {itemId = "consumable_bandage", quantity = 1},
        })
        local boss = world:spawn({
            Position = {x = 7, y = 6}, Actor = {isBoss = true, prototypeId = "mad_blue_wolf"},
            Stats = {current = {hp = 90}},
        })
        game.bossSpawn = {entity = boss, entityId = boss}
        fog.explored[9][1] = true
        local forestMap = table.concat(map.savedMapData)

        callbacks.update(0)
        equal(game.currentMapType, "thorsby", "story forest trailhead did not enter Thorsby")
        equal(Terrain.get(world).mapType, "thorsby")
        check(game.storyAreaStates.forest, "forest was not stashed in storyAreaStates")
        check(game.storyAreaStates.forest.entities and #game.storyAreaStates.forest.entities >= 3,
            "story forest entities were not snapshotted")
        equal(#world:query({"Actor"}), 0, "story forest actors leaked into Thorsby")
        equal(#world:query({"Npc"}), 10, "story-mode villagers were not spawned")

        -- Story map travel is disabled inside Thorsby, but closing a journal
        -- refresh must not try to rebuild a story area from the village map.
        game:refreshStoryScene(true)
        equal(game.currentMapType, "thorsby", "story scene refresh changed the map type")

        world:setComponent(player, "Position", {x = map.exitPos.x, y = map.exitPos.y})
        callbacks.update(0)
        equal(game.currentMapType, "forest", "story-mode village exit did not restore the forest")
        equal(Terrain.get(world).mapType, "forest")
        equal(#world:query({"Npc"}), 0, "story-mode villagers leaked into the forest")
        equal(#world:query({"Actor"}), 2, "story forest actors were not restored")
        equal(#world:query({"InventoryItem"}), 1, "story forest ground items were not restored")
        equal(table.concat(map.savedMapData), forestMap, "story forest map changed on the round trip")
        check(game.bossSpawn.entity and world:getComponent(game.bossSpawn.entity, "Actor"),
            "story boss reference was not restored")
        equal(fog.viewRange, 2, "story forest fog view range was not restored")
        equal(fog.explored[9][1], true, "story forest explored memory was lost")
        check(rat and item, "fixture entities were dropped")
        callbacks.update(0)
        equal(game.currentMapType, "forest", "story return must not immediately re-enter Thorsby")
    end)

    register("blocked Thorsby return tile leaves the forest intact until the trailhead is re-entered", function()
        local game, callbacks, map = makeForest({"^^^^^", "^EV.^", "^^^^^"})
        local world = game.world
        local blocker = world:spawn({Position = {x = 4, y = 2}, Solid = {}})
        local nextId = world.nextEntityId
        callbacks.update(0)
        equal(game.currentMapType, "forest")
        equal(game.storyAreaStates.forest, nil)
        equal(Terrain.get(world), map.terrain)
        equal(world.nextEntityId, nextId)
        check(world:getComponent(blocker, "Solid"), "blocked entry must not despawn the forest")

        world:despawn(blocker)
        callbacks.update(0)
        equal(game.currentMapType, "forest", "standing on the blocked trailhead must not retry")
        world:setComponent(game.playerId, "Position", {x = 4, y = 2})
        callbacks.update(0)
        world:setComponent(game.playerId, "Position", {x = 3, y = 2})
        callbacks.update(0)
        equal(game.currentMapType, "thorsby")
        equal(game.storyAreaStates.forest.entryPos.x, 4)
        equal(game.storyAreaStates.forest.entryPos.y, 2)
    end)
end
