local OakHollow = require("src.core.content").get().areas.oak_hollow
local Prologue = require("src.story.prologue")
local StoryAreas = require("src.core.story_areas")
local Layout = require("src.ui.story_layout")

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

local function choose(story, id)
    for index, option in ipairs(story.panel.choices) do
        if option.id == id then return story:choose(index) end
    end
    error("missing choice " .. tostring(id) .. " in " .. tostring(story.panel.context), 2)
end

local function startCampStory()
    local story = Prologue.create()
    choose(story, "continue")
    choose(story, "sword")
    choose(story, "confirm_survivor")
    choose(story, "camp_leave")
    return story
end

local function tileKey(x, y) return y * 1000 + x end

local function sceneBlocked(scene, x, y)
    if StoryAreas.mapIsSolid("oak_hollow", scene.mapData, x, y) then return true end
    for _, object in ipairs(scene.objects or {}) do
        if object.solid and object.x == x and object.y == y then return true end
    end
    return false
end

local function reachable(scene)
    local start = scene.spawn
    local seen, queue = {[tileKey(start.x, start.y)] = true}, {start}
    local head = 1
    while head <= #queue do
        local position = queue[head]
        head = head + 1
        for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local x, y = position.x + delta[1], position.y + delta[2]
            local row = scene.mapData[y]
            local key = tileKey(x, y)
            if row and x >= 1 and x <= #row and not sceneBlocked(scene, x, y) and not seen[key] then
                seen[key] = true
                queue[#queue + 1] = {x = x, y = y}
            end
        end
    end
    return seen
end

local function readPngSize(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local header = file:read(24)
    file:close()
    if not header or #header < 24 or header:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil end
    local function be32(offset)
        local a, b, c, d = header:byte(offset, offset + 3)
        return ((a * 256 + b) * 256 + c) * 256 + d
    end
    return be32(17), be32(21)
end

local function withGuaranteedHits(callback)
    local original = math.random
    math.random = function(lower, upper)
        if lower ~= nil then return lower end
        return 0
    end
    local ok, result = pcall(callback)
    math.random = original
    if not ok then error(result, 2) end
    return result
end

local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    local envLove = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function() end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
    env.love = envLove
    local baseRequire = require
    env.require = function(name)
        if name == "src.systems.map_renderer" or name == "src.systems.render" then
            local module = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
            module.init = nil
            return module
        end
        return baseRequire(name)
    end
    local game = assert(loadfile("src/main.lua", "t", env))()
    game.smokeMode = true
    assert(game:initializeFreshRun())
    game.storyIntro.phase = "ready"
    game.storyIntro.elapsed = game.storyIntro.duration
    return game, env
end

local function travel(game, area, cost, from)
    game.story.pendingTravelArea = area
    game.story.pendingTravelCostMinutes = cost
    game.story.pendingTravelFrom = from
    return game:arriveStoryArea(area)
end

local function freeNeighbor(game, targetX, targetY)
    local renderer = game:getSystem("MapRenderer")
    local playerId = game:getPlayerId()
    for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {-1, 1}, {1, -1}, {-1, -1}}) do
        local x, y = targetX + delta[1], targetY + delta[2]
        if not renderer:isSolid(x, y)
            and not require("src.core.occupancy").tileHasBlocker(game.world, playerId, x, y) then
            return {x = x, y = y}
        end
    end
    return nil
end

return function(register)
    register("oak hollow is a connected stone dungeon with clues, corpses, traps, and twelve souls", function()
        assertFalse(OakHollow.objective:find("石门", 1, true)
            or OakHollow.objective:find("暗门", 1, true),
            "the initial objective does not spoil the hidden door")
        local scene = OakHollow.buildScene()
        assertEqual(#scene.mapData, 24, "oak hollow map height")
        local openCells = 0
        for y, row in ipairs(scene.mapData) do
            assertEqual(#row, 40, "oak hollow row " .. y .. " width")
            assertFalse(row:find("[^.#]"), "oak hollow only uses open floor and fixed walls")
            openCells = openCells + select(2, row:gsub("%.", ""))
        end
        assertEqual(openCells, 358, "only the five rooms and six passages are walkable")
        for _, rect in ipairs({
            {4, 15, 12, 21}, {4, 5, 11, 10}, {16, 8, 23, 14},
            {27, 16, 36, 21}, {29, 4, 37, 10},
            {7, 10, 8, 15}, {11, 8, 16, 9}, {12, 17, 28, 18},
            {19, 14, 20, 17}, {23, 9, 29, 10}, {33, 10, 34, 16},
        }) do
            for y = rect[2], rect[4] do
                for x = rect[1], rect[3] do
                    assertEqual(scene.mapData[y]:sub(x, x), ".", "room or passage cell must be open")
                end
            end
        end
        assertTrue(scene.spawn and not sceneBlocked(scene, scene.spawn.x, scene.spawn.y),
            "entry spawn must be inside the walkable cave")

        local expected = {
            hatchet = {art = "oak_hatchet", label = "伐木斧"},
            bundle = {art = "oak_bundle", label = "木柴捆"},
            oak_body_1 = {art = "oak_body", label = "村民尸体"},
            oak_body_2 = {art = "oak_body", label = "村民尸体"},
            oak_body_3 = {art = "oak_body", label = "村民尸体"},
            oak_hidden_door = {art = "oak_door", label = "石门"},
        }
        local clueObjects, occupied = {}, {[tileKey(scene.spawn.x, scene.spawn.y)] = "spawn"}
        local letters = 0
        for _, object in ipairs(scene.objects or {}) do
            assertTrue(expected[object.id] ~= nil, "unexpected oak hollow object " .. tostring(object.id))
            local spec = expected[object.id]
            assertEqual(object.art, spec.art, object.id .. " art")
            assertEqual(object.label, spec.label, object.id .. " label")
            assertTrue(object.interactive == true, object.id .. " must be interactive")
            assertTrue(object.x >= 1 and object.x <= 40 and object.y >= 1 and object.y <= 24,
                object.id .. " must be in bounds")
            if object.id == "oak_hidden_door" then
                assertTrue(object.hidden, "the sealed door stays hidden until searched")
                assertEqual(scene.mapData[object.y]:sub(object.x, object.x), "#",
                    "the sealed door is an overlay on a blocking wall")
            else
                assertFalse(sceneBlocked(scene, object.x, object.y), object.id .. " must sit on open map")
            end
            assertFalse(occupied[tileKey(object.x, object.y)] ~= nil,
                object.id .. " must not overlap spawn or another object")
            occupied[tileKey(object.x, object.y)] = object.id
            clueObjects[object.id] = object
            if object.id:match("^oak_body_") then
                assertTrue(object.loot.gear ~= nil, "each body has one equipment item")
                assertTrue(object.loot.level == 1 or object.loot.level == 2, "gear level is 1 or 2")
                assertTrue(object.loot.gold >= 0 and object.loot.gold <= 20,
                    "body gold is between 0 and 20 G")
                local definition = require("src.data.definitions.item").builtin[object.loot.gear]
                assertEqual(definition.level, object.loot.level, "gear belongs to the rolled tier")
                if object.loot.letter then letters = letters + 1 end
            end
        end
        assertTrue(clueObjects.hatchet and clueObjects.bundle, "both clues must exist")
        assertTrue(clueObjects.oak_body_1 and clueObjects.oak_body_2 and clueObjects.oak_body_3,
            "all three villagers must be represented")
        assertEqual(letters, 1, "exactly one body owns the quest letter")

        local reach = reachable(scene)
        for id, object in pairs(clueObjects) do
            local adjacent = false
            for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {-1, 1}, {1, -1}, {-1, -1}}) do
                local x, y = object.x + delta[1], object.y + delta[2]
                if reach[tileKey(x, y)] then adjacent = true; break end
            end
            assertTrue(adjacent, "no reachable interaction tile beside " .. id)
        end

        assertEqual(#(scene.traps or {}), 4, "the dungeon has several concealed floor traps")
        for _, trap in ipairs(scene.traps) do
            assertFalse(sceneBlocked(scene, trap.x, trap.y), "trap must sit on floor")
            local key = tileKey(trap.x, trap.y)
            assertFalse(occupied[key] ~= nil, "trap must not overlap another prop or actor")
            occupied[key] = "trap"
        end
        assertEqual(#(scene.enemies or {}), 12, "the dungeon has twelve souls")
        for index, enemy in ipairs(scene.enemies) do
            assertEqual(enemy.type, "soul", "oak hollow enemy " .. index)
            assertTrue(enemy.x >= 1 and enemy.x <= 40 and enemy.y >= 1 and enemy.y <= 24,
                "soul spawn must be in bounds")
            assertFalse(sceneBlocked(scene, enemy.x, enemy.y), "soul spawn must be on walkable floor")
            local key = tileKey(enemy.x, enemy.y)
            assertFalse(occupied[key] ~= nil, "soul spawn must not overlap another prop or actor")
            assertTrue(reach[key], "soul spawn must be reachable from the entrance")
            occupied[key] = "soul"
        end
    end)

    register("oak hollow map travel costs time both ways and clue notes preserve ambiguity", function()
        local story = startCampStory()
        story:openMap()
        local locations = {}
        for index, option in ipairs(story.panel.choices) do locations[option.id] = {index = index, option = option} end
        local route = assert(locations.oak_hollow, "oak hollow should be revealed in the village camp phase")
        assertEqual(route.option.travelCostMinutes, 120, "oak hollow should use a two-cell route")
        assertTrue(route.option.detail:find("巨橡树洞方向", 1, true))
        assertTrue(route.option.detail:find("2小时", 1, true))
        assertTrue(locations.bandit_camp ~= nil, "revealing the dungeon must keep the camp route available")

        choose(story, "oak_hollow")
        assertEqual(story.panel.context, "travel_confirm")
        assertTrue(story.panel.text:find("橡木洞地宫", 1, true))
        local command = choose(story, "travel_confirm")
        assertEqual(command.type, "travel")
        assertEqual(command.area, "oak_hollow")
        assertEqual(story.area, "village", "travel confirmation only begins a transition")
        assertEqual(story.timeMinutes, 0, "confirmation itself is free")
        assertTrue(story:arrive("oak_hollow"))
        assertEqual(story.area, "oak_hollow")
        assertEqual(story.timeMinutes, 120)

        for _, clue in ipairs({
            {
                id = "hatchet", context = "oak_hatchet", title = "伐木斧",
                text = "斧刃上还粘着湿木屑。斧柄缠了两圈红麻绳，断头处露出一截白线。",
                journal = "橡木洞口见到的伐木斧，柄上缠着红麻绳。",
            },
            {
                id = "bundle", context = "oak_bundle", title = "木柴捆",
                text = "木柴码得整整齐齐，捆柴的红麻绳里绞着白线。绳结只打了一半。",
                journal = "橡木洞深处的木柴用红麻绳捆着，结只打了一半。",
            },
        }) do
            story:interact(clue.id)
            assertEqual(story.panel.kind, "inspect")
            assertEqual(story.panel.context, clue.context)
            assertEqual(story.panel.title, clue.title)
            assertEqual(story.panel.text, clue.text, clue.id .. " inspect text")
            choose(story, "close")
            story:interact(clue.id)
            choose(story, "close")
            local journalId = clue.id == "hatchet" and "oak-hatchet" or "oak-bundle"
            local journalText
            for _, entry in ipairs(story.journalEntries) do
                if entry.id == journalId then journalText = entry.text; break end
            end
            assertEqual(journalText, clue.journal, clue.id .. " journal text")
        end
        assertEqual(#story.journalEntries, 3, "each clue is journaled once alongside the invitation")
        story:openJournal()
        assertTrue(story.panel.text:find("伐木斧", 1, true))
        assertTrue(story.panel.text:find("木柴", 1, true))
        choose(story, "close")
        assertTrue(story:summary().objective:find("搜查村民遗物", 1, true))

        story:openMap()
        choose(story, "village")
        assertEqual(choose(story, "travel_confirm").area, "village")
        assertTrue(story:arrive("village"))
        assertEqual(story.timeMinutes, 240, "return travel has the same time cost")
        story:openMap()
        local returnOptions = {}
        for _, option in ipairs(story.panel.choices) do returnOptions[option.id] = option end
        assertTrue(returnOptions.oak_hollow and returnOptions.bandit_camp,
            "returning to the village keeps the dungeon and bandit camp known")
    end)

    register("six-destination atlas and map controls remain within bounds and do not overlap", function()
        local ids = {"village", "bandit_camp", "oak_hollow", "convoy", "forest", "church"}
        local choices = {}
        for _, id in ipairs(ids) do choices[#choices + 1] = {id = id, destination = id} end
        local game = {story = {panel = {kind = "map", choices = choices}}}
        local controls = Layout.controls(game)
        local controlRects = {}
        for index = 1, #ids do
            local rect = assert(controls[index], "missing map choice " .. index)
            assertTrue(rect.x >= 0 and rect.x + rect.w <= 2560, "map choice leaves the 2560px canvas")
            assertTrue(rect.y >= 0 and rect.y + rect.h <= 1440, "map choice leaves the 1440px canvas")
            controlRects[#controlRects + 1] = {name = "choice " .. index, rect = rect}
            local x, y = Layout.target(game, "choice", index)
            local kind, hitIndex = Layout.hitTest(game, x, y)
            assertEqual(kind, "choice")
            assertEqual(hitIndex, index)
        end
        local back = assert(controls.back, "map back control missing")
        controlRects[#controlRects + 1] = {name = "back", rect = back}
        for i = 1, #controlRects do
            for j = i + 1, #controlRects do
                local a, b = controlRects[i].rect, controlRects[j].rect
                local overlap = a.x < b.x + b.w and b.x < a.x + a.w
                    and a.y < b.y + b.h and b.y < a.y + a.h
                assertFalse(overlap, controlRects[i].name .. " overlaps " .. controlRects[j].name)
            end
        end

        local nodeRects = {}
        for _, id in ipairs(ids) do
            local rect = assert(Layout.nodes[id], "missing atlas node " .. id)
            assertTrue(rect.x >= 0 and rect.x + rect.w <= 2560, id .. " node leaves atlas canvas")
            assertTrue(rect.y >= 0 and rect.y + rect.h <= 1440, id .. " node leaves atlas canvas")
            nodeRects[#nodeRects + 1] = {name = id, rect = rect}
        end
        for i = 1, #nodeRects do
            for j = i + 1, #nodeRects do
                local a, b = nodeRects[i].rect, nodeRects[j].rect
                local overlap = a.x < b.x + b.w and b.x < a.x + a.w
                    and a.y < b.y + b.h and b.y < a.y + a.h
                assertFalse(overlap, nodeRects[i].name .. " node overlaps " .. nodeRects[j].name)
            end
        end
    end)

    register("oak hollow runtime supports fogged interaction, combat, and persistent revisits", function()
        local game = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        assertTrue(travel(game, "oak_hollow", 120, "village"))
        assertEqual(game.currentMapType, "oak_hollow")
        assertEqual(game:getSystem("MapRenderer").width, 40)
        assertEqual(game:getSystem("MapRenderer").height, 24)
        assertTrue(game.storyAreaStates.oak_hollow ~= nil)

        local scene, renderer, world = game.storyScene, game:getSystem("MapRenderer"), game.world
        local playerId = game:getPlayerId()
        local playerPosition = world:getComponent(playerId, "Position")
        assertFalse(renderer:isSolid(playerPosition.x, playerPosition.y), "arrival must be passable")
        local wallX, wallY
        for y, row in ipairs(scene.mapData) do
            local x = row:find("#", 1, true)
            if x then wallX, wallY = x, y; break end
        end
        assertTrue(wallX ~= nil and renderer:isSolid(wallX, wallY), "fixed # walls must block movement")

        local fog = game:getSystem("FogOfWar")
        for _, clueId in ipairs({"hatchet", "bundle"}) do
            local object
            for _, candidate in ipairs(scene.objects) do
                if candidate.id == clueId then object = candidate; break end
            end
            local adjacent = freeNeighbor(game, object.x, object.y)
            assertTrue(adjacent ~= nil, "each clue must have an unblocked interaction tile")
            world:setComponent(playerId, "Position", adjacent)
            fog:update(world, 0)
            assertTrue(fog:isVisible(object.x, object.y), clueId .. " should be visible from adjacent tile")
            assertTrue(game:interactStoryObject(clueId), clueId .. " should open its inspect panel")
            assertEqual(game.story.panel.context, "oak_" .. (clueId == "hatchet" and "hatchet" or "bundle"))
            assertTrue(game:chooseStory(1))
        end

        local souls = {}
        for _, result in ipairs(world:query({"Actor", "Position", "Stats", "Ability"})) do
            local actor = world:getComponent(result.id, "Actor")
            if actor and actor.prototypeId == "soul" then souls[#souls + 1] = result.id end
        end
        assertEqual(#souls, 12, "the floor should instantiate all twelve souls")
        table.sort(souls)
        for index, entityId in ipairs(souls) do
            local actor = world:getComponent(entityId, "Actor")
            assertEqual(actor.soulVariant, (index - 1) % 3 + 1, "soul portrait variants should cycle")
        end

        local soulId = souls[1]
        local soulPosition = world:getComponent(soulId, "Position")
        local soulStats = world:getComponent(soulId, "Stats")
        local beforeHp = soulStats.current.hp
        local target = freeNeighbor(game, soulPosition.x, soulPosition.y)
        assertTrue(target ~= nil, "a soul must have a valid adjacent combat tile")
        world:setComponent(playerId, "Position", target)
        fog:update(world, 0)
        local playerHpBefore = world:getComponent(playerId, "Stats").current.hp
        local used, reason = withGuaranteedHits(function()
            return game.ruleEngine:tryUseAbility(soulId, "punch", target.x, target.y)
        end)
        assertTrue(used, "soul melee combat should work: " .. tostring(reason))
        local playerHpAfter = world:getComponent(playerId, "Stats").current.hp
        assertTrue(playerHpAfter < playerHpBefore,
            string.format("the soul should damage the adjacent player (%s -> %s at %s,%s)",
                tostring(playerHpBefore), tostring(playerHpAfter), tostring(target.x), tostring(target.y)))
        local soulHpAfterCombat = world:getComponent(soulId, "Stats").current.hp
        assertTrue(soulHpAfterCombat <= beforeHp, "combat must preserve the soul's combat state")
        local soulActor = world:getComponent(soulId, "Actor")
        local soulVariant = soulActor.soulVariant

        assertTrue(travel(game, "village", 120, "oak_hollow"))
        assertEqual(game.story.timeMinutes, 240)
        assertTrue(travel(game, "oak_hollow", 120, "village"))
        local restoredId
        for _, result in ipairs(world:query({"Actor", "Position", "Stats"})) do
            local actor = world:getComponent(result.id, "Actor")
            local position = world:getComponent(result.id, "Position")
            if actor and actor.prototypeId == "soul" and actor.soulVariant == soulVariant
                and position.x == soulPosition.x and position.y == soulPosition.y then
                restoredId = result.id
                break
            end
        end
        assertTrue(restoredId ~= nil, "returning should restore the surviving soul in place")
        assertEqual(world:getComponent(restoredId, "Stats").current.hp, soulHpAfterCombat,
            "combat damage should persist across the return trip")
        assertEqual(world:getComponent(playerId, "Stats").current.hp, playerHpAfter,
            "player combat damage should persist across the return trip")
        local explored = game.storyAreaStates.oak_hollow.explored
        assertTrue(explored and explored[scene.spawn.y][scene.spawn.x],
            "the dungeon must retain explored fog")
    end)

    for _, mode in ipairs({"aim", "auto"}) do
        for _, control in ipairs({"keyboard", "mouse"}) do
            register("search ignores " .. control .. " during " .. mode, function()
                local game, env = makeGame()
                assertTrue(game:startStorySurvivor("sword"))
                game.story.phase, game.story.panel = "camp", nil
                local input, turn = game.inputSystem, game.turnSystem
                local world, player = game.world, game:getPlayerId()
                local pos = world:getComponent(player, "Position")
                local x, y = pos.x, pos.y
                local trap = world:spawn({
                    Position = {x = x, y = y + 1},
                    Trap = {hidden = true, detected = false, damage = 12},
                })
                if mode == "aim" then
                    env.love.keypressed("1")
                    assertTrue(input:isInAimMode())
                else
                    input:startAutoMove({{x=x, y=y}, {x=x+1, y=y}, {x=x+2, y=y}}, player)
                    assertTrue(turn:endEnemyTurn())
                    assertTrue(input.autoMoveActive and input._pendingAutoMove)
                end
                game:getSystem("FogOfWar"):update(world, 0)
                assertTrue(turn:isInputAllowed())
                local before, ability = turn.turnCount, input.pendingAbilityId
                if control == "keyboard" then
                    env.love.keypressed("r")
                else
                    local sx, sy = assert(Layout.target(game, "search"))
                    env.love.mousepressed(sx, sy, 1)
                end
                assertTrue(turn:isInputAllowed())
                assertEqual(turn.turnCount, before)
                assertFalse(world:getComponent(trap, "Trap").detected)
                if mode == "aim" then
                    assertTrue(input:isInAimMode())
                    assertEqual(input.pendingAbilityId, ability)
                else
                    assertTrue(input.autoMoveActive and input._pendingAutoMove)
                    game:getSystem("TweenSystem"):update(world, 0.25)
                    input:update(world, 0.01)
                    assertEqual(world:getComponent(player, "Position").x, x + 2)
                end
            end)
        end
    end

    register("oak search uses keyboard and mouse, spends one turn, and leaves the stone door sealed", function()
        local game, env = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        assertTrue(travel(game, "oak_hollow", 120, "village"))

        local world, playerId = game.world, game:getPlayerId()
        local firstTrap, trapPos
        for _, result in ipairs(world:query({"Position", "Trap"})) do
            local position = world:getComponent(result.id, "Position")
            if position.x == 11 and position.y == 19 then firstTrap, trapPos = result, position; break end
        end
        assertTrue(firstTrap ~= nil, "entry-side spike trap should exist")
        world:setComponent(playerId, "Position", {x = trapPos.x - 1, y = trapPos.y})
        game:getSystem("FogOfWar"):update(world, 0)
        assertFalse(world:getComponent(firstTrap.id, "Trap").detected, "traps begin concealed")
        local beforeTurns = game.turnSystem.turnCount
        env.love.keypressed("r")
        assertTrue(world:getComponent(firstTrap.id, "Trap").detected,
            "R should reveal a nearby concealed trap")
        assertEqual(game.turnSystem.currentPhase, "enemy", "search follows the ordinary player-turn path")
        assertEqual(game.turnSystem.turnCount, beforeTurns, "the turn counter advances after enemy processing")
        assertTrue(game.turnSystem:endEnemyTurn())
        assertEqual(game.turnSystem.turnCount, beforeTurns + 1, "search advances exactly one turn")
        local hpBeforeTrap = world:getComponent(playerId, "Stats").current.hp
        assertTrue(game.inputSystem:handleMove({dx = 1, dy = 0}), "stepping on the trap should use movement")
        assertTrue(world:getComponent(playerId, "Stats").current.hp < hpBeforeTrap,
            "an undisarmed discovered spike trap still damages the player")
        assertTrue(game.turnSystem:endEnemyTurn(), "could not finish trap-trigger turn")

        local door
        for _, object in ipairs(game.storyScene.objects) do
            if object.id == "oak_hidden_door" then door = object; break end
        end
        assertTrue(door and door.hidden, "searching elsewhere does not reveal a distant door")
        world:setComponent(playerId, "Position", {x = 33, y = 8})
        game:getSystem("FogOfWar"):update(world, 0)
        local searchX, searchY = assert(Layout.target(game, "search"))
        assertEqual(select(1, Layout.hitTest(game, searchX, searchY)), "search",
            "the visible mouse control resolves to the search action")
        env.love.mousepressed(searchX, searchY, 1)
        assertFalse(door.hidden, "clicking R 探查 reveals the nearby hidden stone door")
        assertTrue(door.discovered, "door discovery is recorded on the scene object")
        assertEqual(game.turnSystem.currentPhase, "enemy", "mouse search also consumes a normal turn")
        assertTrue(game.turnSystem:endEnemyTurn())

        world:setComponent(playerId, "Position", {x = 33, y = 4})
        game:getSystem("FogOfWar"):update(world, 0)
        assertTrue(game:interactStoryObject("oak_hidden_door"), "the revealed door can be inspected")
        assertEqual(game.story.panel.context, "oak_sealed_door")
        assertEqual(#game.story.panel.choices, 1, "the sealed door offers no open action")
        assertEqual(game.story.panel.choices[1].id, "close")
        assertTrue(game:getSystem("MapRenderer"):isSolid(33, 3), "the door remains an impassable wall")
    end)

    register("oak body loot is transactional and remains claimed across area re-entry", function()
        local game = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        assertTrue(travel(game, "oak_hollow", 120, "village"))

        local body
        for _, object in ipairs(game.storyScene.objects) do
            if object.id:match("^oak_body_") and object.loot.letter then body = object; break end
        end
        assertTrue(body and body.loot.letter, "one corpse has the task letter")
        local playerId, world = game:getPlayerId(), game.world
        local lootCues = 0
        game.playStoryCue = function(_, id)
            if id == "loot" then lootCues = lootCues + 1 end
            return true
        end
        local adjacent = assert(freeNeighbor(game, body.x, body.y), "letter corpse needs an adjacent tile")
        world:setComponent(playerId, "Position", adjacent)
        game:getSystem("FogOfWar"):update(world, 0)

        local inventory = {
            gridCols = 1, gridRows = 1,
            slots = {[1] = {[1] = 1}},
            items = {[1] = {itemId = "weapon_greatsword", row = 1, col = 1}},
            nextKey = 2, _starterLoadoutInitialized = true,
        }
        world:setComponent(playerId, "Inventory", inventory)
        local goldBefore = game.story.gold
        assertTrue(game:interactStoryObject(body.id))
        assertTrue(game:chooseStory(1), "full-pack search result should return through the story command")
        assertFalse(body.lootClaimed, "a failed all-or-nothing pickup leaves the corpse untouched")
        assertEqual(game.story.gold, goldBefore, "failed item placement does not award gold")
        local failedItems = world:getComponent(playerId, "Inventory").items
        local failedCount, failedLetter = 0, false
        for _, item in pairs(failedItems) do
            failedCount = failedCount + 1
            if item.itemId == "quest_solby_letter" then failedLetter = true end
        end
        assertEqual(failedCount, 1, "a failed two-item pickup rolls back its staged equipment")
        assertFalse(failedLetter, "a failed pickup does not leave the quest letter behind")
        assertEqual(lootCues, 0, "a failed pickup has no loot cue")
        assertTrue(game.story.panel.text:find("还留着", 1, true), "the failure explains that loot remains")
        assertTrue(game:chooseStory(1))

        world:setComponent(playerId, "Inventory", {
            gridCols = 10, gridRows = 8, slots = {}, items = {}, nextKey = 1,
            _starterLoadoutInitialized = true,
        })
        assertTrue(game:interactStoryObject(body.id))
        assertTrue(game:chooseStory(1))
        assertTrue(body.lootClaimed, "successful search commits the corpse state")
        assertEqual(game.story.gold, goldBefore + body.loot.gold, "gold is awarded exactly once")
        assertEqual(lootCues, 1, "successful loot keeps its audio cue")
        local function itemCount()
            local current = world:getComponent(playerId, "Inventory")
            local count, letter = 0, false
            for _, item in pairs(current.items) do
                count = count + 1
                if item.itemId == "quest_solby_letter" then letter = true end
            end
            return count, letter
        end
        local countBefore, hasLetter = itemCount()
        assertEqual(countBefore, 2, "the body yields one piece of gear and the letter")
        assertTrue(hasLetter, "the quest letter is an actual inventory item")
        assertTrue(game:chooseStory(1))

        assertTrue(travel(game, "village", 120, "oak_hollow"))
        assertTrue(travel(game, "oak_hollow", 120, "village"))
        local restoredBody
        for _, object in ipairs(game.storyScene.objects) do
            if object.id == body.id then restoredBody = object; break end
        end
        assertTrue(restoredBody and restoredBody.lootClaimed, "claimed corpse state survives re-entry")
        local nearAgain = assert(freeNeighbor(game, restoredBody.x, restoredBody.y))
        world:setComponent(playerId, "Position", nearAgain)
        game:getSystem("FogOfWar"):update(world, 0)
        assertTrue(game:interactStoryObject(restoredBody.id))
        assertTrue(game:chooseStory(1))
        assertEqual(game.story.gold, goldBefore + body.loot.gold, "returning cannot duplicate corpse gold")
        assertEqual(lootCues, 1, "reopening a claimed corpse does not replay loot")
        local countAfter, letterAfter = itemCount()
        assertEqual(countAfter, countBefore, "returning cannot duplicate corpse equipment")
        assertTrue(letterAfter, "the claimed quest item remains in the inventory")
    end)

    register("oak hollow artwork uses authored plate and inspect assets", function()
        local assets = {
            {name = "oak_ground", width = 640, height = 384},
            {name = "oak_hatchet", width = 32, height = 24},
            {name = "oak_bundle", width = 32, height = 23},
            {name = "map_oak_hollow", width = 80, height = 64},
            {name = "oak_door", width = 32, height = 32},
            {name = "oak_body", width = 32, height = 24},
            {name = "oak_trap", width = 16, height = 16},
            {name = "oak_letter", width = 16, height = 16},
            {name = "oak_search", width = 16, height = 16},
        }
        for _, asset in ipairs(assets) do
            local width, height = readPngSize("src/assets/story/" .. asset.name .. ".png")
            assertEqual(width, asset.width, asset.name .. " width")
            assertEqual(height, asset.height, asset.name .. " height")
        end
    end)
end
