-- Thorsby village services: the stone well, the blacksmith's shop and forge
-- refusal, and the hover/click movement feedback in InputSystem.
local Prologue = require("src.story.prologue")
local Scenes = require("src.story.scenes")
local StoryAreas = require("src.core.story_areas")
local Layout = require("src.ui.story_layout")
local Names = require("src.ui.names")
local ItemDef = require("src.data.definitions.item")
local WeaponDef = require("src.data.definitions.weapon")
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
    return game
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

        story.axeReferral = true
        story:interact("smith")
        assertEqual(story.panel.context, "smith_referral",
            "the existing carpenter referral dialogue stays in place")
        choose(story, "smith_forge")
        assertEqual(story.panel.context, "smith_forge_refusal")
        choose(story, "close")
    end)

    register("smith shop stocks real weapons, disables unaffordable rows and returns a buy command", function()
        local story = startStory("guard")
        story.gold = 0
        story:interact("smith")
        choose(story, "smith_buy")
        assertEqual(story.panel.kind, "shop")
        assertEqual(story.panel.context, "smith_shop")
        assertEqual(story.panel.title, "铁匠的存货")
        assertEqual(#story.panel.choices, 5)
        for i = 1, 4 do
            local option = story.panel.choices[i]
            assertEqual(option.enabled, false, "zero gold disables every weapon")
            assertTrue(option.detail:find("金币不足", 1, true))
        end
        assertEqual(story.panel.choices[5].id, "close")
        assertEqual(story:choose("smith_buy_weapon_shortsword"), nil,
            "disabled rows cannot be chosen")
        assertEqual(story.panel.kind, "shop")
        story:back()
        assertEqual(story.panel.context, "smith_idle")
        choose(story, "close")

        story.gold = 200
        story:interact("smith")
        choose(story, "smith_buy")
        local expected = {
            { itemId = "weapon_shortsword", price = 35 },
            { itemId = "weapon_spear", price = 40 },
            { itemId = "weapon_mace", price = 50 },
            { itemId = "weapon_iron_sword", price = 70 },
        }
        for i, spec in ipairs(expected) do
            local option = story.panel.choices[i]
            assertEqual(option.itemId, spec.itemId)
            assertEqual(option.price, spec.price)
            assertEqual(option.enabled, true)
            assertTrue(option.label:find(Names.ITEM[spec.itemId], 1, true),
                spec.itemId .. " should use its Chinese item name")
            assertTrue(option.label:find(tostring(spec.price) .. " G", 1, true))
            local itemDef = ItemDef.builtin[spec.itemId]
            local weapon = WeaponDef.builtin[itemDef.weaponId]
            assertTrue(option.detail:find("伤害 " .. weapon.baseDamage, 1, true))
            assertTrue(option.detail:find("破甲 " .. weapon.armorPenetration, 1, true))
        end
        local command = story:choose("smith_buy_weapon_shortsword")
        assertEqual(command.type, "buy_weapon")
        assertEqual(command.itemId, "weapon_shortsword")
        assertEqual(command.price, 35)
        assertEqual(command.name, "短剑")
        assertEqual(story.gold, 200, "the story command must not deduct gold by itself")
        story:back()
        assertEqual(story.panel.context, "smith_idle")
    end)

    register("shop panel rows and back button stay separate on the 2K layout", function()
        local choices = {}
        for i = 1, 5 do choices[i] = {id = "choice_" .. i} end
        local game = {
            storyIntro = {phase = "ready"},
            story = {panel = {kind = "shop", choices = choices}},
        }
        local controls = Layout.controls(game)
        local rects = {}
        for i = 1, 5 do
            local r = controls[i]
            assertTrue(r ~= nil, "missing shop row " .. i)
            assertTrue(r.x >= 0 and r.x + r.w <= 2560 and r.y >= 0 and r.y + r.h <= 1440)
            rects[#rects + 1] = {name = "row" .. i, rect = r}
        end
        assertTrue(controls.back ~= nil, "shop needs a back control")
        rects[#rects + 1] = {name = "back", rect = controls.back}
        for i = 1, #rects do
            for j = i + 1, #rects do
                local a, b = rects[i].rect, rects[j].rect
                local overlap = a.x < b.x + b.w and b.x < a.x + a.w
                    and a.y < b.y + b.h and b.y < a.y + a.h
                assertTrue(not overlap, rects[i].name .. " overlaps " .. rects[j].name)
            end
        end
        for i = 1, 5 do
            local tx, ty = Layout.target(game, "choice", i)
            local kind, index = Layout.hitTest(game, tx, ty)
            assertEqual(kind, "choice")
            assertEqual(index, i)
        end
        local bx, by = Layout.target(game, "back")
        assertEqual(Layout.hitTest(game, bx, by), "back")
    end)

    register("real village game drinks at the well and buys weapons into the backpack", function()
        local game = makeGame()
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
        assertEqual(game.story.panel.kind, "shop")
        game:chooseStory(1) -- 短剑 35 G
        assertEqual(game.story.gold, 165)
        assertTrue(game.story.panel.text:find("买下", 1, true))
        assertTrue(game.story.panel.text:find("短剑", 1, true))
        assertTrue(game.story.panel.text:find("-35 G", 1, true))
        assertTrue(game.story.panel.text:find("金币：165 G", 1, true))

        local inv = game.world:getComponent(playerId, "Inventory")
        local count = 0
        for _, item in pairs(inv.items) do
            if item.itemId == "weapon_shortsword" then count = count + 1 end
        end
        assertEqual(count, 1, "the purchased shortsword lands in the backpack")

        -- A full bag refuses the sale without charging gold.
        for row = 1, inv.gridRows do
            inv.slots[row] = inv.slots[row] or {}
            for col = 1, inv.gridCols do
                inv.slots[row][col] = inv.slots[row][col] or -1
            end
        end
        local goldBefore = game.story.gold
        assertEqual(game:handleStoryCommand({
            type = "buy_weapon", itemId = "weapon_spear", price = 40, name = "长矛",
        }), false)
        assertEqual(game.story.gold, goldBefore, "a failed bag check must not charge gold")
        assertTrue(game.story.panel.text:find("背包", 1, true))

        game.story.gold = 0
        assertEqual(game:handleStoryCommand({
            type = "buy_weapon", itemId = "weapon_mace", price = 50, name = "钉锤",
        }), false)
        assertEqual(game.story.gold, 0)
        assertTrue(game.story.panel.text:find("金币不够", 1, true))
    end)

    register("movement feedback draws only graphic markers and never prints text", function()
        local StoryView = require("src.ui.story_view")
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
                StoryView.drawMoveHints(game, 1700, 980, false)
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
