-- Fixed 2560x1440 geometry and headless LÖVE callback tests.
local Layout = require("src.ui.layout_2k")
local Viewport = require("src.ui.viewport")
local Trees = require("src.data.skill_trees")
local AbilityDef = require("src.data.definitions.ability")
local GreatswordAbilities = require("src.content.weapons.greatsword.definitions").abilities
local DaggerAbilities = require("src.content.weapons.dagger.definitions").abilities
local StarterLoadout = require("src.story.starter_loadout")
local InventorySystem = require("src.systems.inventory_system")

local function abilityDefinition(id)
    return AbilityDef.builtin[id] or GreatswordAbilities[id] or DaggerAbilities[id]
end

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "value differs") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function overlaps(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function insideCanvas(r)
    return r.x >= 0 and r.y >= 0 and r.x + r.w <= Layout.W and r.y + r.h <= Layout.H
end

local PERSISTENT = {"CONSOLE", "STATUS", "VITALS", "HP_BAR", "MP_BAR", "HOTBAR",
    "HOTBAR_LABEL", "BADGE", "BAG_HINT", "BOSS", "OBJECTIVE", "LOG", "INSPECT"}

local function makeHud()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    local trace = {keys = {}, worldClicks = 0, drops = 0, casts = 0}
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
    }
    -- RuntimeInput is cached and owns this same module instance; a fresh
    -- loadfile instance would make the callback and assertions see different cursors.
    local bag = require("src.systems.inventory_ui")
    bag:resetCursor()
    env.require = function(name)
        if name == "src.systems.inventory_ui" then return bag end
        return require(name)
    end
    local game = assert(loadfile("src/main.lua", "t", env))()
    local world = require("src.core.ecs").createWorld()
    world.eventBus = require("src.core.events").createEventBus()
    local prototypes = require("src.utils.prototype").createPrototypeManager(world)
    prototypes:load("src.data.prototypes.entities")
    game.world = world
    game.playerId = prototypes:spawn("player", {Position = {x = 4, y = 4}})
    local inventory = {}
    for key, value in pairs(InventorySystem) do inventory[key] = value end
    inventory:init(world)
    assert(inventory:initializePlayerLoadout(game.playerId, StarterLoadout))
    game.characterModal = require("src.ui.character_modal").create()
    local input = assert(loadfile("src/systems/input.lua", "t", env))()
    world:addSystem(input)
    game.inputSystem = input
    input:setRuleEngine({
        canUse = function() return true end,
        getAbilityDef = function(_, id) return abilityDefinition(id) end,
    })
    local handleKey = input.handleKey
    function input:handleKey(key, ...)
        table.insert(trace.keys, key)
        handleKey(self, key, ...)
    end
    function input:handleClick(x, y)
        trace.worldClicks = trace.worldClicks + 1
        trace.worldPoint = {x = x, y = y}
    end
    input.handleAimClick = input.handleClick
    world.eventBus:on("InventoryDropItem", function() trace.drops = trace.drops + 1 end)
    world.eventBus:on("AbilityUse", function() trace.casts = trace.casts + 1 end)
    local function click(box, button)
        env.love.mousepressed(box.x + box.w / 2, box.y + box.h / 2, button or 1)
    end
    return game, env.love, click, bag, trace
end

return function(register)
    register("2K layout is the single native canvas", function()
        assertEqual(Layout.W, 2560, "canvas width")
        assertEqual(Layout.H, 1440, "canvas height")
        assertEqual(Layout.TILE, 80, "world tile")
        assertEqual(Layout.WORLD_SCALE, 5, "world scale")
        assertEqual(Layout.UI_ART, 2, "ui art pixel")
        assertEqual(Layout.ICON_ART, 32, "icon art size")
    end)

    register("fog field and player zones match the 5x world grid", function()
        assertEqual(Layout.FOG.x, 680, "fog left")
        assertEqual(Layout.FOG.y, 120, "fog top")
        assertEqual(Layout.FOG.w, 1200, "fog width")
        assertEqual(Layout.FOG.h, 1200, "fog height")
        assertEqual(Layout.PLAYER_TILE.x, 1240, "player tile left")
        assertEqual(Layout.PLAYER_TILE.y, 680, "player tile top")
        assertEqual(Layout.NINE.w, 720, "9x9 width")
        assertEqual(Layout.NINE.x + Layout.NINE.w / 2, 1280, "9x9 centred on the player")
    end)

    register("no persistent HUD rect intersects the visible fog field", function()
        for _, name in ipairs(PERSISTENT) do
            local rect = Layout[name]
            assertTrue(rect ~= nil, name .. " exists")
            assertTrue(not overlaps(rect, Layout.FOG),
                name .. " must stay outside the fog field")
            assertTrue(insideCanvas(rect), name .. " must stay inside the canvas")
        end
        assertEqual(#Layout.violations(), 0, "layout violations")
    end)

    register("inspection and side text leave room for a full lateral step of camera lag", function()
        local field = {x = Layout.FOG.x - Layout.TILE, y = Layout.FOG.y,
            w = Layout.FOG.w + 2 * Layout.TILE, h = Layout.FOG.h}
        for _, box in ipairs({Layout.OBJECTIVE, Layout.LOG, Layout.INSPECT, Layout.SKILL_HINT}) do
            assertTrue(not overlaps(box, field), "side text intersects the moving field")
        end
        assertTrue(Layout.BOSS.y + Layout.BOSS.h <= field.y - 40,
            "leave the first visible row's tall wolf silhouette clear")
    end)

    register("console keeps a real outer bottom margin", function()
        local bottom = Layout.CONSOLE.y + Layout.CONSOLE.h
        assertTrue(Layout.H - bottom >= 8,
            "console bottom margin must be at least 8 px, got " .. tostring(Layout.H - bottom))
    end)

    register("hotbar cells and their label strip never share pixels", function()
        assertEqual(Layout.HOTBAR.w, 9 * Layout.CELL + 8 * 8, "hotbar width")
        assertEqual(Layout.HOTBAR.x + Layout.HOTBAR.w / 2, Layout.W / 2,
            "nine-slot hotbar stays centred on the player")
        for index = 1, 9 do
            local slot = Layout.hotbarSlot(index)
            assertEqual(slot.w, Layout.CELL, "slot size")
            assertTrue(slot.x >= Layout.HOTBAR.x, "slot inside hotbar")
            assertTrue(slot.x + slot.w <= Layout.HOTBAR.x + Layout.HOTBAR.w, "slot inside hotbar")
            assertTrue(Layout.HOTBAR_LABEL.y + Layout.HOTBAR_LABEL.h <= slot.y,
                "label strip must end above the well")
            assertTrue(Layout.HOTBAR_LABEL.h >= 20, "label strip fits a 20 px number")
        end
        assertTrue(Layout.HOTBAR.x > Layout.VITALS.x + Layout.VITALS.w,
            "hotbar must not overlap vitals")
        assertTrue(Layout.HOTBAR.x + Layout.HOTBAR.w < Layout.STATUS.x,
            "hotbar must not overlap status slots")
        assertTrue(Layout.HOTBAR.x >= Layout.CONSOLE.x
            and Layout.HOTBAR.x + Layout.HOTBAR.w <= Layout.CONSOLE.x + Layout.CONSOLE.w,
            "hotbar stays inside the console")
    end)

    register("status slots hold a 64 px icon with a full well", function()
        for index = 1, Layout.STATUS_MAX do
            local slot = Layout.statusSlot(index)
            assertEqual(slot.w, 64, "status icon size")
            assertTrue(slot.x >= Layout.STATUS.x, "status slot inside its area")
            assertTrue(slot.x + slot.w <= Layout.STATUS.x + Layout.STATUS.w,
                "status slot inside its area")
        end
    end)

    register("the right dock never covers the player 9x9", function()
        assertTrue(not overlaps(Layout.DOCK, Layout.NINE), "dock must not touch the 9x9")
        assertTrue(insideCanvas(Layout.DOCK), "dock inside the canvas")
        assertTrue(insideCanvas(Layout.END_CARD), "end card inside the canvas")
    end)

    register("both weapon trees fit without scrolling and every prerequisite is above its child", function()
        for page, count in pairs({greatsword = 12, dagger = 10}) do
            local nodes, byId = Layout.K.nodes[page], {}
            assertEqual(#nodes, count)
            for i, node in ipairs(nodes) do
                local id = Trees[page][i]
                assertTrue(node.x >= Layout.DOCK.x and node.y >= Layout.DOCK.y
                    and node.x + node.w <= Layout.DOCK.x + Layout.DOCK.w
                    and node.y + node.h < Layout.K.skillAction.y, id .. " fits the dock")
                for j = 1, i - 1 do assertTrue(not overlaps(node, nodes[j]), id) end
                local kind, index = Layout.hitTest(node.x + node.w / 2, node.y + 30, "k", page)
                assertEqual(kind, "skill_node", id)
                assertEqual(index, i, id)
                for _, parent in ipairs(Trees.requires[id]) do
                    assertTrue(byId[parent].y + byId[parent].h < node.y, id .. " above its parent")
                end
                byId[id] = node
            end
        end
    end)

    register("bag grid matches the declared grid and stays in the dock", function()
        assertEqual(Layout.BAG.cols, 10, "bag columns")
        assertEqual(Layout.BAG.rows, 8, "bag rows")
        local last = Layout.bagCell(Layout.BAG.rows, Layout.BAG.cols)
        assertTrue(last.x + last.w <= Layout.DOCK.x + Layout.DOCK.w - Layout.DOCK_PAD,
            "last bag cell inside the dock")
        assertTrue(last.y + last.h <= Layout.BAG.summaryHeader.y,
            "bag grid ends above the summary block")
        for _, slotId in ipairs({"main_hand", "off_hand", "armor", "helmet"}) do
            local socket = Layout.equipSocket(slotId)
            assertTrue(socket ~= nil, slotId .. " socket exists")
            assertEqual(socket.w, Layout.CELL, "socket size")
        end
    end)

    register("hit testing resolves the same rects the layout draws", function()
        local cell = Layout.bagCell(3, 4)
        local kind, row, col = Layout.hitTest(cell.x + 10, cell.y + 10, "bag")
        assertEqual(kind, "bag_cell", "bag hit kind")
        assertEqual(row, 3, "bag hit row")
        assertEqual(col, 4, "bag hit col")
        local slot = Layout.hotbarSlot(2)
        local hotbarKind, index = Layout.hitTest(slot.x + 10, slot.y + 10, "hud")
        assertEqual(hotbarKind, "hotbar", "hotbar hit kind")
        assertEqual(index, 2, "hotbar hit index")
        local action = Layout.K.skillAction
        assertEqual(Layout.hitTest(action.x + 5, action.y + 5, "k", "dagger"), "skill_action")
        assertEqual(Layout.hitTest(action.x + 5, action.y + 5, "k", "attributes"), "dock")
        assertEqual(Layout.hitTest(1280, 720, "hud"), nil, "world centre is not a HUD target")
    end)

    register("console wells and number labels use the same key dispatch without world clicks", function()
        local game, callbacks, click, _, trace = makeHud()
        local ability = game.world:getComponent(game.playerId, "Ability")
        local casts = 0
        for _, weapon in ipairs({"dagger", "greatsword"}) do
            ability.hotbar = Trees.hotbar(weapon)
            trace.keys = {}
            for index, id in ipairs(ability.hotbar) do
                ability.abilities[id] = true
                local slot = Layout.hotbarSlot(index)
                click(slot)
                assertEqual(trace.keys[#trace.keys], tostring(index))
                local selfCast = abilityDefinition(id).targetType == "self"
                if selfCast then
                    casts = casts + 1
                    assertEqual(trace.casts, casts, "self-cast must fire once without entering aim")
                    assertEqual(game.selectedAbility, nil)
                else
                    assertEqual(game.selectedAbility, id)
                end
                callbacks.mousepressed(slot.x + slot.w / 2, Layout.HOTBAR_LABEL.y + 10, 1)
                if selfCast then casts = casts + 1 end
                assertEqual(game.selectedAbility, nil, "the same number toggles aim off")
                assertEqual(#trace.keys, 2 * index)
                assertEqual(trace.keys[#trace.keys], tostring(index))
                callbacks.mousepressed(slot.x + slot.w, Layout.HOTBAR_LABEL.y, 1)
                callbacks.mousepressed(slot.x + slot.w, slot.y, 1)
                assertEqual(#trace.keys, 2 * index, "gutters are not skill buttons")
            end
        end
        assertEqual(trace.casts, casts)
        callbacks.keypressed("1")
        ability.abilities.gs_heavy_cleave = nil
        click(Layout.hotbarSlot(3))
        click(Layout.hotbarSlot(1), 2)
        click(Layout.VITALS)
        click(Layout.STATUS)
        assertEqual(game.selectedAbility, "basic_attack", "locked and inert clicks must not consume aim")
        assertEqual(trace.worldClicks, 0)
    end)

    register("visible console toggles either dock and never drops the held item through it", function()
        local game, callbacks, click, bag, trace = makeHud()
        local cell = Layout.bagCell(1, 2)
        local x, y = cell.x + 8, cell.y + 8
        callbacks.mousemoved(x, y)
        assertEqual(bag.cursorCol, 1)
        click(Layout.BAG_HINT, 2)
        assertTrue(not game.inventoryVisible)
        click(Layout.BAG_HINT)
        assertTrue(game.inventoryVisible and game.inputSystem.showInventoryUI)
        callbacks.mousemoved(x, y)
        assertEqual(bag.cursorCol, 2)
        callbacks.keypressed("right")
        callbacks.mousemoved(x, y)
        assertEqual(bag.cursorCol, 3, "stationary pointer must not reclaim keyboard focus")
        click(cell)
        assertTrue(bag:isHolding())
        click(Layout.hotbarSlot(1))
        click(Layout.VITALS)
        click(Layout.BAG_HINT, 2)
        assertTrue(bag:isHolding() and game.inventoryVisible)
        click(Layout.BADGE)
        assertTrue(not game.inventoryVisible and not bag:isHolding() and game.characterModal:isOpen())
        click(Layout.hotbarSlot(2))
        click(Layout.PLAYER_TILE)
        click(Layout.BADGE, 2)
        assertTrue(game.characterModal:isOpen())
        click(Layout.BAG_HINT)
        assertTrue(game.inventoryVisible and not game.characterModal:isOpen())
        click(cell)
        assertTrue(bag:isHolding())
        click(Layout.BAG_HINT)
        assertTrue(not game.inventoryVisible and not bag:isHolding())
        click(Layout.BADGE)
        assertTrue(game.characterModal:isOpen())
        click(Layout.BADGE)
        assertTrue(not game.characterModal:isOpen())
        assertEqual(#trace.keys, 0)
        assertEqual(trace.worldClicks, 0)
        assertEqual(trace.drops, 0)
        click(cell)
        assertEqual(trace.worldClicks, 1, "closed dock must leave world clicks alone")
    end)

    register("terminal states reject console, world and inventory pointer events", function()
        for _, state in ipairs({"gameover", "victory"}) do
            local game, callbacks, click, bag, trace = makeHud()
            game.gameState = state
            click(Layout.hotbarSlot(1))
            click(Layout.BADGE)
            click(Layout.BAG_HINT)
            click(Layout.PLAYER_TILE)
            assertTrue(not game.inventoryVisible and not game.characterModal:isOpen())
            assertEqual(#trace.keys, 0)
            assertEqual(trace.worldClicks, 0)
            game.inventoryVisible = true -- terminal callback before the next cleanup update
            local cell = Layout.bagCell(1, 2)
            callbacks.mousemoved(cell.x + 1, cell.y + 1)
            click(cell)
            assertEqual(bag.cursorCol, 1)
            assertTrue(not bag:isHolding())
        end
    end)

    register("fitted pointer drives bag, hotbar, modal and world aim but rejects bars", function()
        local game, callbacks, _, bag, trace = makeHud()
        callbacks.graphics.getDimensions = function() return 1600, 1200 end
        local fit = Viewport.presentation(1600, 1200)
        local function physical(x, y)
            return fit.x + x * fit.scale, fit.y + y * fit.scale
        end

        local skill = Layout.hotbarSlot(2)
        local sx, sy = physical(skill.x + skill.w / 2, skill.y + skill.h / 2)
        callbacks.mousepressed(sx, sy, 1)
        assertEqual(game.selectedAbility, "gs_step_slash",
            "fitted hotbar click selects the same skill")
        assertEqual(trace.worldClicks, 0)

        game:setInventoryVisible(true)
        local cell = Layout.bagCell(1, 2)
        local bx, by = physical(cell.x + cell.w / 2, cell.y + cell.h / 2)
        callbacks.mousemoved(bx, by)
        assertEqual(bag.cursorRow, 1)
        assertEqual(bag.cursorCol, 2, "fitted bag hover resolves the native cell")
        callbacks.mousepressed(bx, by, 1)
        assertTrue(bag:isHolding(), "fitted bag click picks up the pointed item")
        local inventory = game.world:getComponent(game.playerId, "Inventory")
        assertEqual(inventory.slots[1][2], 2,
            "dragging keeps the original slot reserved until placement commits")

        callbacks.mousemoved(800, 100) -- top letterbox bar
        assertEqual(bag.mouseFocus, false, "leaving the fitted canvas clears hover")
        assertEqual(bag.cursorKind, nil, "the old cell is not left hovered")
        callbacks.mousepressed(800, 100, 1)
        assertTrue(bag:isHolding(), "bar click cannot drop or discard a held item")
        assertEqual(trace.drops, 0)
        assertEqual(inventory.slots[1][2], 2)
        game:setInventoryVisible(false)

        game.characterModal:open()
        local allocated = 0
        game.progression = {allocateAttribute = function(_, playerId, stat)
            assertEqual(playerId, game.playerId)
            assertEqual(stat, "strength")
            allocated = allocated + 1
            return true, "allocated"
        end}
        game.characterModal:setTab("attributes")
        game.world:getComponent(game.playerId, "Player").attributePoints = 1
        local plus = Layout.attributePlus(1)
        local mx, my = physical(plus.x + 20, plus.y + 20)
        callbacks.mousepressed(800, 100, 1)
        assertEqual(allocated, 0, "bar click cannot activate a modal button")
        callbacks.mousepressed(mx, my, 1)
        assertEqual(allocated, 1, "fitted modal click reaches its native button")

        game.characterModal:close()
        local wx, wy = physical(1280, 720)
        callbacks.mousepressed(wx, wy, 1)
        assertEqual(trace.worldClicks, 1, "fitted world click retains its direction target")
        assertEqual(trace.worldPoint.x, 1280)
        assertEqual(trace.worldPoint.y, 720)
        game.inputSystem.aimMode = true
        game.inputSystem.pendingAbilityId = "basic_attack"
        callbacks.mousepressed(wx, wy, 1)
        assertEqual(trace.worldClicks, 2, "aim click uses the same inverse transform")
        assertEqual(trace.worldPoint.x, 1280)
        assertEqual(trace.worldPoint.y, 720)
        callbacks.mousepressed(800, 100, 1)
        assertEqual(trace.worldClicks, 2, "bar click cannot issue a world/aim action")
    end)
end
