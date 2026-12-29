-- Drag-to-buy merchant overlay: drawing keeps shop/backpack art and text
-- visible, drags commit only on the bag, and keyboard/exit controls share the
-- same session.
local Layout = require("src.ui.layout_2k")
local ShopUI = require("src.ui.shop_ui")
local MerchantStock = require("src.story.merchant_stock")
local ItemDef = require("src.data.definitions.item")
local Skin = require("src.ui.skin")

local function imageFor(path)
    local file = assert(io.open("src/" .. path, "rb"))
    local header = file:read(24)
    file:close()
    assert(header and header:sub(1, 8) == "\137PNG\r\n\26\n" and header:sub(13, 16) == "IHDR", path)
    local function dimension(start)
        local a, b, c, d = header:byte(start, start + 3)
        return ((a * 256 + b) * 256 + c) * 256 + d
    end
    local width, height = dimension(17), dimension(21)
    return {
        path = path,
        getDimensions = function() return width, height end,
        setFilter = function() end,
        setWrap = function() end,
    }
end

local function makeGraphics()
    local calls = {prints = {}, draws = {}, rects = {}}
    local currentFont = {size = 22, getWidth = function(_, text)
        return (text and #text or 0) * 11 end, getHeight = function() return 22 end}
    local graphics = {}
    function graphics.getWidth() return 2560 end
    function graphics.getHeight() return 1440 end
    function graphics.getDimensions() return 2560, 1440 end
    function graphics.setColor(r, g, b, a)
        calls.lastColor = {r, g, b, a}
    end
    function graphics.getColor() return 1, 1, 1, 1 end
    function graphics.push() end
    function graphics.pop() end
    function graphics.origin() end
    function graphics.translate() end
    function graphics.scale() end
    function graphics.clear() end
    function graphics.setScissor() end
    function graphics.setLineWidth() end
    function graphics.line() end
    function graphics.ellipse() end
    function graphics.newFont(_, size)
        return {size = size, getWidth = function(_, text)
            return (text and #text or 0) * 11 end, getHeight = function() return size end}
    end
    function graphics.setFont(font) currentFont = font end
    function graphics.getFont() return currentFont end
    graphics.newImage = imageFor
    function graphics.newQuad() return {} end
    function graphics.draw(image, a, b, c, d, e, f)
        local x, y = type(a) == "table" and b or a, type(a) == "table" and c or b
        calls.draws[#calls.draws + 1] = {image = image, x = x, y = y}
    end
    function graphics.rectangle(mode, x, y, w, h)
        calls.rects[#calls.rects + 1] = {mode = mode, x = x, y = y, w = w, h = h}
    end
    function graphics.print(text, x, y)
        calls.prints[#calls.prints + 1] = {text = text, x = x, y = y, size = currentFont.size}
    end
    function graphics.printf(text, x, y)
        calls.prints[#calls.prints + 1] = {text = text, x = x, y = y, size = currentFont.size}
    end
    return graphics, calls
end

local function makeWorld()
    local inventory = {gridCols = Layout.BAG.cols, gridRows = Layout.BAG.rows,
        slots = {}, items = {}, nextKey = 1}
    for row = 1, inventory.gridRows do inventory.slots[row] = {} end
    local components = {
        Player = {level = 1},
        Position = {x = 1, y = 1},
        Inventory = inventory,
        Equipment = {slots = {}},
        Stats = {current = {hp = 100, energy = 50}, max = {hp = 100, energy = 50},
            computed = {}, base = {}},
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
    return world, inventory
end

local function printed(calls, needle)
    for _, call in ipairs(calls.prints) do
        if type(call.text) == "string" and call.text:find(needle, 1, true) then return true end
    end
    return false
end

local function drawnImage(calls, path)
    for _, call in ipairs(calls.draws) do
        if type(call.image) == "table" and call.image.path == path then return true end
    end
    return false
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

return function(register)
    register("merchant overlay draws the warehouse, backpack, price card and drag ghost", function()
        withLove(function(_, calls)
            local world, inventory = makeWorld()
            local story = {gold = 200, merchantStocks = {}}
            local game = {story = story, world = world, playStoryCue = function() end}
            local session = assert(ShopUI.open(game, "blacksmith"))
            assert(session and game.shopSession == session)
            local source = Layout.shopCell(1, 1)
            local target = Layout.bagCell(4, 4)
            assert(ShopUI.handleMousePress(source.x + 20, source.y + 20, 1, game))
            assert(ShopUI.handleMouseMoved(target.x + 20, target.y + 20, game))
            assert(ShopUI.draw(game))
            assert(printed(calls, "铁匠铺 · 仓库"))
            assert(printed(calls, "你的行囊"))
            assert(printed(calls, "售价"))
            assert(printed(calls, "110 G"))
            assert(printed(calls, "拖拽左侧货物"))
            assert(drawnImage(calls, "assets/icons/item_equipment_chainmail.png"),
                "shop item icon should draw from the real icon registry")

            assert(ShopUI.handleMouseRelease(target.x + 20, target.y + 20, 1, game))
            assert(story.gold == 90)
            assert(inventory.items[inventory.slots[4][4]].itemId == "equipment_chainmail")
            assert(ShopUI.draw(game))
            assert(printed(calls, "购得") and printed(calls, "锁子甲"))
            assert(printed(calls, "金币 90 G"))
        end)
    end)

    register("merchant overlay supports keyboard purchase, failure feedback and exits", function()
        withLove(function(_, calls)
            local world, inventory = makeWorld()
            local story = {gold = 0, merchantStocks = {}}
            local game = {story = story, world = world, playStoryCue = function() end}
            assert(ShopUI.open(game, "weapons"))
            local source = Layout.shopCell(1, 1)
            local target = Layout.bagCell(3, 3)
            assert(ShopUI.handleMousePress(source.x + 20, source.y + 20, 1, game))
            assert(ShopUI.handleMouseMoved(target.x + 20, target.y + 20, game))
            assert(not ShopUI.handleMouseRelease(target.x + 20, target.y + 20, 1, game))
            assert(game.shopSession.message == "金币不足")
            MerchantStock.ensure(story, "weapons")
            assert(MerchantStock.remainingCount(story, "weapons") == 2,
                "a failed drag must leave the warehouse intact")
            assert(not inventory.items[1], "failed purchase must not touch the backpack")

            story.gold = 100
            assert(ShopUI.handleKey("right", game))
            assert(ShopUI.handleKey("right", game))
            assert(game.shopSession.cursorCol == 3)
            assert(ShopUI.handleKey("return", game))
            assert(story.gold == 10 and game.shopSession.message:find("购得", 1, true))
            assert(ShopUI.draw(game))
            assert(printed(calls, "长弓") and printed(calls, "90 G"))
            assert(MerchantStock.remainingCount(story, "weapons") == 1)

            local leave = Layout.SHOP.leave
            assert(ShopUI.handleMousePress(leave.x + 20, leave.y + 20, 1, game))
            assert(game.shopSession == nil, "the visible leave button closes the shop")
        end)
    end)

    register("merchant overlay shift-click buys goods and sells backpack items", function()
        withLove(function(_, calls)
            local world, inventory = makeWorld()
            local story = {gold = 100, merchantStocks = {}}
            local game = {story = story, world = world, playStoryCue = function() end}
            assert(ShopUI.open(game, "village_smith"))
            local session = game.shopSession
            local source = Layout.shopCell(1, 1)
            assert(ShopUI.handleMousePress(source.x + 20, source.y + 20, 1, game, true))
            assert(session.drag == nil, "quick buy must not start a drag")
            assert(story.gold == 65)
            assert(MerchantStock.remainingCount(story, "village_smith") == 3)
            assert(session.message and session.message:find("购得", 1, true)
                and session.message:find("-35 G", 1, true))
            local key = inventory.slots[1][1]
            assert(key and inventory.items[key].itemId == "weapon_shortsword")

            local target = Layout.bagCell(1, 1)
            assert(ShopUI.handleMouseMoved(target.x + 20, target.y + 20, game))
            assert(ShopUI.draw(game))
            assert(printed(calls, "回收价"))
            assert(printed(calls, "17 G"))
            assert(printed(calls, "Shift + 左键"))

            assert(ShopUI.handleMousePress(target.x + 20, target.y + 20, 1, game, true))
            assert(story.gold == 82, "quick sell pays half the base price")
            assert(inventory.slots[1][1] == nil and next(inventory.items) == nil)
            assert(session.message and session.message:find("售出", 1, true)
                and session.message:find("+17 G", 1, true))
            assert(MerchantStock.remainingCount(story, "village_smith") == 4,
                "the sold item is placed back into the warehouse")
            assert(ShopUI.handleMousePress(target.x + 20, target.y + 20, 1, game, true) == false,
                "shift-clicking an empty bag cell does nothing")
        end)
    end)
end
