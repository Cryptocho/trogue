local OakHollow = require("src.core.content").get().areas.oak_hollow
local Prologue = require("src.story.prologue")
local StoryAreas = require("src.core.story_areas")
local Layout = require("src.ui.story_layout")
local HudLayout = require("src.ui.layout_2k")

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

local function storyObject(game, id)
    for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if object.id == id then return object end
    end
    return nil
end

local function castSearch(game)
    local playerId = game:getPlayerId()
    local position = game.world:getComponent(playerId, "Position")
    return game.ruleEngine:tryUseAbility(playerId, "search", position.x, position.y)
end

local function useInventoryItem(game, itemId)
    local playerId = game:getPlayerId()
    local inventory = game.world:getComponent(playerId, "Inventory")
    local key, item
    for candidateKey, candidate in pairs(inventory.items or {}) do
        if candidate.itemId == itemId then
            key, item = candidateKey, candidate
            break
        end
    end
    assertTrue(key ~= nil, itemId .. " must be in the bag before use")
    local view = require("src.systems.inventory_ui")
    local saved = {
        cursorKind = view.cursorKind, cursorRow = view.cursorRow,
        cursorCol = view.cursorCol, heldItemKey = view.heldItemKey,
    }
    view.cursorKind = "bag_cell"
    view.cursorRow, view.cursorCol = item.row, item.col
    view.heldItemKey = nil
    view:_useOrEquip(game.world)
    view.cursorKind, view.cursorRow = saved.cursorKind, saved.cursorRow
    view.cursorCol, view.heldItemKey = saved.cursorCol, saved.heldItemKey
    return key
end

return function(register)
    register("oak hollow is a connected stone dungeon with clues, corpses, traps, twelve souls, and a sealed boss arena", function()
        assertFalse(OakHollow.objective:find("石门", 1, true)
            or OakHollow.objective:find("暗门", 1, true),
            "the initial objective does not spoil the hidden door")
        local scene = OakHollow.buildScene()
        assertEqual(#scene.mapData, 35, "oak hollow map height")
        local openCells = 0
        for y, row in ipairs(scene.mapData) do
            assertEqual(#row, 40, "oak hollow row " .. y .. " width")
            assertFalse(row:find("[^.#]"), "oak hollow only uses open floor and fixed walls")
            openCells = openCells + select(2, row:gsub("%.", ""))
        end
        assertEqual(openCells, 425,
            "the five chambers, passages, arena, and sealed corridor add up to 425 walkable cells")
        for _, rect in ipairs({
            {4, 26, 12, 32}, {4, 16, 11, 21}, {16, 19, 23, 25},
            {27, 27, 36, 32}, {29, 15, 37, 21}, {29, 3, 37, 9},
            {7, 21, 8, 26}, {11, 19, 16, 20}, {12, 28, 28, 29},
            {19, 25, 20, 28}, {23, 20, 29, 21}, {33, 21, 34, 27},
            {33, 10, 33, 13},
        }) do
            for y = rect[2], rect[4] do
                for x = rect[1], rect[3] do
                    assertEqual(scene.mapData[y]:sub(x, x), ".", "room or passage cell must be open")
                end
            end
        end
        assertTrue(scene.spawn and not sceneBlocked(scene, scene.spawn.x, scene.spawn.y),
            "entry spawn must be inside the walkable cave")
        assertEqual(scene.spawn.x, 8, "entry spawn column")
        assertEqual(scene.spawn.y, 28, "entry spawn row")

        local expected = {
            oak_entrance = {art = "oak_entrance", label = "树洞入口"},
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
            assertTrue(object.x >= 1 and object.x <= 40 and object.y >= 1 and object.y <= 35,
                object.id .. " must be in bounds")
            if object.id == "oak_hidden_door" then
                assertTrue(object.hidden, "the sealed door stays hidden until searched")
                assertFalse(object.opened, "the sealed door starts closed")
                assertEqual(object.hits, 0, "the sealed door starts undamaged")
                assertEqual(object.hitsRequired, 15, "the sealed door takes fifteen attacks")
                assertEqual(object.x, 33, "door column")
                assertEqual(object.y, 14, "door row")
                assertEqual(object.visual.openAnimation.frames, 9,
                    "the sealed door uses its nine-frame opening sequence")
                assertEqual(object.visual.openAnimation.image, "oak_door_open")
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
        assertTrue(clueObjects.oak_entrance, "the tree hollow entrance is an interactable object")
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
        assertEqual(#(scene.enemies or {}), 13,
            "the dungeon has twelve souls and the godwork boss")
        for index, enemy in ipairs(scene.enemies) do
            assertTrue(enemy.x >= 1 and enemy.x <= 40 and enemy.y >= 1 and enemy.y <= 35,
                "enemy spawn must be in bounds")
            assertFalse(sceneBlocked(scene, enemy.x, enemy.y), "enemy spawn must be on walkable floor")
            local key = tileKey(enemy.x, enemy.y)
            assertFalse(occupied[key] ~= nil, "soul spawn must not overlap another prop or actor")
            if enemy.type == "oak_godwork" then
                assertEqual(enemy.x, 33, "boss anchor column")
                assertEqual(enemy.y, 6, "boss anchor row")
                assertFalse(reach[key], "the godwork is sealed behind the stone door")
                occupied[key] = "oak_godwork"
            else
                assertEqual(enemy.type, "soul", "oak hollow enemy " .. index)
                assertTrue(reach[key], "soul spawn must be reachable from the entrance")
                occupied[key] = "soul"
            end
        end

        local openedScene = OakHollow.buildScene({
            oak = {discovered = true, hits = 15, opened = true},
        })
        local openedCells = 0
        for _, row in ipairs(openedScene.mapData) do
            openedCells = openedCells + select(2, row:gsub("%.", ""))
        end
        assertEqual(openedCells, 426, "opening the stone door opens one more passage tile")
        assertEqual(openedScene.mapData[14]:sub(33, 33), ".", "the opened door cell is walkable")
        for _, object in ipairs(openedScene.objects) do
            if object.id == "oak_hidden_door" then
                assertTrue(object.opened, "opened scene keeps the door object for its final art")
                assertFalse(object.hidden, "opened door is visible")
                assertFalse(object.interactive, "opened door no longer accepts clicks")
            end
        end
        local openedReach = reachable(openedScene)
        assertTrue(openedReach[tileKey(33, 6)], "the boss arena is reachable once the door opens")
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
        assertEqual(game:getSystem("MapRenderer").height, 35)
        assertTrue(game.storyAreaStates.oak_hollow ~= nil)

        local scene, renderer, world = game.storyScene, game:getSystem("MapRenderer"), game.world
        local playerId = game:getPlayerId()
        local playerPosition = world:getComponent(playerId, "Position")
        assertFalse(renderer:isSolid(playerPosition.x, playerPosition.y), "arrival must be passable")
        local bossId
        for _, result in ipairs(world:query({"Actor", "Position", "Stats"})) do
            local actor = world:getComponent(result.id, "Actor")
            if actor and actor.prototypeId == "oak_godwork" then bossId = result.id; break end
        end
        assertTrue(bossId ~= nil, "the godwork boss is instantiated in the sealed arena")
        local bossStats = world:getComponent(bossId, "Stats")
        assertEqual(bossStats.max.hp, 400, "godwork boss maximum health")
        assertEqual(bossStats.current.hp, 400, "godwork boss starts at full health")
        local bossActor = world:getComponent(bossId, "Actor")
        assertTrue(bossActor.immobile, "godwork boss holds its arena position")
        assertTrue(bossActor.isBoss, "the godwork is recognized by general boss systems")
        assertEqual(bossActor.footprint.width, 2, "godwork footprint width")
        assertEqual(bossActor.footprint.height, 2, "godwork footprint height")
        local blockers = {}
        for _, result in ipairs(world:query({"FootprintBlocker", "Position", "Solid"})) do
            local blocker = result.components.FootprintBlocker
            local blockerPos = result.components.Position
            if blocker.owner == bossId then
                blockers[#blockers + 1] = blockerPos.x .. "," .. blockerPos.y
            end
        end
        table.sort(blockers)
        assertEqual(table.concat(blockers, " "), "32,5 32,6 33,5",
            "the remaining three footprint cells are solid blockers owned by the boss")
        assertEqual(game.inputSystem:getEntityAt(32, 5), bossId,
            "clicking a footprint blocker resolves to the boss itself")
        assertEqual(game.inputSystem:getHoveredEntityAt(33, 5), bossId,
            "hovering a footprint blocker resolves to the boss itself")
        local bossPrototype = require("src.core.content").get().prototypes.oak_godwork
        assertEqual(bossPrototype.Renderable.sprite, "assets/sprites/oak_godwork.png",
            "the boss prototype uses the authored godwork sprite")
        assertTrue(bossPrototype.Renderable.drawWidth > 32,
            "the boss sprite is larger than a regular tile actor")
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
        local restoredBoss, restoredBlockerCount = nil, 0
        for _, result in ipairs(world:query({"Actor", "Position", "Stats"})) do
            local actor = world:getComponent(result.id, "Actor")
            if actor and actor.prototypeId == "oak_godwork" then restoredBoss = result.id; break end
        end
        assertTrue(restoredBoss ~= nil, "the godwork boss is restored after revisiting oak hollow")
        for _, result in ipairs(world:query({"FootprintBlocker"})) do
            if result.components.FootprintBlocker.owner == restoredBoss then
                restoredBlockerCount = restoredBlockerCount + 1
            end
        end
        assertEqual(restoredBlockerCount, 3,
            "restored footprint blockers point at the new boss entity id")
        assertEqual(game.inputSystem:getEntityAt(33, 5), restoredBoss,
            "restored footprint blockers resolve to the restored boss")
        assertEqual(world:getComponent(playerId, "Stats").current.hp, playerHpAfter,
            "player combat damage should persist across the return trip")
        local explored = game.storyAreaStates.oak_hollow.explored
        assertTrue(explored and explored[scene.spawn.y][scene.spawn.x],
            "the dungeon must retain explored fog")
        world:getComponent(restoredBoss, "Stats").current.hp = 0
        game.events:emit("EntityDied", {entity = restoredBoss})
        world:processDespawns()
        local orphanBlockers = 0
        for _, result in ipairs(world:query({"FootprintBlocker"})) do
            if result.components.FootprintBlocker.owner == restoredBoss then
                orphanBlockers = orphanBlockers + 1
            end
        end
        assertEqual(orphanBlockers, 0, "boss death removes its footprint blockers")
        assertFalse(world:hasComponent(restoredBoss, "Position"), "boss entity is despawned on death")
    end)

    register("defeating the Oak Godwork persists locally without setting the wolf flag or respawning", function()
        local game = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        game.story.oak.discovered = true
        game.story.oak.hits = 15
        game.story.oak.opened = true
        assertTrue(travel(game, "oak_hollow", 120, "village"))

        local world, playerId = game.world, game:getPlayerId()
        local bossId, bossPosition
        for _, result in ipairs(world:query({"Actor", "Position", "Stats"})) do
            local actor = result.components.Actor
            if actor and actor.prototypeId == "oak_godwork" then
                bossId, bossPosition = result.id, result.components.Position
                break
            end
        end
        assertTrue(bossId ~= nil, "the opened room contains the Godwork")
        local blockerCount = 0
        for _, result in ipairs(world:query({"FootprintBlocker"})) do
            if result.components.FootprintBlocker.owner == bossId then blockerCount = blockerCount + 1 end
        end
        assertEqual(blockerCount, 3, "the boss owns exactly three footprint blockers before death")

        world:getComponent(bossId, "Stats").current.hp = 1
        local adjacent = assert(freeNeighbor(game, bossPosition.x, bossPosition.y))
        world:setComponent(playerId, "Position", adjacent)
        game:getSystem("FogOfWar"):update(world, 0)
        local killed, reason = withGuaranteedHits(function()
            return game.ruleEngine:tryUseAbility(
                playerId, "basic_attack", bossPosition.x, bossPosition.y)
        end)
        assertTrue(killed, "the player should kill the real Godwork actor: " .. tostring(reason))
        world:processDespawns()
        assertTrue(game.story.oak.defeated, "the Oak story records only its own Godwork's death")
        assertFalse(game.story.wolfDefeated, "the Godwork must not complete the wolf quest")
        assertFalse(world:hasComponent(bossId, "Position"), "the killed boss is despawned")
        for _, result in ipairs(world:query({"FootprintBlocker"})) do
            assertFalse(result.components.FootprintBlocker.owner == bossId,
                "all three boss footprint blockers are removed on death")
        end
        assertTrue(game.story:summary().objective:find("已被击败", 1, true),
            "the active Oak objective reports the defeated Godwork")

        assertTrue(travel(game, "village", 0, "oak_hollow"))
        assertTrue(travel(game, "oak_hollow", 0, "village"))
        local respawnedBoss = false
        for _, result in ipairs(world:query({"Actor"})) do
            if result.components.Actor.prototypeId == "oak_godwork" then
                respawnedBoss = true
                break
            end
        end
        assertFalse(respawnedBoss, "returning to Oak Hollow does not respawn the defeated Godwork")
        assertTrue(game.story.oak.defeated, "the defeated state survives an Oak Hollow roundtrip")
        assertTrue(game.story:summary().objective:find("已被击败", 1, true),
            "the returned Oak objective still reports the defeat")

        assertTrue(travel(game, "church", 0, "oak_hollow"))
        local amanda = assert(storyObject(game, "amanda"))
        world:setComponent(playerId, "Position", assert(freeNeighbor(game, amanda.x, amanda.y)))
        game:getSystem("FogOfWar"):update(world, 0)
        assertTrue(game:interactStoryObject("amanda"))
        assertEqual(game.story.panel.context, "amanda_oak_done")
        assertTrue(game.story.panel.text:find("已经被你击败", 1, true),
            "Amanda's return dialogue reflects the completed encounter")

        local fresh = makeGame()
        assertTrue(fresh.story.oak.defeated == false, "a fresh run starts with a live Godwork record")
        assertTrue(fresh:startStorySurvivor("sword"))
        fresh.story.phase, fresh.story.panel = "camp", nil
        assertTrue(travel(fresh, "oak_hollow", 120, "village"))
        local freshBoss = false
        for _, result in ipairs(fresh.world:query({"Actor"})) do
            if result.components.Actor.prototypeId == "oak_godwork" then freshBoss = true; break end
        end
        assertTrue(freshBoss, "a fresh run still spawns the Godwork")
    end)

    register("探查 is a cooldown-free hotbar ability that reveals visible traps and hidden doors", function()
        local AbilityDef = require("src.data.definitions.ability")
        local EffectDef = require("src.data.definitions.effect")
        local search = AbilityDef.builtin.search
        assertTrue(search ~= nil, "the search ability is a builtin definition")
        assertEqual(search.cooldown, 0, "探查 has no cooldown")
        assertEqual(search.cost.energy, nil, "探查 costs no energy")
        assertEqual(search.targetType, "self", "探查 casts immediately on self")
        assertEqual(search.effects[1], "search_area")
        assertEqual(EffectDef.builtin.search_area.type, "search")

        local game, env = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        assertTrue(travel(game, "oak_hollow", 120, "village"))

        local world, playerId, turn = game.world, game:getPlayerId(), game.turnSystem
        local ability = world:getComponent(playerId, "Ability")
        assertTrue(ability.abilities.search, "the player starts with 探查 unlocked")
        assertEqual(ability.hotbar[8], "search", "sword hotbar places 探查 in the empty eighth slot")
        assertEqual(game.inputSystem:getHotbarAbility(8), "search")
        local searchSlot = HudLayout.hotbarSlot(8)
        assertEqual(select(1, HudLayout.hitTest(
            searchSlot.x + searchSlot.w / 2, searchSlot.y + searchSlot.h / 2, "hud")), "hotbar",
            "the search skill occupies a real bottom hotbar slot")
        assertEqual(Layout.controls(game).search, nil, "the old top-left R 探查 shortcut is removed")

        local firstTrap, trapPos
        for _, result in ipairs(world:query({"Position", "Trap"})) do
            local position = world:getComponent(result.id, "Position")
            if position.x == 11 and position.y == 30 then firstTrap, trapPos = result, position; break end
        end
        assertTrue(firstTrap ~= nil, "entry-side spike trap should exist")
        world:setComponent(playerId, "Position", {x = trapPos.x - 1, y = trapPos.y})
        game:getSystem("FogOfWar"):update(world, 0)
        assertFalse(world:getComponent(firstTrap.id, "Trap").detected, "traps begin concealed")
        local beforeTurns = turn.turnCount
        local energyBefore = world:getComponent(playerId, "Stats").current.energy
        env.love.keypressed("8")
        assertTrue(world:getComponent(firstTrap.id, "Trap").detected,
            "hotbar 8 reveals a concealed trap in view")
        assertEqual(world:getComponent(playerId, "Stats").current.energy, energyBefore,
            "探查 consumes no energy")
        assertEqual(ability.cooldowns.search, nil, "探查 never starts a cooldown")
        assertEqual(turn.currentPhase, "enemy", "search follows the ordinary player-turn path")
        assertEqual(turn.turnCount, beforeTurns, "the turn counter advances after enemy processing")
        assertTrue(turn:endEnemyTurn())
        assertEqual(game.turnSystem.turnCount, beforeTurns + 1, "search advances exactly one turn")
        assertTrue(game.ruleEngine:canUse(playerId, "search"), "no cooldown blocks the next cast")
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
        -- Six tiles away is outside the old five-tile search radius but inside
        -- the current seven-tile field of view.
        world:setComponent(playerId, "Position", {x = 33, y = 20})
        local fog = game:getSystem("FogOfWar")
        fog:update(world, 0)
        assertFalse(fog:isVisible(33, 13),
            "the hidden chamber behind the sealed door must not leak through the wall")
        assertFalse(fog:isExplored(33, 13),
            "the sealed chamber must not be marked explored before the door opens")
        assertEqual(fog:getFogAlpha(33, 13), 1,
            "the sealed chamber draws as unexplored darkness")
        env.love.mousepressed(searchSlot.x + searchSlot.w / 2, searchSlot.y + searchSlot.h / 2, 1)
        assertFalse(door.hidden, "clicking the hotbar 探查 slot reveals a hidden stone door in view")
        assertTrue(door.discovered, "door discovery is recorded on the scene object")
        assertTrue(game.story.oak.discovered, "door discovery is recorded in story state")
        assertFalse(fog:isVisible(33, 13) or fog:isExplored(33, 13),
            "discovering the closed door still does not reveal the sealed chamber")
        assertEqual(game.turnSystem.currentPhase, "enemy", "mouse search also consumes a normal turn")
        assertTrue(game.turnSystem:endEnemyTurn())

        world:setComponent(playerId, "Position", {x = 33, y = 15})
        fog:update(world, 0)
        assertFalse(fog:isVisible(33, 13),
            "standing beside the closed hidden door cannot see the corridor behind it")
        assertFalse(fog:isVisible(33, 6) or fog:isVisible(32, 5),
            "the godwork arena remains concealed behind the sealed door")
        assertTrue(game:interactStoryObject("oak_hidden_door"), "the revealed door can be inspected")
        assertEqual(game.story.panel.context, "oak_sealed_door")
        assertEqual(#game.story.panel.choices, 1, "the sealed door offers no open action")
        assertEqual(game.story.panel.choices[1].id, "close")
        assertTrue(game:getSystem("MapRenderer"):isSolid(33, 14), "the door remains an impassable wall")
    end)

    register("oak hollow tree entrance returns to the overworld without extra travel time", function()
        local game = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        assertTrue(travel(game, "oak_hollow", 120, "village"))
        assertEqual(game.story.timeMinutes, 120)
        assertEqual(game.story.sideReturnArea, "village",
            "the entrance remembers the route used to reach the dungeon")

        local entrance = assert(storyObject(game, "oak_entrance"))
        assertTrue(entrance.entrance and entrance.interactive and not entrance.solid,
            "the tree entrance is a clickable, passable doorway")
        local world, playerId = game.world, game:getPlayerId()
        world:setComponent(playerId, "Position", {x = 5, y = 28})
        game:getSystem("FogOfWar"):update(world, 0)
        local before = game.story.timeMinutes
        assertTrue(game:approachStoryObject("oak_entrance"),
            "clicking the adjacent tree entrance should leave immediately")
        assertEqual(game.currentMapType, "overworld")
        assertEqual(game.story.area, "village")
        assertEqual(game.story.timeMinutes, before,
            "leaving through the tree entrance does not charge another trip")
        assertEqual(game.story.sideReturnArea, nil)
    end)

    register("oak stone door breaks after fifteen attacks without an HP display", function()
        local game, env = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        assertTrue(travel(game, "oak_hollow", 120, "village"))

        local world, playerId, turn = game.world, game:getPlayerId(), game.turnSystem
        local fog = game:getSystem("FogOfWar")
        local renderer = game:getSystem("MapRenderer")
        local door = assert(storyObject(game, "oak_hidden_door"))
        world:setComponent(playerId, "Position", {x = 33, y = 15})
        fog:update(world, 0)
        assertTrue(castSearch(game), "searching beside the hidden door reveals it")
        assertTrue(turn:endEnemyTurn())
        assertFalse(door.hidden)
        assertTrue(door.discovered)
        assertTrue(game.story.oak.discovered)
        assertTrue(renderer:isSolid(33, 14), "the closed stone door blocks the corridor")

        for hit = 1, 15 do
            assertTrue(turn:isInputAllowed(), "attack " .. hit .. " must use a fresh player turn")
            assertTrue(game:approachStoryObject("oak_hidden_door"),
                "clicking the discovered stone door attacks it")
            assertEqual(door.hits, hit, "each click lands one stone door hit")
            assertEqual(game.story.oak.hits, hit)
            assertEqual(door.hp, nil, "the stone door exposes no hp value")
            assertEqual(door.maxHp, nil)
            assertEqual(game.story.panel, nil, "attacking the door opens no HP panel")
            if hit < 15 then
                assertEqual(game.storyAction, nil, "the door still stands before hit fifteen")
                assertTrue(renderer:isSolid(33, 14))
                assertTrue(turn:endEnemyTurn())
            end
        end

        assertTrue(game.storyAction and game.storyAction.action == "oak_door_open",
            "the fifteenth hit starts the stone door opening animation")
        assertEqual(game.storyAction.duration, 0.9)
        assertTrue(require("src.runtime.input").storyOverlayBlocksWorld(game),
            "world input stays locked while the door animation is running")
        assertFalse(door.opened, "the door stays closed during its opening animation")
        game.smokeMode = false
        game.storyAction.elapsed = game.storyAction.duration
        env.love.update(0)

        assertEqual(game.storyAction, nil, "the opening animation completes")
        assertTrue(door.opened)
        assertFalse(door.hidden)
        assertFalse(door.interactive, "the opened stone door no longer accepts attacks")
        assertTrue(game.story.oak.opened)
        assertEqual(game.storyScene.mapData[14]:sub(33, 33), ".",
            "the opened door cell is removed from the wall")
        assertFalse(renderer:isSolid(33, 14), "the opened stone door is walkable")
        assertEqual(game.storyAreaStates.oak_hollow.mapData[14]:sub(33, 33), ".")
        assertTrue(fog:isVisible(33, 13),
            "opening the stone door reveals the corridor behind it")
        assertTrue(fog:isVisible(33, 9),
            "the opened door reveals the arena edge within the current view radius")
        world:setComponent(playerId, "Position", {x = 33, y = 9})
        fog:update(world, 0)
        assertTrue(fog:isVisible(32, 5) and fog:isExplored(33, 6),
            "walking through the opened corridor reveals the godwork arena")
        for _, result in ipairs(world:query({"StoryObject", "Stats"})) do
            if result.components.StoryObject.id == door.id then
                error("the stone door must not be represented as an HP-bearing entity")
            end
        end
        local bossId
        for _, result in ipairs(world:query({"Actor", "Position", "Stats"})) do
            local actor = world:getComponent(result.id, "Actor")
            if actor and actor.prototypeId == "oak_godwork" then bossId = result.id; break end
        end
        assertTrue(bossId ~= nil, "the godwork boss waits behind the opened door")
        assertEqual(world:getComponent(bossId, "Stats").max.hp, 400)
    end)

    register("Amanda gives the seal scroll after discovery and using it at the door opens the arena", function()
        local game, env = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        local world, playerId, turn = game.world, game:getPlayerId(), game.turnSystem
        local fog = game:getSystem("FogOfWar")
        local renderer = game:getSystem("MapRenderer")

        assertTrue(travel(game, "church", 0, "village"))
        local amanda = assert(storyObject(game, "amanda"))
        assertTrue(amanda.interactive, "Amanda can be talked to in the church")
        local nearAmanda = assert(freeNeighbor(game, amanda.x, amanda.y))
        world:setComponent(playerId, "Position", nearAmanda)
        fog:update(world, 0)
        assertTrue(game:interactStoryObject("amanda"))
        assertEqual(game.story.panel.context, "amanda_oak_scroll",
            "Amanda offers the seal scroll from her opening conversation")
        assertTrue(game.story.panel.text:find("橡木洞地宫深处", 1, true),
            "before discovery, Amanda describes the hidden possibility")
        assertEqual(game.story.panel.inspectArt.image, "church/amanda")
        assertEqual(game.story.panel.inspectArt.scale, 5)
        assertEqual(#game.story.panel.choices, 2)
        assertTrue(game:chooseStory(2))
        assertFalse(game.story.oak.discovered)
        assertFalse(game.story.oak.scrollGranted)

        assertTrue(travel(game, "oak_hollow", 120, "church"))
        local door = assert(storyObject(game, "oak_hidden_door"))
        world:setComponent(playerId, "Position", {x = 33, y = 15})
        fog:update(world, 0)
        assertTrue(castSearch(game))
        assertTrue(turn:endEnemyTurn())
        assertTrue(game.story.oak.discovered)

        assertTrue(travel(game, "church", 0, "oak_hollow"))
        world:setComponent(playerId, "Position", assert(freeNeighbor(game, amanda.x, amanda.y)))
        fog:update(world, 0)
        assertTrue(game:interactStoryObject("amanda"))
        assertEqual(game.story.panel.context, "amanda_oak_scroll")
        assertTrue(game.story.panel.text:find("你找到了那道被封印的石门", 1, true),
            "after discovery, Amanda recognizes the player's find")

        -- A full pack refuses the scroll without consuming the conversation.
        world:setComponent(playerId, "Inventory", {
            gridCols = 1, gridRows = 1,
            slots = {[1] = {[1] = 1}},
            items = {[1] = {itemId = "weapon_greatsword", row = 1, col = 1}},
            nextKey = 2, _starterLoadoutInitialized = true,
        })
        local scrollChoice
        for index, option in ipairs(game.story.panel.choices) do
            if option.id == "amanda_scroll" then scrollChoice = index end
        end
        assertTrue(scrollChoice ~= nil)
        assertTrue(game:chooseStory(scrollChoice))
        assertEqual(game.story.panel.context, "amanda_scroll_result")
        assertEqual(game.story.panel.title, "背包已满")
        assertEqual(game.story.panel.inspectArt.image, "church/amanda")
        assertFalse(game.story.oak.scrollGranted)
        assertTrue(game:chooseStory(1))

        world:setComponent(playerId, "Inventory", {
            gridCols = 10, gridRows = 8, slots = {}, items = {}, nextKey = 1,
            _starterLoadoutInitialized = true,
        })
        assertTrue(game:interactStoryObject("amanda"))
        assertEqual(game.story.panel.context, "amanda_oak_scroll")
        scrollChoice = nil
        for index, option in ipairs(game.story.panel.choices) do
            if option.id == "amanda_scroll" then scrollChoice = index end
        end
        assertTrue(game:chooseStory(assert(scrollChoice)))
        assertEqual(game.story.panel.kind, "inspect")
        assertTrue(game.story.oak.scrollGranted)
        assertEqual(game.story.panel.title, "破坏封印的卷轴")
        assertEqual(game.story.panel.inspectArt.image, "church/amanda")
        assertTrue(game:chooseStory(1))
        assertTrue(game:interactStoryObject("amanda"))
        assertEqual(#game.story.panel.choices, 1,
            "Amanda does not offer a duplicate scroll after a successful grant")
        assertEqual(game.story.panel.choices[1].id, "close")
        assertTrue(game:chooseStory(1))
        local scrollKey
        local inventory = world:getComponent(playerId, "Inventory")
        for key, item in pairs(inventory.items) do
            if item.itemId == "oak_seal_scroll" then scrollKey = key; break end
        end
        assertTrue(scrollKey ~= nil, "the seal scroll is placed in the backpack")
        local scrollDef = require("src.data.definitions.item").builtin.oak_seal_scroll
        assertTrue(scrollDef and scrollDef.type == "quest" and scrollDef.tags[1] == "usable")

        assertTrue(travel(game, "oak_hollow", 0, "church"))
        door = assert(storyObject(game, "oak_hidden_door"))
        -- Using the scroll away from the door keeps it in the bag.
        world:setComponent(playerId, "Position", {x = 8, y = 28})
        fog:update(world, 0)
        assertTrue(turn:isInputAllowed())
        assertEqual(useInventoryItem(game, "oak_seal_scroll"), scrollKey)
        assertTrue(world:getComponent(playerId, "Inventory").items[scrollKey] ~= nil,
            "the scroll is not consumed far from the stone door")
        assertEqual(game.storyAction, nil)
        assertFalse(game.story.oak.scrollUsed)
        assertTrue(turn:isInputAllowed())

        world:setComponent(playerId, "Position", {x = 33, y = 15})
        fog:update(world, 0)
        assertEqual(useInventoryItem(game, "oak_seal_scroll"), scrollKey)
        assertEqual(world:getComponent(playerId, "Inventory").items[scrollKey], nil,
            "using the scroll at the stone door consumes it")
        assertTrue(game.story.oak.scrollUsed)
        assertTrue(game.storyAction and game.storyAction.action == "oak_door_open")
        assertTrue(require("src.runtime.input").storyOverlayBlocksWorld(game),
            "using the scroll also locks world input during the opening action")
        assertEqual(turn.currentPhase, "enemy")
        game.smokeMode = false
        game.storyAction.elapsed = game.storyAction.duration
        env.love.update(0)
        assertTrue(door.opened)
        assertTrue(game.story.oak.opened)
        assertFalse(renderer:isSolid(33, 14), "the scroll destroys the sealed door")
        assertEqual(game.storyAreaStates.oak_hollow.mapData[14]:sub(33, 33), ".")
        assertTrue(travel(game, "church", 0, "oak_hollow"))
        local amanda = assert(storyObject(game, "amanda"))
        world:setComponent(playerId, "Position", assert(freeNeighbor(game, amanda.x, amanda.y)))
        fog:update(world, 0)
        assertTrue(game:interactStoryObject("amanda"))
        assertEqual(game.story.panel.context, "amanda_oak_done")
        assertEqual(#game.story.panel.choices, 1,
            "Amanda no longer offers a scroll after the door is open")
        assertEqual(game.story.panel.inspectArt.image, "church/amanda")
    end)

    register("a granted seal scroll requires a revealed adjacent door and resumes its opening action", function()
        local game, env = makeGame()
        assertTrue(game:startStorySurvivor("sword"))
        game.story.phase, game.story.panel = "camp", nil
        local world, playerId = game.world, game:getPlayerId()

        assertTrue(travel(game, "church", 0, "village"))
        local amanda = assert(storyObject(game, "amanda"))
        world:setComponent(playerId, "Position", assert(freeNeighbor(game, amanda.x, amanda.y)))
        game:getSystem("FogOfWar"):update(world, 0)
        assertTrue(game:interactStoryObject("amanda"))
        assertFalse(game.story.oak.discovered)
        assertTrue(game:chooseStory(1), "Amanda offers the scroll even before door discovery")
        assertTrue(game.story.oak.scrollGranted)
        assertTrue(game:chooseStory(1))
        local scrollKey
        for key, item in pairs(world:getComponent(playerId, "Inventory").items) do
            if item.itemId == "oak_seal_scroll" then scrollKey = key; break end
        end
        assertTrue(scrollKey ~= nil, "Amanda's scroll is added to the backpack")

        assertTrue(travel(game, "oak_hollow", 120, "church"))
        local door = assert(storyObject(game, "oak_hidden_door"))
        assertTrue(door.hidden, "the door begins hidden")
        world:setComponent(playerId, "Position", {x = 33, y = 15})
        game:getSystem("FogOfWar"):update(world, 0)
        assertEqual(useInventoryItem(game, "oak_seal_scroll"), scrollKey)
        assertTrue(world:getComponent(playerId, "Inventory").items[scrollKey] ~= nil,
            "a hidden door cannot consume the seal scroll")
        assertFalse(game.story.oak.scrollUsed)
        assertEqual(game.storyAction, nil)

        assertTrue(castSearch(game), "the common Search skill reveals the nearby sealed door")
        assertTrue(game.turnSystem:endEnemyTurn())
        assertFalse(door.hidden)
        assertEqual(useInventoryItem(game, "oak_seal_scroll"), scrollKey)
        assertEqual(world:getComponent(playerId, "Inventory").items[scrollKey], nil)
        assertTrue(game.story.oak.scrollUsed)
        assertTrue(game.storyAction and game.storyAction.action == "oak_door_open")

        game.smokeMode = false
        game.storyAction = nil
        assertTrue(travel(game, "village", 0, "oak_hollow"),
            "the pending opening can be snapshotted across an area transition")
        assertTrue(travel(game, "oak_hollow", 0, "village"),
            "loading Oak Hollow restores its pending opening action")
        assertTrue(game.storyAction and game.storyAction.doorId == "oak_hidden_door",
            "the saved action resumes on area load")
        env.love.update(0.45)
        assertTrue(game.storyAction and game.storyAction.doorId == "oak_hidden_door")
        assertEqual(game.storyAction.duration, 0.9)
        local restoredDoor = assert(storyObject(game, "oak_hidden_door"))
        assertFalse(restoredDoor.opened, "the passage stays blocked midway through the animation")
        env.love.update(0.45)
        assertTrue(game.story.oak.opened)
        assertFalse(game:getSystem("MapRenderer"):isSolid(33, 14),
            "the tile becomes passable only after all nine animation frames")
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
            {name = "oak_ground", width = 640, height = 560},
            {name = "oak_hatchet", width = 32, height = 24},
            {name = "oak_bundle", width = 32, height = 23},
            {name = "map_oak_hollow", width = 80, height = 64},
            {name = "oak_door", width = 32, height = 32},
            {name = "oak_door_open", width = 288, height = 32},
            {name = "oak_body", width = 32, height = 24},
            {name = "oak_trap", width = 16, height = 16},
            {name = "oak_letter", width = 16, height = 16},
        }
        for _, asset in ipairs(assets) do
            local width, height = readPngSize("src/assets/story/" .. asset.name .. ".png")
            assertEqual(width, asset.width, asset.name .. " width")
            assertEqual(height, asset.height, asset.name .. " height")
        end
        local extraAssets = {
            {path = "src/assets/sprites/oak_godwork.png", width = 64, height = 64},
            {path = "src/assets/icons/item_oak_seal_scroll.png", width = 32, height = 32},
            {path = "src/assets/icons/ground/item_oak_seal_scroll.png", width = 16, height = 16},
        }
        for _, asset in ipairs(extraAssets) do
            local width, height = readPngSize(asset.path)
            assertEqual(width, asset.width, asset.path .. " width")
            assertEqual(height, asset.height, asset.path .. " height")
        end
    end)
end
