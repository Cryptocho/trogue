local ItemDef = require("src.data.definitions.item")
local Skin = require("src.ui.skin")
local Viewport = require("src.ui.viewport")

-- Every geometry number below is in art pixels. The panel multiplies them by an
-- integer art scale k, so the generated art is never resampled: the same PNG is
-- drawn at exactly 1x, 2x or 3x. `s` exists only for windows too small for `l`.
local PROFILES = {
    s = {
        rail = 6, pad = 4, title = 16, cell = 20, gap = 1,
        footerGap = 2, footer = 12,
        socket = 24, socketGap = 4, labelGap = 2, labelH = 11,
        panelGap = 4,
        cellInset = 2, socketInset = 4,
        fontTitle = 12, fontLabel = 9, fontFooter = 9, fontTip = 9,
    },
    l = {
        rail = 8, pad = 8, title = 18, cell = 30, gap = 2,
        footerGap = 3, footer = 16,
        socket = 32, socketGap = 6, labelGap = 2, labelH = 12,
        panelGap = 10,
        cellInset = 3, socketInset = 4,
        fontTitle = 14, fontLabel = 10, fontFooter = 11, fontTip = 11,
    },
}

local GRID_COLS = 10
local GRID_ROWS = 8
local ICON_ART = 16

local InventoryUI = {
    cursorRow = 1,
    cursorCol = 1,
    heldItemKey = nil,
    heldSource = nil,
    heldItemId = nil,
    heldSlot = nil,
}

local function getUIFont(size)
    size = math.max(8, math.floor(size + 0.5))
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

-- Icons are drawn into a square box that is an integer multiple of their own
-- art size, so an item sprite keeps its native pixels at every window size.
local function drawItemIcon(world, itemDef, x, y, size)
    local image = itemDef and getItemSprite(world, itemDef.icon)
    if not image or type(image.getDimensions) ~= "function" then return false end
    local ok, imageWidth, imageHeight = pcall(image.getDimensions, image)
    if not ok or type(imageWidth) ~= "number" or type(imageHeight) ~= "number"
        or imageWidth <= 0 or imageHeight <= 0 or size <= 0 then
        return false
    end
    local scale = math.min(size / imageWidth, size / imageHeight)
    local drawWidth, drawHeight = imageWidth * scale, imageHeight * scale
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, x + (size - drawWidth) / 2,
        y + (size - drawHeight) / 2, 0, scale, scale)
    return true
end

-- Rarity is a translucent wash inside the cell well plus a readable inner rim.
-- The stone rim of the cell stays neutral, so the focus ring owns the rim and
-- the two states never compete.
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
        local character = text:sub(index, index + 2)
        if #character == 3 and character:byte(3) then
            index = index + 3
        else
            character = text:sub(index, index)
            index = index + 1
        end
        if font:getWidth(result .. character .. ellipsis) > width then break end
        result = result .. character
    end
    if font:getWidth(ellipsis) <= width then return result .. ellipsis end
    return result
end

local function displayItemName(itemId)
    return ITEM_NAMES_ZH[itemId] or "物品"
end

-- Layout

local function metrics(profile)
    local p = PROFILES[profile]
    local gridWidth = GRID_COLS * p.cell + (GRID_COLS - 1) * p.gap
    local gridHeight = GRID_ROWS * p.cell + (GRID_ROWS - 1) * p.gap
    local socketRowHeight = p.socket + p.labelGap + p.labelH
    return {
        profile = profile,
        p = p,
        gridWidth = gridWidth,
        gridHeight = gridHeight,
        bagWidth = p.rail * 2 + p.pad * 2 + gridWidth,
        bagHeight = p.rail * 2 + p.pad * 2 + p.title + gridHeight + p.footerGap + p.footer,
        gearWidth = p.rail * 2 + p.pad * 2 + p.socket * 2 + p.socketGap,
        gearHeight = p.rail * 2 + p.pad * 2 + p.title + socketRowHeight * 2,
        socketRowHeight = socketRowHeight,
        totalWidth = 0,
        totalHeight = 0,
    }
end

local function withTotals(m)
    m.totalWidth = m.bagWidth + m.p.panelGap + m.gearWidth
    m.totalHeight = math.max(m.bagHeight, m.gearHeight)
    return m
end

-- Pick the largest integer art scale whose panel fits. The large profile is
-- preferred; the small profile only serves windows it cannot fill. The reserve
-- keeps the panel clear of the HUD's bottom-anchored status bars.
local function chooseProfile(width, height)
    local margin = 24
    local reserve = 24 * Viewport.uiScale(width, height)
    local large = withTotals(metrics("l"))
    for k = 3, 1, -1 do
        if large.totalWidth * k <= width - margin
            and large.totalHeight * k <= height - reserve then
            return "l", k
        end
    end
    return "s", 1
end

-- Shared by drawing and hit-testing; this pure layout also supports fast
-- viewport-bounds checks without opening a LÖVE window.
local function getLayoutBounds(width, height)
    if type(width) ~= "number" or type(height) ~= "number"
        or width ~= width or height ~= height
        or width <= 0 or height <= 0 or width == math.huge or height == math.huge then
        return nil
    end
    local profile, k = chooseProfile(width, height)
    local m = withTotals(metrics(profile))
    local p = m.p

    local panelWidth = m.totalWidth * k
    local panelHeight = m.totalHeight * k
    local x = math.max(0, math.floor((width - panelWidth) / 2))
    -- Centre above the HUD's status bars; if the panel is taller than that
    -- area, centre it in the window and let the modal cover the bars.
    local freeHeight = height - 24 * Viewport.uiScale(width, height)
    local y
    if panelHeight <= freeHeight then
        y = math.floor((freeHeight - panelHeight) / 2)
    else
        y = math.floor((height - panelHeight) / 2)
    end
    y = math.max(0, y)

    local gridX = x + (p.rail + p.pad) * k
    local gridY = y + (p.rail + p.pad + p.title) * k
    local gearX = x + (m.bagWidth + p.panelGap) * k

    local layout = {
        scale = k,
        profile = profile,
        x = x,
        y = y,
        width = panelWidth,
        height = panelHeight,
        gridPanel = {x = x, y = y, width = m.bagWidth * k, height = m.bagHeight * k},
        grid = {x = gridX, y = gridY, width = m.gridWidth * k, height = m.gridHeight * k},
        slotSize = p.cell * k,
        slotGap = p.gap * k,
        iconSize = ICON_ART * k,
        titleBand = {
            x = gridX,
            y = y + (p.rail + p.pad) * k,
            width = m.gridWidth * k,
            height = p.title * k,
        },
        footer = {
            x = gridX,
            y = gridY + m.gridHeight * k + p.footerGap * k,
            width = m.gridWidth * k,
            height = p.footer * k,
        },
        equipment = {x = gearX, y = y, width = m.gearWidth * k, height = m.gearHeight * k},
        equipmentTitleBand = {
            x = gearX + (p.rail + p.pad) * k,
            y = y + (p.rail + p.pad) * k,
            width = (p.socket * 2 + p.socketGap) * k,
            height = p.title * k,
        },
        equipmentSlots = {},
        equipmentLabels = {},
    }

    local socketX = gearX + (p.rail + p.pad) * k
    local socketY = y + (p.rail + p.pad + p.title) * k
    for index, slot in ipairs(EQUIP_SLOTS) do
        local column = (index - 1) % 2
        local row = math.floor((index - 1) / 2)
        local sx = socketX + column * (p.socket + p.socketGap) * k
        local sy = socketY + row * m.socketRowHeight * k
        layout.equipmentSlots[slot] = {
            x = sx, y = sy, width = p.socket * k, height = p.socket * k,
        }
        layout.equipmentLabels[slot] = {
            x = sx,
            y = sy + (p.socket + p.labelGap) * k,
            width = p.socket * k,
            height = p.labelH * k,
        }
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

-- Drawing helpers

local function drawTitle(text, band, font)
    love.graphics.setFont(font)
    local textHeight = font:getHeight()
    local textY = band.y + math.max(0, (band.height - textHeight) / 2)
    love.graphics.setColor(0.07, 0.08, 0.06, 1)
    love.graphics.printf(text, band.x, textY + math.max(1, math.floor(font:getHeight() / 14)),
        band.width, "center")
    love.graphics.setColor(0.86, 0.84, 0.72, 1)
    love.graphics.printf(text, band.x, textY, band.width, "center")
end

local function drawBandRule(band, scale)
    love.graphics.setColor(0.224, 0.227, 0.208, 1)
    love.graphics.rectangle("fill", band.x, band.y + band.height - scale,
        band.width, scale)
    love.graphics.setColor(0.090, 0.098, 0.078, 1)
    love.graphics.rectangle("fill", band.x, band.y + band.height, band.width, scale)
end

local function drawRaritySurface(x, y, width, height, itemDef, inset, rim)
    local style = rarityStyle(itemDef)
    Skin.drawRarityTint(x, y, width, height, style.color,
        style.fillAlpha, style.edgeAlpha, rim)
end

-- Main draw

function InventoryUI:draw(world)
    local players = world:query({"Player", "Inventory"})
    if #players == 0 then return end

    local player = players[1]
    local invComp = player.components.Inventory
    local equipComp = player.components.Equipment

    local screenWidth = love.graphics.getWidth()
    local screenHeight = love.graphics.getHeight()
    local layout = getLayoutBounds(screenWidth, screenHeight)
    if not layout then return end
    local k = layout.scale
    local profile = layout.profile
    local p = PROFILES[profile]

    love.graphics.setColor(0.015, 0.02, 0.025, 0.45)
    love.graphics.rectangle("fill", 0, 0, screenWidth, screenHeight)
    love.graphics.setColor(1, 1, 1, 1)

    Skin.drawInventoryFrame(layout.gridPanel.x, layout.gridPanel.y,
        layout.gridPanel.width, layout.gridPanel.height, k, profile, p.rail)
    drawTitle("背包", layout.titleBand, getUIFont(p.fontTitle * k))
    drawBandRule(layout.titleBand, k)

    self:_drawGrid(layout, invComp, k, profile, p, world)
    self:_drawCursor(layout, k)

    if equipComp then
        Skin.drawInventoryFrame(layout.equipment.x, layout.equipment.y,
            layout.equipment.width, layout.equipment.height, k, profile, p.rail)
        drawTitle("装备", layout.equipmentTitleBand, getUIFont(p.fontTitle * k))
        drawBandRule(layout.equipmentTitleBand, k)
        self:_drawEquipment(layout, invComp, equipComp, k, profile, p, world)
    end

    self:_drawFooter(layout, invComp, equipComp, k, p)
    self:_drawTooltip(layout, invComp, equipComp, k, profile, p)
    self:_drawHeld(layout, world, k, profile, p)

    love.graphics.setColor(1, 1, 1, 1)
    resetFont()
end

function InventoryUI:_drawGrid(layout, invComp, k, profile, p, world)
    local slotSize = layout.slotSize
    local pitch = slotSize + layout.slotGap
    for row = 1, GRID_ROWS do
        for col = 1, GRID_COLS do
            Skin.drawInventoryCell(
                layout.grid.x + (col - 1) * pitch,
                layout.grid.y + (row - 1) * pitch,
                slotSize, profile)
        end
    end

    local inset = p.cellInset * k
    for key, item in pairs(invComp.items) do
        if key ~= self.heldItemKey and item.row > 0 then
            local itemDef = ItemDef.builtin[item.itemId]
            if itemDef then
                local x = layout.grid.x + (item.col - 1) * pitch
                local y = layout.grid.y + (item.row - 1) * pitch
                local width = itemDef.gridWidth * pitch - layout.slotGap
                local height = itemDef.gridHeight * pitch - layout.slotGap
                drawRaritySurface(x + inset, y + inset,
                    width - inset * 2, height - inset * 2, itemDef, inset, k)
                local iconSize = math.min(layout.iconSize, width, height)
                drawItemIcon(world, itemDef,
                    x + (width - iconSize) / 2,
                    y + (height - iconSize) / 2, iconSize)
            end
        end
    end

    local mouseX, mouseY = love.mouse.getPosition()
    local hoverRow, hoverCol = self:_gridPosAt(mouseX, mouseY, invComp)
    if hoverRow and (self.heldItemKey
        or hoverRow ~= self.cursorRow or hoverCol ~= self.cursorCol) then
        local pitch2 = layout.slotSize + layout.slotGap
        Skin.drawFocusRing(
            layout.grid.x + (hoverCol - 1) * pitch2,
            layout.grid.y + (hoverRow - 1) * pitch2,
            layout.slotSize, k, "hover")
    end
end

function InventoryUI:_drawCursor(layout, k)
    if self.heldItemKey then return end
    local pitch = layout.slotSize + layout.slotGap
    Skin.drawFocusRing(
        layout.grid.x + (self.cursorCol - 1) * pitch,
        layout.grid.y + (self.cursorRow - 1) * pitch,
        layout.slotSize, k, "cursor")
end

function InventoryUI:_drawEquipment(layout, invComp, equipComp, k, profile, p, world)
    local labelFont = getUIFont(p.fontLabel * k)
    local inset = p.socketInset * k
    local mouseX, mouseY = love.mouse.getPosition()
    local hoveredSlot = self:_getEquipSlotAt(mouseX, mouseY, equipComp)

    for _, slot in ipairs(EQUIP_SLOTS) do
        local bounds = layout.equipmentSlots[slot]
        local sx, sy, size = bounds.x, bounds.y, bounds.width
        Skin.drawGearSocket(sx, sy, size, profile)

        local itemKey = equipComp.slots[slot]
        local item = itemKey and itemKey ~= self.heldItemKey and invComp.items[itemKey]
        local itemDef = item and ItemDef.builtin[item.itemId]
        if itemDef then
            drawRaritySurface(sx + inset, sy + inset,
                size - inset * 2, size - inset * 2, itemDef, inset, k)
            local iconSize = math.min(layout.iconSize, size - inset * 2)
            drawItemIcon(world, itemDef,
                sx + (size - iconSize) / 2, sy + (size - iconSize) / 2, iconSize)
        else
            local ghostSize = math.min(layout.iconSize, size - inset * 2)
            Skin.drawSlotGhost(slot,
                sx + (size - ghostSize) / 2, sy + (size - ghostSize) / 2, ghostSize)
        end

        local label = layout.equipmentLabels[slot]
        love.graphics.setFont(labelFont)
        local textY = label.y + math.max(0, (label.height - labelFont:getHeight()) / 2)
        love.graphics.setColor(0.07, 0.08, 0.06, 1)
        love.graphics.printf(EQUIP_LABELS[slot], label.x, textY + math.max(1, k),
            label.width, "center")
        love.graphics.setColor(0.72, 0.71, 0.62, 1)
        love.graphics.printf(EQUIP_LABELS[slot], label.x, textY, label.width, "center")

        if slot == hoveredSlot then
            Skin.drawFocusRing(sx, sy, size, k, "hover")
        end
    end
end

function InventoryUI:_drawFooter(layout, invComp, equipComp, k, p)
    local selectedItemId = getFocusedItemId(self, invComp, equipComp)
    local selectedDef = selectedItemId and ItemDef.builtin[selectedItemId]
    local footerFont = getUIFont(p.fontFooter * k)

    local name = nil
    local hint
    if selectedDef then
        if self.heldItemKey then
            hint = "Enter放置  D丢"
        elseif selectedDef.type == ItemDef.ItemType.CONSUMABLE then
            hint = "E使用  D丢"
        elseif selectedDef.equipSlot then
            hint = "E装备  D丢"
        else
            hint = "E用/装  D丢"
        end
        name = displayItemName(selectedItemId)
    else
        hint = "方向键选  Enter拿放  E用/装  D丢"
    end

    local band = layout.footer
    local gap = math.max(2, 2 * k)
    local nameText = name and ("选中 " .. name) or nil
    local nameWidth = nameText and footerFont:getWidth(nameText) or 0
    local hintWidth = footerFont:getWidth(hint)
    local total = nameWidth + (nameText and gap or 0) + hintWidth
    local available = band.width
    if total > available then
        hint = truncateToWidth(hint, math.max(1, available - nameWidth - gap), footerFont)
        hintWidth = footerFont:getWidth(hint)
        total = nameWidth + (nameText and gap or 0) + hintWidth
    end

    love.graphics.setFont(footerFont)
    local textY = band.y + math.max(0, (band.height - footerFont:getHeight()) / 2)
    local cursorX = band.x + math.max(0, (available - total) / 2)
    if nameText then
        love.graphics.setColor(0.07, 0.08, 0.06, 1)
        love.graphics.print(nameText, cursorX, textY + math.max(1, k))
        love.graphics.setColor(0.96, 0.92, 0.76, 1)
        love.graphics.print(nameText, cursorX, textY)
        cursorX = cursorX + nameWidth + gap
    end
    love.graphics.setColor(0.07, 0.08, 0.06, 1)
    love.graphics.print(hint, cursorX, textY + math.max(1, k))
    love.graphics.setColor(0.66, 0.65, 0.57, 1)
    love.graphics.print(hint, cursorX, textY)
end

function InventoryUI:_drawTooltip(layout, invComp, equipComp, k, profile, p)
    local mx, my = love.mouse.getPosition()
    local row, col = self:_gridPosAt(mx, my, invComp)
    local itemId
    if row and invComp.slots[row] and invComp.slots[row][col] then
        local key = invComp.slots[row][col]
        local item = invComp.items[key]
        if item and key ~= self.heldItemKey then itemId = item.itemId end
    end
    if not itemId and equipComp then
        local slot = self:_getEquipSlotAt(mx, my, equipComp)
        local itemKey = slot and equipComp.slots[slot]
        local item = itemKey and itemKey ~= self.heldItemKey and invComp.items[itemKey]
        if item then itemId = item.itemId end
    end
    if itemId then
        self:_showTooltip(itemId, mx, my, k, profile, p)
    end
end

function InventoryUI:_showTooltip(itemId, mx, my, k, profile, p)
    local itemDef = ItemDef.builtin[itemId]
    if not itemDef then return end

    local typeNames = {
        weapon = "武器",
        consumable = "消耗品",
        equipment = "装备",
    }
    local rarityNames = {common = "普通", uncommon = "精良", rare = "稀有"}
    local lines = {displayItemName(itemId)}
    local detail = {"类型: " .. (typeNames[itemDef.type] or itemDef.type)}
    if itemDef.gridWidth > 1 or itemDef.gridHeight > 1 then
        table.insert(detail, string.format("尺寸: %dx%d", itemDef.gridWidth, itemDef.gridHeight))
    end
    if itemDef.rarity then
        table.insert(detail, "品质: " .. (rarityNames[itemDef.rarity] or itemDef.rarity))
    end
    if itemDef.description and itemDef.description ~= "" then
        table.insert(detail, itemDef.description)
    end
    if itemDef.weaponId then
        table.insert(detail, "武器: " .. itemDef.weaponId)
    end

    local tooltipFont = getUIFont(p.fontTip * k)
    local lineHeight = math.max(tooltipFont:getHeight(), math.floor(14 * k))
    local pad = math.max(4, 6 * k)
    local screenWidth = love.graphics.getWidth()
    local screenHeight = love.graphics.getHeight()
    local maxTextWidth = math.max(1, screenWidth - pad * 4)
    local wrapped = {}
    local maxWidth = 0
    for index, line in ipairs(lines) do
        local parts = {line}
        if type(tooltipFont.getWrap) == "function" then
            local ok, _, result = pcall(tooltipFont.getWrap, tooltipFont, line, maxTextWidth)
            if ok and type(result) == "table" and #result > 0 then parts = result end
        end
        for _, part in ipairs(parts) do
            wrapped[#wrapped + 1] = {text = part, title = index == 1}
            maxWidth = math.max(maxWidth, math.min(tooltipFont:getWidth(part), maxTextWidth))
        end
    end
    for _, line in ipairs(detail) do
        local parts = {line}
        if type(tooltipFont.getWrap) == "function" then
            local ok, _, result = pcall(tooltipFont.getWrap, tooltipFont, line, maxTextWidth)
            if ok and type(result) == "table" and #result > 0 then parts = result end
        end
        for _, part in ipairs(parts) do
            wrapped[#wrapped + 1] = {text = part, title = false}
            maxWidth = math.max(maxWidth, math.min(tooltipFont:getWidth(part), maxTextWidth))
        end
    end

    local rail = p.rail * k
    local width = math.min(maxWidth + pad * 2 + rail * 2, screenWidth - 4)
    local height = #wrapped * lineHeight + pad * 2 + rail * 2
    local tx = math.max(2, math.min(mx + 12 * k, screenWidth - width - 2))
    local ty = math.max(2, math.min(my - height - 4 * k, screenHeight - height - 2))

    Skin.drawInventoryFrame(tx, ty, width, height, k, profile, p.rail)
    love.graphics.setFont(tooltipFont)
    for index, entry in ipairs(wrapped) do
        local textY = ty + rail + pad + (index - 1) * lineHeight
        love.graphics.setColor(0.07, 0.08, 0.06, 1)
        love.graphics.print(entry.text, tx + rail + pad, textY + math.max(1, k))
        if entry.title then
            love.graphics.setColor(0.96, 0.92, 0.76, 1)
        else
            love.graphics.setColor(0.74, 0.73, 0.64, 1)
        end
        love.graphics.print(entry.text, tx + rail + pad, textY)
    end
end

function InventoryUI:_drawHeld(layout, world, k, profile, p)
    if not self.heldItemKey then return end
    local mx, my = love.mouse.getPosition()
    local itemDef = ItemDef.builtin[self.heldItemId]
    if not itemDef then return end
    local pitch = layout.slotSize + layout.slotGap
    local width = itemDef.gridWidth * pitch - layout.slotGap
    local height = itemDef.gridHeight * pitch - layout.slotGap
    local x = mx - width / 2
    local y = my - height / 2
    local inset = p.cellInset * k
    for row = 0, itemDef.gridHeight - 1 do
        for col = 0, itemDef.gridWidth - 1 do
            Skin.drawInventoryCell(x + col * pitch, y + row * pitch,
                layout.slotSize, profile)
        end
    end
    drawRaritySurface(x + inset, y + inset,
        width - inset * 2, height - inset * 2, itemDef, inset, k)
    local iconSize = math.min(layout.iconSize, width, height)
    drawItemIcon(world, itemDef, x + (width - iconSize) / 2,
        y + (height - iconSize) / 2, iconSize)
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
    local players = world:query({"Player", "Inventory", "Equipment"})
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
    local layout = getLayoutBounds(love.graphics.getWidth(), love.graphics.getHeight())
    if not layout then return nil, nil end
    local grid = layout.grid
    if mx < grid.x or my < grid.y then return nil, nil end

    local pitch = layout.slotSize + layout.slotGap
    local col = math.floor((mx - grid.x) / pitch) + 1
    local row = math.floor((my - grid.y) / pitch) + 1
    if col < 1 or col > inv.gridCols or row < 1 or row > inv.gridRows then
        return nil, nil
    end
    local cellX = grid.x + (col - 1) * pitch
    local cellY = grid.y + (row - 1) * pitch
    if mx >= cellX + layout.slotSize or my >= cellY + layout.slotSize then
        return nil, nil
    end
    return row, col
end

function InventoryUI:_getEquipSlotAt(mx, my, equip)
    if not equip then return nil end
    local layout = getLayoutBounds(love.graphics.getWidth(), love.graphics.getHeight())
    if not layout then return nil end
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
