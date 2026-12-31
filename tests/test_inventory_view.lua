-- Backpack contract for the fixed right dock: the drawn grid is the layout
-- grid, icons land at the native 2x art scale inside their well, rarity stays
-- translucent, and the tooltip/held item reuse the same icon.
local InventoryUI = require("src.systems.inventory_ui")
local Layout = require("src.ui.layout_2k")
local ItemDef = require("src.data.definitions.item")
local Skin = require("src.ui.skin")
local StarterLoadout = require("src.story.starter_loadout")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "value differs") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

-- Read the actual PNG IHDR: wells are 36x36, not the 32x32 icon canvas.
-- The production renderer deliberately falls back if a well has the wrong size.
local function imageFor(path)
    local file = assert(io.open("src/" .. path, "rb"))
    local header = file:read(24)
    file:close()
    assert(header and header:sub(1, 8) == "\137PNG\r\n\26\n" and header:sub(13, 16) == "IHDR", path)
    local function dimension(start)
        local a, b, c, d = header:byte(start, start + 3)
        return ((a * 256 + b) * 256 + c) * 256 + d
    end
    local w, h = dimension(17), dimension(21)
    return {path = path, getDimensions = function() return w, h end,
        setFilter = function() end, setWrap = function() end}
end

local function makeGraphics()
    local calls = {draws = {}, rects = {}, prints = {}, colors = {}}
    local currentFont = {size = 22, getWidth = function(_, text)
        return (text and #text or 0) * 11 end, getHeight = function() return 22 end}
    local graphics = {}
    function graphics.getWidth() return 2560 end
    function graphics.getHeight() return 1440 end
    function graphics.getDimensions() return 2560, 1440 end
    function graphics.setColor(r, g, b, a) calls.colors[#calls.colors + 1] = {r, g, b, a} end
    function graphics.getColor() return 1, 1, 1, 1 end
    function graphics.push() end
    function graphics.pop() end
    function graphics.origin() end
    function graphics.translate() end
    function graphics.scale() end
    function graphics.clear() end
    function graphics.setScissor() end
    function graphics.line() end
    function graphics.ellipse() end
    function graphics.newFont(_, size)
        return {size = size, getWidth = function(_, text) return (text and #text or 0) * 11 end,
            getHeight = function() return size end}
    end
    function graphics.setFont(f) currentFont = f end
    function graphics.getFont() return currentFont end
    graphics.newImage = imageFor
    function graphics.newQuad() return {} end
    function graphics.draw(image, a, b, c, d, e, f)
        local quad, x, y, sx, sy
        if type(a) == "table" then quad, x, y, sx, sy = a, b, c, e, f
        else quad, x, y, sx, sy = nil, a, b, d, e end
        calls.draws[#calls.draws + 1] = {path = image and image.path, quad = quad, x = x, y = y,
            sx = sx or 1, sy = sy or 1, color = calls.colors[#calls.colors]}
    end
    function graphics.rectangle(mode, x, y, w, h)
        calls.rects[#calls.rects + 1] = {mode = mode, x = x, y = y, w = w, h = h}
    end
    function graphics.print(text, x, y)
        calls.prints[#calls.prints + 1] = {text = text, x = x, y = y, size = currentFont.size}
    end
    function graphics.printf(text, x, y) calls.prints[#calls.prints + 1] = {text = text, x = x, y = y} end
    return graphics, calls
end

local function makeWorld(items)
    local inventory = {slots = {}, items = {}, gridRows = Layout.BAG.rows, gridCols = Layout.BAG.cols}
    for row = 1, Layout.BAG.rows do inventory.slots[row] = {} end
    for _, entry in ipairs(items) do
        local key = entry.key
        inventory.items[key] = {itemId = entry.itemId, row = entry.row, col = entry.col}
        local def = ItemDef.builtin[entry.itemId]
        for row = entry.row, entry.row + def.gridHeight - 1 do
            for col = entry.col, entry.col + def.gridWidth - 1 do
                inventory.slots[row][col] = key
            end
        end
    end
    local components = {
        Player = {level = 1},
        Position = {x = 1, y = 1},
        Inventory = inventory,
        Equipment = {slots = {main_hand = items[1] and items[1].key or nil}},
        Stats = {current = {hp = 80, energy = 40}, max = {hp = 100, energy = 50,
            damage = 23, defense = 4, hitRate = 5, dodge = 8, critChance = 10, blockChance = 15}},
    }
    local world = {}
    function world.query(_, names)
        if names[1] == "Player" then
            return {{id = 1, entityId = 1, components = components}}
        end
        return {}
    end
    function world.getComponent(_, _, name) return components[name] end
    function world.getSystem(_, name)
        if name == "RenderSystem" then
            return {getSprite = function(_, path) return imageFor(path) end}
        end
        return nil
    end
    return world
end

local function withLove(fn)
    local graphics, calls = makeGraphics()
    local previous = rawget(_G, "love")
    _G.love = {graphics = graphics, mouse = {getPosition = function() return 1280, 720 end}}
    Skin.resetCachesForTests()
    InventoryUI:resetCursor()
    local ok, err = pcall(fn, graphics, calls)
    InventoryUI:resetCursor()
    Skin.resetCachesForTests()
    _G.love = previous
    if not ok then error(err, 0) end
end

local ITEMS = {
    {key = "k1", itemId = "weapon_battle_axe", row = 1, col = 1},
    {key = "k2", itemId = "consumable_health_potion", row = 2, col = 3},
    {key = "k3", itemId = "equipment_chainmail", row = 4, col = 6},
}

local function realBag()
    local world = require("src.core.ecs").createWorld()
    world.eventBus = require("src.core.events").createEventBus()
    local turnSystem = {}
    for k, v in pairs(require("src.systems.turn")) do turnSystem[k] = v end
    world:addSystem(turnSystem)
    world.ruleEngine = require("src.core.rule_engine").createRuleEngine(world, world.eventBus)
    require("src.content.weapons.greatsword.plugin").install(world.ruleEngine)
    require("src.content.weapons.dagger.plugin").install(world.ruleEngine)
    local inventorySystem = {}
    for k, v in pairs(require("src.systems.inventory_system")) do inventorySystem[k] = v end
    inventorySystem:init(world)
    local prototypes = require("src.utils.prototype").createPrototypeManager(world)
    prototypes:load("src.data.prototypes.entities")
    local id = prototypes:spawn("player", {Position = {x = 3, y = 4}})
    assert(inventorySystem:initializePlayerLoadout(id, StarterLoadout))
    local inv = world:getComponent(id, "Inventory")
    local key = inventorySystem:placeItem(inv, "equipment_leather_armor", 3, 2, 2, 2)
    assert(key)
    InventoryUI:resetCursor()
    return world, id, inv, key, inventorySystem
end

local function endEnemyTurn(world)
    local turnSystem = world:getSystem("TurnSystem")
    assertTrue(turnSystem and turnSystem:endEnemyTurn(), "an enemy phase should be active")
end

local function assertFootprint(inv, key, row, col)
    local count = 0
    for r = 1, inv.gridRows do
        for c = 1, inv.gridCols do
            if inv.slots[r] and inv.slots[r][c] == key then
                count = count + 1
                assertTrue(row and r >= row and r < row + 2 and c >= col and c < col + 2, "stale cell")
            end
        end
    end
    assertEqual(count, row and 4 or 0, "exact occupied cells")
    if row then
        assertEqual(inv.items[key].row, row)
        assertEqual(inv.items[key].col, col)
    end
end

local function clickBag(world, row, col, button)
    local b = Layout.bagCell(row, col)
    InventoryUI:handleMouse(b.x + 20, b.y + 20, button or 1, world)
end

local function clickSocket(world, slot, button)
    local socket = Layout.equipSocket(slot)
    InventoryUI:handleMouse(socket.x + 20, socket.y + 20, button or 1, world)
end

local function hover(rect)
    InventoryUI:handleMouseMoved(rect.x + 20, rect.y + 20)
end

local function printed(calls, text)
    for _, call in ipairs(calls.prints) do
        if call.text == text then return true end
    end
    return false
end

return function(register)
    register("closing a drag via Escape, Tab, I or the modal reset preserves the same item and cells", function()
        local world, _, inv, key = realBag()
        local original = inv.items[key]
        for _, close in ipairs({"escape", "tab", "i", "reset"}) do
            if close == "tab" then
                InventoryUI.cursorRow, InventoryUI.cursorCol = 4, 3
                InventoryUI:handleKey("return", world)
            else
                clickBag(world, 3, 2)
            end
            assertTrue(InventoryUI:isHolding())
            if close == "reset" then InventoryUI:resetCursor() else InventoryUI:handleKey(close, world) end
            assertTrue(not InventoryUI:isHolding())
            assertEqual(inv.items[key], original)
            assertFootprint(inv, key, 3, 2)
        end
    end)

    register("invalid placement preserves the held footprint; same, overlapping and fresh placements commit once", function()
        local world, _, inv, key = realBag()
        clickBag(world, 4, 3)
        clickBag(world, 8, 10)
        clickBag(world, 1, 2)
        local b = Layout.bagCell(3, 2)
        InventoryUI:handleMouse(b.x + b.w + 1, b.y + 5, 1, world)
        InventoryUI:handleMouse(Layout.DOCK.x + 12, Layout.DOCK.y + 12, 1, world)
        assertTrue(InventoryUI:isHolding())
        assertFootprint(inv, key, 3, 2)
        assertEqual(#world:query({"InventoryItem"}), 0)
        clickBag(world, 3, 2)
        assertTrue(not InventoryUI:isHolding())
        assertFootprint(inv, key, 3, 2)
        clickBag(world, 3, 2)
        clickBag(world, 3, 3)
        assertFootprint(inv, key, 3, 3)
        InventoryUI.cursorRow, InventoryUI.cursorCol = 4, 4
        InventoryUI:handleKey("return", world)
        InventoryUI.cursorRow, InventoryUI.cursorCol = 7, 9
        InventoryUI:handleKey("return", world)
        assertTrue(not InventoryUI:isHolding())
        assertFootprint(inv, key, 7, 9)
        InventoryUI:resetCursor()
    end)

    register("cancelled drags and explicit drop, equipment and use callbacks never duplicate inventory", function()
        local world, id, inv, key = realBag()
        local equip = world:getComponent(id, "Equipment")
        clickBag(world, 3, 2)
        InventoryUI:handleKey("e", world)
        clickBag(world, 3, 2, 2)
        assertTrue(not equip.slots.armor and InventoryUI:isHolding())
        assertFootprint(inv, key, 3, 2)
        InventoryUI:resetCursor()
        InventoryUI.cursorRow, InventoryUI.cursorCol = 4, 3
        InventoryUI:handleKey("e", world)
        assertEqual(equip.slots.armor, key)
        assertFootprint(inv, key)
        local socket = Layout.equipSocket("armor")
        InventoryUI:handleMouse(socket.x + 9, socket.y + 9, 1, world)
        assertTrue(not equip.slots.armor)
        local row, col = inv.items[key].row, inv.items[key].col
        assertFootprint(inv, key, row, col)
        clickBag(world, row, col)
        InventoryUI:handleKey("d", world)
        assertTrue(not InventoryUI:isHolding() and not inv.items[key])
        assertFootprint(inv, key)
        local drops = world:query({"InventoryItem"})
        assertEqual(#drops, 1)
        assertEqual(drops[1].components.InventoryItem.itemId, "equipment_leather_armor")
        local hp = world:getComponent(id, "Stats").current
        hp.hp = 30
        clickBag(world, 1, 2)
        InventoryUI:handleKey("escape", world)
        InventoryUI:handleKey("right", world)
        InventoryUI:handleKey("e", world)
        InventoryUI:handleKey("e", world)
        assertEqual(hp.hp, 65)
        assertTrue(not inv.items[2] and not inv.slots[1][2])
        InventoryUI:resetCursor()
    end)

    register("a held item equips only in its matching socket; quick clicks never discard it", function()
        local world, id, inv, key = realBag()
        local equip = world:getComponent(id, "Equipment")
        local item = inv.items[key]
        local equips, drops, turns = 0, 0, 0
        world.eventBus:on("InventoryEquipItem", function() equips = equips + 1 end)
        world.eventBus:on("InventoryDropItem", function() drops = drops + 1 end)
        world.eventBus:on("PlayerTurnEnd", function() turns = turns + 1 end)
        clickBag(world, 4, 3)
        clickSocket(world, "main_hand")
        clickSocket(world, "armor", 2)
        assertEqual(equips, 0)
        assertEqual(equip.slots.main_hand, 1)
        assertEqual(InventoryUI.heldItemKey, key)
        assertFootprint(inv, key, 3, 2)
        clickSocket(world, "armor")
        assertTrue(not InventoryUI:isHolding())
        assertEqual(equip.slots.armor, key)
        assertEqual(inv.items[key], item)
        assertEqual(item.row, 0)
        assertFootprint(inv, key)
        clickSocket(world, "armor", 2)
        assertEqual(equip.slots.armor, nil)
        assertFootprint(inv, key, item.row, item.col)
        clickBag(world, item.row + 1, item.col + 1, 2)
        assertEqual(equip.slots.armor, key)
        assertEqual(equips, 2)
        assertFootprint(inv, key)
        assertEqual(drops, 0)
        assertEqual(turns, 0)
        assertEqual(#world:query({"InventoryItem"}), 0)
    end)

    register("a full bag rejects socket removal and quick or held swaps without losing gear", function()
        local world, id, inv, _, system = realBag()
        local equip = world:getComponent(id, "Equipment")
        for row = 1, inv.gridRows do
            for col = 1, inv.gridCols do
                if not (inv.slots[row] and inv.slots[row][col]) then
                    assert(system:placeItem(inv, "weapon_dagger", row, col, 1, 1))
                end
            end
        end
        local key = inv.slots[6][5]
        local dagger, sword = inv.items[key], inv.items[1]
        clickSocket(world, "main_hand", 2)
        clickBag(world, 6, 5, 2)
        clickBag(world, 6, 5)
        clickSocket(world, "main_hand")
        assertEqual(InventoryUI.heldItemKey, key)
        assertEqual(equip.slots.main_hand, 1)
        assertEqual(world:getComponent(id, "Weapon").weaponId, "greatsword")
        assertEqual(inv.items[1], sword)
        assertEqual(sword.row, 0)
        assertEqual(inv.slots[6][5], key)
        assertEqual(inv.items[key], dagger)
        assertEqual(dagger.row, 6)
        assertEqual(dagger.col, 5)
        assertEqual(#world:query({"InventoryItem"}), 0)
        -- A free neighbour now lets the old 2x1 sword fit. Retry the same drag.
        system:removeItem(inv, inv.slots[6][6])
        clickSocket(world, "main_hand")
        assertTrue(not InventoryUI:isHolding())
        assertEqual(equip.slots.main_hand, key)
        assertEqual(world:getComponent(id, "Weapon").weaponId, "dagger")
        assertEqual(inv.slots[6][5], 1)
        assertEqual(inv.slots[6][6], 1)
    end)

    register("right click uses the pointed potion like E, including ineffective and stunned uses", function()
        local world, id, inv = realBag()
        local hp = world:getComponent(id, "Stats").current
        local buffs = world:getComponent(id, "Buffs").activeBuffs
        local turns, uses, drops = 0, 0, 0
        world.eventBus:on("PlayerTurnEnd", function() turns = turns + 1 end)
        world.eventBus:on("ItemUsed", function() uses = uses + 1 end)
        world.eventBus:on("InventoryDropItem", function() drops = drops + 1 end)
        clickBag(world, 1, 2, 2)
        assertEqual(turns, 0)
        assertEqual(InventoryUI.cursorCol, 2)
        hp.hp = 30
        for action = 1, 2 do
            buffs.stunned = {duration = 1}
            if action == 1 then InventoryUI:handleKey("e", world) else clickBag(world, 1, 2, 2) end
            assertEqual(turns, action)
            assertEqual(uses, 0)
            assertEqual(hp.hp, 30)
            assertEqual(inv.slots[1][2], 2)
            endEnemyTurn(world)
        end
        clickBag(world, 1, 2, 2)
        clickBag(world, 1, 2, 2)
        assertEqual(turns, 3)
        assertEqual(uses, 1)
        assertEqual(hp.hp, 65)
        assertEqual(inv.items[2], nil)
        assertEqual(drops, 0)
        assertEqual(#world:query({"InventoryItem"}), 0)
    end)

    register("only explicit D or a held left click in the world discards an item", function()
        local world, _, inv, key = realBag()
        clickBag(world, 3, 2)
        for _, rect in ipairs({Layout.BAG_HINT, Layout.HOTBAR, Layout.CONSOLE, Layout.OBJECTIVE,
                Layout.LOG, Layout.BOSS, Layout.BAG.footer}) do
            InventoryUI:handleMouse(rect.x + 2, rect.y + 2, 1, world)
        end
        InventoryUI:handleMouse(1280, 720, 2, world)
        assertEqual(InventoryUI.heldItemKey, key)
        assertFootprint(inv, key, 3, 2)
        assertEqual(#world:query({"InventoryItem"}), 0)
        InventoryUI:handleMouse(1280, 720, 1, world)
        assertTrue(not InventoryUI:isHolding())
        assertEqual(inv.items[key], nil)
        assertEqual(#world:query({"InventoryItem"}), 1)
        hover(Layout.bagCell(1, 3))
        InventoryUI:handleKey("d", world)
        assertEqual(inv.items[3], nil)
        assertEqual(inv.slots[1][2], 2)
        assertEqual(#world:query({"InventoryItem"}), 2)
    end)

    register("empty cells, sockets, footer and outside never act on a stale bag selection", function()
        local world, id, inv = realBag()
        local hp = world:getComponent(id, "Stats").current
        hp.hp = 20
        for _, target in ipairs({Layout.bagCell(8, 10), Layout.equipSocket("main_hand"),
                Layout.equipSocket("armor"), Layout.BAG.footer, Layout.PLAYER_TILE}) do
            hover(Layout.bagCell(1, 2))
            hover(target)
            InventoryUI:handleKey("e", world)
            InventoryUI:handleKey("return", world)
            InventoryUI:handleKey("d", world)
            assertTrue(not InventoryUI:isHolding())
            assertEqual(inv.slots[1][2], 2)
            assertEqual(hp.hp, 20)
        end
        assertEqual(#world:query({"InventoryItem"}), 0)
        assertEqual(world:getComponent(id, "Equipment").slots.main_hand, 1)
    end)

    register("first key before draw and mixed mouse-keyboard drags use the pointed cell", function()
        withLove(function(_, calls)
            local world, id, inv, key = realBag()
            local origin = Layout.bagCell(4, 3)
            love.mouse.getPosition = function() return origin.x + 20, origin.y + 20 end
            InventoryUI:handleKey("return", world)
            assertEqual(InventoryUI.heldItemKey, key)
            hover(Layout.bagCell(1, 2))
            InventoryUI:draw(world)
            assertTrue(printed(calls, "皮甲"))
            assertTrue(not printed(calls, "生命药水"))
            local hp = world:getComponent(id, "Stats").current
            hp.hp = 20
            InventoryUI:handleKey("e", world)
            clickBag(world, 1, 2, 2)
            assertEqual(hp.hp, 20)
            assertEqual(inv.slots[1][2], 2)
            assertFootprint(inv, key, 3, 2)
            hover(Layout.bagCell(6, 7))
            InventoryUI:handleKey("return", world)
            assertTrue(not InventoryUI:isHolding())
            assertFootprint(inv, key, 6, 7)
            hover(Layout.bagCell(7, 8))
            InventoryUI:handleKey("e", world)
            assertEqual(world:getComponent(id, "Equipment").slots.armor, key)
        end)
    end)

    register("backpack draws on the fixed right dock without error", function()
        withLove(function(_, calls)
            local ui = InventoryUI
            assertTrue(ui:draw(makeWorld(ITEMS)) == true, "draw must succeed")
            for _, rect in ipairs(calls.rects) do
                assertTrue(rect.x >= Layout.DOCK.x - 1 and rect.y >= Layout.DOCK.y - 1,
                    "rect must start inside the dock")
                assertTrue(rect.x + rect.w <= Layout.DOCK.x + Layout.DOCK.w + 1,
                    "rect must end inside the dock")
                assertTrue(rect.y + rect.h <= Layout.DOCK.y + Layout.DOCK.h + 1,
                    "rect must end inside the dock")
            end
        end)
    end)

    register("the drawn grid is the layout grid", function()
        withLove(function(_, calls)
            InventoryUI:draw(makeWorld(ITEMS))
            local cells = {}
            for _, draw in ipairs(calls.draws) do
                -- Multi-cell outlines use the same image as nine-slice quads.
                -- Only a complete well at the native scale counts as a grid cell.
                if draw.path == "assets/ui/cell.png" and not draw.quad then
                    assertEqual(draw.sx, Layout.UI_ART, "grid well scale x")
                    assertEqual(draw.sy, Layout.UI_ART, "grid well scale y")
                    local key = draw.x .. "," .. draw.y
                    assertTrue(not cells[key], "duplicate grid cell at " .. key)
                    cells[key] = true
                end
            end
            local missing = 0
            for row = 1, Layout.BAG.rows do
                for col = 1, Layout.BAG.cols do
                    local cell = Layout.bagCell(row, col)
                    if not cells[cell.x .. "," .. cell.y] then missing = missing + 1 end
                end
            end
            assertEqual(missing, 0, "every layout cell must be drawn at its own rect")
        end)
    end)

    register("item icons are drawn at the native 2x scale inside their well", function()
        withLove(function(_, calls)
            InventoryUI:draw(makeWorld(ITEMS))
            local icons = 0
            for _, draw in ipairs(calls.draws) do
                if type(draw.path) == "string" and draw.path:find("assets/icons/item_", 1, true) then
                    icons = icons + 1
                    assertEqual(draw.sx, 2, "item icon scale")
                    assertEqual(draw.sy, 2, "item icon scale")
                end
            end
            assertTrue(icons >= #ITEMS, "every placed item must draw its own icon")
        end)
    end)

    register("rarity tint stays translucent and never tints the icon", function()
        withLove(function(_, calls)
            InventoryUI:draw(makeWorld(ITEMS))
            local translucent = 0
            for _, color in ipairs(calls.colors) do
                if color[4] and color[4] > 0 and color[4] < 1 then translucent = translucent + 1 end
            end
            assertTrue(translucent > 0, "rarity must be a translucent wash")
            for _, draw in ipairs(calls.draws) do
                if type(draw.path) == "string" and draw.path:find("assets/icons/item_", 1, true) then
                    local color = draw.color
                    assertTrue(color == nil or (color[1] == 1 and color[2] == 1 and color[3] == 1),
                        "item icon must be drawn untinted")
                end
            end
        end)
    end)

    register("hover on open, stationary mouse and keyboard share one tooltip and action target", function()
        withLove(function(_, calls)
            local world, id, inv = realBag()
            local potion = Layout.bagCell(1, 2)
            love.mouse.getPosition = function() return potion.x + 20, potion.y + 20 end
            local function checkFocus(cell, text, thickness)
                calls.prints, calls.rects = {}, {}
                InventoryUI:draw(world)
                assertTrue(printed(calls, text), "tooltip must name " .. text)
                for _, rect in ipairs(calls.rects) do
                    if rect.x == cell.x and rect.y == cell.y and rect.w == cell.w and rect.h == thickness then
                        return
                    end
                end
                error("missing focus ring for " .. text)
            end
            checkFocus(potion, "生命药水", 2)
            assertEqual(InventoryUI.cursorCol, 2)
            InventoryUI:handleKey("right", world)
            hover(potion) -- a duplicate motion event at the same coordinates
            checkFocus(Layout.bagCell(1, 3), "绷带", 3)
            assertTrue(not printed(calls, "生命药水"))
            local hp = world:getComponent(id, "Stats").current
            hp.hp = 30
            InventoryUI:handleKey("e", world)
            assertEqual(hp.hp, 40)
            assertEqual(inv.items[3], nil)
            assertEqual(inv.slots[1][2], 2)
            -- An explicit click at that same point does take focus back.
            clickBag(world, 1, 2)
            assertEqual(InventoryUI.heldItemKey, 2)
            clickSocket(world, "main_hand")
            assertEqual(InventoryUI.heldItemKey, 2)
            assertEqual(world:getComponent(id, "Equipment").slots.main_hand, 1)
            hover(potion)
            InventoryUI:handleKey("return", world)
            assertEqual(inv.slots[1][2], 2)
            local main = Layout.equipSocket("main_hand")
            hover(main)
            checkFocus(main, "双手大剑", 2)
        end)
    end)

    register("hand, tooltip and grid reuse one icon without redrawing a held multi-cell item", function()
        withLove(function(_, calls)
            local world = makeWorld(ITEMS)
            local def = ItemDef.builtin.equipment_chainmail
            InventoryUI:resetCursor()
            InventoryUI.cursorRow, InventoryUI.cursorCol = 5, 7
            local function drawnAt(x, y)
                calls.draws = {}
                InventoryUI:draw(world)
                local detail, inHand = 0, 0
                for _, draw in ipairs(calls.draws) do
                    if draw.path == def.icon then
                        if draw.y > 1090 then
                            detail = detail + 1
                        else
                            inHand = inHand + 1
                            assertEqual(draw.x, x)
                            assertEqual(draw.y, y)
                        end
                    end
                end
                assertEqual(detail, 1, "one detail icon")
                assertEqual(inHand, 1, "one item image, not one per cell")
            end
            local origin = Layout.bagCell(4, 6)
            drawnAt(origin.x + 42, origin.y + 42)
            InventoryUI:handleKey("return", world)
            InventoryUI:handleKey("right", world)
            local dest = Layout.bagCell(5, 8)
            drawnAt(dest.x + 4, dest.y + 4)
            InventoryUI:resetCursor()
            clickBag(world, 4, 6)
            drawnAt(origin.x + 20 - 32, origin.y + 20 - 32)
            InventoryUI:handleMouseMoved(1280, 720)
            drawnAt(1280 - 32, 720 - 32)
            InventoryUI:resetCursor()
        end)
    end)

    register("hit testing resolves every layout cell", function()
        for row = 1, Layout.BAG.rows do
            for col = 1, Layout.BAG.cols do
                local cell = Layout.bagCell(row, col)
                local kind, hitRow, hitCol = Layout.hitTest(cell.x + 8, cell.y + 8, "bag")
                assertEqual(kind, "bag_cell", "cell hit kind")
                assertEqual(hitRow, row, "cell hit row")
                assertEqual(hitCol, col, "cell hit col")
            end
        end
        local socket = Layout.equipSocket("armor")
        local kind, slotId = Layout.hitTest(socket.x + 8, socket.y + 8, "bag")
        assertEqual(kind, "equip_socket", "socket hit kind")
        assertEqual(slotId, "armor", "socket hit id")
    end)

    register("every item definition still resolves its own icon path", function()
        for id, def in pairs(ItemDef.builtin) do
            if id == "quest_solby_letter" then
                assertEqual(def.icon, "assets/story/oak_letter.png")
                assertEqual(def.dropSprite, "assets/story/oak_letter.png")
            else
                assertTrue(type(def.icon) == "string" and def.icon:find("item_" .. id, 1, true) ~= nil,
                    id .. " must own an icon named after it")
                assertTrue(type(def.dropSprite) == "string"
                    and def.dropSprite:find("ground/item_" .. id, 1, true) ~= nil,
                    id .. " must own a ground icon")
            end
        end
    end)

    register("stationary letterbox pointer preserves first-cell and keyboard focus", function()
        withLove(function(graphics)
            local world, _, _, key = realBag()
            graphics.getDimensions = function() return 1600, 1200 end
            love.mouse.getPosition = function() return 800, 100 end -- top bar

            InventoryUI:draw(world)
            assertEqual(InventoryUI.cursorKind, "bag_cell",
                "opening outside the canvas keeps the default first-cell cursor")
            assertEqual(InventoryUI.cursorRow, 1)
            assertEqual(InventoryUI.cursorCol, 1)

            InventoryUI:handleKey("right", world)
            InventoryUI:draw(world)
            InventoryUI:handleMouseMoved(nil, nil) -- stationary bar pointer, polled per frame
            InventoryUI:draw(world)
            assertEqual(InventoryUI.cursorKind, "bag_cell",
                "stationary bar polling must not clear the keyboard cursor")
            assertEqual(InventoryUI.cursorRow, 1)
            assertEqual(InventoryUI.cursorCol, 2)

            InventoryUI:handleKey("down", world)
            InventoryUI:handleKey("down", world)
            InventoryUI:handleKey("return", world)
            assertEqual(InventoryUI.heldItemKey, key,
                "keyboard selection after an off-canvas frame still picks the item")
        end)
    end)

    register("first main draw with pointer on HUD bag hint preserves default bag cursor", function()
        withLove(function()
            local world = makeWorld(ITEMS)
            local hint = Layout.BAG_HINT
            love.mouse.getPosition = function() return hint.x + 16, hint.y + 16 end
            local env = {}
            for name, value in pairs(_G) do env[name] = value end
            env.love = love
            local game = assert(loadfile("src/main.lua", "t", env))()
            game.world = world
            game.gameState = "gameover"
            game.inventoryVisible = true

            env.love.draw()
            assertEqual(InventoryUI.cursorKind, "bag_cell",
                "first open outside the backpack retains the default cell cursor")
            assertEqual(InventoryUI.cursorRow, 1)
            assertEqual(InventoryUI.cursorCol, 1)
            assertEqual(InventoryUI.mouseFocus, false,
                "HUD pointer must not acquire a stale bag hover")
        end)
    end)
end
