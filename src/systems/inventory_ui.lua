local ItemDef = require("src.data.definitions.item")
local Skin = require("src.ui.skin")
local Layout = require("src.ui.layout_2k")
local Names = require("src.ui.names")
local Viewport = require("src.ui.viewport")

local GRID_COLS = Layout.BAG.cols
local GRID_ROWS = Layout.BAG.rows
local ICON_ART = Layout.ICON_ART

local InventoryUI = {
    cursorKind = "bag_cell",
    cursorRow = 1,
    cursorCol = 1,
    heldItemKey = nil,
    heldItemId = nil,
}

local function getItemSprite(world, path)
    if type(path) ~= "string" or path == "" or not world
        or type(world.getSystem) ~= "function" then
        return nil
    end
    local renderSystem = world:getSystem("RenderSystem")
    if renderSystem and type(renderSystem.getSprite) == "function" then
        return renderSystem:getSprite(path)
    end
    return nil
end

-- Item icons are 32x32 art drawn at exactly 2x (64 px) inside a 72 px well,
-- so the art keeps its native pixels and never touches the rim.
local function drawItemIcon(world, itemDef, x, y, size)
    if not itemDef then return false end
    local image = getItemSprite(world, itemDef.icon)
    if not image or type(image.getDimensions) ~= "function" then
        image = getItemSprite(world, itemDef.legacySprite)
    end
    if not image or type(image.getDimensions) ~= "function" then
        Skin.text(love.graphics, "?", x, y + 18, size, 28, Skin.PAL.brassHi, "center")
        return false
    end
    local ok, imageWidth, imageHeight = pcall(image.getDimensions, image)
    if not ok or type(imageWidth) ~= "number" or type(imageHeight) ~= "number"
        or imageWidth <= 0 or imageHeight <= 0 or size <= 0 then
        return false
    end
    local scale = math.min(size / imageWidth, size / imageHeight)
    scale = math.max(1, math.floor(scale + 0.001))
    local drawWidth, drawHeight = imageWidth * scale, imageHeight * scale
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, x + (size - drawWidth) / 2,
        y + (size - drawHeight) / 2, 0, scale, scale)
    return true
end

local RARITY_STYLES = {
    common = {color = {0.62, 0.64, 0.58}, fillAlpha = 0.14, edgeAlpha = 0.42},
    uncommon = {color = {0.80, 0.66, 0.30}, fillAlpha = 0.26, edgeAlpha = 0.72},
    rare = {color = {0.40, 0.58, 0.88}, fillAlpha = 0.30, edgeAlpha = 0.80},
}

local DEFAULT_RARITY_STYLE = {
    color = {0.58, 0.60, 0.55},
    fillAlpha = 0.14,
    edgeAlpha = 0.40,
}

local function rarityStyle(itemDef)
    local rarity = type(itemDef) == "table" and itemDef.rarity or itemDef
    return RARITY_STYLES[rarity] or DEFAULT_RARITY_STYLE
end

function InventoryUI.getRarityStyle(itemDef)
    return rarityStyle(itemDef)
end

local EQUIP_SLOTS = {"main_hand", "off_hand", "armor", "helmet"}

-- ---------------------------------------------------------------- layout
-- The backpack is a fixed right-dock panel. Every rectangle comes from
-- src/ui/layout_2k.lua; there is no adaptive profile and no centring.
local function getLayoutBounds(width, height)
    local dock = Layout.DOCK
    local bag = Layout.BAG
    local slotSize = Layout.CELL
    local slotGap = Layout.CELL_GAP
    local grid = {x = bag.gridOrigin.x, y = bag.gridOrigin.y,
        w = bag.grid.w, h = bag.grid.h, width = bag.grid.w, height = bag.grid.h}
    local equipmentSlots = {}
    local equipmentLabels = {}
    for _, slotId in ipairs(EQUIP_SLOTS) do
        local socket = Layout.equipSocket(slotId)
        equipmentSlots[slotId] = {x = socket.x, y = socket.y, w = socket.w, h = socket.h,
            width = socket.w, height = socket.h}
        equipmentLabels[slotId] = {x = socket.x, y = socket.y + socket.h + 6,
            w = socket.w, h = 28, width = socket.w, height = 28}
    end
    return {
        scale = Layout.UI_ART,
        profile = "2k",
        x = dock.x,
        y = dock.y,
        width = dock.w,
        height = dock.h,
        gridPanel = {x = dock.x, y = dock.y, w = dock.w, h = dock.h,
            width = dock.w, height = dock.h},
        grid = grid,
        slotSize = slotSize,
        slotGap = slotGap,
        iconSize = ICON_ART * Layout.UI_ART,
        titleBand = {x = dock.x + Layout.DOCK_PAD, y = dock.y + Layout.DOCK_PAD,
            w = dock.w - Layout.DOCK_PAD * 2, h = Layout.DOCK_TITLE_H - 8,
            width = dock.w - Layout.DOCK_PAD * 2, height = Layout.DOCK_TITLE_H - 8},
        footer = {x = bag.footer.x, y = bag.footer.y, w = bag.footer.w, h = bag.footer.h,
            width = bag.footer.w, height = bag.footer.h},
        equipment = {x = bag.socket0.x, y = bag.socket0.y, w = bag.socket0.w, h = bag.socket0.h,
            width = bag.socket0.w, height = bag.socket0.h},
        equipmentTitleBand = {x = bag.socket0.x, y = bag.socket0.y - 40,
            w = bag.socket0.w, h = 28, width = bag.socket0.w, height = 28},
        equipmentSlots = equipmentSlots,
        equipmentLabels = equipmentLabels,
        portrait = bag.portrait,
        summaryHeader = bag.summaryHeader,
        summaryRow0 = bag.summaryRow0,
    }
end

function InventoryUI.getLayoutBounds(width, height)
    return getLayoutBounds(width, height)
end

-- The last input owns a single focus. Remember the grid position while over
-- a socket or outside the grid, but never act on it until navigation resumes.
local function focusMouse(self, x, y)
    local kind, a, b = Layout.hitTest(x, y, "bag")
    self.mouseX, self.mouseY = x, y
    self.mouseFocus = true
    self.pointerSeeded = true
    self.cursorKind = kind
    self.cursorSlot = kind == "equip_socket" and a or nil
    if kind == "bag_cell" then self.cursorRow, self.cursorCol = a, b end
end

function InventoryUI:handleMouseMoved(x, y)
    if type(x) ~= "number" or type(y) ~= "number" then
        if self.mouseX ~= nil or self.mouseY ~= nil or self.mouseFocus then
            self:clearMouseFocus()
        end
        return
    end
    if x ~= self.mouseX or y ~= self.mouseY then focusMouse(self, x, y) end
end

function InventoryUI:clearMouseFocus()
    self.mouseX, self.mouseY = nil, nil
    self.mouseFocus = false
    self.cursorKind, self.cursorSlot = nil, nil
    self.pointerSeeded = true
end

-- The pointer may already be over the bag when it opens, even before the
-- first frame. Otherwise start with the usual first-cell keyboard cursor.
local function seedPointer(self)
    if self.pointerSeeded or not (love and love.mouse and love.mouse.getPosition) then return end
    local mouseX, mouseY = love.mouse.getPosition()
    local x, y = Viewport.mouseToLogical(mouseX, mouseY, love.graphics)
    self.pointerSeeded = true
    if not x then
        self.mouseX, self.mouseY = nil, nil
        self.mouseFocus = false
    elseif Layout.inside(Layout.DOCK, x, y) then
        focusMouse(self, x, y)
    else
        self.mouseX, self.mouseY = x, y
        self.mouseFocus = false
    end
end

local function selectedKey(self, inv)
    if self.cursorKind ~= "bag_cell" then return nil end
    local row = inv.slots[self.cursorRow]
    return row and row[self.cursorCol]
end

--- Drawing helpers

local function drawText(...)
    Skin.text(love.graphics, ...)
end

local function drawRaritySurface(x, y, width, height, itemDef)
    local style = rarityStyle(itemDef)
    Skin.drawRarityTint(x + 6, y + 6, width - 12, height - 12, style.color,
        style.fillAlpha, style.edgeAlpha, 2)
end

function InventoryUI:draw(world)
    if not world then return false end
    local graphics = love and love.graphics
    if not graphics then return false end
    local layout = getLayoutBounds()
    local playerId = self:getPlayerId(world)
    if not playerId then return false end
    local inventory = world:getComponent(playerId, "Inventory")
    local equip = world:getComponent(playerId, "Equipment")
    if not inventory then return false end
    seedPointer(self)
    local dock = Layout.DOCK
    Skin.drawPanel(dock.x, dock.y, dock.w, dock.h)
    local ix, iy, iw = Skin.getPanelInterior(dock.x, dock.y, dock.w, dock.h)
    Skin.drawArt("engraving", ix, iy)
    graphics.setColor(Skin.PAL.brass[1], Skin.PAL.brass[2], Skin.PAL.brass[3], 1)
    graphics.rectangle("fill", ix, iy + Layout.DOCK_TITLE_H - 8, iw, 2)
    drawText("行囊与装备", ix + 16, iy + 12, 300, 30, Skin.PAL.text, "left")
    local used = 0
    for _, row in pairs(inventory.slots) do
        for _, key in pairs(row) do
            if key then used = used + 1 end
        end
    end
    drawText(string.format("背包占用　%d / %d", used, GRID_COLS * GRID_ROWS),
        ix + 16, iy + 16, iw - 32, 22, Skin.PAL.brassHi, "right")
    self:_drawEquipment(layout, inventory, equip, world)
    self:_drawGrid(layout, inventory, world)
    self:_drawSummary(layout, Names.combatStats(world, playerId))
    self:_drawCursor(inventory)
    self:_drawFooter(layout)
    self:_drawTooltip(layout, inventory, equip, world)
    self:_drawHeld(layout, world)
    return true
end

function InventoryUI:getPlayerId(world)
    if not world or type(world.query) ~= "function" then return nil end
    local ok, players = pcall(world.query, world, {"Player", "Position"})
    if not ok or type(players) ~= "table" or not players[1] then return nil end
    return players[1].id or players[1].entityId
end

local function footprint(inv, row, col)
    local key = inv.slots[row] and inv.slots[row][col]
    local item = key and inv.items[key]
    local def = item and ItemDef.builtin[item.itemId]
    if not def then return Layout.bagCell(row, col) end
    local r, c = item.row or row, item.col or col
    local first = Layout.bagCell(r, c)
    local last = Layout.bagCell(r + def.gridHeight - 1, c + def.gridWidth - 1)
    return {x = first.x, y = first.y, w = last.x + last.w - first.x, h = last.y + last.h - first.y}
end

function InventoryUI:_drawGrid(layout, invComp, world)
    local slots = invComp and invComp.slots or {}
    local items = invComp and invComp.items or {}
    for row = 1, GRID_ROWS do
        for col = 1, GRID_COLS do
            local cell = Layout.bagCell(row, col)
            Skin.drawCell(cell.x, cell.y, cell.w)
        end
    end
    -- An item may own several cells. Wash its complete footprint once,
    -- including the inside seams, and centre ONE glyph on that footprint.
    local seen = {}
    for row = 1, GRID_ROWS do
        for col = 1, GRID_COLS do
            local key = slots[row] and slots[row][col]
            local item = key and items[key]
            local def = item and ItemDef.builtin[item.itemId]
            if def and key ~= self.heldItemKey and not seen[key] then
                seen[key] = true
                local box = footprint(invComp, row, col)
                if def.gridWidth > 1 or def.gridHeight > 1 then
                    Skin.drawCell(box.x, box.y, box.w, box.h)
                end
                drawRaritySurface(box.x, box.y, box.w, box.h, def)
                drawItemIcon(world, def, box.x + (box.w - 64) / 2, box.y + (box.h - 64) / 2, 64)
            end
        end
    end
end

function InventoryUI:_drawCursor(inv)
    local cell
    if self.cursorKind == "bag_cell" then
        cell = self.heldItemKey and Layout.bagCell(self.cursorRow, self.cursorCol)
            or footprint(inv, self.cursorRow, self.cursorCol)
    elseif self.cursorSlot then
        cell = Layout.equipSocket(self.cursorSlot)
    end
    if cell then
        Skin.drawFocusRing(cell.x, cell.y, cell.w, self.mouseFocus and "hover" or "cursor", cell.h)
    end
end

function InventoryUI:_drawEquipment(layout, invComp, equipComp, world)
    local portrait = Layout.BAG.portrait
    Skin.drawCell(portrait.x, portrait.y, portrait.w)
    local sprite = getItemSprite(world, "assets/sprites/player_greatsword.png")
    if sprite and type(sprite.getDimensions) == "function" then
        local ok, w, h = pcall(sprite.getDimensions, sprite)
        if ok and type(w) == "number" and w > 0 then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(sprite, portrait.x + (portrait.w - w * 4) / 2,
                portrait.y + (portrait.h - h * 4) / 2, 0, 4, 4)
        end
    end
    local slots = equipComp and equipComp.slots or {}
    local items = invComp and invComp.items or {}
    drawText("穿戴中", 1920, 117, 300, 22, Skin.PAL.brassHi)
    drawText("左键或右键点击卸下", 2252, 117, 246, 20, Skin.PAL.textDim, "right")
    for _, slotId in ipairs(EQUIP_SLOTS) do
        local socket = Layout.equipSocket(slotId)
        Skin.drawSocket(socket.x, socket.y, socket.w)
        local key = slots[slotId]
        local item = key and items[key]
        local def = item and ItemDef.builtin[item.itemId]
        if def then
            drawRaritySurface(socket.x, socket.y, socket.w, socket.h, def)
            drawItemIcon(world, def, socket.x + 4, socket.y + 4, socket.w - 8)
        else
            Skin.drawArt("empty_" .. slotId, socket.x + 12, socket.y + 12)
        end
        drawText(Names.SLOT[slotId], socket.x, socket.y + socket.h + 6, socket.w, 20,
            Skin.PAL.textDim, "center")
    end
end

function InventoryUI:_drawSummary(layout, stats)
    local header = Layout.BAG.summaryHeader
    drawText("装备属性", header.x, header.y + 4, header.w, 24, Skin.PAL.brassHi, "left")
    local keys = {"damage", "defense", "hitRate", "dodge", "critChance", "blockChance"}
    for index, id in ipairs(keys) do
        local x = header.x + (index - 1) % 3 * 268
        local y = Layout.BAG.summaryRow0.y + math.floor((index - 1) / 3) * 44
        drawText(Names.DERIVED[id], x, y + 8, 94, 22, Skin.PAL.textDim)
        drawText(stats[id], x, y + 8, 222, 22, Skin.PAL.text, "right")
    end
end

function InventoryUI:_drawFooter(layout)
    local footer = Layout.BAG.footer
    love.graphics.setColor(Skin.PAL.brass[1], Skin.PAL.brass[2], Skin.PAL.brass[3], 1)
    love.graphics.rectangle("fill", footer.x, footer.y - 8, footer.w, 2)
    local message = self.heldItemId and "手持 " .. Names.item(self.heldItemId) .. "　左键/Enter 放下　D 或点地面丢弃"
        or "方向键选择　左键/Enter 拿起　右键/E 使用或装备　D 丢弃"
    drawText(message, footer.x, footer.y + 12, footer.w, 21, Skin.PAL.textDim)
    drawText("I / Esc 关闭", footer.x, footer.y + 12, footer.w, 21, Skin.PAL.text, "right")
end

-- Reserve the bottom of the dock for contextual inspection. Following the
-- pointer with a floating window would obscure a tactical tile or the item.
function InventoryUI:_drawTooltip(layout, inv, equip, world)
    local key = selectedKey(self, inv)
    if self.cursorSlot and equip and equip.slots then key = equip.slots[self.cursorSlot] end
    local item = key and inv.items[key]
    local def = ItemDef.builtin[self.heldItemId or (item and item.itemId)]
    local x, y, w = layout.grid.x, 1090, layout.grid.w
    if not def then
        drawText("将鼠标移到物品上查看属性", x, y + 45, w, 21, Skin.PAL.textDim)
        drawText("左键拿起后点击对应装备槽穿戴，右键直接使用或装备", x, y + 80, w, 20, Skin.PAL.textDim)
        return
    end
    Skin.drawSoftPlate(x - 14, y - 12, w + 28, 156, 0.96)
    drawItemIcon(world, def, x + 16, y + 29, 64)
    drawText(Names.item(def.id), x + 104, y + 14, 340, 26, Skin.PAL.text)
    local rarity = Names.RARITY[def.rarity] or "物品"
    drawText(string.format("%s　%d × %d", rarity, def.gridWidth, def.gridHeight),
        x + 350, y + 17, w - 370, 21, Skin.PAL.brassHi, "right")
    drawText(Names.itemInfo(def), x + 104, y + 59, w - 124, 22, Skin.PAL.text)
    local source = self.mouseFocus and "鼠标选中" or "键盘选中"
    if self.heldItemId then
        source = def.equipSlot and "左键点击「" .. Names.SLOT[def.equipSlot] .. "」穿戴，或放回背包"
            or "放回背包后可右键使用"
    elseif self.cursorSlot then
        source = "已装备 · 左键或右键卸下"
    end
    drawText(source, x + 104, y + 98, w - 124, 20, Skin.PAL.textDim)
end

function InventoryUI:_drawHeld(layout, world)
    if not self.heldItemId then return end
    local def = ItemDef.builtin[self.heldItemId]
    if not def then return end
    local mx, my = self.mouseX, self.mouseY
    if not self.mouseFocus then
        local cell = Layout.bagCell(self.cursorRow, self.cursorCol)
        mx, my = cell.x + cell.w / 2, cell.y + cell.h / 2
    end
    drawItemIcon(world, def, math.max(0, math.min(Layout.W - 64, mx - 32)),
        math.max(0, math.min(Layout.H - 64, my - 32)), 64)
end

function InventoryUI:handleKey(key, world)
    if key == "tab" or key == "i" or key == "escape" then
        self:resetCursor()
        return
    end
    seedPointer(self)
    if key == "up" or key == "down" or key == "left" or key == "right" then
        self.cursorKind, self.cursorSlot = "bag_cell", nil
        self.mouseFocus = false
    end
    if key == "up" then
        self.cursorRow = math.max(1, self.cursorRow - 1)
    elseif key == "down" then
        self.cursorRow = math.min(GRID_ROWS, self.cursorRow + 1)
    elseif key == "left" then
        self.cursorCol = math.max(1, self.cursorCol - 1)
    elseif key == "right" then
        self.cursorCol = math.min(GRID_COLS, self.cursorCol + 1)
    elseif key == "return" then
        if self.cursorKind == "bag_cell" then
            self.mouseFocus = false
            self:_selectCell(world)
        end
    elseif key == "e" then
        self:_useOrEquip(world)
    elseif key == "d" then
        self:_drop(world)
    end
end

-- Pickup is a visual transaction, not a temporary unequip. The item owns its
-- cells until a valid placement commits. Closing the modal cancels without
-- needing to find another free rectangle or copy the item.
function InventoryUI:_selectCell(world)
    local player = world:query({"Player", "Inventory"})[1]
    if not player then return end
    local inv = player.components.Inventory
    if self.heldItemKey then
        self:_tryPlaceHeld(inv, self.cursorRow, self.cursorCol)
        return
    end
    local key = selectedKey(self, inv)
    local item = key and inv.items[key]
    if item then self.heldItemKey, self.heldItemId = key, item.itemId end
end

function InventoryUI:_useOrEquip(world)
    if self.heldItemKey or not world.eventBus then return end
    local player = world:query({"Player", "Inventory", "Equipment"})[1]
    if not player then return end
    local inv = player.components.Inventory
    local key = selectedKey(self, inv)
    local item = key and inv.items[key]
    local def = item and ItemDef.builtin[item.itemId]
    if not def then return end
    if def.type == ItemDef.ItemType.CONSUMABLE then
        world.eventBus:emit("InventoryUseItem", {entity = player.id, itemKey = key})
    elseif def.equipSlot then
        world.eventBus:emit("InventoryEquipItem", {entity = player.id, itemKey = key})
    end
end

function InventoryUI:_drop(world)
    if not world.eventBus then return end
    local player = world:query({"Player", "Inventory"})[1]
    if not player then return end
    local inv = player.components.Inventory
    local key = self.heldItemKey or selectedKey(self, inv)
    if not key then return end
    world.eventBus:emit("InventoryDropItem", {entity = player.id, itemKey = key})
    if not inv.items[key] then self:_clearHeld() end
end

function InventoryUI:_selectSocket(world, button)
    if not world.eventBus or (self.heldItemKey and button ~= 1) then return end
    local player = world:query({"Player", "Inventory", "Equipment"})[1]
    if not player then return end
    local slot, key = self.cursorSlot, self.heldItemKey
    local equip = player.components.Equipment
    if key then
        local item = player.components.Inventory.items[key]
        local def = item and ItemDef.builtin[item.itemId]
        if not def or item.itemId ~= self.heldItemId or def.equipSlot ~= slot then return end
        world.eventBus:emit("InventoryEquipItem", {entity = player.id, itemKey = key})
        -- The bus is synchronous. Only release the drag if the swap committed.
        if equip.slots[slot] == key then self:_clearHeld() end
    elseif equip.slots[slot] then
        world.eventBus:emit("InventoryUnequipItem", {entity = player.id, slot = slot})
    end
end

-- Mouse handling

function InventoryUI:handleMouse(x, y, button, world)
    if button ~= 1 and button ~= 2 then return end
    if type(x) ~= "number" or type(y) ~= "number" then return end
    focusMouse(self, x, y)
    if self.cursorSlot then
        self:_selectSocket(world, button)
    elseif self.cursorKind == "bag_cell" then
        if button == 1 then self:_selectCell(world) else self:_useOrEquip(world) end
    elseif button == 1 and self.heldItemKey and not self.cursorKind and not Layout.hitTest(x, y, "hud") then
        -- Deliberate world click only: no discard on the dock or passive HUD.
        self:_drop(world)
    end
end

-- Helpers

function InventoryUI:_tryPlaceHeld(inv, row, col)
    if not self.heldItemKey or not self.heldItemId then return end

    local itemDef = ItemDef.builtin[self.heldItemId]
    local current = inv.items[self.heldItemKey]
    if not itemDef or not current or current.itemId ~= self.heldItemId or current.row < 1 then
        self:_clearHeld()
        return
    end

    local w, h = itemDef.gridWidth, itemDef.gridHeight
    if self:localCanPlace(inv, row, col, w, h) then
        self:_removeFromGrid(inv, self.heldItemKey)
        self:localPlace(inv, self.heldItemKey, row, col, w, h)
        self:_clearHeld()
    end
end

function InventoryUI:_removeFromGrid(inv, key)
    local item = inv.items[key]
    if not item then return end
    local itemDef = ItemDef.builtin[item.itemId]
    if not itemDef then return end
    for r = item.row, item.row + itemDef.gridHeight - 1 do
        if inv.slots[r] then
            for c = item.col, item.col + itemDef.gridWidth - 1 do
                if inv.slots[r][c] == key then
                    inv.slots[r][c] = nil
                end
            end
        end
    end
    item.row = 0
    item.col = 0
end

function InventoryUI:localCanPlace(inv, row, col, w, h)
    if row < 1 or col < 1 or row + h - 1 > inv.gridRows or col + w - 1 > inv.gridCols then
        return false
    end
    for r = row, row + h - 1 do
        for c = col, col + w - 1 do
            if inv.slots[r] and inv.slots[r][c] and inv.slots[r][c] ~= self.heldItemKey then
                return false
            end
        end
    end
    return true
end

function InventoryUI:localPlace(inv, key, row, col, w, h)
    for r = row, row + h - 1 do
        if not inv.slots[r] then inv.slots[r] = {} end
        for c = col, col + w - 1 do
            inv.slots[r][c] = key
        end
    end
    inv.items[key].row = row
    inv.items[key].col = col
end

function InventoryUI:_clearHeld()
    self.heldItemKey = nil
    self.heldItemId = nil
end

function InventoryUI:resetCursor()
    self.cursorKind, self.cursorSlot = "bag_cell", nil
    self.mouseX, self.mouseY = nil, nil
    self.mouseFocus = false
    self.cursorRow = 1
    self.cursorCol = 1
    self.pointerSeeded = false
    self:_clearHeld()
end

function InventoryUI:isHolding()
    return self.heldItemKey ~= nil
end

return InventoryUI
