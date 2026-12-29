-- Merchant warehouse overlay: a backpack-shaped shop grid on the left, the
-- player's real bag on the right, drag-to-buy between them, and
-- Shift+left-click shortcuts for quick buy/sell. All fixed screen rectangles
-- live in src/ui/layout_2k.lua.
local Skin = require("src.ui.skin")
local Layout = require("src.ui.layout_2k")
local Names = require("src.ui.names")
local ItemDef = require("src.data.definitions.item")
local InventoryUI = require("src.systems.inventory_ui")
local MerchantStock = require("src.story.merchant_stock")
local Images = require("src.ui.story_images")

local ShopUI = {}
local PAL = Skin.PAL
local floor = math.floor

local function playerInventory(world)
    if not world or type(world.query) ~= "function" then return nil, nil end
    local ok, players = pcall(world.query, world, {"Player", "Inventory"})
    if not ok or type(players) ~= "table" or not players[1] then return nil, nil end
    local entry = players[1]
    local entityId = entry.id or entry.entityId
    local inv = world.getComponent and entityId
        and world:getComponent(entityId, "Inventory") or nil
    if not inv then inv = entry.components and entry.components.Inventory end
    return inv, entityId
end

local function firstStockCell(warehouse)
    if not warehouse then return 1, 1 end
    for row = 1, Layout.SHOP.rows do
        for col = 1, Layout.SHOP.cols do
            local key = warehouse.slots[row] and warehouse.slots[row][col]
            if key then
                local item = warehouse.items[key]
                return item and item.row or row, item and item.col or col
            end
        end
    end
    return 1, 1
end

local function setMessage(session, text, kind)
    session.message = text
    session.messageKind = kind or "info"
end

local function buyItem(game, session, key, row, col)
    local inv = playerInventory(game.world)
    local ok, reason, result = MerchantStock.buy(
        game.story, session.shopId, inv, key, row, col)
    if ok then
        setMessage(session, string.format("购得 %s（-%d G）",
            Names.item(result.itemId), result.price), "good")
        if game.playStoryCue then game:playStoryCue("reward") end
    else
        setMessage(session, reason or "无法购买。", "error")
    end
    return ok, result
end

local function sellItem(game, session, key)
    local inv = playerInventory(game.world)
    local ok, reason, result = MerchantStock.sell(game.story, session.shopId, inv, key)
    if ok then
        setMessage(session, string.format("售出 %s（+%d G）",
            Names.item(result.itemId), result.price), "good")
        if game.playStoryCue then game:playStoryCue("reward") end
    else
        setMessage(session, reason or "无法出售。", "error")
    end
    return ok, result
end

function ShopUI.open(game, shopId)
    local shop = MerchantStock.SHOPS[shopId]
    if not game or not game.story or not shop then return nil end
    local warehouse = MerchantStock.ensure(game.story, shopId)
    if not warehouse then return nil end
    local cursorRow, cursorCol = firstStockCell(warehouse)
    local session = {
        shopId = shopId,
        def = shop,
        warehouse = warehouse,
        cursorRow = cursorRow,
        cursorCol = cursorCol,
        mx = nil, my = nil,
        onShopGrid = false,
        onBagGrid = false,
        bagRow = nil, bagCol = nil,
        drag = nil,
        message = nil,
        messageKind = "info",
    }
    game.shopSession = session
    return session
end

function ShopUI.close(game)
    if game then game.shopSession = nil end
    return true
end

function ShopUI.isOpen(game)
    return game ~= nil and game.shopSession ~= nil
end

function ShopUI.itemAt(session, row, col)
    if not session then return nil end
    return MerchantStock.itemAt(session.warehouse, row, col)
end

local function cellFromPoint(origin, rows, cols, x, y)
    local stride = Layout.CELL + Layout.CELL_GAP
    local width = cols * Layout.CELL + (cols - 1) * Layout.CELL_GAP
    local height = rows * Layout.CELL + (rows - 1) * Layout.CELL_GAP
    if not x or not y or x < origin.x or y < origin.y
        or x >= origin.x + width or y >= origin.y + height then
        return nil
    end
    local col = math.max(1, math.min(cols, floor((x - origin.x) / stride) + 1))
    local row = math.max(1, math.min(rows, floor((y - origin.y) / stride) + 1))
    return row, col
end

function ShopUI.shopCellAt(x, y)
    return cellFromPoint(Layout.SHOP.gridOrigin, Layout.SHOP.rows, Layout.SHOP.cols, x, y)
end

function ShopUI.bagCellAt(x, y)
    return cellFromPoint(Layout.BAG.gridOrigin, Layout.BAG.rows, Layout.BAG.cols, x, y)
end

local function footprintBox(item, def, cellFn)
    local first = cellFn(item.row, item.col)
    local last = cellFn(item.row + def.gridHeight - 1, item.col + def.gridWidth - 1)
    return {
        x = first.x, y = first.y,
        w = last.x + last.w - first.x,
        h = last.y + last.h - first.y,
    }
end

function ShopUI._dragTarget(session, x, y, inv)
    if not session or not session.drag then return nil end
    local cellRow, cellCol = ShopUI.bagCellAt(x, y)
    if not cellRow then return nil end
    local def = ItemDef.builtin[session.drag.item.itemId]
    if not def then return nil end
    inv = inv or session._inventory
    local row = cellRow - session.drag.offsetRow
    local col = cellCol - session.drag.offsetCol
    if inv then
        row, col = MerchantStock.clampTarget(inv, row, col, def.gridWidth, def.gridHeight)
    end
    if not row or not col then return nil end
    return row, col, def
end

function ShopUI._targetValid(session, story, inv, row, col)
    if not session or not session.drag or not inv then return false, "背包不可用" end
    return MerchantStock.validate(story, session.shopId, inv, session.drag.key, row, col)
end

function ShopUI.handleMouseMoved(x, y, game)
    local session = game and game.shopSession
    if not session or type(x) ~= "number" or type(y) ~= "number" then return false end
    session.mx, session.my = x, y
    session._inventory = playerInventory(game.world)
    local row, col = ShopUI.shopCellAt(x, y)
    local bagRow, bagCol = ShopUI.bagCellAt(x, y)
    session.onShopGrid = row ~= nil
    session.onBagGrid = bagRow ~= nil
    session.bagRow, session.bagCol = bagRow, bagCol
    if row and not session.drag then
        session.cursorRow, session.cursorCol = row, col
    end
    return true
end

function ShopUI.handleMousePress(x, y, button, game, shiftDown)
    local session = game and game.shopSession
    if not session then return false end
    session.mx, session.my = x, y
    session._inventory = playerInventory(game.world)
    if button == 2 then
        if session.drag then
            session.drag = nil
            setMessage(session, "已取消拖拽。", "info")
        else
            ShopUI.close(game)
        end
        return true
    end
    if button ~= 1 then return false end
    if Layout.inside(Layout.SHOP.leave, x, y) then
        ShopUI.close(game)
        return true
    end
    local cellRow, cellCol = ShopUI.shopCellAt(x, y)
    local bagRow, bagCol = ShopUI.bagCellAt(x, y)
    session.onShopGrid = cellRow ~= nil
    session.onBagGrid = bagRow ~= nil
    session.bagRow, session.bagCol = bagRow, bagCol
    if shiftDown then
        if cellRow then
            local key, item = ShopUI.itemAt(session, cellRow, cellCol)
            if not key or not item then return false end
            buyItem(game, session, key)
            return true
        end
        if bagRow then
            local inv = session._inventory
            local key = inv and inv.slots and inv.slots[bagRow]
                and inv.slots[bagRow][bagCol]
            if not key then return false end
            sellItem(game, session, key)
            return true
        end
        return false
    end
    if cellRow then
        local key, item = ShopUI.itemAt(session, cellRow, cellCol)
        if key and item then
            local def = ItemDef.builtin[item.itemId]
            if def then
                session.drag = {
                    key = key, item = item, def = def,
                    offsetRow = cellRow - item.row,
                    offsetCol = cellCol - item.col,
                }
                session.cursorRow, session.cursorCol = item.row, item.col
                setMessage(session, nil, "info")
                return true
            end
        end
    end
    return false
end

function ShopUI.handleMouseRelease(x, y, button, game)
    local session = game and game.shopSession
    if not session or not session.drag or button ~= 1 then return false end
    session.mx, session.my = x, y
    local inv = playerInventory(game.world)
    session._inventory = inv
    local row, col = ShopUI._dragTarget(session, x, y, inv)
    local drag = session.drag
    session.drag = nil
    if not row or not inv then return false end
    local ok = buyItem(game, session, drag.key, row, col)
    return ok
end

local function moveCursor(session, rowDelta, colDelta)
    session.cursorRow = math.max(1, math.min(Layout.SHOP.rows,
        session.cursorRow + rowDelta))
    session.cursorCol = math.max(1, math.min(Layout.SHOP.cols,
        session.cursorCol + colDelta))
end

function ShopUI.handleKey(key, game)
    local session = game and game.shopSession
    if not session then return false end
    if key == "escape" or key == "backspace" then
        if session.drag then
            session.drag = nil
            setMessage(session, "已取消拖拽。", "info")
        else
            ShopUI.close(game)
        end
        return true
    end
    if session.drag then return true end
    if key == "up" or key == "w" then
        moveCursor(session, -1, 0)
        return true
    elseif key == "down" or key == "s" then
        moveCursor(session, 1, 0)
        return true
    elseif key == "left" or key == "a" then
        moveCursor(session, 0, -1)
        return true
    elseif key == "right" or key == "d" then
        moveCursor(session, 0, 1)
        return true
    elseif key == "return" or key == "enter" or key == "space" then
        local stockKey, item = ShopUI.itemAt(session, session.cursorRow, session.cursorCol)
        if not stockKey or not item then
            setMessage(session, "这里没有商品。", "info")
            return true
        end
        buyItem(game, session, stockKey)
        return true
    end
    return false
end

local function drawText(g, value, x, y, width, size, color, align, shadow)
    Skin.text(g, value, x, y, width, size, color or PAL.text, align, shadow)
end

local function drawParagraph(g, value, x, y, width, size, color, gap)
    local rows = Skin.wrap(value, width, size) or {value}
    for index, line in ipairs(rows) do
        drawText(g, line, x, y + (index - 1) * (size + gap), width, size, color)
    end
    return #rows * (size + gap)
end

local function drawGridCells(rows, cols, cellFn, useBag)
    for row = 1, rows do
        for col = 1, cols do
            local cell = useBag and Layout.bagCell(row, col) or Layout.shopCell(row, col)
            Skin.drawCell(cell.x, cell.y, cell.w)
        end
    end
end

-- Kept local so price labels and the details card share the same graphics
-- passed to Skin.text; assigned per draw call below.
local shopUIDraw = nil

local function drawGridItems(world, container, cellFn, opts)
    opts = opts or {}
    local seen = {}
    if not container then return end
    for row = 1, (opts.rows or 8) do
        for col = 1, (opts.cols or 10) do
            local key = container.slots[row] and container.slots[row][col]
            local item = key and container.items[key]
            local def = item and ItemDef.builtin[item.itemId]
            if def and key ~= opts.skipKey and not seen[key] then
                seen[key] = true
                local box = footprintBox(item, def, cellFn)
                if def.gridWidth > 1 or def.gridHeight > 1 then
                    Skin.drawCell(box.x, box.y, box.w, box.h)
                end
                InventoryUI.drawRaritySurface(box.x, box.y, box.w, box.h, def)
                InventoryUI.drawItemIcon(world, def,
                    box.x + (box.w - 64) / 2, box.y + (box.h - 64) / 2, 64)
                if opts.price and item.price then
                    drawText(shopUIDraw, tostring(item.price) .. " G",
                        box.x + 4, box.y + box.h - 28, box.w - 10, 18,
                        PAL.brassHi, "right", true)
                end
            end
        end
    end
end

-- Kept local so price labels and the details card share the same graphics
-- passed to Skin.text; assigned per draw call below.
local function drawMerchantPortrait(g, session)
    local scale = 6
    local cx, top = 1294, 116
    local ok, image = pcall(Images.get, session.def.art)
    if ok and image and type(image.getDimensions) == "function" then
        local width, height = image:getDimensions()
        local drawW, drawH = width * scale, height * scale
        g.setColor(1, 1, 1, 1)
        g.draw(image, floor(cx - drawW / 2), floor(top + (192 - drawH) / 2),
            0, scale, scale)
        g.setColor(1, 1, 1, 1)
        return
    end
    Skin.drawSoftPlate(cx - 96, top, 192, 192, 0.82)
    drawText(g, session.def.merchantName, cx - 90, top + 68, 180, 34, PAL.brassHi, "center")
end

local function drawCenter(g, game, session, world)
    local story = game.story
    local info = Layout.SHOP.info
    drawMerchantPortrait(g, session)

    drawText(g, session.def.merchantName, info.x, 326, info.w, 40, PAL.brassHi, "center", true)
    drawText(g, session.def.title, info.x, 382, info.w, 24, PAL.textDim, "center")

    -- Greeting card.
    Skin.drawSoftPlate(info.x + 18, 428, info.w - 36, 154, 0.56)
    drawParagraph(g, session.def.greeting, info.x + 44, 452, info.w - 88, 26, PAL.text, 8)

    local item, side = nil, nil
    if session.drag then
        item, side = session.drag.item, "drag"
    else
        local key, selected = ShopUI.itemAt(session, session.cursorRow, session.cursorCol)
        local inv = playerInventory(world)
        if session.onBagGrid and not session.onShopGrid and inv then
            local bagKey = inv.slots[session.bagRow] and inv.slots[session.bagRow][session.bagCol]
            local bagItem = bagKey and inv.items[bagKey]
            if bagItem then item, side = bagItem, "bag" end
        elseif key and selected then
            item, side = selected, "shop"
        end
    end

    -- Item detail / instructions card.
    local cardX, cardY, cardW, cardH = info.x + 18, 606, info.w - 36, 430
    Skin.drawSoftPlate(cardX, cardY, cardW, cardH, 0.62)
    if item then
        local def = ItemDef.builtin[item.itemId]
        if def then
            InventoryUI.drawItemIcon(world, def, cardX + 28, cardY + 28, 96)
            drawText(g, Names.item(item.itemId), cardX + 146, cardY + 28, cardW - 170, 30,
                PAL.text, "left", true)
            local rarity = Names.RARITY[def.rarity] or "物品"
            drawText(g, string.format("%s　%d × %d", rarity, def.gridWidth, def.gridHeight),
                cardX + 146, cardY + 70, cardW - 170, 21, PAL.brassHi)
            local infoText = Names.itemInfo(def)
            drawParagraph(g, infoText, cardX + 146, cardY + 108, cardW - 172, 22, PAL.text, 6)
            local infoHeight = #(Skin.wrap(infoText, cardW - 172, 22) or {1}) * 28
            drawParagraph(g, Names.ITEM_DESC[def.id] or "", cardX + 28, cardY + 164 + infoHeight,
                cardW - 56, 21, PAL.textDim, 6)
            local priceY = cardY + cardH - 64
            local priceLabel, priceValue, priceColor, hint
            if side == "bag" then
                local sellPrice = MerchantStock.sellPrice(item.itemId)
                priceLabel = "回收价"
                if sellPrice > 0 then
                    priceValue = tostring(sellPrice) .. " G"
                    priceColor = PAL.brassHi
                    hint = "Shift + 左键点击背包物品快速出售"
                else
                    priceValue = def.type == "quest" and "不可出售" or "不能出售"
                    priceColor = PAL.danger
                    hint = def.type == "quest" and "任务物品不能出售"
                        or "商店不收这件物品"
                end
            else
                priceLabel = "售价"
                priceValue = tostring(item.price or 0) .. " G"
                priceColor = (story.gold or 0) >= (item.price or 0) and PAL.brassHi or PAL.danger
                hint = session.drag
                    and "松开鼠标放在右侧背包空格即可购买"
                    or "按住左键拖到右侧背包空格购买，Shift+左键快速购买，或按 Enter 买入"
            end
            drawText(g, priceLabel, cardX + 32, priceY, 100, 23, PAL.textDim)
            drawText(g, priceValue, cardX + 130, priceY, cardW - 168, 28,
                priceColor, "right", true)
            drawText(g, hint, cardX + 32, cardY + cardH - 112, cardW - 64, 21, PAL.textDim)
        end
    else
        drawText(g, "商店仓库", cardX + 32, cardY + 28, cardW - 64, 30, PAL.brassHi)
        local lines = {
            "把货架上的物品拖进右侧背包空格即可购买。",
            "Shift+左键商品快速购买；Shift+左键行囊物品快速出售。",
            "方向键/WASD 选择，Enter 买入到最近的空格；Esc 或下方按钮离开。",
        }
        for index, line in ipairs(lines) do
            drawParagraph(g, line, cardX + 32, cardY + 96 + (index - 1) * 108,
                cardW - 64, 24, PAL.text, 8)
        end
    end

    local gold = story.gold or 0
    drawText(g, string.format("你的金币  %d G", gold),
        info.x, 1070, info.w, 34, PAL.brassHi, "center", true)
    if session.message then
        local color = session.messageKind == "error" and PAL.danger
            or session.messageKind == "good" and PAL.good or PAL.text
        drawText(g, session.message, info.x, 1132, info.w, 26, color, "center", true)
    else
        drawText(g, "拖拽左侧货物到右侧行囊完成购买 · Shift+左键快速买卖",
            info.x, 1132, info.w, 21, PAL.textDim, "center")
    end

    local leave = Layout.SHOP.leave
    local hover = session.mx and session.my
        and Layout.inside(leave, session.mx, session.my)
    Skin.drawSoftPlate(leave.x, leave.y, leave.w, leave.h, hover and 0.92 or 0.66)
    if hover then
        Skin.drawFocusRing(leave.x, leave.y, leave.w, "hover", leave.h)
    end
    drawText(g, "Esc　离开商店", leave.x, leave.y + 24, leave.w, 28,
        hover and PAL.focus or PAL.text, "center", true)
end

function ShopUI.draw(game)
    local g = love and love.graphics
    if not g or not game or not game.shopSession then return false end
    local session = game.shopSession
    local story = game.story
    local world = game.world
    local inv = playerInventory(world)
    session._inventory = inv
    shopUIDraw = g

    g.setColor(0.02, 0.025, 0.04, 0.88)
    g.rectangle("fill", 0, 0, Layout.W, Layout.H)
    g.setColor(1, 1, 1, 1)

    -- Left dock: merchant warehouse.
    Skin.drawBinding(Layout.SHOP.dock, session.def.title .. " · 仓库",
        string.format("金币 %d G", story.gold or 0))
    drawGridCells(Layout.SHOP.rows, Layout.SHOP.cols, Layout.shopCell, false)
    drawGridItems(world, session.warehouse, Layout.shopCell, {
        rows = Layout.SHOP.rows, cols = Layout.SHOP.cols,
        skipKey = session.drag and session.drag.key or nil,
        price = true,
    })
    if Layout.inside(Layout.SHOP.grid, session.mx or -1, session.my or -1) and not session.drag then
        local key, item = ShopUI.itemAt(session, session.cursorRow, session.cursorCol)
        if key and item then
            local def = ItemDef.builtin[item.itemId]
            local box = def and footprintBox(item, def, Layout.shopCell)
            if box then
                Skin.drawFocusRing(box.x, box.y, box.w, "hover", box.h)
            end
        end
    elseif not session.drag then
        local key, item = ShopUI.itemAt(session, session.cursorRow, session.cursorCol)
        local def = item and ItemDef.builtin[item.itemId]
        local box = def and footprintBox(item, def, Layout.shopCell)
        if box then
            Skin.drawFocusRing(box.x, box.y, box.w, "cursor", box.h)
        else
            local cell = Layout.shopCell(session.cursorRow, session.cursorCol)
            Skin.drawFocusRing(cell.x, cell.y, cell.w, "cursor", cell.h)
        end
    end

    -- Right dock: the player's backpack cells.
    local used = 0
    for _, slotRow in pairs(inv and inv.slots or {}) do
        for _, key in pairs(slotRow) do
            if key then used = used + 1 end
        end
    end
    Skin.drawBinding(Layout.DOCK, "你的行囊",
        string.format("背包占用　%d / %d", used,
            Layout.BAG.cols * Layout.BAG.rows))
    drawGridCells(Layout.BAG.rows, Layout.BAG.cols, Layout.bagCell, true)
    drawGridItems(world, inv, Layout.bagCell, {
        rows = Layout.BAG.rows, cols = Layout.BAG.cols,
    })
    if not session.drag and session.onBagGrid and inv then
        local slotRow = inv.slots[session.bagRow]
        local bagKey = slotRow and slotRow[session.bagCol]
        local bagItem = bagKey and inv.items[bagKey]
        local def = bagItem and ItemDef.builtin[bagItem.itemId]
        if def then
            local box = footprintBox(bagItem, def, Layout.bagCell)
            Skin.drawFocusRing(box.x, box.y, box.w, "hover", box.h)
        end
    end

    -- Drop preview while dragging from the warehouse.
    if session.drag and session.mx and session.my then
        local row, col, def = ShopUI._dragTarget(session, session.mx, session.my)
        if row and def and inv then
            local ok = ShopUI._targetValid(session, story, inv, row, col)
            local first = Layout.bagCell(row, col)
            local last = Layout.bagCell(row + def.gridHeight - 1, col + def.gridWidth - 1)
            local box = {
                x = first.x, y = first.y,
                w = last.x + last.w - first.x,
                h = last.y + last.h - first.y,
            }
            g.setColor(ok and 0.35 or 0.9, ok and 0.85 or 0.28, ok and 0.48 or 0.24,
                ok and 0.18 or 0.22)
            g.rectangle("fill", box.x, box.y, box.w, box.h)
            g.setColor(ok and 0.45 or 0.95, ok and 0.9 or 0.3, ok and 0.55 or 0.25, 0.9)
            g.setLineWidth(3)
            g.rectangle("line", box.x, box.y, box.w, box.h)
            g.setLineWidth(1)
        end
    end

    drawCenter(g, game, session, world)

    -- Floating drag ghost.
    if session.drag and session.mx and session.my then
        local def = ItemDef.builtin[session.drag.item.itemId]
        if def then
            local size = 72
            local x = math.max(0, math.min(Layout.W - size, session.mx - size / 2))
            local y = math.max(0, math.min(Layout.H - size, session.my - size / 2))
            g.setColor(1, 1, 1, 1)
            InventoryUI.drawItemIcon(world, def, x, y, size)
            drawText(g, tostring(session.drag.item.price) .. " G",
                x - 12, y + size - 4, size + 24, 20, PAL.brassHi, "center", true)
        end
    end
    g.setColor(1, 1, 1, 1)
    return true
end

return ShopUI
