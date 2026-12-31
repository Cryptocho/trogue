-- Thorsby village services: the stone well, the blacksmith's shop and forge
-- refusal, and the hover/click movement feedback in InputSystem.
local Prologue = require("src.story.prologue")
local Scenes = require("src.story.scenes")
local StoryAreas = require("src.core.story_areas")
local MerchantStock = require("src.story.merchant_stock")
local ShopUI = require("src.ui.shop_ui")
local InputSystem = require("src.systems.input")
local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local Terrain = require("src.core.terrain")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function choiceIndex(story, id)
    assertTrue(story.panel ~= nil, "expected an open story panel")
    for index, option in ipairs(story.panel.choices) do
        if option.id == id then return index end
    end
    error("missing choice " .. tostring(id) .. " in " .. tostring(story.panel.context), 2)
end

local function choose(story, id)
    return story:choose(choiceIndex(story, id))
end

local function startStory(survivor)
    local story = Prologue.create()
    choose(story, "continue")
    choose(story, survivor or "sword")
    local command = choose(story, "confirm_survivor")
    assertEqual(command.type, "survivor")
    choose(story, "camp_leave")
    assertEqual(story.panel, nil)
    assertEqual(story.phase, "camp")
    return story
end

local function tileKey(x, y) return y * 1000 + x end

local function blockedTiles(scene)
    local blocked = {}
    for y, row in ipairs(scene.mapData) do
        for x = 1, #row do
            if StoryAreas.mapIsSolid("village", scene.mapData, x, y) then
                blocked[tileKey(x, y)] = true
            end
        end
    end
    for _, object in ipairs(scene.objects) do
        if object.solid then blocked[tileKey(object.x, object.y)] = true end
    end
    return blocked
end

local function reachableFrom(scene, blocked)
    local reach = {}
    local start = tileKey(scene.spawn.x, scene.spawn.y)
    if blocked[start] then return reach end
    reach[start] = true
    local queue, head = {scene.spawn}, 1
    while head <= #queue do
        local tile = queue[head]
        head = head + 1
        for _, delta in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local nx, ny = tile.x + delta[1], tile.y + delta[2]
            local row = scene.mapData[ny]
            local key = tileKey(nx, ny)
            if row and nx >= 1 and nx <= #row and not blocked[key] and not reach[key] then
                reach[key] = true
                queue[#queue + 1] = {x = nx, y = ny}
            end
        end
    end
    return reach
end

local function readPngHeader(path)
    local handle = io.open(path, "rb")
    if not handle then return nil end
    local data = handle:read(33)
    handle:close()
    if not data or #data < 33 or data:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil end
    local function be32(offset)
        local a, b, c, d = data:byte(offset, offset + 3)
        return ((a * 256 + b) * 256 + c) * 256 + d
    end
    return {
        width = be32(17), height = be32(21),
        bitDepth = data:byte(25), colourType = data:byte(26),
    }
end

local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    local quits = {}
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function(code) quits[#quits + 1] = code end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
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

local function beginRealStory(game, survivor)
    assert(game:chooseStory(1), "intro continue")
    assert(game:chooseStory(survivor == "guard" and 2 or 1), "select survivor")
    -- The third choice confirms the selected survivor and spawns the player.
    assert(game:chooseStory(3), "confirm survivor")
    assert(game:getPlayerId() ~= nil, "survivor should be spawned")
    assert(game:chooseStory(1), "close the omi offer with 先看看村子")
    assertEqual(game.story.panel, nil)
    assert(game:getPlayerId() ~= nil, "survivor should stay spawned")
    return game:getPlayerId()
end

local function teleport(game, playerId, x, y)
    game.world:setComponent(playerId, "Position", {x = x, y = y})
end

local function copyMethods(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

local function makeInputFixture()
    local world = ECS.createWorld()
    world.eventBus = EventBus.createEventBus()
    local rows = {}
    for y = 1, 8 do rows[y] = string.rep(".", 8) end
    local terrain = Terrain.create(rows, "forest")
    Terrain.set(world, terrain)
    local playerId = world:spawn({
        Player = {},
        Position = {x = 2, y = 2},
        Stats = {current = {hp = 20, energy = 10}},
        PositionTween = {active = false},
    })
    local systems = {}
    local function addSystem(template)
        local system = copyMethods(template)
        world:addSystem(system)
        systems[system.name] = system
        return system
    end
    local turn = addSystem(require("src.systems.turn"))
    local movement = addSystem(require("src.systems.movement"))
    local input = addSystem(InputSystem)
    input:setTurnSystem(turn)
    input:setRenderedCamera(2, 2, 5, 2560, 1440)
    return {
        world = world, terrain = terrain, playerId = playerId,
        input = input, turn = turn, movement = movement,
    }
end

return function(register)
    register("village well is reachable, solid and displayed as a clickable water source", function()
        local scene = Scenes.build({
            area = "village", phase = "camp", noteAvailable = false,
            building = false, omiPresent = true,
        })
        local well
        for _, object in ipairs(scene.objects) do
            if object.id == "well" then well = object; break end
        end
        assertTrue(well ~= nil, "village scene needs a well")
        assertEqual(well.art, "well")
        assertEqual(well.x, 26)
        assertEqual(well.y, 13)
        assertEqual(well.label, "水井")
        assertTrue(well.interactive and well.solid)
        local blocked = blockedTiles(scene)
        for y = 12, 13 do
            for x = 25, 27 do
                assertTrue(blocked[tileKey(x, y)],
                    "well footing should block " .. x .. "," .. y)
            end
        end
        assertTrue(blocked[tileKey(well.x, well.y)])
        local reach = reachableFrom(scene, blocked)
        local adjacent = {}
        for _, delta in ipairs({{0, 1}, {-1, 1}, {1, 1}, {-1, 0}, {1, 0}, {0, -1}}) do
            if reach[tileKey(well.x + delta[1], well.y + delta[2])] then
                adjacent[#adjacent + 1] = delta
            end
        end
        assertTrue(#adjacent >= 2, "at least two walkable cells must touch the well")
        assertTrue(reach[tileKey(26, 14)], "the cell in front of the well must be reachable")

        local header = readPngHeader("src/assets/story/well.png")
        assertTrue(header ~= nil, "story well sprite must exist")
        assertEqual(header.width, 47)
        assertEqual(header.height, 58)
        assertEqual(header.colourType, 6)
    end)

    register("clicking the well drinks once, restores a little HP and energy, then waits four hours", function()
        local story = startStory("sword")
        local command = story:interact("well")
        assertEqual(type(command), "table")
        assertEqual(command.type, "drink_well")
        assertEqual(command.hp, 4)
        assertEqual(command.energy, 8)
        assertEqual(story.panel.kind, "inspect")
        assertEqual(story.panel.title, "水井")
        assertEqual(story.panel.context, "well")
        assertEqual(story.wellLastDrinkMinutes, 0)
        assertTrue(story.panel.text:find("井水", 1, true))
        assertEqual(story.panel.choices[1].id, "close")

        choose(story, "close")
        assertEqual(story:interact("well"), nil, "second drink inside the cooldown is refused")
        assertTrue(story.panel.text:find("不久前", 1, true))
        assertEqual(story.wellLastDrinkMinutes, 0)
        choose(story, "close")

        story.timeMinutes = 239
        assertEqual(story:interact("well"), nil, "still resting one minute before the cooldown")
        choose(story, "close")
        story.timeMinutes = 240
        local again = story:interact("well")
        assertEqual(again and again.type, "drink_well")
        assertEqual(story.wellLastDrinkMinutes, 240)
        choose(story, "close")
    end)

    register("smith offers buying and refuses forging because the shop burned and supplies are gone", function()
        local story = startStory("sword")
        story.gold = 200
        story:interact("smith")
        assertEqual(story.panel.kind, "dialogue")
        assertEqual(story.panel.title, "铁匠铺")
        assertEqual(story.panel.context, "smith_idle")
        local ids = {}
        for _, option in ipairs(story.panel.choices) do ids[option.id] = option end
        assertTrue(ids.smith_buy and ids.smith_forge and ids.close)
        assertEqual(#story.panel.choices, 3)

        choose(story, "smith_forge")
        assertEqual(story.panel.context, "smith_forge_refusal")
        assertEqual(story.panel.title, "打造武器")
        local text = story.panel.text
        assertTrue(text:find("铁匠铺", 1, true) and text:find("烧毁", 1, true),
            "refusal must name the ruined smithy")
        assertTrue(text:find("铁料", 1, true) and text:find("木炭", 1, true),
            "refusal must name the scarce forge supplies")
        assertTrue(text:find("打不了", 1, true))
        assertEqual(story.panel.choices[1].id, "smith_forge_back")
        assertEqual(story.panel.choices[2].id, "close")
        choose(story, "smith_forge_back")
        assertEqual(story.panel.context, "smith_idle")

        choose(story, "smith_forge")
        story:back()
        assertEqual(story.panel.context, "smith_idle",
            "Escape from the forge refusal returns to the smith dialogue")
        choose(story, "close")

        story.timber.axeReferral = true
        story:interact("smith")
        assertEqual(story.panel.context, "smith_referral",
            "the existing carpenter referral dialogue stays in place")
        choose(story, "smith_forge")
        assertEqual(story.panel.context, "smith_forge_refusal")
        choose(story, "close")
    end)

    register("smith shop uses the warehouse overlay with the salvaged weapon stock", function()
        local story = startStory("guard")
        story:interact("smith")
        local command = story:choose("smith_buy")
        assertEqual(type(command), "table")
        assertEqual(command.type, "open_shop")
        assertEqual(command.shopId, "village_smith")
        assertEqual(story.panel, nil, "the warehouse overlay replaces the old shop panel")

        local warehouse = MerchantStock.ensure(story, "village_smith")
        local byId = {}
        for _, item in pairs(warehouse.items) do byId[item.itemId] = item end
        for _, spec in ipairs({
            { itemId = "weapon_shortsword", price = 35 },
            { itemId = "weapon_spear", price = 40 },
            { itemId = "weapon_mace", price = 50 },
            { itemId = "weapon_iron_sword", price = 70 },
        }) do
            local item = byId[spec.itemId]
            assertTrue(item ~= nil, spec.itemId .. " should be stocked")
            assertEqual(item.price, spec.price)
        end
        assertEqual(MerchantStock.remainingCount(story, "village_smith"), 4)
    end)

    register("merchant warehouse overlay and leave control fit the 2K canvas", function()
        local HudLayout = require("src.ui.layout_2k")
        local shop = HudLayout.SHOP
        assertTrue(shop.dock.x >= 0 and shop.dock.y >= 0
            and shop.dock.x + shop.dock.w <= HudLayout.W
            and shop.dock.y + shop.dock.h <= HudLayout.H)
        assertTrue(shop.grid.x >= shop.dock.x
            and shop.grid.x + shop.grid.w <= shop.dock.x + shop.dock.w)
        assertTrue(shop.grid.x + shop.grid.w <= HudLayout.BAG.grid.x,
            "warehouse and backpack grids must stay side by side")
        local leave = shop.leave
        assertTrue(leave.x >= 0 and leave.x + leave.w <= HudLayout.W
            and leave.y >= 0 and leave.y + leave.h <= HudLayout.H)
    end)

    register("real village game drinks at the well and buys and sells at the smith warehouse", function()
        local game, env = makeGame()
        local playerId = beginRealStory(game, "sword")
        local scene = game.storyScene
        local well
        for _, object in ipairs(scene.objects or {}) do
            if object.id == "well" then well = object; break end
        end
        assertTrue(well ~= nil, "camp phase scene should contain the well")
        local stats = game.world:getComponent(playerId, "Stats")
        local maxHp, maxEnergy = stats.max.hp, stats.max.energy

        teleport(game, playerId, 26, 14)
        stats.current.hp = maxHp - 10
        stats.current.energy = maxEnergy - 10
        assertTrue(game:interactStoryObject("well"))
        assertEqual(stats.current.hp, maxHp - 6, "well restores 4 HP")
        assertEqual(stats.current.energy, maxEnergy - 2, "well restores 8 energy")
        assertEqual(game.story.panel.title, "水井")
        assertTrue(game.story.panel.text:find("生命恢复 4 点", 1, true))
        assertTrue(game.story.panel.text:find("精力恢复 8 点", 1, true))
        game:chooseStory(1)
        assertEqual(game.story.panel, nil)

        stats.current.hp = maxHp - 10
        stats.current.energy = maxEnergy - 10
        assertTrue(game:interactStoryObject("well"))
        assertEqual(stats.current.hp, maxHp - 10, "cooldown blocks repeated healing")
        assertEqual(stats.current.energy, maxEnergy - 10)
        assertTrue(game.story.panel.text:find("不久前", 1, true))
        game:chooseStory(1)

        game.story.timeMinutes = 240
        assertTrue(game:interactStoryObject("well"))
        assertEqual(stats.current.hp, maxHp - 6)
        assertEqual(stats.current.energy, maxEnergy - 2)
        game:chooseStory(1)

        teleport(game, playerId, 22, 10)
        game.story.gold = 200
        assertTrue(game:interactStoryObject("smith"))
        assertEqual(game.story.panel.context, "smith_idle")
        game:chooseStory(1) -- 购买武器
        assertEqual(game.story.panel, nil)
        local session = assert(game.shopSession, "smith_buy should open the warehouse overlay")
        assertEqual(session.shopId, "village_smith")

        local inv = game.world:getComponent(playerId, "Inventory")
        local freeRow, freeCol = MerchantStock.firstFreeSlot(inv, 1, 2)
        assertTrue(freeRow ~= nil, "the shortsword needs two vertical cells")
        local HudLayout = require("src.ui.layout_2k")
        local function withShift(run)
            local previous = env.love.keyboard.isDown
            env.love.keyboard.isDown = function(key)
                return key == "lshift" or key == "rshift"
            end
            local ok, err = pcall(run)
            env.love.keyboard.isDown = previous
            if not ok then error(err, 0) end
        end

        local shortswordCell = HudLayout.shopCell(1, 1)
        withShift(function()
            env.love.mousepressed(shortswordCell.x + 20, shortswordCell.y + 20, 1)
        end)
        assertEqual(game.story.gold, 165)
        assertEqual(session.drag, nil, "Shift+left-click purchases without starting a drag")
        assertTrue(session.message:find("购得", 1, true)
            and session.message:find("短剑", 1, true)
            and session.message:find("-35 G", 1, true))
        local boughtKey = inv.slots[freeRow][freeCol]
        assertTrue(boughtKey ~= nil
            and inv.items[boughtKey].itemId == "weapon_shortsword",
            "the purchased shortsword lands in the first free backpack slot")

        local bagCell = HudLayout.bagCell(freeRow, freeCol)
        assertEqual(MerchantStock.sellPrice("weapon_shortsword"), 17)
        withShift(function()
            env.love.mousepressed(bagCell.x + 20, bagCell.y + 20, 1)
        end)
        assertEqual(game.story.gold, 182)
        assertEqual(inv.slots[freeRow][freeCol], nil)
        assertTrue(session.message:find("售出", 1, true)
            and session.message:find("+17 G", 1, true))
        assertEqual(MerchantStock.remainingCount(game.story, "village_smith"), 4,
            "the quick-sold shortsword returns to the shop warehouse")

        -- A full bag refuses the sale without charging gold.
        for row = 1, inv.gridRows do
            inv.slots[row] = inv.slots[row] or {}
            for col = 1, inv.gridCols do
                inv.slots[row][col] = inv.slots[row][col] or -1
            end
        end
        local goldBefore = game.story.gold
        local spearCell = HudLayout.shopCell(1, 3)
        withShift(function()
            env.love.mousepressed(spearCell.x + 20, spearCell.y + 20, 1)
        end)
        assertEqual(game.story.gold, goldBefore, "a failed bag check must not charge gold")
        assertTrue(session.message:find("背包放不下", 1, true))
        assertEqual(MerchantStock.remainingCount(game.story, "village_smith"), 4)

        game.story.gold = 0
        local maceCell = HudLayout.shopCell(1, 5)
        withShift(function()
            env.love.mousepressed(maceCell.x + 20, maceCell.y + 20, 1)
        end)
        assertEqual(game.story.gold, 0)
        assertTrue(session.message:find("金币不足", 1, true))
        assertTrue(ShopUI.handleKey("escape", game))
        assertEqual(game.shopSession, nil)
    end)

    register("movement feedback draws only graphic markers and never prints text", function()
        local StoryObjectView = require("src.ui.story_object_view")
        local oldLove = rawget(_G, "love")
        local function drawHints(marker, hovered, canMove)
            local prints, rects, circles = {}, 0, 0
            _G.love = { graphics = {
                push = function() end,
                pop = function() end,
                setColor = function() end,
                setLineWidth = function() end,
                rectangle = function() rects = rects + 1 end,
                circle = function() circles = circles + 1 end,
                draw = function() end,
                print = function(...) prints[#prints + 1] = table.concat({...}, " ") end,
                printf = function(value) prints[#prints + 1] = tostring(value) end,
            } }
            local input = {
                moveMarker = marker,
                autoMoveActive = marker ~= nil and marker.kind == "move",
                isInAimMode = function() return false end,
                canMoveTo = function() return canMove end,
            }
            local game = {
                story = {panel = nil},
                storyIntro = {phase = "ready"},
                inventoryVisible = false,
                gameState = "playing",
                lastCameraX = 2, lastCameraY = 2, lastWorldScale = 5,
                storyClock = 0,
                inputSystem = input,
                hoveredTile = hovered,
                storyScene = {objects = {}},
                getPlayerId = function() return 1 end,
            }
            local ok, err = pcall(function()
                StoryObjectView.drawMoveHints(game, 1700, 980, false)
            end)
            _G.love = oldLove
            assertTrue(ok, tostring(err))
            assertEqual(#prints, 0, "movement hints must not draw text: " .. table.concat(prints, "|"))
            return rects, circles
        end

        local moveRects, moveCircles = drawHints(
            {x = 4, y = 2, kind = "move", ttl = 1.1, life = 1.1, age = 0.3},
            {x = 5, y = 3}, true)
        assertTrue(moveRects >= 12 and moveCircles >= 2,
            "hover brackets, target brackets and ripple rings should still draw")
        local blockedRects, blockedCircles = drawHints(
            {x = 4, y = 1, kind = "blocked", ttl = 0.6, life = 0.9, age = 0.3},
            nil, false)
        assertTrue(blockedRects >= 8 and blockedCircles >= 1,
            "blocked target keeps its red bracket and ring graphic")
    end)

    register("clicking ground reports move/blocked targets and hover asks the real path", function()
        local f = makeInputFixture()
        local input, world = f.input, f.world
        assertEqual(input.moveMarker, nil)
        assertTrue(input:canMoveTo(4, 2, f.playerId), "open ground should be clickable")
        assertEqual(input:canMoveTo(2, 2, f.playerId), false, "current tile is not a destination")

        -- Solid map tile: clicking reports blocked without spending a turn.
        local row = f.terrain.mapData[1]
        f.terrain.mapData[1] = row:sub(1, 3) .. "#" .. row:sub(5)
        assertEqual(input:canMoveTo(4, 1, f.playerId), false)
        input:handleClick(1280 + (4 - 2) * 80, 720 + (1 - 2) * 80)
        assertEqual(input.moveMarker.kind, "blocked")
        assertEqual(input.moveMarker.x, 4)
        assertEqual(input.moveMarker.y, 1)
        assertTrue(f.turn:isInputAllowed(), "clicking a wall must not consume the turn")

        -- Enclosed open tile: reachable check fails even though the tile is not solid.
        local function wall(x, y)
            local line = f.terrain.mapData[y]
            f.terrain.mapData[y] = line:sub(1, x - 1) .. "#" .. line:sub(x + 1)
        end
        wall(4, 4); wall(6, 4); wall(5, 3); wall(5, 5)
        assertTrue(not f.terrain:isSolid(5, 4))
        assertEqual(input:canMoveTo(5, 4, f.playerId), false)
        input:handleClick(1280 + (5 - 2) * 80, 720 + (4 - 2) * 80)
        assertEqual(input.moveMarker.kind, "blocked")
        assertEqual(input.moveMarker.x, 5)
        assertEqual(input.moveMarker.y, 4)
        assertTrue(f.turn:isInputAllowed())

        -- Open click starts auto-move and keeps a live target marker.
        input:handleClick(1280 + (4 - 2) * 80, 720)
        assertTrue(input.autoMoveActive, "ground click should start auto-walking")
        assertEqual(input.moveMarker.kind, "move")
        assertEqual(input.moveMarker.x, 4)
        assertEqual(input.moveMarker.y, 2)
        assertEqual(input.moveMarker.ttl, input.moveMarker.life)
        input:update(world, 0.2)
        assertEqual(input.moveMarker.ttl, input.moveMarker.life,
            "marker stays fully lit while auto-walking")
        assertTrue(input.moveMarker.age > 0)
        input:stopAutoMove("arrived")
        input:update(world, 0.5)
        assertTrue(input.moveMarker ~= nil and input.moveMarker.ttl < input.moveMarker.life,
            "after stopping the marker begins its fade")
        input:update(world, 1.2)
        assertEqual(input.moveMarker, nil, "the marker clears once its fade ends")
    end)
end
