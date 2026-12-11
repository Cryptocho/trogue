local ItemDef = require("src.data.definitions.item")
local Config = require("src.config")
local Skin = require("src.ui.skin")


local SLOT_SIZE = 30
local SLOT_GAP   = 3
local PANEL_PAD  = 12
local TITLE_H    = 20
local FOOTER_H   = 24
local GRID_COLS  = 10
local GRID_ROWS  = 8
local REF_W, REF_H = 640, 480

local InventoryUI = {
    cursorRow = 1,
    cursorCol = 1,
    heldItemKey = nil,
    heldSource  = nil,
    heldItemId  = nil,
    heldSlot    = nil,
}

local function getUIFont(size)
    size = math.max(8, math.floor(size))
    return Skin.getFont(size) or love.graphics.newFont(size)
end


local function resetFont()
    love.graphics.setFont(getUIFont(12))
end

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

local function drawItemIcon(world, itemDef, x, y, width, height)
    local image = itemDef and getItemSprite(world, itemDef.icon)
    if not image or type(image.getDimensions) ~= "function" then return false end
    local ok, imageWidth, imageHeight = pcall(image.getDimensions, image)
    if not ok or type(imageWidth) ~= "number" or type(imageHeight) ~= "number"
        or imageWidth <= 0 or imageHeight <= 0 then
        return false
    end

    local scale = math.min(width / imageWidth, height / imageHeight)
    local drawWidth, drawHeight = imageWidth * scale, imageHeight * scale
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, x + (width - drawWidth) / 2,
        y + (height - drawHeight) / 2, 0, scale, scale)
    return true
end

local ITEM_COLORS = {
    weapon     = {0.85, 0.35, 0.25},
    consumable = {0.25, 0.75, 0.35},
    equipment  = {0.30, 0.40, 0.80},
}

local EQUIP_SLOTS = {"main_hand", "off_hand", "armor", "helmet"}
local EQUIP_LABELS = {
    main_hand = "主手",
    off_hand  = "副手",
    armor     = "护甲",
    helmet    = "头盔",
}

local ITEM_NAMES_ZH = {
    weapon_greatsword = "双手大剑",
    weapon_shortsword = "短剑",
    weapon_battle_axe = "战斧",
    weapon_dagger = "匕首",
    weapon_spear = "长矛",
    weapon_mace = "钉锤",
    weapon_longbow = "长弓",
    weapon_fire_wand = "火焰法杖",
    weapon_longsword = "长剑",
    weapon_iron_sword = "铁剑",
    consumable_bandage = "绷带",
    consumable_health_potion = "生命药水",
    consumable_energy_potion = "能量药水",
    equipment_leather_armor = "皮甲",
    equipment_iron_helmet = "铁盔",
    equipment_chainmail = "锁子甲",
}

local function truncateToWidth(text, width, font)
    if font:getWidth(text) <= width then return text end
    local ellipsis = "…"
    local result = ""
    local index = 1
    while index <= #text do
        local firstByte = text:byte(index)
        local charLength = firstByte < 0x80 and 1
            or (firstByte < 0xE0 and 2)
            or (firstByte < 0xF0 and 3)
            or 4
        local character = text:sub(index, index + charLength - 1)
        if font:getWidth(result .. character .. ellipsis) > width then break end
        result = result .. character
        index = index + charLength
    end
    if font:getWidth(ellipsis) <= width then return result .. ellipsis end
    return result
end

local function displayItemName(itemId)
    return ITEM_NAMES_ZH[itemId] or "物品"
end

local function isCompactEquipment(scale)
    return scale < 0.75
end

-- Layout helpers

local function getScale()
    return math.min(love.graphics.getWidth() / REF_W, love.graphics.getHeight() / REF_H)
end

local function gridX(panelX, s)
    return panelX + PANEL_PAD * s
end

local function gridY(panelY, s)
    return panelY + PANEL_PAD * s + TITLE_H * s
end

local function slotScreenX(panelX, col, s)
    return gridX(panelX, s) + (col - 1) * (SLOT_SIZE * s + SLOT_GAP * s)
end

local function slotScreenY(panelY, row, s)
    return gridY(panelY, s) + (row - 1) * (SLOT_SIZE * s + SLOT_GAP * s)
end

local function gridPanelWidth(s)
    return GRID_COLS * SLOT_SIZE * s + (GRID_COLS - 1) * SLOT_GAP * s + PANEL_PAD * s * 2
end

local function gridPanelHeight(s)
    return GRID_ROWS * SLOT_SIZE * s + (GRID_ROWS - 1) * SLOT_GAP * s
        + PANEL_PAD * s * 2 + TITLE_H * s + FOOTER_H * s
end

local function equipPanelX(gridPanelX, s)
    return gridPanelX + gridPanelWidth(s) + 16 * s
end

local function equipPanelWidth(s)
    if isCompactEquipment(s) then
        return (SLOT_SIZE * 6 + PANEL_PAD * 2) * s
    end
    return (4 * (SLOT_SIZE + SLOT_GAP) + PANEL_PAD * 2) * s
end

local function equipmentSlotRect(eqX, panelY, panelW, panelH, index, s)
    local pad = PANEL_PAD * s
    if isCompactEquipment(s) then
        local columnGap = 4 * s
        local rowGap = 8 * s
        local cardW = (panelW - pad * 2 - columnGap) / 2
        local cardH = 64 * s
        local availableH = panelH - pad * 2 - TITLE_H * s
        local blockH = cardH * 2 + rowGap
        local firstY = panelY + pad + TITLE_H * s + math.max(0, (availableH - blockH) / 2)
        local column = (index - 1) % 2
        local row = math.floor((index - 1) / 2)
        return eqX + pad + column * (cardW + columnGap),
            firstY + row * (cardH + rowGap), cardW, cardH
    end

    local cardSize = SLOT_SIZE * 1.5 * s
    local stepY = (SLOT_SIZE * 2 + 8) * s
    return eqX + pad, panelY + pad + TITLE_H * s + (index - 1) * stepY,
        cardSize, cardSize
end

-- Shared by drawing and hit-testing; this pure layout also supports fast
-- viewport-bounds checks without opening a LÖVE window.
local function getLayoutBounds(width, height)
    if type(width) ~= "number" or type(height) ~= "number"
        or width <= 0 or height <= 0 then
        return nil
    end
    local s = math.min(width / REF_W, height / REF_H)
    local panelW = gridPanelWidth(s)
    local panelH = gridPanelHeight(s)
    local gearW = equipPanelWidth(s)
    local totalW = panelW + gearW + 16 * s
    local x, y = (width - totalW) / 2, (height - panelH) / 2
    local gearX = equipPanelX(x, s)
    local gridW = GRID_COLS * SLOT_SIZE * s + (GRID_COLS - 1) * SLOT_GAP * s
    local gridH = GRID_ROWS * SLOT_SIZE * s + (GRID_ROWS - 1) * SLOT_GAP * s
    local pad = PANEL_PAD * s

    local layout = {
        scale = s,
        x = x,
        y = y,
        width = totalW,
        height = panelH,
        gridPanel = {x = x, y = y, width = panelW, height = panelH},
        grid = {x = gridX(x, s), y = gridY(y, s), width = gridW, height = gridH},
        footer = {
            x = x + pad,
            y = gridY(y, s) + gridH + 2 * s,
            width = panelW - pad * 2,
            height = FOOTER_H * s,
        },
        equipment = {x = gearX, y = y, width = gearW, height = panelH},
        equipmentSlots = {},
        equipmentLabels = {},
    }
    for index, slot in ipairs(EQUIP_SLOTS) do
        local slotX, slotY, slotW, slotH =
            equipmentSlotRect(gearX, y, gearW, panelH, index, s)
        local slotBounds = {
            x = slotX, y = slotY, width = slotW, height = slotH,
        }
        layout.equipmentSlots[slot] = slotBounds
        if isCompactEquipment(s) then
            layout.equipmentLabels[slot] = slotBounds
        else
            layout.equipmentLabels[slot] = {
                x = slotX, y = slotY + slotH + 2 * s,
                width = slotW, height = 14 * s,
            }
        end
    end
    return layout
end

function InventoryUI.getLayoutBounds(width, height)
    return getLayoutBounds(width, height)
end

local function getFocusedItemId(ui, inv, equip)
    if ui.heldItemId then return ui.heldItemId end

    local function itemIdAt(row, col)
        local key = inv.slots[row] and inv.slots[row][col]
        local item = key and inv.items[key]
        return item and item.itemId or nil
    end

    local itemId = itemIdAt(ui.cursorRow, ui.cursorCol)
    if itemId then return itemId end

    local mouseX, mouseY = love.mouse.getPosition()
    local row, col = ui:_gridPosAt(mouseX, mouseY, inv)
    if row then
        itemId = itemIdAt(row, col)
        if itemId then return itemId end
    end
    if equip then
        local slot = ui:_getEquipSlotAt(mouseX, mouseY, equip)
        local key = slot and equip.slots[slot]
        local item = key and inv.items[key]
        if item then return item.itemId end
    end
    return nil
end

-- Main draw

function InventoryUI:draw(world)
    local players = world:query({"Player", "Inventory"})
    if #players == 0 then return end

    local player = players[1]
    local invComp = player.components.Inventory
    local equipComp = player.components.Equipment

    local layout = getLayoutBounds(love.graphics.getWidth(), love.graphics.getHeight())
    local s = layout.scale
    local ss = SLOT_SIZE * s
    local sg = SLOT_GAP * s
    local gridPanelW = layout.gridPanel.width
    local eqPanelW = layout.equipment.width
    local totalH = layout.height
    local startX, startY = layout.x, layout.y

    love.graphics.setColor(0.015, 0.02, 0.025, 0.4)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())
    love.graphics.setColor(1, 1, 1, 1)

    Skin.drawFrame("main_frame", startX, startY, gridPanelW, totalH)

    -- Title
    local titleFont = getUIFont(12 * s)
    love.graphics.setFont(titleFont)
    love.graphics.setColor(0.9, 0.9, 0.9, 1)
    love.graphics.printf("背包", startX, startY + 5 * s, gridPanelW, "center")
    resetFont()

    -- Grid slots
    self:_drawGrid(startX, startY, invComp, s, world)

    -- Keyboard cursor
    if not self.heldItemKey then
        local csx = slotScreenX(startX, self.cursorCol, s)
        local csy = slotScreenY(startY, self.cursorRow, s)
        love.graphics.setColor(1, 0.85, 0.2, 0.7)
        love.graphics.rectangle("line", csx - 1, csy - 1, ss + 2, ss + 2)
    end

    -- Equipment panel
    if equipComp then
        local eqX = layout.equipment.x
        Skin.drawFrame("gear_frame", eqX, startY, eqPanelW, totalH)
        love.graphics.setFont(titleFont)
        love.graphics.setColor(0.9, 0.9, 0.9, 1)
        love.graphics.printf("装备", eqX, startY + 5 * s, eqPanelW, "center")
        resetFont()

        self:_drawEquipment(eqX, startY, invComp, equipComp, s, world)

    end

    -- Selected item and controls are shown once in the fixed Chinese footer.
    local selectedItemId = getFocusedItemId(self, invComp, equipComp)
    local selectedDef = selectedItemId and ItemDef.builtin[selectedItemId]
    local footerFont = getUIFont(10 * s)
    local footerText
    if selectedDef then
        local actionText = "E用/装 D丢"
        if self.heldItemKey then
            actionText = "Enter放置 D丢"
        elseif selectedDef.type == ItemDef.ItemType.CONSUMABLE then
            actionText = "E使用 D丢"
        elseif selectedDef.equipSlot then
            actionText = "E装备 D丢"
        end
        footerText = "选中:" .. displayItemName(selectedItemId) .. "  " .. actionText
    else
        footerText = "方向键选  Enter拿放  E用/装  D丢"
    end
    footerText = truncateToWidth(footerText, layout.footer.width, footerFont)
    love.graphics.setFont(footerFont)
    love.graphics.setColor(0.9, 0.85, 0.68, 1)
    local footerY = layout.footer.y
        + math.max(0, (layout.footer.height - footerFont:getHeight()) / 2)
    love.graphics.printf(footerText, layout.footer.x, footerY, layout.footer.width, "center")
    resetFont()

    if self.heldItemKey then
        local mx, my = love.mouse.getPosition()
        local itemDef = ItemDef.builtin[self.heldItemId]
        if itemDef then
            local w = itemDef.gridWidth * (ss + sg) - sg
            local h = itemDef.gridHeight * (ss + sg) - sg
            local c = ITEM_COLORS[itemDef.type] or {0.5, 0.5, 0.5}
            love.graphics.setColor(c[1], c[2], c[3], 0.8)
            love.graphics.rectangle("fill", mx - w / 2, my - h / 2, w, h, 3 * s, 3 * s)
            local iconSize = math.min(24 * s, w - 4 * s, h - 4 * s)
            drawItemIcon(world, itemDef, mx - iconSize / 2, my - iconSize / 2,
                iconSize, iconSize)
        end
    end

    love.graphics.setColor(1, 1, 1, 1)
end

function InventoryUI:_drawGrid(panelX, panelY, invComp, s, world)
    local ss = SLOT_SIZE * s
    local sg = SLOT_GAP * s

    for row = 1, GRID_ROWS do
        for col = 1, GRID_COLS do
            local sx = slotScreenX(panelX, col, s)
            local sy = slotScreenY(panelY, row, s)

            love.graphics.setColor(0.15, 0.15, 0.15, 1)
            love.graphics.rectangle("fill", sx, sy, ss, ss, 3 * s, 3 * s)
            love.graphics.setColor(0.3, 0.3, 0.3, 1)
            love.graphics.rectangle("line", sx, sy, ss, ss, 3 * s, 3 * s)
        end
    end

    -- Draw items (only those NOT held)
    for key, item in pairs(invComp.items) do
        if key ~= self.heldItemKey and item.row > 0 then
            local itemDef = ItemDef.builtin[item.itemId]
            if itemDef then
                local sx = slotScreenX(panelX, item.col, s)
                local sy = slotScreenY(panelY, item.row, s)
                local w = itemDef.gridWidth * (ss + sg) - sg
                local h = itemDef.gridHeight * (ss + sg) - sg
                local c = ITEM_COLORS[itemDef.type] or {0.5, 0.5, 0.5}

                love.graphics.setColor(c[1], c[2], c[3], 0.85)
                love.graphics.rectangle("fill", sx + 1, sy + 1, w - 2, h - 2, 3 * s, 3 * s)

                if itemDef.gridWidth > 1 or itemDef.gridHeight > 1 then
                    love.graphics.setColor(1, 1, 1, 0.15)
                    love.graphics.rectangle("line", sx + 1, sy + 1, w - 2, h - 2, 3 * s, 3 * s)
                end

                local iconSize = math.min(24 * s, h * 0.8, w * 0.8)
                drawItemIcon(world, itemDef, sx + (w - iconSize) / 2,
                    sy + (h - iconSize) / 2, iconSize, iconSize)
            end
        end
    end
end

function InventoryUI:_drawEquipment(eqX, eqY, invComp, equipComp, s, world)
    local panelW = equipPanelWidth(s)
    local panelH = gridPanelHeight(s)
    local compact = isCompactEquipment(s)
    local labelFont = getUIFont(compact and 10 * s or 8 * s)

    for index, slot in ipairs(EQUIP_SLOTS) do
        local sx, sy, slotW, slotH =
            equipmentSlotRect(eqX, eqY, panelW, panelH, index, s)
        Skin.drawFrame("button_a", sx, sy, slotW, slotH)

        local itemKey = equipComp.slots[slot]
        local item = itemKey and itemKey ~= self.heldItemKey and invComp.items[itemKey]
        local itemDef = item and ItemDef.builtin[item.itemId]
        if itemDef then
            local color = ITEM_COLORS[itemDef.type] or {0.5, 0.5, 0.5}
            love.graphics.setColor(color[1], color[2], color[3], 0.35)
            love.graphics.rectangle("fill", sx + 2 * s, sy + 2 * s,
                slotW - 4 * s, slotH - 4 * s, 3 * s, 3 * s)
        end

        love.graphics.setFont(labelFont)
        love.graphics.setColor(0.88, 0.87, 0.8, 1)
        if compact then
            local iconSize = math.min(24 * s, slotH * 0.48, slotW * 0.31)
            if itemDef then
                drawItemIcon(world, itemDef, sx + 2 * s,
                    sy + (slotH - iconSize) / 2, iconSize, iconSize)
            end
            local labelX = sx + (itemDef and iconSize + 5 * s or 2 * s)
            local labelWidth = slotW - (labelX - sx) - 2 * s
            love.graphics.printf(EQUIP_LABELS[slot], labelX,
                sy + (slotH - labelFont:getHeight()) / 2, labelWidth, "center")
        else
            if itemDef then
                local iconSize = math.min(24 * s, slotW * 0.55, slotH * 0.5)
                drawItemIcon(world, itemDef, sx + (slotW - iconSize) / 2,
                    sy + 2 * s, iconSize, iconSize)
            end
            love.graphics.printf(EQUIP_LABELS[slot], sx,
                sy + slotH + 2 * s, slotW, "center")
        end
    end
    resetFont()
end

function InventoryUI:_drawTooltip(panelX, panelY, invComp, equipComp, playerId, s)
    local mx, my = love.mouse.getPosition()
    local ss = SLOT_SIZE * s
    local sg = SLOT_GAP * s
    local sp = PANEL_PAD * s
    local st = TITLE_H * s

    -- Check grid hover
    local gx = gridX(panelX, s)
    local gy = gridY(panelY, s)
    if mx >= gx and my >= gy and mx < gx + GRID_COLS * (ss + sg) and my < gy + GRID_ROWS * (ss + sg) then
        local col = math.floor((mx - gx) / (ss + sg)) + 1
        local row = math.floor((my - gy) / (ss + sg)) + 1
        if col >= 1 and col <= GRID_COLS and row >= 1 and row <= GRID_ROWS then
            if invComp.slots[row] and invComp.slots[row][col] then
                local key = invComp.slots[row][col]
                local item = invComp.items[key]
                if item and key ~= self.heldItemKey then
                    self:_showTooltip(item.itemId, mx, my, s)
                end
            end
        end
    end

    -- Check equipment hover
    local eqX = equipPanelX(panelX, s)
    if equipComp and mx >= eqX then
        local slotY = panelY + sp + st
        for i, slot in ipairs(EQUIP_SLOTS) do
            local y = slotY + (i - 1) * (ss * 2 + 8 * s)
            if my >= y and my < y + ss * 1.5 and mx >= eqX + sp and mx < eqX + sp + ss * 1.5 then
                local itemKey = equipComp.slots[slot]
                if itemKey and itemKey ~= self.heldItemKey then
                    local item = invComp.items[itemKey]
                    if item then
                        self:_showTooltip(item.itemId, mx, my, s)
                    end
                end
                return
            end
        end
    end
end

function InventoryUI:_showTooltip(itemId, mx, my, s)
    local itemDef = ItemDef.builtin[itemId]
    if not itemDef then return end

    local typeNames = {
        weapon = "武器",
        consumable = "消耗品",
        equipment = "装备",
    }
    local lines = {
        itemDef.name,
        "类型: " .. (typeNames[itemDef.type] or itemDef.type),
    }
    if itemDef.gridWidth > 1 or itemDef.gridHeight > 1 then
        table.insert(lines, string.format("尺寸: %dx%d", itemDef.gridWidth, itemDef.gridHeight))
    end
    if itemDef.description and itemDef.description ~= "" then
        table.insert(lines, itemDef.description)
    end
    if itemDef.weaponId then
        table.insert(lines, "武器: " .. itemDef.weaponId)
    end
    if itemDef.rarity then
        table.insert(lines, "品质: " .. itemDef.rarity)
    end

    local tooltipFont = getUIFont(10 * s)
    local lineH = math.max(14 * s, tooltipFont:getHeight() + 2 * s)
    local pad = math.max(4, 6 * s)
    local screenWidth, screenHeight = love.graphics.getWidth(), love.graphics.getHeight()
    local maxTextWidth = math.max(1, screenWidth - pad * 4)
    local wrappedLines = {}
    local maxW = 0
    for _, line in ipairs(lines) do
        local wrapped = {line}
        if type(tooltipFont.getWrap) == "function" then
            local ok, _, result = pcall(tooltipFont.getWrap, tooltipFont, line, maxTextWidth)
            if ok and type(result) == "table" and #result > 0 then
                wrapped = result
            end
        end
        for _, part in ipairs(wrapped) do
            wrappedLines[#wrappedLines + 1] = part
            maxW = math.max(maxW, math.min(tooltipFont:getWidth(part), maxTextWidth))
        end
    end
    local tw = math.min(maxW + pad * 2, screenWidth - 4)
    local th = #wrappedLines * lineH + pad * 2
    local tx = math.max(2, math.min(mx + 12 * s, screenWidth - tw - 2))
    local ty = math.max(2, math.min(my - th - 4 * s, screenHeight - th - 2))

    Skin.drawFrame("button_a", tx, ty, tw, th)

    love.graphics.setFont(tooltipFont)
    love.graphics.setColor(1, 1, 1, 1)
    for i, line in ipairs(wrappedLines) do
        love.graphics.print(line, tx + pad, ty + pad + (i - 1) * lineH)
    end
    resetFont()
end

-- Keyboard handling

function InventoryUI:handleKey(key, world)
    if key == "tab" or key == "i" or key == "escape" then
        return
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
        self:_keySelect(world)
    elseif key == "e" then
        self:_keyEquip(world)
    elseif key == "d" then
        self:_keyDrop(world)
    end
end

function InventoryUI:_keySelect(world)
    local players = world:query({"Player", "Inventory"})
    if #players == 0 then return end
    local playerId = players[1].id
    local inv = players[1].components.Inventory

    if self.heldItemKey then
        self:_tryPlaceHeld(inv, world, playerId)
    else
        if inv.slots[self.cursorRow] and inv.slots[self.cursorRow][self.cursorCol] then
            local key = inv.slots[self.cursorRow][self.cursorCol]
            local item = inv.items[key]
            if item then
                self.heldItemKey = key
                self.heldItemId = item.itemId
                self.heldSource = "inv"
                self:_removeFromGrid(inv, key)
            end
        end
    end
end

function InventoryUI:_keyEquip(world)
    local players = world:query({"Player", "Inventory", "Equipment"})
    if #players == 0 then return end
    local playerId = players[1].id
    local inv = players[1].components.Inventory

    local cursorKey
    if inv.slots[self.cursorRow] and inv.slots[self.cursorRow][self.cursorCol] then
        cursorKey = inv.slots[self.cursorRow][self.cursorCol]
    end
    if cursorKey and not self.heldItemKey then
        local item = inv.items[cursorKey]
        if item then
            local itemDef = ItemDef.builtin[item.itemId]
            if itemDef then
                if itemDef.type == ItemDef.ItemType.CONSUMABLE then
                    if world.eventBus then
                        world.eventBus:emit("InventoryUseItem", {
                            entity = playerId,
                            itemKey = cursorKey,
                        })
                    end
                elseif itemDef.equipSlot then
                    if world.eventBus then
                        world.eventBus:emit("InventoryEquipItem", {
                            entity = playerId,
                            itemKey = cursorKey,
                        })
                    end
                end
            end
        end
    end
end

function InventoryUI:_keyDrop(world)
    local players = world:query({"Player", "Inventory"})
    if #players == 0 then return end
    local playerId = players[1].id
    local inv = players[1].components.Inventory

    local cursorKey
    if inv.slots[self.cursorRow] and inv.slots[self.cursorRow][self.cursorCol] then
        cursorKey = inv.slots[self.cursorRow][self.cursorCol]
    end

    if self.heldItemKey then
        if world.eventBus then
            world.eventBus:emit("InventoryDropItem", {
                entity = playerId,
                itemKey = self.heldItemKey,
            })
        end
        self:_clearHeld()
    elseif cursorKey then
        if world.eventBus then
            world.eventBus:emit("InventoryDropItem", {
                entity = playerId,
                itemKey = cursorKey,
            })
        end
    end
end

function InventoryUI:_keyUse(world)
    local players = world:query({"Player", "Inventory"})
    if #players == 0 then return end
    local playerId = players[1].id
    local inv = players[1].components.Inventory

    if self.heldItemKey then return end

    local cursorKey
    if inv.slots[self.cursorRow] and inv.slots[self.cursorRow][self.cursorCol] then
        cursorKey = inv.slots[self.cursorRow][self.cursorCol]
    end
    if cursorKey then
        local item = inv.items[cursorKey]
        if item then
            local itemDef = ItemDef.builtin[item.itemId]
            if itemDef and itemDef.type == ItemDef.ItemType.CONSUMABLE then
                if world.eventBus then
                    world.eventBus:emit("InventoryUseItem", {
                        entity = playerId,
                        itemKey = cursorKey,
                    })
                end
            end
        end
    end
end

-- Mouse handling

function InventoryUI:handleMouse(x, y, button, world)
    local players = world:query({"Player", "Inventory", "Equipment"})
    if #players == 0 then return end
    local playerId = players[1].id
    local inv = players[1].components.Inventory
    local equip = players[1].components.Equipment

    if button == 1 then
        self:_mouseLeft(x, y, world, playerId, inv, equip)
    elseif button == 2 then
        self:_mouseRight(x, y, world, playerId, inv, equip)
    end
end

function InventoryUI:_mouseLeft(mx, my, world, playerId, inv, equip)
    -- Check equipment slots first
    if equip then
        local eSlot = self:_getEquipSlotAt(mx, my, equip)
        if eSlot then
            local itemKey = equip.slots[eSlot]
            if self.heldItemKey then
                return
            elseif itemKey then
                if world.eventBus then
                    world.eventBus:emit("InventoryUnequipItem", {
                        entity = playerId,
                        slot = eSlot,
                    })
                end
            end
            return
        end
    end

    -- Check grid
    local row, col = self:_gridPosAt(mx, my, inv)
    if not row then
        -- Click outside grid: drop held item
        if self.heldItemKey then
            if world.eventBus then
                world.eventBus:emit("InventoryDropItem", {
                    entity = playerId,
                    itemKey = self.heldItemKey,
                })
            end
            self:_clearHeld()
        end
        return
    end

    if self.heldItemKey then
        self:_tryPlaceHeld(inv, world, playerId, row, col)
    else
        if inv.slots[row] and inv.slots[row][col] then
            local key = inv.slots[row][col]
            local item = inv.items[key]
            if item then
                self.heldItemKey = key
                self.heldItemId = item.itemId
                self.heldSource = "inv"
                self:_removeFromGrid(inv, key)
            end
        end
    end
end

function InventoryUI:_mouseRight(mx, my, world, playerId, inv, equip)
    if equip then
        local eSlot = self:_getEquipSlotAt(mx, my, equip)
        if eSlot and equip.slots[eSlot] then
            if world.eventBus then
                world.eventBus:emit("InventoryUnequipItem", {
                    entity = playerId,
                    slot = eSlot,
                })
            end
            return
        end
    end

    local row, col = self:_gridPosAt(mx, my, inv)
    if row and inv.slots[row] and inv.slots[row][col] then
        local key = inv.slots[row][col]
        if world.eventBus then
            world.eventBus:emit("InventoryDropItem", {
                entity = playerId,
                itemKey = key,
            })
        end
    end
end

-- Helpers

function InventoryUI:_gridPosAt(mx, my, inv)
    local s = getScale()
    local ss = SLOT_SIZE * s
    local sg = SLOT_GAP * s

    local panelW = gridPanelWidth(s)
    local eqPanelW = equipPanelWidth(s)
    local totalW = panelW + eqPanelW + 16 * s
    local totalH = gridPanelHeight(s)
    local startX = (love.graphics.getWidth() - totalW) / 2
    local startY = (love.graphics.getHeight() - totalH) / 2

    local gx = gridX(startX, s)
    local gy = gridY(startY, s)
    if mx < gx or my < gy then return nil, nil end

    local col = math.floor((mx - gx) / (ss + sg)) + 1
    local row = math.floor((my - gy) / (ss + sg)) + 1
    if col < 1 or col > inv.gridCols or row < 1 or row > inv.gridRows then
        return nil, nil
    end
    return row, col
end

function InventoryUI:_getEquipSlotAt(mx, my, equip)
    if not equip then return nil end
    local layout = getLayoutBounds(love.graphics.getWidth(), love.graphics.getHeight())
    for _, slot in ipairs(EQUIP_SLOTS) do
        local bounds = layout.equipmentSlots[slot]
        if mx >= bounds.x and mx < bounds.x + bounds.width
            and my >= bounds.y and my < bounds.y + bounds.height then
            return slot
        end
    end
    return nil
end

function InventoryUI:_tryPlaceHeld(inv, world, playerId, row, col)
    if not self.heldItemKey or not self.heldItemId then return end

    local itemDef = ItemDef.builtin[self.heldItemId]
    if not itemDef then
        self:_clearHeld()
        return
    end

    local w, h = itemDef.gridWidth, itemDef.gridHeight
    if self:localCanPlace(inv, row, col, w, h) then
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
            if not inv.slots[r] then inv.slots[r] = {} end
            if inv.slots[r][c] and inv.slots[r][c] ~= self.heldItemKey then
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
    self.heldSource = nil
    self.heldItemId = nil
    self.heldSlot = nil
end

function InventoryUI:_shortName(name)
    if #name <= 8 then return name end
    return name:sub(1, 7) .. "."
end

function InventoryUI:resetCursor()
    self.cursorRow = 1
    self.cursorCol = 1
    self:_clearHeld()
end

function InventoryUI:isHolding()
    return self.heldItemKey ~= nil
end

return InventoryUI
