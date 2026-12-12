-- Backpack contract for the fixed right dock: the drawn grid is the layout
-- grid, icons land at the native 2x art scale inside their well, rarity stays
-- translucent, and the tooltip/held item reuse the same icon.
local InventoryUI = require("src.systems.inventory_ui")
local Layout = require("src.ui.layout_2k")
local ItemDef = require("src.data.definitions.item")
local Skin = require("src.ui.skin")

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
    local ok, err = pcall(fn, graphics, calls)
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
    world.ruleEngine = require("src.core.rule_engine").createRuleEngine(world, world.eventBus)
    local inventorySystem = {}
    for k, v in pairs(require("src.systems.inventory_system")) do inventorySystem[k] = v end
    inventorySystem:init(world)
    local prototypes = require("src.utils.prototype").createPrototypeManager(world)
    prototypes:load("src.data.prototypes.entities")
    local id = prototypes:spawn("player", {Position = {x = 3, y = 4}})
    local inv = world:getComponent(id, "Inventory")
    local key = inventorySystem:placeItem(inv, "equipment_leather_armor", 3, 2, 2, 2)
    assert(key)
    InventoryUI:resetCursor()
    return world, id, inv, key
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

    register("cursor and hover focus kinds stay distinct", function()
        withLove(function(_, calls)
            InventoryUI.cursorRow, InventoryUI.cursorCol = 2, 3
            InventoryUI:draw(makeWorld(ITEMS))
            local cell = Layout.bagCell(2, 3)
            local ring = false
            for _, rect in ipairs(calls.rects) do
                if rect.x >= cell.x - 4 and rect.x <= cell.x + 4
                    and rect.y >= cell.y - 4 and rect.y <= cell.y + 4 then
                    ring = true
                end
            end
            assertTrue(ring, "the keyboard cursor must be drawn at its cell")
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
            assertTrue(type(def.icon) == "string" and def.icon:find("item_" .. id, 1, true) ~= nil,
                id .. " must own an icon named after it")
            assertTrue(type(def.dropSprite) == "string"
                and def.dropSprite:find("ground/item_" .. id, 1, true) ~= nil,
                id .. " must own a ground icon")
        end
    end)
end
